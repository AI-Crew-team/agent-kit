#!/usr/bin/env bash
# kit/bin/landing/landing-message: the landing commit's title ends with the task id (`(#123)` for digits, `(ENG-42)` otherwise; a slice
# `P.N` carries its parent P). Also: hotfix is no branch type any more, and the docs say how a landing title ends.
# A project's own driver stands in for the code host. Every name is made up.
# reads: kit
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_REFUSED=1
readonly ID_DIGITS=123
readonly ID_KEY=ENG-42
readonly ID_SLICE_DIGITS=12.1
readonly ID_SLICE_KEY=ENG-42.2
readonly PARENT_DIGITS=12
readonly OTHER_ID=77
readonly CR_PLAIN=1
readonly CR_SUFFIXED=2
readonly TITLE_PLAIN="feat(auth): add passkey sign-in"
readonly TITLE_KEY_PLAIN="fix(api): reject empty names"
readonly BODY=$'## Why\n\nPeople need it.\n\n## What changes\n\n- It exists.'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
lm="$src/kit/bin/landing/landing-message"
repo="$tmp/repo"; mkdir -p "$repo/crs"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
cat >"$repo/driver.sh" <<'DRV'
#!/bin/sh
[ "$1" = snapshot ] && [ -f "crs/$2.json" ] && { cat "crs/$2.json"; exit 0; }
echo "no such change request" >&2; exit 2
DRV
printf '{"code_host": {"driver": "sh driver.sh"}}\n' >"$repo/agent-kit.json"
git -C "$repo" add -A; git -C "$repo" commit -q -m base
cr() { jq -nc --arg t "$2" --arg b "$BODY" '{title: $t, body: $b, head: "x", base: "main"}' >"$repo/crs/$1.json"; }
run() { ( cd "$repo" && "$lm" "$@" 2>&1 ); }
subject() { head -n 1 <<<"$1"; }
cr "$CR_PLAIN" "$TITLE_PLAIN" "$BODY"

# The suffix, for a change request and for --file.
out="$(run "$CR_PLAIN" --item "$ID_DIGITS")"; rc=$?; check "digit id: exit" 0 "$rc"
check "digit id: the title ends with (#id)" "$TITLE_PLAIN (#$ID_DIGITS)" "$(subject "$out")"
contains "digit id: the trailer is as before" "Refs: #$ID_DIGITS" "$out"
cr "$CR_PLAIN" "$TITLE_KEY_PLAIN" "$BODY"
out="$(run "$CR_PLAIN" --item "$ID_KEY")"; rc=$?; check "non-digit id: exit" 0 "$rc"
check "non-digit id: the title ends with (id), no #" "$TITLE_KEY_PLAIN ($ID_KEY)" "$(subject "$out")"
contains "non-digit id: the trailer is as before" "Refs: $ID_KEY" "$out"
cr "$CR_PLAIN" "$TITLE_PLAIN" "$BODY"
out="$(run "$CR_PLAIN" --item "$ID_SLICE_DIGITS")"; rc=$?; check "slice of a digit parent: exit" 0 "$rc"
check "slice of a digit parent: the suffix carries the parent" "$TITLE_PLAIN (#$PARENT_DIGITS)" "$(subject "$out")"
contains "slice of a digit parent: the slice id stays in the trailer" "Refs: $ID_SLICE_DIGITS" "$out"
out="$(run "$CR_PLAIN" --item "$ID_SLICE_KEY")"; rc=$?; check "slice of a non-digit parent: exit" 0 "$rc"
check "slice of a non-digit parent: the suffix carries the parent" "$TITLE_PLAIN ($ID_KEY)" "$(subject "$out")"
contains "slice of a non-digit parent: the slice id stays in the trailer" "Refs: $ID_SLICE_KEY" "$out"
printf '%s\n\n%s\n' "$TITLE_PLAIN" "$BODY" >"$tmp/cr.txt"
out="$(run --file "$tmp/cr.txt" --item "$ID_DIGITS")"; rc=$?; check "--file: exit" 0 "$rc"
check "--file: the title ends with (#id)" "$TITLE_PLAIN (#$ID_DIGITS)" "$(subject "$out")"
out="$(run --file "$tmp/cr.txt" --item "$ID_KEY")"
check "--file: non-digit id" "$TITLE_PLAIN ($ID_KEY)" "$(subject "$out")"

# No second suffix, and --body-only has no title.
cr "$CR_SUFFIXED" "$TITLE_PLAIN (#$ID_DIGITS)" "$BODY"
out="$(run "$CR_SUFFIXED" --item "$ID_DIGITS")"; rc=$?; check "suffixed title: exit" 0 "$rc"
check "suffixed title: no second suffix" "$TITLE_PLAIN (#$ID_DIGITS)" "$(subject "$out")"
cr "$CR_SUFFIXED" "$TITLE_KEY_PLAIN ($ID_KEY)" "$BODY"
out="$(run "$CR_SUFFIXED" --item "$ID_KEY")"
check "suffixed title, non-digit id: no second suffix" "$TITLE_KEY_PLAIN ($ID_KEY)" "$(subject "$out")"
cr "$CR_SUFFIXED" "$TITLE_PLAIN (#$ID_DIGITS)" "$BODY"
out="$(run "$CR_SUFFIXED" --item "$OTHER_ID")"
check "a suffix naming another id is not taken for this one's" "$TITLE_PLAIN (#$ID_DIGITS) (#$OTHER_ID)" "$(subject "$out")"
out="$(run "$CR_PLAIN" --item "$ID_DIGITS" --body-only)"; rc=$?; check "--body-only: exit" 0 "$rc"
lacks "--body-only prints no title or suffix" "(#$ID_DIGITS)" "$out"
contains "--body-only keeps the trailer" "Refs: #$ID_DIGITS" "$out"

