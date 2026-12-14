#!/usr/bin/env python3
"""Stop the Docker stacks a session started when the session ends.

Backstop for the global rule "Local servers and containers are stopped when
the work ends". Two hook modes plus a manual one:

  --record   PostToolUse on Bash. Records, per session, every
             `docker compose ... up|run|start|create|watch` (directory,
             context, -f/-p/--project-directory/--env-file/--profile and
             DOCKER_*/COMPOSE_* assignments) and every container id printed by
             `docker run -d`. A later `compose down` with the same directory,
             context and options drops the record. A command that runs
             `stack_cleanup.py --keep` marks the session as keep.
  --teardown SessionEnd. Unless the session is marked keep or
             CLAUDE_KEEP_STACKS=1, runs `docker compose <same options> down
             --remove-orphans` in the recorded directory and `docker rm -f`
             for recorded `docker run` containers. Never `-v`: volumes stay.
             The commands run detached so the session exits at once; their
             output goes to cleanup.log in the state directory.
  --keep     What the agent runs when the owner asks to leave the stacks up.
             It only prints a confirmation; the PostToolUse record sees it.
  --list     Prints the records of every session (manual check).

Only what this session started is touched: stacks from other sessions or
started by hand are never recorded. Background processes started with the
Bash tool's run_in_background are ended by Claude Code itself; a process
detached with nohup/setsid is not tracked.

State: ${CLAUDE_STACK_STATE:-~/.claude/state/stack-cleanup}/<session>.json.
Files older than 7 days are pruned at teardown.
"""
import json
import os
import re
import shlex
import subprocess
import sys
import time

sys.dont_write_bytecode = True

STATE_DIR = os.environ.get("CLAUDE_STACK_STATE") or os.path.expanduser(
    "~/.claude/state/stack-cleanup")
UP_SUBCOMMANDS = {"up", "run", "start", "create", "watch"}
COMPOSE_WITH_VALUE = {"-f", "--file", "-p", "--project-name", "--project-directory",
                      "--env-file", "--profile", "--ansi", "--progress", "--parallel"}
DOCKER_WITH_VALUE = {"-c", "--context", "-H", "--host", "--config", "-l", "--log-level",
                     "--tlscacert", "--tlscert", "--tlskey"}
KEPT_ENV = re.compile(r"^(DOCKER_(CONTEXT|HOST)|COMPOSE_(FILE|PROJECT_NAME|PROFILES))=")
ASSIGNMENT = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")
SEPARATORS = {"&&", "||", ";", "|", "&", "(", ")", "\n"}
CONTAINER_ID = re.compile(r"^[0-9a-f]{64}$", re.M)
PRUNE_AFTER = 7 * 24 * 3600


HEREDOC = re.compile(r"<<-?\s*['\"]?(\w+)['\"]?[^\n]*\n.*?\n\s*\1\s*(\n|$)", re.S)


def segments(command):
    # Heredoc bodies are data, not commands; newlines separate commands.
    command = HEREDOC.sub("\n", command).replace("\n", " ; ")
    lexer = shlex.shlex(command, posix=True, punctuation_chars=";&|()")
    lexer.whitespace_split = True
    lexer.commenters = "#"
    current = []
    try:
        for token in lexer:
            if token in SEPARATORS or set(token) <= set(";&|()"):
                if current:
                    yield current
                current = []
            else:
                current.append(token)
    except ValueError:
        return
    if current:
        yield current


def resolve(base, path):
    if base is None or path.startswith("~") or "$" in path:
        return os.path.expanduser(path) if path.startswith("~/") else None
    return os.path.normpath(os.path.join(base, path))


def parse_compose(words, cwd, env, context):
    """words start right after `compose` (or `docker-compose`)."""
    args = []
    i = 0
    while i < len(words):
        w = words[i]
        if w in COMPOSE_WITH_VALUE and i + 1 < len(words):
            args += [w, words[i + 1]]
            i += 2
            continue
        if w.startswith("--") and "=" in w and w.split("=", 1)[0] in COMPOSE_WITH_VALUE:
            args.append(w)
            i += 1
            continue
        if w.startswith("-"):
            i += 1
            continue
        return {"kind": "compose", "cwd": cwd, "context": context, "env": env,
                "args": args, "sub": w}
    return None


def invocations(command, cwd):
    """Yield compose calls and `docker run -d` markers found in the command."""
    for words in segments(command):
        env = {}
        while words and ASSIGNMENT.match(words[0]):
            if KEPT_ENV.match(words[0]):
                key, value = words[0].split("=", 1)
                env[key] = value
            words = words[1:]
        if not words:
            continue
        head = words[0]
        if head in ("cd", "pushd"):
            target = words[1] if len(words) > 1 else os.path.expanduser("~")
            cwd = resolve(cwd, target)
            continue
        if head == "docker-compose":
            call = parse_compose(words[1:], cwd, env, env.get("DOCKER_CONTEXT"))
            if call:
                yield call
            continue
        if head != "docker":
            continue
        context = env.get("DOCKER_CONTEXT")
        i = 1
        while i < len(words) and words[i].startswith("-"):
            w = words[i]
            if w in ("-c", "--context") and i + 1 < len(words):
                context = words[i + 1]
            elif w.startswith("--context="):
                context = w.split("=", 1)[1]
            i += 2 if w in DOCKER_WITH_VALUE else 1
        if i >= len(words):
            continue
        if words[i] == "compose":
            call = parse_compose(words[i + 1:], cwd, env, context)
            if call:
                yield call
        elif words[i] == "run" and any(
                w in ("-d", "--detach") or (re.match(r"^-[a-zA-Z]+$", w) and "d" in w)
                for w in words[i + 1:]):
            yield {"kind": "run", "context": context}


