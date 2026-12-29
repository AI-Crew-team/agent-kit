#!/usr/bin/env bash
# The overview (once the tour skill, now part of /playtest): the skill text names no old command, /playtest passes
# --handoff and runs no review, the reference keeps its open and serve steps, and the scripts work.
source "$(dirname "$0")/../lib/lib.sh"
readonly WANT_REGION_SUBJECTS='["01","02","03","04","05","06","07","08","09","10"]'
readonly FIELD_EXPR_ARGV=2
readonly GATE_OUT_ARGV=2
readonly GATE_JS_ARGV=3
readonly WANT_VALID_IDEAS=2
readonly IDEAS_TOO_MANY=5
readonly SUMMARY_TOO_LONG=501
readonly ODD_B_VALUE=2
readonly ODD_C_VALUE=3
readonly PR_DIFF_FILE_NUMBER=2
readonly PR_ODD_PATHS_NUMBER=3
readonly PR_BLAME_GIT_NUMBER=21
readonly PR_BLAME_DIFF_FILE_NUMBER=22
readonly PR_CAP_NUMBER=23
readonly PR_DUP_NUMBER=24
readonly PR_FAKE_NUMBER=7
readonly PR_STALE_NUMBER=8
readonly HEAD_TEXT_SMALL_BYTES=10
readonly HEAD_TEXT_BIG_BYTES=50
readonly HEAD_FILE_MAX_BYTES=20
readonly HEAD_TOTAL_MAX_BYTES=25
readonly GIT_FILE_MODE=100644
readonly RENAME_SIMILARITY=90
readonly UTF8_OCTAL_LEAD=320
readonly SHA_LENGTH=40
readonly SHORT_SHA_LENGTH=7
readonly BLAME_FILE_LINES=20
readonly LOCK_LINES=30
readonly HEADER_LINES=3
readonly ADDED_ONLY_LINES=3
readonly OTHER_FILE_LINES=5
readonly A_REWORK_DIGITS=56
readonly A_DROP_FROM=5
readonly B_DROP_FROM=8
readonly C_DROP_FROM=4
readonly LOCK_DROP_FROM=10
readonly STALE_LINES=20
readonly STALE_A_DROP_FROM=8
readonly STALE_B_DROP_FROM=10
readonly DAY_REWORK=2
readonly DAY_EDIT=3
readonly DAY_BASE_MOVED=4
readonly DAY_DROP=5
readonly WANT_BLAME_ITEMS=4
readonly WANT_FORK_FILES=6
readonly DUP_LINES=20
readonly BRACE_FIRST_LINE=10
readonly BRACE_SECOND_LINE=12
readonly DUP_DROP_LINE=12
readonly MANY_LINES=200
readonly REGION_HUNKS=12
readonly REGION_STEP=15
readonly WANT_DELETING_HUNKS=12
readonly WANT_CAP_ITEMS=10
cd "$src" || exit 1

skill=kit/skills/playtest/references/overview.md
[ -f "$skill" ] || { echo "  $skill: missing"; exit 1; }
[ ! -e kit/skills/pr-tour ] || { echo "  kit/skills/pr-tour still exists"; fails=$((fails+1)); }
[ ! -e kit/skills/tour ] || { echo "  kit/skills/tour still exists (the overview is part of /playtest, with no command of its own)"; fails=$((fails+1)); }

# Live text that tells the owner what to type: no old command left.
play=kit/skills/playtest/SKILL.md
for f in kit/docs/stages.md "$play" kit/README.md "$skill"; do
  n="$(grep -cE '(^|[^A-Za-z0-9_-])/(pr-)?tour([^A-Za-z0-9_/.-]|$)' "$f")"
  [ "$n" = 0 ] || { echo "  $f: names a tour command $n times"; fails=$((fails+1)); }
done

# /playtest makes the page itself. --handoff <handoff folder> is always there (the page shows the door from its files), and the
# overview runs no code review: no --reviewed option.
grep -qF -- '--git <base>...<integration branch> --spec <spec> --handoff <handoff folder>' "$play" || { echo "  $play: the overview is not made with --git, --spec and --handoff"; fails=$((fails+1)); }
grep -qF 'references/overview.md' "$play" || { echo "  $play: does not point at references/overview.md"; fails=$((fails+1)); }
n="$(grep -c -- '--reviewed' "$play")"
[ "$n" = 0 ] || { echo "  $play: still names --reviewed ($n times)"; fails=$((fails+1)); }

# The skill's own steps: auto-open, the cache folder, the GitLab route.
# shellcheck disable=SC2088  # a literal ~ the skill text must contain
for want in 'open <html>' 'xdg-open <html>' '~/.cache/overview/<repo>' 'refs/merge-requests/<n>/head' '--body-file <out>/mr-<n>.md' 'mkdir -p <out>'; do
  grep -qF -- "$want" "$skill" || { echo "  $skill: missing '$want'"; fails=$((fails+1)); }
