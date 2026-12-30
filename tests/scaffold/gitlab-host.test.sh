#!/usr/bin/env bash
# GitLab as a code host and branch protection. Kit side: code-hosts/gitlab.sh (new), `protect BRANCH...` in gitlab.sh,
# github.sh and git.sh, scaffold.sh (`code_host: gitlab`, `--create-remote` protects main and develop and records the step
# `protected`), the options.md row and the SKILL.md and adapt.md wording.
#
# Interface these tests fix (the builder implements exactly this):
#   code-hosts/gitlab.sh: the commands and exit codes of github.sh over `glab`. `create NAME ACCOUNT VISIBILITY` runs `glab repo
#     create` (private unless VISIBILITY is public; ACCOUNT is the group, `me` means no group) and leaves `origin` set.
#   `protect BRANCH...` (gitlab.sh, github.sh): protects each branch through the host's API (`glab api` .../protected_branches,
#     `gh api` .../branches/BRANCH/protection). GitLab: allow_force_push=false and merge_access_level=40 (maintainers). GitHub:
#     allow_force_pushes false and allow_deletions false (as -f/-F fields or a JSON body on stdin). Idempotent: a branch that is
#     already protected is not an error. Prints `protected: BRANCH` per branch. No BRANCH is exit 2. git.sh prints
#     `no host: BRANCH not protected` per branch and exits 0.
#   scaffold.sh: code_host gitlab is accepted (new and adapt answers; the github tracker still needs the github host).
#     `--create-remote` runs `scripts/code-host.sh protect main develop` after the push, records `protected` after `pushed`,
#     exits 1 on a failed protect (the remote stays, the message names main and develop), and a rerun then only protects.
#     Plain git says nothing was protected. The hand-over output names the protection.
# The fakes: `glab` and a `gh` wrapper first on PATH log their calls; nothing is downloaded and no account is touched. The remote
# is a bare repository in the case's own folder (the shared fake gh, and the fake glab here, make it under remotes/).
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../fixtures/scaffold/lint-tools.sh
source "$src/tests/fixtures/scaffold/lint-tools.sh"
readonly EXIT_FAILED=1
readonly EXIT_USAGE=2
readonly MERGE_LEVEL_MAINTAINER=40
readonly WANT_HELP_LINES=2
readonly HC_SHIFT=2
readonly SHOW_BYTES=300
readonly PREVIEW_PORT=4173
readonly SKILL_MAX_LINES=100
readonly SEP='\037'
readonly BRANCHES=(main develop)
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/cwd" "$tmp/in" "$tmp/log" "$tmp/stub" "$tmp/fakegh"
export GIT_CONFIG_NOSYSTEM=1
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR SCAFFOLD_FAIL_AFTER
printf '[user]\n\tname = Test User\n\temail = t@example.com\n[commit]\n\tgpgsign = false\n[init]\n\tdefaultBranch = main\n' >"$tmp/gitconfig"
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"

FIX="$src/tests/fixtures/scaffold"
sc="$src/kit/skills/scaffold/scripts/scaffold.sh"
hosts="$src/kit/templates/project/code-hosts"
tpl="$src/kit/templates/project"
sk="$src/kit/skills/scaffold"
tpl_moments="$(jq -c '.tracker.moments' "$tpl/agent-kit.json")"
[ -f "$sc" ] || { echo "  scaffold.sh: $sc does not exist"; exit 1; }

