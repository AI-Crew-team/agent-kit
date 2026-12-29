#!/usr/bin/env bash
# bin/public-docs: `write` fills the generated blocks of the public README.md and docs/ from the kit's own files, `check`
# fails on stale blocks, broken links, commands and files that do not exist, and the other rules of the public pages.
# The suite builds a tiny kit, launcher, data file and pages in a temp folder, copies the scripts there, and runs them.
# The real data file is read in one case only.
# reads: kit bin
source "$(dirname "$0")/../lib/lib.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
readonly EXIT_PROBLEM=1 EXIT_USAGE=2 TITLE_COUNT=4 SUPPORTED_TOOL_COUNT=3 LINK_LINE_OFFSET=2

run() { out="$("$@" 2>"$tmp/err")"; rc=$?; err="$(cat "$tmp/err")"; }
pd() { "$repo/bin/public-docs" "$@"; }

# mkskill ROOT NAME SHARE TOOLS [noauto]: a skill folder under ROOT; TOOLS is the text of the metadata.tools list.
mkskill() {
  mkdir -p "$1/$2"
  {
    printf -- '---\nname: %s\ndescription: "test"\n' "$2"
    [ "${5:-}" != noauto ] || printf 'disable-model-invocation: true\n'
    printf 'metadata:\n  origin: own\n  licence: MIT\n  share: %s\n  tools: [%s]\n---\nBody.\n' "$3" "$4"
  } >"$1/$2/SKILL.md"
}
# mkhook NAME SHARE [VARIABLE]: a hook folder in the fixture kit whose run.sh mentions VARIABLE.
mkhook() {
  mkdir -p "$repo/kit/hooks/$1"
  printf 'origin: own\nlicence: MIT\nshare: %s\n' "$2" >"$repo/kit/hooks/$1/meta.yaml"
  printf '#!/usr/bin/env bash\n# %s\n[ "${%s:-}" != off ] || exit 0\n' "$1" "${3:-AGENT_KIT_UNUSED}" >"$repo/kit/hooks/$1/run.sh"
}

# mkrepo: a fresh fixture repo in $repo, with the scripts, a kit, the data file, and a launcher in $site_src.
mkrepo() {
  n=$((${n:-0} + 1)); repo="$tmp/repo$n"
  mkdir -p "$repo/bin" "$repo/proof" "$repo/kit/bin" "$repo/kit/skills" "$repo/kit/settings/claude"
  cp "$src"/bin/public-docs "$src"/bin/public-docs.mjs "$repo/bin/" 2>/dev/null
  for p in claude codex antigravity linux; do : >"$repo/proof/$p.md"; done; : >"$repo/kit/bin/tool"
  mkskill "$repo/kit/skills" planning yes 'claude, codex'
  mkskill "$repo/kit/skills" beta yes claude noauto
  mkskill "$repo/kit/skills" gamma no 'claude, codex'
  mkskill "$repo/brain-template/skills" note-one yes 'claude, codex'
  mkskill "$repo/brain-template/skills" secret-one no 'claude, codex, antigravity'
  mkskill "$repo/brain/skills" decoy yes claude
  mkhook guard-a yes AGENT_KIT_GUARD_A
  mkhook guard-b yes
  mkhook reply-c yes AGENT_KIT_REPLY_C
  mkhook tell-d yes AGENT_KIT_TELL_D
  mkhook bg-e yes
  mkhook hidden-f no
  mkhook unlisted-g yes
  cat >"$repo/kit/settings/claude/deny.json" <<'DENY_EOF'
{ "permissions": { "deny": ["Read(~/.ssh/**)", "Read(/.claude.json)", "Bash(rm -rf*)", "Edit(/settings.json)", "Edit(~/keep/**)"] } }
DENY_EOF
  cat >"$repo/bin/public-docs.json" <<'DATA_EOF'
{
  "groups": ["First group", "Second group", "Empty group"],
  "skills": {
    "planning": { "group": "First group", "summary": "Plans the work." },
    "beta": { "group": "First group", "summary": "Builds it | fast." },
    "gamma": { "group": "Second group", "summary": "Draft only." },
    "note-one": { "group": "Second group", "summary": "Notes one thing." }
  },
  "hooks": {
    "guard-a": { "kind": "refuses", "summary": "Stops the first thing.", "off": "AGENT_KIT_GUARD_A" },
    "guard-b": { "kind": "refuses", "summary": "Stops the second thing." },
    "reply-c": { "kind": "sends-back", "summary": "Sends the reply back.", "off": "AGENT_KIT_REPLY_C" },
    "tell-d": { "kind": "tells", "summary": "Tells about the search.", "off": "AGENT_KIT_TELL_D" },
    "bg-e": { "kind": "background", "summary": "Works quietly." }
  },
  "unlistedHooks": { "unlisted-g": "carries a refusal of its own" },
  "tools": {
    "antigravity": { "prefix": "/", "proof": "proof/antigravity.md" },
    "claude": { "prefix": "/", "proof": "proof/claude.md" },
    "codex": { "prefix": "$", "proof": "proof/codex.md" },
    "muse": { "label": "Muse", "coming": true }
  },
  "systems": {
    "mac": { "label": "Mac", "byToolRuns": true },
    "linux": { "label": "Linux", "proof": "proof/linux.md" },
    "windows": { "label": "Windows", "coming": true }
  },
  "pending": { "/report-bug": "not built yet" }
}
DATA_EOF
}
# mutate JQ: change the fixture data file.
mutate() { jq "$1" "$repo/bin/public-docs.json" >"$tmp/data.json" && cp "$tmp/data.json" "$repo/bin/public-docs.json"; }

# mksite DIR: the folder the pages live in: a launcher, an install script, README.md with every generated block empty, docs/guide.md.
mksite() {
  mkdir -p "$1/docs"
  cat >"$1/agent-kit" <<'LAUNCHER_EOF'
#!/usr/bin/env bash
# agent-kit                    choose an account from the list and start it
# agent-kit claude-seo         start that account; anything after the name goes to the tool
# agent-kit add claude-seo     add an account
# agent-kit accounts           list your accounts
# agent-kit update             move every account to the newest version
# agent-kit check [ACCOUNT]    test that every part works
# agent-kit remove [ACCOUNT]   take the kit out of one account
set -euo pipefail
readonly READY=ready COMING=coming MANY=many ONE=one
# name | command | variable | usual folder | shown as | state | accounts
readonly TOOLS="claude|claude|CLAUDE_CONFIG_DIR|.claude|Claude Code|$READY|$MANY
codex|codex|CODEX_HOME|.codex|Codex|$READY|$MANY
antigravity|agy||.gemini|Antigravity|$READY|$ONE"
LAUNCHER_EOF
  printf '#!/usr/bin/env bash\n# AGENT_KIT_ONLY_INSTALL is read here\n' >"$1/install.sh"
  {
    printf '# Title\n\nIntro text.\n\n'
    for b in tools systems accounts skills skill-gaps hooks denied; do printf '<!-- generated: %s -->\n<!-- end generated -->\n\n' "$b"; done
    printf 'Closing text.\n'
  } >"$1/README.md"
  printf '# Guide\n\n## Setup\n\nText.\n\n## Setup\n\nMore.\n\n## What'"'"'s new?\n\nText.\n\n## Two words\n\nText.\n' >"$1/docs/guide.md"
}

