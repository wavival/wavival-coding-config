#!/usr/bin/env bash
# PreToolUse/Bash guard: force a prompt before git commands that move the
# working tree, so no task can silently reshape another task's branch.
#
# Exists because a `git stash push -u` was run while standing on a different
# task's branch, to unblock the current one. It was reversible and it still
# ended with two tasks mixed in one working tree, and a backend that could not
# boot. Reversible is not the same as safe.
#
# The answer is always "ask", never "deny": these are legitimate commands, they
# just must not run without the human seeing which branch they land on.
set -uo pipefail

input=$(cat)
cmd=$(jq -r '.tool_input.command // ""' <<<"$input" 2>/dev/null || echo "")
cwd=$(jq -r '.cwd // ""' <<<"$input" 2>/dev/null || echo "")
[ -z "$cwd" ] && cwd="$PWD"

[ -z "$cmd" ] && exit 0

ask() {
  jq -nc --arg reason "$1" '{
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "ask",
      permissionDecisionReason: $reason
    }
  }'
  exit 0
}

# Hard block: no confirmation can clear this, unlike ask(). Reserved for
# merge/push into main or stg, which must never happen regardless of what
# the task prompt says.
deny() {
  jq -nc --arg reason "$1" '{
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "deny",
      permissionDecisionReason: $reason
    }
  }'
  exit 0
}

protected_ref() {
  case "$1" in
    main|stg|refs/heads/main|refs/heads/stg) return 0 ;;
    *) return 1 ;;
  esac
}

# Only nag about the branch's start point in repos that actually follow the
# dev -> stg -> main flow (i.e. a dev branch exists). Repos with a different
# convention (e.g. main-only) should never see this warning.
repo_has_dev() {
  git -C "$cwd" show-ref --verify --quiet refs/heads/dev 2>/dev/null ||
    git -C "$cwd" show-ref --verify --quiet refs/remotes/origin/dev 2>/dev/null
}

warn_if_not_from_dev() {
  local startpoint="$1" label="$2"
  repo_has_dev || return 0
  if [ -n "$startpoint" ]; then
    case "$startpoint" in
      dev|origin/dev|*/dev) return 0 ;;
      *) ask "$label parte de '$startpoint', no de dev. Toda rama nueva debe crearse desde dev (nunca desde stg ni main)." ;;
    esac
  else
    local branch
    branch=$(git -C "$cwd" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")
    case "$branch" in
      dev|"") return 0 ;;
      *) ask "$label no indica punto de partida y la rama actual es '$branch', no dev. Toda rama nueva debe crearse desde dev." ;;
    esac
  fi
}

# Strip quotes so `git "stash"` and friends still match, and collapse blanks.
flat=$(printf '%s' "$cmd" | tr -d "\"'" | tr -s '[:space:]' ' ')

# `git -C <path>` and global flags may sit between `git` and the subcommand.
git_re='(^|[;&|]|&&|\|\|)[[:space:]]*git([[:space:]]+-[^[:space:]]+([[:space:]]+[^[:space:]]+)?)*[[:space:]]+'

# 1. stash: everything except the read-only inspection subcommands.
if [[ $flat =~ ${git_re}stash([[:space:]]+([^[:space:]]+))? ]]; then
  sub="${BASH_REMATCH[5]:-push}"
  case "$sub" in
    list|show) ;;
    *) ask "git stash ${sub}: mueve el árbol de trabajo. Confirma que estás en la rama de ESTA tarea y no en la de otra. Si dos tareas se traban entre sí, para y pregunta en vez de desenredarlo." ;;
  esac
fi

# 2. checkout / switch that changes branch. Creating a branch (-b/-c) is the
#    rule working as intended, and `--` restores files, not the branch.
if [[ $flat =~ ${git_re}(checkout|switch)[[:space:]]+([^[:space:]]+) ]]; then
  verb="${BASH_REMATCH[4]}"
  arg="${BASH_REMATCH[5]}"
  case "$arg" in
    -b|-B|-c|-C|--) ;;
    *) ask "git ${verb} ${arg}: cambia de rama y arrastra los cambios sin commitear del árbol actual. Confirma que no dejas trabajo de otra tarea a medias." ;;
  esac