# ---- the fakes ------------------------------------------------------------------------------------------------------------
# glab: logs each call (arguments joined by 0x1f, then a line with any stdin). `repo create [GROUP/]NAME` makes a bare repository
# $FAKE_GLAB_DIR/remotes/GROUP/NAME.git, appends `GROUP/NAME VISIBILITY` to repos-created, prints its file:// URL and, as glab does
# inside a repository, adds it as `origin` when there is none. `api` on protected_branches keeps a protected list in the folder;
# every such call also logs the refs the bare repositories hold (api-refs), so a test can tell protect came after the push.
# FAKE_GLAB_ALREADY=1: every branch is already protected (GET answers, POST is a conflict). FAKE_GLAB_API_FAIL=1: api fails.
cat >"$tmp/stub/glab" <<'GLAB_EOF'
#!/usr/bin/env bash
d="$FAKE_GLAB_DIR"; mkdir -p "$d"
{ printf '%s\037' "$@"; printf '\n'; } >>"$d/calls"
args=("$@"); body=""
for ((i = 0; i < ${#args[@]}; i++)); do
  [ "${args[i]}" = "--input" ] && { body="$(cat)"; printf 'stdin: %s\n' "$body" >>"$d/calls"; }
done
case "${1:-}-${2:-}" in
  repo-create)
    spec=""; vis=""; group=""
    for ((i = 2; i < ${#args[@]}; i++)); do
      a="${args[i]}"
      case "$a" in
        --private|--public|--internal) vis="${a#--}" ;;
        --visibility=*) vis="${a#*=}" ;;
        --visibility) vis="${args[i+1]:-}"; i=$((i + 1)) ;;
        --group=*|--namespace=*) group="${a#*=}" ;;
        --group|-g|--namespace) group="${args[i+1]:-}"; i=$((i + 1)) ;;
        --description|-d|--defaultBranch|--remoteName|--readme) i=$((i + 1)) ;;
        -*) ;;
        *) spec="$a" ;;
      esac
    done
    [ -n "$spec" ] || { echo "glab: a project name is required" >&2; exit 1; }
    [ -n "$vis" ] || { echo "glab: say --private, --public or --internal" >&2; exit 1; }
    case "$spec" in */*) path="$spec" ;; *) if [ -n "$group" ]; then path="$group/$spec"; else path="fakeuser/$spec"; fi ;; esac
    bare="$d/remotes/$path.git"; mkdir -p "$bare"; git init -q --bare "$bare"
    echo "$path $vis" >>"$d/repos-created"
    if git rev-parse --git-dir >/dev/null 2>&1 && ! git remote get-url origin >/dev/null 2>&1; then git remote add origin "file://$bare"; fi
    echo "file://$bare" ;;
  api-*)
    all=" ${args[*]} "
    case "$all" in
      *merge_requests*)
        case "$all" in
          *"/merge_requests/7/merge "*)
            [[ "$all" == *" sha=$FAKE_RELEASE_HEAD "* ]] || { echo "glab: SHA mismatch" >&2; exit 1; }
            jq -n --arg sha "$FAKE_RELEASE_COMMIT" '{state:"merged",merge_commit_sha:$sha}' ;;
          *"/merge_requests/7 "*) jq '.[0]' "$d/release-request.json" ;;
          *"/merge_requests "*) cat "$d/release-request.json" ;;
        esac
        exit $? ;;
      *protected_branches*) ;;
      *) exit 0 ;;
    esac
    for b in "$d"/remotes/*/*.git; do [ -d "$b" ] && git -C "$b" for-each-ref --format='%(refname)'; done | tr '\n' ' ' >>"$d/api-refs"
    echo >>"$d/api-refs"
    [ -z "${FAKE_GLAB_API_FAIL:-}" ] || { echo "glab: boom" >&2; exit 1; }
    method=""; name=""; last=""
    for ((i = 0; i < ${#args[@]}; i++)); do
      case "${args[i]}" in
        -X|--method) method="${args[i+1]:-}" ;;
        name=*) name="${args[i]#name=}" ;;
        --field|-f|-F|--raw-field) case "${args[i+1]:-}" in name=*) name="${args[i+1]#name=}" ;; esac ;;
        *protected_branches*) last="${args[i]}" ;;
      esac
    done
    [ -z "$body" ] || name="${name:-$(jq -r '.name // empty' <<<"$body" 2>/dev/null)}"
    if [ -z "$method" ]; then if [ -n "$name" ] || [ -n "$body" ]; then method=POST; else method=GET; fi; fi
    seg="${last##*protected_branches}"; seg="${seg#/}"; seg="${seg%%\?*}"
    state="$d/protected"; touch "$state"
    is_prot() { [ -n "${FAKE_GLAB_ALREADY:-}" ] || grep -qxF -- "$1" "$state"; }
    case "$method" in
      GET)
        if [ -n "$seg" ]; then
          if is_prot "$seg"; then echo "{\"name\":\"$seg\"}"; else echo "glab: not found" >&2; exit 1; fi
        else
          { [ -z "${FAKE_GLAB_ALREADY:-}" ] || printf 'main\ndevelop\n'; cat "$state"; } | jq -R '{name: .}' | jq -s '.'
        fi ;;
      DELETE) grep -vxF -- "$seg" "$state" >"$state.new" || true; mv "$state.new" "$state" ;;
      *)
        if is_prot "$name"; then echo "{\"message\":\"Protected branch '$name' already exists\"}" >&2; exit 1; fi
        echo "$name" >>"$state"; echo "{\"name\":\"$name\"}" ;;
    esac ;;
