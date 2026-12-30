# Agent standard

How every AI coding agent must work in a Lúmina W repository, whoever runs it.
It applies to Claude Code, Codex, Cursor, Copilot, Gemini and any other agent,
on the owner's machine, on a collaborator's machine and in CI. The goal is that
two people working on the same product get the same behaviour from their
agents: same branches, same commits, same pull requests, same checks, same
limits.

This file holds team rules only. Personal preferences (the language an agent
uses in chat, how terse its replies are) belong to each person's own
user-level config and are not part of this standard. The owner's personal
config is in [`claude-instructions.md`](claude-instructions.md); where it is
stricter than this file, it applies to the owner's sessions only.

## Contents

<!-- toc -->

- [How a repository carries it](#how-a-repository-carries-it)
- [Language and writing](#language-and-writing)
- [Before the first change](#before-the-first-change)
- [User interface](#user-interface)
- [Develop inside the container](#develop-inside-the-container)
- [Commits](#commits)
- [Verification before commit and push](#verification-before-commit-and-push)
- [Collisions](#collisions)
- [Pull requests](#pull-requests)
- [Merging](#merging)
- [Cleanup](#cleanup)
- [Documentation](#documentation)
- [Asking for confirmation](#asking-for-confirmation)
- [How it is enforced](#how-it-is-enforced)
- [Setting up a collaborator's machine](#setting-up-a-collaborators-machine)

<!-- tocstop -->

## How a repository carries it

Every product repository has, committed:

| File                        | Read by                                              | What it holds                                                                            |
| --------------------------- | ---------------------------------------------------- | ---------------------------------------------------------------------------------------- |
| `AGENTS.md`                 | Codex, Cursor, Copilot, Gemini and most other agents | Pointer to this standard plus the repo's own commands, architecture and constraints.     |
| `.agents/agent-standard.md` | Every agent, through `AGENTS.md`                     | Byte-for-byte copy of this file. Never edited in the repo: change it here, then recopy.  |
| `CLAUDE.md`                 | Claude Code                                          | Imports `@AGENTS.md`, so Claude reads the same text, plus `@.claude/shared-git-flow.md`. |
| `.claude/settings.json`     | Claude Code                                          | Registers the layer 2 hooks of this package, written by `setup.sh --claude`.             |
| `.claude/standards/`        | Claude Code                                          | The layer 2 hooks themselves, copied from this package. Never edited in the repo.        |

Templates for `AGENTS.md` and `CLAUDE.md` are in `templates/agents/`.

This applies to every repository (owner decision of 2026-12-06). The
`dev -> stg -> main` repositories, documentation repositories included, carry
all four files and import both `@AGENTS.md` and `@.claude/shared-git-flow.md`.
The main-only repositories (shared libraries, standards and configuration)
carry `AGENTS.md`, `.agents/agent-standard.md` and `.claude/settings.json`,
and their `CLAUDE.md` imports only `@AGENTS.md`: the shared git flow text
describes `dev -> stg -> main`, which they do not use.

Formatters and linters skip `.agents/` (for example a `.agents/` line in
`.prettierignore`); otherwise they rewrap the copy and it stops being
byte-for-byte.

Precedence, most specific first: the repo's `AGENTS.md` and `CLAUDE.md`, then
this standard, then the person's own user-level config. A user-level config may
make an agent stricter, never looser: it cannot lift a rule of this file.

## Language and writing

- Everything written into a repository is in English: names, comments,
  docstrings, commit messages (subject and body), PR titles and bodies, docs.
- End-user-facing text (UI copy, API error messages) follows the language the
  repo's `AGENTS.md` mandates.
- Never use the em-dash (U+2014), anywhere. Use a comma, colon, period or
  parentheses.
- Comment only what the code does not say by itself.
- A time or date written for people (issue and PR comments, PR bodies,
  reports, docs) is in Colombia time (`America/Bogota`, UTC-5) with the zone
  next to it, for example `05:00 COT`. Convert UTC values from tools and logs
  before writing them. UTC stays only where a machine reads it: cron
  expressions, code, logs and stored timestamps; a cron schedule in prose
  carries its Colombia equivalent.
- Never write a parent-relative path: imports go through the `@/` alias and
  links start at the repository root
  ([Path Standard](/docs/engineering-standard/path-standard.md)).

## Before the first change

1. Get oriented: `git status`, `git log --oneline -5`,
   `git branch --show-current`, `gh pr status`.
2. A new session is a new task. Do not inherit the previous session's branch
   out of inertia.
3. Find the integration branch: if `origin/dev` exists, the repo uses the
   `dev -> stg -> main` flow and every branch starts from an up-to-date `dev`;
   otherwise it is a main-only repo and branches start from `main`.
4. Create the branch before the first edit, named
   `<type>/<short-kebab-case-description>` (types: `feature`, `fix`, `chore`,
   `refactor`, `docs`, `test`, `security`; a ticket goes after the type). Never
   a `claude/` prefix or any other tool's auto-generated name.
5. One task, one branch, one PR. Unrelated work goes on its own branch.
6. Work in a worktree of the one clone, on any machine. A repository has a
   single clone per machine, and every task runs in a `git worktree` of it,
   created inside that clone under `.agents/worktrees/`, on a branch named as in
   step 4:
   `git worktree add -b <type>/<description> .agents/worktrees/<type>-<description> <start point>`.
   Never a second clone, a copied folder or a sibling directory of the same
   code (`<repo>-dev`, `<repo>-billing`): they share no branches, stashes or
   worktree list with the clone, so the collision checks and the cleanup
   cannot see the work in them. `.agents/worktrees/` is in the repository's
   `.gitignore`. The path is the same for every agent (Claude Code, Codex or
   any other), never a tool's own folder such as `.claude/worktrees/`.

## User interface

The product's UI library is the only source of its interface
([React Design System Standard](/docs/engineering-standard/react-design-system-standard.md#using-the-library-in-a-product)):
`@lumina-w/w-ui` for every Lúmina W-branded surface, `@lumina-w/<product>-ui`
for a product with its own brand. It applies to every repository that renders
an interface: application, page, docs site and backend templates or emails.

- The agent always builds with the library's components, icons and tokens.
  Before writing UI it lists what the library exports and composes from it.
- It never writes a custom component in a product repository: no local
  look-alike of a library component, no copied or forked library component,
  no new visual element styled with its own CSS, hard-coded colours, sizes or
  fonts, and no override of the library's styles. Composing library
  components into the product's screens and feature views is the product's
  job and is allowed.
- When the component it needs does not exist in the library, it stops and
  proposes it to the owner as an issue in the library repository (name,
  atomic level, props, variants, states, accessibility, where it will be
  used) and tells the person operating it, with the link. Nothing is built
  until the owner approves it. Once approved, the component is built in the
  library, released, and then used in the product. It is never built in the
  product, not even temporarily.
- Inside a library, a new component is built only from the library's own
  foundation tokens and its existing atoms and molecules, never as a
  one-off with its own styles.
- Inside a library, every component the agent creates or changes leaves with
  a complete Docs page, held to the
  [completeness checklist](engineering-standard/design-system-documentation-standard.md#completeness)
  of the Design System Documentation Standard:
  - It checks the page against the component's source: composition, every
    variant, size and state, every prop, every claim and its test.
  - It fixes in the component, with a test, any defect the page would
    otherwise have to describe.
  - Asked to review or document a library, it runs the checklist on every
    component, never on a sample.
  - It reports the work done only once the library's page checks pass.

## Develop inside the container

Every work branch is developed inside the repository's Docker environment, as
the [Container Dependencies Standard](engineering-standard/container-dependencies-standard.md#5-local-development)
defines it. Right after creating the branch, the agent brings the environment
up (`docker compose --env-file .env.local up --build`, or the command the
repo's `AGENTS.md` gives) and from then on everything runs in it:

- Dependencies, toolchains and env files live in the image and the Compose
  project, never on the workstation. The workstation has Docker Engine with
  the Compose v2 and Buildx plugins, and git; nothing else is installed for
  the project: no `pip install`, `npm install`,
  `uv sync` or language runtime on the host, not even for the editor (the
  editor attaches through `.devcontainer/devcontainer.json`).
- Installing, adding a dependency, running tests, linters, migrations and
  scripts all happen in the container
  (`docker compose run --rm <service> <command>` or `docker compose exec`).
  A new dependency goes into the
  manifest and lockfile and is picked up by rebuilding the image.
- Environment values come from `.env.local` (from `.env.example`), passed to
  Compose; they are never exported in the host shell.
- A repo that has no Docker environment yet is not worked around by installing
  on the host: the agent says so, and adding the environment (Dockerfile with
  the `dev` stage, `compose.yml`, `.devcontainer/devcontainer.json`) is its own
  task and PR.
- Parallel worktrees of one repo never run their servers at the same time
  (ports belong to the repo role, see the Environment Standard).
- Before `docker compose up`, the agent checks whether a Compose project of
  the same product is already running or building (`docker compose ls`, and
  running `docker compose` processes such as `pgrep -af 'docker compose'`).
  If one is, it does not start a second one on it: it uses the running one
  or tells the person operating it, since another agent or person may own
  it. It starts only the services or profiles the task needs
  (`docker compose up --build <service>`), never extra profiles.

## Commits

Conventional Commits, as `rules/commit-format.env` defines them:
`<type>(<scope>): <imperative summary>`, scope mandatory, lowercase after the
colon, no trailing period, at most 72 characters. The body explains why, not
what. A breaking change carries `!` and a `BREAKING CHANGE:` footer. An agent
does not invent a scope outside the list; it asks.

Never commit while on `dev`, `stg`, `main` or the default branch. Never commit
files that likely hold secrets (`.env`, credentials, `settings.local.json`).

## Verification before commit and push

"Green" means the agent ran it and watched it pass: the full test suite, plus
typecheck, lint and build where the repo has them. Writing the code is not
verifying it. Every feature or fix ships with its test. Nothing is committed
red.

## Collisions

Before a commit, a push or opening a PR, the agent checks that its work does
not collide with the integration branch or with other local work:

1. `git fetch --all --prune`.
2. `git merge-tree --write-tree origin/<integration> HEAD`: any `CONFLICT` is
   a collision.
3. `git log --oneline HEAD..origin/<integration>`: what landed meanwhile.
4. `git branch -vv`, `git worktree list`, `git stash list`: unpublished work.
5. Overlapping files with other open branches, even without a git conflict.
6. `git status --porcelain`: a dirty tree.

On a collision the agent stops before the push and reports the files, the
branches and whether it is a git conflict or a logical overlap. It never edits
around another branch's work on its own.

## Pull requests

- Title in Conventional Commits, like the commit. Body in English with
  `## What`, `## Why`, `## Test plan` and `## Not verified`.
- A test-plan item is ticked only if the agent ran it, and names the real
  command and its result. What could not be verified (a real server, a secret,
  a deployment) goes under "Not verified".
- Flow repos: PRs go to `dev`; a PR into `stg` only comes from `dev` and a PR
  into `main` only from `stg`.

## Merging

- `dev` is merged by the repo's `automerge-dev.yml` once the required checks
  pass. No agent merges into `dev` by hand.
- No agent ever merges into `stg` or `main`, and none pushes to them. `stg`
  is merged only by the scheduled promotion workflow
  (`shared-promote-dev-to-stg.yml`), and only when every check on the
  promotion PR is green; with one check missing, failed or pending it stays
  open. `main` is merged only by the owner, by hand.
- Main-only repos (no `dev` branch): every PR into `main` merges through
  auto-merge, so it lands only once CI passes. The repo's `automerge.yml`
  (calling `automerge-main.yml` of this package) arms it; in a repo that does
  not have it yet, the agent tells the owner instead of arming it.
- No agent merges a PR or arms auto-merge on one, in any repo and into any
  branch (`gh pr merge`, `--auto`, the REST or GraphQL merge API). Agents
  open PRs; the auto-merge workflows and the owner do the merging. GitHub
  enforces it: agents act as the `luminaw-agents` App, which no branch's push
  allowlist admits (`rules/flow.json`, `rules/main-only.json`).
- When a PR waits on a person (a code owner review, an approval, a
  promotion into `stg` or `main`, a merge only the owner makes), the agent
  says so to the person operating it as soon as it knows, with the direct
  link to the PR and what it needs from them. The PR is ready before it is
  handed over: checks finished, branch up to date, description complete. A
  promotion with no PR yet (`stg -> main`) is opened first. In CI, where
  nobody reads the chat, the agent requests the review from the code owner
  and comments the link and what is needed on the issue.
- Every merge is a merge commit. Never squash, never rebase.
- An agent never force-pushes a branch that maps to `main` or `master`, and
  never pushes to a `claude/*` branch.

## Cleanup

Once a PR is merged, its remote branch, local branch and worktree are deleted.
Never delete a branch with commits that are not in the integration branch, a
worktree with uncommitted or untracked changes, a locked worktree or a
protected branch: report them instead.

## Documentation

Docs are part of the change. When a change touches dependencies, migrations,
models, endpoints, routes, environment variables, commands, CI or the app
structure, the agent fixes what the change made false in `AGENTS.md`,
`CLAUDE.md`, the README and `.env.example`, in the same PR, and nothing else.
A repo without `AGENTS.md` gets one, from the template, before real work
starts. After adding or renaming a heading in a Markdown file, the agent
regenerates its table of contents with `docs_toc.py --fix`
([Documentation Standard](/docs/engineering-standard/documentation-standard.md)).

- Before opening the PR it runs `docs_check.py --enforce` and fixes every
  error: broken links and anchors, variables missing from `.env.example` or
  from the docs, commands that do not exist.
- It never links a URL a reader cannot open; staff-only URLs go in code
  formatting.
- It writes for scanning: tables for values that share fields, numbered
  lists for steps, bullets for rules, paragraphs of at most 6 lines.

## Asking for confirmation

The agent asks the human operating it before anything hard to reverse or
outward-facing: deleting, overwriting, force-pushing, changing shared
settings, contacting an outside service with project data. In CI, where nobody
answers, "ask" means: comment on the issue or PR what is missing or what
collides, and stop.

## How it is enforced

Rules in prose rely on the agent following them. These layers do not:

| Layer                                  | Where                            | Applies to                         | Can a person skip it                         |
| -------------------------------------- | -------------------------------- | ---------------------------------- | -------------------------------------------- |
| 1. Git hooks (`hooks/`)                | Every clone where `setup.sh` ran | Any agent and any person           | Yes, `--no-verify` or not running `setup.sh` |
| 2. Claude Code hooks (`claude-hooks/`) | `.claude/standards/` of the repo | Claude Code sessions               | Yes, by editing local settings               |
| 3. CI and branch protection            | GitHub                           | Everything that reaches the remote | No                                           |

Layer 3 is the real gate: commit lint, PR title, PR base validation,
`shared-agent-standard.yml`, required checks and protected branches reject
what breaks the rules whatever tool produced it. Layers 1 and 2 make the agent
find out before anything leaves the machine.

The layer 2 hooks are committed in `.claude/standards/`, so they run in every
clone, worktree and cloud session with no install step. Beyond the git rules
they enforce:

- [Develop inside the container](#develop-inside-the-container): the project
  toolchain (package managers, test runners, linters, `python -m pytest`,
  `manage.py`) is denied on the host when the repo has a Compose file, with
  the `docker compose` command to use instead; in a repo without one it asks.
  Inside a container, and in a remote or CI session with no Docker, it allows.
- The em-dash: no file write, edit or command may contain it, and a chat reply
  that does is sent back to be rewritten. The pre-commit hook rejects added
  lines with it, and `shared-agent-standard.yml` rejects a pull request that
  adds one.
- This standard in context: at every session start, resume and compaction,
  the whole of `.agents/agent-standard.md` and the state of the repo's Docker
  environment are added to the session, so no summary can drop a rule.

`shared-agent-standard.yml` also fails a pull request when `.claude/standards/`
is missing, differs from its release or is not registered in
`.claude/settings.json`.

## Setting up a collaborator's machine

Once per clone of a product repo (one clone per repo on each machine; tasks
run in worktrees of it, see [Before the first change](#before-the-first-change)):

1. Install the repo's dependencies, which include `@lumina-w/dev-standards`.
2. Run `bash node_modules/@lumina-w/dev-standards/setup.sh --claude`. It
   installs the git hooks, copies the Claude Code hooks into
   `.claude/standards/` and registers them in `.claude/settings.json`; commit
   both. It needs `jq`. Every later release refreshes them through its
   upgrade PR.
3. Open the repo in the agent. Claude Code asks once to trust the project
   settings; accept them, or the layer 2 hooks do not run.
4. Keep personal preferences in user-level config (`~/.claude/CLAUDE.md`,
   `~/.codex/AGENTS.md` and similar), never in the repo.

The owner's agents in CI (`lumina-w/agents`) read this same standard.
