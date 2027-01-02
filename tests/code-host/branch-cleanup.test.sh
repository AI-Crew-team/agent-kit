#!/usr/bin/env bash
# The drivers' part of branch cleanup: `branch NAME` (github, gitlab, git), GitLab's source branch removal on `open`, and
# the GitHub driver deleting a request's head after its merge. `gh` and `glab` are fakes over a made-up repository state.
# origin keeps a github.com or gitlab URL, and git reaches the local bare repository through a fake ssh.
#
# Interface fixed here (the brief leaves the calls open): the GitHub driver reads with `gh pr list`, `gh pr view` and REST
# `gh api` (not GraphQL), the GitLab driver with REST `glab api`.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_NONE=3 ONE_LINE=1 PR=7
readonly ISO=2026-01-10T10:00:00Z
readonly GL_ISO=2026-01-10T12:00:00.000+02:00   # the same moment as ISO, as GitLab may write it
readonly REPO_PATH=o/r GL_PATH=g/p
readonly SETTING_NONE='{"remove_merged_branches": "none"}' SETTING_WORKTREES_NONE='{"remove_finished_worktrees": "none"}'
readonly REMOVE_FIELD="remove_source_branch=true" QUEUED=queued TEXT_WRITTEN="text: written"
readonly LONG_SOURCES="develop main qa release/1.2 release staging prod production dev"
readonly H1=1111111111111111111111111111111111111111 H2=2222222222222222222222222222222222222222 H3=3333333333333333333333333333333333333333
readonly MERGED_LINE="merged $H1"
readonly FEW_BRANCHES=3 MANY_BRANCHES=40 MANY=150 TWO_PAGES=2 FIRST_PAGE=1
readonly OTHER_BASES="main qa feat/7-int other" STATE_OPENED_LIST=opened
readonly PR_A=1 PR_B=2 PR_FORK=3 PR_CLOSED=4 PR_ELSE=5 PR_STACKED=8 PR_OPEN=9
readonly TAB=$'\t' BASELINE_ANCIENT=1 NO_WRITE=400 NO_READ=200 BACK_TO_RW=600 DEFAULT_OTHER=trunk
readonly SAY_DEL_REMOTE="deleted remote branch" SAY_DEL="deleted branch" SAY_BACK="to bring it back:"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME/.config/agent-kit"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_SETTINGS
settings="$HOME/.config/agent-kit/settings.json"
ch="$src/kit/bin/host/code-host"; gh_drv="$src/kit/bin/host/code-host-github"; gl_drv="$src/kit/bin/host/code-host-gitlab"
same() { [ "$2" = "$3" ] || { echo "  $1: want [$2], got [$3]"; fails=$((fails+1)); }; }

# ssh: `ssh [options] git@host 'git-upload-pack 'path''` runs against $BARE, and against $FORK for a path under fork/.
cat >"$tmp/ssh" <<'SSH'
#!/usr/bin/env bash
last="${!#}"
case "$last" in *fork/*) dir="$FORK" ;; *) dir="$BARE" ;; esac
case "$last" in git-upload-pack*|git-receive-pack*) exec "${last%% *}" "$dir" ;; esac
exit 1
SSH
chmod +x "$tmp/ssh"; export GIT_SSH_COMMAND="$tmp/ssh" GIT_SSH_VARIANT=simple

# The fake host state, $STATE: prs.json (GitHub's shape, as `gh pr list --json` names the fields), protected (names, one per
# line), branches (names the host has), fail (every call fails), queue (a merge is queued), failpage / cutpage (the number of
# the page of the merged list that fails, or comes half). branchanswer, ruleanswer, stands: the whole answer about a branch,
# about its rules, and about where a request stands. noanswer (glab): the state whose list of requests gets no answer.
# limit: how many calls the host answers with its rate limit (limitmsg, on stderr); with limitonly, only calls whose
# arguments hold that text. Each such call is one line in `limited`. `sleep` is a fake that notes its argument in `slept`.
export STATE="$tmp/state"
mkdir -p "$tmp/bin"
cat >"$tmp/bin/gh" <<'GH'
#!/usr/bin/env bash
{ printf '%s\037' "$@"; printf '\n'; } >>"$STATE/calls"
if [ -e "$STATE/limit" ] && [ "$(cat "$STATE/limit")" -gt 0 ] && [[ "$*" == *"$(cat "$STATE/limitonly" 2>/dev/null)"* ]]; then
  echo $(($(cat "$STATE/limit") - 1)) >"$STATE/limit"; echo x >>"$STATE/limited"; cat "$STATE/limitmsg" >&2; exit 1
fi
[ ! -e "$STATE/fail" ] || { echo "gh: could not connect" >&2; exit 1; }
jqx=""; head=""; base=""; state=""; path=""; q=(); per=""; page=1
cmd="${1:-} ${2:-}"
if [ "${1:-}" = api ]; then
  shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --jq|-q) jqx="$2"; shift 2 ;;
      --hostname|-X|--method|-H) shift 2 ;;
      -f|-F) q+=("$2"); shift 2 ;;
      --paginate|--slurp) shift ;;
      *) path="$1"; shift ;;
    esac
  done
  path="${path#/}"; path="${path//\{owner\}/o}"; path="${path//\{repo\}/r}"
  case "$path" in *\?*) IFS='&' read -r -a more <<<"${path#*\?}"; q+=(${more[@]+"${more[@]}"}); path="${path%%\?*}" ;; esac
  for kv in ${q[@]+"${q[@]}"}; do
    v="${kv#*=}"; v="${v//%2F//}"; v="${v//%3A/:}"
    case "${kv%%=*}" in head) head="${v#*:}" ;; base) base="$v" ;; state) state="$v" ;; per_page) per="$v" ;; page) page="$v" ;; esac
  done
  path="${path//%2F//}"
  out() { if [ -n "$jqx" ]; then jq -r "$jqx" <<<"$1"; else printf '%s\n' "$1"; fi; }
  protected() { grep -qxF -- "$1" "$STATE/protected" 2>/dev/null; }
  missing() { echo '{"message":"Branch not found","status":"404"}'; echo "gh: Branch not found (HTTP 404)" >&2; exit 1; }
  rest='[.[] | {number, html_url: .url, updated_at: (.updatedAt // .mergedAt), state: (if .state == "OPEN" then "open" else "closed" end), draft: .isDraft, merged_at: .mergedAt,
    head: {ref: .headRefName, sha: .headRefOid, repo: {full_name: (if .isCrossRepository then "fork/r" else "o/r" end)}},
    base: {ref: .baseRefName, repo: {full_name: "o/r"}}, merge_commit_sha: (.mergeCommit.oid // null)}]'
  case "$path" in
    graphql)   # where a request stands, merge queue included; or the repository (`info`)
      case "${q[*]}" in *defaultBranchRef*) out '{"data":{"viewer":{"login":"me"},"repository":{"defaultBranchRef":{"name":"main"},"mergeCommitAllowed":true,"squashMergeAllowed":true,"rebaseMergeAllowed":false}}}'; exit 0 ;; esac
      [ ! -e "$STATE/unread" ] || { rm "$STATE/unread"; echo "gh: could not connect" >&2; exit 1; }   # once
      [ ! -e "$STATE/stands" ] || { cat "$STATE/stands"; exit 0; }
      n=""; for kv in ${q[@]+"${q[@]}"}; do case "$kv" in number=*) n="${kv#number=}" ;; esac; done
      out "$(jq -c --arg n "$n" '{data: {repository: {pullRequest: (.[] | select((.number | tostring) == $n)
        | {id: "PR", state, mergeCommit, isInMergeQueue, autoMergeRequest})}}}' "$STATE/prs.json")" ;;
    repos/o/r) out '{"default_branch":"main","full_name":"o/r","owner":{"login":"o"}}' ;;
    repos/o/r/branches/*/protection) n="${path#repos/o/r/branches/}"; n="${n%/protection}"; protected "$n" || missing; out '{}' ;;
    repos/o/r/rules/branches/*) [ ! -e "$STATE/norules" ] || missing; [ ! -e "$STATE/ruleanswer" ] || { cat "$STATE/ruleanswer"; exit 0; }
      n="${path#repos/o/r/rules/branches/}"; if protected "$n"; then out '[{"type":"deletion"}]'; else out '[]'; fi ;;
    repos/o/r/branches/*) [ ! -e "$STATE/branchanswer" ] || { cat "$STATE/branchanswer"; exit 0; }
      n="${path#repos/o/r/branches/}"; grep -qxF -- "$n" "$STATE/branches" 2>/dev/null || missing
      if protected "$n"; then p=true; else p=false; fi; out "$(jq -nc --arg n "$n" --argjson p "$p" '{name: $n, protected: $p}')" ;;
    repos/o/r/pulls)
      [ "$page" != "$(cat "$STATE/failpage" 2>/dev/null)" ] || { echo "gh: API rate limit exceeded (HTTP 403)" >&2; exit 1; }
      answer="$(jq -c --arg h "$head" --arg b "$base" --arg s "${state:-open}" \
        "[.[] | select((\$h == \"\" or .headRefName == \$h) and (\$b == \"\" or .baseRefName == \$b) and (\$s == \"all\" or ((.state == \"OPEN\") == (\$s == \"open\"))))] | $rest" "$STATE/prs.json")"
      [ -z "$per" ] || answer="$(jq -c --argjson n "$per" --argjson p "$page" 'sort_by(.updated_at) | reverse | .[($p - 1) * $n:$p * $n]' <<<"$answer")"
      if [ "$page" = "$(cat "$STATE/cutpage" 2>/dev/null)" ]; then printf '%s' "${answer:0:${#answer}/2}"; else out "$answer"; fi ;;
    *) echo "fake gh: unsupported api path '$path'" >&2; exit 1 ;;
  esac
  exit 0
fi
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do
  case "${args[i]}" in
    --jq|-q) jqx="${args[i+1]:-}" ;;
    --head|-H) head="${args[i+1]:-}" ;;
    --base|-B) base="${args[i+1]:-}" ;;
    --state|-s) state="${args[i+1]:-}" ;;
  esac
done
out() { if [ -n "$jqx" ]; then jq -r "$jqx" <<<"$1"; else printf '%s\n' "$1"; fi; }
one() { jq -c --arg n "${1##*/}" '.[] | select((.number | tostring) == $n)' "$STATE/prs.json"; }
case "$cmd" in
  "pr list")
    out "$(jq -c --arg h "$head" --arg b "$base" --arg s "${state:-open}" '[.[] | select(($h == "" or .headRefName == $h) and ($b == "" or .baseRefName == $b) and ($s == "all" or (.state | ascii_downcase) == $s))]' "$STATE/prs.json")" ;;
  "pr view") out "$(one "$3")" ;;
  "pr merge")
    if [ -e "$STATE/queue" ]; then filter='.isInMergeQueue = true'; else filter='.state = "MERGED" | .mergedAt = "2026-01-10T10:00:00Z" | .mergeCommit = {oid: "1111111111111111111111111111111111111111"}'; fi
    jq -c --arg n "${3##*/}" "map(if (.number | tostring) == \$n then $filter else . end)" "$STATE/prs.json" >"$STATE/prs.t" && mv "$STATE/prs.t" "$STATE/prs.json" ;;
  *) echo "fake gh: unsupported $cmd" >&2; exit 1 ;;
