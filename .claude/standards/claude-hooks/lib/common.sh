# common.sh: shared helpers for the Claude Code PreToolUse adapters.
# Sourced with `.` from each adapter, which defines LW_SELF_DIR first.
#
# The adapters have no branch rules of their own: they extract from the
# command which git commit / push / merge / gh pr merge will run, call the
# matching script in hooks/ and translate its exit code (1 = deny). The only
# rules kept here are the working tree ones in guard_branch_scoped_git.sh,
# which have no native git hook. They never emit "allow": if the script passes
# there is no decision and Claude Code's normal permission flow applies.

LW_US=$'\x1f'
LW_ZERO=0000000000000000000000000000000000000000
LW_ACTION_KIND=()
LW_ACTION_DIR=()
LW_ACTION_CONF=()
LW_ACTION_ARGS=()
LW_ASK=""
LW_CONF_ASK="The command sets LUMINA_MERGE_CONFIRMED=1 by itself: merge confirmation must come from a person, here."

LW_GIT_PREFIX='(^|[^[:alnum:]_-])git([[:space:]]+-[^[:space:]]+([[:space:]]+[^[:space:]]+)?)*[[:space:]]+'
LW_END='([[:space:];&|)]|$)'
LW_NET_COMMIT="${LW_GIT_PREFIX}commit${LW_END}"
LW_NET_PUSH="${LW_GIT_PREFIX}push${LW_END}"
LW_NET_MERGE="${LW_GIT_PREFIX}merge${LW_END}"
LW_NET_GH_MERGE="(^|[^[:alnum:]_-])gh[[:space:]]+pr[[:space:]]+merge${LW_END}"
LW_NET_BRANCH_SCOPED="${LW_GIT_PREFIX}(stash|checkout|switch|reset|branch|worktree|commit|push)${LW_END}"

lw_json_str() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\t'/\\t}"
  s="${s//$'\r'/}"
  printf '"%s"' "$s"
}

# lw_decide <deny|ask> <reason>: answers Claude Code and exits.
lw_decide() {
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"%s","permissionDecisionReason":%s}}\n' \
    "$1" "$(lw_json_str "$2")"
  exit 0
}

lw_want_ask() {
  [ -n "$LW_ASK" ] || LW_ASK="$1"
}

lw_finish() {
  [ -z "$LW_ASK" ] || lw_decide ask "$LW_ASK"
  exit 0
}

lw_read_input() {
  LW_INPUT="$(cat)"
  LW_PARSED=0
  LW_CWD=""
  if command -v jq >/dev/null 2>&1 &&
    LW_CMD="$(jq -r '.tool_input.command // ""' <<<"$LW_INPUT" 2>/dev/null)"; then
    LW_PARSED=1
    LW_CWD="$(jq -r '.cwd // ""' <<<"$LW_INPUT" 2>/dev/null)"
  else
    LW_CMD="$LW_INPUT"
  fi
  [ -n "$LW_CWD" ] || LW_CWD="$PWD"
}

# Broad net over the plain text: with no mention, the adapter does nothing.
lw_mentions() {
  local flat
  flat="$(printf '%s' "$LW_CMD" | tr -d "\"'\\\\" | tr -s '[:space:]' ' ')"
  [[ $flat =~ $1 ]]
}

lw_hooks_dir() {
  local d
  for d in "${LW_SELF_DIR%/*}/hooks" "${CLAUDE_PROJECT_DIR:-}/node_modules/@lumina-w/dev-standards/hooks"; do
    if [ -f "$d/guard_protected_commit.sh" ]; then
      (cd "$d" && pwd -P)
      return 0
    fi
  done
  return 1
}

lw_require_parsed() {
  [ "$LW_PARSED" = 1 ] ||
    lw_decide ask "Could not read the command (jq is missing or the JSON is invalid) and it looks like a $1. Confirm it manually."
}

lw_require_hooks() {
  [ -z "${LW_HOOKS:-}" ] || return 0
  LW_HOOKS="$(lw_hooks_dir)" ||
    lw_decide ask "The hooks/ scripts of @lumina-w/dev-standards were not found; this $1 cannot be validated."
}

lw_prepare() {
  lw_require_parsed "$1"
  lw_require_hooks "$1"
}