# block FILE NAME: the lines between the markers of one generated block, without blank lines and table separator rows.
block() {
  awk -v n="$2" '$0 == "<!-- generated: " n " -->" { f = 1; next } /^<!-- end generated -->$/ { f = 0 } f' "$1" \
    | grep -vE '^[[:space:]]*$' | grep -vE '^\|[ :|-]+\|?$'
}
# page_case LABEL FILE TEXT EXPECTED-EXIT SUBSTRING: append TEXT to a page of a filled site, run check, compare.
page_case() {
  rm -rf "$tmp/work"; cp -R "$site_full" "$tmp/work"
  printf '\n%s\n' "$3" >>"$tmp/work/$2"
  run pd check --docs "$tmp/work"
  check "$1: exit" "$4" "$rc"
  if [ "$4" -eq 0 ]; then
    [ -z "$err" ] || { echo "  $1: stderr is not empty: $err"; fails=$((fails+1)); }
  else
    grep -qE "$2:[0-9]+: " <<<"$err" || { echo "  $1: no '$2:LINE: what' line in: $err"; fails=$((fails+1)); }
    [ -z "${5:-}" ] || contains "$1: names the problem" "$5" "$err"
  fi
}
bad() { page_case "$1" "$2" "$3" "$EXIT_PROBLEM" "${4:-}"; }
good() { page_case "$1" "$2" "$3" 0; }
# row_has BLOCK-TEXT LABEL PART...: a line of the block holds every PART.
row_has() {
  local text="$1" label="$2" line p ok; shift; shift
  while IFS= read -r line; do
    ok=1; for p in "$@"; do grep -qF -- "$p" <<<"$line" || { ok=0; break; }; done
    [ "$ok" -eq 0 ] || return 0
  done <<<"$text"
  echo "  $label: no line holds: $*"; fails=$((fails+1))
}

# ---- a filled site, made once with the base fixture ----
mkrepo
site_empty="$tmp/site-empty"; mksite "$site_empty"
site_full="$tmp/site-full"; cp -R "$site_empty" "$site_full"
run pd write --docs "$site_full"; check "write on the base fixture" 0 "$rc"
run pd check --docs "$site_full"; check "check after write" 0 "$rc"
[ -z "$err" ] || { echo "  check after write: stderr is not empty: $err"; fails=$((fails+1)); }

# ---- the text of each block ----
tools_block="$(block "$site_full/README.md" tools)"
want='| Tool | Status | You type |
| Antigravity | Supported | `/planning` |
| Claude Code | Supported | `/planning` |
| Codex | Supported | `$planning` |
| Muse | Coming | - |'
[ "$tools_block" = "$want" ] || { echo "  tools block differs. Got:"; echo "$tools_block"; fails=$((fails+1)); }

accounts_block="$(block "$site_full/README.md" accounts)"
want='| Tool | Command | Usual settings folder | Accounts |
| Antigravity | `agy` | `~/.gemini` | One |
| Claude Code | `claude` | `~/.claude` | As many as you like |
| Codex | `codex` | `~/.codex` | As many as you like |'
[ "$accounts_block" = "$want" ] || { echo "  accounts block differs. Got:"; echo "$accounts_block"; fails=$((fails+1)); }

skills_block="$(block "$site_full/README.md" skills)"
want='### First group
| Command | What it does | Starts by itself |
| `/planning` | Plans the work. | Yes |
| `/beta` | Builds it \| fast. | No |
### Second group
| Command | What it does | Starts by itself |
| `/note-one` | Notes one thing. | Yes |'
[ "$skills_block" = "$want" ] || { echo "  skills block differs (a group with no skill, a private skill and a skill that is not shared stay out). Got:"; echo "$skills_block"; fails=$((fails+1)); }

gaps_block="$(block "$site_full/README.md" skill-gaps)"
want='- Antigravity: all
- Claude Code: none
- Codex: `beta`'
[ "$gaps_block" = "$want" ] || { echo "  skill-gaps block differs. Got:"; echo "$gaps_block"; fails=$((fails+1)); }

hooks_block="$(block "$site_full/README.md" hooks)"
want_titles='### Refuses
### Sends a reply back
### Tells the agent
### Works in the background'
[ "$(grep '^###' <<<"$hooks_block")" = "$want_titles" ] || { echo "  hooks block titles differ. Got:"; grep '^###' <<<"$hooks_block"; fails=$((fails+1)); }
[ "$(grep -c '^| Name | What it does | Turn it off |$' <<<"$hooks_block")" -eq "$TITLE_COUNT" ] || { echo "  hooks block: want four '| Name | What it does | Turn it off |' headers"; fails=$((fails+1)); }
row_has "$hooks_block" "hook with an off switch" 'guard-a' 'Stops the first thing.' '`AGENT_KIT_GUARD_A=off`'
row_has "$hooks_block" "hook without an off switch" 'guard-b' 'Stops the second thing.' '| - |'
row_has "$hooks_block" "sends-back hook" 'reply-c' 'Sends the reply back.' '`AGENT_KIT_REPLY_C=off`'
row_has "$hooks_block" "tells hook" 'tell-d' 'Tells about the search.' '`AGENT_KIT_TELL_D=off`'
row_has "$hooks_block" "background hook" 'bg-e' 'Works quietly.'
lacks "hooks block: a hook that is not shared" "hidden-f" "$hooks_block"
lacks "hooks block: a hook that is left out on purpose" "unlisted-g" "$hooks_block"
lacks "hooks block: the reason of an unlisted hook" "carries a refusal" "$hooks_block"
order="$(grep -oE '^### .*|guard-a|reply-c|tell-d|bg-e' <<<"$hooks_block" | paste -sd, -)"
[ "$order" = "### Refuses,guard-a,### Sends a reply back,reply-c,### Tells the agent,tell-d,### Works in the background,bg-e" ] \
  || { echo "  hooks block: kinds are not in the order refuses, sends-back, tells, background: $order"; fails=$((fails+1)); }