esac
GH
cat >"$tmp/bin/glab" <<'GLAB'
#!/usr/bin/env bash
{ printf '%s\037' "$@"; printf '\n'; } >>"$STATE/calls"
if [ -e "$STATE/limit" ] && [ "$(cat "$STATE/limit")" -gt 0 ] && [[ "$*" == *"$(cat "$STATE/limitonly" 2>/dev/null)"* ]]; then
  echo $(($(cat "$STATE/limit") - 1)) >"$STATE/limit"; echo x >>"$STATE/limited"; cat "$STATE/limitmsg" >&2; exit 1
fi
[ ! -e "$STATE/fail" ] || { echo "glab: could not connect" >&2; exit 1; }
method=""; path=""; q=()
while [ $# -gt 0 ]; do
  case "$1" in
    api|--paginate) shift ;;
    --hostname) shift 2 ;;
    -X|--method) method="$2"; shift 2 ;;
    -f|-F) q+=("$2"); shift 2 ;;
    *) path="$1"; shift ;;
  esac
done
case "$path" in *\?*) IFS='&' read -r -a more <<<"${path#*\?}"; q+=(${more[@]+"${more[@]}"}); path="${path%%\?*}" ;; esac
source_b=""; target_b=""; state=""
for kv in ${q[@]+"${q[@]}"}; do
  v="${kv#*=}"; v="${v//%2F//}"
  case "${kv%%=*}" in source_branch) source_b="$v" ;; target_branch) target_b="$v" ;; state) state="$v" ;; esac
done
missing() { echo '{"message":"404 Not found"}'; echo "glab: 404 Not found (HTTP 404)" >&2; exit 1; }
protected() { grep -qxF -- "$1" "$STATE/protected" 2>/dev/null; }
mrs() { jq -c '[.[] | {iid: .number, web_url: .url, state: ({OPEN: "opened", MERGED: "merged", CLOSED: "closed"}[.state]), draft: .isDraft,
  source_branch: .headRefName, target_branch: .baseRefName, sha: .headRefOid, merged_at: .mergedAt, created_at: "2026-01-09T10:00:00Z",
  project_id: 1, target_project_id: 1, source_project_id: (if .isCrossRepository then 2 else 1 end)}]' "$STATE/prs.json"; }
case "$path" in
  user) echo '{"username":"me"}' ;;
  projects/g%2Fp) echo '{"id":1,"default_branch":"main","merge_method":"merge"}' ;;
  projects/g%2Fp/protected_branches) if [ -s "$STATE/protected" ]; then jq -Rsc 'split("\n") | map(select(length > 0) | {name: .})' "$STATE/protected"; else echo '[]'; fi ;;
  projects/g%2Fp/protected_branches/*) n="${path##*/}"; n="${n//%2F//}"; protected "$n" || missing; jq -nc --arg n "$n" '{name: $n}' ;;
  projects/g%2Fp/repository/branches)
    [ ! -e "$STATE/brancheslist" ] || { cat "$STATE/brancheslist"; exit 0; }
    while IFS= read -r n; do if protected "$n"; then p=true; else p=false; fi; jq -nc --arg n "$n" --argjson p "$p" '{name: $n, protected: $p}'; done <"$STATE/branches" | jq -cs . ;;
  projects/g%2Fp/repository/branches/*) [ ! -e "$STATE/branchanswer" ] || { cat "$STATE/branchanswer"; exit 0; }
    n="${path##*/}"; n="${n//%2F//}"; grep -qxF -- "$n" "$STATE/branches" 2>/dev/null || missing
    if protected "$n"; then p=true; else p=false; fi; jq -nc --arg n "$n" --argjson p "$p" '{name: $n, protected: $p}' ;;
  projects/g%2Fp/merge_requests)
    [ ! -e "$STATE/noanswer" ] || [ "$state" != "$(cat "$STATE/noanswer")" ] || exit 0
    if [ "$method" = POST ]; then echo '{"iid":9,"web_url":"https://gitlab.example.com/g/p/-/merge_requests/9"}'
    else answer="$(mrs | jq -c --arg s "$source_b" --arg t "$target_b" --arg st "$state" '[.[] | select(($s == "" or .source_branch == $s) and ($t == "" or .target_branch == $t) and ($st == "" or $st == "all" or .state == $st))]')"
      if [ -e "$STATE/cutpage" ]; then printf '%s' "${answer:0:${#answer}/2}"; else printf '%s\n' "$answer"; fi; fi ;;
  projects/g%2Fp/merge_requests/*) if [ "$method" = PUT ]; then echo '{}'; else mrs | jq -c --arg n "${path##*/}" '.[] | select((.iid | tostring) == $n)'; fi ;;
  *) echo "fake glab: unexpected $method $path" >&2; exit 1 ;;
esac
GLAB
cat >"$tmp/bin/sleep" <<'SLEEP'
#!/usr/bin/env bash
echo "$1" >>"$STATE/slept"
SLEEP
chmod +x "$tmp/bin/gh" "$tmp/bin/glab" "$tmp/bin/sleep"
export PATH="$tmp/bin:$PATH"

