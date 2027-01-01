#!/usr/bin/env bash
# The /idea skill. Text checks only: no network, no tracker, nothing is written outside a mktemp
# folder. Covers:
#   1. kit/skills/idea/SKILL.md: lint passes (kit/bin/checks/check-skill.mjs, 0 FAIL and 0 WARN), metadata complete (the check
#      kit/bin/doctor makes, repeated here because doctor runs every hook test and takes a minute), the description, the
#      eight steps of the skill's text and the size it files with, no tracker product name.
#   2. tests/tracker/file.test.sh covers search and new (that file, not this one).
# Also the docs and skills that point at /idea: stages.md "Where the owner acts", the project adapter's `search` row, the
# /planning and /build intake lines.
#
# Each check names the phrase it needs in its failure message. Phrases are fixed strings or short regexes, case ignored
# (has, hasnt) unless the check is hasfix, which keeps case.
#
# Interface this file fixes beyond the brief (test author's reading, so a builder may dispute it):
#   - the search runs on key words of the idea, not on its whole text: file.sh's search is a fixed-string match, so a whole
#     sentence finds nothing (hands-on line 5, "/idea dark mode switch" after "dark mode toggle", needs a word). The skill
#     says `key words`.
#   - the skill is model-invoked: no `disable-model-invocation` line.
#   - the share value is `yes` or `no`; the licence follows it (docs/metadata.md: MIT for yes, own for no).
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

bad() { echo "  $1"; fails=$((fails+1)); }
skill_dir="kit/skills/idea"
skill="$skill_dir/SKILL.md"

# has FILE REGEX LABEL: the file holds a line matching the extended regex, case ignored.
has() { grep -Eiq -- "$2" "$1" 2>/dev/null || bad "$3 ($1 has no line matching: $2)"; }
# hasnt FILE REGEX LABEL: no line of the file matches.
hasnt() { ! grep -Eiq -- "$2" "$1" 2>/dev/null || bad "$3 ($1 still has a line matching: $2)"; }
# hasfix FILE STRING LABEL: the exact string (case kept) is in the file.
hasfix() { grep -qF -- "$2" "$1" 2>/dev/null || bad "$3 ($1 lacks the text: $2)"; }

node_run() { if command -v node >/dev/null 2>&1; then node "$@"; else mise exec -- node "$@"; fi; }

# --- the file, the lint, the metadata ---------------------------------------------------------------------------
if [ ! -f "$skill" ]; then
  bad "$skill does not exist"
else
  out="$(node_run kit/bin/checks/check-skill.mjs "$skill_dir" 2>&1)"; rc=$?
  check "check-skill passes on kit/skills/idea" 0 "$rc"
  contains "check-skill reports no warning" "OK (0 WARN)" "$out"

  fm="$(awk 'NR == 1 && $0 == "---" { f = 1; next } f && $0 == "---" { exit } f { print }' "$skill")"
  grep -Eq '^name:[[:space:]]*idea[[:space:]]*$' <<<"$fm" || bad "frontmatter name is not exactly idea"
  for k in origin licence share; do
    grep -Eq "^[[:space:]]*$k:[[:space:]]*[^[:space:]]" <<<"$fm" || bad "metadata lacks $k (doctor: 'skill idea: metadata lacks $k')"
  done
  grep -Eq '^[[:space:]]*origin:[[:space:]]*own[[:space:]]*$' <<<"$fm" || bad "metadata origin is not own"
  share="$(sed -n 's/^[[:space:]]*share:[[:space:]]*//p' <<<"$fm" | tr -d ' ')"
  licence="$(sed -n 's/^[[:space:]]*licence:[[:space:]]*//p' <<<"$fm" | tr -d ' ')"
  case "$share:$licence" in
    yes:MIT|no:own) ;;
    *) bad "share '$share' and licence '$licence' disagree with docs/metadata.md (yes with MIT, no with own)" ;;
  esac
  ! grep -Eq '^disable-model-invocation:[[:space:]]*true' <<<"$fm" || bad "idea is typed-only; the model may start it on the owner's explicit words"

  desc="$(node_run --input-type=module -e '
    import { readFileSync } from "node:fs";
    import { parseFrontmatter } from "./kit/bin/checks/check-skill.mjs";
    process.stdout.write(parseFrontmatter(readFileSync(process.argv[1], "utf8")).fm.description || "");' "$skill")"
  [ -n "$desc" ] || bad "idea has no description"
  contains "description: the explicit words 'add this to the backlog'" "add this to the backlog" "$(tr 'A-Z' 'a-z' <<<"$desc")"
  contains "description: the explicit words 'note this for later'" "note this for later" "$(tr 'A-Z' 'a-z' <<<"$desc")"
  grep -Eiq "never.*(own finding|findings)|(own finding|findings).*never|not.*(own finding|findings)" <<<"$desc" ||
    bad "description does not say /idea is never used for an agent's own finding (words: never, own finding)"
  contains "description starts with 'Use when'-style trigger words" "use when" "$(tr 'A-Z' 'a-z' <<<"$desc")"
  ! grep -Eiq 'not for[^.]*sizing' <<<"$desc" || bad "description still says 'Not for ... sizing'"
  grep -Eiq 'not for[^.]*planning' <<<"$desc" || bad "description no longer says it is not for planning"
  grep -Eiq 'not for[^.]*starting the work' <<<"$desc" || bad "description no longer says it is not for starting the work"
