#!/usr/bin/env bash
# kit/bin/stages/autoloop-on [--in-loop] N: prints `on` (exit 0) or `off` (exit 1) for item N. The last `Autoloop:` line
# of the item's item.md wins (the word after the colon, any case); without one, the adapter key `autoloop` decides (`true` or
# "on" is on; false, "off", any other value, a missing key and no adapter are off). `--in-loop` is on only when the environment
# variable AGENT_KIT_LOOP is 1 as well. Exit 2: a usage error, or an id with characters other than letters, digits, `.`, `_`, `-`.
# Fixture repo, folders and adapters are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly CHECKSUM_BITS=256
readonly EXIT_USAGE=2
readonly SHIFT_ANSWER_ARGS=3
readonly ITEM=7
readonly ITEM_LOOP=8
readonly ITEM_LAST=9
readonly ITEM_MISSING=99
readonly ITEM_LONG=70
readonly ITEM_DOTTED=7.1
readonly ID_DECIMAL=1.2
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_LOOP
ao="$src/kit/bin/stages/autoloop-on"

repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
echo one >"$repo/f"; git -C "$repo" add f; git -C "$repo" commit -q -m first
feat="$repo/private/features"; mkdir -p "$feat"
adapter="$tmp/agent-kit.json"; export AGENT_KIT_PROJECT="$adapter"

run() { out="$( cd "${DIR:-$repo}" && "$ao" "$@" 2>&1 )"; rc=$?; }
item() { mkdir -p "$feat/$1"; printf '%b' "$2" >"$feat/$1/item.md"; }   # item FOLDER CONTENT (printf %b)
answer() {   # answer LABEL WANT-EXIT WANT-OUT ARGS...
  local l="$1" wantrc="$2" want="$3"; shift "$SHIFT_ANSWER_ARGS"
  run "$@"; check "$l" "$wantrc" "$rc"
  [ "$out" = "$want" ] || { echo "  $l: printed '$out', want '$want'"; fails=$((fails+1)); }
}

# Red until the tool exists: stop here rather than print a failure for every check below.
[ -x "$ao" ] || { echo "  kit/bin/stages/autoloop-on is missing or not executable"; exit 1; }

# --- item.md decides -----------------------------------------------------------------------------------------------------------
printf '{"check": "true"}\n' >"$adapter"
item 7-x 'Title: A thing\nSize: S (owner)\nAutoloop: on (owner, /planning, 2026-12-13)\n'
answer "item.md on" 0 on "$ITEM"
item 7-x 'Title: A thing\nAutoloop: off (owner, /planning, 2026-12-13)\n'
answer "item.md off" 1 off "$ITEM"
item 7-x 'Autoloop: ON (owner, /planning, 2026-12-13)\n'
answer "item.md ON in capitals" 0 on "$ITEM"
item 7-x 'Autoloop: On (owner, /planning, 2026-12-13)\n'
answer "item.md On" 0 on "$ITEM"
item 7-x 'Autoloop: OFF (owner, /planning, 2026-12-13)\n'
answer "item.md OFF in capitals" 1 off "$ITEM"
item 7-x 'Autoloop: Off\n'
answer "item.md Off with no parentheses" 1 off "$ITEM"
item 7-x 'Autoloop: on\n'
answer "item.md on with no parentheses" 0 on "$ITEM"
item 7-x 'Autoloop: off (owner, /planning, 2026-12-12)\nAutoloop: on (owner, /planning, 2026-12-13)\n'
answer "the last line wins: off then on" 0 on "$ITEM"
item 7-x 'Autoloop: on (owner, /planning, 2026-12-12)\nAutoloop: off (owner, /planning, 2026-12-13)\n'
answer "the last line wins: on then off" 1 off "$ITEM"
item 7-x 'Autoloop: on (owner, /planning, 2026-12-12)\nTitle: later lines are not Autoloop lines\nSize: S\n'
answer "other lines after it do not matter" 0 on "$ITEM"
item 7-x 'Autoloop: off (owner, /planning, 2026-12-12)\r\nAutoloop: ON (owner, /planning, 2026-12-13)\r\n'
answer "CRLF line endings" 0 on "$ITEM"

# item.md beats the adapter, both ways
printf '{"autoloop": true}\n' >"$adapter"
item 7-x 'Autoloop: off (owner, /planning, 2026-12-13)\n'
answer "item.md off beats adapter true" 1 off "$ITEM"
printf '{"autoloop": false}\n' >"$adapter"
item 7-x 'Autoloop: on (owner, /planning, 2026-12-13)\n'
answer "item.md on beats adapter false" 0 on "$ITEM"
rm -f "$adapter"; unset AGENT_KIT_PROJECT
item 7-x 'Autoloop: on (owner, /planning, 2026-12-13)\n'
answer "item.md on with no adapter at all" 0 on "$ITEM"
export AGENT_KIT_PROJECT="$adapter"