reset() { rm -rf "$STATE"; mkdir -p "$STATE"; echo '[]' >"$STATE/prs.json"; : >"$STATE/calls"; : >"$STATE/protected"; : >"$STATE/branches"; rm -f "$settings"; }
# pr NUMBER STATE HEAD_BRANCH HEAD_SHA BASE [FORK] [DRAFT] [MERGED_AT]
pr() {
  jq -c --argjson n "$1" --arg s "$2" --arg h "$3" --arg o "$4" --arg b "$5" --argjson f "${6:-false}" --argjson d "${7:-false}" --arg m "${8:-}" --arg u "$URL_BASE$1" \
    '. += [{number: $n, url: $u, state: $s, headRefName: $h, headRefOid: $o, baseRefName: $b, isDraft: $d, isCrossRepository: $f,
      headRepositoryOwner: {login: (if $f then "fork" else "o" end)}, mergedAt: (if $m == "" then null else $m end), isInMergeQueue: false, autoMergeRequest: null, mergeCommit: null, title: "Add x"}]' \
    "$STATE/prs.json" >"$STATE/prs.t" && mv "$STATE/prs.t" "$STATE/prs.json"
}
newrepo() {   # newrepo NAME URL: clone-like repository with a bare origin behind the URL; main and develop pushed
  R="$tmp/$1"; BARE="$tmp/$1.git"; export BARE
  git init -q --bare -b main "$BARE"; git init -q -b main "$R"
  git -C "$R" config user.email t@example.com; git -C "$R" config user.name t; git -C "$R" config commit.gpgsign false
  printf '{"environments": {"dev": {"branch": "develop"}, "test": {"branch": "qa"}, "prod": {"branch": "main"}}}\n' >"$R/agent-kit.json"
  git -C "$R" add -A; git -C "$R" commit -q -m base; git -C "$R" branch develop
  git -C "$R" remote add origin "$2"; git -C "$R" push -q origin main develop
}
feature() {   # feature NAME: branch NAME with one commit, pushed; HEAD_SHA is its tip
  git -C "$R" checkout -q -b "$1" develop; git -C "$R" commit -q --allow-empty -m "work on $1"; HEAD_SHA="$(git -C "$R" rev-parse HEAD)"
  git -C "$R" push -q origin "$1"; git -C "$R" checkout -q develop; echo "$1" >>"$STATE/branches"
}
remote_sha() { git -C "$BARE" rev-parse --verify --quiet "refs/heads/$1" 2>/dev/null; }
branch_info() { ( cd "$R" && "$ch" branch "$1" 2>"$tmp/err" ); }
q() { jq -c "$1" <<<"$out" 2>/dev/null; }

URL_BASE="https://github.com/$REPO_PATH/pull/"
reset; newrepo gh "git@github.com:$REPO_PATH.git"
# --- the git driver: the host has no requests ----------------------------------------------------------------------------------------
git init -q "$tmp/plain"; (cd "$tmp/plain" && "$ch" branch feat/x >/dev/null 2>&1); check "git: branch" "$EXIT_NONE" "$?"
(cd "$tmp/plain" && "$ch" merged develop 2026-01-10T10:00:00Z >/dev/null 2>&1); check "git: merged" "$EXIT_NONE" "$?"

# --- `branch NAME`, both hosts --------------------------------------------------------------------------------------------------------
branch_cases() {   # branch_cases HOST
  local h="$1"
  reset; echo feat/x >"$STATE/branches"
  pr "$PR_A" MERGED feat/x "$H1" develop false false "$ISO"
  pr "$PR_B" MERGED feat/x "$H2" develop false false "$ISO"
  pr "$PR_FORK" MERGED feat/x "$H3" develop true false "$ISO"      # a fork's
  pr "$PR_CLOSED" CLOSED feat/x "$H3" develop
  pr "$PR_ELSE" MERGED feat/elsewhere "$H3" develop false false "$ISO"
  out="$(branch_info feat/x)"; check "$h: branch" 0 "$?"
  same "$h: protected" false "$(q .protected)"; same "$h: open" false "$(q .open)"
  same "$h: merged heads: this repository's merged requests of this branch" "[\"$H1\",\"$H2\"]" "$(q '[.merged[].head] | sort')"
  same "$h: base and merge time in UTC" "[\"develop\",\"$ISO\"]" "$(q '.merged[0] | [.base, .merged_at]')"
  same "$h: the link" "\"$URL_BASE$PR_A\"" "$(q '[.merged[] | select(.head == "'"$H1"'")][0].url')"
  # open: the branch is the source
  reset; echo feat/x >"$STATE/branches"; pr "$PR_A" OPEN feat/x "$H1" develop
  out="$(branch_info feat/x)"; same "$h: open as source" true "$(q .open)"
  reset; echo feat/x >"$STATE/branches"; pr "$PR_A" OPEN feat/x "$H1" develop false true
  out="$(branch_info feat/x)"; same "$h: a draft counts" true "$(q .open)"
  # open: a request stacked on the branch
  reset; echo feat/x >"$STATE/branches"; pr "$PR_A" MERGED feat/x "$H1" develop false false "$ISO"; pr "$PR_B" OPEN feat/child "$H2" feat/x
  out="$(branch_info feat/x)"; same "$h: open as target (stacked)" true "$(q .open)"
  # a fork's request from a branch of the same name is not this repository's
  reset; echo feat/x >"$STATE/branches"; pr "$PR_A" OPEN feat/x "$H1" develop true
  out="$(branch_info feat/x)"; same "$h: a fork's open request" false "$(q .open)"
  reset; echo feat/x >"$STATE/branches"; echo feat/x >"$STATE/protected"
  out="$(branch_info feat/x)"; same "$h: protected" true "$(q .protected)"; same "$h: no merged request" "[]" "$(q .merged)"
  # a branch the host no longer has (deleted after the merge) still has its merged requests
  reset; pr "$PR_A" MERGED feat/gone "$H1" develop false false "$ISO"
  out="$(branch_info feat/gone)"; check "$h: a branch gone from the host" 0 "$?"; same "$h: gone: not protected" false "$(q .protected)"
  same "$h: gone: merged" "[\"$H1\"]" "$(q '[.merged[].head]')"
  reset; : >"$STATE/fail"
  out="$(branch_info feat/x)"; rc=$?
  { [ "$rc" != 0 ] && [ "$rc" != "$EXIT_NONE" ]; } || { echo "  $h: unreachable host: exit $rc (want a failure other than 3)"; fails=$((fails+1)); }
  same "$h: unreachable host prints no JSON" "" "$out"
}
branch_cases github
URL_BASE="https://gitlab.example.com/$GL_PATH/-/merge_requests/"
reset; newrepo gl "git@gitlab.example.com:$GL_PATH.git"
branch_cases gitlab
# GitLab writes offsets and fractions; the contract is UTC
reset; echo feat/x >"$STATE/branches"; pr "$PR_A" MERGED feat/x "$H1" develop false false "$GL_ISO"
out="$(branch_info feat/x)"; same "gitlab: merged_at normalised" "\"$ISO\"" "$(q '.merged[0].merged_at')"

# --- GitLab: a new request asks for source branch removal (Done when 9) ------------------------------------------------------------------
opened() {   # opened BRANCH BASE: push BRANCH (made from develop) through `open`; OUT and the calls
  git -C "$R" checkout -q -B "$1" develop; git -C "$R" commit -q --allow-empty -m "c $1 $RANDOM"
  out="$(cd "$R" && printf 'T\nD\n' | "$gl_drv" open "$2" 2>"$tmp/err")"; rc=$?
  git -C "$R" checkout -q develop 2>/dev/null
}
asks_removal() { grep -qxF -- "$REMOVE_FIELD" < <(tr '\037' '\n' <"$STATE/calls"); }   # no pipe: grep -q can close one early
reset; opened feat/gl develop; check "gitlab open" 0 "$rc"
asks_removal || { echo "  gitlab open: no $REMOVE_FIELD"; fails=$((fails+1)); }
contains "gitlab open: output as before" "$TEXT_WRITTEN" "$out"
reset; echo "$SETTING_NONE" >"$settings"; opened feat/gl2 develop; check "gitlab open, none" 0 "$rc"
! asks_removal || { echo "  gitlab open with none: asks for removal"; fails=$((fails+1)); }
reset; echo "$SETTING_WORKTREES_NONE" >"$settings"; opened feat/gl3 develop
asks_removal || { echo "  gitlab open: the worktree setting must not turn removal off"; fails=$((fails+1)); }
# only a request into the dev branch asks for removal: another target, an item's integration branch included, keeps its source
i=0
for b in $OTHER_BASES; do
  i=$((i + 1)); reset; opened "feat/into$i" "$b"; check "gitlab open into $b" 0 "$rc"
  contains "gitlab open into $b: a request was made" "target_branch=$b" "$(tr '\037' '\n' <"$STATE/calls")"
  ! asks_removal || { echo "  gitlab open into $b: asks for removal"; fails=$((fails+1)); }
done
git -C "$R" push -q origin develop:refs/heads/qa
i=0
for n in $LONG_SOURCES; do   # a fresh repository each: `release` and `release/1.2` cannot both be refs. Into dev, or the
  i=$((i + 1)); reset; newrepo "gl-long$i" "git@gitlab.example.com:$GL_PATH.git"   # base rule would hide the guard
  if [ "$n" = develop ]; then
    git -C "$R" checkout -q develop; git -C "$R" commit -q --allow-empty -m "release $n"
    out="$(cd "$R" && printf 'T\nD\n' | "$gl_drv" open main 2>"$tmp/err")"; rc=$?
  else opened "$n" develop; fi
  check "gitlab open from $n" 0 "$rc"
  contains "gitlab open from $n: a request was made" "source_branch=$n" "$(tr '\037' '\n' <"$STATE/calls")"
  ! asks_removal || { echo "  gitlab open from $n: a long-lived source must not be removed"; fails=$((fails+1)); }
