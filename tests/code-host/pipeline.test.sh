#!/usr/bin/env bash
# `kit-bin/host/code-host pipeline REF` prints one JSON object {"state", "url", "sha"} for the latest pipeline or workflow run
# on the branch REF. state is success, failed, running or none (none: no run on that branch). Exit 1 on a host failure, 2 with
# no REF. The git driver has no pipelines: state none, exit 0, whatever the repository. Drivers are tested through the front
# door with a fake `gh` and a fake `glab` first on PATH; hosts, projects and links are made up.
#
# Shapes the fakes answer with (the driver may use either call and must handle the host's own states):
#   gh run list ...        a JSON list, newest first: [{"status","conclusion","url","headSha","databaseId"}]
#   gh api .../actions/runs...   {"workflow_runs": [{"status","conclusion","html_url","head_sha","id"}]}
#   glab api projects/g%2Fp/pipelines...   [{"id","status","web_url","sha","ref"}], newest first
# GitHub: completed+success is success, completed+failure is failed, queued and in_progress are running. GitLab: success,
# failed, running and pending (also created) are as named, the last two both running. `--jq`/`-q` is applied as gh and glab do.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_FAILED=1
readonly EXIT_USAGE=2
readonly RUN_URL="https://ci.example.test/runs/501"
readonly RUN_ID=501
readonly RUN_SHA="abcdef1234567890abcdef1234567890abcdef12"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
ch="$src/kit/bin/host/code-host"
export FAKE="$tmp/fake"; mkdir -p "$FAKE" "$tmp/bin"

cat >"$tmp/bin/gh" <<'GH_EOF'
#!/usr/bin/env bash
{ printf '%s\037' "$@"; printf '\n'; } >>"$FAKE/gh-calls"
[ -z "${FAKE_FAIL:-}" ] || { echo "gh: boom" >&2; exit 1; }
expr=""; prev=""
for a in "$@"; do case "$prev" in --jq|-q) expr="$a" ;; esac; prev="$a"; done
answer() { if [ -n "$expr" ]; then jq -r "$expr" <"$1"; else cat "$1"; fi; }
case "${1:-} ${2:-}" in
  "run list") answer "$FAKE/gh-run-list.json" ;;
  api*) case " $* " in *actions/runs*) answer "$FAKE/gh-api-runs.json" ;; *) echo "{}" ;; esac ;;
  *) echo "fake gh: unexpected $*" >&2; exit 1 ;;
esac
GH_EOF
cat >"$tmp/bin/glab" <<'GLAB_EOF'
#!/usr/bin/env bash
{ printf '%s\037' "$@"; printf '\n'; } >>"$FAKE/glab-calls"
[ -z "${FAKE_FAIL:-}" ] || { echo "glab: boom" >&2; exit 1; }
case "${1:-}" in
  api) case " $* " in *pipelines*) cat "$FAKE/glab-pipelines.json" ;; *) echo "{}" ;; esac ;;
  *) echo "fake glab: unexpected $*" >&2; exit 1 ;;
esac
GLAB_EOF
chmod +x "$tmp/bin/gh" "$tmp/bin/glab"
export PATH="$tmp/bin:$PATH"

newrepo() {   # newrepo NAME ORIGIN: a fresh repository on branch main; sets R
  R="$tmp/$1"; git init -q -b main "$R"; git -C "$R" config user.email t@example.com; git -C "$R" config user.name t
  [ -z "${2:-}" ] || git -C "$R" remote add origin "$2"
}
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
# gh_state STATE: both canned answers for the GitHub fake
gh_state() {
  local status conclusion
  case "$1" in
    success) status=completed conclusion=success ;;
    failed) status=completed conclusion=failure ;;
    running) status=in_progress conclusion="" ;;
    queued) status=queued conclusion="" ;;
    none) printf '[]' >"$FAKE/gh-run-list.json"; printf '{"total_count":0,"workflow_runs":[]}' >"$FAKE/gh-api-runs.json"; return 0 ;;
  esac
  jq -n --arg s "$status" --arg c "$conclusion" --arg u "$RUN_URL" --arg h "$RUN_SHA" --argjson i "$RUN_ID" \
    '[{status: $s, conclusion: (if $c == "" then null else $c end), url: $u, headSha: $h, databaseId: $i}]' >"$FAKE/gh-run-list.json"
  jq -n --arg s "$status" --arg c "$conclusion" --arg u "$RUN_URL" --arg h "$RUN_SHA" --argjson i "$RUN_ID" \
    '{total_count: 1, workflow_runs: [{status: $s, conclusion: (if $c == "" then null else $c end), html_url: $u, head_sha: $h, id: $i}]}' >"$FAKE/gh-api-runs.json"
}
# gl_state STATUS: the GitLab fake's newest pipeline (none: an empty list)
gl_state() {
  if [ "$1" = none ]; then printf '[]' >"$FAKE/glab-pipelines.json"; return 0; fi
  jq -n --arg s "$1" --arg u "$RUN_URL" --arg h "$RUN_SHA" --argjson i "$RUN_ID" '[{id: $i, status: $s, web_url: $u, sha: $h, ref: "main"}]' >"$FAKE/glab-pipelines.json"
}
# pipe ARGS...: the front door in $R; sets OUT, RC
pipe() { OUT="$(cd "$R" && "$ch" pipeline "$@" 2>/dev/null)"; RC=$?; }
# shape LABEL STATE: one JSON object with exactly the keys state, url, sha; the state is as named
shape() {
  is "$1: exit" 0 "$RC"
  is "$1: one object with state, url and sha" '["sha","state","url"]' "$(jq -c 'keys' <<<"$OUT" 2>/dev/null)"
  is "$1: state" "$2" "$(jq -r .state <<<"$OUT" 2>/dev/null)"
}

