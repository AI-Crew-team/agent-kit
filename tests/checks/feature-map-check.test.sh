#!/usr/bin/env bash
# kit/project-checks/feature-map.sh: a project with a verification skill (.claude/skills/verify-*/features/) must
# keep a feature map the kit can read. Exit codes as kit/project-checks/README.md: 0 done, 1 missing (line 1 names the first problem,
# the lines after it give the exact edit), 2 does not apply (no verify-*/features/ folder). The five failures:
#   (a) the folder has no README.md  (b) a feature file is not listed in the README (link target or backticks)
#   (c) no `channel:` or `paths:` in the frontmatter, or a channel that is not script, browser, desktop or chrome
#   (d) no `## How to get to it (user POV)` heading  (e) no line that starts with `Status:`
# Also: kit/bin/checks/project-checks and kit/bin/doctor --project run it, and the check reads and never writes. Projects here
# are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_NOT_APPLICABLE=2
readonly TAIL_FROM="+2"
readonly SHA_BITS=256
readonly MIN_PROBLEM_LINES=3
readonly CHANGELOG_LINE=2
fixture   # $tmp, a fake kit repo ($repo) for the doctor part, and the trap that removes $tmp
tmp="$(cd "$tmp" && pwd -P)"
chk="$src/kit/project-checks/feature-map.sh"
runner="$src/kit/bin/checks/project-checks"
[ -f "$chk" ] || { echo "  kit/project-checks/feature-map.sh is missing"; fails=$((fails+1)); }

