#!/usr/bin/env bash
# kit/bin/landing/retire-worktree PATH: the one way kit scripts remove a worktree. It keeps the main folder, a locked worktree,
# one with uncommitted files, with files whose changes git was told to skip, or with another worktree inside (`kept PATH: REASON`,
# exit 1). Ignored files that exist only there do not keep it: each moves into the holding folder (kit/bin/stages/held) with its
# path inside the worktree, then `git worktree remove` runs; when git refuses, the files move back. The branch stays. Success
# prints `removed worktree PATH (BRANCH)` and nothing about held files. Every fixture lives in a made-up folder: HOME,
# AGENT_KIT_HELD and AGENT_KIT_SETTINGS point there.
source "$(dirname "$0")/../lib/lib.sh"
source "$src/tests/lib/held-lib.sh"
readonly EXIT_KEPT=1
readonly EXIT_PARTIAL=3
readonly READ_ONLY=555
readonly MAC_BASH_MAJOR=3
readonly SHIM_REFUSAL='fatal: refused by the test shim'
readonly SHIM_EXIT=128
readonly DAY_SECONDS=86400
readonly WANT_GENERIC_DAYS=3 WANT_KEEP_DAYS=30 SLEEP_SECONDS=4242 POLL=0.2
readonly DAYS_PAST_TEMP_LIMIT=4
readonly DAYS_BEFORE_WORKTREE_LIMIT=29
readonly DAYS_PAST_WORKTREE_LIMIT=31
rt="$src/kit/bin/landing/retire-worktree"
hd="$src/kit/bin/stages/held"
sw="$src/kit/bin/landing/sweep"
readonly SAY_HALF="sweep: a worktree was removed only in part: what is left is in"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export AGENT_KIT_HELD="$tmp/held" AGENT_KIT_SETTINGS="$tmp/settings.json"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
if [ -x /bin/bash ] && /bin/bash -c "[ \"\${BASH_VERSINFO[0]}\" = $MAC_BASH_MAJOR ]"; then
  mkdir -p "$tmp/bash3"; ln -s /bin/bash "$tmp/bash3/bash"; export PATH="$tmp/bash3:$PATH"
fi
same() { [ "$2" = "$3" ] || { echo "  $1: want [$2], got [$3]"; fails=$((fails+1)); }; }
exists() { [ -e "$2" ] || [ -L "$2" ] || { echo "  $1: $2 is gone"; fails=$((fails+1)); }; }
absent() { { [ ! -e "$2" ] && [ ! -L "$2" ]; } || { echo "  $1: $2 is still there"; fails=$((fails+1)); }; }
repo="$tmp/repo"
g() { git -C "$repo" "$@"; }
contains() { case "$3" in *"$2"*) ;; *) echo "  $1: output lacks '$2'"; fails=$((fails+1)) ;; esac; }
lacks() { case "$3" in *"$2"*) echo "  $1: output has '$2'"; fails=$((fails+1)) ;; esac; }
retire() { ( cd "$repo" && "$rt" "$@" 2>&1 ); }
listed() { [ -n "$(g worktree list --porcelain | grep -xF "worktree $1")" ]; }
wt() { echo "$tmp/wt-$1"; }
# mkwt NAME: branch feat/NAME with a worktree and one commit of its own.
mkwt() {
  g worktree add -q -b "feat/$1" "$(wt "$1")" develop; echo "$1" >"$(wt "$1")/item.txt"
  git -C "$(wt "$1")" add -A; git -C "$(wt "$1")" commit -q -m "work for $1"
}
# kept NAME REASON OUT RC: the worktree stays, with this reason, and nothing was held.
kept() {
  local held_n="$HELD_N_BEFORE"
  [ "$4" = "$EXIT_KEPT" ] || { echo "  $1: expected exit $EXIT_KEPT, got $4"; fails=$((fails+1)); }
  same "$1: one line" "kept $(wt "$1"): $2" "$3"
  exists "$1: the worktree" "$(wt "$1")"; listed "$(wt "$1")" || { echo "  $1: git does not list it"; fails=$((fails+1)); }
  same "$1: nothing held" "$held_n" "$(held_count)"
  g show-ref -q --verify "refs/heads/feat/$1" || { echo "  $1: the branch is gone"; fails=$((fails+1)); }
}
gone() {   # gone NAME OUT RC: removed, with the one line and nothing about held files
  [ "$3" = 0 ] || { echo "  $1: expected exit 0, got $3"; fails=$((fails+1)); }
  same "$1: the line" "removed worktree $(wt "$1") (feat/$1)" "$2"
  absent "$1: the worktree" "$(wt "$1")"; ! listed "$(wt "$1")" || { echo "  $1: git still lists it"; fails=$((fails+1)); }
  g show-ref -q --verify "refs/heads/feat/$1" || { echo "  $1: the branch is gone"; fails=$((fails+1)); }
}

