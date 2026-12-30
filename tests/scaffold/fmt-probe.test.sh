#!/usr/bin/env bash
# kit/skills/scaffold/scripts/fmt-probe.sh. It copies fixtures/sample.vue to a temp file, runs `$AGENT_KIT_OXFMT FILE`
# (default command `oxfmt`; formats in place, one path) and compares the result with fixtures/sample.expected.vue.
#   equal: prints `oxfmt`, exit 0.   not equal, command missing or exit non-zero: prints one line `prettier: <reason>`
#   (the reason holds `differs`, `not found` or `exit <N>`), exit 1. It writes nothing outside a temp folder.
# The formatter here is always a stub made in a mktemp folder: no network, no real oxfmt.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_PRETTIER=1 STUB_EXIT=3
sd="$src/kit/skills/scaffold/scripts"
probe="$sd/fmt-probe.sh"
sample="$sd/fixtures/sample.vue"
expected="$sd/fixtures/sample.expected.vue"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"

# the fixtures prove something only when they are real and different
for f in "$sample" "$expected"; do
  if [ ! -s "$f" ]; then echo "  ${f#"$src"/} is missing or empty"; fails=$((fails+1)); continue; fi
  for tag in '<template>' '<script' '<style'; do
    grep -qF -- "$tag" "$f" || { echo "  ${f#"$src"/} lacks $tag"; fails=$((fails+1)); }
  done
done
if [ -s "$sample" ] && [ -s "$expected" ]; then
  ! cmp -s "$sample" "$expected" || { echo "  sample.vue equals sample.expected.vue: the probe would prove nothing"; fails=$((fails+1)); }
fi

if [ ! -f "$probe" ]; then echo "  fmt-probe.sh: ${probe#"$src"/} does not exist"; exit 1; fi

mkdir -p "$tmp/stubs"
# every stand-in is there: it answers its version call, and does what its case says with a file
answers='[ "$1" != --version ] || exit 0'
printf '#!/bin/sh\n%s\ncp "%s" "$1"\n' "$answers" "$expected" >"$tmp/stubs/good"
printf '#!/bin/sh\n%s\nprintf "\\n<!-- extra -->\\n" >>"$1"\n' "$answers" >"$tmp/stubs/differs"
printf '#!/bin/sh\n%s\nexit %s\n' "$answers" "$STUB_EXIT" >"$tmp/stubs/fails"
chmod +x "$tmp/stubs/good" "$tmp/stubs/differs" "$tmp/stubs/fails"

before="$(find "$sd" -type f | LC_ALL=C sort | xargs shasum | shasum)"
run() { out="$(AGENT_KIT_OXFMT="$1" bash "$probe" 2>&1)"; rc=$?; }

run "$tmp/stubs/good"
check "a formatter that gives the expected file" 0 "$rc"
[ "$out" = oxfmt ] || { echo "  good formatter: expected the line 'oxfmt', got '$out'"; fails=$((fails+1)); }

run "$tmp/stubs/differs"
check "a formatter whose output differs" "$EXIT_PRETTIER" "$rc"
grep -Eq '^prettier: .*differs' <<<"$out" || { echo "  differing formatter: expected 'prettier: ...differs', got '$out'"; fails=$((fails+1)); }
[ "$(grep -c . <<<"$out")" = 1 ] || { echo "  differing formatter: expected one line, got '$out'"; fails=$((fails+1)); }

run "$tmp/stubs/does-not-exist"
check "a formatter that is missing" "$EXIT_PRETTIER" "$rc"
grep -Eq '^prettier: .*not found' <<<"$out" || { echo "  missing formatter: expected 'prettier: ...not found', got '$out'"; fails=$((fails+1)); }

run "$tmp/stubs/fails"
check "a formatter that exits $STUB_EXIT" "$EXIT_PRETTIER" "$rc"
grep -Eq "^prettier: .*exit $STUB_EXIT" <<<"$out" || { echo "  failing formatter: expected 'prettier: ...exit $STUB_EXIT', got '$out'"; fails=$((fails+1)); }

