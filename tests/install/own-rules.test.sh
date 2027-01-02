#!/usr/bin/env bash
# install --keep-own-rules: a profile's own CLAUDE.md or AGENTS.md moves into AGENTS.own.md, which every render of
# AGENTS.md ends with. Covers the three targets, two source files, links, dry run, crash and rerun, uninstall, update and
# doctor. Fake kit, fake home and throwaway profiles under mktemp; never touches a real profile.
# shellcheck disable=SC2034  # out="$(inst)" keeps install output out of the test log, read or not
source "$(dirname "$0")/../lib/release-lib.sh"
readonly FLAG=--keep-own-rules
readonly HEADING='## Own rules'
readonly AGY_CAP=24000 AGY_LONG=23000
readonly MODE_READ_ONLY_DIR=555 MODE_WRITABLE_DIR=755 MODE_PRIVATE=600
readonly KIT_V2=2
readonly MODE_READ_ONLY=444 LATIN_1_E='\351' UTF8_LOCALE=en_US.UTF-8
readonly SECOND_EDIT='- added later'

kit_root="$tmp/src"; write_kit "$kit_root" 1; kit="$kit_root/kit"; cp "$src/kit/models.json" "$kit/"
inst() { "$kit/bin/install" --profile "$prof" "$@" 2>&1; }
doc()  { "$kit/bin/doctor" --profile "$prof" 2>&1; }
man()  { echo "$prof/.agent-kit/manifest.json"; }
has()   { grep -qF -- "$2" "$1" 2>/dev/null || fail "$3: $(basename "$1") lacks '$2'"; }
hasnt() { ! grep -qF -- "$2" "$1" 2>/dev/null || fail "$3: $(basename "$1") has '$2'"; }
count() { grep -cF -- "$2" "$1" 2>/dev/null; }   # count FILE TEXT
same_file() { cmp -s "$2" "$3" || fail "$1: $(basename "$3") differs: $(diff "$2" "$3" 2>&1 | head -"$TESTLIB_DIFF_LINES" | tr '\n' '|')"; }
backup_of() { find "$prof/.agent-kit/backups" -name "$1.*" 2>/dev/null | head -1; }
gone() { [ ! -e "$2" ] && [ ! -L "$2" ] || fail "$1: $(basename "$2") is still there"; }
claude_text()  { printf '# My rules\n\n- mine one\n@notes/style.md\n'; }
agents_text() { printf -- '- agents one, no last newline'; }

# --- 1. One CLAUDE.md: stops without the flag, moves with it ------------------------
new_profile one; claude_text >"$prof/CLAUDE.md"; chmod "$MODE_PRIVATE" "$prof/CLAUDE.md"; claude_text >"$tmp/claude.orig"
before="$(snap "$prof")"
out="$(inst)"; check "no flag" 1 $?
contains "no flag: today's line" "CLAUDE.md is a file the kit didn't write" "$out"; contains "no flag: names the flag" "$FLAG" "$out"
same_snap "no flag" "$before" "$(snap "$prof")"
out="$(inst "$FLAG" --dry-run)"; check "dry run" 0 $?
contains "dry run says what moves" "CLAUDE.md -> AGENTS.own.md" "$out"; same_snap "dry run" "$before" "$(snap "$prof")"
out="$(inst "$FLAG")"; check "keep CLAUDE.md" 0 $?
same_file "own file" "$tmp/claude.orig" "$prof/AGENTS.own.md"
[ "$(cat "$prof/CLAUDE.md")" = "@AGENTS.md" ] || fail "CLAUDE.md does not point at AGENTS.md"
has "$prof/AGENTS.md" "# rules v1" "kit rules"; has "$prof/AGENTS.md" "- mine one" "own rules"; has "$prof/AGENTS.md" "@notes/style.md" "import kept"
[ "$(tail -1 "$prof/AGENTS.md")" = "@notes/style.md" ] || fail "own rules are not at the end"
[ "$(count "$prof/AGENTS.md" "$HEADING")" = 1 ] || fail "own rules heading missing or doubled"
same_file "backup" "$tmp/claude.orig" "$(backup_of CLAUDE.md)"
[ "$(mode "$prof/AGENTS.own.md")" = "$MODE_PRIVATE" ] || fail "AGENTS.own.md lost the original's mode"
[ "$(mode "$prof/AGENTS.md")" = "$MODE_PRIVATE" ] || fail "AGENTS.md shows a private text to others"
out="$(doc)"; check "doctor" 0 $?
out="$(inst)"; check "rerun without the flag" 0 $?; contains "rerun is a no-op" "nothing to change" "$out"