fi

# --- the skill's text: the brief's eight steps -------------------------------------------------------------------------------
if [ -f "$skill" ]; then
  # 1. reads the project's section and agent-kit.json; no tracker.new -> the project's own idea skill file, else stop
  hasfix "$skill" 'Task tracking' "step 1: reads the project's 'Task tracking' section"
  hasfix "$skill" 'agent-kit.json' "step 1: reads agent-kit.json"
  hasfix "$skill" 'tracker.new' "step 1 and 6: names the tracker.new key"
  hasfix "$skill" 'own `idea` skill file' "step 1: a project with its own \`idea\` skill file and no tracker.new follows that file"
  hasfix "$skill" 'this folder has no tracker set up' "step 1: the words 'this folder has no tracker set up'"
  has "$skill" 'this folder has no tracker set up.*stop|stop.*this folder has no tracker set up' "step 1: says it stops (same sentence as the no-tracker words)"
  hasfix "$skill" "the project's own" "says the project's own idea file takes over when the harness loads the kit's"
  # 2. one item
  has "$skill" 'one `?/idea`?.*one item|everything in one' "step 2: everything in one /idea is one item"
  has "$skill" 'separate' "step 2: unless the owner asks for separate ones"
  # 3. at most two questions in one message
  hasfix "$skill" 'at most two questions' "step 3: at most two questions"
  has "$skill" 'at most two questions.*one message|one message.*at most two questions' "step 3: the two questions go in one message"
  # 4. duplicate search
  hasfix "$skill" 'tracker.search' "step 4: names the tracker.search key"
  has "$skill" 'up to three' "step 4: shows up to three hits"
  has "$skill" 'their ids' "step 4: shows the hits with their ids"
  hasfix "$skill" 'file anyway' "step 4: on a hit, asks whether to file anyway"
  hasfix "$skill" 'no duplicate search: tracker.search is not set' "step 4: the exact words without the key"
  has "$skill" 'key words' "step 4: searches on key words, not the whole text (file.sh search is a fixed-string match)"
  # 5. title and body
  has "$skill" 'at most six lines' "step 5: the body is at most six lines"
  has "$skill" 'no spec, no done when lines' "step 5: no spec, no Done when lines"
  hasnt "$skill" 'no size, no spec' "step 5: 'No size, no spec' loses 'No size'"
  has "$skill" 'size.*argument.*tracker\.new|tracker\.new.*size.*argument|argument.*tracker\.new.*size' "step 5: the size is an argument of tracker.new, not part of the body"
  has "$skill" 'secrets' "step 5: no secrets"
  has "$skill" 'money figures' "step 5: no money figures"
  has "$skill" 'real people' "step 5: no real people's names"
  hasfix "$skill" 'private/' "step 5: nothing from a private/ folder"
  has "$skill" 'Never send a private path' "step 5: keep local paths off the card"
  # 6. files with tracker.new under the write mode
  has "$skill" 'write mode' "step 6: follows the project's write mode"
  hasfix "$skill" '`ask`' "step 6: names the ask mode"
  hasfix "$skill" '`never`' "step 6: names the never mode"
  has "$skill" 'whether the session files it or the owner does' "step 6: in ask, asks whether the session files it or the owner does"
  has "$skill" 'for the owner to file' "step 6: in never, shows the text for the owner to file"
  # 7. tells the owner id, title and link in one line
  has "$skill" 'the id, the title and the link' "step 7: tells the owner the id, the title and the link"
  has "$skill" 'one line' "step 7: in one line"
  # 8. back to the work
  has "$skill" 'go back to what the session was doing' "step 8: goes back to what the session was doing"
  has "$skill" 'do not start on the idea' "step 8: does not start on the idea"
  # the size: estimated after the duplicate search by the rule in stages.md
  has "$skill" 'estimat' "step 4: estimates the size"
  hasfix "$skill" 'Estimating a size' "points at the rule's one home in stages.md"
  in_line() {   # in_line LABEL REGEX...: one line of the skill matches every regex, case ignored
    local label="$1" lines re; shift
    lines="$(cat "$skill")"
    for re in "$@"; do lines="$(grep -Ei -- "$re" <<<"$lines")"; done
    [ -n "$lines" ] || bad "$label (no line of $skill matches all of: $*)"
  }
  search_at="$(grep -n -m 1 'tracker\.search' "$skill" | cut -d: -f1)"
  estimate_at="$(grep -n -i 'estimat' "$skill" | awk -F: -v after="${search_at:-0}" '$1 >= after { print $1; exit }')"
  [ -n "$estimate_at" ] || bad "the estimate does not come after the duplicate search"
  hasfix "$skill" 'tracker.new <SIZE>' "enough information: files with tracker.new <SIZE>"
  has "$skill" 'size (M|<SIZE>|<X>): <(one )?reason>' "tells the owner 'size M: <one reason>'"
  in_line "not enough: asks for the missing information or a size" 'missing' 'size'
  in_line "not enough: files nothing until answered" 'size' 'file nothing until'
  in_line "not enough: one message, at most two questions in all" 'size' 'one message|at most two'
  in_line "mode ask shows the size and its reason" '`ask`' 'size' 'reason'
  in_line "mode never shows the size and its reason" '`never`' 'size' 'reason'
  in_line "an estimate field with no tracker.sizes map: filed without a size, said so" 'tracker\.sizes' 'without a size'
  in_line "an agent: tracker.new gets the size in the text passed on" 'agent:' 'size'

  # the project's own filing rules
  has "$skill" 'filing rules|Task tracking.*(label|type|module)' "the project's own filing rules (a module label, a type) belong in its Task tracking section and the skill follows them"