p="$tmp/p"
F=""   # the features folder of the project made by fresh
fresh() { rm -rf "$p"; F="$p/.claude/skills/verify-x/features"; mkdir -p "$F"; }
feat() {   # feat FOLDER NAME [CHANNEL]: a complete feature file
  cat >"$1/$2" <<EOF
---
channel: ${3:-script}
paths:
  - apps/api/src/${2%.md}/**
  - apps/web/src/${2%.md}/**
---
# Feature ${2%.md}

One paragraph that says what the feature does.

Status: proven on 2026-12-10 (evidence in the main folder): the steps below ran.

## Sub-features

- one

## How to get to it (user POV)

Open the app and press the button.

## Driving it with drive

Run the driver.

## Gotchas

- none
EOF
}
readme() {   # readme FOLDER LINE...: an index with one list line per argument
  local dir="$1"; shift
  { printf '# Map\n\nThe index of the features.\n\n## Features\n\n'; printf -- '- %s\n' "$@"; } >"$dir/README.md"
}
good() {   # good: three listed features, one per link style, one per channel
  fresh
  feat "$F" todos.md script; feat "$F" habits.md browser; feat "$F" contacts.md desktop
  readme "$F" '[To-dos](./todos.md): add one.' '[Habits](habits.md): tick one.' '[Contacts](./contacts.md): add a person.'
}
run() { out="$(bash "$chk" "$p" 2>/dev/null)"; rc=$?; first="$(head -n 1 <<<"$out")"; rest="$(tail -n "$TAIL_FROM" <<<"$out")"; }
snap() { (cd "$1" && { find . | sort; find . -type f -exec shasum -a "$SHA_BITS" {} + | sort; }); }
# fails_with LABEL: the run just made exits 1 and line 1 names every word given after the label
fails_with() {
  local label="$1"; shift
  check "$label" 1 "$rc"
  [ -n "$first" ] || { echo "  $label: line 1 is empty"; fails=$((fails+1)); }
  local w; for w in "$@"; do contains "$label: line 1 names '$w'" "$w" "$first"; done
}

# --- a project without a verification skill, or without its features folder, does not apply ----------------------------------------
fresh; rm -rf "$p/.claude"; run; check "an empty folder" "$EXIT_NOT_APPLICABLE" "$rc"
fresh; rm -rf "$p/.claude/skills/verify-x/features"; run; check "verify-x with no features folder" "$EXIT_NOT_APPLICABLE" "$rc"
fresh; rm -rf "$p/.claude/skills/verify-x"; mkdir -p "$p/.claude/skills/other/features"; feat "$p/.claude/skills/other/features" todos.md; run
check "a features folder under a skill that is not verify-*" "$EXIT_NOT_APPLICABLE" "$rc"
fresh; rm -rf "$p/.claude"; mkdir -p "$p/features"; feat "$p/features" todos.md; run; check "a features folder outside .claude/skills" "$EXIT_NOT_APPLICABLE" "$rc"
fresh; rm -rf "$p/.claude"; mkdir -p "$p/.claude/skills/verify-x"; echo "# skill" >"$p/.claude/skills/verify-x/SKILL.md"; run
check "a verification skill with no features folder at all" "$EXIT_NOT_APPLICABLE" "$rc"

# --- a good map exits 0 and prints nothing -----------------------------------------------------------------------------------------
good; run; check "a good map" 0 "$rc"
[ -z "$out" ] || { echo "  a passing check printed: $out"; fails=$((fails+1)); }
# the folder may hold more than feature files: other file types and sub-folders are not features
good; echo "notes" >"$F/notes.txt"; mkdir -p "$F/journeys"; echo "x" >"$F/journeys/one.mjs"; run; check "non-.md files and sub-folders are ignored" 0 "$rc"
# the check asks for the five things only: a lean feature file that has them passes
good; printf -- '---\nchannel: script\npaths:\n  - src/**\n---\n# Lean\n\nOne paragraph.\n\nStatus: not run yet.\n\n## How to get to it (user POV)\n\nOpen it.\n' >"$F/todos.md"
run; check "a feature file with only the five required things" 0 "$rc"
# the check is run with another folder as the working directory
good; out="$(cd / && bash "$chk" "$p" 2>/dev/null)"; rc=$?; check "run from another working directory" 0 "$rc"

# --- channels: script, browser and desktop pass, and chrome is read as browser; anything else fails (c) -----------------------------------
for ch in script browser desktop chrome; do
  good; feat "$F" todos.md "$ch"; run; check "channel $ch" 0 "$rc"
done
good; feat "$F" todos.md mobile; run; fails_with "channel mobile" "todos.md" "channel"; contains "channel mobile: names the bad value" "mobile" "$first"
good; feat "$F" todos.md Script; run; check "channel Script (capitalised) is not one of the names" 1 "$rc"
good; feat "$F" todos.md "script, browser"; run; check "two channels in one line" 1 "$rc"
good; perl -pi -e 's/^channel: .*/channel:/' "$F/todos.md"; run; fails_with "an empty channel" "todos.md" "channel"
good; perl -ni -e 'print unless /^channel:/' "$F/todos.md"; run; fails_with "no channel" "todos.md" "channel"
good; perl -ni -e 'print unless /^paths:/ || /^  - apps/' "$F/todos.md"; run; fails_with "no paths" "todos.md" "paths"
good; perl -ni -e 'print unless /^(channel|paths):/ || /^  - apps/' "$F/todos.md"; run; fails_with "neither channel nor paths" "todos.md"
# no frontmatter at all
good; printf '# Feature todos\n\nOne paragraph.\n\nStatus: ran.\n\n## How to get to it (user POV)\n\nx\n' >"$F/todos.md"; run
fails_with "no frontmatter" "todos.md"
# the keys must sit in the frontmatter, not in the body
good; printf -- '---\ntitle: x\n---\n# Feature todos\n\nOne paragraph.\n\nchannel: script\npaths:\n  - src/**\n\nStatus: ran.\n\n## How to get to it (user POV)\n\nx\n' >"$F/todos.md"
run; check "channel: and paths: in the body, not the frontmatter" 1 "$rc"
# the same text, once inside the frontmatter, passes
good; printf -- '---\ntitle: x\nchannel: script\npaths:\n  - src/**\n---\n# Feature todos\n\nOne paragraph.\n\nStatus: ran.\n\n## How to get to it (user POV)\n\nx\n' >"$F/todos.md"
run; check "channel: and paths: among other frontmatter keys" 0 "$rc"

# --- (a) no README.md -----------------------------------------------------------------------------------------------------------------
good; rm "$F/README.md"; run; fails_with "(a) no README.md" "README.md"
[ -n "$rest" ] || { echo "  (a): no edit line after line 1"; fails=$((fails+1)); }
contains "(a): the edit names README.md" "README.md" "$rest"
good; rm "$F/README.md"; mv "$F/todos.md" "$F/readme-todos.md"; run; check "(a) a file whose name only contains readme is no README.md" 1 "$rc"

# --- (b) a feature file is not listed in the README ----------------------------------------------------------------------------------
good; feat "$F" extra.md; run; fails_with "(b) a feature file the README lacks" "extra.md" "README.md"
[ -n "$rest" ] || { echo "  (b): no edit line after line 1"; fails=$((fails+1)); }
contains "(b): the edit names the file" "extra.md" "$rest"
# the ways to list a feature that pass
for style in '[To-dos](./todos.md): add one.' '[To-dos](todos.md): add one.' '`todos.md`: add one.' '[`todos.md`](./todos.md)'; do
  good; feat "$F" only.md; readme "$F" "$style" '[Only](only.md)' '`habits.md`' '`contacts.md`'; run; check "listed as: $style" 0 "$rc"
done
# not listed: a bare name, the name without .md, a longer name that ends with it, a link to another file
good; readme "$F" '[To-dos](./todos.md)' '[Habits](./habits.md)' 'contacts.md is also here, but only as words.'; run
fails_with "(b) a bare file name in prose" "contacts.md"
good; readme "$F" '[To-dos](./todos.md)' '[Habits](./habits.md)' 'Contacts: add a person.' '`contacts`'; run
fails_with "(b) the name without .md" "contacts.md"
good; feat "$F" my-todos.md; run; fails_with "(b) my-todos.md is not todos.md" "my-todos.md" "README.md"
good; readme "$F" '[To-dos](./todos.md)' '[Habits](./habits.md)' '[Contacts](./people.md)'; run; fails_with "(b) a link to a file with another name" "contacts.md"
# a README that lists a feature does not list the one in another verification skill's folder
good; mkdir -p "$p/.claude/skills/verify-y/features"; feat "$p/.claude/skills/verify-y/features" todos.md; readme "$p/.claude/skills/verify-y/features" '[Other](./other.md)'
feat "$p/.claude/skills/verify-y/features" other.md; run; fails_with "(b) verify-y lists todos.md in verify-x's README only" "todos.md"

# --- (c) names the file and the key; see the channel cases above --------------------------------------------------------------------
# --- (d) no "How to get to it (user POV)" heading ------------------------------------------------------------------------------------
good; perl -ni -e 'print unless /^## How to get to it/' "$F/habits.md"; run; fails_with "(d) no How to get to it heading" "habits.md" "How to get to it (user POV)"
[ -n "$rest" ] || { echo "  (d): no edit line after line 1"; fails=$((fails+1)); }
contains "(d): the edit names the file" "habits.md" "$rest"
good; perl -pi -e 's/^## How to get to it \(user POV\)/## How to get to it/' "$F/habits.md"; run; fails_with "(d) the heading without (user POV)" "habits.md" "How to get to it (user POV)"
good; perl -pi -e 's/^## How to get to it \(user POV\)/How to get to it (user POV)/' "$F/habits.md"; run; check "(d) the text without the ## marks" 1 "$rc"
good; perl -pi -e 's/^## How to get to it \(user POV\)/Remember: ## How to get to it (user POV) comes next./' "$F/habits.md"; run
check "(d) the heading text inside a sentence is no heading" 1 "$rc"

# --- (e) no line that starts with Status: --------------------------------------------------------------------------------------------
good; perl -ni -e 'print unless /^Status:/' "$F/contacts.md"; run; fails_with "(e) no Status line" "contacts.md" "Status:"
[ -n "$rest" ] || { echo "  (e): no edit line after line 1"; fails=$((fails+1)); }
contains "(e): the edit names the file" "contacts.md" "$rest"
good; perl -pi -e 's/^Status: (.*)/The Status: $1/' "$F/contacts.md"; run; fails_with "(e) Status: in the middle of a line" "contacts.md" "Status:"
good; perl -pi -e 's/^Status: /Status of the run: /' "$F/contacts.md"; run; check "(e) Status of the run is not Status:" 1 "$rc"
good; perl -pi -e 's/^Status: (.*)/Status: not run yet./' "$F/contacts.md"; run; check "(e) a Status: line that says not run yet" 0 "$rc"
good; perl -pi -e 's/^Status:/status:/' "$F/contacts.md"; run; check "(e) lower-case status: is not Status:" 1 "$rc"

# --- every problem is listed, one per line, and the files that are fine are not named ------------------------------------------------
good; perl -ni -e 'print unless /^Status:/' "$F/todos.md"; perl -ni -e 'print unless /^## How to get to it/' "$F/contacts.md"; feat "$F" extra.md; run
check "three problems in three files" 1 "$rc"
for f in todos.md contacts.md extra.md; do contains "three problems: $f is named" "$f" "$out"; done
lacks "three problems: habits.md is fine and not named" "habits.md" "$out"
[ "$(grep -c . <<<"$out")" -ge "$MIN_PROBLEM_LINES" ] || { echo "  three problems: fewer than three lines"; fails=$((fails+1)); }
# the first problem is on line 1 and is one of the three
case "$first" in *todos.md*|*contacts.md*|*extra.md*) ;; *) echo "  three problems: line 1 names none of them: '$first'"; fails=$((fails+1)) ;; esac
# one file with two problems is named for each
good; perl -ni -e 'print unless /^Status:/ || /^## How to get to it/' "$F/habits.md"; run; check "two problems in one file" 1 "$rc"
contains "two problems in one file: Status:" "Status:" "$out"; contains "two problems in one file: the heading" "How to get to it (user POV)" "$out"