# An edit of AGENTS.own.md reaches AGENTS.md at the next install, with no flag, and comes back at uninstall.
echo "$SECOND_EDIT" >>"$prof/AGENTS.own.md"; cp "$prof/AGENTS.own.md" "$tmp/edited"
out="$(doc)"; contains "doctor names a pending edit" "AGENTS.own.md" "$out"
out="$(inst)"; check "install after an edit" 0 $?
has "$prof/AGENTS.md" "$SECOND_EDIT" "edit rendered"; same_file "edit survives" "$tmp/edited" "$prof/AGENTS.own.md"
mid="$(snap "$prof")"; out="$(inst --uninstall --dry-run)"; check "uninstall dry run" 0 $?; same_snap "uninstall dry run" "$mid" "$(snap "$prof")"
out="$(inst --uninstall)"; check "uninstall" 0 $?
same_file "text back with the edit" "$tmp/edited" "$prof/CLAUDE.md"
gone uninstall "$prof/AGENTS.md"; gone uninstall "$prof/AGENTS.own.md"; gone uninstall "$(man)"
[ "$(mode "$prof/CLAUDE.md")" = "$MODE_PRIVATE" ] || fail "uninstall: CLAUDE.md lost its mode"
# It can be installed again the same way.
out="$(inst)"; check "reinstall asks again" 1 $?; out="$(inst "$FLAG")"; check "reinstall with the flag" 0 $?

# --- 2. Two files --------------------------------------------------------------------
two() { new_profile "$1"; claude_text >"$prof/CLAUDE.md"; agents_text >"$prof/AGENTS.md"; agents_text >"$tmp/agents.orig"; }
two both; out="$(inst "$FLAG")"; check "keep both" 0 $?
for t in "- mine one" "- agents one"; do
  [ "$(count "$prof/AGENTS.own.md" "$t")" = 1 ] && [ "$(count "$prof/AGENTS.md" "$t")" = 1 ] || fail "both: '$t' is not there once"
done
hasnt "$prof/AGENTS.md" "Keep this line" "the split line is not rendered"
same_file "both: backup" "$tmp/agents.orig" "$(backup_of AGENTS.md)"; same_file "both: backup" "$tmp/claude.orig" "$(backup_of CLAUDE.md)"
out="$(doc)"; check "both: doctor" 0 $?
out="$(inst --uninstall)"; check "both: uninstall" 0 $?
same_file "both: AGENTS.md back" "$tmp/agents.orig" "$prof/AGENTS.md"; same_file "both: CLAUDE.md back" "$tmp/claude.orig" "$prof/CLAUDE.md"
gone both "$prof/AGENTS.own.md"
# Edits in each part go back to the file the part came from.
two edits; out="$(inst "$FLAG")"; echo "$SECOND_EDIT" >>"$prof/AGENTS.own.md"
{ echo '- on top'; cat "$prof/AGENTS.own.md"; } >"$tmp/n"; cp "$tmp/n" "$prof/AGENTS.own.md"
out="$(inst --uninstall)"; check "edits: uninstall" 0 $?
has "$prof/AGENTS.md" "- on top" edits; has "$prof/CLAUDE.md" "$SECOND_EDIT" edits; hasnt "$prof/AGENTS.md" "- mine one" edits
# The split line was deleted: nothing is lost, AGENTS.md gets it all and CLAUDE.md points there.
two nomark; out="$(inst "$FLAG")"; grep -vF "Keep this line" "$prof/AGENTS.own.md" >"$tmp/n"; cp "$tmp/n" "$prof/AGENTS.own.md"
out="$(inst --uninstall)"; check "no split line: uninstall" 0 $?
same_file "no split line" "$tmp/n" "$prof/AGENTS.md"; [ "$(cat "$prof/CLAUDE.md")" = "@AGENTS.md" ] || fail "no split line: CLAUDE.md does not point at AGENTS.md"
# A CLAUDE.md that only points at AGENTS.md adds nothing.
new_profile pointer; echo '@AGENTS.md' >"$prof/CLAUDE.md"; agents_text >"$prof/AGENTS.md"
out="$(inst "$FLAG")"; check "pointer" 0 $?; same_file pointer "$tmp/agents.orig" "$prof/AGENTS.own.md"
hasnt "$prof/AGENTS.md" "@AGENTS.md" "no self import"
out="$(inst --uninstall)"; same_file "pointer: AGENTS.md back" "$tmp/agents.orig" "$prof/AGENTS.md"
[ "$(cat "$prof/CLAUDE.md" 2>&1)" = "@AGENTS.md" ] || fail "pointer: CLAUDE.md not back"; gone pointer "$prof/AGENTS.own.md"
# A CLAUDE.md that points there and says more: no self import, and the line comes back.
new_profile more; printf '@AGENTS.md\n\n- extra\n' >"$prof/CLAUDE.md"; cp "$prof/CLAUDE.md" "$tmp/more.orig"; agents_text >"$prof/AGENTS.md"
out="$(inst "$FLAG")"; check "pointer and more" 0 $?; hasnt "$prof/AGENTS.md" "@AGENTS.md" "no self import"; has "$prof/AGENTS.md" "- extra" more
out="$(inst --uninstall)"; same_file "pointer and more: back" "$tmp/more.orig" "$prof/CLAUDE.md"
# Two equal files: one copy, back into both.
new_profile twins; claude_text >"$prof/CLAUDE.md"; claude_text >"$prof/AGENTS.md"
out="$(inst "$FLAG")"; same_file twins "$tmp/claude.orig" "$prof/AGENTS.own.md"
out="$(inst --uninstall)"; same_file twins "$tmp/claude.orig" "$prof/AGENTS.md"; same_file twins "$tmp/claude.orig" "$prof/CLAUDE.md"

