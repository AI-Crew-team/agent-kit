#!/usr/bin/env bash
# .github/workflows/published.yml, which tests what a release published, and the contract of tests/linux/published.sh
# VERSION FROM that its containers run. The workflow is read as text (no YAML library here); the script is run only with
# calls it must refuse, with stand-ins for every package manager.
source "$(dirname "$0")/../lib/lib.sh"
readonly WORKFLOW="$src/.github/workflows/published.yml"
readonly LINUX_WORKFLOW="$src/.github/workflows/linux.yml"
readonly SCRIPT="$src/tests/linux/published.sh"
readonly INSTALL_LINE='curl -fsSL https://raw.githubusercontent.com/AI-Crew-team/agent-kit/main/install.sh | bash'
readonly IMAGE_COUNT=13
# the width of the "- " before a step's first key
readonly YAML_DASH_WIDTH=2
readonly GOOD_VERSION=v0.1.0
readonly GOOD_FROM=repository
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
fail() { echo "  $*"; fails=$((fails + 1)); }
has() { grep -qE -- "$2" "$3" 2>/dev/null || fail "$1: $(basename "$3") lacks /$2/"; }

[ -f "$WORKFLOW" ] || fail "no .github/workflows/published.yml"
[ -f "$SCRIPT" ] || fail "no tests/linux/published.sh"

# the workflow
has "run by hand" '^[[:space:]]+workflow_dispatch:' "$WORKFLOW"
has "input version" '^[[:space:]]+version:' "$WORKFLOW"
has "input from" '^[[:space:]]+from:' "$WORKFLOW"
grep -qxF 'run-name: published ${{ inputs.version }} ${{ inputs.from }}' "$WORKFLOW" 2>/dev/null \
  || fail "run-name is not 'published VERSION FROM', which bin/release looks for"
has "a push to a published branch" "'\*\*published\*\*'" "$WORKFLOW"
has "read only" '^[[:space:]]+contents: read' "$WORKFLOW"
! grep -qE ':[[:space:]]*write([[:space:]]|$)|write-all' "$WORKFLOW" 2>/dev/null || fail "the workflow asks for a write permission"
has "the x86_64 runner" 'ubuntu-24\.04([^-]|$)' "$WORKFLOW"
has "the aarch64 runner" 'ubuntu-24\.04-arm' "$WORKFLOW"
has "the containers run the script" 'tests/linux/published\.sh' "$WORKFLOW"
grep -qF -- "$INSTALL_LINE" "$WORKFLOW" 2>/dev/null || fail "no job runs the README's install script line"
grep -qF -- "$INSTALL_LINE" "$src/README.md" || fail "README.md no longer has the install script line this suite pins"
has "the Windows zip is downloaded" 'windows\.zip' "$WORKFLOW"
has "and its checksum checked" 'sha256' "$WORKFLOW"
has "only for from=release" "inputs\.from.*release|FROM.*release" "$WORKFLOW"

# Homebrew: a job on a Mac runs the README's two brew lines and checks the version of the kit they set up
readonly BREW_SCRIPT="$src/packaging/homebrew-install.sh"
readonly BREW_LINES_RE='^brew (tap|install) '
readonly BREW_LINE_COUNT=2
job() { awk -v name="  $1:" '$0 == name {on=1; print; next} on && /^  [^ #]/ {exit} on' "$WORKFLOW" 2>/dev/null; }
job homebrew >"$tmp/homebrew.yml"
[ -s "$tmp/homebrew.yml" ] || fail "published.yml has no homebrew job"
has "homebrew: on a Mac" '^[[:space:]]+runs-on: macos-latest$' "$tmp/homebrew.yml"
has "homebrew: only with from=release or on a push" \
  "^[[:space:]]+if: .*inputs\.from == 'release' \|\| github\.event_name == 'push'" "$tmp/homebrew.yml"
has "homebrew: the version through env" '^[[:space:]]+VERSION: \$\{\{ needs\.plan\.outputs\.version \}\}$' "$tmp/homebrew.yml"
has "homebrew: after plan" '^[[:space:]]+needs: .*plan' "$tmp/homebrew.yml"
has "homebrew: runs the brew lines" 'packaging/homebrew-install\.sh' "$tmp/homebrew.yml"
[ "$(grep -c '\${{ *needs\.' "$tmp/homebrew.yml")" -eq "$(grep -cE '^[[:space:]]+[A-Z_]+: \$\{\{ *needs\.' "$tmp/homebrew.yml")" ] \
  || fail "homebrew: an output goes into a step without env"