[ -x "$rt" ] || { echo "  $rt is not an executable file"; exit 1; }
git init -q -b main "$repo"; g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
printf '.env\n.env.*\nprivate/\n*.key\nnode_modules/\n.derived/\n.export/\n.astro/\n.wrangler/\n.vercel/\n.expo/\n*.log\n' >"$repo/.gitignore"
echo base >"$repo/base.txt"; g add -A; g commit -q -m C0; g branch develop; g checkout -q develop

# --- a clean worktree goes, the branch stays ------------------------------------------------------------------------------------------------
mkwt clean; HELD_N_BEFORE="$(held_count)"
out="$(retire "$(wt clean)")"; rc=$?; gone clean "$out" "$rc"; same "clean: nothing held" "$HELD_N_BEFORE" "$(held_count)"
# the worktree of a detached HEAD
g worktree add -q --detach "$(wt det)" develop
out="$(retire "$(wt det)")"; rc=$?; check "detached HEAD" 0 "$rc"; same "detached: the line" "removed worktree $(wt det) (detached)" "$out"; absent "detached: the worktree" "$(wt det)"

# --- what it keeps -------------------------------------------------------------------------------------------------------------------------
out="$(retire "$repo")"; rc=$?; check "the main folder" "$EXIT_KEPT" "$rc"; same "main folder: the line starts with kept" "kept $repo:" "${out%%:*}:"
exists "the main folder" "$repo/.git"
mkwt locked; g worktree lock "$(wt locked)"; HELD_N_BEFORE="$(held_count)"
out="$(retire "$(wt locked)")"; rc=$?; kept locked "locked" "$out" "$rc"; g worktree unlock "$(wt locked)"
mkwt dirty; echo more >>"$(wt dirty)/item.txt"; echo secret >"$(wt dirty)/.env"; HELD_N_BEFORE="$(held_count)"
out="$(retire "$(wt dirty)")"; rc=$?; kept dirty "uncommitted files" "$out" "$rc"
same "dirty: the edit stays" "$(printf '%s\n%s' dirty more)" "$(cat "$(wt dirty)/item.txt")"; same "dirty: its ignored .env is not moved" secret "$(cat "$(wt dirty)/.env")"
mkwt untracked; echo new >"$(wt untracked)/new.txt"; HELD_N_BEFORE="$(held_count)"
out="$(retire "$(wt untracked)")"; rc=$?; kept untracked "uncommitted files" "$out" "$rc"; exists "untracked: the file" "$(wt untracked)/new.txt"
mkwt hidden; git -C "$(wt hidden)" update-index --assume-unchanged base.txt; echo mine >"$(wt hidden)/base.txt"; HELD_N_BEFORE="$(held_count)"
out="$(retire "$(wt hidden)")"; rc=$?; kept hidden "files whose changes git was told to skip" "$out" "$rc"; same "hidden: the edit stays" mine "$(cat "$(wt hidden)/base.txt")"
mkwt parent; g worktree add -q -b inner-x "$(wt parent)/node_modules/inner" develop; HELD_N_BEFORE="$(held_count)"
out="$(retire "$(wt parent)")"; rc=$?; kept parent "another worktree is inside it" "$out" "$rc"; exists "parent: the inner worktree" "$(wt parent)/node_modules/inner/base.txt"

