#!/usr/bin/env bash
# The brain skills' scripts on a throwaway brain: lint and capture. Never touches ~/brain.
source "$(dirname "$0")/../lib/lib.sh"
readonly FILLER_LINES=41 INDEX_LIMIT=40 EXIT_USAGE=2
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
b="$tmp/brain"; lint="$src/brain-template/skills/brain-lint/scripts/lint.py"; cap="$src/brain-template/skills/brain-capture/scripts/new_item.py"
mkdir -p "$b"/{guidelines,decisions,projects,notes,inbox,sources}
printf '# Index\n\n## Notes\n' >"$b/index.md"
printf '# Taste\n\n## Never\n' >"$b/taste.md"
export BRAIN_DIR="$b"

out="$(python3 -I "$lint" 2>&1)"; check "empty brain is clean" 0 $?; contains "clean said" "brain lint: clean" "$out"

# A note without a source, missing from the index: --fix adds the index line, the source stays a problem.
printf '# Gotcha\n\nSomething.\n' >"$b/notes/gotcha.md"
out="$(python3 -I "$lint" --fix 2>&1)"; check "note without source" 1 $?
contains "index line added" "index: added notes/gotcha.md" "$out"; contains "source missing named" "no source cited: notes/gotcha.md" "$out"
grep -qF '(notes/gotcha.md)' "$b/index.md" || { echo "  index not fixed"; fails=$((fails+1)); }
printf '# Gotcha\n\nSomething. Source: https://example.com/x\n' >"$b/notes/gotcha.md"
python3 -I "$lint" >/dev/null 2>&1; check "note with a source is clean" 0 $?

# A reversed decision is replaced, never kept as superseded.
printf -- '---\ndate: 2026-01-01\nstatus: superseded\n---\n# Old\n' >"$b/decisions/2026-01-01-old.md"
python3 -I "$lint" --fix >/dev/null 2>&1
out="$(python3 -I "$lint" 2>&1)"; check "superseded decision is a problem" 1 $?; contains "superseded named" "superseded decision kept" "$out"
rm "$b/decisions/2026-01-01-old.md"; python3 -I "$lint" --fix >/dev/null 2>&1

# A file name with # or % in it: one --fix is enough, the next one finds nothing to do.
printf '# Sharp\n\nSource: https://example.com/x\n' >"$b/notes/c#%41.md"
python3 -I "$lint" --fix >/dev/null 2>&1; check "a name with # is added" 0 $?
cp "$b/index.md" "$tmp/index.once"
python3 -I "$lint" --fix >/dev/null 2>&1; check "a name with # stays clean" 0 $?
cmp -s "$tmp/index.once" "$b/index.md" || { echo "  a second --fix changed the index again"; fails=$((fails+1)); }
rm "$b/notes/c#%41.md"; python3 -I "$lint" --fix >/dev/null 2>&1

# An index with a code block that never closes is reported and left alone.
cp "$b/index.md" "$tmp/index.good"; { echo '```'; cat "$tmp/index.good"; } >"$b/index.md"; cp "$b/index.md" "$tmp/index.open"
out="$(python3 -I "$lint" --fix 2>&1)"; check "open code block" 1 $?; contains "open code block named" "opened on line 1 is never closed" "$out"
cmp -s "$tmp/index.open" "$b/index.md" || { echo "  --fix changed an index with an open code block"; fails=$((fails+1)); }
cp "$tmp/index.good" "$b/index.md"

# index.md over $INDEX_LIMIT lines warns, but doesn't fail.
for i in $(seq 1 "$FILLER_LINES"); do echo "- filler $i" >>"$b/index.md"; done
out="$(python3 -I "$lint" 2>&1)"; check "long index only warns" 0 $?; contains "long index named" "over $INDEX_LIMIT lines" "$out"