# --- the adapter key decides when item.md has no Autoloop line -------------------------------------------------------------------------
item 7-x 'Title: A thing\nSize: S (owner)\nMutation: off (owner, /planning, 2026-12-13)\n'
for pair in 'true:0:on' '"on":0:on' 'false:1:off' '"off":1:off' '"yes":1:off' '1:1:off' '0:1:off' 'null:1:off' '[]:1:off' '{}:1:off' '"":1:off'; do
  val="${pair%%:*}"; rest="${pair#*:}"; wantrc="${rest%%:*}"; want="${rest#*:}"
  printf '{"autoloop": %s}\n' "$val" >"$adapter"
  answer "adapter autoloop $val" "$wantrc" "$want" "$ITEM"
done
printf '{"check": "true"}\n' >"$adapter"
answer "adapter without the key" 1 off "$ITEM"
printf '{"autoloop": true}\n' >"$adapter"
item 7-x 'Title: only\n'
answer "item.md without an Autoloop line, adapter true" 0 on "$ITEM"
rm -f "$feat/7-x/item.md"
answer "no item.md, adapter true" 0 on "$ITEM"
printf '{"autoloop": false}\n' >"$adapter"
answer "no item.md, adapter false" 1 off "$ITEM"
rm -f "$adapter"; unset AGENT_KIT_PROJECT
answer "no item.md, no adapter" 1 off "$ITEM"
export AGENT_KIT_PROJECT="$adapter"

# no handoff folder at all: the adapter decides
printf '{"autoloop": true}\n' >"$adapter"
answer "no handoff folder, adapter true" 0 on "$ITEM_MISSING"
printf '{"autoloop": false}\n' >"$adapter"
answer "no handoff folder, adapter false" 1 off "$ITEM_MISSING"
printf '{"check": "true"}\n' >"$adapter"
answer "no handoff folder, no key" 1 off "$ITEM_MISSING"
rm -rf "$feat/7-x"
printf '{"autoloop": true}\n' >"$adapter"
answer "the folder was removed: adapter true" 0 on "$ITEM"

# the id is matched like the other tools do: 7 is not 70-y, 7.1 is its own folder
item 70-y 'Autoloop: on (owner, /planning, 2026-12-13)\n'
item 7.1-child 'Autoloop: off (owner, /planning, 2026-12-13)\n'
printf '{"autoloop": false}\n' >"$adapter"
answer "$ITEM does not read the folder 70-y" 1 off "$ITEM"
answer "$ITEM_LONG reads 70-y" 0 on "$ITEM_LONG"
answer "$ITEM_DOTTED reads 7.1-child" 1 off "$ITEM_DOTTED"
printf '{"autoloop": true}\n' >"$adapter"
answer "$ITEM_DOTTED off beats adapter true" 1 off "$ITEM_DOTTED"

# a linked worktree finds the item's folder in the main worktree
git -C "$repo" worktree add -q --detach "$tmp/wt" 2>/dev/null
printf '{"autoloop": false}\n' >"$adapter"
DIR="$tmp/wt" answer "from a linked worktree" 0 on "$ITEM_LONG"
unset DIR

# --- --in-loop -----------------------------------------------------------------------------------------------------------------
item 8-y 'Autoloop: on (owner, /planning, 2026-12-13)\n'
answer "--in-loop without AGENT_KIT_LOOP" 1 off --in-loop "$ITEM_LOOP"
out="$(cd "$repo" && AGENT_KIT_LOOP=1 "$ao" --in-loop "$ITEM_LOOP" 2>&1)"; rc=$?; check "--in-loop with AGENT_KIT_LOOP=1" 0 "$rc"; [ "$out" = on ] || { echo "  --in-loop with AGENT_KIT_LOOP=1: printed '$out'"; fails=$((fails+1)); }
out="$(cd "$repo" && AGENT_KIT_LOOP=0 "$ao" --in-loop "$ITEM_LOOP" 2>&1)"; rc=$?; check "--in-loop with AGENT_KIT_LOOP=0" 1 "$rc"; [ "$out" = off ] || { echo "  --in-loop with AGENT_KIT_LOOP=0: printed '$out'"; fails=$((fails+1)); }
out="$(cd "$repo" && AGENT_KIT_LOOP='' "$ao" --in-loop "$ITEM_LOOP" 2>&1)"; rc=$?; check "--in-loop with AGENT_KIT_LOOP empty" 1 "$rc"
out="$(cd "$repo" && AGENT_KIT_LOOP=1 "$ao" "$ITEM_LOOP" 2>&1)"; rc=$?; check "no --in-loop, AGENT_KIT_LOOP=1, item on" 0 "$rc"
item 8-y 'Autoloop: off (owner, /planning, 2026-12-13)\n'
out="$(cd "$repo" && AGENT_KIT_LOOP=1 "$ao" --in-loop "$ITEM_LOOP" 2>&1)"; rc=$?; check "--in-loop, AGENT_KIT_LOOP=1, item off" 1 "$rc"; [ "$out" = off ] || { echo "  --in-loop item off: printed '$out'"; fails=$((fails+1)); }
out="$(cd "$repo" && AGENT_KIT_LOOP=1 "$ao" "$ITEM_LOOP" 2>&1)"; rc=$?; check "AGENT_KIT_LOOP=1 alone does not turn an off item on" 1 "$rc"
# the adapter on, no item line: --in-loop still needs the variable
rm -f "$feat/8-y/item.md"; printf '{"autoloop": true}\n' >"$adapter"
answer "--in-loop, adapter true, no variable" 1 off --in-loop "$ITEM_LOOP"
out="$(cd "$repo" && AGENT_KIT_LOOP=1 "$ao" --in-loop "$ITEM_LOOP" 2>&1)"; rc=$?; check "--in-loop, adapter true, AGENT_KIT_LOOP=1" 0 "$rc"
# the flag may come after the id
out="$(cd "$repo" && AGENT_KIT_LOOP=1 "$ao" "$ITEM_LOOP" --in-loop 2>&1)"; rc=$?
[ "$rc" = 0 ] || [ "$rc" = "$EXIT_USAGE" ] || { echo "  id then --in-loop: exit $rc (want 0 or $EXIT_USAGE)"; fails=$((fails+1)); }