done
# in doubt, a new request asks for no removal
readonly BROKEN_GL='not json {' NO_DEV_GL='{"environments": {"prod": {"branch": "main"}}}'
i=0
for content in "" "$BROKEN_GL" "$NO_DEV_GL"; do
  i=$((i + 1)); reset; newrepo "gl-doubt$i" "git@gitlab.example.com:$GL_PATH.git"
  if [ -n "$content" ]; then printf '%s\n' "$content" >"$R/agent-kit.json"; else rm "$R/agent-kit.json"; fi
  opened "feat/doubt$i" develop; check "gitlab open, doubt [$content]" 0 "$rc"
  ! asks_removal || { echo "  gitlab open, doubt [$content]: asks for removal"; fails=$((fails+1)); }
done
reset; newrepo gl-plan "git@gitlab.example.com:$GL_PATH.git"
printf '%s\n' '{"environments": {"dev": {"branch": "develop"}}, "planning": {"branch": "plans"}}' >"$R/agent-kit.json"
opened plans develop; check "gitlab open from a planning branch" 0 "$rc"
! asks_removal || { echo "  gitlab open: a fixed planning branch is removed"; fails=$((fails+1)); }

# the remote's default branch, asked live: an unlisted one and master are never removed
for n in "$DEFAULT_OTHER" master; do
  reset; newrepo "gl-def-$n" "git@gitlab.example.com:$GL_PATH.git"; git -C "$R" push -q origin "develop:refs/heads/$n"
  [ "$n" != "$DEFAULT_OTHER" ] || git -C "$BARE" symbolic-ref HEAD "refs/heads/$n"
  opened "$n" develop; check "gitlab open from $n" 0 "$rc"
  contains "gitlab open from $n: a request was made" "source_branch=$n" "$(tr '\037' '\n' <"$STATE/calls")"
  ! asks_removal || { echo "  gitlab open from $n: asks for removal"; fails=$((fails+1)); }
done
# deleted before at this commit, so brought back: after a local deletion, and after a remote-only one; and no usable log
old_log() { mkdir -p "$R/.git/agent-kit"; printf '%s\tremote\tfeat/other\t%s\tcopy\n' "$ISO" "$H3" >"$R/.git/agent-kit/deleted-branches.tsv"; }
brought_back() {   # brought_back LABEL KIND [COPY]
  reset; newrepo "gl-back-$1" "git@gitlab.example.com:$GL_PATH.git"
  git -C "$R" checkout -q -b feat/back develop; git -C "$R" commit -q --allow-empty -m back; local sha; sha="$(git -C "$R" rev-parse HEAD)"
  mkdir -p "$R/.git/agent-kit"; printf '%s\t%s\tfeat/back\t%s%s\n' "$ISO" "$2" "$sha" "${3:+$TAB$3}" >"$R/.git/agent-kit/deleted-branches.tsv"
  out="$(cd "$R" && printf 'T\nD\n' | "$gl_drv" open develop 2>"$tmp/err")"; rc=$?
  check "gitlab open, $1" 0 "$rc"; contains "gitlab open, $1: a request was made" "source_branch=feat/back" "$(tr '\037' '\n' <"$STATE/calls")"
  ! asks_removal || { echo "  gitlab open, $1: asks for removal"; fails=$((fails+1)); }
}
brought_back local local
reset; newrepo gl-oldlog "git@gitlab.example.com:$GL_PATH.git"; old_log; opened feat/oldlog develop
check "gitlab open, a log with other lines" 0 "$rc"
asks_removal || { echo "  gitlab open with a log of other branches: no $REMOVE_FIELD"; fails=$((fails+1)); }
brought_back remote remote no-copy
reset; newrepo gl-nolog "git@gitlab.example.com:$GL_PATH.git"; mkdir -p "$R/.git/agent-kit/deleted-branches.tsv"
opened feat/nolog develop; check "gitlab open, no log" 0 "$rc"
! asks_removal || { echo "  gitlab open without a usable log: asks for removal"; fails=$((fails+1)); }

reset; pr "$PR_OPEN" OPEN feat/gl4 "$H1" develop; opened feat/gl4 develop; check "gitlab open, one already open" 0 "$rc"
! grep -q "remove_source_branch" "$STATE/calls" || { echo "  gitlab open: an existing request is changed"; fails=$((fails+1)); }

# --- GitHub: the kit's merge deletes the head branch (Done when 9, 5) ----------------------------------------------------------------------
URL_BASE="https://github.com/$REPO_PATH/pull/"
m=0
prepare() {   # prepare [HEAD_BRANCH] [FORK]: a fresh repository with an open request PR from HEAD_BRANCH into develop
  m=$((m + 1)); reset; newrepo "m$m" "git@github.com:$REPO_PATH.git"
  B="${1:-feat/x}"
  if git -C "$R" show-ref -q --verify "refs/heads/$B"; then
    HEAD_SHA="$(git -C "$R" rev-parse "$B")"; echo "$B" >>"$STATE/branches"
  else feature "$B"; fi
  pr "$PR" OPEN "$B" "$HEAD_SHA" "${BASE:-develop}" "${2:-false}"
}
merge_pr() { out="$(cd "$R" && "$gh_drv" merge "$PR" --method merge --expected-head "$HEAD_SHA" 2>"$tmp/err")"; rc=$?; err="$(cat "$tmp/err")"; }
kept_remote() { [ "$(remote_sha "$B")" = "$1" ] || { echo "  $2: the remote branch $B is gone or moved"; fails=$((fails+1)); }; }
prepare; merge_pr; check "merge" 0 "$rc"; same "merge: stdout as before" "$MERGED_LINE" "$out"
same "merge deletes the head branch on the remote" "" "$(remote_sha "$B")"
logged() {   # logged KIND NAME SHA COPY: one line of the deletion log
  grep -q "$TAB$1$TAB$2$TAB$3$TAB$4\$" "$R/.git/agent-kit/deleted-branches.tsv" 2>/dev/null || { echo "  log: no line $*"; fails=$((fails+1)); }
}
logged remote "$B" "$HEAD_SHA" copy
prepare; old_log; merge_pr; check "merge, a log with other lines" 0 "$rc"
same "merge, a log with other lines: the head is deleted" "" "$(remote_sha "$B")"
contains "merge: says the branch, the full commit and the command" "$SAY_DEL_REMOTE $B ($HEAD_SHA); $SAY_BACK git push origin $HEAD_SHA:refs/heads/$B" "$err"
contains "merge: the local branch is not the driver's to delete" "$B" "$(git -C "$R" branch --list "$B")"
prepare; : >"$STATE/queue"; merge_pr; check "queued" 0 "$rc"; same "queued: stdout" "$QUEUED" "$out"; kept_remote "$HEAD_SHA" queued
# gh says yes to a request merged earlier too: only the call that found it open deletes
prepare; jq -c --arg oid "$H1" 'map(.state = "MERGED" | .mergeCommit = {oid: $oid})' "$STATE/prs.json" >"$STATE/prs.t" && mv "$STATE/prs.t" "$STATE/prs.json"
merge_pr; check "merged earlier" 0 "$rc"; same "merged earlier: stdout" "$MERGED_LINE" "$out"; kept_remote "$HEAD_SHA" "a request merged before this call"
prepare; : >"$STATE/unread"; merge_pr; check "state unread" 0 "$rc"; same "state unread: stdout" "$MERGED_LINE" "$out"
kept_remote "$HEAD_SHA" "nothing shows this call merged the request"
prepare feat/x true; merge_pr; check "fork request" 0 "$rc"; kept_remote "$HEAD_SHA" "a fork's request must not delete our branch of that name"
prepare; echo "$SETTING_NONE" >"$settings"; merge_pr; check "none" 0 "$rc"; kept_remote "$HEAD_SHA" "setting none"
prepare; echo "$B" >"$STATE/protected"; merge_pr; check "protected" 0 "$rc"; kept_remote "$HEAD_SHA" protected
prepare; pr "$PR_STACKED" OPEN feat/child "$H2" "$B"; merge_pr; check "stacked" 0 "$rc"; kept_remote "$HEAD_SHA" "a request stacked on the head"
prepare; pr "$PR_STACKED" OPEN "$B" "$HEAD_SHA" main; merge_pr; check "second request" 0 "$rc"; kept_remote "$HEAD_SHA" "another open request from the head"
# in doubt the head stays: the settings are missing, unreadable or name no dev branch, though committed copies are good
readonly BROKEN='not json {' NO_DEV='{"environments": {"prod": {"branch": "main"}}}'
readonly PLANNING='{"environments": {"dev": {"branch": "develop"}}, "planning": {"branch": "plans"}}'
settings_file() { if [ -n "$1" ]; then printf '%s\n' "$1" >"$R/agent-kit.json"; else rm "$R/agent-kit.json"; fi; }
for content in "" "$BROKEN" "$NO_DEV"; do
  prepare; settings_file "$content"; merge_pr; check "doubt [$content]" 0 "$rc"
  same "doubt [$content]: stdout" "$MERGED_LINE" "$out"; kept_remote "$HEAD_SHA" "doubt [$content]"
  same "doubt [$content]: one line" "$ONE_LINE" "$(grep -c "$B" <<<"$err")"