denied_block="$(block "$site_full/README.md" denied)"
want='### Files it can'"'"'t read
- `~/.ssh/**`
- `<settings folder>/.claude.json`
### Commands it can'"'"'t run
- `rm -rf*`
### Files it can'"'"'t change
- `<settings folder>/settings.json`
- `~/keep/**`'
[ "$denied_block" = "$want" ] || { echo "  denied block differs. Got:"; echo "$denied_block"; fails=$((fails+1)); }

# ---- write: only the text between markers, idempotent ----
cp -R "$site_empty" "$tmp/w1"
printf 'stale line one\nstale line two\n' >"$tmp/stale"
awk 'FNR == NR { s = s $0 "\n"; next } { print } $0 == "<!-- generated: tools -->" { printf "%s", s }' "$tmp/stale" "$site_empty/README.md" >"$tmp/w1/README.md"
run pd write --docs "$tmp/w1"; check "write over stale text" 0 "$rc"
lacks "write replaces what is between the markers" "stale line" "$(cat "$tmp/w1/README.md")"
cmp -s "$tmp/w1/README.md" "$site_full/README.md"; check "write over stale text gives the same page as write over empty blocks" 0 $?
for keep in '# Title' 'Intro text.' 'Closing text.'; do contains "write keeps the text outside the markers" "$keep" "$(cat "$tmp/w1/README.md")"; done
cp -R "$tmp/w1" "$tmp/w2"
run pd write --docs "$tmp/w2"; check "second write" 0 "$rc"
diff -r "$tmp/w1" "$tmp/w2" >/dev/null; check "write is idempotent" 0 $?
# the generated cell of a text with a pipe is escaped in the file
grep -qF 'Builds it \| fast.' "$site_full/README.md"; check "a | in a summary is escaped" 0 $?

# ---- --draft ----
cp -R "$site_empty" "$tmp/d1"
run pd write --docs "$tmp/d1" --draft; check "write --draft" 0 "$rc"
contains "--draft lists a skill that is not shared yet" '`/gamma`' "$(block "$tmp/d1/README.md" skills)"
contains "--draft lists the brain skill" '`/note-one`' "$(block "$tmp/d1/README.md" skills)"
run pd check --docs "$tmp/d1" --draft; check "check --draft after write --draft" 0 "$rc"
run pd check --docs "$tmp/d1"; check "a draft page fails check without --draft" "$EXIT_PROBLEM" "$rc"
contains "stale block names the command to run" "public-docs write" "$err"
run pd check --docs "$site_full" --draft; check "a page written without --draft fails check --draft" "$EXIT_PROBLEM" "$rc"
grep -qE 'README\.md:[0-9]+: ' <<<"$err"; check "stale block: path:line: form" 0 $?
run pd check --draft --docs "$tmp/d1"; check "option order does not matter" 0 "$rc"
mkrepo; mutate 'del(.skills.gamma)'
cp -R "$site_empty" "$tmp/d2"
run pd check --docs "$tmp/d2"
! grep -qF gamma <<<"$err"; check "without --draft: a skill that is not shared needs no entry" 0 $?
run pd check --docs "$tmp/d2" --draft; check "--draft: a skill folder without an entry is a problem" "$EXIT_PROBLEM" "$rc"
contains "--draft: names the skill" "gamma" "$err"

# ---- a brain skill that is not shared is never named ----
mkrepo; mutate 'del(.skills.planning) | .hooks.nohook = {"kind": "tells", "summary": "x"}'
cp -R "$site_empty" "$tmp/p1"
for mode in "" --draft; do
  for cmd in write check; do
    run pd "$cmd" --docs "$tmp/p1" $mode
    check "private brain skill: $cmd $mode finds the data problem" "$EXIT_PROBLEM" "$rc"
    lacks "private brain skill: $cmd $mode stdout" "secret-one" "$out"
    lacks "private brain skill: $cmd $mode stderr" "secret-one" "$err"
  done
done
! grep -rqF secret-one "$tmp/p1"; check "private brain skill: no page names it" 0 $?
mkrepo
cp -R "$site_empty" "$tmp/p2"
run pd write --docs "$tmp/p2" --draft; check "private brain skill: --draft write" 0 "$rc"; ! grep -rqF secret-one "$tmp/p2"; check "private brain skill: --draft pages never name it" 0 $?
lacks "private brain skill: --draft stderr" "secret-one" "$err"
# brain-template wins over brain; without brain-template, brain/skills counts
run pd check --docs "$site_full"; check "a shared skill of brain/ is ignored while brain-template/ exists" 0 "$rc"
mkrepo; rm -rf "$repo/brain-template"; cp -R "$site_empty" "$tmp/p3"
run pd check --docs "$tmp/p3"; check "brain/skills is read when there is no brain-template" "$EXIT_PROBLEM" "$rc"
contains "brain/skills: a shared skill without an entry" "decoy" "$err"
contains "brain/skills: the data names a skill of brain-template that is gone" "note-one" "$err"

# ---- data problems (both commands); write writes nothing ----
data_case() {   # LABEL JQ NAME...: the data has a problem; both commands exit 1 and name one of the NAMEs; write changes nothing
  local label="$1" expr="$2" found=0 s w; shift; shift
  mkrepo; mutate "$expr"
  w="$tmp/dc"; rm -rf "$w"; cp -R "$site_empty" "$w"
  s="$(cd "$w" && find . -type f -exec cksum {} + | sort)"
  for cmd in check write; do
    run pd "$cmd" --docs "$w"
    check "$label: $cmd exits 1" "$EXIT_PROBLEM" "$rc"
    found=0; for nm in "$@"; do grep -qF -- "$nm" <<<"$err" && found=1; done
    [ "$found" -eq 1 ] || { echo "  $label: $cmd stderr names none of: $*. Got: $err"; fails=$((fails+1)); }
  done
  [ "$s" = "$(cd "$w" && find . -type f -exec cksum {} + | sort)" ] || { echo "  $label: write changed a file although the data has a problem"; fails=$((fails+1)); }
}
data_case "a public skill with no entry" 'del(.skills.planning)' planning
data_case "an entry that is no skill" '.skills.ghost = {"group": "First group", "summary": "x"}' ghost
data_case "a skill of an unknown group" '.skills.beta.group = "Nowhere"' Nowhere beta
data_case "a public hook in neither list" 'del(.hooks["guard-a"])' guard-a
data_case "a hooks entry with no folder" '.hooks.nohook = {"kind": "tells", "summary": "x"}' nohook
data_case "an unlistedHooks entry with no folder" '.unlistedHooks.nohook2 = "reason"' nohook2
data_case "an unknown kind" '.hooks["tell-d"].kind = "whispers"' whispers tell-d
data_case "an off variable the run.sh lacks" '.hooks["guard-a"].off = "AGENT_KIT_NOT_THERE"' AGENT_KIT_NOT_THERE guard-a
data_case "a launcher tool with no entry" 'del(.tools.codex)' codex
data_case "an entry the launcher lacks" '.tools.newtool = {"prefix": "/", "proof": null}' newtool
data_case "a proof file that is missing" '.tools.claude.proof = "proof/missing.md"' proof/missing.md claude
data_case "a pending command that is a public skill" '.pending["/planning"] = "reason"' planning

