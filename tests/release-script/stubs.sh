# shellcheck shell=bash
# shellcheck disable=SC2034  # the names are for the suites
# Fixture of the bin/release suites (check.test.sh, finish.test.sh beside it). Source it after lib.sh's
# directory is known; it is not a test. release_template builds, once: a bare origin, a clone of it that holds the checkout's
# bin/, packaging/, kit/bin/ and install.ps1 with stand-ins for bin/release-gate and packaging/build-windows-package, and the
# state of the stand-in gh (fake-gh.sh). new_case NAME copies it; release ARGS runs bin/release there.
# Stand-ins on PATH: gh, git (logs, then the real one), uname (FAKE_UNAME, default Darwin), caffeinate, curl, sleep.
# All of them log to $gh_dir/calls.log.
source "$(dirname "${BASH_SOURCE[0]}")/../lib/lib.sh"
readonly VERSION=v0.1.0
readonly REHEARSAL=v0.1.0-rc1
readonly PREVIOUS=v0.0.9
readonly OLDER=v0.0.8
readonly RC_DONE=0 RC_STOP=1 RC_USAGE=2 RC_APPROVAL=3
readonly RUN_BOUND_SECONDS=60
readonly LINUX_RUN_ID=100
readonly NEXT_RUN_ID=1000 NEXT_ASSET_ID=500 NEXT_RELEASE_ID=900
readonly PREVIOUS_RELEASE_ID=800 OLDER_RELEASE_ID=799
readonly POLL_SECONDS=30
# the node_modules folder release() hands to bin/release; a case changes NODE_MODULES, empty means unset
readonly SHA_BITS=256
readonly ZERO_SHA=0000000000000000000000000000000000000000
readonly DEBS_AND_RPMS="agent-kit_amd64.deb agent-kit_arm64.deb agent-kit.x86_64.rpm agent-kit.aarch64.rpm"
readonly ZIP_NAME="agent-kit-$VERSION-windows.zip"
readonly SUM_NAME="$ZIP_NAME.sha256"
readonly NOTE_LINE="The thing that is new in this release."
readonly JQ_BASE=https://example.invalid/jq-pinned/
readonly BOUNDED="$src/tests/lib/bounded.pl"
REAL_GIT="$(command -v git)"
readonly REAL_GIT
work="$(mktemp -d)"; work="$(cd "$work" && pwd -P)"; trap 'rm -rf "$work"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com

fail() { echo "  $*"; fails=$((fails + 1)); }
is() { [ "$2" = "$3" ] || fail "$1: expected '$2', got '$3'"; }
says() { grep -qiE -- "$2" <<<"$out" || fail "$1: output lacks /$2/: $(tail -n "$TAIL_LINES" <<<"$out")"; }
readonly TAIL_LINES=8

NODE_MODULES="$work/node_modules"

write_node_modules() {   # write_node_modules DIR: what the suites of the code checks look for
  mkdir -p "$1/.bin" "$1/oxlint" "$1/vue"
  printf '#!/bin/sh\n' >"$1/.bin/oxlint"
  chmod +x "$1/.bin/oxlint"
}

write_stubs() {   # write_stubs DIR
  mkdir -p "$1"
  cp "$src/tests/release-script/fake-gh.sh" "$1/gh"
  cat >"$1/git" <<STUB
#!/bin/sh
echo "git \$*" >>"\$FAKE_GH_DIR/calls.log"
exec "$REAL_GIT" "\$@"
STUB
  cat >"$1/uname" <<'STUB'
#!/bin/sh
case "${1:-}" in ''|-s) echo "${FAKE_UNAME:-Darwin}"; exit 0 ;; esac
exec /usr/bin/env -i /bin/sh -c 'PATH=/usr/bin:/bin; uname "$@"' _ "$@"
STUB
  cat >"$1/caffeinate" <<'STUB'
#!/bin/sh
echo "caffeinate $*" >>"$FAKE_GH_DIR/calls.log"
STUB
  cat >"$1/sleep" <<'STUB'
#!/bin/sh
echo "sleep $*" >>"$FAKE_GH_DIR/calls.log"
STUB
  cat >"$1/curl" <<'STUB'
#!/bin/sh
echo "curl $*" >>"$FAKE_GH_DIR/calls.log"
out=""; remote=0; url=""
while [ $# -gt 0 ]; do
  case "$1" in
    --output|-o) out="$2"; shift ;;
    --remote-name|-O) remote=1 ;;
    --retry|--max-time|--connect-timeout) shift ;;
    -[!-]*o) out="$2"; shift ;;
    -[!-]*O) remote=1 ;;
    -*) ;;
    *) url="$1" ;;
  esac
  shift
