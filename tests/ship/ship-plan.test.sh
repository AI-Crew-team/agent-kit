#!/usr/bin/env bash
# kit/bin/gates/ship-plan: the check of a ship plan file before a session two starts from it. Fixtures are throwaway repositories
# with a bare origin; every name is made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_FAULT=1
readonly EXIT_USAGE=2
readonly BEHIND_COMMITS=2
readonly ITEM=42
readonly TWO_FAULTS=2
readonly SHORT_SHA=7
tool="$src/kit/bin/gates/ship-plan"
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid \
  GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid

[ -f "$tool" ] || { echo "  kit/bin/gates/ship-plan does not exist"; fails=$((fails+1)); }
eq() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
has_line() { grep -qxF -- "$2" <<<"$3" || { echo "  $1: no line '$2' in: $3"; fails=$((fails+1)); }; }

origin="$tmp/origin.git"; repo="$tmp/my repo"
git init -q --bare -b main "$origin"
git init -q -b main "$repo"
git -C "$repo" remote add origin "$origin"
git -C "$repo" commit -q --allow-empty -m one
git -C "$repo" push -q origin main
git -C "$repo" remote set-head origin main
base="$(git -C "$repo" rev-parse HEAD)"

# plan FILE [ITEM-LINE] [BASE]: writes a good plan.
plan() {
  local file="$1" item="${2-Item: $ITEM}" at="${3:-$base}"
  mkdir -p "$(dirname "$file")"
  {
    echo '# Show the time of a take'
    echo
    [ -z "$item" ] || echo "$item"
    echo "Base: $at"
    echo
    printf '## Summary\n\nTakes show when they were made.\n\n'
    printf '## Spec\n\nThe list shows the time next to each take.\n\n'
    printf '## Acceptance criteria\n\n- A take made today shows its time.\n  Proof: look | open the takes list | "Today, HH:MM"\n- A future date is refused.\nProof: test | POST a take dated tomorrow | refused, nothing stored\n\n'
    printf '## Out of scope\n\nTime zones of other users.\n\n'
    printf '## Affected surfaces\n\nThe takes list.\n\n'
    printf '## Unresolved\n\nnone\n'
  } >"$file"
}
# run DIR ARGS...: ship-plan run in DIR; sets out (stdout), err and rc.
run() {
  local dir="$1"; shift
  out="$(cd "$dir" && bash "$tool" "$@" 2>"$tmp/err")"; rc=$?
  err="$(cat "$tmp/err")"
}

good="$repo/private/ship/takes.md"
plan "$good"
run "$repo" private/ship/takes.md
check "good plan" 0 "$rc"
has_line "good plan: path" "plan: $good" "$out"
has_line "good plan: item" "item: $ITEM" "$out"
has_line "good plan: base" "base: $base" "$out"
has_line "good plan: behind" "behind: 0" "$out"

# No Item line: no item line in the answer.
plan "$tmp/noitem.md" ""
run "$repo" "$tmp/noitem.md"; check "no item line" 0 "$rc"
grep -q '^item:' <<<"$out" && { echo "  no item line: an item was printed: $out"; fails=$((fails+1)); }

# Spaces in the path, absolute and relative.
spaced="$repo/private/ship/a plan with spaces.md"
plan "$spaced"
run "$repo" "$spaced"; check "spaces, absolute" 0 "$rc"; has_line "spaces: path" "plan: $spaced" "$out"
run "$repo/private" "ship/a plan with spaces.md"; check "spaces, relative to the cwd" 0 "$rc"; has_line "spaces relative: path" "plan: $spaced" "$out"

# A path relative to the main worktree, from a linked worktree that does not hold the plan.
git -C "$repo" worktree add -q -b other "$tmp/linked wt" main
run "$tmp/linked wt" private/ship/takes.md
check "relative to the main worktree, from a linked one" 0 "$rc"
has_line "from a worktree: absolute path" "plan: $good" "$out"

# --copy DIR.
mkdir -p "$tmp/copy to"
run "$repo" "$good" --copy "$tmp/copy to"
check "--copy" 0 "$rc"
cmp -s "$good" "$tmp/copy to/plan.md" || { echo "  --copy: DIR/plan.md is not the plan"; fails=$((fails+1)); }