# --- two verification skills: each features folder is checked --------------------------------------------------------------------------
good; mkdir -p "$p/.claude/skills/verify-y/features"; feat "$p/.claude/skills/verify-y/features" more.md; readme "$p/.claude/skills/verify-y/features" '[More](./more.md)'
run; check "two good maps" 0 "$rc"
rm "$p/.claude/skills/verify-y/features/README.md"; run; fails_with "the second skill has no README.md" "README.md"
readme "$p/.claude/skills/verify-y/features" '[More](./more.md)'; perl -ni -e 'print unless /^Status:/' "$p/.claude/skills/verify-y/features/more.md"; run
fails_with "the second skill's feature has no Status:" "more.md" "Status:"
# a skill with no features folder next to a good one does not make the project fail
good; mkdir -p "$p/.claude/skills/verify-z"; echo "# skill" >"$p/.claude/skills/verify-z/SKILL.md"; run; check "a second verify skill with no features folder" 0 "$rc"

# --- the runner: kit/bin/checks/project-checks ------------------------------------------------------------------------------------------------
[ -x "$runner" ] || { echo "  kit/bin/checks/project-checks is missing"; fails=$((fails+1)); }
fresh; rm -rf "$p/.claude"; rout="$("$runner" "$p" --all 2>&1)"; rrc=$?; check "runner: no verification skill" 0 "$rrc"
contains "runner: no skill is skipped" "skip feature-map" "$rout"
good; rout="$("$runner" "$p" --all 2>&1)"; rrc=$?; check "runner: a good map" 0 "$rrc"; contains "runner: a good map is ok" "ok   feature-map" "$rout"
good; perl -ni -e 'print unless /^Status:/' "$F/todos.md"; rout="$("$runner" "$p" 2>&1)"; rrc=$?; check "runner: a feature without Status:" 1 "$rrc"
contains "runner: FAIL line" "FAIL feature-map: " "$rout"; contains "runner: line 1 of the check follows" "todos.md" "$(grep '^FAIL feature-map' <<<"$rout")"
contains "runner: the edit lines follow" "todos.md" "$(tail -n "$TAIL_FROM" <<<"$rout")"
good; rm "$F/README.md"; rout="$("$runner" "$p" 2>&1)"; rrc=$?; check "runner: no README.md" 1 "$rrc"
contains "runner: no README.md is named" "FAIL feature-map: " "$rout"; contains "runner: README.md" "README.md" "$rout"