# a missing data file and several problems at once
mkrepo; mutate 'del(.skills.planning) | .hooks["tell-d"].kind = "whispers" | del(.tools.codex)'
run pd check --docs "$site_empty"; check "several data problems: exit" "$EXIT_PROBLEM" "$rc"
for nm in planning whispers codex; do contains "several data problems: one run lists all" "$nm" "$err"; done
mkrepo; mutate 'del(.skills.planning)'
cp -R "$site_empty" "$tmp/m1"; printf '\n[x](nowhere.md)\n' >>"$tmp/m1/README.md"
run pd check --docs "$tmp/m1"
contains "a data problem and a page problem: both listed (data)" planning "$err"
contains "a data problem and a page problem: both listed (page)" nowhere.md "$err"

# the entry of a kit skill that is not yet shared is only left out of the list
mkrepo
run pd check --docs "$site_full"; check "an entry for a skill that is not shared yet is fine" 0 "$rc"



# ---- the systems block ----
systems_block="$(block "$site_full/README.md" systems)"
[ "$systems_block" = 'Mac and Linux are supported. Windows is coming.' ] || { echo "  systems block differs. Got:"; echo "$systems_block"; fails=$((fails+1)); }
# sys_case LABEL JQ WANT: the systems block of a site written with the data changed by JQ is exactly WANT, in both modes.
sys_case() {
  local mode
  for mode in "" --draft; do
    mkrepo; mutate "$2"; rm -rf "$tmp/sc"; cp -R "$site_empty" "$tmp/sc"
    run pd write --docs "$tmp/sc" $mode; check "$1: write $mode" 0 "$rc"
    got="$(block "$tmp/sc/README.md" systems)"
    [ "$got" = "$3" ] || { echo "  $1 ($mode): systems block differs. Want: $3. Got: $got"; fails=$((fails+1)); }
  done
}
sys_case "one supported system, none coming" '.systems = {"mac": {"label": "Mac", "byToolRuns": true}}' 'Mac is supported.'
sys_case "three supported systems" '.systems = {"mac": {"label": "Mac", "byToolRuns": true}, "linux": {"label": "Linux", "proof": "proof/linux.md"}, "bsd": {"label": "BSD", "proof": "proof/linux.md"}}' 'Mac, Linux and BSD are supported.'
sys_case "two supported systems, none coming" '.systems = {"mac": {"label": "Mac", "byToolRuns": true}, "linux": {"label": "Linux", "proof": "proof/linux.md"}}' 'Mac and Linux are supported.'
sys_case "one supported, two coming" '.systems = {"mac": {"label": "Mac", "byToolRuns": true}, "windows": {"label": "Windows", "coming": true}, "bsd": {"label": "BSD", "coming": true}}' 'Mac is supported. Windows and BSD are coming.'
sys_case "two supported, three coming" '.systems = {"mac": {"label": "Mac", "byToolRuns": true}, "linux": {"label": "Linux", "proof": "proof/linux.md"}, "a": {"label": "A", "coming": true}, "b": {"label": "B", "coming": true}, "c": {"label": "C", "coming": true}}' 'Mac and Linux are supported. A, B and C are coming.'
sys_case "a system with no proof is still listed as supported" '.systems.linux.proof = null' 'Mac and Linux are supported. Windows is coming.'
sys_case "display order is the order of the data" '.systems = {"linux": {"label": "Linux", "proof": "proof/linux.md"}, "windows": {"label": "Windows", "coming": true}, "mac": {"label": "Mac", "byToolRuns": true}}' 'Linux and Mac are supported. Windows is coming.'
mkrepo; mutate 'del(.systems)'; rm -rf "$tmp/sc"; cp -R "$site_empty" "$tmp/sc"
run pd check --docs "$tmp/sc"; check "no systems key: check exits 1" "$EXIT_PROBLEM" "$rc"
contains "no systems key: names it" systems "$err"
mkrepo; rm -rf "$tmp/work"; cp -R "$site_full" "$tmp/work"; perl -0pi -e 's/<!-- generated: systems -->.*?<!-- end generated -->//s' "$tmp/work/README.md"
run pd check --docs "$tmp/work"; check "systems block on no page: exit" "$EXIT_PROBLEM" "$rc"
contains "systems block on no page: names it" "no page has the generated block systems" "$err"
rm -rf "$tmp/work"; cp -R "$site_full" "$tmp/work"; perl -0pi -e 's/(<!-- generated: systems -->\n).*?(<!-- end generated -->)/$1edited by hand\n$2/s' "$tmp/work/README.md"
run pd check --docs "$tmp/work"; check "a hand-edited systems block is stale" "$EXIT_PROBLEM" "$rc"
contains "a hand-edited systems block: names the block" "systems is stale" "$err"

