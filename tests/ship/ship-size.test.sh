#!/usr/bin/env bash
# Sizes in the ship commands: what kit/docs/ship-workflow.md says, the size rule's one home in kit/docs/stages.md and who
# points at it, then the routes of kit/bin/ship/item-size on a fixture project with the default file tracker. Text checks
# match key tokens, not whole sentences. No network, everything is in a mktemp folder.
# reads: kit/docs kit/bin/ship kit/bin/stages
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1
readonly GAP=200 GAP_SHORT=80
readonly EXIT_OK=0 EXIT_REFUSED=1 EXIT_NO_SIZE=3 EXIT_AGENT=4
doc=kit/docs/ship-workflow.md
stages=kit/docs/stages.md
planning=kit/skills/planning/SKILL.md
adapter_doc=kit/docs/project-adapter.md
bad() { echo "  $1"; fails=$((fails+1)); }
has() { grep -Eiq -- "$2" <<<"$3" || bad "$1: no match for /$2/"; }
hasnt() { ! grep -Eiq -- "$2" <<<"$3" || bad "$1: still matches /$2/"; }
flat() { tr '\n' ' ' <"$1" 2>/dev/null | tr -s ' \t'; }

# --- the ship procedure ------------------------------------------------------------------------------------------------
D="$(flat "$doc")"
hasnt "doc: 'any size goes' is gone" 'any size goes' "$D"
hasnt "doc: 'no size gate' for a flow project's item is gone" 'fast track has no size gate' "$D"
hasnt "doc: the old two-source size sentence is gone" 'else `tracker\.size`' "$D"
has "doc: an item's size comes from item-size" 'size[^.]{0,'"$GAP"'}item-size|item-size[^.]{0,'"$GAP"'}size' "$D"
has "doc: runs item-size N --route" 'item-size <?N>? --route' "$D"
has "doc: exit 0 builds" 'exit (code )?0[^.]{0,'"$GAP_SHORT"'}build' "$D"
has "doc: exit 1 stops with its line" 'exit (code )?1[^.]{0,'"$GAP_SHORT"'}stop' "$D"
has "doc: exit 3 estimates by the rule" 'exit (code )?3.{0,'"$GAP"'}estimat' "$D"
has "doc: the estimate is written with --estimate" 'item-size[^`]{0,'"$GAP_SHORT"'}--estimate|`--estimate' "$D"
has "doc: the rule's home" 'Estimating a size' "$D"
has "doc: the estimate is in the report" 'estimat.{0,'"$GAP"'}report|report.{0,'"$GAP"'}estimat' "$D"
has "doc: then --route again" '--route`? again|again.{0,'"$GAP_SHORT"'}--route|rerun.{0,'"$GAP_SHORT"'}--route' "$D"
has "doc: text not enough to tell is a blocker" 'not enough.{0,'"$GAP"'}(blocker|ask)' "$D"
has "doc: exit 4 reads the size and passes it" 'exit (code )?4.{0,'"$GAP"'}--tracker-size' "$D"
has "doc: a description with no item id is estimated" '(no item id|without an item id|description).{0,'"$GAP"'}estimat' "$D"
has "doc: M or above without an id stops for /idea and /planning" 'M or (above|larger|up).{0,'"$GAP"'}/idea.{0,'"$GAP_SHORT"'}/planning' "$D"
has "doc: a plan file gets no estimate" 'plan[^.]{0,'"$GAP"'}no estimate|no estimate[^.]{0,'"$GAP"'}plan' "$D"
has "doc: no size gate without agent-kit.json" 'agent-kit\.json.{0,'"$GAP"'}no size gate|no size gate.{0,'"$GAP"'}agent-kit\.json' "$D"

# --- the rule's one home, and who points at it ---------------------------------------------------------------------------
rule="$(awk '/^## Estimating a size/ { f = 1; next } f && /^## / { exit } f' "$stages" | tr '\n' ' ')"
[ -n "$rule" ] || bad "stages.md has no '## Estimating a size' section"
has "rule: XS to XL" 'XS.{0,'"$GAP_SHORT"'}XL' "$rule"
has "rule: the size table" 'table' "$rule"
has "rule: a project's own sizes win" 'AGENTS\.md' "$rule"
has "rule: enough information tells one vertical change from several" 'vertical' "$rule"
has "rule: says what changes and where" 'what changes.{0,'"$GAP_SHORT"'}where' "$rule"
has "rule: how an estimate is written" 'size M: <(one )?reason>' "$rule"
for f in kit/skills/idea/SKILL.md "$doc" "$planning"; do
  has "$f points at the rule" 'Estimating a size' "$(flat "$f")"
  hasnt "$f does not repeat the rule's example" 'tell one vertical change from several' "$(flat "$f")"