esac
exit 0
GLAB_EOF
# gh: the wrapper handles `api ...protection` (logs the call and its stdin to api-calls, keeps state in protected) and passes
# everything else to the shared fake gh. FAKE_GH_ALREADY=1: every branch already has protection. FAKE_GH_PROTECT_FAIL=1: it fails.
cat >"$tmp/stub/gh" <<'GH_EOF'
#!/usr/bin/env bash
d="$FAKE_GH_DIR"; mkdir -p "$d"
all=" $* "
case "$all" in
  *" api "*protection*)
    body=""; for a in "$@"; do [ "$a" = "--input" ] && body="$(cat)"; done
    { printf '%s\037' "$@"; printf '\n'; [ -z "$body" ] || printf 'stdin: %s\n' "$body"; } >>"$d/api-calls"
    for b in "$d"/remotes/*/*.git; do [ -d "$b" ] && git -C "$b" for-each-ref --format='%(refname)'; done | tr '\n' ' ' >>"$d/api-refs"
    echo >>"$d/api-refs"
    [ -z "${FAKE_GH_PROTECT_FAIL:-}" ] || { echo "gh: boom" >&2; exit 1; }
    method=GET; prev=""
    for a in "$@"; do case "$prev" in -X|--method) method="$a" ;; esac; prev="$a"; done
    br=""; for a in "$@"; do case "$a" in */branches/*/protection*) br="${a#*/branches/}"; br="${br%%/protection*}" ;; esac; done
    state="$d/protected"; touch "$state"
    if [ "$method" = GET ]; then
      if [ -n "${FAKE_GH_ALREADY:-}" ] || grep -qxF -- "$br" "$state"; then echo "{\"url\":\"protection\"}"; exit 0; fi
      echo "gh: not found" >&2; exit 1
    fi
    echo "$br" >>"$state"; echo "{\"url\":\"protection\"}"; exit 0 ;;
esac
exec "$FAKE_GH_REAL" "$@"
GH_EOF
chmod +x "$tmp/stub/glab" "$tmp/stub/gh"
install_fake_gh "$tmp/fakegh"
export FAKE_GH_REAL="$tmp/fakegh/gh"
export PATH="$tmp/stub:$PATH"

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
yes_() { local l="$1"; shift; "$@" >/dev/null 2>&1 || { echo "  $l"; fails=$((fails+1)); }; }
no_() { local l="$1"; shift; ! "$@" >/dev/null 2>&1 || { echo "  $l"; fails=$((fails+1)); }; }
matches() { grep -qiE -- "$2" <<<"$3" || { echo "  $1: output lacks /$2/: $(head -c "$SHOW_BYTES" <<<"$3")"; fails=$((fails+1)); }; }
nlines() { local n; n="$(grep -c -- "$2" <<<"$1" || true)"; echo "$n"; }
flat() { [ -f "$1" ] && tr "$SEP" " " <"$1"; return 0; }
fl() { [ -f "$1" ] && wc -l <"$1" | tr -d " " || echo 0; }

