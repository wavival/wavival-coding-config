# Roadmap

Pending work on this repository and on the workstation setup it documents.
A closed item is deleted (its history stays in git and the pull requests).

## Contents

<!-- toc -->
- [Pending](#pending)
<!-- tocstop -->

## Pending

- [ ] **Find why `review / Claude Code Review` fails on every PR.** Since
  2026-12-12 it fails in about 30 ms with cost 0 and no message, in this repo
  and in `lumina-w/w-ui`. Ruled out: the model (`claude-sonnet-5` and
  `claude-sonnet-5-5` both answer), the plugin install and the OAuth token
  (rotated many times). `claude-code-action@v1` is a floating tag and v1.0.298
  was released right before the first failure. The caller now uses
  `lumina-w/agents` `@v6.1.2`, whose "Explain a review that failed before
  starting" step prints the real cause; read it on the first PR that does not
  change the workflow. If the action is the cause, pin it to v1.0.297 in
  `lumina-w/agents`. The check is not required, so nothing is blocked meanwhile.
- [ ] **Describe the file naming guard in the global instructions.**
  `claude/hooks/guard_file_naming.py` (#117, #119) is registered and documented
  in the README, but `claude/CLAUDE.md` does not mention it, so the model only
  learns the rule when a call is denied. `claude/CLAUDE.md` is a byte copy of
  `docs/claude-instructions.md` in `lumina-w/engineering-standards`: add the
  text there first, then copy it here with `./check-instructions.sh`.
- [ ] **New hooks do not reach an existing live `settings.json`.** `restore.sh`
  copies `claude/settings.json` only when it is missing, and `--settings`
  replaces the whole live file (losing the machine's own `env`, such as
  `GH_CONFIG_DIR`). A hook added to `claude/settings.json` has to be
  registered by hand in `~/.claude/settings.json` on every machine. Add a
  mode that merges the `hooks` block of the repo copy into the live file and
  leaves every other key alone.
- [ ] **Agent token for the owner's personal repositories.** Claude Code
  sessions use the `luminaw-agents` App token of the `lumina-w` installation
  (`GH_CONFIG_DIR`), which gets a 403 on `wavival/*` repositories such as this
  one and `gmail-multi-mcp` (its merged branch cleanup cannot fetch). The App
  is installed on the `wavival` account and `token.sh wavival` mints that
  token, but nothing selects it: each push needs the token passed by hand.
  Pick the token by repository owner (a git credential helper and a `gh`
  wrapper keyed on the remote's owner), and document it in "Workstation
  access model".
- [ ] **Own Google OAuth client for the `gdrive:` rclone remote.** The remote
  uses rclone's shared client ID, which rclone retires during 2026; after
  that the `~/gDrive` mount (`rclone-gdrive.service`) and every `rclone` call
  to Drive stop working. Create a client ID in Google Cloud
  (rclone docs, "Making your own client_id"), run `rclone config` to set it on
  the remote, and list the step in "Workstation tools".
