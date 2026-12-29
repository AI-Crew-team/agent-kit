#!/usr/bin/env bash
# tour shows whether the change is a one-way or two-way door (blast-radius.md, section 9), read from the files the kit already
# writes (item.md, the slices' review-N.md, named in playtest-handoff.md), never from the model. Three parts, no browser:
#  A  scripts/door.mjs: readDoor(handoffDir, { root }) and the CLI, over handoff folders built here (fixtures/overview/door/read-door-check.mjs).
#  B  overview.mjs --handoff <folder> stores the result as `door` in overview-<n>.json, with no path in it; annotate.mjs keeps it.
#  C  the viewer's "Can it be undone" section and its entry in the contents, run in node:vm with a stub document (fixtures/overview/viewer/harness.mjs),
#     over variants of one tour json that differ only in `door` (fixtures/overview/door/doors.json).
# Each check prints one "ok" or "FAIL" line; the counts below catch a check that silently stopped running.
source "$(dirname "$0")/../lib/lib.sh"
readonly NUMBER_MISS=2 NUMBER_NO_HANDOFF=3 WANT_READDOOR_CHECKS=24 WANT_VIEWER_DOOR_CHECKS=31
cd "$src" || exit 1

scripts="$src/kit/skills/playtest/scripts"; vfx="$src/tests/fixtures/overview/viewer"; dfx="$src/tests/fixtures/overview/door"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

# same_json FILE EXPECTED_JSON: FILE's JSON equals EXPECTED_JSON (key order ignored)
same_json() {
  node -e '
    const fs = require("fs");
    const norm = (x) => (Array.isArray(x) ? x.map(norm) : x && typeof x === "object" ? Object.fromEntries(Object.keys(x).sort().map((k) => [k, norm(x[k])])) : x);
    const [, file, want] = process.argv;
    let a; try { a = JSON.stringify(norm(JSON.parse(fs.readFileSync(file, "utf8")))); } catch (e) { a = "(not JSON)"; }
    const b = JSON.stringify(norm(JSON.parse(want)));
    if (a !== b) { console.log("  got  " + a); console.log("  want " + b); process.exit(1); }
  ' "$1" "$2"
}

# ---------- A: door.mjs ----------
[ -f "$scripts/door.mjs" ] || echo "  $scripts/door.mjs: missing"
mkdir -p "$tmp/a"
res="$(node "$dfx/read-door-check.mjs" "$scripts/door.mjs" "$tmp/a" 2>&1)"; rc=$?
grep -v '^ok ' <<<"$res" | sed 's/^/  /'
check "readDoor checks" 0 "$rc"
n="$(grep -c '^ok ' <<<"$res")"
[ "$n" = "$WANT_READDOOR_CHECKS" ] || { echo "  readDoor checks: $n checks passed, want $WANT_READDOOR_CHECKS"; fails=$((fails+1)); }

# The CLI prints the same object as JSON. Relative review paths resolve against the main worktree of the cwd's repo, else the cwd.
main="$tmp/main"; mkdir -p "$main"
git -C "$main" init -q -b main; git -C "$main" config user.email t@example.com; git -C "$main" config user.name t
git -C "$main" commit -q --allow-empty -m start
git -C "$main" worktree add -q "$tmp/wt" -b other 2>/dev/null
mkdir -p "$main/f/s1" "$main/f/s2" "$tmp/plain/f/s1" "$tmp/plain/f/s2" "$tmp/hf"
printf 'Title: x\nDoor: two-way (guess: copy, 2026-12-01)\nDoor: one-way (drops the legacy column) (playtest, 2026-12-12)\n' >"$tmp/hf/item.md"
printf 'Door candidates: a/b.sql, c.ts\nDoor: one-way (drops the legacy column)\n' >"$main/f/s1/review-1.md"
printf 'Door candidates: none\nDoor: two-way (reason: a revert restores the files)\n' >"$main/f/s2/review-1.md"
cp "$main/f/s1/review-1.md" "$tmp/plain/f/s1/"; cp "$main/f/s2/review-1.md" "$tmp/plain/f/s2/"
printf '# Handoff\n`f/s2/review-1.md`\n`f/s1/review-1.md`\n' >"$tmp/hf/playtest-handoff.md"
want='{"item":{"door":"one-way","source":"playtest","note":"drops the legacy column","date":"2026-12-12"},
 "slices":[{"slice":"s1","review":"review-1.md","door":"one-way","note":"drops the legacy column","candidates":["a/b.sql","c.ts"]},
           {"slice":"s2","review":"review-1.md","door":"two-way","note":"a revert restores the files","candidates":"none"}],
 "problems":[]}'
(cd "$tmp/wt" && node "$scripts/door.mjs" "$tmp/hf" >"$tmp/cli-wt.json" 2>"$tmp/cli-wt.err"); check "CLI from a linked worktree" 0 $?
same_json "$tmp/cli-wt.json" "$want"; check "CLI from a linked worktree prints the readDoor object" 0 $?
(cd "$tmp/plain" && node "$scripts/door.mjs" "$tmp/hf" >"$tmp/cli-plain.json" 2>"$tmp/cli-plain.err"); check "CLI outside a repo" 0 $?
same_json "$tmp/cli-plain.json" "$want"; check "CLI outside a repo resolves paths against the cwd" 0 $?
(cd "$tmp/plain" && node "$scripts/door.mjs" "$tmp/no-such" >"$tmp/cli-miss.out" 2>"$tmp/cli-miss.err"); check "CLI missing folder exits 1" 1 $?
contains "CLI missing folder stderr" "not found" "$(cat "$tmp/cli-miss.err")"

