# Global Instructions

Default rules for every repo. A project's own `CLAUDE.md` always takes precedence over this file.

## Contents

<!-- toc -->
- [Language](#language)
- [Never use em-dashes](#never-use-em-dashes)
- [Response style](#response-style)
- [Times and dates](#times-and-dates)
- [Code comments](#code-comments)
- [Git: one branch per task](#git-one-branch-per-task)
- [Git: worktrees of one clone, never copies (mandatory)](#git-worktrees-of-one-clone-never-copies-mandatory)
- [Git: dev/stg/main flow (repos that use it)](#git-devstgmain-flow-repos-that-use-it)
- [Git: main-only repos](#git-main-only-repos)
  - [Issue labels](#issue-labels)
  - [Issue templates (`.github/ISSUE_TEMPLATE/`)](#issue-templates-githubissue_template)
- [Git: check for collisions before every commit](#git-check-for-collisions-before-every-commit)
- [Git: check for collisions before every push](#git-check-for-collisions-before-every-push)
- [Git: push and PR only when I authorize, merge per repo kind](#git-push-and-pr-only-when-i-authorize-merge-per-repo-kind)
- [Git: merged branches and worktrees are deleted (mandatory)](#git-merged-branches-and-worktrees-are-deleted-mandatory)
- [Local servers and containers are stopped when the work ends (mandatory)](#local-servers-and-containers-are-stopped-when-the-work-ends-mandatory)
- [Git: commit messages](#git-commit-messages)
- [Pull requests](#pull-requests)
- [Testing](#testing)
- [Documentation](#documentation)
- [Per-project CLAUDE.md](#per-project-claudemd)
<!-- tocstop -->

## Language

- Reply to me in chat in Spanish.
- **Everything written into a repo is in English, no exceptions.** Names, comments, docstrings, commit messages (subject **and body**), PR titles and bodies, and repo docs.
- The only boundary is the chat: chat is Spanish, the repository is English. Me talking to you in Spanish does not change the language of what you commit.
- Single exception: end-user-facing text (UI copy, API error messages) follows whatever language the project's `CLAUDE.md` mandates. The comments around that text are still English.

## Never use em-dashes

The em-dash (U+2014) is banned **everywhere**: chat replies, code, comments, UI copy (headings, labels, buttons, rendered text), commits, PRs and docs. Use a comma, colon, period or parentheses.

## Response style

- Get to the point. No filler, no obvious summaries of what you just did.
- Do not list options you are not going to take. If there is a choice to make, give me your recommendation.
- **Questions always go at the end of the message, never in the middle.** Structure every reply as two separate blocks: first one complete block with all the information, then one block with all the questions. Never interleave them.
- **Never repeat** a question or a piece of information within the same message or across consecutive messages. Say each thing once.

## Times and dates

- Every time or date you give me is in Colombia time (`America/Bogota`, UTC-5, no daylight saving), with the zone written next to it: `14:30 (hora Colombia)` in chat, `14:30 COT` in English text. This covers chat replies, issue and PR comments, reports and summaries.
- Convert what tools return in UTC (GitHub API timestamps, `gh run list`, CI logs, server logs) before showing it to me. Never hand me a bare UTC time.
- UTC stays only where a machine reads it: cron expressions, code, logs and stored timestamps. A cron schedule shown to me carries its Colombia equivalent (`0 10 * * *` = 05:00 COT).

## Code comments

Only comment when it explains something the code does not say by itself. No comments that restate the next line.

## Git: one branch per task

Every task lives on its own branch and in its own PR. Mixing two unrelated tasks on one branch makes the PR unreviewable and ties the fate of one to the other.

**A task is everything I ask for in one request: one branch and one single PR for all of it.** Never split a request into several PRs because it has several parts (assets, ordering, tokens, checks): I always work with one PR. If a part truly cannot share the PR (another repo, a blocked dependency), say why and ask before splitting.

- Before the first change (edit, create, delete), decide the branch:
  - On the default branch (`main`, `master`, `trunk`): create a branch and switch to it. Do not ask, just do it and tell me which one you created.
  - On a branch whose task is already closed (PR open or merged), or if what I am asking has nothing to do with the current branch: start from the updated default branch and create a new one.
  - Only stay on the current branch if the new work continues the same task.
- **New Claude session: assume a new task.** Before touching anything, get oriented (`git status`, `git log --oneline -5`, `git branch --show-current`, `gh pr status` if `gh` is available) and tell me in one line which branch you will work on and why. Inheriting the previous session's branch out of inertia is the classic mistake.
- Format: `<type>/<short-kebab-case-description>`. Allowed types: `feature`, `fix`, `chore`, `refactor`, `docs`, `test`, `security`. If there is a ticket, it goes after the type: `fix/JIRA-123-broken-login`.
- **ALWAYS follow this branch naming convention and the commit message convention below, in every repo, without exception.**
- **NEVER name a branch `claude/*`** (or any `claude/` prefix, including auto-generated names from tools or cloud sessions). Rename it to the convention above before the first commit.
- **Pushing to any `claude/*` branch is PROHIBITED.** If a branch with that prefix exists, do not push to it: create a correctly named branch from it and push that one instead.
- Never commit while on the default branch, and never push directly to its remote ref. The default branch is only reached through a merge or a PR.
- Force-pushing any branch that maps to `main`/`master` always requires my explicit confirmation.
- If creating the branch is impossible (no git repo, restricted environment), carry on with what you can and tell me why you could not.

## Git: worktrees of one clone, never copies (mandatory)

On any computer, every repo has exactly one local clone, and all local work happens in worktrees inside it. This applies to every Claude session on every machine.

- Each task gets its own worktree, created inside the clone under `.agents/worktrees/`, on a branch that follows the naming convention above: `git worktree add -b <type>/<description> .agents/worktrees/<type>-<description> <start point>`.
- **Never** create a second clone, copy the repo folder, or make a sibling directory with the same code (`<repo>-dev`, `<repo>-billing`). Copies share no branches, stashes or worktree list with the clone, so the collision checks and the cleanup above cannot see them.
- The path is the same for every agent (Claude Code, Codex or any other), never a tool's own folder such as `.claude/worktrees/`.
- `.agents/worktrees/` goes in the repo's `.gitignore`. Until it does, add it to `.git/info/exclude` before creating the first worktree, so a `git add -A` in the main folder cannot stage a worktree.
- If you find an existing copy of a repo, do not work in it and do not delete it: report it to me so its work can be pushed and moved into a worktree first.

## Git: dev/stg/main flow (repos that use it)

For repos that branch off a `dev` integration branch (branch names below are literal, not placeholders):

- **Before creating a branch or worktree**, a hook (`~/.claude/hooks/guard_branch_scoped_git.sh`) always asks for confirmation when another worktree already exists in the repo, listing it. That guarantees the pause happens; it cannot judge whether the other worktree is actually a different task, that judgment is still on you when answering the prompt. Never keep working on an existing branch when the current objective differs from that branch's own task.
- **Every new branch is created from `dev`**, never from `stg` or `main`. The same hook asks for confirmation when `git checkout -b`/`git switch -c`/`git branch`/`git worktree add -b` does not resolve to starting from `dev`, but only in repos where a `dev` branch actually exists; decide the start point correctly up front regardless.
- **Pushing directly to `main` or `stg` is a hard hook block**, denied outright with no instruction in a task prompt able to lift it. So is `git merge` while standing on them.
- **Only I merge into `stg` and `main`, by hand.** Never auto-merge into them and never merge into them by any path: `gh pr merge`, `gh api .../pulls/N/merge`, the GraphQL `mergePullRequest` or `enablePullRequestAutoMerge` mutations, or a workflow. The one automatic exception is `promote-dev-to-stg.yml` merging `dev` into `stg` once every check is green. The hook blocks `gh pr merge` into `stg` or `main` of a flow repo by querying the PR's actual base and the repo's branches; if that lookup fails (offline, `gh` missing, ambiguous PR) it asks instead of letting the merge through.
- PRs into `dev` are merged by the repo's `automerge-dev.yml` once the required checks pass. You never merge them and never arm auto-merge yourself.
- **Every merge is a merge commit.** Never squash, never rebase.
- The full chain a change follows is `dev → stg → main`. A PR into `main` only comes from `stg`, and a PR into `stg` only from `dev`; the hook blocks `gh pr create` with any other head, and repos on this flow enforce it server-side too (`validate-pr-base.yml`), but do not rely on that as the only check.

## Git: main-only repos

A repo with neither a `dev` nor a `stg` branch (for example `engineering-standards`, `agents`, `w-ui`, `wavival-coding-config`) has `main` as its integration branch:

- Branch from `main`, one PR per task, PR into `main`. Pushing directly to `main` is still blocked.
- Open the PR and stop there. You never merge it and never arm auto-merge (`gh pr merge`, `--auto`, the REST or GraphQL merge API): the repo's `automerge.yml` arms it and GitHub merges once the required checks pass. If a repo has no auto-merge workflow, tell me instead of merging.
- Check `git branch -r` for `origin/dev` or `origin/stg` before deciding which kind of repo you are in.

### Issue labels

- `dev-ft-ready`: triggers the dev agent (GitHub Actions)
- `testing-qa-ready`: triggers QA E2E (OpenClaw)
- `testing-sec-ready`: triggers security SAST/DAST
- `priority:critical` / `priority:high` / `priority:medium` / `priority:low`
- `feature`, `bug`

### Issue templates (`.github/ISSUE_TEMPLATE/`)

1. **Bug Report** (`labels: bug`): Environment (dev/stg/prod), Steps to reproduce, Expected behavior, Actual behavior, Logs/screenshots (optional)
2. **Feature / Task** (`labels: feature`, + `dev-ft-ready` when ready): Description, Acceptance criteria, Technical notes (optional), Related module/repo
3. **QA Test Request** (`labels: testing-qa-ready`): Flow/module to validate, Environment (always stg), Expected result, Related issue/PR
4. **Security Review Request** (`labels: testing-sec-ready`): Scope (SAST/DAST), Module or endpoint, Known risk area (e.g. tenant_id/IDOR), Related issue/PR

## Git: check for collisions before every commit

A hook always asks for confirmation before a commit when another worktree exists in the repo, listing it, so the check is never skipped. What it cannot do is the semantic comparison itself: whether that other work actually touches the same files or the same destination branch is still a judgment call to make when answering the prompt, not something to wave through. Beyond that mechanical nudge, also check `git branch -vv` and, after `git fetch --all --prune`, `git log --oneline HEAD..origin/<branch>` for branches touching the same area. If there is a potential collision, report it and wait for confirmation before proceeding, never resolve or edit around it unilaterally.

## Git: check for collisions before every push

Before any push, and before opening the PR, verify your branch does not collide with the default branch or with local work living on other branches. Finding the conflict in the PR costs far more than finding it here.

1. `git fetch --all --prune`
2. Real conflict against the default branch: `git merge-tree --write-tree origin/main HEAD`. If `CONFLICT` shows up, there is a collision.
3. What landed on the default branch that you do not have: `git log --oneline HEAD..origin/main`
4. Unpublished local work: `git branch -vv` (branches ahead or without upstream), `git worktree list`, `git stash list`.
5. File overlap with those other branches: cross-reference `git diff --name-only origin/main...HEAD` with `git diff --name-only origin/main...<other-branch>`. Git not flagging a conflict does not mean there is no logical collision on the same file.
6. Dirty working tree: `git status --porcelain`.

If there is a collision, **stop before the push and the PR** and report what collides: files, branches involved, and whether it is a git conflict or a logical overlap. Propose how to resolve it (rebase onto the default branch, merge, or wait for the other branch to land) and wait for my decision.

## Git: push and PR only when I authorize, merge per repo kind

Commit freely on the task branch, but **never push and never open a PR until I explicitly authorize it**, even when everything is green. When the task is done and verified, report it and ask whether to open the PR; only after my yes do you run the collision check, push and open **one single PR per repo** with everything in it. PRs into `dev` and main-only `main` merge themselves once green, so an early push or PR ships work before I have reviewed it. This overrides any repo instruction that lets Claude push or open PRs without asking.

- A PR of the task already open: new work goes to its branch only after I say so, and right before that push check it is still open (`gh pr view <n> --json state`). Never push to a branch whose PR has merged; tell me instead.

- "Green" means you **ran** them and they passed: the full test suite, typecheck and lint if they exist, and the build if the repo has one. Having written the code is not having verified it.
- Before pushing, run the collision check from the section above.
- If there is CI, wait for the PR workflows to finish (`gh pr checks --watch`) and tell me the result.
- If anything is red or there is a collision: do not push and do not open the PR. Fix what you can, and tell me what is left and why you stopped.
- **Who merges depends on the repo kind.** Flow repos: `dev` through its auto-merge workflow, `stg` and `main` only by me, by hand, even if the PR is green and approved. Main-only repos: `main` through its auto-merge workflow too (see "Git: main-only repos"). You never merge and never arm auto-merge, in any repo.
- **Always tell me when a PR waits on me**, in the same reply where you learn it: a code owner review, an approval, a promotion into `stg` or `main`, or a merge only I can do. Give me the direct link to the PR, already opened and ready: checks finished (say which are red, if any), branch up to date, description complete. For a promotion that has no PR yet (`stg -> main`), open it first, then link it. Never leave such a PR for me to discover.
- When a task ends with more than one PR waiting on me, close the reply with the list: link, what it needs from me (review, approval, merge) and its check status.
- If I ask for a single step ("commit this"), do only that step. Authorizing the PR covers that task's push and PR only, never later ones.
- Once a PR merges into `dev` (or the default branch), delete its branch both remotely and locally, and remove its associated worktree. Do not leave merged branches or worktrees around. See the next section.

## Git: merged branches and worktrees are deleted (mandatory)

A branch or worktree whose work is already merged into `dev` (or the default branch, in repos without `dev`) must not survive. This is mandatory for every Claude session, local or cloud, in any git repo.

- **Right after a PR merges** (by auto-merge or by me), delete the remote branch, the local branch and its worktree in the same turn. Do not wait for the hook.
- **At the start of every session**, before creating a branch, check the current repo for merged branches and worktrees and delete them. The hook below does it; read its report and do by hand whatever it kept and should not have (and tell me why it kept it).
- **Never delete** a branch with commits that are not in the integration branch, a worktree with uncommitted or untracked changes, a locked worktree, or a protected branch (`dev`, `stg`, `main`, `master`, `staging`, `production`). Report them instead.
- Older PRs were squash-merged, and a squash merge does not make the branch an ancestor of `dev`, so `git branch --merged` misses it. "Merged" means: a merged PR whose head is the branch tip, or an upstream that is gone after `git fetch --prune` with the changes already in `dev`.

Automation that enforces it:

- **Local hook**: `~/.claude/hooks/cleanup_merged_branches.py`, registered in `~/.claude/settings.json` on `SessionStart` and `UserPromptSubmit` (at most once every 12 hours per repo, stamp in `<git-common-dir>/claude-branch-cleanup.stamp`) and on `PostToolUse` after `gh pr merge` (immediately). It fetches, removes merged worktrees (`git worktree remove`, never forced), switches a main worktree sitting on a merged branch back to the integration branch, runs `git branch -D`, deletes the remote branch only if it still points at the merged commit, and runs `git worktree prune`. Outside a repo it scans the repos up to three levels below the cwd. Manual run: `python3 ~/.claude/hooks/cleanup_merged_branches.py [--dry-run] [--force] [PATH]`. Disable for one session with `CLAUDE_BRANCH_CLEANUP=0`. Tests: `bash ~/.claude/hooks/tests/test_cleanup_merged_branches.sh`.
- **Cloud**: every GitHub repo must have "Automatically delete head branches" on (`gh api -X PATCH repos/<owner>/<repo> -F delete_branch_on_merge=true`). Cloud sessions do not load `~/.claude`, and their containers are thrown away, so GitHub deletes the remote branch on merge; a cloud session that merges a PR still deletes the branch itself if it survived.

## Local servers and containers are stopped when the work ends (mandatory)

Containers and servers left running after a task eat memory, hold ports and leave stale stacks that the next session mistakes for live ones. Every agent, on any machine, cleans up what it started.

- Before a task ends (PR opened, work handed back, or the session stopping), stop every dev server, watcher, background process and container you started for it, in local or dev: `docker compose down` from the same directory and with the same `-f` files and project name you used to start it, then `kill` your own background processes by PID.
- Remove the stopped containers your task created (`docker compose down` already does). Never pass `-v` or delete volumes: databases and caches stay for the next run.
- Stop only what your task started. Something another session or I started is reported, not stopped, unless I ask.
- Keep a stack running only when I ask to keep it up (for example, to check something in the browser), and say in the reply which ones you left running and on which ports. A server I keep up to review a task runs from that task's worktree, not from the main checkout, so I see the unmerged work.
- Docker engine on the WSL2 workstation: Ubuntu's own Docker Engine (systemd `docker.service`, context `default`); Docker Desktop is not used. Another machine may use other engines: run `docker context ls` and check every context it lists (`docker --context <ctx> ps`).
- Never stop or remove deployed environments (the shared `dev`, `stg` or prod servers): this rule covers stacks an agent brings up for its own work.
- Removing a worktree (see the previous section) first requires `docker compose down` for any stack started from it.

## Git: commit messages

Conventional Commits, **in English**: `<type>(<scope>): <imperative description>`. Scope is **mandatory**.

- Types: `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`, `build`, `ci`, `chore`, `revert`.
- Scopes: `api`, `ui`, `db`, `auth`, `ci`, `deploy`, `docs`, `config`, `tests`, `security`, `deps`, `core`, `seo`, `a11y`, `billing`, `release` (source: `rules/commit-format.env` in engineering-standards). If a change genuinely does not fit any of these, ask before inventing a new one.
- Imperative subject, lowercase after the colon, no trailing period, under ~72 characters.
- Body optional: explain the *why*, not the *what*. Only if it is not obvious from the subject.
- Breaking change: `!` after the type or scope, plus a `BREAKING CHANGE:` footer describing what breaks and what to do about it.
- If the repo uses a different convention, follow the repo's.

Examples: `feat(auth): add password reset endpoint`, `fix(deploy): resolve ssh key mismatch in staging dispatch`, `chore(ci): rename ai-ready label to dev-ft-ready`.

Template:

<type>(<scope>): <imperative summary, lowercase, no trailing period>

<Why this change exists. What was broken or missing, and what breaks if it
is not done. Not a restatement of the diff.>

<Optional: what was deliberately left out, and why.>

BREAKING CHANGE: <what breaks and what the caller must do about it>


## Pull requests

Title in Conventional Commits, same as the commit. **Body entirely in English.**

Template:

```markdown
## What

<One paragraph: what this changes, in plain terms.>

## Why

<The problem. For a fix, the failure mode. For a feature, what was not
possible before. Link the issue if there is one.>

## Test plan

- [x] <Command you actually ran> - <result>
- [x] <Command you actually ran> - <result>

## Not verified

<What this PR does NOT prove. Delete this section only if genuinely nothing.>
```

Test plan rules:
- Only tick `[x]` for what you **ran** and watched pass. Writing the code is not verifying it.
- Each line names the real command and its result, not "tests pass".
- If something could not be verified (needs the real server, a secret, a deployment), it goes under "Not verified". A PR that stays quiet about what it did not test is worse than one that says so.
- Add whatever sections the change calls for (`## Breaking changes`, `## Follow-up`), but never drop "Test plan".

## Testing

- Every feature or bug fix ships with its test. If the repo has no framework, set up the ecosystem default (Vitest, Jest, pytest).
- If the repo explicitly documents that it does not want a test suite, do not add one silently: ask me first.
- Before any commit or push you make, run the full suite (plus typecheck and lint if they exist). Nothing gets committed red: fix it, or tell me why you are stopping.

## Documentation

Repo docs are part of the change, not an extra. A `CLAUDE.md` or README that lies about the code makes the next session work from a false premise.

- Before closing a task that touched dependencies, migrations, models, endpoints, routes, environment variables, commands, CI or the app structure, invoke the `docs-sync` skill. This applies even if I did not ask.
- Fix **only what the change made false**, in the same change. No general audits, no new files, no changelogs, no "what's new" sections.
- New, renamed or removed environment variable: reflect it in `.env.example` if the repo has one.
- If nothing went stale, touch nothing and say so in one line.

## Per-project CLAUDE.md

If a repo has no `CLAUDE.md`, create it before starting real work using the `init` skill (commands, architecture, conventions, constraints) and tell me you created it with a one-line summary. This is a one-time bootstrap per repo; after that it is maintained incrementally.