# --- ignored files that are only there are held, one entry each, and the worktree goes ---------------------------------------------------------
mkwt ign; mkdir -p "$(wt ign)/private/deep" "$(wt ign)/config"
echo KEY=1 >"$(wt ign)/.env"; echo LOCAL=two >"$(wt ign)/.env.local"; echo note >"$(wt ign)/private/deep/a.md"; echo pem >"$(wt ign)/config/id.key"
HELD_N_BEFORE="$(held_count)"
out="$(retire "$(wt ign)")"; rc=$?; gone ign "$out" "$rc"
held_has "ign: .env" "$(wt ign)/.env" KEY=1; held_has "ign: .env.local" "$(wt ign)/.env.local" LOCAL=two
held_has "ign: a private note" "$(wt ign)/private/deep/a.md" note; held_has "ign: a key in a folder" "$(wt ign)/config/id.key" pem
# `held list` names the path, so the file can be put back with its id.
env_id="$("$hd" list | awk -F'\t' -v p="$(wt ign)/.env" '$3 == p { print $1 }')"
[ -n "$env_id" ] || { echo "  ign: held list has no line for $(wt ign)/.env"; fails=$((fails+1)); }
mkdir -p "$(wt ign)"; "$hd" restore "$env_id" >/dev/null 2>&1; same "ign: .env restored with its path" KEY=1 "$(cat "$(wt ign)/.env" 2>/dev/null)"
rm -rf "$(wt ign)"

# --- build output, logs, links and copies of the main folder's files are not held ---------------------------------------------------------------
echo KEY=1 >"$repo/.env"
mkwt out; w="$(wt out)"
for d in node_modules .derived .export .astro .vercel .expo; do mkdir -p "$w/$d/x"; echo gen >"$w/$d/x/f"; done
echo log >"$w/run.log"; cp "$repo/.env" "$w/.env"
mkdir -p "$repo/private"; echo n >"$repo/private/n.md"; mkdir -p "$w/private"; cp "$repo/private/n.md" "$w/private/n.md"
mkwt link; ln -s "$repo/.env" "$(wt link)/.env"
HELD_N_BEFORE="$(held_count)"
out="$(retire "$w")"; rc=$?; gone out "$out" "$rc"; same "output: nothing held" "$HELD_N_BEFORE" "$(held_count)"
out="$(retire "$(wt link)")"; rc=$?; gone link "$out" "$rc"; same "a link to the main folder's file: nothing held" "$HELD_N_BEFORE" "$(held_count)"
exists "the main folder's .env" "$repo/.env"
rm -f "$repo/.env"; rm -rf "$repo/private"

# --- names that builds and people both use are held, for a short time; a tagged cache is not -------------------------------------------------------
days_of() { local p; p="$(held_find "$1")" && cat "$(dirname "$p")/.keep-days"; }
printf 'dist/\nbuild/*.key\ntarget/\nout/\ncoverage/\n' >>"$repo/.git/info/exclude"
mkwt generic; w="$(wt generic)"; mkdir -p "$w/dist" "$w/build" "$w/target" "$w/private/build" "$w/coverage"
echo site >"$w/dist/report.pdf"; echo t >"$w/build/tracked"; git -C "$w" add build/tracked; git -C "$w" commit -q -m build; echo pem >"$w/build/sign.key"
printf 'Signature: 8a477f597d28d172789f06886806bc55\n' >"$w/target/CACHEDIR.TAG"; echo o >"$w/target/bin"; echo note >"$w/private/build/n.md"
git -C "$w/coverage" init -q; echo c >"$w/coverage/c"
mkdir -p "$w/.wrangler/state"; echo rows >"$w/.wrangler/state/db.sqlite"
out="$(retire "$w")"; rc=$?; gone generic "$out" "$rc"
held_has "generic: a file in dist" "$w/dist/report.pdf" site; same "generic: dist waits 3 days" "$WANT_GENERIC_DAYS" "$(days_of "$w/dist")"
held_has "generic: a key in a tracked build folder" "$w/build/sign.key" pem; same "generic: the key waits 30 days" "$WANT_KEEP_DAYS" "$(days_of "$w/build/sign.key")"
held_has "generic: a note below private/build" "$w/private/build/n.md" note; held_has "generic: a repository under an output name" "$w/coverage/c" c
held_has "generic: a local database in .wrangler" "$w/.wrangler/state/db.sqlite" rows; same "generic: .wrangler waits 3 days" "$WANT_GENERIC_DAYS" "$(days_of "$w/.wrangler")"
! held_find "$w/target" >/dev/null || { echo "  generic: a tagged cache was held"; fails=$((fails+1)); }