# --- 3. What stops it, with nothing written --------------------------------------------
stops() {   # stops LABEL TEXT: with the flag, exit 1, TEXT said, profile unchanged
  local b; b="$(snap "$prof")"; out="$(inst "$FLAG")"; check "$1" 1 $?; contains "$1" "$2" "$out"; same_snap "$1" "$b" "$(snap "$prof")"
}
new_profile taken; claude_text >"$prof/CLAUDE.md"; echo '- older' >"$prof/AGENTS.own.md"; stops "AGENTS.own.md exists" "AGENTS.own.md already exists"
for f in CLAUDE.md AGENTS.md; do
  new_profile "link-$f"; claude_text >"$tmp/linked-$f"; ln -s "$tmp/linked-$f" "$prof/$f"; stops "linked $f" "$f is a link to"
  same_file "link target untouched" "$tmp/claude.orig" "$tmp/linked-$f"
done
new_profile linkpair; claude_text >"$prof/AGENTS.md"; ln -s AGENTS.md "$prof/CLAUDE.md"; stops "CLAUDE.md links to AGENTS.md" "CLAUDE.md is a link to"
new_profile folder; mkdir "$prof/AGENTS.own.md"; stops "AGENTS.own.md is a folder" "AGENTS.own.md is not a file"
# An edited render holds the kit's text: moving it would double the kit rules.
new_profile render; out="$(inst)"; echo '- hand edit' >>"$prof/AGENTS.md"; stops "edited render" "put your lines in AGENTS.own.md"
out="$(inst --uninstall)"; has "$prof/AGENTS.md" "- hand edit" "edited render stays"; stops "edited render, no manifest" "put your lines in AGENTS.own.md"
# AGENTS.own.md written by hand is rendered too, and stays at uninstall.
new_profile byhand; echo '- by hand' >"$prof/AGENTS.own.md"; out="$(inst)"; check "by hand" 0 $?; has "$prof/AGENTS.md" "- by hand" "by hand"
out="$(inst --uninstall)"; has "$prof/AGENTS.own.md" "- by hand" "by hand stays"; gone "by hand" "$prof/AGENTS.md"
# A render edited after the move: uninstall leaves it and keeps AGENTS.own.md, so nothing is lost.
new_profile late; claude_text >"$prof/CLAUDE.md"; out="$(inst "$FLAG")"; echo '- late' >>"$prof/CLAUDE.md"
out="$(inst --uninstall)"; check "late edit" 0 $?; has "$prof/CLAUDE.md" "- late" late; same_file late "$tmp/claude.orig" "$prof/AGENTS.own.md"
contains "late edit is said" "AGENTS.own.md stays" "$out"
# AGENTS.own.md deleted: install and uninstall go on and name the backup.
new_profile lost; claude_text >"$prof/CLAUDE.md"; out="$(inst "$FLAG")"; rm "$prof/AGENTS.own.md"
out="$(inst)"; check "own file deleted: install" 0 $?; hasnt "$prof/AGENTS.md" "- mine one" lost
out="$(inst --uninstall)"; check "own file deleted: uninstall" 0 $?; contains "names the backup" ".agent-kit/backups/CLAUDE.md." "$out"