def state_path(session):
    safe = re.sub(r"[^A-Za-z0-9_.-]", "_", session or "unknown")
    return os.path.join(STATE_DIR, safe + ".json")


def load(session):
    try:
        with open(state_path(session)) as fh:
            return json.load(fh)
    except (OSError, ValueError):
        return {"keep": False, "stacks": [], "containers": []}


def save(session, state):
    os.makedirs(STATE_DIR, mode=0o700, exist_ok=True)
    tmp = state_path(session) + ".tmp"
    with open(tmp, "w") as fh:
        json.dump(state, fh, indent=1)
    os.replace(tmp, state_path(session))


def stack_key(call):
    return [call["cwd"], call["context"], call["env"], call["args"]]


def record(payload):
    command = (payload.get("tool_input") or {}).get("command") or ""
    session = payload.get("session_id")
    if not command or not session:
        return
    state = load(session)
    changed = False
    if re.search(r"stack_cleanup\.py\s+--keep\b", command):
        state["keep"] = True
        changed = True
    response = payload.get("tool_response") or {}
    stdout = response.get("stdout", "") if isinstance(response, dict) else str(response)
    for call in invocations(command, payload.get("cwd")):
        if call["kind"] == "run":
            for cid in CONTAINER_ID.findall(stdout or ""):
                entry = {"id": cid, "context": call["context"]}
                if entry not in state["containers"]:
                    state["containers"].append(entry)
                    changed = True
            continue
        if call["cwd"] is None:
            continue
        key = stack_key(call)
        known = [s for s in state["stacks"] if stack_key(s) == key]
        if call["sub"] in UP_SUBCOMMANDS and not known:
            state["stacks"].append({k: call[k] for k in ("cwd", "context", "env", "args")})
            changed = True
        elif call["sub"] == "down" and known:
            state["stacks"] = [s for s in state["stacks"] if stack_key(s) != key]
            changed = True
    if changed:
        save(session, state)


def docker_base(context):
    return ["docker"] + (["--context", context] if context else [])


def launch(argv, cwd, env, log):
    full_env = dict(os.environ)
    full_env.update(env or {})
    try:
        subprocess.Popen(argv, cwd=cwd, env=full_env, stdin=subprocess.DEVNULL,
                         stdout=log, stderr=log, start_new_session=True)
        return True
    except OSError as exc:
        log.write(f"failed: {argv}: {exc}\n".encode())
        return False


def prune():
    now = time.time()
    try:
        names = os.listdir(STATE_DIR)
    except OSError:
        return
    for name in names:
        path = os.path.join(STATE_DIR, name)
        if name.endswith(".json") and now - os.path.getmtime(path) > PRUNE_AFTER:
            try:
                os.remove(path)
            except OSError:
                pass


def teardown(payload):
    session = payload.get("session_id")
    path = state_path(session)
    if not session or not os.path.exists(path):
        prune()
        return
    state = load(session)
    if state.get("keep") or os.environ.get("CLAUDE_KEEP_STACKS") == "1":
        os.remove(path)
        prune()
        return
    os.makedirs(STATE_DIR, mode=0o700, exist_ok=True)
    stopped = []
    with open(os.path.join(STATE_DIR, "cleanup.log"), "ab") as log:
        log.write(f"--- {time.strftime('%Y-%m-%dT%H:%M:%S%z')} session {session}\n".encode())
        for stack in state.get("stacks", []):
            if not os.path.isdir(stack["cwd"]):
                log.write(f"skip, directory gone: {stack['cwd']}\n".encode())
                continue
            argv = docker_base(stack["context"]) + ["compose"] + stack["args"] + [
                "down", "--remove-orphans"]
            log.write(f"{stack['cwd']}: {shlex.join(argv)}\n".encode())
            if launch(argv, stack["cwd"], stack["env"], log):
                stopped.append(stack["cwd"])
        for container in state.get("containers", []):
            argv = docker_base(container["context"]) + ["rm", "-f", container["id"]]
            log.write(f"{shlex.join(argv)}\n".encode())
            if launch(argv, "/", {}, log):
                stopped.append(container["id"][:12])
    os.remove(path)
    prune()
    if stopped:
        print(f"stack cleanup: stopping {len(stopped)} stack(s) this session started",
              file=sys.stderr)


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else ""
    if mode == "--keep":
        print("Stacks started in this session will be left running at session end.")
        return 0
    if mode == "--list":
        try:
            names = sorted(os.listdir(STATE_DIR))
        except OSError:
            names = []
        for name in names:
            if name.endswith(".json"):
                with open(os.path.join(STATE_DIR, name)) as fh:
                    print(name[:-5], fh.read())
        return 0
    if mode not in ("--record", "--teardown"):
        print(__doc__, file=sys.stderr)
        return 2
    try:
        payload = json.load(sys.stdin)
    except ValueError:
        return 0
    try:
        (record if mode == "--record" else teardown)(payload)
    except Exception as exc:  # a broken hook must never block the session
        print(f"stack_cleanup: {exc}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