# --- doctor --project runs it through project-checks (a copy of the kit in the fixture repo, as tests/doctor/live.test.sh does) ---------
kit="$repo/kit"; mkdir -p "$kit/bin" "$kit/skills/alpha" "$kit/rules" "$kit/settings/claude" "$kit/agents" "$kit/docs"
cp -R "$src"/kit/bin/. "$kit/bin/"; cp "$src/kit/budgets.json" "$src/kit/tiers.json" "$kit/"; cp -R "$src/kit/project-checks" "$kit/"
printf -- '---\nname: alpha\ndescription: Does alpha things.\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nBody\n' >"$kit/skills/alpha/SKILL.md"
printf '# rules\n- one\n' >"$kit/rules/AGENTS.global.md"
printf '| Rule | Why |\n|---|---|\n| one | it broke |\n' >"$kit/rules/AGENTS.global.why.md"
echo '{"permissions": {"deny": ["NotebookEdit"]}}' >"$kit/settings/claude/base.json"
echo "doc" >"$kit/docs/stages.md"
printf -- '---\nname: finder\ndescription: Finds.\ntier: light\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nFind it.\n' >"$kit/agents/finder.md"
[ -f "$kit/project-checks/feature-map.sh" ] || { echo "  the doctor fixture has no project-checks/feature-map.sh"; fails=$((fails+1)); }
good; echo '# p' >"$p/AGENTS.md"
dout="$("$kit/bin/doctor" --project "$p" 2>&1)"; drc=$?; check "doctor: a good map" 0 "$drc"
contains "doctor: feature-map is one of the passing checks" "project checks: 1 pass" "$dout"
perl -ni -e 'print unless /^Status:/' "$F/todos.md"
dout="$("$kit/bin/doctor" --project "$p" 2>&1)"; drc=$?; check "doctor: a feature without Status:" 1 "$drc"
contains "doctor: names the check" "FAIL project check feature-map: " "$dout"; contains "doctor: line 1 names the file" "todos.md" "$(grep 'project check feature-map' <<<"$dout")"
contains "doctor: line 1 names Status:" "Status:" "$(grep 'project check feature-map' <<<"$dout")"
rm -rf "$p/.claude"
dout="$("$kit/bin/doctor" --project "$p" 2>&1)"; drc=$?; check "doctor: no verification skill" 0 "$drc"; lacks "doctor: no skill, no feature-map failure" "feature-map" "$dout"