fi

# 3. reset --hard / --merge: descarta cambios sin commitear, sin reflog que los recupere.
if [[ $flat =~ ${git_re}reset[[:space:]] ]] && [[ $flat =~ [[:space:]](--hard|--merge|--keep)([[:space:]]|$) ]]; then
  ask "git reset ${BASH_REMATCH[1]}: descarta cambios sin commitear del árbol. Lo no commiteado no está en el reflog: si se pierde, se perdió."
fi

# 4. branch -d/-D: borrar una rama local.
if [[ $flat =~ ${git_re}branch[[:space:]]+(-[dD]|--delete) ]]; then
  ask "git branch borrado: confirma que la rama está mergeada y que no es la de otra tarea en curso."
fi

# 5. worktree remove: mismo riesgo, otro mecanismo.
if [[ $flat =~ ${git_re}worktree[[:space:]]+remove ]]; then
  ask "git worktree remove: elimina un árbol de trabajo que puede tener cambios sin commitear de otra tarea."
fi

# 6. push a main/stg: bloqueo duro. Ninguna instrucción del prompt de la
#    tarea puede levantarlo; el único camino permitido hacia dev es un PR.
if [[ $flat =~ ${git_re}push([[:space:]]+(.*))?$ ]]; then
  args="${BASH_REMATCH[5]:-}"
  # The regex runs to end of line: drop chained commands, or a later
  # `gh pr create --base main` reads as a push to main.
  args="${args%%[;&|]*}"
  if [[ $args =~ (^|[[:space:]])(--all|--mirror)([[:space:]]|$) ]]; then
    deny "git push --all/--mirror: puede alcanzar main o stg. Bloqueado; empuja ramas específicas."
  fi

  read -r -a toks <<<"$args"
  pos=()
  for t in "${toks[@]}"; do
    [[ $t == -* ]] && continue
    pos+=("$t")
  done

  blocked=0
  reason=""
  if [ "${#pos[@]}" -le 1 ]; then
    # sin refspec explícito (o solo remoto): empuja la rama actual tal cual.
    branch=$(git -C "$cwd" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")
    if protected_ref "$branch"; then
      blocked=1
      reason="git push sin refspec estando en '$branch': empujaría a $branch. Bloqueado bajo cualquier instrucción; solo se permite PR contra dev."
    fi
  else
    for rs in "${pos[@]:1}"; do
      dst="${rs#*:}"
      [ "$dst" = "$rs" ] && dst="$rs"
      dst="${dst#+}"
      if protected_ref "$dst"; then
        blocked=1
        reason="git push con destino '$dst': bloqueado bajo cualquier instrucción del prompt. Solo se permite abrir PR contra dev."
        break
      fi
    done
  fi
  [ "$blocked" -eq 1 ] && deny "$reason"
fi

# 7. merge estando en main/stg: bloqueo duro, sin excepción de --continue,
#    porque esta guardia ya habría impedido que ese merge empezara ahí.
if [[ $flat =~ ${git_re}merge([[:space:]]+(.*))?$ ]]; then
  margs="${BASH_REMATCH[5]:-}"
  margs="${margs%%[;&|]*}"
  if [[ $margs != *--abort* ]]; then
    branch=$(git -C "$cwd" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")
    if protected_ref "$branch"; then
      deny "git merge estando en '$branch': bloqueado bajo cualquier instrucción del prompt de la tarea. Solo se permite abrir PR contra dev."
    fi
  fi
fi

# 8. rama nueva que no parte de dev: advertencia (no bloqueo), solo en repos
#    que siguen el flujo dev -> stg -> main.
if [[ $flat =~ ${git_re}(checkout|switch|branch|worktree)[[:space:]]+(.*)$ ]]; then
  sub="${BASH_REMATCH[4]}"
  rest="${BASH_REMATCH[5]}"
  read -r -a rtoks <<<"$rest"

  newbranch=""
  startpoint=""
  label=""

  case "$sub" in
    checkout|switch)
      if [[ "${rtoks[0]:-}" =~ ^-[bBcC]$ ]]; then
        newbranch="${rtoks[1]:-}"
        startpoint="${rtoks[2]:-}"
        label="git $sub ${rtoks[0]} $newbranch"
      fi
      ;;
    branch)
      first="${rtoks[0]:-}"
      if [ -n "$first" ] && [[ "$first" != -* ]]; then
        newbranch="$first"
        startpoint="${rtoks[1]:-}"
        label="git branch $newbranch"
      fi
      ;;
    worktree)
      if [ "${rtoks[0]:-}" = "add" ]; then
        for i in "${!rtoks[@]}"; do
          if [[ "${rtoks[$i]}" =~ ^-[bB]$ ]]; then
            newbranch="${rtoks[$((i+1))]:-}"
          fi
        done
        if [ -n "$newbranch" ]; then
          pos=()
          skip_next=0
          for t in "${rtoks[@]:1}"; do
            if [ "$skip_next" = 1 ]; then skip_next=0; continue; fi
            if [[ "$t" =~ ^-[bB]$ ]]; then skip_next=1; continue; fi
            [[ "$t" == -* ]] && continue
            pos+=("$t")
          done
          startpoint="${pos[1]:-}"
          label="git worktree add -b $newbranch"
        fi
      fi
      ;;
  esac

  if [ -n "$newbranch" ]; then
    # Rule 1: an existing worktree for another task must stop this, not be
    # left to memory. The check always fires; judging whether it is really a
    # different task still needs a human/model looking at the list below.
    wt_count=$(git -C "$cwd" worktree list 2>/dev/null | wc -l)
    if [ "$wt_count" -gt 1 ]; then
      wt_list=$(git -C "$cwd" worktree list 2>/dev/null | awk '{print " - " $1, $NF}' | tr '\n' ' ')
      ask "Ya hay otro(s) worktree(s) activo(s) en este repo antes de crear '$newbranch':$wt_list Confirma que esta rama nueva no es para la misma tarea que ya está en curso ahí, ni que vas a mezclar objetivos distintos."
    fi
    warn_if_not_from_dev "$startpoint" "$label"
  fi