# ---- (a) protect, run in a repository with an origin remote ---------------------------------------------------------------
mkrepo() {   # mkrepo NAME REMOTE_URL: a repository with a commit on main and a develop branch
  local r="$tmp/$1"; mkdir -p "$r"; git -C "$r" init -q -b main; echo x >"$r/f"; git -C "$r" add f; git -C "$r" commit -q -m first
  git -C "$r" branch develop; [ -z "${2:-}" ] || git -C "$r" remote add origin "$2"
}
XE=()
# hc REPO SCRIPT ARGS...: run a code-host script in REPO with the fakes' state in $tmp/state-REPO; sets out and rc.
hc() {
  local r="$1" s="$2"; shift "$HC_SHIFT"
  out="$(cd "$tmp/$r" && env -u AGENT_KIT_PROJECT FAKE_GLAB_DIR="$tmp/state-$r" FAKE_GH_DIR="$tmp/state-$r" ${XE[@]+"${XE[@]}"} bash "$hosts/$s" "$@" 2>&1)"; rc=$?
}
mkrepo gl git@gitlab.example.com:grp/proj.git
mkrepo gh git@github.com:acme/proj.git
mkrepo pg ""
if [ -f "$hosts/gitlab.sh" ]; then
  hc gl gitlab.sh protect main develop
  check "gitlab protect" 0 "$rc"
  for b in "${BRANCHES[@]}"; do
    contains "gitlab protect: prints the branch $b" "protected: $b" "$out"
    contains "gitlab protect: the glab calls name $b" "$b" "$(flat "$tmp/state-gl/calls")"
  done
  log="$(flat "$tmp/state-gl/calls")"
  contains "gitlab protect: goes through the protected_branches API" protected_branches "$log"
  contains "gitlab protect: no force push" "allow_force_push=false" "$log"
  contains "gitlab protect: merges by maintainers" "merge_access_level=$MERGE_LEVEL_MAINTAINER" "$log"
  contains "gitlab protect: uses glab api" "api" "$log"
  XE=(FAKE_GLAB_ALREADY=1); hc gl gitlab.sh protect main develop; XE=()
  check "gitlab protect: already protected is not an error" 0 "$rc"
  for b in "${BRANCHES[@]}"; do contains "gitlab protect, already protected: prints $b" "protected: $b" "$out"; done
  hc gl gitlab.sh protect main develop
  check "gitlab protect: a plain second run" 0 "$rc"
  hc gl gitlab.sh protect
  check "gitlab protect: no branch is exit 2" "$EXIT_USAGE" "$rc"
  XE=(FAKE_GLAB_API_FAIL=1); hc gl gitlab.sh protect main; XE=()
  check "gitlab protect: a failing api call is exit 1" "$EXIT_FAILED" "$rc"
else
  echo "  gitlab.sh: $hosts/gitlab.sh does not exist"; fails=$((fails+1))
fi
hc gh github.sh protect main develop
check "github protect" 0 "$rc"
glog="$(cat "$tmp/state-gh/api-calls" 2>/dev/null | tr "$SEP" ' ')"
for b in "${BRANCHES[@]}"; do
  contains "github protect: prints $b" "protected: $b" "$out"
  contains "github protect: the gh api calls name $b" "branches/$b/protection" "$glog"
done
matches "github protect: no force push" 'allow_force_pushes[^a-z]*false' "$glog"
matches "github protect: no deletion" 'allow_deletions[^a-z]*false' "$glog"
XE=(FAKE_GH_ALREADY=1); hc gh github.sh protect main develop; XE=()
check "github protect: already protected is not an error" 0 "$rc"
for b in "${BRANCHES[@]}"; do contains "github protect, already protected: prints $b" "protected: $b" "$out"; done
hc gh github.sh protect
check "github protect: no branch is exit 2" "$EXIT_USAGE" "$rc"
XE=(FAKE_GH_PROTECT_FAIL=1); hc gh github.sh protect main; XE=()
check "github protect: a failing api call is exit 1" "$EXIT_FAILED" "$rc"
hc pg git.sh protect main develop
check "git protect" 0 "$rc"
for b in "${BRANCHES[@]}"; do contains "git protect: $b" "no host: $b not protected" "$out"; done