# default command: with no AGENT_KIT_OXFMT and no oxfmt on PATH, the probe falls back
out="$(env -u AGENT_KIT_OXFMT PATH="$tmp/stubs-empty:/usr/bin:/bin" bash "$probe" 2>&1)"; rc=$?
if ! PATH="$tmp/stubs-empty:/usr/bin:/bin" command -v oxfmt >/dev/null 2>&1; then
  check "default command oxfmt not on PATH" "$EXIT_PRETTIER" "$rc"
  grep -Eq '^prettier: .*not found' <<<"$out" || { echo "  default command missing: expected 'prettier: ...not found', got '$out'"; fails=$((fails+1)); }
fi

# no oxfmt on PATH but a project dev dependency: the probe runs `pnpm exec oxfmt` in the target folder and prints oxfmt
mkdir -p "$tmp/pbin" "$tmp/proj"
printf '#!/bin/sh\nif [ "$1 $2" = "exec oxfmt" ]; then shift; shift; exec "%s" "$@"; fi\nexit %s\n' "$tmp/stubs/good" "$STUB_EXIT" >"$tmp/pbin/pnpm"
chmod +x "$tmp/pbin/pnpm"
PNPM_PATH="$tmp/pbin:/usr/bin:/bin"
if ! PATH="$PNPM_PATH" command -v oxfmt >/dev/null 2>&1; then
  out="$(cd "$tmp/proj" && env -u AGENT_KIT_OXFMT PATH="$PNPM_PATH" bash "$probe" 2>&1)"; rc=$?
  check "oxfmt as a project dev dependency (pnpm exec)" 0 "$rc"
  [ "$out" = oxfmt ] || { echo "  pnpm exec oxfmt: expected the line 'oxfmt', got '$out'"; fails=$((fails+1)); }
  # a pnpm that cannot run oxfmt still ends in the prettier fallback
  printf '#!/bin/sh\nexit %s\n' "$STUB_EXIT" >"$tmp/pbin/pnpm"
  out="$(cd "$tmp/proj" && env -u AGENT_KIT_OXFMT PATH="$PNPM_PATH" bash "$probe" 2>&1)"; rc=$?
  check "pnpm that cannot run oxfmt falls back" "$EXIT_PRETTIER" "$rc"
  grep -Eq '^prettier: ' <<<"$out" || { echo "  failing pnpm: expected a 'prettier: ...' line, got '$out'"; fails=$((fails+1)); }
fi

# a version manager's shim of oxfmt, with no version set, is no oxfmt
mkdir -p "$tmp/shim"
printf '#!/bin/sh\necho "No version is set for shim: oxfmt" >&2\nexit 1\n' >"$tmp/shim/oxfmt"
chmod +x "$tmp/shim/oxfmt"
out="$(cd "$tmp/proj" && env -u AGENT_KIT_OXFMT PATH="$tmp/shim:/usr/bin:/bin" bash "$probe" 2>&1)"; rc=$?
check "an oxfmt shim" "$EXIT_PRETTIER" "$rc"
grep -Eq '^prettier: .*not found' <<<"$out" || { echo "  oxfmt shim: expected 'prettier: ...not found', got '$out'"; fails=$((fails+1)); }
printf '#!/bin/sh\nif [ "$1 $2" = "exec oxfmt" ]; then shift; shift; [ "$1" != --version ] || exit 0; exec "%s" "$@"; fi\nexit %s\n' "$tmp/stubs/good" "$STUB_EXIT" >"$tmp/pbin/pnpm"
out="$(cd "$tmp/proj" && env -u AGENT_KIT_OXFMT PATH="$tmp/shim:$PNPM_PATH" bash "$probe" 2>&1)"; rc=$?
check "an oxfmt shim beside the project's own oxfmt" 0 "$rc"
[ "$out" = oxfmt ] || { echo "  oxfmt shim and pnpm: expected the line 'oxfmt', got '$out'"; fails=$((fails+1)); }

# the fixtures stay as they were: the probe formats a copy
after="$(find "$sd" -type f | LC_ALL=C sort | xargs shasum | shasum)"
[ "$before" = "$after" ] || { echo "  the probe changed a file in the skill's scripts folder"; fails=$((fails+1)); }

[ "$fails" -eq 0 ] || exit 1
exit 0