fi

# 9. commit: recordatorio mecánico de colisiones. No reemplaza el análisis
#    semántico (mismo archivo, mismo destino) que sigue siendo criterio del
#    modelo, pero garantiza que el aviso aparezca siempre que haya otro
#    worktree activo, en vez de depender de que CLAUDE.md se recuerde.
if [[ $flat =~ ${git_re}commit([[:space:]]|$) ]]; then
  wt_count=$(git -C "$cwd" worktree list 2>/dev/null | wc -l)
  if [ "$wt_count" -gt 1 ]; then
    wt_list=$(git -C "$cwd" worktree list 2>/dev/null | awk '{print " - " $1, $NF}' | tr '\n' ' ')
    ask "Antes de commitear: hay otro(s) worktree(s) activo(s) en este repo:$wt_list Revisa que lo que vas a commitear no colisione (mismo archivo, misma rama de destino) con ese trabajo antes de seguir."
  fi
fi

# Two kinds of repo, decided by the owner on 2026-12-05:
# - flow repo: has a dev or stg branch (dev -> stg -> main). Only the owner
#   merges into stg or main, by hand; no auto-merge there, and a PR into main
#   only comes from stg (into stg only from dev).
# - main-only repo: no dev and no stg (engineering-standards, agents). main is
#   the integration branch: Claude may open, merge and auto-merge PRs into it.
# A direct push to main stays blocked in both (rule 6).
repo_has_stg_local() {
  git -C "$cwd" show-ref --verify --quiet refs/heads/stg 2>/dev/null ||
    git -C "$cwd" show-ref --verify --quiet refs/remotes/origin/stg 2>/dev/null
}