done
! grep -qF 'pr-triage' "$skill" || { echo "  $skill: names a skill the kit does not have"; fails=$((fails+1)); }
# mkdir comes before the glab line that writes into <out>.
mk="$(grep -n 'mkdir -p <out>' "$skill" | head -1 | cut -d: -f1)"; gl="$(grep -n 'glab mr view' "$skill" | head -1 | cut -d: -f1)"
[ -n "$mk" ] && [ -n "$gl" ] && [ "$mk" -le "$gl" ] || { echo "  $skill: mkdir -p <out> is not before the glab line"; fails=$((fails+1)); }

# --- The scripts: a tiny throwaway repo, an overview in --git mode, the notes gate, the page. ---
scripts="$src/kit/skills/playtest/scripts"; fx="$src/tests/fixtures/overview"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
r="$tmp/repo"; mkdir -p "$r/src"
git -C "$r" init -q -b main; git -C "$r" config user.email t@example.com; git -C "$r" config user.name t
cp "$fx/greet.v1.js" "$r/src/greet.js"; git -C "$r" add -A; git -C "$r" commit -q -m "Start"
cp "$fx/greet.v2.js" "$r/src/greet.js"; git -C "$r" add -A; git -C "$r" commit -q -m "Greet by name"
field() { node -e 'const r=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"));const v=(new Function("r","return "+process.argv['"$FIELD_EXPR_ARGV"']))(r);console.log(typeof v==="string"?v:JSON.stringify(v))' "$1" "$2"; }

# --git mode stores the head text of the changed file and the head commit; the page loads no outside font.
(cd "$r" && node "$scripts/overview.mjs" --git HEAD~1...HEAD --number 1 --title "Greet by name" --out "$tmp/out" >"$tmp/tour.log" 2>&1)
check "tour --git" 0 $?
t="$tmp/out/overview-1.json"
if [ -f "$t" ]; then
  [ "$(field "$t" 'r.headText && r.headText["src/greet.js"]')" = "$(cat "$fx/greet.v2.js")" ] || { echo "  --git: headText of src/greet.js is not the file at head"; fails=$((fails+1)); }
  [ "$(field "$t" 'r.pr.headSha')" = "$(git -C "$r" rev-parse HEAD)" ] || { echo "  --git: pr.headSha is not the head commit"; fails=$((fails+1)); }
  [ "$(field "$t" 'r.headTextSkipped')" = "[]" ] || { echo "  --git: headTextSkipped is not empty"; fails=$((fails+1)); }
  html="$(cat "$tmp/out/overview-1.html" 2>/dev/null)"
  lacks "page" "fonts.googleapis.com" "$html"; lacks "page" "fonts.gstatic.com" "$html"
  contains "page: follows light and dark" 'name="color-scheme"' "$html"
else
  echo "  tour --git wrote no overview-1.json: $(cat "$tmp/tour.log")"; fails=$((fails+1))
fi

# --diff-file mode knows only the diff's lines, so it stores no head text.
git -C "$r" diff HEAD~1 HEAD >"$tmp/x.diff"
(cd "$tmp" && node "$scripts/overview.mjs" --diff-file "$tmp/x.diff" --number "$PR_DIFF_FILE_NUMBER" --title "Greet by name" --out "$tmp/out" >/dev/null 2>&1)
check "tour --diff-file" 0 $?
[ "$(field "$tmp/out/overview-2.json" 'r.headText')" = "null" ] || { echo "  --diff-file: headText is not null"; fails=$((fails+1)); }

# The caps: a file over the per-file cap and a file past the report total are skipped, each with its reason;
# noise, deleted and binary files are never stored.
caps="$(node --input-type=module -e '
  import { collectHeadText } from "'"$scripts"'/build.mjs";
  const f = (path, o = {}) => ({ path, status: "modified", binary: false, meta: { kind: "source" }, ...o });
  const text = { "a.js": "x".repeat('"$HEAD_TEXT_SMALL_BYTES"'), "big.js": "x".repeat('"$HEAD_TEXT_BIG_BYTES"'), "b.js": "y".repeat('"$HEAD_TEXT_SMALL_BYTES"'), "c.js": "z".repeat('"$HEAD_TEXT_SMALL_BYTES"') };
  const out = collectHeadText([f("a.js"), f("big.js"), f("b.js"), f("c.js"), f("gone.js"), f("lock.json", { meta: { kind: "noise" } }),
    f("old.js", { status: "deleted" }), f("img.png", { binary: true })], (p) => text[p] ?? null, { fileMax: '"$HEAD_FILE_MAX_BYTES"', totalMax: '"$HEAD_TOTAL_MAX_BYTES"' });
  console.log(JSON.stringify(out));' 2>&1)"
check "collectHeadText" 0 $?
contains "caps" '"headText":{"a.js":"xxxxxxxxxx","b.js":"yyyyyyyyyy"}' "$caps"
contains "caps" '{"path":"big.js","reason":"over the 20-byte file cap"}' "$caps"
contains "caps" '{"path":"c.js","reason":"past the 25-byte report cap"}' "$caps"
contains "caps" '{"path":"gone.js","reason":"could not be read at head"}' "$caps"
lacks "caps" "lock.json" "$caps"; lacks "caps" "old.js" "$caps"; lacks "caps" "img.png" "$caps"

