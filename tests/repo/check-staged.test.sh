#!/usr/bin/env bash
source "$(dirname "$0")/../lib/lib.sh"
readonly PRIVATE_AMOUNT=40 EXIT_USAGE=2
fixture
cd "$repo" || exit 1
git config core.hooksPath "$tmp/no-hooks"
unset AGENT_KIT_BANNED_WORDS   # the default list is brain/lint/banned-words.txt of the checkout
mkdir -p kit brain
echo a >kit/a.md; echo b >brain/b.md
git add kit/a.md; out="$(bin/check-staged 2>&1)"; rc=$?
check "kit change without a CHANGELOG line fails" 1 "$rc"; contains "changelog named" "CHANGELOG.md" "$out"
echo '- a' >CHANGELOG.md; git add CHANGELOG.md
AGENT_KIT_BRAIN_DENYLISTS="$tmp/missing-manifest" bin/check-staged 2>/dev/null
check "kit only passes without a brain denylist manifest" 0 $?
git add brain/b.md; out="$(bin/check-staged 2>&1)"; rc=$?
check "kit plus brain fails" 1 "$rc"; contains "split message" "both kit/ and brain/" "$out"
git reset -q
git add brain/b.md; bin/check-staged 2>/dev/null; check "brain only passes" 0 $?
git add kit brain CHANGELOG.md; git commit -qm init --no-verify

# Deleting a kit file alongside a brain edit still counts as touching both.
git rm -q kit/a.md; echo c >>brain/b.md; git add brain/b.md
bin/check-staged 2>/dev/null; check "kit delete plus brain fails" 1 $?
git reset -q; git checkout -q -- .

echo 'from ZORBLAX QUINT' >brain/c.md; git add brain/c.md
out="$(bin/check-staged 2>&1)"; rc=$?
check "name in content fails" 1 "$rc"; contains "file named" "brain/c.md" "$out"; lacks "name not echoed" "ZORBLAX" "$out"
git reset -q; rm brain/c.md

echo x >brain/zorblax-quint.md; git add brain/zorblax-quint.md
bin/check-staged 2>/dev/null; check "name in path fails" 1 $?
git reset -q; rm brain/zorblax-quint.md

# Only the staged copy counts: an unstaged fix doesn't hide a staged leak.
echo 'zorblax quint' >brain/d.md; git add brain/d.md; echo clean >brain/d.md
bin/check-staged 2>/dev/null; check "staged copy is what's checked" 1 $?
git reset -q; rm brain/d.md

AGENT_KIT_DENYLIST="$tmp/missing-name-denylist" bin/check-staged 2>/dev/null; check "missing denylist fails" 1 $?

# No private name list set up at all (no AGENT_KIT_DENYLIST, no default file): warn and go on. A configured list that is missing or empty refuses.
mkdir -p "$tmp/bare-home"; echo ok >plain.md; git add plain.md
bare() { env -u AGENT_KIT_DENYLIST -u AGENT_KIT_BRAIN_DENYLISTS "HOME=$tmp/bare-home" "$@"; }
out="$(bare bin/check-staged 2>&1)"; rc=$?; check "no name list set up: the commit goes on" 0 "$rc"; contains "no name list set up: a warning" "name denylist" "$out"
out="$(bare bin/check-staged 2>&1 1>/dev/null)"; contains "no name list set up: the warning is on stderr" "name denylist" "$out"
printf 'Fix the thing\n' >"$tmp/bare-msg"; out="$(bare bin/check-staged --message "$tmp/bare-msg" 2>&1)"; rc=$?; check "no name list set up: a message passes" 0 "$rc"; contains "no name list set up: a message warns" "name denylist" "$out"
out="$(bare AGENT_KIT_DENYLIST="$tmp/missing-name-denylist" bin/check-staged 2>&1)"; rc=$?; check "a configured name list that is missing" 1 "$rc"; contains "configured and missing: named" "missing-name-denylist" "$out"
: >"$tmp/empty-name-denylist"
bare AGENT_KIT_DENYLIST="$tmp/empty-name-denylist" bin/check-staged >/dev/null 2>&1; check "a configured name list that is empty" 1 $?
mkdir -p "$tmp/bare-home/.config/agent-kit"; : >"$tmp/bare-home/.config/agent-kit/name-denylist.txt"
bare bin/check-staged >/dev/null 2>&1; check "the default name list exists but is empty" 1 $?
ln -sf "$tmp/no-such-list" "$tmp/bare-home/.config/agent-kit/name-denylist.txt"
bare bin/check-staged >/dev/null 2>&1; check "the default name list is a broken link" 1 $?
rm "$tmp/bare-home/.config/agent-kit/name-denylist.txt"; echo x >"$tmp/bare-home/.config/agent-kit/brain-denylists.txt"
bare bin/check-staged >/dev/null 2>&1; check "only the brain's list is there" 1 $?
rm "$tmp/bare-home/.config/agent-kit/brain-denylists.txt"
bare bin/check-staged >/dev/null 2>&1; check "a config folder with neither list: the commit goes on" 0 $?
chmod a-rwx "$tmp/bare-home/.config/agent-kit"
bare bin/check-staged >/dev/null 2>&1; check "a config folder that cannot be searched" 1 $?
chmod u+rwx "$tmp/bare-home/.config/agent-kit"
rm -r "$tmp/bare-home/.config"
echo secret >brain/needs-list.md; git add brain/needs-list.md
out="$(bare bin/check-staged 2>&1)"; rc=$?; check "no lists at all, a brain/ file staged: refused" 1 "$rc"; contains "brain refusal names its list" "brain denylist" "$out"
git reset -q; rm -f plain.md brain/needs-list.md