# A release merge carries the reviewed request and the expected head through to GitLab.
mkrepo gl-release git@gitlab.example.com:grp/proj.git
printf '{"environments":{"dev":{"branch":"develop"},"prod":{"branch":"main"}}}\n' >"$tmp/gl-release/agent-kit.json"
mkdir -p "$tmp/state-gl-release"
release_head="$(git -C "$tmp/gl-release" rev-parse HEAD)"
readonly release_commit=1234567890123456789012345678901234567890
readonly RELEASE_IID=7
jq -nc --arg sha "$release_head" --argjson iid "$RELEASE_IID" '[{iid:$iid,sha:$sha,state:"opened",source_branch:"develop",target_branch:"main"}]' >"$tmp/state-gl-release/release-request.json"
XE=("FAKE_RELEASE_HEAD=$release_head" "FAKE_RELEASE_COMMIT=$release_commit")
hc gl-release gitlab.sh merge "$RELEASE_IID" --expected-head "$release_head"
check "gitlab release merge with approval" 0 "$rc"
is "gitlab release merge returns the actual commit" "merged $release_commit" "$out"
contains "gitlab release merges the approved request" "/merge_requests/$RELEASE_IID/merge" "$(flat "$tmp/state-gl-release/calls")"
contains "gitlab release enforces approval at the host" "sha=$release_head" "$(flat "$tmp/state-gl-release/calls")"
: >"$tmp/state-gl-release/calls"
hc gl-release gitlab.sh merge
no_ "gitlab release merge without approval fails" test "$rc" = 0
lacks "gitlab release without approval cannot merge" "/merge_requests/$RELEASE_IID/merge" "$(flat "$tmp/state-gl-release/calls")"
XE=()

# ---- (b) gitlab.sh create ------------------------------------------------------------------------------------------------
if [ -f "$hosts/gitlab.sh" ]; then
  mkrepo c1 ""; hc c1 gitlab.sh create proj grp private
  check "gitlab create, private" 0 "$rc"
  is "gitlab create: the group is in the path, private" "grp/proj private" "$(cat "$tmp/state-c1/repos-created" 2>&1)"
  isurl="$(git -C "$tmp/c1" remote get-url origin 2>&1)"
  is "gitlab create: origin is the new project" "file://$tmp/state-c1/remotes/grp/proj.git" "$isurl"
  mkrepo c2 ""; hc c2 gitlab.sh create proj grp public
  check "gitlab create, public" 0 "$rc"
  is "gitlab create: public only when asked" "grp/proj public" "$(cat "$tmp/state-c2/repos-created" 2>&1)"
  mkrepo c3 ""; hc c3 gitlab.sh create proj me private
  check "gitlab create, account me" 0 "$rc"
  is "gitlab create: me means no group" "fakeuser/proj private" "$(cat "$tmp/state-c3/repos-created" 2>&1)"
  hc c1 gitlab.sh create proj grp private
  check "gitlab create: an existing origin is exit 1" "$EXIT_FAILED" "$rc"
  mkrepo c4 ""; hc c4 gitlab.sh create proj grp secret
  check "gitlab create: a visibility other than private or public is exit 2" "$EXIT_USAGE" "$rc"
  is "gitlab create: nothing was created for it" "" "$(cat "$tmp/state-c4/repos-created" 2>/dev/null)"
  hc c4 gitlab.sh create proj
  check "gitlab create: the wrong number of arguments is exit 2" "$EXIT_USAGE" "$rc"
  hc c4 gitlab.sh bogus
  check "gitlab.sh: an unknown command is exit 2" "$EXIT_USAGE" "$rc"
fi