# Behind: origin's default branch has commits the base lacks, a local commit does not count.
git -C "$repo" switch -q -c push-ahead
for i in $(seq "$BEHIND_COMMITS"); do git -C "$repo" commit -q --allow-empty -m "ahead $i"; done
git -C "$repo" push -q origin push-ahead:main
git -C "$repo" fetch -q origin
git -C "$repo" commit -q --allow-empty -m local-only
git -C "$repo" switch -q main
run "$repo" "$good"; check "behind: still good" 0 "$rc"; has_line "behind count" "behind: $BEHIND_COMMITS" "$out"
# Without an origin, HEAD is what the base is compared with.
solo="$tmp/solo"; git init -q -b main "$solo"; git -C "$solo" commit -q --allow-empty -m one
solo_base="$(git -C "$solo" rev-parse HEAD)"
git -C "$solo" commit -q --allow-empty -m two
plan "$solo/p.md" "" "$solo_base"
run "$solo" p.md; check "no origin" 0 "$rc"; has_line "no origin: behind HEAD" "behind: 1" "$out"

# Usage and no such file.
run "$repo"; check "no argument" "$EXIT_USAGE" "$rc"
run "$repo" private/ship/missing.md; check "no such file" "$EXIT_USAGE" "$rc"

# fault LABEL PERL: the good plan changed by PERL is refused, with one line per fault.
fault() {
  local label="$1" edit="$2" f="$tmp/fault.md"
  plan "$f"
  perl -0pi -e "$edit" "$f"
  run "$repo" "$f"
  check "$label" "$EXIT_FAULT" "$rc"
  [ -n "$out$err" ] || { echo "  $label: refused without saying why"; fails=$((fails+1)); }
  lines="$(printf '%s\n' "$out$err" | grep -c .)"
  [ "$lines" -ge 1 ] || { echo "  $label: no fault line"; fails=$((fails+1)); }
}
for section in Summary Spec 'Acceptance criteria' 'Out of scope' 'Affected surfaces' Unresolved; do
  fault "missing section $section" "s/^## $section\\n.*?(?=^## |\\z)//ms"
  fault "empty section $section" "s/^(## $section\\n).*?(?=^## |\\z)/\$1\\n/ms"
done
fault "missing title" 's/^# [^\n]*\n//m'
fault "a criterion with no proof line" 's/^  Proof: look[^\n]*\n//m'
fault "the last criterion with no proof line" 's/^Proof: test[^\n]*\n//m'
fault "unresolved is a list" 's/^(## Unresolved\n\n)none/$1- which time zone?/m'
fault "no base line" 's/^Base:[^\n]*\n//m'
fault "a base this repository does not know" 's/^Base: \S+/Base: 0123456789012345678901234567890123456789/m'
fault "a base that is not a full commit" "s/^Base: (.{$SHORT_SHA}).*/Base: \$1/m"
for word in '/approve-ship' '/auto-ship' '$approve-ship' '$auto-ship'; do
  plan "$tmp/cmd.md"
  printf '\nThen run %s private/ship/takes.md\n' "$word" >>"$tmp/cmd.md"
  run "$repo" "$tmp/cmd.md"
  check "a plan naming $word" "$EXIT_FAULT" "$rc"
done
# Several faults, one line each.
plan "$tmp/two.md"
perl -0pi -e 's/^## Spec\n.*?(?=^## )//ms; s/^(## Unresolved\n\n)none/$1- open/m' "$tmp/two.md"
run "$repo" "$tmp/two.md"
check "two faults" "$EXIT_FAULT" "$rc"
[ "$(printf '%s\n' "$out$err" | grep -c .)" -ge "$TWO_FAULTS" ] || { echo "  two faults: fewer than two lines: $out$err"; fails=$((fails+1)); }

# The kit's own template holds the headings the gate asks for.
tpl="$src/kit/templates/ship-plan.md"
[ -f "$tpl" ] || { echo "  kit/templates/ship-plan.md does not exist"; fails=$((fails+1)); }
for h in '# ' 'Base: ' '## Summary' '## Spec' '## Acceptance criteria' '## Out of scope' '## Affected surfaces' '## Unresolved' 'Proof:'; do
  grep -qF -- "$h" "$tpl" 2>/dev/null || { echo "  ship-plan template lacks '$h'"; fails=$((fails+1)); }
done

exit "$fails"
