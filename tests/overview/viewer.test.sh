#!/usr/bin/env bash
# The overview page (scripts/viewer/viewer.js), run without a browser: a throwaway repo, a report in --git mode, notes with hostile
# text, render.mjs, then the page's own script in node:vm over a small document model (tests/fixtures/overview/viewer/harness.mjs).
# check.mjs prints one "ok" or "FAIL" line per check. The page is also rendered from a report with stale head text, from one
# where every field is hostile and from one with no notes.
source "$(dirname "$0")/../lib/lib.sh"
readonly XSS_TITLE='Greet <img src=x onerror=alert(3)> by name q" onmouseover="x' STALE_LINE_INDEX=59 WANT_CHECKS=65
cd "$src" || exit 1

scripts="$src/kit/skills/playtest/scripts"; fx="$src/tests/fixtures/overview/viewer"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
r="$tmp/repo"
node "$fx/make-repo.mjs" "$r" >"$tmp/setup.log" 2>&1
check "make-repo" 0 $?

(cd "$r" && node "$scripts/overview.mjs" --git main...feat --number 1 --title "$XSS_TITLE" --out "$tmp/out" >"$tmp/overview.log" 2>&1)
check "overview --git" 0 $?
t="$tmp/out/overview-1.json"
[ -f "$t" ] || { echo "  no overview-1.json: $(cat "$tmp/overview.log")"; exit 1; }
# A repo name, so the key of the Viewed marks can be checked for it (--git mode has none).
node -e 'const fs=require("fs");const r=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));r.repo="acme/app";fs.writeFileSync(process.argv[1],JSON.stringify(r))' "$t"
out="$(node "$scripts/annotate.mjs" "$t" "$fx/notes.json" 2>&1)"; rc=$?
check "annotate" 0 "$rc"
[ "$rc" = 0 ] || echo "$out"
node "$scripts/render.mjs" "$t" >/dev/null
check "render" 0 $?

# Stored head text that disagrees with a line the diff shows (src/mid.js line 60): the page must offer no hidden lines for that file.
mkdir -p "$tmp/stale"; cp "$t" "$tmp/stale/overview-1.json"
node -e 'const fs=require("fs");const [,f,at]=process.argv;const r=JSON.parse(fs.readFileSync(f,"utf8"));const l=r.headText["src/mid.js"].split("\n");l[Number(at)]="not what the diff shows";r.headText["src/mid.js"]=l.join("\n");fs.writeFileSync(f,JSON.stringify(r))' "$tmp/stale/overview-1.json" "$STALE_LINE_INDEX"
check "stale head text" 0 $?
node "$fx/make-hostile.mjs" "$t" "$tmp/hostile.json" "$tmp/bare.json"
check "make-hostile" 0 $?
for f in "$tmp/stale/overview-1.json" "$tmp/hostile.json" "$tmp/bare.json"; do
  node "$scripts/render.mjs" "$f" >/dev/null 2>"$tmp/render.err"
  check "render $f" 0 $?
done

# Another kind of report, and no report at all, are refused.
echo '{ "kind": "something else" }' >"$tmp/other.json"
node "$scripts/render.mjs" "$tmp/other.json" >/dev/null 2>&1; check "render refuses another kind" 1 $?
node "$scripts/render.mjs" >/dev/null 2>&1; check "render without a path" 1 $?

res="$(node "$fx/check.mjs" "$tmp/out/overview-1.html" "$r" main feat "$tmp/stale/overview-1.html" "$tmp/hostile.html" "$tmp/bare.html" 2>&1)"
rc=$?
grep -v '^ok ' <<<"$res" | sed 's/^/  /'
check "viewer checks" 0 "$rc"
# A check that silently stopped running would otherwise pass.
n="$(grep -c '^ok ' <<<"$res")"
[ "$n" = "$WANT_CHECKS" ] || { echo "  viewer checks: $n checks passed, want $WANT_CHECKS"; fails=$((fails+1)); }

exit "$fails"