fi

# --- no tracker product or code host in the skill (tests/delivery/host-neutral.test.sh scans only the four stage skills, kit/docs,
# kit/agents, the project templates and kit/README.md, not kit/skills/idea; check-skill.mjs checks only share: yes skills) ---
if [ -d "$skill_dir" ]; then
  for f in "$skill_dir"/*.md; do
    [ -f "$f" ] || continue
    hit="$(awk '
      BEGIN {
        names = "(^|[^a-z0-9])(github|gitlab|bitbucket|trello|jira|asana|clickup|youtrack|basecamp|monday\\.com)($|[^a-z0-9])"
        caps  = "(^|[^A-Za-z0-9])(Linear|Shortcut)($|[^A-Za-z0-9])"
        cmds  = "(^|[^A-Za-z0-9])(gh|glab)([ `]|$)"
      }
      { lc = tolower($0) }
      ($0 ~ cmds) || (lc ~ names) || ($0 ~ caps) || (lc ~ /pull request/) || (lc ~ /merge request/) { printf "%d: %s\n", NR, $0 }' "$f")"
    [ -z "$hit" ] || bad "$f names a tracker, a code host or a pull request (say 'the project's tracker', 'change request'):
$hit"
    # unslop: no em dash, en dash or hyphen used as a dash
    grep -nE '[^[:space:]] [-–—] |[–—]' "$f" >"$tmp/dash" 2>/dev/null && bad "$f has a dash used as punctuation: $(head -n 1 "$tmp/dash")"
  done
fi

# --- the docs and skills that point at /idea ---------------------------------------------------------------------------------
# stages.md, "Where the owner acts": the owner files an item with /idea or in the tracker
sect="$(awk '/^## Where the owner acts/ { f = 1; next } f && /^## / { exit } f' kit/docs/stages.md)"
contains "stages.md 'Where the owner acts' mentions /idea" '/idea' "$sect"
grep -E '/idea' <<<"$sect" | grep -Eiq 'tracker' || bad "stages.md 'Where the owner acts': the /idea line does not say 'or in the tracker'"
# project-adapter.md: the search row says who reads it (it said 'no stage yet')
row="$(grep -E '^\| `tracker\.search`' kit/docs/project-adapter.md)"
[ -n "$row" ] || bad "project-adapter.md has no tracker.search row"
contains "project-adapter.md: the tracker.search row names /idea as its reader" '/idea' "$row"
lacks "project-adapter.md: the tracker.search row no longer says 'no stage yet'" 'no stage yet' "$row"
# /planning and /build intake: name /idea first, then the adapter command
for s in planning build; do
  line="$(grep -E 'tracker\.show` exits non-zero' "kit/skills/$s/SKILL.md")"
  [ -n "$line" ] || { bad "kit/skills/$s/SKILL.md: the intake line 'tracker.show exits non-zero' is gone"; continue; }
  pi="$(awk -v s="$line" 'BEGIN { print index(s, "/idea") }')"
  pn="$(awk -v s="$line" 'BEGIN { print index(s, "tracker.new") }')"
  [ "$pi" -gt 0 ] || bad "kit/skills/$s/SKILL.md: the intake line does not name /idea"
  { [ "$pi" -gt 0 ] && [ "$pn" -gt 0 ] && [ "$pi" -lt "$pn" ]; } || bad "kit/skills/$s/SKILL.md: the intake line must name /idea before tracker.new"
done
[ "$fails" -eq 0 ] || exit 1
exit 0