# The notes gate and `plain`: gate '<js that edits the notes object n>' prints the gate's output and returns its exit code.
gate() {
  cp "$t" "$tmp/t.json"
  node -e 'const fs=require("fs");const n=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));(new Function("n",process.argv['"$GATE_JS_ARGV"']))(n);fs.writeFileSync(process.argv['"$GATE_OUT_ARGV"'],JSON.stringify(n))' "$fx/notes-plain.json" "$tmp/n.json" "$1"
  node "$scripts/annotate.mjs" "$tmp/t.json" "$tmp/n.json" 2>&1
}
out="$(gate '')"; check "plain: valid" 0 $?
lacks "plain: valid" "warn: plain" "$out"
[ "$(field "$tmp/t.json" 'r.plain && r.plain.ideas.length')" = "${WANT_VALID_IDEAS}" ] || { echo "  plain: valid notes did not reach the report"; fails=$((fails+1)); }
[ "$(field "$tmp/t.json" 'r.plain && r.plain.summary')" = "The greeting now uses the name of the person. Before, it greeted everyone the same way." ] || { echo "  plain: summary did not reach the report"; fails=$((fails+1)); }
out="$(gate 'delete n.plain')"; check "plain: missing is allowed" 0 $?
contains "plain: missing" "warn: plain" "$out"
[ "$(field "$tmp/t.json" 'r.plain')" = "null" ] || { echo "  plain: missing notes left a plain field"; fails=$((fails+1)); }
out="$(gate 'n.plain.summary = "The change looks safe."')"; check "plain: verdict words" 1 $?
contains "plain: verdict words" 'plain.summary: contains "looks safe"' "$out"
out="$(gate 'n.plain.ideas[1].text = "Nothing to worry about."')"; check "plain: verdict in an idea" 1 $?
out="$(gate 'n.plain.ideas = Array.from({ length: '"$IDEAS_TOO_MANY"' }, (_, k) => ({ title: "Idea " + (k + 1), text: "Some text." }))')"; check "plain: five ideas" 1 $?
contains "plain: five ideas" "plain.ideas: ${IDEAS_TOO_MANY} ideas" "$out"
out="$(gate 'n.plain.ideas = [n.plain.ideas[0]]')"; check "plain: one idea" 1 $?
out="$(gate 'n.plain.summary = "The `greet` helper now takes a name."')"; check "plain: backtick" 1 $?
contains "plain: backtick" "plain.summary" "$out"
out="$(gate 'n.plain.ideas[0].text = "It calls greetUser with the name."')"; check "plain: camelCase" 1 $?
contains "plain: camelCase" 'plain.ideas[0].text: contains "greetUser"' "$out"
out="$(gate 'n.plain.summary = "The file src/greet.js now takes a name."')"; check "plain: path" 1 $?
out="$(gate 'n.plain.ideas[0].title = "Raise MAX_NAMES"')"; check "plain: snake case" 1 $?
out="$(gate 'n.plain.summary = "On macOS and iOS the app greets you by name, and the API returns it."')"; check "plain: product names and acronyms pass" 0 $?
out="$(gate 'n.plain.summary = "x".repeat('"$SUMMARY_TOO_LONG"')')"; check "plain: summary too long" 1 $?
out="$(gate 'delete n.plain.summary')"; check "plain: summary required" 1 $?
# Plain words that look like code but are not: product names, a gene term, a nationality.
for ok in "It now runs on watchOS too." "The mRNA results show first." "On iOS and macOS it greets you." "The server moved to Node.js and the site to Next.js." \
          "A Ukrainian greeting is added." "It works on the iPhone, the PlayStation and GitHub."; do
  out="$(gate "n.plain.summary = $(node -p 'JSON.stringify(process.argv[1])' "$ok")")"; check "plain passes: $ok" 0 $?
done
# Code names: camelCase, a path, a constant, a PascalCase class.
for bad in "greetUser" "readThroughWhen" "src/greet.js" "MAX_NAMES" "UserService" "GreetUser" "greet.js"; do
  out="$(gate "n.plain.summary = \"It now calls $bad with the name.\"")"; check "plain refuses: $bad" 1 $?
  contains "plain refuses: $bad" "contains \"$bad\"" "$out"
done

# --- Git mode with odd paths: a space, Cyrillic, a double quote. Paths and head text must be the real names. ---
q="$tmp/odd"; mkdir -p "$q"
git -C "$q" init -q -b main; git -C "$q" config user.email t@example.com; git -C "$q" config user.name t
git -C "$q" config core.quotePath true   # git's default: the tour must not depend on the user's setting
printf 'a\n' >"$q/keep.txt"; git -C "$q" add -A; git -C "$q" commit -q -m "Start"
printf 'export const a = 1\n' >"$q/my file.js"
printf 'export const b = '"$ODD_B_VALUE"'\n' >"$q/привіт.js"
printf 'export const c = '"$ODD_C_VALUE"'\n' >"$q/q\"uote.js"
git -C "$q" add -A; git -C "$q" commit -q -m "Odd names"
(cd "$q" && node "$scripts/overview.mjs" --git HEAD~1...HEAD --number "$PR_ODD_PATHS_NUMBER" --title "Odd names" --out "$tmp/out" >"$tmp/odd.log" 2>&1)
check "tour --git with odd paths" 0 $?
paths="$(field "$tmp/out/overview-3.json" 'r.files.map((f) => f.path).sort()')"
[ "$paths" = '["my file.js","q\"uote.js","привіт.js"]' ] || { echo "  odd paths: files are $paths"; fails=$((fails+1)); }
heads="$(field "$tmp/out/overview-3.json" 'Object.keys(r.headText || {}).sort()')"
[ "$heads" = '["my file.js","q\"uote.js","привіт.js"]' ] || { echo "  odd paths: headText keys are $heads"; fails=$((fails+1)); }
[ "$(field "$tmp/out/overview-3.json" 'r.headText && r.headText["привіт.js"]')" = "export const b = 2" ] || { echo "  odd paths: headText of привіт.js is wrong"; fails=$((fails+1)); }
lacks "odd paths: no failed git show" "does not exist" "$(cat "$tmp/odd.log")"