# --- 4. A run that dies halfway -------------------------------------------------------
crash() {   # crash NAME: a two-file profile, and the install that dies as the caller arranged
  two "$1"; mkdir -p "$prof/skills" "$prof/.agent-kit/backups"
}
recovered() {   # recovered LABEL: a rerun without the flag finishes, and uninstall gives both files back
  out="$(inst)"; check "$1: rerun" 0 $?
  [ "$(count "$prof/AGENTS.md" "- mine one")" = 1 ] && [ "$(count "$prof/AGENTS.md" "- agents one")" = 1 ] || fail "$1: own rules not once in AGENTS.md"
  [ "$(cat "$prof/CLAUDE.md")" = "@AGENTS.md" ] || fail "$1: CLAUDE.md does not point at AGENTS.md"
  out="$(doc)"; check "$1: doctor" 0 $?
  originals_back "$1"
}
originals_back() {
  out="$(inst --uninstall)"; check "$1: uninstall" 0 $?
  same_file "$1" "$tmp/agents.orig" "$prof/AGENTS.md"; same_file "$1" "$tmp/claude.orig" "$prof/CLAUDE.md"; gone "$1" "$prof/AGENTS.own.md"
  gone "$1" "$prof/.agent-kit/manifest.pending"
}
died() { [ "$2" -ne 0 ] || fail "$1: install did not die"; [ -f "$prof/.agent-kit/manifest.pending" ] || fail "$1: no pending manifest"; }
# Before AGENTS.own.md exists (no backup can be written), before AGENTS.md, and between AGENTS.md and CLAUDE.md.
arm() {   # arm POINT
  case "$1" in
    # Closed only after the checks: a backups folder closed from the start is refused there, with nothing written.
    early) export AGENT_KIT_TEST_BEFORE_WRITE="chmod $MODE_READ_ONLY_DIR '$prof/.agent-kit/backups'" ;;
    middle) mkdir "$prof/AGENTS.md.agent-kit.tmp" ;;
    late) mkdir "$prof/CLAUDE.md.agent-kit.tmp" ;;
  esac
}
disarm() { unset AGENT_KIT_TEST_BEFORE_WRITE; chmod "$MODE_WRITABLE_DIR" "$prof/.agent-kit/backups"; rmdir "${prof:?}"/*.agent-kit.tmp 2>/dev/null; }
for point in early middle late; do
  crash "crash-$point"; arm "$point"; out="$(inst "$FLAG")"; died "crash $point" $?
  case "$point" in
    early) gone "crash early" "$prof/AGENTS.own.md" ;;
    middle) [ -f "$prof/AGENTS.own.md" ] || fail "crash middle: AGENTS.own.md not made first"; same_file "crash middle" "$tmp/agents.orig" "$prof/AGENTS.md" ;;
    late) has "$prof/AGENTS.md" "# rules v1" "crash late"; same_file "crash late" "$tmp/claude.orig" "$prof/CLAUDE.md" ;;
  esac
  disarm; recovered "crash $point"
  crash "crash-un-$point"; arm "$point"; out="$(inst "$FLAG")"; disarm; originals_back "crash $point then uninstall"
done
crash closed; chmod "$MODE_READ_ONLY_DIR" "$prof/.agent-kit/backups"; out="$(inst "$FLAG")"; check "a backups folder closed from the start" 1 $?
gone "a backups folder closed from the start" "$prof/.agent-kit/manifest.pending"; same_file "a backups folder closed from the start" "$tmp/claude.orig" "$prof/CLAUDE.md"; disarm
# An uninstall that dies halfway is finished by running it again.
crash un; out="$(inst "$FLAG")"; mkdir "$prof/CLAUDE.md.agent-kit.tmp"; out="$(inst --uninstall)"; [ $? -ne 0 ] || fail "uninstall did not die"
[ -f "$prof/AGENTS.own.md" ] || fail "a dead uninstall removed AGENTS.own.md first"
rmdir "${prof:?}/CLAUDE.md.agent-kit.tmp"; originals_back "dead uninstall"
# A file changed between plan and write stops the run.
two race; export AGENT_KIT_TEST_BEFORE_WRITE="echo changed >>'$prof/CLAUDE.md'"; out="$(inst "$FLAG")"; check race 1 $?; unset AGENT_KIT_TEST_BEFORE_WRITE
contains race "changed during the run" "$out"; gone race "$prof/AGENTS.own.md"; has "$prof/CLAUDE.md" "- mine one" race

# An AGENTS.own.md the person wrote after a crash holds none of the original: nothing may replace the original.
foreign() {   # foreign NAME: a run that died before its backup, then a hand-written AGENTS.own.md
  crash "$1"; arm early; out="$(inst "$FLAG")"; died "$1" $?; disarm; echo '- unrelated' >"$prof/AGENTS.own.md"
}
kept() {   # kept LABEL: all three hand-written files are as they were
  same_file "$1" "$tmp/claude.orig" "$prof/CLAUDE.md"; same_file "$1" "$tmp/agents.orig" "$prof/AGENTS.md"
  [ "$(cat "$prof/AGENTS.own.md" 2>&1)" = "- unrelated" ] || fail "$1: AGENTS.own.md changed"
}
foreign foreign-in; out="$(inst)"; check "foreign own file: install" 1 $?; contains "foreign own file" "AGENTS.own.md already exists" "$out"; kept "foreign own file: install"
foreign foreign-out; out="$(inst --uninstall)"; check "foreign own file: uninstall" 0 $?; kept "foreign own file: uninstall"
# A pointer CLAUDE.md is still known after an early crash and a rerun.
new_profile crash-pointer; echo '@AGENTS.md' >"$prof/CLAUDE.md"; agents_text >"$prof/AGENTS.md"; mkdir -p "$prof/.agent-kit/backups"
arm early; out="$(inst "$FLAG")"; died "crash pointer" $?; disarm; out="$(inst)"; check "crash pointer: rerun" 0 $?
out="$(inst --uninstall)"; same_file "crash pointer" "$tmp/agents.orig" "$prof/AGENTS.md"
[ "$(cat "$prof/CLAUDE.md" 2>&1)" = "@AGENTS.md" ] || fail "crash pointer: CLAUDE.md not back"
# Files that appear or change between plan and write.
new_profile race-own; claude_text >"$prof/CLAUDE.md"; export AGENT_KIT_TEST_BEFORE_WRITE="echo '- new' >'$prof/AGENTS.own.md'"
out="$(inst "$FLAG")"; check "race: own file appears" 1 $?; unset AGENT_KIT_TEST_BEFORE_WRITE
has "$prof/AGENTS.own.md" "- new" "race: own file appears"; same_file "race: own file appears" "$tmp/claude.orig" "$prof/CLAUDE.md"
new_profile race-un; claude_text >"$prof/CLAUDE.md"; out="$(inst "$FLAG")"; export AGENT_KIT_TEST_BEFORE_WRITE="echo '- new' >>'$prof/CLAUDE.md'"
out="$(inst --uninstall)"; check "race: uninstall" 1 $?; unset AGENT_KIT_TEST_BEFORE_WRITE
has "$prof/CLAUDE.md" "- new" "race: uninstall"; same_file "race: uninstall" "$tmp/claude.orig" "$prof/AGENTS.own.md"
# A read-only AGENTS.own.md and text that is not UTF-8 stop nothing.
new_profile readonly; echo '- by hand' >"$prof/AGENTS.own.md"; chmod "$MODE_READ_ONLY" "$prof/AGENTS.own.md"
out="$(inst)"; check "read-only own file" 0 $?; has "$prof/AGENTS.md" "- by hand" "read-only own file"; [ -w "$prof/AGENTS.md" ] || fail "the render is read-only"
new_profile latin; printf -- "- caf$LATIN_1_E\n" >"$prof/CLAUDE.md"; cp "$prof/CLAUDE.md" "$tmp/latin.orig"
out="$(LC_ALL="$UTF8_LOCALE" inst "$FLAG")"; check "not UTF-8" 0 $?
out="$(LC_ALL="$UTF8_LOCALE" inst --uninstall)"; same_file "not UTF-8: back" "$tmp/latin.orig" "$prof/CLAUDE.md"

# --- 5. Codex and Antigravity --------------------------------------------------------
new_profile codex; agents_text >"$prof/AGENTS.md"
out="$(inst --target codex)"; check "codex: no flag" 1 $?; contains "codex: names the flag" "$FLAG" "$out"
out="$(inst --target codex "$FLAG")"; check codex 0 $?
same_file codex "$tmp/agents.orig" "$prof/AGENTS.own.md"; has "$prof/AGENTS.md" "- agents one" codex; gone codex "$prof/CLAUDE.md"
out="$(doc)"; check "codex: doctor" 0 $?
out="$(inst --target codex --uninstall)"; same_file "codex: back" "$tmp/agents.orig" "$prof/AGENTS.md"; gone codex "$prof/AGENTS.own.md"
cp -R "$src/kit/settings/antigravity" "$kit/settings/"; mkdir -p "$kit/hooks"
for h in command-guard agy-guard merge-word push-guard kill-guard check-guard bg-job temp-rm spec-guard; do cp -R "$src/kit/hooks/$h" "$kit/hooks/"; done
for t in "$kit"/hooks/*/test.sh; do echo 'exit 0' >"$t"; done
agy() { inst --target antigravity "$@"; }
new_profile agy; mkdir "$prof/config"; agents_text >"$prof/config/AGENTS.md"
out="$(agy)"; check "antigravity: no flag" 1 $?; contains "antigravity: names the flag" "$FLAG" "$out"
out="$(agy "$FLAG")"; check antigravity 0 $?
same_file antigravity "$tmp/agents.orig" "$prof/config/AGENTS.own.md"; [ "$(tail -1 "$prof/config/AGENTS.md")" = "$(agents_text)" ] || fail "antigravity: own rules are not at the end"
same_file "antigravity: backup" "$tmp/agents.orig" "$(backup_of config-AGENTS.md)"
out="$(doc)"; lacks "antigravity: doctor" "AGENTS.md: differs" "$out"
out="$(agy --uninstall)"; same_file "antigravity: back" "$tmp/agents.orig" "$prof/config/AGENTS.md"; gone antigravity "$prof/config/AGENTS.own.md"
new_profile agylong; mkdir "$prof/config"; { head -c "$AGY_LONG" /dev/zero | tr '\0' x; echo; } >"$prof/config/AGENTS.md"
[ "$(wc -c <"$prof/config/AGENTS.md")" -lt "$AGY_CAP" ] || fail "fixture: own text alone is over the limit"
b="$(snap "$prof")"; out="$(agy "$FLAG")"; check "antigravity: too long" 1 $?; contains "antigravity: too long" "Antigravity cuts a rule file past $AGY_CAP" "$out"; same_snap "antigravity: too long" "$b" "$(snap "$prof")"

# --- 6. update -----------------------------------------------------------------------
repo="$tmp/checkout"; origin="$tmp/origin.git"; export AGENT_KIT_RELEASES="$tmp/releases"
git init -q --bare -b main "$origin"; git init -q -b main "$repo"; git -C "$repo" remote add origin "$origin"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
for v in 1 "$KIT_V2"; do write_kit "$repo" "$v"; git -C "$repo" add -A; git -C "$repo" commit -q -m "v$v"; git -C "$repo" tag "v$v"; done
git -C "$repo" push -q origin main v1 "v$KIT_V2" >/dev/null 2>&1
upd() { "$repo/kit/bin/update" --profile "$prof" "$@" 2>&1; }
new_profile update; claude_text >"$prof/CLAUDE.md"
out="$(upd --tag v1)"; check "update without the flag" 1 $?; contains "update names the flag" "$FLAG" "$out"
out="$(upd --tag v1 "$FLAG")"; check "update passes the flag" 0 $?
echo "$SECOND_EDIT" >>"$prof/AGENTS.own.md"
out="$(upd --tag "v$KIT_V2")"; check "update with AGENTS.own.md" 0 $?
has "$prof/AGENTS.md" "# rules v$KIT_V2" update; has "$prof/AGENTS.md" "- mine one" update; has "$prof/AGENTS.md" "$SECOND_EDIT" update
out="$(upd --rollback)"; check rollback 0 $?; has "$prof/AGENTS.md" "$SECOND_EDIT" rollback

exit "$fails"