# ---- a run that is not recorded: the publish check, not the draft check or write ----
NORUN_TOOL='bin/public-docs.json: tool claude: no recorded run; put its file in proof'
NORUN_SYSTEM='bin/public-docs.json: system linux: no recorded run; put its file in proof'
# norun_case LABEL JQ MESSAGE: with the data changed by JQ, check without --draft reports MESSAGE once, check --draft and write do not.
norun_case() {
  local n_msg
  mkrepo; mutate "$2"
  rm -rf "$tmp/nr"; cp -R "$site_empty" "$tmp/nr"; run pd write --docs "$tmp/nr"; check "$1: write" 0 "$rc"
  [ -z "$err" ] || { echo "  $1: write printed: $err"; fails=$((fails+1)); }
  run pd check --docs "$tmp/nr"; check "$1: check exits 1" "$EXIT_PROBLEM" "$rc"
  contains "$1: check says it" "$3" "$err"
  n_msg="$(grep -c 'no recorded run' <<<"$err")"; check "$1: one problem" 1 "$n_msg"
  lacks "$1: nothing else is stale" "is stale" "$err"
  rm -rf "$tmp/nr"; cp -R "$site_empty" "$tmp/nr"; run pd write --docs "$tmp/nr" --draft; check "$1: write --draft" 0 "$rc"
  run pd check --docs "$tmp/nr" --draft; check "$1: check --draft passes" 0 "$rc"
  lacks "$1: check --draft does not report it" "no recorded run" "$err"
  [ "$(block "$tmp/nr/README.md" tools | grep -c Supported)" -eq "$SUPPORTED_TOOL_COUNT" ] || { echo "  $1: the tools block does not show the three tools as Supported"; fails=$((fails+1)); }
}
norun_case "a tool with no proof" '.tools.claude.proof = null' "$NORUN_TOOL"
norun_case "a system with no proof" '.systems.linux.proof = null' "$NORUN_SYSTEM"
mkrepo; mutate '.tools.claude.proof = null | .systems.linux.proof = null'
rm -rf "$tmp/nr"; cp -R "$site_empty" "$tmp/nr"; run pd write --docs "$tmp/nr"
run pd check --docs "$tmp/nr"; check "a tool and a system with no proof: exit" "$EXIT_PROBLEM" "$rc"
contains "a tool and a system with no proof: the tool" "$NORUN_TOOL" "$err"
contains "a tool and a system with no proof: the system" "$NORUN_SYSTEM" "$err"
mkrepo; mutate '.tools.muse.proof = null | .systems.windows.proof = null | .systems.mac.proof = null'
rm -rf "$tmp/nr"; cp -R "$site_empty" "$tmp/nr"; run pd write --docs "$tmp/nr"
run pd check --docs "$tmp/nr"; check "a coming tool, a coming system and a byToolRuns system need no proof" 0 "$rc"
# a stale block is reported beside an unrecorded run, in both modes
for mode in "" --draft; do
  mkrepo; mutate '.tools.claude.proof = null'
  rm -rf "$tmp/nr"; cp -R "$site_empty" "$tmp/nr"; run pd write --docs "$tmp/nr" $mode
  awk '$0 == "<!-- generated: accounts -->" { print; print "| edited by hand |"; next } { print }' "$tmp/nr/README.md" >"$tmp/nr/README.new"; mv "$tmp/nr/README.new" "$tmp/nr/README.md"
  run pd check --docs "$tmp/nr" $mode; check "stale block beside an unrecorded run $mode: exit" "$EXIT_PROBLEM" "$rc"
  contains "stale block beside an unrecorded run $mode: the stale block" "accounts is stale" "$err"
  if [ -z "$mode" ]; then contains "stale block beside an unrecorded run: the missing record" "$NORUN_TOOL" "$err"; fi
done
# a proof that names a missing file is a problem in every mode
data_case "a proof file that is missing (a tool)" '.tools.codex.proof = "proof/gone.md"' proof/gone.md
data_case "a proof file that is missing (a system)" '.systems.linux.proof = "proof/gone.md"' 'system linux: proof file proof/gone.md is missing'
mode=--draft
mkrepo; mutate '.tools.codex.proof = "proof/gone.md" | .systems.linux.proof = "proof/gone2.md"'
for cmd in check write; do
  run pd "$cmd" --docs "$site_empty" $mode; check "a missing proof file: $cmd $mode exits 1" "$EXIT_PROBLEM" "$rc"
  contains "a missing proof file: $cmd $mode names the tool" "tool codex: proof file proof/gone.md is missing" "$err"
  contains "a missing proof file: $cmd $mode names the system" "system linux: proof file proof/gone2.md is missing" "$err"
done

# ---- usage: exit 2 ----
mkrepo
for args in "" "frobnicate" "write --bogus" "check --docs" "write --docs" "check --docs $tmp/nonexistent" "check --docs $tmp/site-full/README.md"; do
# shellcheck disable=SC2086  # the words are meant to split
run pd $args; check "usage: '$args'" "$EXIT_USAGE" "$rc"
done
mkdir -p "$tmp/no-readme" "$tmp/no-launcher/docs"; cp "$site_full/agent-kit" "$tmp/no-readme/"; : >"$tmp/no-launcher/README.md"
run pd check --docs "$tmp/no-readme"; check "usage: no README.md in the folder" "$EXIT_USAGE" "$rc"
run pd write --docs "$tmp/no-launcher"; check "usage: no launcher in the folder" "$EXIT_USAGE" "$rc"
run pd --docs "$site_full"; check "usage: no command" "$EXIT_USAGE" "$rc"

# ---- check 1: a generated block that differs from write ----
rm -rf "$tmp/work"; cp -R "$site_full" "$tmp/work"
awk '$0 == "<!-- generated: accounts -->" { print; print "| edited by hand |"; next } { print }' "$site_full/README.md" >"$tmp/work/README.md"
run pd check --docs "$tmp/work"; check "check 1: a hand-edited block" "$EXIT_PROBLEM" "$rc"
grep -qE 'README\.md:[0-9]+: ' <<<"$err"; check "check 1: path:line: form" 0 $?
contains "check 1: names the command" "public-docs write" "$err"
rm -rf "$tmp/work"; cp -R "$site_full" "$tmp/work"
printf '<!-- generated: nonesuch -->\n<!-- end generated -->\n' >>"$tmp/work/README.md"
run pd check --docs "$tmp/work"; check "check 1: an unknown block name" "$EXIT_PROBLEM" "$rc"
contains "check 1: names the unknown block" nonesuch "$err"
rm -rf "$tmp/work"; cp -R "$site_full" "$tmp/work"
printf '<!-- generated: tools -->\nno end\n' >>"$tmp/work/docs/guide.md"
run pd check --docs "$tmp/work"; check "check 1: a start without an end" "$EXIT_PROBLEM" "$rc"
contains "check 1: a start without an end names the page" "docs/guide.md:" "$err"