# --- exit 2 --------------------------------------------------------------------------------------------------------------------
answer_err() { run "$@"; check "usage error for '$*'" "$EXIT_USAGE" "$rc"; [ -n "$out" ] || { echo "  $*: no message"; fails=$((fails+1)); }; [ "$out" != on ] && [ "$out" != off ] || { echo "  $*: printed '$out'"; fails=$((fails+1)); }; }
answer_err
answer_err --in-loop
answer_err "$ITEM" "$ITEM_LOOP"
answer_err --nope "$ITEM"
answer_err ""
for bad in "$ITEM/x" "../$ITEM" "$ITEM $ITEM_LOOP" "$ITEM;touch x" 'a*' "$ITEM\$HOME" "$ITEM\`x\`" "$ITEM'" "$ITEM&" "$ITEM|x" 'é'; do
  run "$bad"; check "id '$bad'" "$EXIT_USAGE" "$rc"; [ -n "$out" ] || { echo "  id '$bad': no message"; fails=$((fails+1)); }
  [ ! -e "$repo/x" ] && [ ! -e "$tmp/x" ] || { echo "  id '$bad': a command ran"; fails=$((fails+1)); }
done
run --in-loop 'a/b'; check "--in-loop with a bad id" "$EXIT_USAGE" "$rc"
for ok in "$ITEM" a_b A-1 "$ID_DECIMAL" PROJ-123; do
  run "$ok"; [ "$rc" = 0 ] || [ "$rc" = 1 ] || { echo "  id '$ok': exit $rc (want 0 or 1)"; fails=$((fails+1)); }
done

# --- --help --------------------------------------------------------------------------------------------------------------------
run --help; check "--help" 0 "$rc"; contains "--help shows usage" "autoloop-on" "$out"; contains "--help names --in-loop" "--in-loop" "$out"
run -h; check "-h" 0 "$rc"

# the tool reads and never writes
item 9-z 'Autoloop: on (owner, /planning, 2026-12-13)\n'
before="$(find "$repo/private" -type f | sort | xargs shasum -a "$CHECKSUM_BITS" 2>/dev/null)"
run "$ITEM_LAST"; run --in-loop "$ITEM_LAST"
[ "$before" = "$(find "$repo/private" -type f | sort | xargs shasum -a "$CHECKSUM_BITS" 2>/dev/null)" ] || { echo "  autoloop-on changed a file under private/"; fails=$((fails+1)); }

# --- a marked branch is the loop too (stages/loop-branch): a T3 thread gets no environment variable ---------------------------
lb="$src/kit/bin/stages/loop-branch"
if [ -x "$lb" ]; then
  git -C "$repo" switch -q -c loop-work
  item 8-y 'Autoloop: on (owner, /planning, 2026-12-13)\n'
  answer "--in-loop on a branch nobody marked" 1 off --in-loop "$ITEM_LOOP"
  (cd "$repo" && "$lb" add loop-work >/dev/null 2>&1) || { echo "  loop-branch add failed"; fails=$((fails+1)); }
  answer "--in-loop on a marked branch" 0 on --in-loop "$ITEM_LOOP"
  item 8-y 'Autoloop: off (owner, /planning, 2026-12-13)\n'
  answer "--in-loop on a marked branch, item off" 1 off --in-loop "$ITEM_LOOP"
  git -C "$repo" switch -q main
else
  echo "  marked branch: kit/bin/stages/loop-branch is missing"; fails=$((fails+1))
fi

[ "$fails" = 0 ] && echo "autoloop-on: all tests pass"
exit "$fails"