# parseDiff on its own: git's trailing tab after a path with a space, a C-quoted path, a quoted rename.
pd="$(node --input-type=module -e '
  import { parseDiff } from "'"$scripts"'/lib.mjs";
  const d = [
    "diff --git a/my file.js b/my file.js", "index 1..2 '"$GIT_FILE_MODE"'", "--- a/my file.js\t", "+++ b/my file.js\t", "@@ -1 +1 @@", "-a", "+b",
    "diff --git \"a/\\'"$UTF8_OCTAL_LEAD"'\\277.js\" \"b/\\'"$UTF8_OCTAL_LEAD"'\\277.js\"", "new file mode '"$GIT_FILE_MODE"'", "--- /dev/null", "+++ \"b/\\'"$UTF8_OCTAL_LEAD"'\\277.js\"", "@@ -0,0 +1 @@", "+x",
    "diff --git \"a/old \\\"q\\\".js\" \"b/new \\\"q\\\".js\"", "similarity index '"$RENAME_SIMILARITY"'%", "rename from \"old \\\"q\\\".js\"", "rename to \"new \\\"q\\\".js\"",
  ].join("\n");
  console.log(JSON.stringify(parseDiff(d).map((f) => [f.path, f.oldPath, f.status])));' 2>&1)"
check "parseDiff odd paths" 0 $?
[ "$pd" = '[["my file.js","my file.js","modified"],["п.js",null,"added"],["new \"q\".js","old \"q\".js","renamed"]]' ] || { echo "  parseDiff odd paths: $pd"; fails=$((fails+1)); }

# --- PR mode's head: the host's headRefOid wins over a local branch of the same name (a fork PR from `main`). ---
# pickHeadRef(pr, repo, git) with a fake git: each case lists the git calls that succeed and what they print.
heads="$(node --input-type=module -e '
  import { pickHeadRef } from "'"$scripts"'/build.mjs";
  const fake = (have, calls) => (args) => { calls.push(args.join(" ")); const k = Object.keys(have).find((p) => args.join(" ").startsWith(p)); if (k == null) throw new Error("no"); return typeof have[k] === "function" ? have[k]() : have[k]; };
  const run = (name, pr, have) => { const calls = []; const r = pickHeadRef(pr, "o/r", fake(have, calls)); console.log(name, JSON.stringify(r), calls.some((c) => c.startsWith("fetch")) ? "fetched" : "no-fetch"); };
  const H = "a".repeat('"$SHA_LENGTH"'), B = "b".repeat('"$SHA_LENGTH"');
  // The head commit is here: read at it, fetch nothing, even though origin/main (the base) exists.
  run("local", { headRefName: "main", headRefOid: H }, { ["cat-file -e " + H]: "", "rev-parse --verify -q origin/main": B + "\n" });
  // Not here, and the fetch of origin/main does not bring it (a fork): the API at headRefOid.
  run("fork", { headRefName: "main", headRefOid: H }, { "fetch": "", "rev-parse --verify -q origin/main": B + "\n" });
  // Not here, the fetch brings it: read at the sha.
  let got = false;
  run("fetched", { headRefName: "feat", headRefOid: H }, { ["cat-file -e " + H]: () => { if (!got) throw new Error("no"); return ""; }, "fetch": () => { got = true; return ""; } });
  // No sha from the host: the fetched branch, and its sha.
  run("nosha", { headRefName: "feat" }, { "fetch": "", "rev-parse --verify -q origin/feat^{commit}": H + "\n" });' 2>&1)"
check "pickHeadRef" 0 $?
contains "pickHeadRef: local" "local {\"ref\":\"$(printf 'a%.0s' {1..40})\",\"sha\":\"$(printf 'a%.0s' {1..40})\",\"api\":false} no-fetch" "$heads"
contains "pickHeadRef: fork" "fork {\"ref\":null,\"sha\":\"$(printf 'a%.0s' {1..40})\",\"api\":true} fetched" "$heads"
contains "pickHeadRef: fetched" "fetched {\"ref\":\"$(printf 'a%.0s' {1..40})\",\"sha\":\"$(printf 'a%.0s' {1..40})\",\"api\":false} fetched" "$heads"
contains "pickHeadRef: no sha" "nosha {\"ref\":\"origin/feat\",\"sha\":\"$(printf 'a%.0s' {1..40})\",\"api\":false} fetched" "$heads"

