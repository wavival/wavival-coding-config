# wavival-coding-config

Versioned backup of wavival's personal, user-level Claude Code configuration
(`~/.claude/`), so it survives a machine change and every change to it goes
through a reviewed PR.

It is installed once per machine and applies to every repo opened on that
machine, whatever its owner or branching model.

## What this repo is not

- **Not the git convention of the Lúmina W product repos.** The
  `dev -> stg -> main` flow, the commit format and the scopes of the product
  repos belong to [`@lumina-w/dev-standards`](https://github.com/lumina-w/dev-standards),
  installed inside each product repo. This repo does not own those rules and
  is not the place to change them.
- **Not the shared CI.** The organization's shared workflows live in
  [`lumina-w/engineering-standards`](https://github.com/lumina-w/engineering-standards);
  this repo only calls them (see [CI, auto-merge and the daily sync](#ci-auto-merge-and-the-daily-sync)).
- **Not a credential store.** No tokens, OAuth files, history or
  machine-specific approvals are tracked (see [What is left out](#what-is-left-out-on-purpose-and-why)).

What is still here and does know about `dev -> stg -> main`, and why:

- `claude/hooks/guard_branch_scoped_git.sh` enforces the owner's merge
  policy in every repo, dev-standards or not: no push or merge into
  `main`/`stg`, PRs into `main` only from `stg`, and only the owner merges
  into `stg` and `main` of a flow repo. dev-standards' own hooks still run
  next to it in the repos that install them.
- `claude/CLAUDE.md` has the "Git: dev/stg/main flow" and "Git: main-only
  repos" sections that describe the same policy to the model.

## Name and location

One convention, used everywhere: **the repo is cloned to
`~/Projects/wavival/platform/wavival-coding-config`, the same name it has on GitHub.**

- The scripts do not hardcode that path. `restore.sh` and `sync-settings.sh`
  resolve the repo from their own location, so they work from any clone.
- `restore.sh` records the clone's path in `~/.claude/.wavival-coding-config`,
  and the skill symlinks point to wherever the clone was when it ran. After
  moving or renaming the clone, re-run `restore.sh` from the new location.
- Personal code lives under `~/Projects/<owner>/`, never loose in `~/`, so the
  clone sits under `platform/` with the rest of wavival's tooling.
- Older machines may still have the clone at `~/wavival-coding-config` (the
  previous location) or `~/lumina-w-dotfiles` (the repo's previous name). It
  keeps working there. To switch to the convention:
  `mv <old-clone> ~/Projects/wavival/platform/wavival-coding-config && ~/Projects/wavival/platform/wavival-coding-config/restore.sh`.
  `restore.sh` replaces the old links with copies and relinks the skills.
- The backup folder `~/.claude-dotfiles-backup/` keeps its old name on
  purpose, so backups made before the rename stay in the same place.

## What is tracked

| Path in this repo | Restored to | How |
|---|---|---|
| `claude/CLAUDE.md` | `~/.claude/CLAUDE.md` | **copy** of the committed file |
| `claude/hooks/` (12 hooks, `lib/`, `tests/`) | `~/.claude/hooks/` | **copy** of the committed directory |
| `claude/skills/docs-sync/` | `~/.claude/skills/docs-sync/` | symlink (one per skill) |
| `claude/settings.json` | `~/.claude/settings.json` | **copy**, only when missing (or with `--settings`) |
| `restore.sh` | n/a | installs everything above |
| `claude/CLAUDE.md` | `~/.codex/AGENTS.md`, `~/.config/opencode/AGENTS.md`, `~/.gemini/GEMINI.md` | copy, by `install-agent-instructions.sh` |
| `install-agent-instructions.sh` | n/a | gives Codex, OpenCode and Antigravity the same global instructions as Claude Code |
| `sync-settings.sh` | n/a | diffs the live `settings.json` against the copy here |
| `check-instructions.sh` | n/a | checks `claude/CLAUDE.md` against the copy in engineering-standards, or updates it |
| `.github/workflows/` | n/a | CI, auto-merge and the daily instructions sync (see [CI, auto-merge and the daily sync](#ci-auto-merge-and-the-daily-sync)) |
| `.commitlintrc.json` | n/a | commitlint config for the shared commit and PR title checks |
| `organize-home/` | `~/.local/share/organize-home/`, `~/.config/systemd/user/` | **copy**, by `organize-home/install.sh` (see [`organize-home/`](#organize-home-weekly-home-organization)) |
| `CLAUDE.md` (repo root) | n/a | instructions for working on this repo, not restored |
| `docs/roadmap.md` | n/a | pending work on this repo and the workstation setup |

`.gitignore` is a whitelist: everything not listed in it is ignored, and
`*.local.json`, `*.bak`, `*.tmp` and Python bytecode are ignored even inside
tracked directories. A new file is only tracked after it is added to the
whitelist.

## What each piece does

### `claude/CLAUDE.md`: global instructions

Loaded by Claude Code in every session on the machine. A repo's own
`CLAUDE.md` takes precedence over it. Repos under `~/Projects/fluidattacks/`
are excluded from all of it. It covers:

- Language: chat in Spanish, everything written into a repo in English
  (except end-user copy, which follows the project).
- No em dashes anywhere.
- Response style and code comment rules.
- Git: one branch per task, where a task is everything asked in one request
  (one single PR for all of it), branch naming, never committing on the
  default branch.
- Git: the dev/stg/main flow for repos that use it (the fallback described
  above), issue labels and issue templates.
- Git: collision checks before every commit and every push.
- Git: push and one single PR per repo only when the owner authorizes it; you never merge.
- Commit message and PR body conventions, testing, docs upkeep with the
  `docs-sync` skill, and bootstrapping a per-project `CLAUDE.md`.

### `claude/settings.json`: global settings

- `permissions.allow`: generic rules only. Everything tied to a project, an
  employer, a machine, an email or a credential was pruned before it was
  versioned; Claude Code asks again when it needs a rule that is not here.
- `hooks`: registers every hook below. `PreToolUse` on `Bash` for the
  guards (plus `Write` for the file naming guard), `Stop` for the docs reminder, and `SessionStart`,
  `UserPromptSubmit` and `PostToolUse` (after `gh pr merge`) for the merged
  branch cleanup, and `PostToolUse` on `Bash` plus `SessionEnd` for the stack
  cleanup. Project-specific hooks (such as a `SessionStart` that pulls
  one project's docs) stay out of this copy; register them in that project's
  own `.claude/settings.json`.
- `permissions.ask`: the web testing tools from the table in
  [Workstation tools](#workstation-tools), plus `curl -X` calls to
  `api.vercel.com`, which change live Vercel state.
- `enabledPlugins`: the plugins to reinstall on a new machine.
  `extraKnownMarketplaces` declares the third-party marketplaces some of them
  come from (`openai-codex`, `better-claude`, `claude-code-warp`), so `/plugin`
  can find them on a fresh install. Marketplaces installed from a local
  directory are left out: their path only exists on one machine.
- `env`: two `url.https://github.com/.insteadOf` rules passed to git through
  `GIT_CONFIG_*`, so every git command an agent runs reaches GitHub over HTTPS
  even when a remote is written as SSH. Agents never use SSH (see
  [Workstation access model](#workstation-access-model)). A machine that gives
  agents their own GitHub identity sets `GH_CONFIG_DIR` in its live copy only.
- `outputStyle` (`Concise`) and `autoUpdatesChannel` (`latest`).
- `sandbox`: Bash runs sandboxed, except `docker compose`, `docker info`,
  `docker ps` and `docker network`, which need the Docker socket the sandbox
  blocks (every container runs in Docker). `network.allowedDomains` lets
  sandboxed `git fetch` and `gh` reach `github.com` and `api.github.com`.
  Exclusions match the command text: a command with a `VAR=value` prefix
  stays sandboxed, so pass values through `--env-file` instead.
- `model`, `theme`, notification flags and `autoMode`.
- `autoMode.environment` describes the owner's workstation: the `lumina-w` org
  and the `wavival` account as trusted sources, WSL2 with Docker Desktop, HTTPS
  only, the repos under `~/Projects/luminaw/` and `~/Projects/wavival/` as
  trusted, and `.env` files and prod compose files as sensitive. Adjust it on
  a machine that differs.

### `claude/hooks/guard_branch_scoped_git.sh`: branch guard

`PreToolUse` hook on `Bash`, registered three times in `settings.json`: for
`git *` commands (10 s timeout), every `Bash` command with no `if` filter
(15 s, so a merge inside a loop, a subshell or after `cd x &&` is still
seen) and `gh pr create*` (10 s). Needs `jq` and `git`; the `gh pr` rules also use `gh`. It applies in
every repo, including the ones with dev-standards installed.

A **flow repo** has a `dev` or `stg` branch (`dev -> stg -> main`); a
**main-only repo** has neither, and `main` is its integration branch. The
rules:

| Rule | Decision |
|---|---|
| `git stash` (except `list` and `show`) | ask |
| `git checkout` / `git switch` that changes branch (`-b`, `-c` and `--` do not count) | ask |
| `git reset --hard`, `--merge` or `--keep` | ask |
| `git branch -d` / `-D`, `git worktree remove` | ask |
| `git push --all` or `--mirror` | deny |
| `git push` whose destination is `main` or `stg` (explicit refspec, or no refspec while on `main`/`stg`) | deny |
| `git merge` while on `main` or `stg` (except `--abort`) | deny |
| New branch (`checkout -b`, `switch -c`, `branch <name>`, `worktree add -b`) while other worktrees exist | ask, listing them |
| New branch that does not start from `dev`, only in repos that have a `dev` branch | ask |
| `git commit` while other worktrees exist | ask, listing them |
| `gh pr create --base main` from any head but `stg`, or `--base stg` from any head but `dev`, in a flow repo | deny |
| A merge into `stg`, or into `main` of a flow repo, by any path: `gh pr merge` anywhere in the command, or `gh api .../pulls/N/merge` (base and branches looked up on GitHub) | deny |
| A merge whose base or repo kind cannot be looked up: a variable PR or repo (`gh pr merge $p` in a loop), a failed lookup, or the GraphQL `mergePullRequest` / `enablePullRequestAutoMerge` mutations | ask |

A `gh pr merge` into `main` of a main-only repo passes: Claude may merge
there. `git push`, `git merge` and `gh pr` arguments are read only up to the
first `;`, `&` or `|`, so a chained command does not count as part of them;
every `gh pr merge` in a command is checked on its own.

"ask" means Claude Code shows a confirmation prompt with the reason; "deny"
blocks the command. The reasons are written in Spanish, the chat language.

Tests: `bash claude/hooks/tests/test_guard_branch_scoped_git.sh` feeds the
hook payloads against a throwaway repo; nothing is pushed or merged.

### The other guards (`PreToolUse` on `Bash`)

Each one reads the command Claude Code is about to run (chained commands,
`bash -c`, `git -C`, `cd` and quoting are resolved by `lib/invocations.py`)
and denies it with a reason in Spanish. The header of each script documents
its exact rules.

| Hook | Denies |
|---|---|
| `guard_commit_format.sh` | a `git commit -m` whose message is not Conventional Commits with a mandatory scope (format in `lib/commit_subject.sh`) |
| `guard_branch_name_format.sh` | creating or renaming a branch to a name that is not `<type>/<kebab-case>` (`feature`, `fix`, `chore`, `refactor`, `docs`, `test`, `security`) |
| `guard_no_claude_branch_push.sh` | any push to a `claude/*` branch |
| `guard_no_emdash.sh` | a commit whose added lines or message contain an em dash (`lib/emdash.py`) |
| `guard_push_collision.sh` | a push whose branch conflicts with the default branch or the remote, after a `git fetch --all --prune` |
| `guard_no_duplicate_checkout.py` | a second folder with a repo's code: `git worktree add` outside `<repo>/.agents/worktrees/`, a `git clone` of a repo that already has a checkout next to the destination (same `origin`), or a recursive `cp`, `rsync` or `ditto` of a checkout. One folder per repo; parallel work goes in worktrees inside it |

### `claude/hooks/guard_file_naming.py`: personal file names

`PreToolUse` hook on `Write` and `Bash`. Denies, with a suggested name, a file
or folder created under the personal folders of `$HOME` (`A`, `Downloads`,
`Desktop`, `Documents`, `Pictures`, `Music`, `Videos`, and files directly in
`$HOME`) or sent to a `gdrive:` rclone destination when its name breaks the
`file-naming-convention` skill: not kebab-case, longer than 60 characters
without the extension, a `dd-mm-yyyy` or `dd-mm-yy` date instead of
`yyyy-mm-dd`, or a `final`/`copia`/`copy` variant instead of `-2`. Bash calls
checked: `mv`/`cp` destinations, `mkdir`, `touch`, `>`/`>>` targets and
`rclone copyto/moveto`. Repos (such as `~/Projects`), dotfiles and temp paths
are never checked, and an unparseable payload or command is allowed.
Tests: `bash claude/hooks/tests/test_guard_file_naming.sh` (fake `$HOME`).

### `claude/hooks/update_config.sh`: keeps this clone on the latest main

`SessionStart` hook (40 s timeout). At most once every 12 hours (stamp in the
clone's git dir) it runs `git pull --ff-only origin main` on this clone, so
what the daily sync and other PRs merge reaches `~/.claude`. Running from the
copy in `~/.claude/hooks/`, it finds the clone through
`~/.claude/.wavival-coding-config`. When the pull changed `claude/CLAUDE.md` or
`claude/hooks/`, it runs `restore.sh` to refresh the copies, and when
`claude/CLAUDE.md` changed it also runs `install-agent-instructions.sh` for
the other agents. It only acts when
the clone is on `main` with no uncommitted changes; otherwise it says why on
stderr and leaves it alone. When `claude/settings.json` changed it only says
so: apply it with `restore.sh --settings`. `--force` skips the throttle; `CLAUDE_CONFIG_UPDATE=0`
disables it.

### `claude/hooks/cleanup_merged_branches.py`: merged branch cleanup

Deletes local branches, remote branches and worktrees whose work is already
merged into the integration branch (`dev`, or the default branch). Runs on
`SessionStart` and `UserPromptSubmit` (at most once every 12 hours per repo)
and right after `gh pr merge`. Never deletes unmerged work, dirty or locked
worktrees, or protected branches. Manual run and options are in its header.

### `claude/hooks/stack_cleanup.py`: stack cleanup at session end

Backstop for the rule "Local servers and containers are stopped when the work
ends". `PostToolUse` on `Bash` records, per session, each `docker compose ...
up|run|start|create|watch` (directory, context, `-f`, `-p`,
`--project-directory`, `--env-file`, `--profile`) and each container printed
by `docker run -d`; a matching `compose down` drops the record. On
`SessionEnd` it runs `docker compose <same options> down --remove-orphans`
(never `-v`) and `docker rm -f` for those, detached, logging to
`~/.claude/state/stack-cleanup/cleanup.log`. Stacks started by hand or by
other sessions are never touched. To leave this session's stacks up, the
agent runs `python3 ~/.claude/hooks/stack_cleanup.py --keep` (only when the
owner asks); `CLAUDE_KEEP_STACKS=1` disables the teardown. `--list` shows the
records. Processes detached with `nohup` or `setsid` are not tracked.

### `claude/hooks/tests/`

One script per hook, each run with `bash`. They feed payloads to the hook
against throwaway repos; nothing reaches a real remote.

### `claude/hooks/docs_sync_reminder.py`: docs reminder

`Stop` hook (15 s timeout). At the end of a turn it reads the session
transcript and, if the session edited files that usually make docs stale
(dependencies, migrations, models, routes, env, CI, commands) and edited no
doc, it blocks the stop once and asks the model to run the `docs-sync` skill.
It imports its patterns from the skill's `docs_scan.py`, so there is one
definition of what counts as a doc and as a signal. It does nothing if the
skill is not installed, in fluidattacks repos, or when the stop was already
triggered by a hook.

### `claude/skills/docs-sync/`: the only custom skill

Keeps a repo's own docs (`CLAUDE.md`, README, `docs/`, `.env.example`) true
after a change: it finds the claims a change made false and fixes only those.
It does not create files, changelogs or "what's new" sections.
`scripts/docs_scan.py` lists what changed and which docs could describe it.
The skill text is in Spanish.

There were no custom slash commands or subagents when this repo was created.

### `organize-home/`: weekly home organization

A systemd user timer (`organize-home.timer`, Sundays 09:00 `America/Bogota`,
`Persistent=true` so a missed run happens at the next boot) starts
`organize-home.sh`, which runs a headless Claude Code session (`claude -p`)
with `prompt.md` from `$HOME`. The session classifies `Downloads`, `Desktop`,
`Documents`, `Music`, `Videos`, loose files in `$HOME` and `~/A`
into the folders of the `gdrive:` rclone remote (never `~/Pictures`,
folders starred in Nautilus or items starred in Drive, which stay as they are), so every piece of data lives
once, in Drive:

- compares by MD5: a local file already in Drive is deleted locally; anything
  else is uploaded to the Drive folder it belongs to, renamed to the
  `file-naming-convention` skill, verified, and then deleted locally;
- moves what it cannot classify to `~/A/por-clasificar/` and retries it every
  week;
- deletes local duplicates, installers already installed and broken files;
- sends duplicates inside Drive (same MD5 in two paths) to the Drive trash,
  keeping the best placed copy, and only reports older versions;
- reviews the whole Drive every week: renames folders and files that break
  the naming convention and moves misplaced files to the right folder;
- never touches `~/Projects`: the run's `permissions.deny` blocks reading and
  editing there and any Bash command that names it (checked with a headless
  session: listing, reading, globbing, `touch`, `Write` and `cd` all refused);
- never touches private keys, `.env` files, credentials, `A/sensitive`,
  dotfiles or git repos;
- writes a Spanish report to `~/A/docs/reportes-organizacion/`.

Tools are limited with `--allowedTools`; `--dry-run` also disallows `mv`,
`rm`, `Edit` and every rclone write, so it only writes the report. Logs (one
JSON event per step) go to `~/.local/state/organize-home/`, and a desktop notification names the report.
Install or update with `organize-home/install.sh` (copies, then enables the
timer); run once by hand with `~/.local/share/organize-home/organize-home.sh [--dry-run]`.

### `restore.sh`

Installs everything in `claude/` into `~/.claude/`:

- `CLAUDE.md` and `hooks/`: copies of the committed tree (`HEAD`), not
  symlinks. The Claude Code sandbox removes symlinks into its protected
  paths when a sandboxed command ends, which left sessions without
  instructions and hooks. `~/.claude/.wavival-coding-config` records the
  clone and the commit copied.
- Each folder under `claude/skills/`: its own symlink, so
  `~/.claude/skills/synced/` (managed by Claude) is never touched.
- `settings.json`: copied with mode 600 when missing. One that differs is
  left alone and reported; `--settings` replaces it.

It never loses local work. A destination is replaced without a backup only
when it is a symlink or an unmodified copy of the previous commit; anything
else is moved to `~/.claude-dotfiles-backup/<timestamp>/` first, with the same
relative layout. Identical copies and links that already point at this repo
are left alone, so re-running it is safe. `--dry-run`
(`-n`) prints what it would do and touches nothing.

### `install-agent-instructions.sh`

Every coding agent on the machine follows the same global instructions:
Claude Code, Codex, OpenCode, Antigravity (`agy`) or any other. Each tool
reads its own user-level rules file, so this script copies `claude/CLAUDE.md`
to each one:

| Agent | Destination |
|---|---|
| Codex | `~/.codex/AGENTS.md` |
| OpenCode | `~/.config/opencode/AGENTS.md` |
| Antigravity (`agy`) | `~/.gemini/GEMINI.md` |

They are copies, not symlinks, so a tool that drops or refuses links outside
its own folder still reads them. A destination that is already identical is
left alone; anything else is moved to
`~/.claude-dotfiles-backup/<timestamp>/agents/` first. `--dry-run` (`-n`)
prints what it would do. `claude/hooks/update_config.sh` re-runs it when a
pull changes `claude/CLAUDE.md`. A new
agent gets its rules file added to `DESTS` in the script and to the table
above, never a separate hand-written profile, which drifts from the rules
(Codex had one until 2026-12-08, and with it cloned repos into
`~/Documents/ChatGPT` instead of using `.agents/worktrees/`).

Antigravity cuts a rules file at 24 KB, so `claude/CLAUDE.md` has to stay
under that size.

### `check-instructions.sh`

Read-only. `lumina-w/engineering-standards` keeps the same global
instructions in `docs/claude-instructions.md`, which the `lumina-w/agents` dev
and QA agents read in CI: a short CI preamble, a marker line, then a
byte-for-byte copy of `claude/CLAUDE.md`. This script fetches that file from
`main` with `gh` (or reads a local path given as the first argument) and
compares the part below the marker with `claude/CLAUDE.md`. Exit status: 0
identical, 1 different (diff printed), 2 error. With `--update` as the first
argument it overwrites `claude/CLAUDE.md` with the standards text instead. A rule changes in
engineering-standards first and is then copied here, so the agents in CI and
every local session follow the same text.

### `sync-settings.sh`

Read-only. Normalizes both files (re-indented JSON, this machine's `$HOME`
written as `$HOME`) and prints the diff between `claude/settings.json` and the
live `~/.claude/settings.json` (or a path passed as the first argument).
Exit status: 0 identical, 1 different, 2 error. It warns about new lines that
look sensitive or machine-specific (emails, absolute paths, tokens). It never
writes anything.

## Workstation access model

Personal to wavival's machines, not part of engineering-standards.

**Accounts.** `wavival` is the only admin (`wheel`: sudo and polkit) and owns
everything under its home. Any other account (for example `guest`) has no
`wheel` and no `docker` group and cannot enter the home.

**Home.** The home is `700` and nothing the user owns under it carries group
or other permissions (`chmod -R go-rwx ~`, skipping
`~/.local/share/docker`, whose files belong to the rootless subuids).
`~/.bashrc` sets `umask 077` so new files stay private. Code lives under
`~/Projects/<owner>/`, never loose in the home.

**Docker runs without a root daemon.** The system `docker.service` and
`docker.socket` are disabled and the `docker` group is empty: membership in it
equals root. The default engine is Docker Desktop
([Fedora install guide](https://docs.docker.com/desktop/setup/install/linux/fedora/)):
it runs as the user service `docker-desktop.service`, inside a KVM virtual
machine, and the CLI reaches it through the context `desktop-linux`
(`docker context use desktop-linux`, socket `~/.docker/desktop/docker.sock`).
`~/.bashrc` must not export `DOCKER_HOST`, because that variable overrides the
selected context. The earlier rootless daemon
(`dockerd-rootless-setuptool.sh install`, `loginctl enable-linger wavival`,
context `rootless`, socket `/run/user/1000/docker.sock`) stays installed as a
fallback: select it per command with `docker --context rootless`.

**Agents.** AI agents (Claude Code and others) run as `wavival`, so Unix
permissions do not limit them; the Claude Code sandbox does. They write only
inside the project they work in, and they never use SSH: they reach GitHub
through the API over HTTPS with their own tokens. Only the owner uses SSH.
So `claude/settings.json` denies them reading `~/.ssh`, `~/.cloudflared`,
`~/.railway`, `~/.git-credentials` and `~/.netrc` (a `Read` deny rule also
covers sandboxed Bash). `~/.npmrc` (GitHub Packages token for
`@lumina-w/w-ui` installs), `~/.docker` and `~/.config/gh` stay readable on
purpose: installs and the Docker CLI need them.

## Workstation tools

What wavival uses on this machine, so every agent knows what is available
and what it may touch. Tools that check code (secret scanning, SAST,
dependency audit, Dockerfile and shell lint) belong to each repo through
engineering-standards, not here.

Install sources: Fedora repositories first, otherwise Flathub or the
project's official GitHub release with its checksum verified, never
`curl | bash`. Release binaries go to `~/.local/bin`.

| Area | Tool | Source | Agents |
|---|---|---|---|
| Base | git, `gh`, Docker Desktop (context `desktop-linux`; rootless daemon as fallback), Podman, VS Code, DBeaver, Bruno, tmux, fzf, ripgrep, fd, bat, jq | Fedora / vendor | Use freely |
| Runtimes | Node via `fnm` (20, 22, 24) with pnpm, Python with `uv`, Java, `psql`, `redis-cli`, `sqlite3` | Fedora / vendor | Use freely; in repos the runtime is the container's |
| Utilities | `yq` (mikefarah, not Fedora's Python `yq`), `httpie`, `direnv`, `act` | GitHub release / Fedora | Use freely; `direnv allow` only on a repo the owner works in |
| Local HTTPS | `mkcert` | Fedora | May issue certificates; never read the CA key in `~/.local/share/mkcert` |
| Secrets | Bitwarden (Firefox extension and `bw` CLI), `sops` + `age` | GitHub release / Fedora | Denied: no `bw`, no `sops` decrypt, no reading the `age` keys |
| Web testing | OWASP ZAP (`org.zaproxy.ZAP`), `ffuf`, `sqlmap` | Flathub / GitHub release / PyPI via `uv tool install` | Ask first, and only against `localhost` or the owner's stg, never third-party hosts |
| Host audit | `lynis`, `ssh-audit`, `nmap`, Wireshark | Fedora | Read-only audits of this machine and the owner's VPS |
| Agents | Claude Code, Codex, opencode, Copilot CLI, Ollama | Vendor | n/a |

`claude/settings.json` enforces the denied and ask-first rows with
`permissions.deny` and `permissions.ask`.

## Restore on a new machine

```bash
git clone <repo-url> ~/Projects/wavival/platform/wavival-coding-config
~/Projects/wavival/platform/wavival-coding-config/restore.sh --dry-run   # review what would happen
~/Projects/wavival/platform/wavival-coding-config/restore.sh
~/Projects/wavival/platform/wavival-coding-config/install-agent-instructions.sh
```

Then:

1. Restart Claude Code.
2. Authenticate again: credentials are not stored here.
3. Reinstall any plugin that did not come back on its own (`/plugin`).
4. Adjust `autoMode.environment` in `~/.claude/settings.json` if this machine
   differs from the owner's WSL2 workstation.
5. Install `jq`, which the branch guard needs.

### If `~/.claude/` already has content

Only `CLAUDE.md`, `hooks/`, `skills/<name>/` and `settings.json` are touched.
Whatever is at those paths is moved to `~/.claude-dotfiles-backup/<timestamp>/`
first. The rest of `~/.claude/`, including `skills/synced/`, stays where it
is. To undo, remove what `restore.sh` installed and move the backed-up files back.

### Manual restore (what `restore.sh` does)

```bash
BACKUP=~/.claude-dotfiles-backup/$(date +%Y%m%d-%H%M%S)
mkdir -p ~/.claude/skills
for f in CLAUDE.md hooks skills/docs-sync settings.json; do
  if [ -e ~/.claude/"$f" ] || [ -L ~/.claude/"$f" ]; then
    mkdir -p "$BACKUP/$(dirname "$f")"
    mv ~/.claude/"$f" "$BACKUP/$f"
  fi
done

cp ~/Projects/wavival/platform/wavival-coding-config/claude/CLAUDE.md ~/.claude/CLAUDE.md
cp -a ~/Projects/wavival/platform/wavival-coding-config/claude/hooks ~/.claude/hooks
printf 'repo=%s\ncommit=%s\n' ~/Projects/wavival/platform/wavival-coding-config \
  "$(git -C ~/Projects/wavival/platform/wavival-coding-config rev-parse HEAD)" >~/.claude/.wavival-coding-config
ln -s ~/Projects/wavival/platform/wavival-coding-config/claude/skills/docs-sync ~/.claude/skills/docs-sync
install -m 600 ~/Projects/wavival/platform/wavival-coding-config/claude/settings.json ~/.claude/settings.json
```

## What is left out on purpose, and why

| Left out | Why |
|---|---|
| `settings.local.json` | Per-machine by design. It holds approvals, identities and absolute paths of the machine it came from. See the warning below. |
| `.credentials.json`, `~/.claude.json` | OAuth tokens for Claude and every MCP server, plus account and machine identity. Never store these in a repo. |
| `history.jsonl`, `projects/`, `sessions/`, `session-env/`, `file-history/`, `paste-cache/`, `shell-snapshots/`, `backups/`, `cache/` | Conversation transcripts and runtime state. They can contain pasted secrets and are huge. |
| `plans/` | Generated planning notes. They contain paths and details of specific projects. |
| `plugins/` | Installed plugin code and marketplace caches. Reproducible: the plugins are declared in `settings.json` (`enabledPlugins`). |
| `skills/synced/` | Skills that Claude syncs from the account. They are not versioned here. |
| `CLAUDE.md.bak` and other `*.bak` | Stale copies. |

> **Warning about `settings.local.json`:** it is not in this repo and must
> never be copied from another machine. Review or regenerate it by hand on each
> new machine. A copied file can carry approvals you never gave here and paths
> that do not exist. Claude Code recreates it as you approve prompts.

## `settings.json` is a copy, not a link

Claude Code writes to `settings.json` whenever you approve "always allow".
Through a symlink those entries, with their absolute paths and any emails,
would land straight in this repo's working tree. A copy keeps them local until
you decide.

Nothing is rewritten when the copy is installed. Hook commands use a literal
`$HOME`, which the shell that runs them expands, and permission rules use
`~/`, the documented home-relative syntax.

To see what changed on this machine before committing:

```bash
~/Projects/wavival/platform/wavival-coding-config/sync-settings.sh
```

To adopt a change, edit `claude/settings.json` by hand, then review
`git diff`.

## CI, auto-merge and the daily sync

All three workflows run on GitHub-hosted runners (`ubuntu-latest`): the repo
is public, and the runner standard of engineering-standards keeps
self-hosted runners for private repos only. Fork pull requests from any
outside contributor need approval before their workflows run.

- `ci.yml`, on every PR into `main` and every push to it:
  - `verify`: syntax of every script, `settings.json` and
    `.commitlintrc.json`, every test in `claude/hooks/tests/`, a
    `restore.sh --dry-run` into a throwaway home, and
    `check-instructions.sh` against engineering-standards `main`.
  - `pr-title`, `commitlint` and `gitleaks`: the organization's shared
    workflows from engineering-standards, pinned to a commit of its `main`
    until a release tag contains them; commitlint extends
    `@lumina-w/dev-standards/commitlint` at `v0.10.0`.
- `automerge.yml` calls engineering-standards' `automerge-main.yml`, which
  arms merge-commit auto-merge on every ready PR into `main` from a branch of
  this repo with `PROMOTE_TOKEN` (the owner's token): `main` admits only that
  token and the `lumina-w-release` App (engineering-standards 0.25.0), so a
  merge armed with the workflow token is refused. GitHub merges it when the
  required checks pass, and the repo setting "Automatically delete head
  branches" deletes the branch. Only merge commits are allowed. Agents never
  merge or arm auto-merge themselves.
- `sync-instructions.yml`, daily at 06:00 Bogota time, on demand, and on the
  `engineering-standards-release` `repository_dispatch` event that
  engineering-standards' `propagate-release.yml` sends after every release: when
  `claude/CLAUDE.md` differs from the standards text, it runs
  `check-instructions.sh --update`, pushes the result to
  `chore/sync-global-instructions` and opens a PR, which auto-merge merges
  once CI passes. The `lumina-w-release` GitHub App pushes and opens it (org
  variable `RELEASE_APP_CLIENT_ID`, secret `RELEASE_APP_PRIVATE_KEY`): a PR
  opened with the workflow's own token would not start CI.

Required checks of `main` (branch protection): `verify`, the PR title check,
`commitlint` and `gitleaks`.

## Keeping the rest up to date

To change a global instruction, change `docs/claude-instructions.md` in
engineering-standards (below the marker), copy the same text to
`claude/CLAUDE.md` here, and run `./check-instructions.sh` before opening the
PR.

`skills/docs-sync/` is a symlink, so editing it in `~/.claude/` edits this
repo's working tree. `CLAUDE.md` and `hooks/` are copies: edit them here, on a
branch, open a PR, and the next `update_config.sh` run after the merge
refreshes `~/.claude`. An edit made in `~/.claude/` is saved to
`~/.claude-dotfiles-backup/` when the copy is next refreshed. A new skill under `~/.claude/skills/` is not picked up
automatically: move it into `claude/skills/`, add it to the `.gitignore`
whitelist if needed, and re-run `restore.sh`.

## Versioning

There are no tags or releases. `main` is the only version, and every change
reaches it through a PR that auto-merges once CI passes, never a direct push.
A machine is up to date when its clone is on the latest `main`, which
`update_config.sh` does on its own (refreshing the copies of `CLAUDE.md` and
`hooks/`), plus a `restore.sh --settings` run when `settings.json` changed or
a `restore.sh` run when a skill was added.

## Things to know

- `git push *`, `git config *` and `git merge *` are allowed in
  `settings.json`. The real barrier is the hooks: `guard_branch_scoped_git.sh`
  here, in every repo, plus the ones `@lumina-w/dev-standards` installs in
  each repo that has it. Do not restore `settings.json` without the hooks; `restore.sh`
  installs both together.
- The hooks need `jq`, `git` and `python3` on the `PATH`.