# --- an unfinished rebase, a copy, submodules, a process, the holding folder inside: it stays --------------------------------------------------------
mkwt rebasing; w="$(wt rebasing)"; echo wip >>"$w/item.txt"
GIT_SEQUENCE_EDITOR='sh -c "echo break >\$0"' git -C "$w" -c rebase.autoStash=true rebase -i HEAD~1 >/dev/null 2>&1; HELD_N_BEFORE="$(held_count)"
out="$(retire "$w")"; rc=$?; kept rebasing "a rebase, merge or bisect is not finished there" "$out" "$rc"; exists "rebasing: the autostash" "$repo/.git/worktrees/wt-rebasing/rebase-merge/autostash"
mkwt orig; cp -R "$(wt orig)" "$tmp/copy"; echo s >"$tmp/copy/.env"; HELD_N_BEFORE="$(held_count)"
out="$(retire "$tmp/copy")"; rc=$?; check "a copy" "$EXIT_KEPT" "$rc"; exists "a copy stays" "$tmp/copy/.env"; same "a copy: nothing held" "$HELD_N_BEFORE" "$(held_count)"
listed "$(wt orig)" || { echo "  a copy: the original is not listed"; fails=$((fails+1)); }
mkwt sub; git -c protocol.file.allow=always -C "$(wt sub)" submodule --quiet add "$repo" lib 2>/dev/null; git -C "$(wt sub)" commit -q -m sub; HELD_N_BEFORE="$(held_count)"
out="$(retire "$(wt sub)")"; rc=$?; kept sub "it has submodules" "$out" "$rc"
mkwt used; ( cd "$(wt used)" && exec sleep "$SLEEP_SECONDS" ) & holder=$!; HELD_N_BEFORE="$(held_count)"
until lsof -a -p "$holder" -d cwd -Fn 2>/dev/null | grep -qF "$(wt used)"; do sleep "$POLL"; done
out="$(retire --unused "$(wt used)")"; rc=$?; kept used "in use by process $holder" "$out" "$rc"
kill "$holder"; wait "$holder" 2>/dev/null; out="$(retire --unused "$(wt used)")"; rc=$?; gone used "$out" "$rc"
mkwt holds; mkdir -p "$(wt holds)/node_modules/held"
out="$(AGENT_KIT_HELD="$(wt holds)/node_modules/held" retire "$(wt holds)")"; rc=$?; check "the holding folder is inside" "$EXIT_KEPT" "$rc"; exists "the holding folder inside" "$(wt holds)/node_modules/held"

# --- a removal that fails half way still leaves a name for a lone commit ------------------------------------------------------------------------------
g worktree add -q --detach "$(wt "half one")" develop; w="$(wt "half one")"; echo l >"$w/lone"; git -C "$w" add lone; git -C "$w" commit -q -m lone; lone="$(git -C "$w" rev-parse HEAD)"
# git as it behaves when it cannot delete something: most files and its entry for the worktree are gone, the rest stays.
mkdir -p "$tmp/halfshim"; real_git="$(command -v git)"
cat >"$tmp/halfshim/git" <<SHIM
#!/usr/bin/env bash
case " \$* " in
  *" worktree remove "*)
    for last in "\$@"; do :; done
    admin="\$("$real_git" -C "\$last" rev-parse --absolute-git-dir)"
    rm -rf "\$last/.git" "\$last/base.txt" "\$admin"
    echo "$SHIM_REFUSAL" >&2; exit $SHIM_EXIT ;;