# --- The blame fact: the commit that last changed the lines a hunk removes, read at the merge-base ---
# Fixture: three commits on main (day 1 to 3), feat cut there, main moves on (day 4, lines added at the top of a.js, so its
# line numbers shift), then one feat commit (day 5) that removes lines. Dates are fixed so "the newest commit" is decided.
bl="$tmp/blame"; mkdir -p "$bl/src"
git -C "$bl" init -q -b main; git -C "$bl" config user.email t@example.com; git -C "$bl" config user.name t
lines() { local i; for i in $(seq 1 "$2"); do echo "export const $1$i = $i;"; done; }   # lines NAME COUNT
bcommit() {   # bcommit DAY SUBJECT: commit everything, dated 2026-01-0DAY
  git -C "$bl" add -A -f   # -f: a global ignore may list package-lock.json
  GIT_AUTHOR_DATE="2026-01-0$1T10:00:00Z" GIT_COMMITTER_DATE="2026-01-0$1T10:00:00Z" git -C "$bl" commit -q -m "$2"
}
for n in a b c d f; do lines "$n" "$BLAME_FILE_LINES" >"$bl/src/$n.js"; done
lines lock "$LOCK_LINES" >"$bl/package-lock.json"
bcommit 1 "Add helpers"
perl -pi -e 's/^(export const a['"$A_REWORK_DIGITS"'] = )(\d+);/${1}1$2;/' "$bl/src/a.js"
perl -pi -e 's/^(export const c4 = )(\d+);/${1}1$2;/' "$bl/src/c.js"
bcommit "$DAY_REWORK" "Rework alpha lines"
perl -pi -e 's/^(export const b9 = )(\d+);/${1}1$2;/' "$bl/src/b.js"
bcommit "$DAY_EDIT" "Tweak beta line"
git -C "$bl" branch feat
{ lines pre "$HEADER_LINES"; cat "$bl/src/a.js"; } >"$bl/src/a.new"; mv "$bl/src/a.new" "$bl/src/a.js"
lines other "$OTHER_FILE_LINES" >"$bl/src/other.js"
bcommit "$DAY_BASE_MOVED" "Base moved on"
git -C "$bl" checkout -q feat
sed "$A_DROP_FROM"',6d' "$bl/src/a.js" >"$bl/src/a.new"; mv "$bl/src/a.new" "$bl/src/a.js"          # lines last changed by "Rework alpha lines"
sed "$B_DROP_FROM"',10d' "$bl/src/b.js" >"$bl/src/b.new"; mv "$bl/src/b.new" "$bl/src/b.js"          # two lines from "Add helpers", one from "Tweak beta line"
sed "$C_DROP_FROM"',5d' "$bl/src/c.js" >"$bl/src/c.new"; mv "$bl/src/c.new" "$bl/src/c.js"            # one line each from "Rework alpha lines" and "Add helpers": a tie
git -C "$bl" mv src/d.js src/e.js
sed '10d' "$bl/src/e.js" >"$bl/src/e.new"; mv "$bl/src/e.new" "$bl/src/e.js"            # a renamed file: blame at its old path
sed "$LOCK_DROP_FROM"',12d' "$bl/package-lock.json" >"$bl/lock.new"; mv "$bl/lock.new" "$bl/package-lock.json"   # noise
lines more "$ADDED_ONLY_LINES" >>"$bl/src/f.js"                                                              # only added lines
bcommit "$DAY_DROP" "Drop old lines"
git -C "$bl" checkout -q main
sha_of() { git -C "$bl" log --format=%H --grep="$1" -1 main feat; }
add_sha="$(sha_of 'Add helpers')"; rework_sha="$(sha_of 'Rework alpha lines')"; moved_sha="$(sha_of 'Base moved on')"