done

P="$(flat "$planning")"
has "planning: shows Size estimate: as the proposal" 'Size estimate:.{0,'"$GAP"'}propos|propos.{0,'"$GAP"'}Size estimate:' "$P"
has "planning: the owner confirms it before Size: is written" 'Size estimate:.{0,'"$GAP"'}confirm|confirm.{0,'"$GAP"'}Size estimate:' "$P"

row="$(grep -E '^\| `item\.md`' "$stages")"
has "stages: the item.md row names Size estimate: and who writes it" 'Size estimate:' "$row"
line="$(grep -i 'estimate' "$stages" | grep -i 'confirmed' | grep -Ei 'never|not' | grep -F 'round-limit' | grep -F 'next-step' | grep -F '/build')"
[ -n "$line" ] || bad "stages.md has no line saying /build, next-step and round-limit never read an estimate as confirmed"
has "project-adapter: the tracker.size row names item-size" 'item-size' "$(grep -E '^\| `tracker\.size`' "$adapter_doc")"
has "kit/README.md names item-size" 'item-size' "$(flat kit/README.md)"

# --- the routes on a fixture project with the file tracker ---------------------------------------------------------------
tmp="$(mktemp -d)" || exit 1; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
tool="$src/kit/bin/ship/item-size"
repo="$tmp/repo"; mkdir -p "$repo/scripts"
git init -q -b main "$repo"
cp "$src/kit/templates/project/trackers/file.sh" "$repo/scripts/tracker.sh"
jq -n '{tracker: {size: "bash scripts/tracker.sh size <N>", new: "bash scripts/tracker.sh new"}}' >"$repo/agent-kit.json"

new_item() {   # new_item TITLE [SIZE]: file it with the tracker, make its handoff folder, print the id
  local title="$1" id; shift
  id="$(cd "$repo" && printf '%s\nbody\n' "$title" | bash scripts/tracker.sh new "$@")" || return 1
  mkdir -p "$repo/private/features/$id-thing"
  printf 'Title: %s\n' "$title" >"$repo/private/features/$id-thing/item.md"
  printf '%s\n' "$id"
}
size_in_tracker() {   # size_in_tracker ID SIZE: the owner sets the size in the file tracker
  local f="$repo/private/tracker/items/$1.md"
  awk -v line="Size: $2" 'NR == 1 { print; print line; next } { print }' "$f" >"$f.new" && mv "$f.new" "$f"
}
run() { out="$(cd "$repo" && "$tool" "$@" 2>&1 </dev/null)"; rc=$?; }
says() {   # says LABEL EXIT LINE
  check "$1" "$2" "$rc"
  [ "$out" = "$3" ] || bad "$1: expected '$3', got '$out'"
}

small="$(new_item 'a small thing')"
run "$small" --route; says "unsized item has no size" "$EXIT_NO_SIZE" "size: #$small has no size"
run "$small" --estimate S --reason 'one small change'; check "estimate S" "$EXIT_OK" "$rc"
run "$small" --route; says "unsized item estimated S builds" "$EXIT_OK" "build: #$small is S (estimate)"

medium="$(new_item 'a medium thing')"
run "$medium" --estimate M --reason 'several slices'; check "estimate M" "$EXIT_OK" "$rc"
run "$medium" --route; says "estimated M stops" "$EXIT_REFUSED" "plan: #$medium is M (estimate) and has no slices. Run /planning $medium first."
size_in_tracker "$medium" S
run "$medium" --route; says "the tracker then set to S makes the rerun go on" "$EXIT_OK" "build: #$medium is S (tracker)"

big="$(new_item 'a big thing' XL)"
run "$big" --route; check "XL from the file tracker stops" "$EXIT_REFUSED" "$rc"
contains "XL names the size" "plan: #$big is XL." "$out"

jq -n '{tracker: {size: "agent: ask the tracker about <N>"}}' >"$repo/agent-kit.json"
run "$small" --route; check "an agent: size is the session's to read" "$EXIT_AGENT" "$rc"
run "$small" --route --tracker-size XS; says "and passing it builds" "$EXIT_OK" "build: #$small is XS (tracker)"

exit "$((fails > 0))"