done
prepare; git -C "$R" worktree add -q "$tmp/held$m" "$B"; merge_pr; kept_remote "$HEAD_SHA" "a checked-out branch"
prepare plans; settings_file "$PLANNING"; merge_pr; kept_remote "$HEAD_SHA" "a fixed planning branch"
prepare; mkdir -p "$R/.git/agent-kit"; printf '%s\tremote\t%s\t%s\n' "$ISO" "$B" "$HEAD_SHA" >"$R/.git/agent-kit/deleted-branches.tsv"
merge_pr; kept_remote "$HEAD_SHA" "a branch brought back"

# a request into any other branch keeps its head: an item's integration branch included
for b in $OTHER_BASES; do
  BASE="$b"; prepare; unset BASE; merge_pr; check "merge into $b" 0 "$rc"; same "merge into $b: stdout" "$MERGED_LINE" "$out"
  kept_remote "$HEAD_SHA" "merged into $b"
done
prepare; merge_pr; same "control: a merge into dev deletes" "" "$(remote_sha "$B")"

for n in develop qa; do   # qa goes into dev, or the base rule would hide the long-lived guard; develop cannot
  [ "$n" != develop ] || BASE=main
  prepare "$n"; unset BASE
  [ "$n" = develop ] || git -C "$R" push -q origin "$HEAD_SHA:refs/heads/$n" 2>/dev/null
  git -C "$R" push -q origin "$n" 2>/dev/null
  merge_pr; check "long-lived $n" 0 "$rc"; [ -n "$(remote_sha "$n")" ] || { echo "  merge deleted the long-lived $n"; fails=$((fails+1)); }
done
prepare release/2.0; merge_pr; kept_remote "$HEAD_SHA" "a release branch"
prepare; git -C "$R" checkout -q "$B"; git -C "$R" commit -q --allow-empty -m "pushed after the check"; moved="$(git -C "$R" rev-parse HEAD)"
git -C "$R" push -q origin "$B"; git -C "$R" checkout -q develop
merge_pr; check "tip moved" 0 "$rc"; same "tip moved: merge still succeeds" "$MERGED_LINE" "$out"; kept_remote "$moved" "the lease on the expected head"
prepare; git -C "$BARE" config receive.denyDeletes true; merge_pr; check "refused deletion" 0 "$rc"
same "refused deletion: stdout" "$MERGED_LINE" "$out"; kept_remote "$HEAD_SHA" "refused"
contains "refused deletion: one line naming the branch" "$B" "$err"
prepare; merge_pr; same "control: a merge deletes again after all these" "" "$(remote_sha "$B")"   # prepare counts: never in $(...)

# the remote's default branch, asked live: an unlisted one, main and master stay as a request's head
for n in "$DEFAULT_OTHER" main master; do
  BASE=develop; prepare "$n"; unset BASE
  git -C "$R" push -q origin "$HEAD_SHA:refs/heads/$n" 2>/dev/null
  [ "$n" != "$DEFAULT_OTHER" ] || git -C "$BARE" symbolic-ref HEAD "refs/heads/$n"
  merge_pr; check "merge from $n" 0 "$rc"; [ -n "$(remote_sha "$n")" ] || { echo "  merge deleted $n"; fails=$((fails+1)); }
done
# a head that is only an alias on the server: deleting it would delete what it names
prepare; git -C "$BARE" symbolic-ref "refs/heads/$B" refs/heads/develop
tip="$(remote_sha develop)"
merge_pr; check "alias head" 0 "$rc"; same "alias head: develop stays" "$tip" "$(remote_sha develop)"
# origin does not name its default branch
prepare; git -C "$BARE" symbolic-ref HEAD refs/heads/nothing-here; merge_pr; check "no default" 0 "$rc"; kept_remote "$HEAD_SHA" "no default branch"
# the deletion log cannot be read or written
if [ "$(id -u)" -ne 0 ]; then
  for mode in "$NO_READ" "$NO_WRITE"; do
    prepare; mkdir -p "$R/.git/agent-kit"; f="$R/.git/agent-kit/deleted-branches.tsv"; : >"$f"; chmod "$mode" "$f"
    merge_pr; check "log mode $mode" 0 "$rc"; kept_remote "$HEAD_SHA" "log mode $mode"
    same "log mode $mode: one line" "$ONE_LINE" "$(grep -c "$B" <<<"$err")"; chmod "$BACK_TO_RW" "$f"
  done
fi

# --- origin pushes elsewhere: the checks read one repository, the deletion would go to another, so nothing is deleted on either -------
readonly PUSH_FORK="git@github.com:fork/r.git" PUSH_SAME="ssh://git@github.com/$REPO_PATH"
export FORK="$tmp/fork.git"
forked() {   # forked: prepare, and a fork that holds the request's branch at the same commit
  prepare; rm -rf "$FORK"; git init -q --bare -b main "$FORK"; git -C "$R" push -q "$FORK" main develop "$B"
}
fork_sha() { git -C "$FORK" rev-parse --verify --quiet "refs/heads/$B" 2>/dev/null; }
both_stay() { kept_remote "$HEAD_SHA" "$1"; same "$1: the branch on the other repository stays" "$HEAD_SHA" "$(fork_sha)"; }
forked; git -C "$R" config remote.origin.pushurl "$PUSH_FORK"; merge_pr; check "push elsewhere" 0 "$rc"
same "push elsewhere: stdout as before" "$MERGED_LINE" "$out"; both_stay "another push URL"
same "push elsewhere: one line naming the branch" "$ONE_LINE" "$(grep -c "$B" <<<"$err")"
forked; git -C "$R" config --add remote.origin.pushurl "$PUSH_SAME"; git -C "$R" config --add remote.origin.pushurl "$PUSH_FORK"
merge_pr; both_stay "several push URLs"
forked; git -C "$R" config --add remote.origin.url "$PUSH_FORK"; merge_pr; both_stay "a second URL, which git pushes to as well"
forked; git -C "$R" config "url.git@github.com:fork/.pushInsteadOf" "git@github.com:o/"; merge_pr; both_stay "pushInsteadOf"
forked; git -C "$R" config remote.origin.pushurl "$PUSH_SAME"; merge_pr
same "control: another form of the same repository is the same" "" "$(remote_sha "$B")"

# GitLab opens its request where it reads, and `push` sends the branch elsewhere: no removal is asked
reset; newrepo gl-push "git@gitlab.example.com:$GL_PATH.git"; rm -rf "$FORK"; git init -q --bare -b main "$FORK"
git -C "$R" push -q "$FORK" main develop; git -C "$R" config remote.origin.pushurl "git@gitlab.example.com:fork/p.git"
opened feat/pushed develop; check "gitlab open, push elsewhere" 0 "$rc"
contains "gitlab open, push elsewhere: a request was made" "source_branch=feat/pushed" "$(tr '\037' '\n' <"$STATE/calls")"
! asks_removal || { echo "  gitlab open, push elsewhere: asks for removal"; fails=$((fails+1)); }
git -C "$R" config remote.origin.pushurl "ssh://git@gitlab.example.com/$GL_PATH.git"; : >"$STATE/calls"
opened feat/pushed2 develop; asks_removal || { echo "  gitlab open, another form of the same repository: no removal"; fails=$((fails+1)); }