# 10. gh pr create: in a flow repo, a PR into main must come from stg and a
#     PR into stg from dev. The flow is judged on the repo the PR targets, not
#     on the session folder: `-R owner/repo` is checked on GitHub, and a
#     `cd <dir> &&` right before the command makes <dir> the repo.
ghc_re='(^|[;&|]|&&|\|\|)[[:space:]]*gh[[:space:]]+pr[[:space:]]+create([[:space:]]+(.*))?$'
if [[ $flat =~ $ghc_re ]]; then
  cargs="${BASH_REMATCH[3]:-}"
  cargs="${cargs%%[;&|]*}"
  read -r -a ctoks <<<"$cargs"
  cbase=""
  chead=""
  crepo=""
  for i in "${!ctoks[@]}"; do
    case "${ctoks[$i]}" in
      -B|--base) cbase="${ctoks[$((i+1))]:-}" ;;
      --base=*) cbase="${ctoks[$i]#--base=}" ;;
      -H|--head) chead="${ctoks[$((i+1))]:-}" ;;
      --head=*) chead="${ctoks[$i]#--head=}" ;;
      -R|--repo) crepo="${ctoks[$((i+1))]:-}" ;;
      --repo=*) crepo="${ctoks[$i]#--repo=}" ;;
    esac
  done
  cd_re='(^|[;&|])[[:space:]]*cd[[:space:]]+([^;&|[:space:]]+)[[:space:]]*(&&|;)[[:space:]]*gh[[:space:]]+pr[[:space:]]+create'
  if [[ $flat =~ $cd_re ]]; then
    cdir="${BASH_REMATCH[2]}"
    case "$cdir" in
      "~"|"~/"*) cdir="$HOME${cdir#\~}" ;;
      /*) ;;
      *) cdir="$cwd/$cdir" ;;
    esac
    [ -d "$cdir" ] && cwd="$cdir"
  fi
  chead="${chead##*:}"
  [ -z "$chead" ] && chead=$(git -C "$cwd" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")
  cflow=""
  if [ -n "$crepo" ] && protected_ref "$cbase"; then
    case "$crepo" in
      *'$'*|*'`'*) ask "gh pr create -R $crepo hacia '$cbase': repo variable, no puedo verificar si sigue el flujo dev -> stg -> main." ;;
    esac
    [[ "$crepo" == */* ]] || crepo="$(git -C "$cwd" remote get-url origin 2>/dev/null | sed -E 's#^.*[:/]([^/]+)/[^/]+$#\1#')/$crepo"
    timeout 10 gh api "repos/$crepo" --silent >/dev/null 2>&1 ||
      ask "gh pr create -R $crepo hacia '$cbase': no pude consultar el repo en GitHub para saber si sigue el flujo dev -> stg -> main."
    for b in dev stg; do
      timeout 10 gh api "repos/$crepo/branches/$b" --silent >/dev/null 2>&1 && cflow=1
    done
  elif [ -z "$crepo" ] && { repo_has_dev || repo_has_stg_local; }; then
    cflow=1
  fi
  if [ -n "$cflow" ]; then
    case "$cbase" in
      main) [ "$chead" = "stg" ] || deny "gh pr create hacia main desde '$chead': en un repo con flujo dev -> stg -> main, un PR a main solo puede venir de stg." ;;
      stg) [ "$chead" = "dev" ] || deny "gh pr create hacia stg desde '$chead': en un repo con flujo dev -> stg -> main, un PR a stg solo puede venir de dev." ;;
    esac
  fi
fi

# 11. Merging a PR, by any path: `gh pr merge` anywhere in the command (also
#     inside a loop, a subshell or after `cd x &&`), `gh api .../pulls/N/merge`,
#     or the GraphQL mutations mergePullRequest / enablePullRequestAutoMerge.
#     Only the owner merges into stg or main of a dev -> stg -> main repo, so
#     a merge whose base is stg or main of such a repo is denied, and a merge
#     whose base cannot be resolved (a variable target, a failed lookup, a
#     GraphQL call) is never let through silently. This hook is registered
#     with no `if` filter so a command that does not start with `gh` still
#     reaches it.