# --check: the subject must end with the suffix for the item (or its parent).
chk() { git -C "$repo" commit -q --allow-empty -m "$1" -m "$2"; git -C "$repo" tag "$3"; }
chk "$TITLE_PLAIN (#$ID_DIGITS)" $'What was done.\n\nRefs: #'"$ID_DIGITS" ok-digits
chk "$TITLE_PLAIN" $'What was done.\n\nRefs: #'"$ID_DIGITS" no-suffix
chk "$TITLE_PLAIN (#$OTHER_ID)" $'What was done.\n\nRefs: #'"$ID_DIGITS" other-suffix
chk "$TITLE_KEY_PLAIN ($ID_KEY)" $'What was done.\n\nRefs: '"$ID_KEY" ok-key
chk "$TITLE_KEY_PLAIN (#$ID_KEY)" $'What was done.\n\nRefs: '"$ID_KEY" hash-on-key
chk "$TITLE_PLAIN (#$PARENT_DIGITS)" $'What was done.\n\nRefs: '"$ID_SLICE_DIGITS" ok-slice
chk "$TITLE_PLAIN (#$ID_SLICE_DIGITS)" $'What was done.\n\nRefs: '"$ID_SLICE_DIGITS" slice-own-id
out="$(run --check ok-digits --item "$ID_DIGITS")"; rc=$?; check "--check: a subject with the suffix" 0 "$rc"
out="$(run --check no-suffix --item "$ID_DIGITS")"; rc=$?; check "--check: a subject without the suffix" "$EXIT_REFUSED" "$rc"
check "--check: one line" 1 "$(grep -c . <<<"$out" | tr -d ' ')"
contains "--check: the line names the title" "title" "$out"; contains "--check: the line names the expected suffix" "(#$ID_DIGITS)" "$out"
out="$(run --check other-suffix --item "$ID_DIGITS")"; rc=$?; check "--check: a suffix that names another id" "$EXIT_REFUSED" "$rc"
contains "--check: that line names the expected suffix" "(#$ID_DIGITS)" "$out"
out="$(run --check ok-key --item "$ID_KEY")"; rc=$?; check "--check: non-digit id with the suffix" 0 "$rc"
out="$(run --check hash-on-key --item "$ID_KEY")"; rc=$?; check "--check: a # before a non-digit id" "$EXIT_REFUSED" "$rc"
out="$(run --check ok-slice --item "$ID_SLICE_DIGITS")"; rc=$?; check "--check: a slice with its parent's suffix" 0 "$rc"
out="$(run --check slice-own-id --item "$ID_SLICE_DIGITS")"; rc=$?; check "--check: a slice with its own id as suffix" "$EXIT_REFUSED" "$rc"
# What the tool composes passes its own check.
for pair in "$ID_DIGITS" "$ID_KEY" "$ID_SLICE_DIGITS" "$ID_SLICE_KEY"; do
  run "$CR_PLAIN" --item "$pair" >"$tmp/composed.txt"
  git -C "$repo" commit -q --allow-empty -F "$tmp/composed.txt"
  run --check HEAD --item "$pair" >/dev/null; check "the composed message for $pair passes --check" 0 $?
done

# hotfix is not a branch type.
bash "$src/kit/templates/project/check-branch.sh" hotfix/7-checkout-crash >/dev/null 2>&1; rc=$?
[ "$rc" -ne 0 ] || { echo "  check-branch accepts hotfix/7-checkout-crash"; fails=$((fails+1)); }
hits="$(git -C "$src" grep -l -i hotfix -- kit | grep -v -x 'kit/docs/vetting-log.md')"
[ -z "$hits" ] || { echo "  hotfix is still named in: $(tr '\n' ' ' <<<"$hits")"; fails=$((fails+1)); }
agents_line="$(grep -F 'Branch names:' "$src/kit/templates/project/AGENTS.md")"
lacks "the project AGENTS.md branch-name line" hotfix "$agents_line"
for doc in kit/docs/stages.md kit/skills/release/SKILL.md; do
  grep -i 'urgent' "$src/$doc" | grep -F 'fix/' | grep -qF 'develop' || { echo "  $doc: no line says an urgent fix is a fix/ branch through develop"; fails=$((fails+1)); }
done

# The rule doc describes the suffix.
landing="$(awk '/^#+ .*Landing/ {on=1; next} /^#+ / {on=0} on' "$src/kit/docs/change-requests.md")"
contains "change-requests.md Landing: the digit example" "(#$ID_DIGITS)" "$landing"
contains "change-requests.md Landing: the non-digit example" "($ID_KEY)" "$landing"
contains "change-requests.md Landing: the slice's parent" "parent" "$landing"

# The Title section says the title ends with the id in brackets, and where the kit composes it.
title="$(awk '/^#+ Title/ {on=1; next} /^#+ / {on=0} on' "$src/kit/docs/change-requests.md")"
contains "change-requests.md Title: the digit example" "(#$ID_DIGITS)" "$title"
contains "change-requests.md Title: the non-digit example" "($ID_KEY)" "$title"
contains "change-requests.md Title: names landing-message" "landing-message" "$title"
lacks "change-requests.md Title: no longer says the title has no id" "no id" "$title"

[ "$fails" = 0 ] && echo "landing-title: all tests pass"
exit "$fails"