# which pairs of fetch and push URL name the same repository
same_push() {   # same_push REPO: exit 0 when its origin pushes to the repository it fetches from
  ( cd "$1" && bash -c 'source "$1/kit/bin/lib.sh"; source "$1/kit/bin/landing/removal-setting.sh"; source "$1/kit/bin/landing/branch-cleanup.sh"
      bc_same_push' _ "$src" 2>/dev/null )
}
n=0
pair() {   # pair WANT FETCH PUSH
  n=$((n + 1)); git init -q "$tmp/url$n"; git -C "$tmp/url$n" remote add origin "$2"; git -C "$tmp/url$n" config remote.origin.pushurl "$3"
  local got=different; ! same_push "$tmp/url$n" || got=same
  same "push URL [$3] beside fetch URL [$2]" "$1" "$got"
}
readonly SCP=git@host.example:g/p.git HTTPS=https://host.example/g/p
pair same "$SCP" "$SCP"
pair same "$SCP" "$HTTPS"
pair same "$HTTPS" "$SCP"
pair same "$HTTPS.git" ssh://git@host.example/g/p.git
pair same ssh://git@host.example:22/g/p "$HTTPS/"
pair same https://me@HOST.example/g/p "$SCP"
pair same git@host.example:g/p "$SCP"
pair same /srv/git/p.git /srv/git/p.git
pair different "$SCP" git@host.example:fork/p.git
pair different "$SCP" git@other.example:g/p.git
pair different "$HTTPS" https://host.example/g/p2
pair different "$HTTPS" https://host.example/g/P
pair different https://host.example:8443/g/p https://host.example:9443/g/p
pair different /srv/git/p.git /srv/git/q.git
pair different "$SCP" /srv/git/p.git
pair different "$HTTPS" file:///g/p
pair different "$HTTPS" "ext::sh -c true"
pair different "$HTTPS" "hg::$HTTPS"
pair different "$SCP" host.example:
git init -q "$tmp/urlalias"; git -C "$tmp/urlalias" config url.https://host.example/.insteadOf short:
git -C "$tmp/urlalias" remote add origin short:g/p
check "a URL written short by insteadOf is the same on both sides" 0 "$(same_push "$tmp/urlalias"; echo $?)"

# --- a branch brought back after a remote-only deletion by the merge stays -------------------------------------------------------------
sweep_branches() {   # the branch pass in R, with the github driver over the fake gh
  mkdir -p "$R/.git/agent-kit"
  [ -f "$R/.git/agent-kit/branch-cleanup.since" ] || echo "$BASELINE_ANCIENT" >"$R/.git/agent-kit/branch-cleanup.since"
  out="$(cd "$R" && "$src/kit/bin/landing/sweep" --branches "$@" 2>&1)"
}
has_local() { git -C "$R" show-ref -q --verify "refs/heads/$1"; }
for gone in kit host; do   # the merge deleted the head, or GitHub had removed it already
  prepare; git -C "$R" branch -q -D "$B"
  [ "$gone" = kit ] || git -C "$BARE" update-ref -d "refs/heads/$B"
  merge_pr; check "no local copy, $gone" 0 "$rc"; same "no local copy, $gone: the remote branch is gone" "" "$(remote_sha "$B")"
  logged remote "$B" "$HEAD_SHA" no-copy
  git -C "$R" branch "$B" "$HEAD_SHA"
  for old in "" --old-branches; do
    sweep_branches $old; has_local "$B" || { echo "  brought back after a remote deletion ($gone) $old: deleted"; fails=$((fails+1)); }
  done
done
# with a local copy at the merge, that leftover goes once; brought back after that, it stays
prepare; merge_pr; sweep_branches
! has_local "$B" || { echo "  the leftover of a remote deletion stays: $out"; fails=$((fails+1)); }
contains "the leftover: says the full commit and the command" "$SAY_DEL $B ($HEAD_SHA); $SAY_BACK git branch $B $HEAD_SHA" "$out"
git -C "$R" branch "$B" "$HEAD_SHA"; sweep_branches --old-branches
has_local "$B" || { echo "  brought back after the leftover went: deleted"; fails=$((fails+1)); }

# --- `merged BASE SINCE`, both hosts ----------------------------------------------------------------------------------------------------
readonly EVER=1970-01-01T00:00:00Z LATER=2026-02-01T00:00:00Z OLDER=2025-01-01T00:00:00Z
list_merged() { ( cd "$R" && "$ch" merged "$1" "$2" 2>"$tmp/err" ); }
refused() {   # refused LABEL: a failure other than "no requests here", and nothing printed
  { [ "$rc" != 0 ] && [ "$rc" != "$EXIT_NONE" ]; } || { echo "  $1: exit $rc (want a failure other than 3)"; fails=$((fails+1)); }
  same "$1: prints nothing" "" "$out"
}
merged_cases() {   # merged_cases HOST
  local h="$1"
  reset
  pr "$PR_A" MERGED feat/x "$H1" develop false false "$ISO"
  pr "$PR_FORK" MERGED feat/fork "$H2" develop true false "$ISO"
  pr "$PR_CLOSED" CLOSED feat/closed "$H3" develop
  pr "$PR_ELSE" MERGED feat/elsewhere "$H3" main false false "$ISO"
  pr "$PR_OPEN" OPEN feat/open "$H3" develop
  out="$(list_merged develop "$EVER")"; check "$h: merged" 0 "$?"
  same "$h: merged: this repository's merged requests into the base" "[[\"feat/x\",\"$H1\",\"$ISO\"]]" "$(q '[.merged[] | [.branch, .head, .merged_at]]')"
  : >"$STATE/fail"; out="$(list_merged develop "$EVER")"; rc=$?; refused "$h: merged, unreachable"
  rm "$STATE/fail"; : >"$STATE/cutpage"; [ "$h" != github ] || echo "$FIRST_PAGE" >"$STATE/cutpage"
  out="$(list_merged develop "$EVER")"; rc=$?; refused "$h: merged, a list cut off halfway"
}
URL_BASE="https://github.com/$REPO_PATH/pull/"; reset; newrepo ghl "git@github.com:$REPO_PATH.git"; merged_cases github
URL_BASE="https://gitlab.example.com/$GL_PATH/-/merge_requests/"; reset; newrepo gll "git@gitlab.example.com:$GL_PATH.git"; merged_cases gitlab

# GitHub's pages: all of them, until one was last updated before SINCE; a later page that fails or comes half fails the list
URL_BASE="https://github.com/$REPO_PATH/pull/"; reset; newrepo ghp "git@github.com:$REPO_PATH.git"
jq -nc --arg s "$H1" --arg t "$ISO" --argjson n "$MANY" \
  '[range($n) | {number: (. + 1), url: "u\(.)", state: "MERGED", headRefName: "feat/p\(.)", headRefOid: $s, baseRefName: "develop", isDraft: false, isCrossRepository: false, mergedAt: $t}]' >"$STATE/prs.json"
out="$(list_merged develop "$EVER")"; check "github pages" 0 "$?"; same "github pages: every entry" "$MANY" "$(q '.merged | length')"
same "github pages: one call each" "$TWO_PAGES" "$(grep -c . "$STATE/calls")"
: >"$STATE/calls"; out="$(list_merged develop "$LATER")"; check "github pages since" 0 "$?"
same "github pages: nothing updated since, one call" "$ONE_LINE" "$(grep -c . "$STATE/calls")"
: >"$STATE/calls"; out="$(list_merged develop "$OLDER")"; same "github pages: all updated since, every page" "$TWO_PAGES" "$(grep -c . "$STATE/calls")"
echo "$TWO_PAGES" >"$STATE/failpage"; out="$(list_merged develop "$EVER")"; rc=$?; refused "github: the second page fails"
rm "$STATE/failpage"; echo "$TWO_PAGES" >"$STATE/cutpage"; out="$(list_merged develop "$EVER")"; rc=$?; refused "github: the second page comes half"

# --- the host calls do not grow with the local branches, and a list cut off halfway deletes nothing --------------------------------------
many() {   # many HOST URL COUNT: a repository with one merged branch, proven by the host, and COUNT unmerged ones
  local i=0 sha
  calls_n=$((calls_n + 1)); reset; newrepo "calls$calls_n" "$2"
  feature feat/done; pr "$PR_A" MERGED feat/done "$HEAD_SHA" develop false false "$ISO"
  sha="$(git -C "$R" commit-tree 'develop^{tree}' -p develop -m unmerged)"
  while [ "$i" -lt "$3" ]; do i=$((i + 1)); git -C "$R" branch "feat/unmerged$i" "$sha"; done
  mkdir -p "$R/.git/agent-kit"; echo "$BASELINE_ANCIENT" >"$R/.git/agent-kit/branch-cleanup.since"
  : >"$STATE/calls"
}
counted_run() {   # counted_run HOST URL COUNT MODE: sets `calls`
  many "$1" "$2" "$3"
  case "$4" in
    scan) sweep_branches ;;
    landing) sweep_branches --just-landed feat/done "$HEAD_SHA" ;;
    old) date +%s >"$R/.git/agent-kit/branch-cleanup.since"; sweep_branches --old-branches ;;
  esac
  calls="$(grep -c . "$STATE/calls")"
  ! has_local feat/done || { echo "  $1 $4 with $3: the merged branch stays: $out"; fails=$((fails+1)); }
  same "$1 $4 with $3: and on origin" "" "$(remote_sha feat/done)"
  has_local feat/unmerged1 || { echo "  $1 $4 with $3: an unmerged branch is gone"; fails=$((fails+1)); }
  ! grep -q "feat/unmerged" "$STATE/calls" || { echo "  $1 $4 with $3: the host is asked about an unmerged branch"; fails=$((fails+1)); }
}
calls_n=0
for hu in "github git@github.com:$REPO_PATH.git https://github.com/$REPO_PATH/pull/" \
    "gitlab git@gitlab.example.com:$GL_PATH.git https://gitlab.example.com/$GL_PATH/-/merge_requests/"; do
  set -- $hu; h="$1"; url="$2"; URL_BASE="$3"
  for mode in scan landing old; do
    counted_run "$h" "$url" "$FEW_BRANCHES" "$mode"; few="$calls"
    counted_run "$h" "$url" "$MANY_BRANCHES" "$mode"
    same "$h, $mode: as many host calls with $MANY_BRANCHES branches as with $FEW_BRANCHES" "$few" "$calls"
  done
  many "$h" "$url" "$FEW_BRANCHES"; : >"$STATE/cutpage"; [ "$h" != github ] || echo "$FIRST_PAGE" >"$STATE/cutpage"
  for how in "" --old-branches; do
    sweep_branches $how
    has_local feat/done || { echo "  $h: a list cut off halfway $how: the branch is gone"; fails=$((fails+1)); }
    [ -n "$(remote_sha feat/done)" ] || { echo "  $h: a list cut off halfway $how: the remote branch is gone"; fails=$((fails+1)); }
    contains "$h: a list cut off halfway $how: says why" "the code host did not answer" "$out"
  done