# --- GitHub ---------------------------------------------------------------------------------------------------------------------
newrepo gh git@github.com:o/r.git
for pair in success=success failed=failed running=running queued=running; do
  : >"$FAKE/gh-calls"; gh_state "${pair%=*}"; pipe main
  shape "github ${pair%=*}" "${pair##*=}"
  is "github ${pair%=*}: url" "$RUN_URL" "$(jq -r .url <<<"$OUT" 2>/dev/null)"
  is "github ${pair%=*}: sha" "$RUN_SHA" "$(jq -r .sha <<<"$OUT" 2>/dev/null)"
  contains "github ${pair%=*}: asks for the branch" "main" "$(tr '\037' ' ' <"$FAKE/gh-calls")"
done
gh_state none; pipe main
shape "github none" none
is "github none: url is empty" "" "$(jq -r .url <<<"$OUT" 2>/dev/null)"
is "github none: sha is empty" "" "$(jq -r .sha <<<"$OUT" 2>/dev/null)"
: >"$FAKE/gh-calls"; gh_state success; pipe release-line
contains "github: the branch asked for is the one given" "release-line" "$(tr '\037' ' ' <"$FAKE/gh-calls")"
FAKE_FAIL=1 pipe main
is "github host failure: exit" "$EXIT_FAILED" "$RC"; is "github host failure: no state on stdout" "" "$OUT"
pipe; is "no REF: exit" "$EXIT_USAGE" "$RC"

# --- GitLab -------------------------------------------------------------------------------------------------------------------
newrepo gl git@gitlab.example.com:g/p.git
for pair in success=success failed=failed running=running pending=running created=running; do
  : >"$FAKE/glab-calls"; gl_state "${pair%=*}"; pipe main
  shape "gitlab ${pair%=*}" "${pair##*=}"
  is "gitlab ${pair%=*}: url" "$RUN_URL" "$(jq -r .url <<<"$OUT" 2>/dev/null)"
  is "gitlab ${pair%=*}: sha" "$RUN_SHA" "$(jq -r .sha <<<"$OUT" 2>/dev/null)"
  contains "gitlab ${pair%=*}: asks for the project's pipelines" "projects/g%2Fp/pipelines" "$(tr '\037' ' ' <"$FAKE/glab-calls")"
  contains "gitlab ${pair%=*}: asks for the branch" "main" "$(tr '\037' ' ' <"$FAKE/glab-calls")"
done
gl_state none; pipe main
shape "gitlab none" none
is "gitlab none: url is empty" "" "$(jq -r .url <<<"$OUT" 2>/dev/null)"
is "gitlab none: sha is empty" "" "$(jq -r .sha <<<"$OUT" 2>/dev/null)"
FAKE_FAIL=1 pipe main
is "gitlab host failure: exit" "$EXIT_FAILED" "$RC"; is "gitlab host failure: no state on stdout" "" "$OUT"
pipe; is "gitlab no REF: exit" "$EXIT_USAGE" "$RC"

# --- plain git: no pipelines, ever -------------------------------------------------------------------------------------------------
newrepo plain "$tmp/not-a-host.git"
: >"$FAKE/gh-calls"; : >"$FAKE/glab-calls"
pipe main
shape "git" none
is "git: url is empty" "" "$(jq -r .url <<<"$OUT" 2>/dev/null)"
is "git: sha is empty" "" "$(jq -r .sha <<<"$OUT" 2>/dev/null)"
is "git: no host tool is called" "0" "$(cat "$FAKE/gh-calls" "$FAKE/glab-calls" | wc -l | tr -d ' ')"
newrepo noorigin; pipe main; shape "git, no origin" none

# --- the driver contract documents it --------------------------------------------------------------------------------------------
doc="$src/kit/docs/code-host-driver.md"
row="$(grep -E '^\| `pipeline REF`' "$doc" || true)"
[ -n "$row" ] || { echo "  code-host-driver.md: no table row for \`pipeline REF\`"; fails=$((fails+1)); }
for w in success failed running none; do contains "code-host-driver.md pipeline row names the state $w" "$w" "$row"; done
exit "$fails"
