# shellcheck shell=bash
# What may-merge and prerequisites share about a feature's prerequisites in other repositories. Sourced after ../lib.sh,
# never run. bash 3.2. Needs git and jq.
#   prereq_entries FILE    one `id<TAB>name` line per entry of FILE's `## Prerequisites in other repositories` section,
#                          in the listed order; nothing when FILE or the section is missing. Exit 1, printing why, for a
#                          line of the section that cannot be read.
#   prereq_path NAME       the main checkout of NAME (host/related-repo). Exit 1, printing why.
#   prereq_landed PATH ID  has ID landed in the repository at PATH? Fetches there, then asks origin's dev branch and, when
#                          that does not list it, origin's production branch, both as that repository's adapter names them.
#                          Exit 0 landed, 1 open, 2 printing why it cannot be told.
readonly PREREQ_HEADING='## Prerequisites in other repositories'
readonly PREREQ_LINE_RE='^- #?([^ ]+) in ([^ ]+) \(.*\)$'
readonly PREREQ_ID=1
readonly PREREQ_NAME=2
readonly PREREQ_LANDED_NO=1
readonly PREREQ_UNKNOWN=2
# Found now: a script started by a relative path finds nothing after it changes folder.
PREREQ_LANDED_REFS="$(kit_tool landed-refs)"
PREREQ_RELATED="$(kit_tool related-repo)"

prereq_entries() {
  local line id name
  [ -f "$1" ] || return 0
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    # shellcheck disable=SC2015  # any failure is a bad line
    [[ $line =~ $PREREQ_LINE_RE ]] && id="${BASH_REMATCH[$PREREQ_ID]}" && name="${BASH_REMATCH[$PREREQ_NAME]}" && valid_item_id "$id" ||
      { echo "cannot read the line '$line' under '$PREREQ_HEADING'. Write it as '- <id> in <name> (<reason>)'"; return 1; }
    printf '%s\t%s\n' "$id" "$name"
  done < <(HEADING="$PREREQ_HEADING" awk '{ sub(/[ \t\r]+$/, "") } $0 == ENVIRON["HEADING"] { on = 1; next } /^## / { on = 0 } on' "$1")
}

prereq_path() {
  local out
  out="$("$PREREQ_RELATED" "$1" 2>&1 </dev/null)" || { echo "${out#related-repo: }"; return 1; }
  printf '%s\n' "$out"
}

# A subshell: the folder and the variables of this repository are left behind.
prereq_landed() (
  # shellcheck disable=SC2046  # one variable name per word
  unset $(git rev-parse --local-env-vars) AGENT_KIT_PROJECT
  cd "$1" || { echo "cannot enter $1"; exit "$PREREQ_UNKNOWN"; }
  GIT_TERMINAL_PROMPT=0 git fetch -q --prune "$LIB_ORIGIN" </dev/null >/dev/null 2>&1 ||
    { echo "git fetch failed in $1"; exit "$PREREQ_UNKNOWN"; }
  dev="$(project_key "$LIB_KEY_DEV_BRANCH")"
  prod="$(project_key .environments.prod.branch)"
  seen=""
  for branch in "${dev:-$LIB_DEFAULT_BRANCH}" "${prod:-$LIB_DEFAULT_BRANCH}"; do
    git show-ref --verify --quiet "$LIB_ORIGIN_REFS$branch" || continue
    seen=1; rc=0
    out="$("$PREREQ_LANDED_REFS" "$2" "$LIB_ORIGIN/$branch" 2>&1 </dev/null)" || rc=$?
    case "$rc" in
      0) exit 0 ;;
      "$PREREQ_LANDED_NO") ;;
      *) tr '\n' ' ' <<<"$out"; exit "$PREREQ_UNKNOWN" ;;
    esac
  done
  [ -n "$seen" ] || { echo "$1 has neither $LIB_ORIGIN/${dev:-$LIB_DEFAULT_BRANCH} nor $LIB_ORIGIN/${prod:-$LIB_DEFAULT_BRANCH}"; exit "$PREREQ_UNKNOWN"; }
  exit "$PREREQ_LANDED_NO"
)