done

# --- an answer that is empty, or holds two objects, is no answer: nothing is deleted or held on its word ------------------------
readonly GH_PROTECTED='{"name": "feat/x", "protected": true}' GH_FREE='{"name": "feat/x", "protected": false}'
readonly TWO_STANDS='{"data": {"repository": {"pullRequest": {"id": "PR", "state": "OPEN", "isInMergeQueue": false, "autoMergeRequest": {"enabledAt": "x"}}}}}
{"data": {"repository": {"pullRequest": {"id": "PR", "state": "OPEN", "isInMergeQueue": false, "autoMergeRequest": null}}}}'
readonly SAY_NOTHING_HELD="nothing to hold" STATE_OPENED=opened
URL_BASE="https://github.com/$REPO_PATH/pull/"; reset; newrepo ghq "git@github.com:$REPO_PATH.git"
for content in "" "$GH_PROTECTED
$GH_FREE"; do
  reset; echo feat/x >"$STATE/branches"; printf '%s' "$content" >"$STATE/branchanswer"
  out="$(branch_info feat/x)"; rc=$?; refused "github: branch answer [$content]"
  prepare; printf '%s' "$content" >"$STATE/branchanswer"; merge_pr
  check "merge, branch answer [$content]" 0 "$rc"; kept_remote "$HEAD_SHA" "branch answer [$content]"
done
reset; echo feat/x >"$STATE/branches"; : >"$STATE/ruleanswer"; out="$(branch_info feat/x)"; rc=$?; refused "github: an empty list of rules"
prepare; : >"$STATE/ruleanswer"; merge_pr; check "merge, no answer about rules" 0 "$rc"; kept_remote "$HEAD_SHA" "no answer about rules"
reset; printf '%s\n' "$TWO_STANDS" >"$STATE/stands"; pr "$PR" OPEN feat/x "$H1" develop
out="$(cd "$R" && "$gh_drv" hold "$PR" 2>"$tmp/err")"; rc=$?
{ [ "$rc" != 0 ] && [ "$out" != "$SAY_NOTHING_HELD" ]; } || { echo "  hold on two objects: exit $rc, said [$out]"; fails=$((fails+1)); }
# a rule without a readable type is no answer either, on its own or beside one that has it
readonly UNTYPED_RULES=('[{}]' '[{"type": null}]' '[{"type": 1}]' '["deletion"]' '[null]' '[{"type": "update"}, {}]' '[{"type": "deletion"}, {}]')
for content in "${UNTYPED_RULES[@]}"; do
  reset; echo feat/x >"$STATE/branches"; printf '%s' "$content" >"$STATE/ruleanswer"; out="$(branch_info feat/x)"; rc=$?
  refused "github: rules answer [$content]"
  prepare; printf '%s' "$content" >"$STATE/ruleanswer"; merge_pr; check "merge, rules answer [$content]" 0 "$rc"
  kept_remote "$HEAD_SHA" "rules answer [$content]"
done
# an older server has no rules endpoint: that 404 is "no rules"
reset; echo feat/x >"$STATE/branches"; : >"$STATE/norules"
out="$(branch_info feat/x)"; check "github: no rules endpoint" 0 "$?"; same "github: no rules endpoint: not protected" false "$(q .protected)"
prepare; : >"$STATE/norules"; merge_pr; same "no rules endpoint: the merge still deletes the head" "" "$(remote_sha "$B")"
URL_BASE="https://gitlab.example.com/$GL_PATH/-/merge_requests/"; reset; newrepo glq "git@gitlab.example.com:$GL_PATH.git"
# GitLab's answer about a branch is read as strictly: one object with a boolean `protected`
readonly BAD_BRANCH_ANSWERS=('' '{}' 'true' '"true"' 'null' '[]' '{"protected": "true"}' '{"protected": "false"}' '{"protected": null}'
  '{"name": "feat/x"}' '{"protected": true} {"protected": false}' '{"protected": false} {"protected": false}' 'not json')
for content in "${BAD_BRANCH_ANSWERS[@]}"; do
  reset; echo feat/x >"$STATE/branches"; printf '%s' "$content" >"$STATE/branchanswer"
  out="$(branch_info feat/x)"; rc=$?; refused "gitlab: branch answer [$content]"
done
for content in false true; do
  reset; echo feat/x >"$STATE/branches"; printf '{"protected": %s}' "$content" >"$STATE/branchanswer"
  out="$(branch_info feat/x)"; check "gitlab: protected $content" 0 "$?"; same "gitlab: protected $content" "$content" "$(q .protected)"
done
reset; echo feat/x >"$STATE/branches"; pr "$PR_A" OPEN feat/x "$H1" develop; echo "$STATE_OPENED" >"$STATE/noanswer"
out="$(branch_info feat/x)"; rc=$?; refused "gitlab: no answer about open requests"