# brain/ files also get the private denylists: reported by file, never by phrase.
echo "paid Plumbus Kettle $PRIVATE_AMOUNT" >brain/money.md; git add brain/money.md
out="$(bin/check-staged 2>&1)"; rc=$?
check "private phrase in brain fails" 1 "$rc"; contains "brain file named" "brain/money.md" "$out"; lacks "phrase not echoed" "Plumbus" "$out"
git reset -q
mkdir -p kit; echo 'Plumbus Kettle' >kit/k.md; echo '- k' >>CHANGELOG.md; git add kit/k.md CHANGELOG.md
bin/check-staged 2>/dev/null; check "private list applies to brain/ only" 0 $?
git reset -q; rm kit/k.md; git checkout -q -- CHANGELOG.md
echo ok >brain/ok.md; git add brain/ok.md
out="$(AGENT_KIT_BRAIN_DENYLISTS="$tmp/missing-manifest" bin/check-staged 2>&1)"; rc=$?
check "missing brain denylist manifest fails" 1 "$rc"; contains "missing manifest named" "missing-manifest" "$out"
printf '%s\n' "$tmp/private-denylist" >"$tmp/unterminated-manifest"
printf '%s' "$tmp/missing-denylist" >>"$tmp/unterminated-manifest"
out="$(AGENT_KIT_BRAIN_DENYLISTS="$tmp/unterminated-manifest" bin/check-staged 2>&1)"; rc=$?
check "missing listed denylist on last line without newline fails" 1 "$rc"
contains "missing denylist named" "missing-denylist" "$out"
: >"$tmp/empty-denylist"
printf '# only a comment\n' >"$tmp/comments-only-denylist"
for list in "$tmp/empty-denylist" "$tmp/comments-only-denylist"; do
  printf '%s\n' "$tmp/private-denylist" "$list" >"$tmp/one-unusable-list"
  out="$(AGENT_KIT_BRAIN_DENYLISTS="$tmp/one-unusable-list" bin/check-staged 2>&1)"; rc=$?
  check "listed ${list##*/} fails alongside a usable denylist" 1 "$rc"
  contains "unusable denylist named" "${list##*/}" "$out"
done
: >"$tmp/empty-manifest"
printf '# nothing listed\n' >"$tmp/comments-only-manifest"
for manifest in "$tmp/empty-manifest" "$tmp/comments-only-manifest"; do
  out="$(AGENT_KIT_BRAIN_DENYLISTS="$manifest" bin/check-staged 2>&1)"; rc=$?
  check "${manifest##*/} fails" 1 "$rc"
  contains "unusable manifest named" "${manifest##*/}" "$out"
done
printf '%s' "$tmp/private-denylist" >"$tmp/unterminated-manifest"
AGENT_KIT_BRAIN_DENYLISTS="$tmp/unterminated-manifest" bin/check-staged 2>/dev/null
check "clean brain file passes with a valid path without a final newline" 0 $?
git reset -q; rm brain/ok.md

# brain-private/ is no brain layer any more: a folder like any other, it counts as neither kit/ nor brain/, takes no
# brain denylist and shares a commit with kit/.
mkdir -p brain-private; echo p >brain-private/p.md
echo b >>kit/a.md; echo '- b' >>CHANGELOG.md; git add kit/a.md CHANGELOG.md brain-private/p.md
out="$(bin/check-staged 2>&1)"; rc=$?
check "kit plus brain-private passes" 0 "$rc"; lacks "no brain-private wording" "brain-private" "$out"
git reset -q; git checkout -q -- .
echo "paid Plumbus Kettle $PRIVATE_AMOUNT" >brain-private/money.md; git add brain-private/money.md
bin/check-staged 2>/dev/null; check "brain denylist phrase in brain-private is not scanned" 0 $?
git reset -q; rm -r brain-private