# blame_files FILE: the files that have a blame item, sorted (a FACT item whose text says the lines were "last changed in" a commit).
blame_files() { field "$1" 'r.items.filter((i) => i.source === "fact" && /last changed in/i.test(i.text)).map((i) => i.file).sort()'; }
blame_text() { field "$1" '(r.items.find((i) => i.source === "fact" && i.file === "'"$2"'" && /last changed in/i.test(i.text)) || {}).text || ""'; }
matches() { grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/ in: $3"; fails=$((fails+1)); }; }

(cd "$bl" && node "$scripts/overview.mjs" --git main...feat --number "$PR_BLAME_GIT_NUMBER" --title "Drop old lines" --out "$tmp/out" >"$tmp/bl.log" 2>&1)
check "blame: tour --git" 0 $?
bt="$tmp/out/overview-21.json"
[ -f "$bt" ] || { echo "  blame: no overview-21.json: $(cat "$tmp/bl.log")"; exit 1; }
[ "$(blame_files "$bt")" = '["src/a.js","src/b.js","src/c.js","src/e.js"]' ] \
  || { echo "  blame: files with a blame item are $(blame_files "$bt"), want a.js, b.js, c.js and e.js (renamed), none for the lockfile or the add-only f.js"; fails=$((fails+1)); }
[ "$(field "$bt" 'r.files.find((f) => f.path === "package-lock.json").kind')" = "noise" ] || { echo "  blame: the fixture's lockfile is not classed as noise"; fails=$((fails+1)); }
[ "$(field "$bt" 'r.items.filter((i) => i.source === "fact" && /last changed in/i.test(i.text)).length > 0 && r.items.filter((i) => i.source === "fact" && /last changed in/i.test(i.text)).every((i) => i.severity === "low")')" = "true" ] \
  || { echo "  blame: an item is not severity low"; fails=$((fails+1)); }

# One commit, read at the merge-base: the line numbers a.js had before main moved on, not the base tip's.
a_text="$(blame_text "$bt" src/a.js)"
contains "blame a.js: short sha" "${rework_sha:0:${SHORT_SHA_LENGTH}}" "$a_text"
contains "blame a.js: subject" "Rework alpha lines" "$a_text"
lacks "blame a.js: never the base tip's commit" "Base moved on" "$a_text"
lacks "blame a.js: never the base tip's commit sha" "${moved_sha:0:${SHORT_SHA_LENGTH}}" "$a_text"
lacks "blame a.js: says last changed, never added" "added in" "$a_text"
lacks "blame a.js: no other commits" "other commit" "$a_text"
# Most removed lines wins: two of three lines come from "Add helpers"; the other commit is counted, not named.
b_text="$(blame_text "$bt" src/b.js)"
contains "blame b.js: short sha" "${add_sha:0:${SHORT_SHA_LENGTH}}" "$b_text"
contains "blame b.js: subject" "Add helpers" "$b_text"
matches "blame b.js: other commits counted" 'and 1 other commit' "$b_text"
lacks "blame b.js: the other commit is not named" "Tweak beta line" "$b_text"
# A tie: the newest commit wins.
c_text="$(blame_text "$bt" src/c.js)"
contains "blame c.js: the newest commit wins a tie" "Rework alpha lines" "$c_text"
matches "blame c.js: other commits counted" 'and 1 other commit' "$c_text"
# A renamed file is blamed at its old path.
e_text="$(blame_text "$bt" src/e.js)"
contains "blame e.js: renamed file blamed at the old path" "Add helpers" "$e_text"
contains "blame e.js: short sha" "${add_sha:0:${SHORT_SHA_LENGTH}}" "$e_text"
[ "$(field "$bt" 'r.items.filter((i) => /last changed in/i.test(i.text) && i.source !== "fact").length')" = "0" ] \
  || { echo "  blame: a blame item is not a FACT item"; fails=$((fails+1)); }

# --diff-file mode knows no history: no blame item, even from inside the repo. The same change in --git mode has them.
git -C "$bl" diff main...feat >"$tmp/bl.diff"
(cd "$bl" && node "$scripts/overview.mjs" --diff-file "$tmp/bl.diff" --number "$PR_BLAME_DIFF_FILE_NUMBER" --title "Drop old lines" --out "$tmp/out" >"$tmp/bl2.log" 2>&1)
check "blame: tour --diff-file" 0 $?
n_git="$(field "$bt" "$(printf '%s' 'r.items.filter((i) => /last changed in/i.test(i.text)).length')")"
n_diff="$(field "$tmp/out/overview-22.json" 'r.items.filter((i) => /last changed in/i.test(i.text)).length')"
{ [ "$n_git" = "$WANT_BLAME_ITEMS" ] && [ "$n_diff" = 0 ]; } || { echo "  blame: --git gives $n_git blame items (want 4), --diff-file gives $n_diff (want 0)"; fails=$((fails+1)); }

# PR mode with a fake `gh` never gives a blame item (the host's diff and the local refs can disagree on the
# merge-base, so the fact runs only where both come from the same refs: --git, cache and GitLab MR mode). That holds even when the head
# commit and the merge-base are local (a clone with origin/main and origin/feat), and for a fork PR (the head commit is not in the
# repo and the fetch brings nothing; the files come from the API). The tour still builds in both.
mkdir -p "$tmp/fakebin"
cat >"$tmp/fakebin/gh" <<'GH'
#!/usr/bin/env bash
case "$1 $2" in
  "pr view") cat "$FAKE_PR_JSON" ;;
  "pr diff") cat "$FAKE_PR_DIFF" ;;
  *) echo "fake gh: not served: $*" >&2; exit 1 ;;