# Capture writes one file into the inbox, found through BRAIN_DIR, and nothing else.
before="$(find "$b" -type f | wc -l)"
out="$(echo "body text" | python3 -I "$cap" --title "A useful link" --source pasted --note "why" 2>&1)"; check "capture" 0 $?
contains "inbox path printed" "inbox/" "$out"
[ "$(find "$b" -type f | wc -l)" -eq $((before+1)) ] || { echo "  capture changed more than one file"; fails=$((fails+1)); }
grep -q '^note: "why"' "$b"/inbox/*.md || { echo "  note not recorded"; fails=$((fails+1)); }

# Outside text and the user's words never go on the command line: the agent writes them to draft files, which the script
# reads and deletes. Shell syntax in them is stored as text.
printf '%s\n' 'say "$(touch '"$tmp"'/ran)" and `id` now!' >"$b/inbox/.t.body"
printf '%s\n' 'it said "keep"' 'second $(line)' >"$b/inbox/.t.note"
printf '%s\n' 'https://example.com/?a=$(x)&b=1' >"$b/inbox/.t.source"
out="$(python3 -I "$cap" --title "Draft files" --source-file inbox/.t.source --body-file inbox/.t.body --note-file inbox/.t.note 2>&1 </dev/null)"; check "capture from draft files" 0 $?
item="$b/$(tail -n 1 <<<"$out")"; got="$(cat "$item" 2>/dev/null)"
contains "body kept as text" '`id` now!' "$got"
contains "note on one line, quotes swapped" "note: \"it said 'keep' second \$(line)\"" "$got"
contains "source from its file" 'source: https://example.com/?a=$(x)&b=1' "$got"
[ ! -e "$tmp/ran" ] || { echo "  draft text was executed"; fails=$((fails+1)); }
[ -z "$(find "$b/inbox" -name '.t.*')" ] || { echo "  draft files not deleted"; fails=$((fails+1)); }
skill_md="$src/brain-template/skills/brain-capture/SKILL.md"
! grep -qE 'echo "<|--note "<' "$skill_md" || { echo "  brain-capture puts outside text or the note on the command line"; fails=$((fails+1)); }

# Without BRAIN_DIR or --root both scripts refuse instead of guessing a folder.
( unset BRAIN_DIR; python3 -I "$lint" >/dev/null 2>&1 ); check "lint without BRAIN_DIR" "$EXIT_USAGE" $?
( unset BRAIN_DIR; echo x | python3 -I "$cap" --title t --source pasted >/dev/null 2>&1 ); check "capture without BRAIN_DIR" 1 $?
python3 -I "$lint" --root "$b" >/dev/null 2>&1; check "lint with --root" 0 $?

# --- One brain only: the private layer is gone. BRAIN_PRIVATE_DIR and a layer marker mean nothing to the scripts.
other="$tmp/other"; mkdir -p "$other/inbox"
cap_where() {   # cap_where TITLE [args...]: run capture with the current env; print the folder the item landed in
  local title="$1"; shift
  local o; o="$(echo "body" | python3 -I "$cap" --title "$title" --source pasted "$@" 2>&1)" || { echo "capture-failed: $o"; return; }
  local f; f="$(tail -n 1 <<<"$o")"
  case "$f" in /*) echo "$(dirname "$f")" ;; *) for r in "$b" "$other" "$pv"; do [ -f "$r/$f" ] && { echo "$r/$(dirname "$f")"; return; }; done; echo "nowhere:$f" ;; esac
}
pv="$tmp/layer"; mkdir -p "$pv"/{inbox,sources,notes}
got="$(BRAIN_PRIVATE_DIR="$pv" cap_where "variable set")"
[ "$got" = "$b/inbox" ] || { echo "  capture with BRAIN_PRIVATE_DIR set: landed in '$got', want $b/inbox"; fails=$((fails+1)); }
[ -z "$(find "$pv" -name '*.md')" ] || { echo "  capture wrote into the folder BRAIN_PRIVATE_DIR names"; fails=$((fails+1)); }
got="$(cap_where "explicit root" --root "$other")"
[ "$got" = "$other/inbox" ] || { echo "  capture --root: landed in '$got', want $other/inbox"; fails=$((fails+1)); }
# A folder holding the old layer marker is an ordinary folder: no refusal.
touch "$other/.agent-kit-private"
got="$(cap_where "marked root" --root "$other")"
[ "$got" = "$other/inbox" ] || { echo "  capture --root into a folder with the old marker: landed in '$got', want $other/inbox"; fails=$((fails+1)); }
out="$(echo x | python3 -I "$cap" --title t --source pasted --shared 2>&1)"; check "capture --shared is gone" "$EXIT_USAGE" $?

# The skills and their scripts know one folder, $BRAIN_DIR.
for f in "$src"/brain-template/skills/brain-{ask,capture,lint,triage}/SKILL.md "$cap" "$lint"; do
  for word in BRAIN_PRIVATE_DIR '.agent-kit-private' 'private layer'; do
    ! grep -qiF -- "$word" "$f" || { echo "  ${f#"$src"/} still names '$word'"; fails=$((fails+1)); }
  done
done
! grep -qF -- '--shared' "$src/brain-template/skills/brain-capture/SKILL.md" || { echo "  brain-capture/SKILL.md still names --shared"; fails=$((fails+1)); }
! grep -qF -- '--root "$BRAIN_PRIVATE_DIR"' "$src/brain-template/skills/brain-lint/SKILL.md" || { echo "  brain-lint/SKILL.md still lints a second root"; fails=$((fails+1)); }

# Lint: --private is an unknown option; a note naming the folder BRAIN_PRIVATE_DIR points at is just text.
pb="$tmp/pbrain"; mkdir -p "$pb"/{notes,sources,inbox,guidelines,decisions,projects} "$tmp/home"
printf '# Index\n\n## Notes\n- [N](notes/n.md): n\n' >"$pb/index.md"
plint() { HOME="$tmp/home" python3 -I "$lint" --root "$pb" "$@" 2>&1; }
printf '# N\n\nSource: https://example.com/x\n\nsee %s/notes/a.md\n' "$pv" >"$pb/notes/n.md"
out="$(plint --private "$pv")"; check "lint --private is unknown" "$EXIT_USAGE" $?
out="$(BRAIN_PRIVATE_DIR="$pv" plint)"; check "lint ignores BRAIN_PRIVATE_DIR" 0 $?; lacks "no layer check output" "names the private layer" "$out"

exit "$fails"