# the check of the version may be in the job itself or in a script of the repository that it runs
cp "$tmp/homebrew.yml" "$tmp/homebrew.all"
for file in $(grep -oE '(tests|packaging)/[A-Za-z0-9_./-]+\.sh' "$tmp/homebrew.yml" | sort -u); do
  cat "$src/$file" >>"$tmp/homebrew.all" 2>/dev/null || fail "homebrew: runs $file, which is not there"
done
has "homebrew: sets the kit up" 'agent-kit setup' "$tmp/homebrew.all"
has "homebrew: reads the manifest" 'manifest\.json' "$tmp/homebrew.all"
has "homebrew: compares the version" '\$\{?(VERSION|version)' "$tmp/homebrew.all"

bash -n "$BREW_SCRIPT" 2>/dev/null || fail "no packaging/homebrew-install.sh that bash can read"
brew_lines="$(grep -E '^brew ' "$BREW_SCRIPT" 2>/dev/null)"
[ "$(grep -c . <<<"$brew_lines")" -eq "$BREW_LINE_COUNT" ] || fail "homebrew-install.sh does not hold $BREW_LINE_COUNT brew lines"
for doc in README.md docs/guide.md; do
  [ "$(grep -E "$BREW_LINES_RE" "$src/$doc")" = "$brew_lines" ] || fail "the brew lines of $doc and homebrew-install.sh differ"
done

# the images are those of linux.yml's install job
images() {   # images FILE: the entries of the first `image: [...]` list, which may go over lines, one per line
  awk '/^[[:space:]]*image: *\[/ {on=1} on {print} on && /\]/ {exit}' "$1" 2>/dev/null | grep -oE "'[^']+'" | tr -d "'" | LC_ALL=C sort
}
want="$(awk '/^  install:/ {on=1} on' "$LINUX_WORKFLOW" >"$tmp/install.yml"; images "$tmp/install.yml")"
[ "$(grep -c . <<<"$want")" -eq "$IMAGE_COUNT" ] || fail "linux.yml's install job no longer lists $IMAGE_COUNT images"
[ "$(images "$WORKFLOW")" = "$want" ] || fail "published.yml's images differ from linux.yml's install job"

# inputs reach the shell through env only: no ${{ inputs... }} inside a run: block
inline="$(awk -v dash="$YAML_DASH_WIDTH" '
  function depth(line) { match(line, /^ */); return RLENGTH }
  block && $0 !~ /^ *$/ && depth($0) <= base { block = 0 }
  /^[ -]*run:/ { base = depth($0); if ($0 ~ /^ *- /) base += dash; block = 1 }
  block && /\$\{\{[^}]*(inputs|github\.event)\./ { print NR ": " $0 }
' "$WORKFLOW" 2>/dev/null)"
[ -z "$inline" ] || fail "an input goes into a shell command: $inline"

# the script: POSIX sh, since alpine has no bash at the start
[ "$(head -n 1 "$SCRIPT" 2>/dev/null)" = '#!/bin/sh' ] || fail "published.sh does not start with #!/bin/sh"
sh -n "$SCRIPT" 2>/dev/null || fail "published.sh does not parse as sh"
has "runs the README lines as written" 'packaging/linux/install-commands' "$SCRIPT"
has "sets the kit up" 'agent-kit setup' "$SCRIPT"
has "with a stand-in claude" 'claude' "$SCRIPT"
has "reads the manifest" 'manifest\.json' "$SCRIPT"
! grep -qE '0\.0\.[0-9]' "$SCRIPT" 2>/dev/null || fail "published.sh still names a version of its own"

mkdir -p "$tmp/bin"
for name in apt-get apk dnf zypper wget curl rpm agent-kit; do
  printf '#!/bin/sh\necho "%s $*" >>"%s/calls"\nexit 1\n' "$name" "$tmp" >"$tmp/bin/$name"
done
chmod +x "$tmp/bin"/*
refused() {   # refused LABEL ARGS...: a non-zero exit before any package or network call
  local label="$1"; shift
  : >"$tmp/calls"
  [ -f "$SCRIPT" ] || { fail "$label: no script to run"; return; }
  ! PATH="$tmp/bin:$PATH" sh "$SCRIPT" "$@" >/dev/null 2>&1 || fail "$label: accepted"
  [ ! -s "$tmp/calls" ] || fail "$label: ran $(head -n 1 "$tmp/calls") before it refused"
}
refused "no arguments"
refused "no from" "$GOOD_VERSION"
refused "a version without v" "${GOOD_VERSION#v}" "$GOOD_FROM"
refused "a short version" v1 "$GOOD_FROM"
refused "shell text in the version" "$GOOD_VERSION;id" "$GOOD_FROM"
refused "an unknown from" "$GOOD_VERSION" elsewhere

exit "$fails"