done
[ "$remote" -eq 0 ] || out="${url##*/}"
if [ -n "$out" ]; then echo "jq stand-in" >"$out"; else echo "jq stand-in"; fi
STUB
  chmod +x "$1"/*
}

write_fixture_stubs() {   # write_fixture_stubs REPO
  cat >"$1/bin/release-gate" <<'STUB'
#!/usr/bin/env bash
echo "release-gate" >>"$FAKE_GH_DIR/calls.log"
cat >"$FAKE_GH_DIR/gate.stdin"
git rev-parse --show-toplevel >"$FAKE_GH_DIR/gate.top"
echo "${AGENT_KIT_RELEASE_WAIT:-}" >"$FAKE_GH_DIR/gate.wait"
exit "${FAKE_GATE_RC:-0}"
STUB
  cat >"$1/packaging/build-windows-package" <<'STUB'
#!/usr/bin/env bash
echo "build-windows-package $*" >>"$FAKE_GH_DIR/calls.log"
[ "$3" = --jq ] && [ -f "$4" ] || { echo "build-windows-package: give --jq FILE" >&2; exit 1; }
mkdir -p "$2"
[ ! -e "$2/agent-kit-$1-windows.zip" ] || { echo "exists already" >&2; exit 1; }
# not the same bytes twice, like the real one
n=$(($(cat "$FAKE_GH_DIR/builds" 2>/dev/null || echo 0) + 1)); echo "$n" >"$FAKE_GH_DIR/builds"
echo "zip $1 build $n" >"$2/agent-kit-$1-windows.zip"
STUB
  chmod +x "$1/bin/release-gate" "$1/packaging/build-windows-package"
}

write_formula() {   # write_formula REPO REVISION: a formula that names this commit, with a version and no tag
  mkdir -p "$1/Formula"
  printf 'class AgentKit < Formula\n  url "https://github.com/AI-Crew-team/agent-kit.git",\n      revision: "%s"\n  version "%s"\nend\n' \
    "$2" "${PREVIOUS#v}" >"$1/Formula/agent-kit.rb"
}

release_template() {
  local t="$work/template" r name
  r="$t/repo"
  mkdir -p "$t/gh/artifact" "$t/home"
  "$REAL_GIT" init -q --bare -b main "$t/origin.git"
  "$REAL_GIT" clone -q "$t/origin.git" "$r" 2>/dev/null
  "$REAL_GIT" -C "$r" symbolic-ref HEAD refs/heads/main
  "$REAL_GIT" -C "$r" config commit.gpgsign false
  "$REAL_GIT" -C "$r" config tag.gpgsign false
  mkdir -p "$r/bin" "$r/packaging" "$r/kit/bin" "$r/.github" "$r/homebrew"
  cp -R "$src/homebrew/." "$r/homebrew/"
  cp -R "$src/bin/." "$r/bin/"
  cp -R "$src/packaging/." "$r/packaging/"
  cp -R "$src/kit/bin/." "$r/kit/bin/"
  cp -R "$src/.github/." "$r/.github/"
  sed "s|https://github.com/jqlang/jq/releases/download/[^']*|$JQ_BASE|" "$src/install.ps1" >"$r/install.ps1"
  write_fixture_stubs "$r"
  printf '# Changelog\n\n## %s\n\n- Old.\n' "$PREVIOUS" >"$r/CHANGELOG.md"
  "$REAL_GIT" -C "$r" add -A; "$REAL_GIT" -C "$r" commit -qm "chore: the last release"
  "$REAL_GIT" -C "$r" tag "$OLDER"; "$REAL_GIT" -C "$r" tag -a -m "$PREVIOUS" "$PREVIOUS"
  changelog "$r" "## $VERSION" "" "- $NOTE_LINE"
  write_formula "$r" "$("$REAL_GIT" -C "$r" rev-parse HEAD)"
  "$REAL_GIT" -C "$r" add -A
  "$REAL_GIT" -C "$r" commit -qm "chore: prepare $VERSION"
  "$REAL_GIT" -C "$r" push -q origin main "$OLDER" "$PREVIOUS"
  for name in $DEBS_AND_RPMS; do echo "package $name" >"$t/gh/artifact/$name"; done
  write_stubs "$work/stubs"
  write_node_modules "$work/node_modules"
  jq -n --arg previous "$PREVIOUS" --arg older "$OLDER" --argjson next_run "$NEXT_RUN_ID" \
    --argjson next_asset "$NEXT_ASSET_ID" --argjson next_release "$NEXT_RELEASE_ID" \
    --argjson previous_id "$PREVIOUS_RELEASE_ID" --argjson older_id "$OLDER_RELEASE_ID" '
    def page($tag; $latest; $id): {tag: $tag, draft: false, latest: $latest, title: $tag, notes: "", assets: [], id: $id};
    def ok($jobs): {seq: [["queued", ""], ["in_progress", ""], ["completed", "success"]],
      jobs: ($jobs | map({name: ., conclusion: "success"}))};
    {signed_out: false, admin: true, variable: "on", origin: "", runs: [], hide_new: 0, fail: [], hooks: [], drop: [],
     corrupt: [], kill_after: 0, gh_calls: 0, unseen: 0, next_run: $next_run, next_asset: $next_asset, next_release: $next_release,
     releases: [page($previous; true; $previous_id), page($older; false; $older_id)],
     dispatch: {"linux.yml": ok(["build", "suites"]), "macos.yml": ok(["suites macos 1"]), "windows.yml": ok(["kit"]), "published.yml": ok(["install"])}}
  ' >"$t/gh/state.json"
}

changelog() {   # changelog REPO LINE...: these lines above the older section
  local r="$1"; shift
  { printf '# Changelog\n\n'; printf '%s\n' "$@"; printf '\n## %s\n\n- Old.\n' "$PREVIOUS"; } >"$r/CHANGELOG.md"
}

new_case() {   # new_case NAME: a fresh copy of the template; sets case_dir, repo, origin, gh_dir
  case_dir="$work/case-$1"
  cp -R "$work/template" "$case_dir"
  repo="$case_dir/repo"; origin="$case_dir/origin.git"; gh_dir="$case_dir/gh"
  "$REAL_GIT" -C "$repo" remote set-url origin "$origin"
  : >"$gh_dir/calls.log"; : >"$gh_dir/violations.log"
  state '.origin = $v' --arg v "$origin"
}

g() { "$REAL_GIT" -C "$repo" "$@"; }
state() {   # state FILTER [JQ-ARGS...]: change the stand-in gh's state
  local filter="$1"; shift
  jq "$@" "$filter" "$gh_dir/state.json" >"$gh_dir/state.new" && mv "$gh_dir/state.new" "$gh_dir/state.json"
}
state_get() { jq -r "$1" "$gh_dir/state.json"; }
commit_main() {   # commit_main MESSAGE [push]: a commit in the fixture repo, with every change
  g add -A; g commit -q --allow-empty -m "$1"
  if [ "${2:-}" = push ]; then g push -q origin HEAD:main; fi
}
# shellcheck disable=SC2120
release() {   # release ARGS...: runs bin/release in the case; sets out and rc; then checks what must never happen
  mkdir -p "$case_dir/tmp"
  out="$(cd "$repo" && unset AGENT_KIT_TEST_NODE_MODULES &&
    { [ -z "$NODE_MODULES" ] || export AGENT_KIT_TEST_NODE_MODULES="$NODE_MODULES"; } && env HOME="$case_dir/home" TMPDIR="$case_dir/tmp" PATH="$work/stubs:$PATH" FAKE_GH_DIR="$gh_dir" \
    AGENT_KIT_RELEASE_POLL="$POLL_SECONDS" perl "$BOUNDED" "$RUN_BOUND_SECONDS" bin/release "$@" 2>&1)"
  rc=$?
  never "release $*"
}
never() {   # never LABEL: no push, no merge, no delete, no unknown gh call
  local bad
  bad="$(cat "$gh_dir/violations.log")"
  [ -z "$bad" ] || { fail "$1: $bad"; : >"$gh_dir/violations.log"; }
  bad="$(grep -E '^git ((-C|-c) [^ ]+ |--[^ ]+ )*(push|send-pack)( |$)' "$gh_dir/calls.log")"
  [ -z "$bad" ] || fail "$1: bin/release pushed: $bad"
}
calls() { grep -cE -- "$1" "$gh_dir/calls.log"; }                       # calls REGEX: how many logged lines match
line_of() { grep -nE -- "$1" "$gh_dir/calls.log" | head -n 1 | cut -d: -f1; }
last_line_of() { grep -nE -- "$1" "$gh_dir/calls.log" | tail -n 1 | cut -d: -f1; }
before() {   # before LABEL REGEX-A REGEX-B: the first A comes before the first B
  local a b
  a="$(line_of "$2")"; b="$(line_of "$3")"
  [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ] || fail "$1: /$2/ (line ${a:-none}) is not before /$3/ (line ${b:-none})"
}
origin_refs() { "$REAL_GIT" --git-dir "$origin" for-each-ref; }
local_tag() { g rev-parse --verify -q "refs/tags/$1^{commit}" 2>/dev/null; }
tag_object() { g rev-parse --verify -q "refs/tags/$1" 2>/dev/null; }
# after_line A B: line number A is there and comes after line number B
after_line() { [ -n "$1" ] && [ -n "$2" ] && [ "$1" -gt "$2" ]; }
worktrees() { g worktree list | wc -l | tr -d ' '; }
file_sha() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a "$SHA_BITS" "$1"; fi | cut -d' ' -f1; }
release_template