esac
exec "$real_git" "\$@"
SHIM
chmod +x "$tmp/halfshim/git"
out="$( cd "$repo" && PATH="$tmp/halfshim:$PATH" "$rt" "$w" 2>&1 )"; rc=$?; check "half removed" "$EXIT_PARTIAL" "$rc"
contains "half removed: says what is left and where" "What is left is in $w" "$out"
contains "half removed: says no clean-up finds it" "no later clean-up finds it" "$out"
exists "half removed: the rest stays" "$w/lone"
[ -n "$(g for-each-ref --contains "$lone")" ] || { echo "  half removed: no ref has the lone commit"; fails=$((fails+1)); }
# a caller may drop that line, so every later sweep says it again while the folder is there
for how in "" --landed "--landed --dry-run"; do
  out="$( cd "$repo" && "$sw" $how 2>&1 )"; contains "half removed: sweep [$how] says it again" "$SAY_HALF $w," "$out"
done
rm -rf "$w"; out="$( cd "$repo" && "$sw" 2>&1 )"; lacks "half removed: silent once the folder is gone" "$SAY_HALF" "$out"

# --- a folder that cannot be read keeps the worktree: git would drop its entry and leave that folder ---------------------------------------------
readonly UNREADABLE=000 SAY_UNREADABLE="it has a folder that cannot be read"
mkwt blind; HELD_N_BEFORE="$(held_count)"; w="$(wt blind)"; mkdir -p "$w/dark"; echo d >"$w/dark/d"; chmod "$UNREADABLE" "$w/dark"
out="$(retire "$w")"; rc=$?; kept blind "$SAY_UNREADABLE" "$out" "$rc"
chmod u+rwx "$w/dark"; exists "blind: its file stays" "$w/dark/d"

# --- an ignored file written while the others move keeps the worktree ----------------------------------------------------------------------------------
mkwt race; echo one >"$(wt race)/.env"; mkdir -p "$tmp/raceshim"
printf '#!/bin/sh\n"%s" "$@"; rc=$?\ncase "$*" in *--ignored*) echo late >"%s/late.key" ;; esac\nexit $rc\n' "$(command -v git)" "$(wt race)" >"$tmp/raceshim/git"; chmod +x "$tmp/raceshim/git"
HELD_N_BEFORE="$(held_count)"
out="$( cd "$repo" && PATH="$tmp/raceshim:$PATH" "$rt" "$(wt race)" 2>&1 )"; rc=$?; kept race "its ignored files change while it is checked" "$out" "$rc"
same "race: the .env is back" one "$(cat "$(wt race)/.env" 2>/dev/null)"; same "race: the late file stays" late "$(cat "$(wt race)/late.key" 2>/dev/null)"

# --- a path with spaces --------------------------------------------------------------------------------------------------------------------------
g worktree add -q -b "feat/sp" "$tmp/wt with space" develop; echo s >"$tmp/wt with space/.env"
out="$(retire "$tmp/wt with space")"; rc=$?; check "a path with spaces" 0 "$rc"; same "spaces: the line" "removed worktree $tmp/wt with space (feat/sp)" "$out"
absent "spaces: the worktree" "$tmp/wt with space"; held_has "spaces: the .env" "$tmp/wt with space/.env" s