# ---- (c) scaffold.sh end to end ------------------------------------------------------------------------------------------
XS=()
# sx CASE ARGS...: run scaffold.sh from a neutral folder; both fakes keep their state under $tmp/hd/CASE.
sx() {
  local c="$1"; shift
  mkdir -p "$tmp/hd/$c"
  out="$(cd "$tmp/cwd" && env AGENT_KIT_CHECK_LOG="$tmp/log/$c.checks" FIXTURE_LOG="$tmp/log/$c.fix" PM_LOG="$tmp/log/$c.pm" \
    FAKE_GH_DIR="$tmp/hd/$c" FAKE_GLAB_DIR="$tmp/hd/$c" ${XS[@]+"${XS[@]}"} bash "$sc" "$@" 2>&1)"; rc=$?
}
ans() {   # ans CASE: the default new-project answers: web on the fixture generator, file tracker, plain git
  jq -n --arg t "$tmp/ws/$1/demo-app" --arg f "$FIX" --arg port "$PREVIEW_PORT" --argjson m "$tpl_moments" '{
    name: "demo-app", target: $t, goal: "A small app that says hello to the people at the front desk.",
    platform: "web", package_manager: "none",
    generator: ("sh " + $f + "/gen.sh"), needs: ["sh"],
    check: ("sh " + $f + "/check.sh"), test_paths: ["test/**"], test_file: "test/app.test.sh",
    runtime_paths: ["src/**", "package.json"],
    preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped",
    tracker: "file", writes: "auto", moments: $m, code_host: "git", account: "me", visibility: "private",
    design: "no", tag_format: "default", tag_format_text: "", mutation: "off", lookups: []
  }'
}
mk() { mkdir -p "$tmp/ws/$1"; ans "$1" | jq "${2:-.}" >"$tmp/in/$1.json"; A="$tmp/in/$1.json"; P="$tmp/ws/$1/demo-app"; G="$tmp/in/$1.files.json"; HD="$tmp/hd/$1"; BARE="$HD/remotes/acme/demo-app.git"; }
go() {   # go CASE: call 1, the generator-files map, call two. Sets r2.
  sx "$1" --answers "$A" --yes --stage generate
  jq '[.generator_paths | . as $a | range(0; length) | {key: $a[.], value: "Generated line \(. + 1)"}] | from_entries' "$P/private/scaffold-state.json" >"$G" 2>/dev/null || echo '{}' >"$G"
  sx "$1" --answers "$A" --generator-files "$G" --yes; r2=$rc
}
has_step() { jq -e --arg s "$1" '(.steps // []) | index($s) != null' "$P/private/scaffold-state.json" >/dev/null 2>&1; }
refs_of() { git -C "$BARE" for-each-ref --format='%(refname)' 2>/dev/null | tr '\n' ' '; }

# e2e HOST: HOST is gitlab or github. A new project, --create-remote: repository, push, protect; then the rerun; then a failed protect.
e2e() {
  local h="$1" fail apilog want_create="repo create " c="ok-$1"
  [ "$h" = gitlab ] && apilog="calls" || apilog="api-calls"
  [ "$h" = gitlab ] && fail=FAKE_GLAB_API_FAIL=1 || fail=FAKE_GH_PROTECT_FAIL=1
  mk "$c" ".code_host = \"$h\" | .account = \"acme\""; go "$c"
  check "$h: the local run" 0 "$r2"
  [ "$r2" = 0 ] || return 0
  sx "$c" --answers "$A" --create-remote
  check "$h: --create-remote" 0 "$rc"
  is "$h: the repository (account acme, private)" "acme/demo-app private" "$(cat "$HD/repos-created" 2>&1)"
  for b in "${BRANCHES[@]}"; do
    contains "$h: $b landed in the remote" "refs/heads/$b" "$(refs_of)"
    contains "$h: the $h api calls name $b" "$b" "$(flat "$HD/$apilog")"
  done
  contains "$h: the first protect call came after the push" "refs/heads/develop" "$(head -1 "$HD/api-refs" 2>/dev/null)"
  contains "$h: the first protect call came after the push of main" "refs/heads/main" "$(head -1 "$HD/api-refs" 2>/dev/null)"
  has_step protected || { echo "  $h: the step protected is not in the state file"; fails=$((fails+1)); }
  [ "$(jq '(.steps | index("pushed")) < (.steps | index("protected"))' "$P/private/scaffold-state.json" 2>/dev/null)" = true ] ||
    { echo "  $h: protected does not come after pushed"; fails=$((fails+1)); }
  matches "$h: the output names the protection" 'protect' "$out"
  matches "$h: the output names main" 'main' "$out"
  matches "$h: the output names develop" 'develop' "$out"
  local before; before="$(fl "$HD/$apilog")"
  sx "$c" --answers "$A" --create-remote
  check "$h: --create-remote again" 0 "$rc"
  is "$h: a second --create-remote protects no more" "$before" "$(fl "$HD/$apilog")"
  is "$h: a second --create-remote creates no more" 1 "$(fl "$HD/repos-created")"

  c="fail-$h"; mk "$c" ".code_host = \"$h\" | .account = \"acme\""; go "$c"
  check "$h: the local run before a failing protect" 0 "$r2"
  [ "$r2" = 0 ] || return 0
  XS=("$fail"); sx "$c" --answers "$A" --create-remote; XS=()
  check "$h: a failing protect is exit 1" "$EXIT_FAILED" "$rc"
  is "$h: the repository stays" 1 "$(fl "$HD/repos-created")"
  contains "$h: main is on the remote after a failed protect" "refs/heads/main" "$(refs_of)"
  contains "$h: develop is on the remote after a failed protect" "refs/heads/develop" "$(refs_of)"
  has_step pushed || { echo "  $h: pushed is not recorded after a failed protect"; fails=$((fails+1)); }
  ! has_step protected || { echo "  $h: protected is recorded after a failed protect"; fails=$((fails+1)); }
  matches "$h: the message names main" 'main' "$out"
  matches "$h: the message names develop" 'develop' "$out"
  matches "$h: the message says protect" 'protect' "$out"
  local creates; creates="$(nlines "$(flat "$HD/calls")" "$want_create")"
  sx "$c" --answers "$A" --create-remote
  check "$h: the rerun after a failed protect" 0 "$rc"
  has_step protected || { echo "  $h: the rerun did not record protected"; fails=$((fails+1)); }
  is "$h: the rerun creates nothing" "$creates" "$(nlines "$(flat "$HD/calls")" "$want_create")"
  is "$h: the rerun creates no second repository" 1 "$(fl "$HD/repos-created")"
  for b in "${BRANCHES[@]}"; do contains "$h: the rerun protected $b" "$b" "$(flat "$HD/$apilog")"; done
}
e2e gitlab
e2e github