esac
GH
chmod +x "$tmp/fakebin/gh"
head_sha="$(git -C "$bl" rev-parse feat)"
printf '{"number":'"$PR_FAKE_NUMBER"',"title":"Drop old lines","body":"","author":{"login":"t"},"url":"https://example.com/pr/7","baseRefName":"main","headRefName":"feat","headRefOid":"%s","createdAt":"2026-01-05T10:00:00Z","isDraft":false,"closingIssuesReferences":[],"commits":[]}\n' "$head_sha" >"$tmp/pr.json"
git clone -q --no-local "$bl" "$tmp/pr-local"
git clone -q --no-local --single-branch --branch main "$bl" "$tmp/pr-fork"
git -C "$tmp/pr-fork" remote set-url origin "$tmp/no-such-remote"
(cd "$tmp/pr-local" && PATH="$tmp/fakebin:$PATH" FAKE_PR_JSON="$tmp/pr.json" FAKE_PR_DIFF="$tmp/bl.diff" node "$scripts/overview.mjs" "$PR_FAKE_NUMBER" --repo o/r --out "$tmp/out-local" >"$tmp/pr-local.log" 2>&1)
check "blame: PR mode, head commit here" 0 $?
(cd "$tmp/pr-fork" && PATH="$tmp/fakebin:$PATH" FAKE_PR_JSON="$tmp/pr.json" FAKE_PR_DIFF="$tmp/bl.diff" node "$scripts/overview.mjs" "$PR_FAKE_NUMBER" --repo o/r --out "$tmp/out-fork" >"$tmp/pr-fork.log" 2>&1)
check "blame: PR mode, head commit not here" 0 $?
n_local="$(field "$tmp/out-local/overview-7.json" 'r.items.filter((i) => /last changed in/i.test(i.text)).length')"
n_fork="$(field "$tmp/out-fork/overview-7.json" 'r.items.filter((i) => /last changed in/i.test(i.text)).length')"
{ [ "$n_git" = "$WANT_BLAME_ITEMS" ] && [ "$n_local" = 0 ] && [ "$n_fork" = 0 ]; } || { echo "  blame: --git gives $n_git blame items (want 4), PR mode gives $n_local with a local head and merge-base and $n_fork for a fork (want 0 for both)"; fails=$((fails+1)); }
[ "$(field "$tmp/out-fork/overview-7.json" 'r.files.length')" = "${WANT_FORK_FILES}" ] || { echo "  blame: the fork PR's tour lost files: $(cat "$tmp/pr-fork.log")"; fails=$((fails+1)); }

# PR mode with a stale local base: no blame item for any file (see above). The PR was updated on the host (main moved on and the PR was rebased onto it), so the host's
# diff has line numbers at the new merge-base, but the clone's origin/main (and main) still sit at an older commit. Blaming at the
# merge-base of that old ref reads the wrong file version. Each blamed line must equal the diff's removed text, else that hunk gets
# no blame item. a.js: two hunks whose lines moved (a header was added on main since), so both mismatch at the old base and get no
# item (a wrong item would name "Initial lines"). b.js: one hunk in a file main never touched, so it still matches and keeps its item.
st="$tmp/stale"; mkdir -p "$st"
git -C "$st" init -q -b main; git -C "$st" config user.email t@example.com; git -C "$st" config user.name t
scommit() { GIT_AUTHOR_DATE="2026-01-0$1T10:00:00Z" GIT_COMMITTER_DATE="2026-01-0$1T10:00:00Z" git -C "$st" commit -q -a -m "$2"; }
lines a "$STALE_LINES" >"$st/a.js"; lines b "$STALE_LINES" >"$st/b.js"; git -C "$st" add -A; scommit 1 "Initial lines"
old_base="$(git -C "$st" rev-parse HEAD)"
perl -pi -e 's/^(export const a['"$A_REWORK_DIGITS"'] = )(\d+);/${1}1$2;/' "$st/a.js"; scommit "$DAY_REWORK" "Rework five and six"
perl -pi -e 's/^(export const a15 = )(\d+);/${1}1$2;/' "$st/a.js"; scommit "$DAY_EDIT" "Edit fifteen"
{ lines pre "$HEADER_LINES"; cat "$st/a.js"; } >"$st/a.new"; mv "$st/a.new" "$st/a.js"; scommit "$DAY_BASE_MOVED" "Insert header on main"
git -C "$st" checkout -q -b feat
sed "$STALE_A_DROP_FROM"',9d;18d' "$st/a.js" >"$st/a.new"; mv "$st/a.new" "$st/a.js"        # the old lines five, six and fifteen, at the new numbering
sed "$STALE_B_DROP_FROM"',11d' "$st/b.js" >"$st/b.new"; mv "$st/b.new" "$st/b.js"
scommit "$DAY_DROP" "Drop some lines"
git -C "$st" diff main...feat >"$tmp/stale.diff"
printf '{"number":'"$PR_STALE_NUMBER"',"title":"Drop some lines","body":"","author":{"login":"t"},"url":"https://example.com/pr/8","baseRefName":"main","headRefName":"feat","headRefOid":"%s","createdAt":"2026-01-05T10:00:00Z","isDraft":false,"closingIssuesReferences":[],"commits":[]}\n' "$(git -C "$st" rev-parse feat)" >"$tmp/pr-stale.json"
git clone -q --no-local "$st" "$tmp/pr-stale"
git -C "$tmp/pr-stale" update-ref refs/remotes/origin/main "$old_base"
git -C "$tmp/pr-stale" update-ref refs/heads/main "$old_base"
(cd "$tmp/pr-stale" && PATH="$tmp/fakebin:$PATH" FAKE_PR_JSON="$tmp/pr-stale.json" FAKE_PR_DIFF="$tmp/stale.diff" node "$scripts/overview.mjs" "$PR_STALE_NUMBER" --repo o/r --out "$tmp/out-stale" >"$tmp/pr-stale.log" 2>&1)
check "blame: PR mode, stale local base" 0 $?
stale_json="$tmp/out-stale/overview-8.json"
if [ -f "$stale_json" ]; then
  stale_all="$(field "$stale_json" 'r.items.filter((i) => /last changed in/i.test(i.text)).map((i) => i.file + ": " + i.text)')"
  [ "$stale_all" = "[]" ] || { echo "  blame stale base: PR mode gave blame items, want none for any file (a.js's lines moved, so its items would be wrong): $stale_all"; fails=$((fails+1)); }