# --- what a worktree gave up is held for the long limit, not 3 ---------------------------------------------------------------------------------------
# entry_of ORIGINAL: the id of the held entry whose `from` is ORIGINAL. aged ID DAYS: that entry renamed so it is DAYS old; prints the new id.
entry_of() { "$hd" list | awk -F'\t' -v p="$1" '$3 == p { print $1; exit }'; }
aged() { local new; new="$(( $(date +%s) - $2 * DAY_SECONDS ))-${1#*-}"; mv "$AGENT_KIT_HELD/$1" "$AGENT_KIT_HELD/$new"; echo "$new"; }
mkwt longhold; echo KEEP=long >"$(wt longhold)/.env"; mkdir -p "$(wt longhold)/private"; echo nlong >"$(wt longhold)/private/n.md"
out="$(retire "$(wt longhold)")"; rc=$?; gone longhold "$out" "$rc"
e1="$(entry_of "$(wt longhold)/.env")"; e2="$(entry_of "$(wt longhold)/private")"; [ -n "$e2" ] || e2="$(entry_of "$(wt longhold)/private/n.md")"
{ [ -n "$e1" ] && [ -n "$e2" ]; } || { echo "  longhold: no held entry for the .env or the note"; fails=$((fails+1)); }
mkdir -p "$tmp/tempstuff"; echo t >"$tmp/tempstuff/f"; t1="$("$hd" put "$tmp/tempstuff/f")"
e1="$(aged "$e1" "$DAYS_PAST_TEMP_LIMIT")"; e2="$(aged "$e2" "$DAYS_PAST_TEMP_LIMIT")"; t1="$(aged "$t1" "$DAYS_PAST_TEMP_LIMIT")"
"$hd" purge
exists "longhold: the .env entry survives day 4" "$AGENT_KIT_HELD/$e1"; exists "longhold: the note entry survives day 4" "$AGENT_KIT_HELD/$e2"
absent "longhold: an entry from a temp folder is gone at day 4" "$AGENT_KIT_HELD/$t1"
held_has "longhold: the .env is still readable from the entry" "$(wt longhold)/.env" KEEP=long
e1="$(aged "$e1" "$DAYS_BEFORE_WORKTREE_LIMIT")"; e2="$(aged "$e2" "$DAYS_BEFORE_WORKTREE_LIMIT")"; "$hd" purge
exists "longhold: the entry survives day 29" "$AGENT_KIT_HELD/$e1"; exists "longhold: the note entry survives day 29" "$AGENT_KIT_HELD/$e2"
e1="$(aged "$e1" "$DAYS_PAST_WORKTREE_LIMIT")"; e2="$(aged "$e2" "$DAYS_PAST_WORKTREE_LIMIT")"; "$hd" purge
absent "longhold: the .env entry goes after the long limit" "$AGENT_KIT_HELD/$e1"; absent "longhold: the note entry goes after the long limit" "$AGENT_KIT_HELD/$e2"

# --- git refuses: the files move back --------------------------------------------------------------------------------------------------------------
mkwt refused; echo KEY=nine >"$(wt refused)/.env"; mkdir -p "$(wt refused)/private/x"; echo n >"$(wt refused)/private/x/n.md"
mkdir -p "$tmp/shim"; real_git="$(command -v git)"
printf '#!/bin/sh\nseen=0\nfor a in "$@"; do\n  if [ "$a" = worktree ]; then seen=1\n  elif [ "$seen" = 1 ] && [ "$a" = remove ]; then echo "%s" >&2; exit %s; fi\ndone\nexec "%s" "$@"\n' "$SHIM_REFUSAL" "$SHIM_EXIT" "$real_git" >"$tmp/shim/git"
chmod +x "$tmp/shim/git"
HELD_N_BEFORE="$(held_count)"
out="$( cd "$repo" && PATH="$tmp/shim:$PATH" "$rt" "$(wt refused)" 2>&1 )"; rc=$?
check "git refuses the removal" "$EXIT_KEPT" "$rc"
same "git refused: one line starting with kept" "kept $(wt refused):" "$(sed -n 1p <<<"$out" | cut -d: -f1):"; same "git refused: one line only" 1 "$(grep -c . <<<"$out")"
same "git refused: the .env is back" KEY=nine "$(cat "$(wt refused)/.env" 2>/dev/null)"; same "git refused: the note is back" n "$(cat "$(wt refused)/private/x/n.md" 2>/dev/null)"
same "git refused: nothing stays held" "$HELD_N_BEFORE" "$(held_count)"
listed "$(wt refused)" || { echo "  git refused: git does not list the worktree"; fails=$((fails+1)); }
[ -z "$(git -C "$(wt refused)" status --porcelain)" ] || { echo "  git refused: the worktree shows changes after the files came back"; fails=$((fails+1)); }
out="$(retire "$(wt refused)")"; rc=$?; gone refused "$out" "$rc"; held_has "after the shim is gone, the .env is held" "$(wt refused)/.env" KEY=nine