# plain git: nothing is protected, and the output says so
mk plain '.code_host = "git"'; go plain
check "git: the local run" 0 "$r2"
sx plain --answers "$A" --create-remote
check "git: --create-remote" 0 "$rc"
matches "git: the output says nothing was protected" 'nothing (was )?protected|not protected|no protection' "$out"
is "git: no glab call" "" "$(cat "$HD/calls" 2>/dev/null)"

# ---- (d) code_host gitlab in the answers ----------------------------------------------------------------------------------
mk gltr '.code_host = "gitlab" | .tracker = "github"'
sx gltr --answers "$A"
check "gitlab host with the github tracker is refused" "$EXIT_USAGE" "$rc"
matches "gitlab host with the github tracker: the message names the github host" 'github' "$out"
mk glfile '.code_host = "gitlab"'
sx glfile --answers "$A"
check "gitlab host with the file tracker is accepted" 0 "$rc"
mk glbad '.code_host = "bitbucket"'
sx glbad --answers "$A"
check "an unknown host is refused" "$EXIT_USAGE" "$rc"
matches "the refusal lists gitlab" 'gitlab' "$out"
sx help --help
check "--help" 0 "$rc"
is "--help names gitlab for both code_host fields" "$WANT_HELP_LINES" "$(grep -E 'code_host' <<<"$out" | grep -ciF gitlab)"
# adapt mode accepts gitlab
ar="$tmp/ws/adapt/proj"; mkdir -p "$ar"; git -C "$ar" init -q -b main; echo x >"$ar/f"; git -C "$ar" add f; git -C "$ar" commit -q -m first; git -C "$ar" branch develop
adapt_answers() {
  jq -n --arg t "$ar" --arg host "$1" --arg port "$PREVIEW_PORT" '{
    mode: "adapt", name: "proj", target: $t, layout: "private", code_host: $host,
    dev_branch: "develop", prod_branch: "main", dev_deploy: "echo deploy dev", prod_deploy: "echo deploy prod",
    check: "make check", test_paths: ["test/**"], runtime_paths: ["src/**"],
    preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped",
    smoke: "echo smoke", smoke_prod: "echo smoke prod", e2e: "echo e2e",
    tracker: "file", writes: "ask",
    moments: {"planning-started": null, "spec-approved": null, "build-started": null, "build-finished": null,
      "landed": null, "release-checked": null, "released": null, "sent-back": null},
    sizes: {}, mutation: "off", lookups: []
  }' >"$tmp/in/adapt-$1.json"
}
adapt_answers git; sx adapt-git --answers "$tmp/in/adapt-git.json"
check "adapt answers with code_host git (the control)" 0 "$rc"
adapt_answers gitlab; sx adapt-gl --answers "$tmp/in/adapt-gitlab.json"
check "adapt answers with code_host gitlab" 0 "$rc"
adapt_answers bitbucket; sx adapt-bad --answers "$tmp/in/adapt-bitbucket.json"
check "adapt answers with an unknown host" "$EXIT_USAGE" "$rc"
matches "the adapt refusal lists gitlab" 'gitlab' "$out"