# ---- check 2: links ----
good "check 2: a link to a page that exists" README.md '[guide](docs/guide.md)'
bad "check 2: a dead reference link" README.md $'[guide][g]\n\n[g]: docs/gone.md' docs/gone.md
good "check 2: a live reference link" README.md $'[guide][g]\n\n[g]: docs/guide.md'
bad "check 3: a missing path in the downloaded kit" README.md '`~/.local/share/agent-kit/source/kit/bin/gone list`' kit/bin/gone
good "check 3: a path in the downloaded kit" README.md '`~/.local/share/agent-kit/source/kit/skills/planning/SKILL.md`'
rm -rf "$tmp/work"; cp -R "$site_full" "$tmp/work"; perl -0pi -e 's/<!-- generated: hooks -->.*?<!-- end generated -->//s' "$tmp/work/README.md"
run pd check --docs "$tmp/work"
check "a deleted list: exit" "$EXIT_PROBLEM" "$rc"; contains "a deleted list: names it" "no page has the generated block hooks" "$err"
good "check 2: a link into the kit, which does not sit beside the pages" README.md '[a skill](kit/skills/planning/SKILL.md)'
bad "check 2: a link to a kit file that is missing" README.md '[x](kit/skills/planning/gone.md)' gone.md
good "check 2: a link to an anchor that exists" README.md '[setup](docs/guide.md#setup)'
good "check 2: the anchor of a repeated heading gets -1" README.md '[setup](docs/guide.md#setup-1)'
good "check 2: a heading with punctuation" README.md "[new](docs/guide.md#whats-new)"
good "check 2: a heading of several words" README.md '[two](docs/guide.md#two-words)'
good "check 2: an anchor in the same page" README.md '[top](#title)'
good "check 2: a link from docs/ to the README" docs/guide.md '[home](../README.md#title)'
good "check 2: an http link is not opened" README.md '[x](https://example.invalid/none)'
good "check 2: a mailto link is not opened" README.md '[x](mailto:someone@example.invalid)'
good "check 2: a link in inline code is ignored" README.md '`[x](missing.md)`'
good "check 2: a link in a fenced block is ignored" README.md '```
[x](missing.md)
```'
bad "check 2: a link to a missing file" README.md '[x](missing.md)' missing.md
bad "check 2: a missing file in docs/" docs/guide.md '[x](missing.md)' missing.md
bad "check 2: a missing anchor" README.md '[x](docs/guide.md#nope)' '#nope'
bad "check 2: a second repeat of a heading is not there" README.md '[x](docs/guide.md#setup-2)' '#setup-2'
bad "check 2: a missing anchor in the same page" README.md '[x](#nope)' '#nope'
bad "check 2: an image to a missing file" README.md '![x](img/none.png)' img/none.png
bad "check 2: an <img src> to a missing file" README.md '<img src="img/none.png" alt="x">' img/none.png
bad "check 2: an <a href> to a missing file" README.md '<a href="gone.md">x</a>' gone.md
rm -rf "$tmp/work"; cp -R "$site_full" "$tmp/work"; mkdir -p "$tmp/work/docs/deep"; printf '# Deep\n\n[x](missing.md)\n' >"$tmp/work/docs/deep/page.md"
run pd check --docs "$tmp/work"; check "check 2: a page in a subfolder of docs/ is checked" "$EXIT_PROBLEM" "$rc"
contains "check 2: names the page" "docs/deep/page.md:" "$err"
rm -rf "$tmp/work"; cp -R "$site_full" "$tmp/work"; printf '[x](missing.md)\n' >"$tmp/work/docs/notes.txt"
run pd check --docs "$tmp/work"; check "check 2: a file that is not .md is not checked" 0 "$rc"
rm -rf "$tmp/work"; cp -R "$site_full" "$tmp/work"; n_lines="$(wc -l <"$tmp/work/README.md")"; printf '\n[x](missing.md)\n' >>"$tmp/work/README.md"
run pd check --docs "$tmp/work"
contains "check 2: the message gives the line of the link" "README.md:$((n_lines + LINK_LINE_OFFSET)): " "$err"

# ---- check 3: commands and files that do not exist ----
good "check 3: a public skill" README.md '`/planning`'
good "check 3: a skill with arguments" README.md '`/planning some words`'
good "check 3: a shared brain skill" README.md '`/note-one`'
good "check 3: the same skill for the other prefix" README.md '`$planning`'
good "check 3: a pending command" README.md '`/report-bug`'
good "check 3: a path is no command" README.md '`/usr/local/bin`'
good "check 3: a capital word is no command" README.md '`$HOME`'
good "check 3: a first word that is not a command" README.md '`echo /nonesuch`'
bad "check 3: a skill that does not exist" README.md '`/nonesuch`' nonesuch
bad "check 3: a \$ command that does not exist" README.md '`$nonesuch`' nonesuch
bad "check 3: a skill that is not shared (without --draft)" README.md '`/gamma`' gamma
bad "check 3: a fenced line that starts with a missing skill" README.md '```
/planning
/nonesuch with words
```' nonesuch
good "check 3: a fence with only real commands" README.md '```
/planning
echo /nonesuch
```'
good "check 3: agent-kit and a tool" README.md '`agent-kit claude`'
good "check 3: agent-kit and a tool of the launcher that is not the first" README.md '`agent-kit antigravity`'
good "check 3: agent-kit and an account" README.md '`agent-kit claude-seo`'
good "check 3: agent-kit and a subcommand" README.md '`agent-kit update`'
good "check 3: agent-kit add with an account" README.md '`agent-kit add codex-work`'
good "check 3: agent-kit help" README.md '`agent-kit help`'
good "check 3: agent-kit and an option" README.md '`agent-kit --version`'
good "check 3: agent-kit and a capital placeholder" README.md '`agent-kit ACCOUNT`'
good "check 3: agent-kit and an angle placeholder" README.md '`agent-kit <name>`'
good "check 3: agent-kit alone" README.md '`agent-kit`'
bad "check 3: agent-kit and an unknown word" README.md '`agent-kit frobnicate`' frobnicate
bad "check 3: an account of a tool the launcher lacks" README.md '`agent-kit muse-work`' muse-work
bad "check 3: agent-kit in a fenced block" README.md '```
agent-kit frobnicate now
```' frobnicate
good "check 3: a path that exists (kit-bin/)" README.md '`kit-bin/tool`'
good "check 3: a path that exists (kit/)" README.md '`kit/skills/planning`'
bad "check 3: a path under kit/ that is missing" README.md '`kit/skills/nonesuch`' kit/skills/nonesuch
bad "check 3: a path under kit-bin/ that is missing" README.md '`kit-bin/nonesuch`' kit-bin/nonesuch
bad "check 3: a path under kit-docs/ that is missing" README.md '`kit-docs/nonesuch.md`' kit-docs/nonesuch.md
bad "check 3: a path under kit-agents/ that is missing" README.md '`kit-agents/nonesuch.md`' kit-agents/nonesuch.md
good "check 3: a variable of the kit" README.md '`AGENT_KIT_GUARD_A`'
good "check 3: a variable of the install script" README.md '`AGENT_KIT_ONLY_INSTALL`'
bad "check 3: a variable nobody reads" README.md '`AGENT_KIT_NONESUCH`' AGENT_KIT_NONESUCH
bad "check 3: a variable in a fenced block" README.md '```
AGENT_KIT_NONESUCH=off agent-kit
```' AGENT_KIT_NONESUCH
good "check 3: text outside code is not checked" README.md 'Type /nonesuch or run agent-kit frobnicate, see kit/nonesuch and AGENT_KIT_NONESUCH.'
# the launcher is the DIR's: a variable that only its header mentions counts
rm -rf "$tmp/work"; cp -R "$site_full" "$tmp/work"; printf '# AGENT_KIT_ONLY_LAUNCHER\n' >>"$tmp/work/agent-kit"; printf '\n`AGENT_KIT_ONLY_LAUNCHER`\n' >>"$tmp/work/README.md"
run pd check --docs "$tmp/work"; check "check 3: a variable only the launcher of the folder mentions" 0 "$rc"

# ---- check 4: "any agent" ----
bad "check 4: any agent" README.md 'Works with any agent you like.' 'any agent'
bad "check 4: any coding agent" README.md 'Works with any coding agent.' 'any coding agent'
bad "check 4: any AI agents" README.md 'Works with any AI agents.' 'any AI agents'
bad "check 4: any case" README.md 'Any Agent will do.' 'Any Agent'
bad "check 4: across a line break" README.md 'Works with any
agent you like.' 'any'
bad "check 4: in docs/" docs/guide.md 'Works with any agent.' 'any agent'
good "check 4: three words between" README.md 'Works with any one of the three agents.'
good "check 4: many agents" README.md 'Many agents read this file; many agents do not.'
good "check 4: the word agent alone" README.md 'An agent reads this file.'

# ---- check 5: all the tools or none ----
bad "check 5: one tool of three" README.md 'Use it with Claude Code.' 'Claude Code'
bad "check 5: two tools of three" README.md 'Use it with Claude Code and Codex.' Codex
bad "check 5: one tool of three in docs/" docs/guide.md 'Use it with Antigravity.' 'docs/guide.md'
good "check 5: all the tools" README.md 'Use it with Claude Code, Codex and Antigravity.'
good "check 5: no tool" README.md 'Use it with your agent.'
good "check 5: a tool that is coming does not count" README.md 'Muse is coming.'
good "check 5: a tool in code does not count" README.md '`Codex`'
good "check 5: a tool in a fenced block does not count" README.md '```
Codex
```'
good "check 5: a one tool block does not count" README.md '<!-- one tool: claude -->
Claude Code only.
<!-- end one tool -->'
bad "check 5: a one tool block with an unknown tool" README.md '<!-- one tool: nonesuch -->
Claude Code only.
<!-- end one tool -->' nonesuch
bad "check 5: a one tool block with no end" README.md '<!-- one tool: claude -->
Claude Code only.' 'one tool'
bad "check 5: text after a one tool block counts" README.md '<!-- one tool: claude -->
Claude Code only.
<!-- end one tool -->
And Codex too.' Codex

# A published spec and plan are for the people who build the item, not public pages.
readonly ONE_TOOL_TEXT='Use it with Codex.'
features_case() {   # features_case LABEL PATH EXPECTED-EXIT: a page at docs/PATH that names one tool of three
  rm -rf "$tmp/work"; cp -R "$site_full" "$tmp/work"
  mkdir -p "$(dirname "$tmp/work/docs/$2")"; printf '%s\n' "$ONE_TOOL_TEXT" >"$tmp/work/docs/$2"
  run pd check --docs "$tmp/work"; check "$1" "$3" "$rc"
}
features_case "a plan under docs/features/ is no public page" features/ABC-1-search/plan.md 0
features_case "docs/features.md is a public page" features.md "$EXIT_PROBLEM"
features_case "a features folder deeper down holds public pages" reference/features/search.md "$EXIT_PROBLEM"

# ---- check 6: the pages of kit/docs ----
mkrepo; cp -R "$site_empty" "$tmp/k0"; run pd write --docs "$tmp/k0"
mkdir -p "$repo/kit/docs/sub"
printf '# Docs\n\n[a](a.md)\n[sub](sub/README.md)\n' >"$repo/kit/docs/README.md"
printf '# A\n\ntext\n' >"$repo/kit/docs/a.md"
printf '# Sub\n\n[c](c.md)\n' >"$repo/kit/docs/sub/README.md"
printf '# C\n\ntext\n' >"$repo/kit/docs/sub/c.md"
printf '# Adaptation\n' >"$repo/kit/docs/ADAPTATION.md"; printf '# Adaptation\n' >"$repo/kit/docs/sub/ADAPTATION.md"
run pd check --docs "$tmp/k0"; check "check 6: every page linked, in the README or the README of its folder" 0 "$rc"
printf '# B\n' >"$repo/kit/docs/b.md"
run pd check --docs "$tmp/k0"; check "check 6: a page nothing links to" "$EXIT_PROBLEM" "$rc"
contains "check 6: names the page" "b.md" "$err"
printf '[b](b.md)\n' >>"$repo/kit/docs/README.md"
run pd check --docs "$tmp/k0"; check "check 6: linked from the README of kit/docs" 0 "$rc"
printf '# D\n' >"$repo/kit/docs/sub/d.md"
run pd check --docs "$tmp/k0"; check "check 6: a page of a subfolder nothing links to" "$EXIT_PROBLEM" "$rc"
contains "check 6: names the page of the subfolder" "d.md" "$err"
printf '[d](d.md)\n' >>"$repo/kit/docs/sub/README.md"
run pd check --docs "$tmp/k0"; check "check 6: linked from the README of its own folder" 0 "$rc"
printf '\n[gone](gone.md)\n' >>"$repo/kit/docs/a.md"
run pd check --docs "$tmp/k0"; check "check 6: a broken link in a page of kit/docs" "$EXIT_PROBLEM" "$rc"
contains "check 6: names the broken link" "gone.md" "$err"
mkrepo; cp -R "$site_empty" "$tmp/k1"; run pd write --docs "$tmp/k1"
mkdir -p "$repo/kit/docs"; printf '# Lonely\n' >"$repo/kit/docs/lonely.md"
run pd check --docs "$tmp/k1"; check "check 6: skipped when kit/docs has no README.md" 0 "$rc"

# ---- check: a visible TODO ----
# todo_page FILE TEXT: append TEXT to a page of a filled site; MARK on one line of TEXT is where the problem must be.
readonly TWO_TODOS=2
readonly TODO_MSG='visible TODO: finish it or remove it before publishing' MARK=MARKLINE
todo_page() { rm -rf "$tmp/work"; cp -R "$site_full" "$tmp/work"; printf '\n%s\n' "$2" >>"$tmp/work/$1"; mark_line="$(grep -n "$MARK" "$tmp/work/$1" | head -1 | cut -d: -f1)"; }
# todo_bad LABEL FILE TEXT: check reports one visible TODO, at the line of MARK.
todo_bad() {
  todo_page "$2" "$3"; run pd check --docs "$tmp/work"
  check "$1: exit" "$EXIT_PROBLEM" "$rc"
  contains "$1: real line" "$2:$mark_line: $TODO_MSG" "$err"
  check "$1: one problem" 1 "$(grep -c "$TODO_MSG" <<<"$err")"
}
# todo_good LABEL FILE TEXT: check passes.
todo_good() { todo_page "$2" "$3"; run pd check --docs "$tmp/work"; check "$1: exit" 0 "$rc"; lacks "$1: no TODO problem" "visible TODO" "$err"; }
todo_bad "TODO: in a paragraph" README.md "Some text $MARK TODO here."
todo_bad "TODO: in docs/" docs/guide.md "Some text $MARK TODO here."
todo_bad "TODO: with a colon" README.md "TODO: write this $MARK"
todo_bad "TODO: with brackets" README.md "TODO(me) write this $MARK"
todo_bad "TODO: in a quote" README.md "> TODO $MARK"
todo_bad "TODO: in a heading" README.md "## TODO $MARK"
todo_bad "TODO: in a list" README.md "- one
- TODO $MARK"
todo_bad "TODO: in a table" README.md "| a | b |
| - | - |
| TODO | $MARK |"
todo_bad "TODO: in a one-tool block" README.md "<!-- one tool: claude -->
TODO $MARK
<!-- end one tool -->"
todo_bad "TODO: next to an inline code span" README.md 'Use `x` and TODO '"$MARK"
todo_bad "TODO: after a multi-line comment" README.md "<!-- a note
spans lines -->
TODO $MARK"
todo_bad "TODO: after a fenced block" README.md '```
code
```
TODO '"$MARK"
todo_good "TODO: in an inline code span" README.md 'Write `TODO` here.'
todo_good "TODO: in a fenced block" README.md '```
TODO
```'
todo_good "TODO: in a one-line comment" README.md '<!-- TODO -->'
todo_good "TODO: in a multi-line comment" README.md '<!-- a note
TODO later
-->'
todo_good "TODO: TODOS is another word" README.md 'The TODOS are done.'
todo_good "TODO: lowercase todo" README.md 'A todo list.'
todo_page README.md "TODO one
TODO two $MARK"
run pd check --docs "$tmp/work"; check "TODO: two lines, two problems" "$TWO_TODOS" "$(grep -c "$TODO_MSG" <<<"$err")"
# beside other problems, none hides another
todo_page README.md "TODO $MARK
[x](missing.md)"
run pd check --docs "$tmp/work"
contains "TODO beside a broken link: the TODO" "$TODO_MSG" "$err"
contains "TODO beside a broken link: the link" "missing.md" "$err"
rm -rf "$tmp/work"; cp -R "$site_full" "$tmp/work"; printf 'TODO later\n' >>"$tmp/work/README.md"; perl -0pi -e 's/(<!-- generated: accounts -->\n).*?(<!-- end generated -->)/$1edited by hand\n$2/s' "$tmp/work/README.md"
run pd check --docs "$tmp/work"
contains "TODO beside a stale block: the TODO" "$TODO_MSG" "$err"
contains "TODO beside a stale block: the block" "accounts is stale" "$err"
mkrepo; mutate '.tools.claude.proof = null'; rm -rf "$tmp/work"; cp -R "$site_empty" "$tmp/work"; run pd write --docs "$tmp/work"; printf 'TODO later\n' >>"$tmp/work/README.md"
run pd check --docs "$tmp/work"
contains "TODO beside a missing recorded run: the TODO" "$TODO_MSG" "$err"
contains "TODO beside a missing recorded run: the run" "$NORUN_TOOL" "$err"
# --draft and write never report it
for mode in --draft ""; do
  rm -rf "$tmp/work"; cp -R "$site_empty" "$tmp/work"; printf 'TODO later\n' >>"$tmp/work/README.md"
  run pd write --docs "$tmp/work" $mode; check "TODO: write $mode exits 0" 0 "$rc"; lacks "TODO: write $mode is silent" "visible TODO" "$err"
done
mkrepo; rm -rf "$tmp/work"; cp -R "$site_empty" "$tmp/work"; run pd write --docs "$tmp/work" --draft; printf 'TODO later\n' >>"$tmp/work/README.md"
run pd check --docs "$tmp/work" --draft; check "TODO: check --draft exits 0" 0 "$rc"; lacks "TODO: check --draft is silent" "visible TODO" "$err"

# ---- the real kit and the real data file ----
real="$tmp/real"; mksite "$real"
cat >"$real/agent-kit" <<'REAL_LAUNCHER_EOF'
#!/usr/bin/env bash
# agent-kit                    choose an account from the list and start it
# agent-kit update             move every account to the newest version
readonly READY=ready COMING=coming MANY=many ONE=one
readonly TOOLS="claude|claude|CLAUDE_CONFIG_DIR|.claude|Claude Code|$READY|$MANY
codex|codex|CODEX_HOME|.codex|Codex|$READY|$MANY
antigravity|agy||.gemini|Antigravity|$READY|$ONE
grok|grok|GROK_HOME|.grok|Grok|$READY|$MANY"
REAL_LAUNCHER_EOF
repo="$src"
# --draft: until every public skill says share: yes, the data file must cover all of the kit's skills; the page also needs the systems block.
run pd write --draft --docs "$real"
check "real data: every skill and hook of the kit has its line, write passes (${err:-no problem})" 0 "$rc"
run pd check --draft --docs "$real"
check "real data: check passes after write (${err:-no problem})" 0 "$rc"
cp "$real/README.md" "$tmp/real-readme"; run pd write --draft --docs "$real"
cmp -s "$tmp/real-readme" "$real/README.md"; check "real data: write is idempotent" 0 $?

exit "$((fails > 0))"