# --- read-only folders inside do not leave half a worktree behind -------------------------------------------------------------------------
mode_of() { ls -ld "$1" | cut -c1-10; }
mkwt ro; w="$(wt ro)"; mkdir -p "$w/scripts/lib/deep" "$tmp/ro-outside" "$w/node_modules/ro"
echo c >"$w/scripts/lib/deep/check.sh"; echo o >"$tmp/ro-outside/f"; ln -s "$tmp/ro-outside" "$w/scripts/outside"; echo n >"$w/node_modules/ro/x"
git -C "$w" add -A; git -C "$w" commit -q -m ro
chmod "$READ_ONLY" "$w/scripts/lib/deep" "$w/scripts/lib" "$w/scripts" "$w/node_modules/ro" "$tmp/ro-outside"
outside_mode="$(mode_of "$tmp/ro-outside")"; HELD_N_BEFORE="$(held_count)"
out="$(retire "$w")"; rc=$?; gone ro "$out" "$rc"
same "ro: a folder a link points to keeps its mode" "$outside_mode" "$(mode_of "$tmp/ro-outside")"; same "ro: and its file" o "$(cat "$tmp/ro-outside/f")"
chmod u+w "$tmp/ro-outside"
# an ignored file in a read-only folder is held as any other
mkwt roheld; w="$(wt roheld)"; mkdir -p "$w/conf"; echo c >"$w/conf/c"; git -C "$w" add -A; git -C "$w" commit -q -m c
echo KEY=ro >"$w/conf/.env"; chmod "$READ_ONLY" "$w/conf"; HELD_N_BEFORE="$(held_count)"
out="$(retire "$w")"; rc=$?; gone roheld "$out" "$rc"; held_has "roheld: its ignored file is held" "$w/conf/.env" KEY=ro
# a worktree that stays keeps its folders as they are
mkwt rokept; w="$(wt rokept)"; mkdir -p "$w/scripts"; echo c >"$w/scripts/c"; git -C "$w" add -A; git -C "$w" commit -q -m c; chmod "$READ_ONLY" "$w/scripts"; echo more >>"$w/item.txt"
before_mode="$(mode_of "$w/scripts")"; HELD_N_BEFORE="$(held_count)"
out="$(retire "$w")"; rc=$?; kept rokept "uncommitted files" "$out" "$rc"; same "rokept: the mode" "$before_mode" "$(mode_of "$w/scripts")"; chmod u+w "$w/scripts"

# --- the callers go through it ---------------------------------------------------------------------------------------------------------------------
for tool in landing/sweep landing/catch-up landing/auto-land stages/loop; do
  grep -qF 'retire-worktree' "$src/kit/bin/$tool" || { echo "  $tool does not call retire-worktree"; fails=$((fails+1)); }
  [ -z "$(grep -v '^[[:space:]]*#' "$src/kit/bin/$tool" | grep -E 'worktree remove ["$]')" ] || { echo "  $tool still runs git worktree remove itself"; fails=$((fails+1)); }
done
! grep -qF 'sweep-named' "$src/kit/bin/landing/sweep" || { echo "  sweep still names sweep-named.tsv"; fails=$((fails+1)); }
[ -n "$(sed '/^set /q' "$rt" | grep -F 'Usage: kit/bin/landing/retire-worktree')" ] || { echo "  retire-worktree: the header has no usage line"; fails=$((fails+1)); }
for doc in project-adapter new-machine; do
  grep -qF 'held' "$src/kit/docs/$doc.md" || { echo "  $doc.md does not mention the holding folder"; fails=$((fails+1)); }
done
grep -qF 'retire-worktree' "$src/kit/docs/project-adapter.md" || { echo "  project-adapter.md does not name retire-worktree"; fails=$((fails+1)); }

[ "$fails" = 0 ] && echo "retire-worktree: all tests pass"
exit "$fails"
