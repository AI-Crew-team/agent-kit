#!/usr/bin/env bash
# The `new` contract : trackers/file.sh and trackers/github.sh pass the same cases.
#   - the new item's id is the last line of stdout (github.sh prints the URL before it);
#   - with no argument the item has no size; with XS, S, M, L or XL it has that size, and `size <N>` prints it;
#   - its status is backlog;
#   - the title is the first line of stdin and the rest is the body; an empty title is exit 2 with nothing created;
#   - a size outside the five is exit 2 with nothing created.
# What only github.sh has (the gh call, labels, `new` before `setup-labels`) is in tracker-github.test.sh.
# Both adapters run in made-up repos; github.sh runs against the fake gh of tests/lib/lib.sh (a repository, issues and labels in
# $FAKE_GH_DIR). Nothing touches a real account.
#
# Interface this file fixes beyond the brief (test author's reading, so a builder may dispute it):
#   - an empty title and a bad size are refused before any gh call (the adapter's rule for every other refusal);
#   - `show <id>` of the new item has the title on its first line and the body below it (both adapters).
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT GH_REPO
fsh="$src/kit/templates/project/trackers/file.sh"
gsh="$src/kit/templates/project/trackers/github.sh"

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }   # is LABEL EXPECTED ACTUAL
holds() { local l="$1"; shift; "$@"; check "$l" 0 "$?"; }

[ -f "$fsh" ] && [ -f "$gsh" ] || { echo "  an adapter is missing: $fsh $gsh"; exit 1; }

bindir="$tmp/bin"; install_fake_gh "$bindir"
# github.sh reads who wrote an issue: here the signed-in account "me" wrote every one, and nobody edited it.
mv "$bindir/gh" "$bindir/gh-fake"
cat >"$bindir/gh" <<'GH'
#!/usr/bin/env bash
f="$FAKE_GH_DIR/issue-99.json"
if [ -f "$f" ]; then jq '. + {author: {login: "me"}, editor: null}' "$f" >"$f.tmp" && mv "$f.tmp" "$f"; fi
[ "$1" = api ] || exec "$(dirname "$0")/gh-fake" "$@"
filter=""; prev=""
for a in "$@"; do case "$prev" in --jq|-q) filter="$a" ;; esac; prev="$a"; done
case " $* " in
  *" graphql "*) jq '{data: {viewer: {login: "me"}, repository: {issue: .}}}' "$f" | jq -r "${filter:-.}" ;;
  *" user "*) jq -nc '{login: "me"}' | jq -r "${filter:-.}" ;;
esac
GH
chmod +x "$bindir/gh"
gd="$tmp/gd"; export FAKE_GH_DIR="$gd"
for r in frepo grepo; do
  git init -q -b develop "$tmp/$r"; git -C "$tmp/$r" config user.email t@example.com; git -C "$tmp/$r" config user.name t
  echo x >"$tmp/$r/x.txt"; git -C "$tmp/$r" add -A; git -C "$tmp/$r" commit -q -m first
done

# --- one adapter at a time: ad is "file" or "github" -------------------------------------------------------------------------
fresh() {   # an empty tracker
  rm -rf "$tmp/frepo/private" "$gd"; mkdir -p "$gd"; : >"$gd/calls"; printf '[]' >"$gd/issue-list.json"
}
adapter_run() {   # adapter_run STDINFILE ARGS...: sets OUT (stdout), ERR (stderr), RC
  local in="$1" script dir; shift
  case "$ad" in file) script="$fsh"; dir="$tmp/frepo" ;; github) script="$gsh"; dir="$tmp/grepo" ;; esac
  OUT="$(cd "$dir" && PATH="$bindir:$PATH" bash "$script" "$@" 2>"$tmp/err" <"$in")"; RC=$?
  ERR="$(cat "$tmp/err")"
}
created() {   # how many items exist
  case "$ad" in
    file) ls "$tmp/frepo/private/tracker/items" 2>/dev/null | wc -l | tr -d ' ' ;;
    github) [ -f "$gd/created" ] && wc -l <"$gd/created" | tr -d ' ' || echo 0 ;;
  esac
}
ngh() { [ -f "$gd/calls" ] && wc -l <"$gd/calls" | tr -d ' ' || echo 0; }
status_of() {   # status_of ID: the item's status
  case "$ad" in
    file) awk -v id="$1" '$1 == id { s = $2 } END { print s }' "$tmp/frepo/private/tracker/status.md" ;;
    github) jq -r '[.labels[].name | select(startswith("status:")) | sub("^status:"; "")] | join(",")' "$gd/issue-$1.json" 2>/dev/null ;;
  esac
}

nasty='Fix $(touch '"$tmp"'/pwned) and `touch '"$tmp"'/pwned2` with "double" and '"'single'"' quotes, ${HOME}, a \n and a \\ here; rm -rf /'
printf 'Export notes\n\nThe owner can export a note as PDF.\n%s\nLast line\n' "$nasty" >"$tmp/item.in"
printf 'Title only\n' >"$tmp/title-only.in"
printf '%s\n\nBody under a hostile title.\n' "$nasty" >"$tmp/nasty-title.in"