# ---- (e) the texts ----------------------------------------------------------------------------------------------------------
options="$sk/references/options.md"; skill="$sk/SKILL.md"; adapt="$sk/references/adapt.md"
row() { awk -v h="### $2" '$0 == h {f=1; next} f && /^#/ {exit} f' "$1"; }
val() { row "$1" "$2" | grep -E "^- $3: " | head -1 | sed -E 's/^- [a-z_]+: `(.*)`$/\1/'; }
gl='GitLab (code host)'
[ -n "$(row "$options" "$gl")" ] || { echo "  options.md has no '### $gl' row"; fails=$((fails+1)); }
is "options.md GitLab: adapter" gitlab "$(val "$options" "$gl" adapter)"
is "options.md GitLab: needs" '["glab","git"]' "$(val "$options" "$gl" needs)"
is "options.md GitLab: signed_in" 'glab auth status' "$(val "$options" "$gl" signed_in)"
is "options.md GitLab: needs_remote" yes "$(val "$options" "$gl" needs_remote)"
is "options.md GitLab: setup" no "$(val "$options" "$gl" setup)"
contains "options.md GitLab: about names GitLab" GitLab "$(val "$options" "$gl" about)"
[ -n "$(val "$options" "$gl" about)" ] || { echo "  options.md GitLab: no about line"; fails=$((fails+1)); }
is "options.md GitHub row keeps its wording" 'Keeps the code on GitHub and opens a pull request, a page where a change is reviewed before it is merged. A free GitHub account is enough.' "$(val "$options" 'GitHub (code host)' about)"
matches "options.md: the adapter line lists gitlab for code_host" 'code_host.*gitlab' "$(grep -F 'code_host' "$options" | head -1)"
step4="$(awk '/^[0-9]+\. \*\*Code host/ {f=1; print; next} f && /^[0-9]+\. \*\*/ {exit} f' "$skill")"
step11="$(awk '/^[0-9]+\. \*\*Outward yes/ {f=1; print; next} f && /^[0-9]+\. \*\*/ {exit} f' "$skill")"
[ -n "$step4" ] || { echo "  SKILL.md has no step 4 (Code host)"; fails=$((fails+1)); }
for w in GitLab 'technical track' 'track.sh group' private origin protect; do
  contains "SKILL.md step 4 holds: $w" "$w" "$step4"
done
matches "SKILL.md step 4: GitLab is the recommendation on the technical track" 'GitLab[^.]*technical track' "$step4"
matches "SKILL.md step 4: GitHub is the recommendation on the non-technical track" 'GitHub[^.]*non-technical track' "$step4"
matches "SKILL.md step 4: only the technical track may choose public" 'public' "$step4"
matches "SKILL.md step 4: the group is saved with track.sh group set" 'track\.sh group set' "$step4"
matches "SKILL.md step 4: main and develop are protected" 'main[^.]*develop|develop[^.]*main' "$step4"
matches "SKILL.md step 4: one outward yes" 'one outward yes|one yes' "$step4"
matches "SKILL.md step 4: one plain sentence" 'plain sentence' "$step4"
matches "SKILL.md step 11 covers the gitlab host" 'gitlab' "$step11"
[ "$(wc -l <"$skill")" -le "$SKILL_MAX_LINES" ] || { echo "  SKILL.md is over $SKILL_MAX_LINES lines"; fails=$((fails+1)); }
oline="$(grep -F 'origin' "$adapt" | head -1)"
matches "adapt.md: the origin remote line names GitLab" 'gitlab' "$oline"
matches "adapt.md: with no remote the skill proposes creating one" 'no remote[^.]*propos[a-z]*[^.]*creat' "$(grep -F 'origin' "$adapt")"

[ "$fails" -eq 0 ] || exit 1
exit 0