# Absolute path of $2 relative to $1, or failure if it cannot be known
# without running the shell (variables, globs, `cd -`, `~user`).
lw_resolve() {
  local base="$1" p="$2"
  case $p in
    '~' | '~/'*) p=$HOME${p#\~} ;;
    '~'* | - | '') return 1 ;;
  esac
  case $p in
    *'$'* | *'`'* | *'*'* | *'?'* | *'['*) return 1 ;;
  esac
  case $p in
    /*) ;;
    *)
      [ -n "$base" ] || return 1
      p=$base/$p
      ;;
  esac
  printf '%s' "$p"
}

lw_add() {
  local joined="" a
  for a in "${@:4}"; do joined+="$a$LW_US"; done
  LW_ACTION_KIND+=("$1")
  LW_ACTION_DIR+=("$2")
  LW_ACTION_CONF+=("$3")
  LW_ACTION_ARGS+=("$joined")
}

# lw_args <i>: puts the arguments of action <i> in LW_ARGV.
lw_args() {
  local rest="${LW_ACTION_ARGS[$1]}"
  LW_ARGV=()
  while [ -n "$rest" ]; do
    LW_ARGV+=("${rest%%"$LW_US"*}")
    rest="${rest#*"$LW_US"}"
  done
}

lw_git_action() {
  local dir="$1" conf="$2"
  shift 2
  while [ $# -gt 0 ]; do
    case "$1" in
      -C)
        [ $# -ge 2 ] || return 0
        dir="$(lw_resolve "$dir" "$2")" || dir=""
        shift 2
        ;;
      -c | --namespace | --config-env | --super-prefix)
        [ $# -ge 2 ] || return 0
        shift 2
        ;;
      --git-dir | --work-tree)
        dir=""
        shift 2 || return 0
        ;;
      --git-dir=* | --work-tree=*)
        dir=""
        shift
        ;;
      -*) shift ;;
      *) break ;;
    esac
  done
  [ $# -gt 0 ] || return 0
  case "$1" in
    commit | push | merge | checkout | switch | stash | reset | branch | worktree)
      lw_add "$1" "$dir" "$conf" "${@:2}"
      ;;
  esac
}

# lw_moved_before <i>: the command changes branch before action <i>, so the
# branch it runs on is only known when it executes.
lw_moved_before() {
  local j
  for ((j = 0; j < $1; j++)); do
    case "${LW_ACTION_KIND[j]}" in checkout | switch) return 0 ;; esac
  done
  return 1
}

lw_segment() {
  [ $# -gt 0 ] || return 0
  local t=("$@") n=$# i=0 conf="$LW_GLOBAL_CONF" dir="$LW_DIR_CUR" a
  while [ "$i" -lt "$n" ]; do
    case "${t[i]}" in
      LUMINA_MERGE_CONFIRMED=1) conf=1 ;;
      GIT_DIR=* | GIT_WORK_TREE=*) dir="" ;;
      [A-Za-z_]*=*) ;;
      env | command | exec | nohup | time | sudo | builtin) ;;
      *) break ;;
    esac
    i=$((i + 1))
  done
  [ "$i" -lt "$n" ] || return 0
  case "${t[i]}" in
    cd | pushd)
      i=$((i + 1))
      while [[ ${t[i]:-} == -[LPe@] ]]; do i=$((i + 1)); done
      LW_DIR_CUR="$(lw_resolve "$LW_DIR_CUR" "${t[i]:-$HOME}")" || LW_DIR_CUR=""
      ;;
    popd) LW_DIR_CUR="" ;;
    export)
      for a in "${t[@]:i+1}"; do
        [ "$a" = LUMINA_MERGE_CONFIRMED=1 ] && LW_GLOBAL_CONF=1
      done
      ;;
    git | */git) lw_git_action "$dir" "$conf" "${t[@]:i+1}" ;;
    gh | */gh)
      if [ "${t[i + 1]:-}" = pr ] && [ "${t[i + 2]:-}" = merge ]; then
        lw_add ghmerge "$dir" "$conf" "${t[@]:i+3}"
      fi
      ;;
  esac
}

# Walks the command and fills LW_ACTION_* with each git subcommand the
# adapters look at and each gh pr merge, with the directory it runs in and
# whether it sets the confirmation.
lw_parse() {
  local tok op seg=() skip=0 hd="" hd_state=0 line=""
  LW_DIR_CUR="$LW_CWD"
  LW_GLOBAL_CONF=0
  while IFS= read -r tok; do
    # Heredoc body: ignored up to the line with the delimiter.
    if [ "$hd_state" = 2 ]; then
      if [ "$tok" = ";" ]; then
        [ "$line" = "$hd" ] && hd_state=0
        line=""
      else
        line+="$tok"
      fi
      continue
    fi
    if [ "$skip" = 1 ]; then
      skip=0
      if [ "$hd_state" = 1 ]; then hd="$tok"; fi
      continue
    fi
    case "$tok" in
      ';')
        lw_segment ${seg[@]+"${seg[@]}"}
        seg=()
        [ "$hd_state" = 1 ] && hd_state=2 && line=""
        ;;
      "$LW_US"R*)
        op="${tok#"$LW_US"R}"
        case "$op" in
          *'<<<') skip=1 ;;
          *'<<' | *'<<-') hd_state=1 skip=1 ;;
          *'&'[0-9-] | *'&'[0-9][0-9]) ;;
          *) skip=1 ;;
        esac
        ;;
      *) seg+=("$tok") ;;
    esac
  done < <(jq -r -f "$LW_SELF_DIR/lib/tokenize.jq" <<<"$LW_INPUT")
  lw_segment ${seg[@]+"${seg[@]}"}
}

# lw_run <dir> <conf> <script> [args...]: runs a hooks/ script in <dir>.
# Leaves its stderr in LW_OUT and returns its exit code (3 if <dir> does not
# exist).
lw_run() {
  local dir="$1" conf="$2" script="$3"
  shift 3
  LW_OUT="$(
    cd "$dir" 2>/dev/null || exit 3
    if [ "$conf" = 1 ]; then export LUMINA_MERGE_CONFIRMED=1; else unset LUMINA_MERGE_CONFIRMED; fi
    bash "$LW_HOOKS/$script" "$@" 2>&1 >/dev/null
  )"
}

# lw_verdict <rc> <description>: 1 = immediate deny, any other non-zero = ask.
lw_verdict() {
  case "$1" in
    0) return 0 ;;
    1) lw_decide deny "$LW_OUT" ;;
    *) lw_want_ask "Could not evaluate $2 (code $1). $LW_OUT" ;;
  esac
}