for ad in file github; do
  p="new ($ad)"

  # an item without a size
  fresh; adapter_run "$tmp/item.in" new; check "$p: no size" 0 "$RC"
  id="$(tail -n 1 <<<"$OUT")"
  holds "$p: the last line of stdout is an id" grep -qE '^[A-Za-z0-9][A-Za-z0-9._-]*$' <<<"$id"
  is "$p: one item created" 1 "$(created)"
  is "$p: its status is backlog" backlog "$(status_of "$id")"
  adapter_run /dev/null size "$id"; check "$p: no size, size exits 1" 1 "$RC"; is "$p: no size, size prints nothing" "" "$OUT"
  adapter_run /dev/null show "$id"; check "$p: show" 0 "$RC"
  is "$p: show has the title on its first line" "Export notes" "$(head -n 1 <<<"$OUT")"
  contains "$p: show has the body" "The owner can export a note as PDF." "$OUT"
  contains "$p: show has the last body line" "Last line" "$OUT"
  contains "$p: show keeps a shell-looking body line verbatim" "$nasty" "$OUT"
  hdr="$(awk '/^$/ { exit } { print }' <<<"$OUT")"
  holds "$p: show has an author line in the header" grep -q '^author: .' <<<"$hdr"
  is "$p: the header ends with written-by: owner" "written-by: owner" "$(tail -n 1 <<<"$hdr")"
  holds "$p: nothing in the body was run" [ ! -e "$tmp/pwned" -a ! -e "$tmp/pwned2" ]
  lacks "$p: the body is not in the title line" "The owner can export" "$(head -n 1 <<<"$OUT")"

  # an item with each size
  for sz in XS S M L XL; do
    fresh; adapter_run "$tmp/title-only.in" new "$sz"; check "$p: size $sz" 0 "$RC"
    id="$(tail -n 1 <<<"$OUT")"
    is "$p: size $sz: one item created" 1 "$(created)"
    is "$p: size $sz: its status is backlog" backlog "$(status_of "$id")"
    adapter_run /dev/null size "$id"; check "$p: size $sz: size exits 0" 0 "$RC"; is "$p: size $sz: size prints it" "$sz" "$OUT"
  done

  # a title with shell syntax in it is one title, run by nobody
  fresh; adapter_run "$tmp/nasty-title.in" new S; check "$p: a hostile title" 0 "$RC"
  id="$(tail -n 1 <<<"$OUT")"
  adapter_run /dev/null show "$id"
  is "$p: a hostile title is kept verbatim" "$nasty" "$(head -n 1 <<<"$OUT")"
  holds "$p: a hostile title was not run" [ ! -e "$tmp/pwned" -a ! -e "$tmp/pwned2" ]

  # an empty title: exit 2, nothing created
  printf '\nA body without a title.\n' >"$tmp/no-title.in"; printf '   \t\nBody.\n' >"$tmp/blank-title.in"; printf '\n' >"$tmp/newline.in"
  for inp in /dev/null "$tmp/newline.in" "$tmp/blank-title.in" "$tmp/no-title.in"; do
    for sz in "" S; do
      fresh; if [ -n "$sz" ]; then adapter_run "$inp" new "$sz"; else adapter_run "$inp" new; fi
      check "$p: empty title (${inp##*/}, size '${sz:-none}')" "$EXIT_USAGE" "$RC"
      is "$p: empty title (${inp##*/}, size '${sz:-none}'): nothing created" 0 "$(created)"
      is "$p: empty title (${inp##*/}, size '${sz:-none}'): no gh call" 0 "$([ "$ad" = github ] && ngh || echo 0)"
      holds "$p: empty title (${inp##*/}): a message on stderr" [ -n "$ERR" ]
      contains "$p: empty title (${inp##*/}): the message names the title" "title" "$(tr 'A-Z' 'a-z' <<<"$ERR")"
    done
  done

  # a size outside the five: exit 2, nothing created
  for bad in XXL xs s Medium 0 -1 "M L" 'M;touch' '$(touch '"$tmp"'/pwned3)'; do
    fresh; adapter_run "$tmp/title-only.in" new "$bad"; check "$p: bad size '$bad'" "$EXIT_USAGE" "$RC"
    is "$p: bad size '$bad': nothing created" 0 "$(created)"
    is "$p: bad size '$bad': no gh call" 0 "$([ "$ad" = github ] && ngh || echo 0)"
    holds "$p: bad size '$bad': a message on stderr" [ -n "$ERR" ]
    contains "$p: bad size '$bad': the message names the size" "size" "$(tr 'A-Z' 'a-z' <<<"$ERR")"
    case "$bad" in *[!A-Za-z0-9-]*) ;; *) contains "$p: bad size '$bad': the message names the size given" "$bad" "$ERR" ;; esac
  done
  holds "$p: a bad size was never run" [ ! -e "$tmp/pwned3" ]

  # a refusal leaves a good item filed before it alone
  fresh; adapter_run "$tmp/title-only.in" new M; adapter_run "$tmp/title-only.in" new XXL
  is "$p: a refused call does not undo an earlier item" 1 "$(created)"
done

# the stub a project fills in says which two lines its `show` must print
tsh="$src/kit/templates/project/trackers/template.sh"
for line in 'author:' 'written-by:' 'owner' 'unknown'; do
  holds "template.sh documents '$line'" grep -q -- "$line" "$tsh"
done

[ "$fails" -eq 0 ] || exit 1   # not `exit "$fails"`: 256 failures would wrap to a pass
exit 0