# --- the rate limit: a call that reads waits and tries again, a call that writes is sent once ---------------------------------------
readonly GL_LIMIT="glab: rate limited by burst_traffic_per_user_free_plan, retry after 3s" GL_LIMIT_BARE="glab: 429 Too Many Requests (HTTP 429)"
readonly GL_LIMIT_LONG="glab: rate limited by some_plan, retry after 3000s" NAMED_WAIT=3 UNNAMED_WAIT=60
readonly GH_SECONDARY="gh: You have exceeded a secondary rate limit. Please wait a few minutes before you try again. (HTTP 403)"
readonly GH_PRIMARY="gh: API rate limit exceeded for user ID 1. (HTTP 403)"
readonly TWICE=2 FOREVER=1000 MAX_TRIES=4 MAX_UNNAMED_TRIES=3
limit() { echo "$1" >"$STATE/limit"; echo "$2" >"$STATE/limitmsg"; : >"$STATE/limited"; : >"$STATE/slept"; rm -f "$STATE/limitonly"; [ -z "${3:-}" ] || echo "$3" >"$STATE/limitonly"; }
lines() { grep -c . "$1" 2>/dev/null || true; }
slept() { tr '\n' ' ' <"$STATE/slept"; }
URL_BASE="https://gitlab.example.com/$GL_PATH/-/merge_requests/"; reset; newrepo rl "git@gitlab.example.com:$GL_PATH.git"
reset; echo feat/x >"$STATE/branches"; limit "$TWICE" "$GL_LIMIT"
out="$(branch_info feat/x)"; check "gitlab: rate limited twice" 0 "$?"; same "gitlab: the answer after the wait" false "$(q .protected)"
same "gitlab: waits the time the host names" "$NAMED_WAIT $NAMED_WAIT " "$(slept)"
reset; limit "$FOREVER" "$GL_LIMIT"; out="$(branch_info feat/x)"; rc=$?; refused "gitlab: rate limited for good"
same "gitlab: a limit on the tries" "$MAX_TRIES" "$(lines "$STATE/limited")"; contains "gitlab: says the host's words" "rate limited" "$(cat "$tmp/err")"
reset; limit "$FOREVER" "$GL_LIMIT_BARE"; out="$(branch_info feat/x)"; rc=$?; refused "gitlab: a limit with no time"
same "gitlab: a limit on the total wait" "$MAX_UNNAMED_TRIES" "$(lines "$STATE/limited")"; same "gitlab: waits a minute each" "$UNNAMED_WAIT $UNNAMED_WAIT " "$(slept)"
reset; limit "$FOREVER" "$GL_LIMIT_LONG"; out="$(branch_info feat/x)"; rc=$?; refused "gitlab: a wait longer than the limit"
same "gitlab: one try, no wait" "1:" "$(lines "$STATE/limited"):$(slept)"
# a wait as glab writes one: hours, minutes and seconds
readonly MINUTE_NAMED="glab: rate limited by some_plan, retry after 1m0s" LONG_NAMED="glab: rate limited by some_plan, retry after 1m30s"
readonly SHORT_NAMED="glab: rate limited by some_plan, retry after 1.5s" ZERO_LED="glab: 429 Too Many Requests, Retry-After: 08" FRACTION_WAIT=2 ZERO_LED_WAIT=8
readonly LONG_WAIT=90 ONE_TRY_MORE=2
reset; echo feat/x >"$STATE/branches"; limit "$TWICE" "$MINUTE_NAMED"; out="$(branch_info feat/x)"; check "gitlab: a wait of 1m0s" 0 "$?"
same "gitlab: 1m0s is a minute" "$UNNAMED_WAIT $UNNAMED_WAIT " "$(slept)"
reset; limit "$FOREVER" "$LONG_NAMED"; out="$(branch_info feat/x)"; rc=$?; refused "gitlab: a wait of 1m30s"
same "gitlab: 1m30s is not one second" "$ONE_TRY_MORE:$LONG_WAIT " "$(lines "$STATE/limited"):$(slept)"
reset; limit 1 "$SHORT_NAMED"; out="$(branch_info feat/x)"; check "gitlab: a wait with a fraction" 0 "$?"; same "gitlab: a fraction rounds up" "$FRACTION_WAIT " "$(slept)"
reset; limit 1 "$ZERO_LED"; out="$(branch_info feat/x)"; check "gitlab: a wait with a leading zero" 0 "$?"; same "gitlab: 08 is eight" "$ZERO_LED_WAIT " "$(slept)"
# writes
readonly FIRST_MR=1
gl_run() { out="$(cd "$R" && "$gl_drv" "$@" 2>"$tmp/err" <<<"text")"; rc=$?; }
reset; pr "$FIRST_MR" OPEN feat/w "$H1" develop
for write in "POST notes|reply $FIRST_MR" "PUT add_labels|label $FIRST_MR add x" "PUT resolved|resolve $FIRST_MR t" "POST retry|rerun $FIRST_MR 5"; do
  limit "$FOREVER" "$GL_LIMIT" "-X ${write%% *}"; : >"$STATE/calls"; gl_run ${write#*|}
  check "gitlab: a limited write fails [${write#*|}]" 1 "$rc"; same "gitlab: sent once [${write#*|}]" 1 "$(lines "$STATE/limited")"
done
git -C "$R" checkout -q -B feat/posted develop; git -C "$R" commit -q --allow-empty -m posted
limit "$FOREVER" "$GL_LIMIT" "-X POST"; out="$(cd "$R" && printf 'T\nD\n' | "$gl_drv" open develop 2>"$tmp/err")"; rc=$?
check "gitlab: a limited open fails" 1 "$rc"; same "gitlab: the request is sent once" 1 "$(lines "$STATE/limited")"; git -C "$R" checkout -q develop
limit "$FOREVER" "$GL_LIMIT" "-X PUT"; out="$(cd "$R" && AGENT_KIT_LOOP='' "$gl_drv" merge "$FIRST_MR" --method merge --expected-head "$H1" 2>"$tmp/err")"; rc=$?
check "gitlab: a limited merge fails" 1 "$rc"; same "gitlab: the merge is sent once" 1 "$(lines "$STATE/limited")"

# `guards`: the open and protected branches of the whole project, once
reset; for n in feat/p feat/o feat/child feat/free; do echo "$n" >>"$STATE/branches"; done; echo feat/p >"$STATE/protected"
pr "$PR_A" OPEN feat/o "$H1" develop; pr "$PR_B" OPEN feat/child "$H2" feat/base; pr "$PR_FORK" OPEN feat/fork "$H3" develop true
pr "$PR_ELSE" MERGED feat/free "$H3" develop false false "$ISO"
out="$(cd "$R" && "$ch" guards 2>"$tmp/err")"; check "gitlab: guards" 0 "$?"
same "gitlab: guards, protected" '["feat/p"]' "$(q .protected)"
same "gitlab: guards, open: sources of this repository and every target" '["develop","feat/base","feat/child","feat/o"]' "$(q '.open | sort')"
for content in '' '{}' '[{"name": "a"}]' 'not json'; do
  printf '%s' "$content" >"$STATE/brancheslist"; out="$(cd "$R" && "$ch" guards 2>"$tmp/err")"; rc=$?; refused "gitlab: guards, branch list [$content]"
done
rm "$STATE/brancheslist"; echo "$STATE_OPENED_LIST" >"$STATE/noanswer"; out="$(cd "$R" && "$ch" guards 2>"$tmp/err")"; rc=$?; refused "gitlab: guards, no open list"

# GitHub: the secondary limit names no time in what `gh` prints; the primary one resets too late to wait for
URL_BASE="https://github.com/$REPO_PATH/pull/"; reset; newrepo rlh "git@github.com:$REPO_PATH.git"
reset; echo feat/x >"$STATE/branches"; limit 1 "$GH_SECONDARY"
out="$(branch_info feat/x)"; check "github: a secondary limit" 0 "$?"; same "github: waits a minute" "$UNNAMED_WAIT " "$(slept)"
reset; limit "$FOREVER" "$GH_PRIMARY"; out="$(branch_info feat/x)"; rc=$?; refused "github: the primary limit"; same "github: no retry" "1:" "$(lines "$STATE/limited"):$(slept)"
prepare; limit "$FOREVER" "$GH_SECONDARY" "pr merge"; merge_pr; check "github: a limited merge fails" 1 "$rc"; same "github: the merge is sent once" 1 "$(lines "$STATE/limited")"
reset; pr "$PR" OPEN feat/x "$H1" develop; limit "$FOREVER" "$GH_SECONDARY" "pr comment"
out="$(cd "$R" && "$gh_drv" reply "$PR" <<<"text" 2>"$tmp/err")"; same "github: a comment is sent once" 1 "$(lines "$STATE/limited")"
reset; pr "$PR" OPEN feat/x "$H1" develop; limit "$FOREVER" "$GH_SECONDARY" "mutation"
out="$(cd "$R" && "$gh_drv" resolve "$PR" t 2>"$tmp/err")"; same "github: a mutation is sent once" 1 "$(lines "$STATE/limited")"

# a sweep over many merged branches: as many host calls as over a few, and a rate limit on the way does not stop it
URL_BASE="https://gitlab.example.com/$GL_PATH/-/merge_requests/"
readonly FEW_MERGED=3 MANY_MERGED=21
merged_run() {   # merged_run COUNT: COUNT merged branches, proven by the host, then one sweep; sets calls
  local i=0
  calls_n=$((calls_n + 1)); reset; newrepo "merged$calls_n" "git@gitlab.example.com:$GL_PATH.git"
  while [ "$i" -lt "$1" ]; do i=$((i + 1)); feature "feat/done$i"; pr "$i" MERGED "feat/done$i" "$HEAD_SHA" develop false false "$ISO"; done
  mkdir -p "$R/.git/agent-kit"; echo "$BASELINE_ANCIENT" >"$R/.git/agent-kit/branch-cleanup.since"; : >"$STATE/calls"
  [ -z "${2:-}" ] || limit "$TWICE" "$GL_LIMIT"
  sweep_branches --old-branches
  calls="$(grep -c . "$STATE/calls")"
  same "sweep with $1 merged ${2:-}: every branch goes" "" "$(git -C "$R" branch --list 'feat/*')"
  same "sweep with $1 merged ${2:-}: on origin too" "" "$(git -C "$BARE" branch --list 'feat/*')"
}
merged_run "$FEW_MERGED"; few="$calls"; merged_run "$MANY_MERGED"; same "gitlab: as many calls for $MANY_MERGED merged branches as for $FEW_MERGED" "$few" "$calls"
merged_run "$MANY_MERGED" limited

exit "$fails"