else
  echo "  blame stale base: no overview-8.json: $(cat "$tmp/pr-stale.log")"; fails=$((fails+1))
fi

# A repeated line, in --git mode: the same text sits at two lines with different last commits. Blame at the real merge-base names the
# right one. (The content check cannot tell the two apart; only reading the old side from the same refs as the diff does.)
dp="$tmp/dup"; mkdir -p "$dp"
git -C "$dp" init -q -b main; git -C "$dp" config user.email t@example.com; git -C "$dp" config user.name t
seq 1 "$DUP_LINES" | sed 's/^/line /' >"$dp/a.js"; perl -pi -e 's/^line '"$BRACE_FIRST_LINE"'$/}/' "$dp/a.js"
git -C "$dp" add -A; git -C "$dp" commit -q -m "A: brace at 10"
perl -pi -e 's/^line '"$BRACE_SECOND_LINE"'$/}/' "$dp/a.js"; git -C "$dp" commit -q -a -m "B: brace at 12"
{ printf 'h1\nh2\n'; cat "$dp/a.js"; } >"$dp/a.new"; mv "$dp/a.new" "$dp/a.js"; git -C "$dp" commit -q -a -m "C: header on main"
git -C "$dp" checkout -q -b feat
perl -ni -e 'print unless $. == '"$DUP_DROP_LINE" "$dp/a.js"; git -C "$dp" commit -q -a -m "Drop brace from A"
(cd "$dp" && node "$scripts/overview.mjs" --git main...feat --number "$PR_DUP_NUMBER" --title "Drop brace" --out "$tmp/out" >"$tmp/dup.log" 2>&1)
check "blame: tour --git with a repeated line" 0 $?
dup_text="$(field "$tmp/out/overview-24.json" '(r.items.find((i) => i.source === "fact" && i.file === "a.js" && /last changed in/i.test(i.text)) || {}).text || ""')"
contains "blame repeated line: names the commit that wrote the removed brace" "A: brace at 10" "$dup_text"
lacks "blame repeated line: not the commit that wrote the other brace" "B: brace at 12" "$dup_text"

# The cap: twelve hunks that remove lines (each last changed by its own commit) give exactly ten blame items, the first ten in reading order.
cp_="$tmp/cap"; mkdir -p "$cp_"
git -C "$cp_" init -q -b main; git -C "$cp_" config user.email t@example.com; git -C "$cp_" config user.name t
lines many "$MANY_LINES" >"$cp_/many.js"; git -C "$cp_" add -A; git -C "$cp_" commit -q -m "Create many"
for k in $(seq 1 "$REGION_HUNKS"); do
  n=$((k * "$REGION_STEP")); perl -pi -e 's/^(export const many'"$n"' = )(\d+);/${1}1$2;/' "$cp_/many.js"
  git -C "$cp_" add -A; git -C "$cp_" commit -q -m "$(printf 'Region %02d edit' "$k")"
done
git -C "$cp_" branch feat
lines other "$OTHER_FILE_LINES" >"$cp_/other.js"; git -C "$cp_" add -A; git -C "$cp_" commit -q -m "Base moved on"
git -C "$cp_" checkout -q feat
sed '15d;30d;45d;60d;75d;90d;105d;120d;135d;150d;165d;180d' "$cp_/many.js" >"$cp_/many.new"; mv "$cp_/many.new" "$cp_/many.js"
git -C "$cp_" add -A; git -C "$cp_" commit -q -m "Remove regions"
(cd "$cp_" && node "$scripts/overview.mjs" --git main...feat --number "$PR_CAP_NUMBER" --title "Remove regions" --out "$tmp/out" >"$tmp/cap.log" 2>&1)
check "blame: tour --git with twelve hunks" 0 $?
cap_json="$tmp/out/overview-23.json"
[ "$(field "$cap_json" 'r.files.find((f) => f.path === "many.js").hunks.filter((h) => h.lines.some((l) => l.t === "del")).length')" = "${WANT_DELETING_HUNKS}" ] \
  || { echo "  blame cap: the fixture does not give twelve hunks that remove lines"; fails=$((fails+1)); }
[ "$(field "$cap_json" 'r.items.filter((i) => /last changed in/i.test(i.text)).length')" = "${WANT_CAP_ITEMS}" ] \
  || { echo "  blame cap: $(field "$cap_json" 'r.items.filter((i) => /last changed in/i.test(i.text)).length') blame items, want exactly 10"; fails=$((fails+1)); }
subjects="$(field "$cap_json" 'r.items.filter((i) => /last changed in/i.test(i.text)).map((i) => (i.text.match(/Region (\d+) edit/) || [])[1]).sort()')"
[ "$subjects" = "$WANT_REGION_SUBJECTS" ] \
  || { echo "  blame cap: the ten items name regions $subjects, want 01 to 10 (the first ten hunks)"; fails=$((fails+1)); }

exit "$fails"