# --- the check reads and never writes ---------------------------------------------------------------------------------------------------
good; before="$(snap "$p")"; run; check "read-only: a good map still passes" 0 "$rc"
[ "$before" = "$(snap "$p")" ] || { echo "  the check changed a good tree"; fails=$((fails+1)); }
perl -ni -e 'print unless /^Status:/' "$F/todos.md"; feat "$F" extra.md; rm "$F/habits.md"
before="$(snap "$p")"; run; check "read-only: a bad map still fails" 1 "$rc"
[ "$before" = "$(snap "$p")" ] || { echo "  the check changed a bad tree"; fails=$((fails+1)); }
rm "$F/README.md"; before="$(snap "$p")"; run; check "read-only: no README.md still fails" 1 "$rc"
[ "$before" = "$(snap "$p")" ] || { echo "  the check wrote a README.md or other file"; fails=$((fails+1)); }
fresh; rm -rf "$p/.claude"; mkdir -p "$p/.claude/skills/verify-x"; before="$(snap "$p")"; run; check "read-only: no features folder" "$EXIT_NOT_APPLICABLE" "$rc"
[ "$before" = "$(snap "$p")" ] || { echo "  the check created the features folder"; fails=$((fails+1)); }

# --- line 2 is the changelog comment (kit/project-checks/README.md) -----------------------
line2="$(sed -n "${CHANGELOG_LINE}p" "$chk" 2>/dev/null)"
case "$line2" in "# changelog: "?*) ;; *) echo "  line $CHANGELOG_LINE of feature-map.sh is not a '# changelog: <first words>' comment: '$line2'"; fails=$((fails+1)) ;; esac
exit "$fails"
