# shellcheck shell=bash
# Fixtures for the reviewed-commit rule, shared by the guard hooks' tests and the landing suites. It writes the records of
# kit-bin/gates/reviewed by hand, in the format of its header, so a test states what was reviewed without running that tool.
# The default time of a record is long before any fixture's message, so the record was made before the owner's word.
if [ -z "${RV_LOADED:-}" ]; then
  readonly RV_LOADED=1
  readonly RV_AT=2020-01-01T00:00:00.000Z
  readonly RV_HOST=https://example.invalid/o/r
  readonly RV_REVIEWED_SUBDIR=agent-kit/reviewed
  readonly RV_REQUESTS_SUBDIR=agent-kit/requests
fi

rv_common() { git -C "$1" rev-parse --path-format=absolute --git-common-dir; }
rv_sha() { git -C "$1" rev-parse "${2:-HEAD}"; }   # rv_sha DIR [REV]
# rv_commit DIR: a repository with no commit gets one.
rv_commit() {
  git -C "$1" rev-parse -q --verify HEAD >/dev/null 2>&1 ||
    git -C "$1" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m init
}
rv_item() { [[ "${1#*/}" =~ ^([A-Z][A-Z0-9]*-[0-9]+|[0-9]+)- ]] && printf '%s' "${BASH_REMATCH[1]}"; return 0; }   # rv_item BRANCH

# rv_record DIR BRANCH [HEAD] [ITEM] [LINK] [AT]: one line in the record of BRANCH; HEAD defaults to the folder's HEAD.
rv_record() {
  local file head; head="${3:-$(rv_sha "$1")}"; file="$(rv_common "$1")/$RV_REVIEWED_SUBDIR/$2.jsonl"
  mkdir -p "${file%/*}"
  jq -nc --arg b "$2" --arg h "$head" --arg i "${4:-}" --arg c "${5:-}" --arg a "${6:-$RV_AT}" \
    'def opt(v): if v == "" then null else v end; {repo: null, branch: $b, item: opt($i), cr: opt($c), base: null, head: $h, at: $a}' >>"$file"
}

# rv_requests DIR NUMBER...: the folder's HEAD is reviewed for each request NUMBER of $RV_HOST.
rv_requests() {
  local dir="$1" n; shift
  rv_commit "$dir"
  for n in "$@"; do rv_record "$dir" "rv/pr-$n" "" "" "$RV_HOST/pull/$n"; done
}
# rv_items DIR ID...: the folder's HEAD is reviewed for each item ID.
rv_items() {
  local dir="$1" i; shift
  rv_commit "$dir"
  for i in "$@"; do rv_record "$dir" "rv/item-$i" "" "$i"; done
}
# rv_branches DIR: every local branch, and every branch a request record names, is reviewed at its tip (a branch that does
# not exist: at the folder's HEAD).
rv_branches() {
  local dir="$1" common branch head
  rv_commit "$dir"
  common="$(rv_common "$dir")"
  while IFS= read -r branch; do
    [ -n "$branch" ] || continue
    head="$(git -C "$dir" rev-parse -q --verify "refs/heads/$branch" || rv_sha "$dir")"
    rv_record "$dir" "$branch" "$head" "$(rv_item "$branch")"
  done < <( { git -C "$dir" for-each-ref --format='%(refname:short)' refs/heads
    [ ! -d "$common/$RV_REQUESTS_SUBDIR" ] || find "$common/$RV_REQUESTS_SUBDIR" -type f -name '*.json' -exec jq -r '.branch // empty' {} +
  } | sort -u)
}
# rv_proof DIR FILE...: each FILE of DIR is a playtest record whose Head is the folder's HEAD.
rv_proof() {
  local dir="$1" f; shift
  for f in "$@"; do printf '# Playtest\n\nHead: %s\nVerdict: ready\n' "$(rv_sha "$dir")" >"$dir/$f"; done
}