# ---------- B: overview.mjs --handoff ----------
r="$tmp/repo"
node "$vfx/make-repo.mjs" "$r" >"$tmp/setup.log" 2>&1
check "make-repo" 0 $?
mkdir -p "$tmp/rv/s1" "$tmp/rv/s2" "$tmp/hf2"
printf 'Door: one-way (drops the legacy column) (playtest, 2026-12-12)\n' >"$tmp/hf2/item.md"
printf 'Door candidates: a/b.sql, c.ts\nDoor: one-way (drops the legacy column)\n' >"$tmp/rv/s1/review-1.md"
printf 'Door candidates: none\nDoor: two-way\n' >"$tmp/rv/s2/review-2.md"
printf '# Handoff\n`%s/s1/review-1.md`\n`%s/s2/review-2.md`\n' "$tmp/rv" "$tmp/rv" >"$tmp/hf2/playtest-handoff.md"
wantb='{"item":{"door":"one-way","source":"playtest","note":"drops the legacy column","date":"2026-12-12"},
 "slices":[{"slice":"s1","review":"review-1.md","door":"one-way","note":"drops the legacy column","candidates":["a/b.sql","c.ts"]},
           {"slice":"s2","review":"review-2.md","door":"two-way","note":null,"candidates":"none"}],
 "problems":[]}'
(cd "$r" && node "$scripts/overview.mjs" --git main...feat --number 1 --title 'Greet by name' --handoff "$tmp/hf2" --out "$tmp/out" >"$tmp/tour.log" 2>&1)
check "tour --git --handoff" 0 $?
t="$tmp/out/overview-1.json"
[ -f "$t" ] || { echo "  no overview-1.json: $(cat "$tmp/tour.log")"; exit 1; }
node -e 'const r=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")); process.stdout.write(JSON.stringify(r.door ?? null))' "$t" >"$tmp/door-in-tour.json"
same_json "$tmp/door-in-tour.json" "$wantb"; check "tour json holds door from the handoff files" 0 $?
! grep -qF "$tmp/hf2" "$t"; check "tour json has no handoff folder path" 0 $?
! grep -qF "$tmp/rv" "$t"; check "tour json has no review path" 0 $?

(cd "$r" && node "$scripts/overview.mjs" --git main...feat --number $NUMBER_MISS --handoff "$tmp/no-such-handoff" --out "$tmp/out" >"$tmp/tour-miss.log" 2>&1)
check "tour --handoff with a missing folder exits 1" 1 $?
contains "missing handoff folder message" "not found" "$(cat "$tmp/tour-miss.log")"
if [ -f "$tmp/out/overview-2.json" ]; then rc=1; else rc=0; fi; check "missing handoff folder writes no tour json" 0 "$rc"

(cd "$r" && node "$scripts/overview.mjs" --git main...feat --number $NUMBER_NO_HANDOFF --title 'Greet by name' --out "$tmp/out" >"$tmp/tour-no.log" 2>&1)
check "tour without --handoff" 0 $?
node -e 'const r=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")); process.exit(r.door == null ? 0 : 1)' "$tmp/out/overview-3.json"
check "no --handoff, no door in the json" 0 $?

cp "$t" "$tmp/before-annotate.json"
out="$(node "$scripts/annotate.mjs" "$t" "$vfx/notes.json" 2>&1)"; rc=$?
check "annotate" 0 "$rc"
[ "$rc" = 0 ] || echo "$out"
node -e 'const r=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")); process.stdout.write(JSON.stringify(r.door ?? null))' "$t" >"$tmp/door-after.json"
same_json "$tmp/door-after.json" "$wantb"; check "annotate keeps door unchanged" 0 $?

# ---------- C: the viewer ----------
node "$dfx/make-variants.mjs" "$t" "$dfx/doors.json" "$tmp/var"
check "door variants" 0 $?
for v in full item-null guess-two-way playtest-two-way nokey; do
  node "$scripts/render.mjs" "$tmp/var/$v/overview-1.json" >/dev/null 2>&1
  check "render variant $v" 0 $?
done
res="$(node "$dfx/check-viewer.mjs" "$tmp/var" "$dfx/doors.json" "$vfx/harness.mjs" 2>&1)"; rc=$?
grep -v '^ok ' <<<"$res" | sed 's/^/  /'
check "viewer door checks" 0 "$rc"
n="$(grep -c '^ok ' <<<"$res")"
[ "$n" = "$WANT_VIEWER_DOOR_CHECKS" ] || { echo "  viewer door checks: $n checks passed, want $WANT_VIEWER_DOOR_CHECKS"; fails=$((fails+1)); }
for want in "ok door: a section with id door exists" "ok door: after the what section, before the files sections" "ok door: item line says One-way door" \
            "ok door: the contents link to the section" "ok door: no door key says the page was made without a handoff folder" "ok door: a guess item is labelled a guess"; do
  contains "viewer door" "$want" "$res"
done

exit "$fails"