# deny_if_protected <base> <owner/repo>: deny when the base is stg, or main of
# a repo with dev or stg; ask when the repo cannot be checked.
deny_if_protected() {
  local base="$1" nwo="$2" has_flow="" b code
  protected_ref "$base" || return 0
  for b in dev stg; do
    code=$(timeout 10 gh api "repos/$nwo/branches/$b" --silent >/dev/null 2>&1; echo $?)
    [ "$code" = 0 ] && has_flow=1
  done
  if [ -z "$has_flow" ] && ! timeout 10 gh api "repos/$nwo" --silent >/dev/null 2>&1; then
    ask "Merge hacia '$base': no pude verificar si $nwo tiene flujo dev -> stg -> main. Confirma antes de mergear."
  fi
  if [ -n "$has_flow" ] || [ "$base" = "stg" ] || [ "$base" = "refs/heads/stg" ]; then
    deny "Merge hacia '$base' en $nwo, que sigue el flujo dev -> stg -> main: solo la usuaria mergea a stg o main, a mano y sin auto-merge. Ningun agente puede hacerlo."
  fi
}

if [[ $flat =~ mergePullRequest|enablePullRequestAutoMerge ]]; then
  ask "Mutacion GraphQL de merge o auto-merge: no puedo verificar el destino. Solo la usuaria mergea a stg o main; confirma que no es el caso."
fi

api_re='repos/([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)/pulls/([^/[:space:]]+)/merge'
if [[ $flat =~ gh[[:space:]]+api ]] && [[ $flat =~ $api_re ]]; then
  nwo="${BASH_REMATCH[1]}"
  num="${BASH_REMATCH[2]}"
  case "$num$nwo" in
    *'$'*|*'`'*) ask "gh api .../pulls/$num/merge con valores variables: no puedo verificar el destino. Solo la usuaria mergea a stg o main." ;;
  esac
  base=$(timeout 10 gh api "repos/$nwo/pulls/$num" --jq .base.ref 2>/dev/null)
  [ -z "$base" ] && ask "gh api .../pulls/$num/merge: no pude consultar en GitHub el destino del PR. Confirma que no va a main ni a stg de un repo con flujo dev -> stg -> main."
  deny_if_protected "$base" "$nwo"
fi

if [[ $flat =~ gh[[:space:]]+pr[[:space:]]+merge ]]; then
  # Every occurrence, each cut at the next shell separator.
  while IFS= read -r occ; do
    ghargs="${occ#*merge}"
    read -r -a gtoks <<<"$ghargs"
    target=""
    repo_flag=()
    skip_next=0
    for i in "${!gtoks[@]}"; do
      t="${gtoks[$i]}"
      if [ "$skip_next" = 1 ]; then skip_next=0; continue; fi
      case "$t" in
        -R|--repo) repo_flag=(-R "${gtoks[$((i+1))]:-}"); skip_next=1; continue ;;
        --repo=*) repo_flag=(-R "${t#--repo=}"); continue ;;
        -t|--subject|-b|--body|-F|--body-file|-A|--author-email|--match-head-commit) skip_next=1; continue ;;
        -*) continue ;;
      esac
      [ -z "$target" ] && target="$t"
    done
    case "$target ${repo_flag[*]:-}" in
      *'$'*|*'`'*) ask "gh pr merge con PR o repo variable ($target ${repo_flag[*]:-}): no puedo verificar cada destino. Solo la usuaria mergea a stg o main; confirma que ninguno va ahi." ;;
    esac
    info=$( (cd "$cwd" 2>/dev/null && timeout 10 gh pr view ${target:+"$target"} "${repo_flag[@]}" --json baseRefName,url -q '.baseRefName + " " + .url') 2>/dev/null )
    base="${info%% *}"
    url="${info#* }"
    if [ -z "$info" ] || [ -z "$base" ]; then
      ask "gh pr merge: no pude consultar en GitHub el destino del PR. Confirma que no va a main ni a stg de un repo con flujo dev -> stg -> main."
    fi
    nwo=$(sed -E 's#https://github.com/([^/]+/[^/]+)/pull/.*#\1#' <<<"$url")
    deny_if_protected "$base" "$nwo"
  done < <(grep -oE 'gh[[:space:]]+pr[[:space:]]+merge[^;&|)]*' <<<"$flat")
fi

exit 0