# Banned words: the list is brain/lint/banned-words.txt. Staged files and the commit message are scanned, and so is every
# file of the brain/ folder on disk, tracked or not, except brain/archive/ and the list itself. No list, no scan.
mkdir -p brain/lint; printf '# words\nGlorpwidget\n' >brain/lint/banned-words.txt
echo ok >>brain/b.md; git add brain/b.md
bin/check-staged 2>/dev/null; check "banned list alone passes (the list is skipped)" 0 $?
echo 'a glorpwidget copy' >brain/note.md
out="$(bin/check-staged 2>&1)"; rc=$?
check "banned word in an untracked brain file fails" 1 "$rc"; contains "tree file named" "brain/note.md" "$out"; lacks "banned word not echoed" "glorpwidget" "$out"
rm brain/note.md; echo x >brain/glorpwidget.md
bin/check-staged 2>/dev/null; check "banned word in an untracked brain path fails" 1 $?
rm brain/glorpwidget.md
mkdir -p brain/sub/deeper; echo 'deep glorpwidget' >brain/sub/deeper/n.md
out="$(bin/check-staged 2>&1)"; rc=$?
check "banned word deep in the brain tree fails" 1 "$rc"; contains "deep file named" "brain/sub/deeper/n.md" "$out"
rm -r brain/sub
mkdir -p brain/archive; echo 'old glorpwidget notes' >brain/archive/old.md
bin/check-staged 2>/dev/null; check "brain/archive/ is not scanned" 0 $?
rm -r brain/archive
echo 'tracked clean' >brain/t.md; git add brain/t.md; git commit -qm "add t" --no-verify; git reset -q
echo 'now glorpwidget' >brain/t.md; git add brain/b.md
bin/check-staged 2>/dev/null; check "banned word in a tracked, unstaged brain file fails" 1 $?
git checkout -q -- brain/t.md
echo 'GLORPWIDGET' >brain/g.md; git add brain/g.md
out="$(bin/check-staged 2>&1)"; rc=$?
check "banned word in a staged file fails" 1 "$rc"; contains "staged file named" "brain/g.md" "$out"
git reset -q; rm brain/g.md; git checkout -q -- brain/b.md
printf 'Fix the thing\n\nfrom glorpwidget\n' >"$tmp/msg"
bin/check-staged --message "$tmp/msg" 2>/dev/null; check "banned word in the commit message fails" 1 $?
AGENT_KIT_BANNED_WORDS="$tmp/missing-banned-words" bin/check-staged --message "$tmp/msg" 2>/dev/null; check "no banned list, no scan" 0 $?
printf '# other\nSnazzleframe\n' >"$tmp/other-banned-words"; echo 'a snazzleframe copy' >brain/note.md
AGENT_KIT_BANNED_WORDS="$tmp/other-banned-words" bin/check-staged 2>/dev/null; check "AGENT_KIT_BANNED_WORDS replaces the list" 1 $?
rm brain/note.md
# The old location is not read.
mv brain/lint/banned-words.txt "$tmp/banned.saved"; mkdir -p brain-private/lint
printf 'Glorpwidget\n' >brain-private/lint/banned-words.txt; echo 'a glorpwidget copy' >brain/note.md
bin/check-staged 2>/dev/null; check "brain-private/lint/banned-words.txt is not read" 0 $?
rm -r brain-private brain/note.md; mv "$tmp/banned.saved" brain/lint/banned-words.txt
rm -r brain/lint; git reset -q; git checkout -q -- brain/b.md

# --message FILE: the commit message gets the same name scan.
printf 'Fix the thing\n\nAsked by zorblax-quint\n' >"$tmp/msg"
out="$(bin/check-staged --message "$tmp/msg" 2>&1)"; rc=$?
check "name in commit message fails" 1 "$rc"; contains "message named" "commit message" "$out"; lacks "message name not echoed" "zorblax" "$out"
printf 'Fix the thing\n\n# Please enter the commit message. zorblax quint\n' >"$tmp/msg"
bin/check-staged --message "$tmp/msg" 2>/dev/null; check "git comment lines are ignored" 0 $?
printf 'Fix the thing\n' >"$tmp/msg"
git rm -q --cached CHANGELOG.md 2>/dev/null; echo b >>kit/a.md 2>/dev/null; git add kit 2>/dev/null
bin/check-staged --message "$tmp/msg" 2>/dev/null; check "clean message passes, staged rules not rerun" 0 $?
bin/check-staged --message 2>/dev/null; check "--message without a file" "$EXIT_USAGE" $?
exit "$fails"
