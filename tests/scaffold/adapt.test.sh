#!/usr/bin/env bash
# kit/skills/scaffold/scripts/scaffold.sh, adapt mode: the kit's files go into a project that already exists.
# Every project here is a git repository made in a mktemp folder. No generator, no package manager, no account is involved.
#
# Interface these tests fix (the builder implements exactly this; tests/scaffold/scaffold.test.sh holds the new-mode side):
#   Answers file, adapt mode: `"mode": "adapt"` plus exactly these fields, all present: name, target (the repository's top
#     folder, absolute), layout (committed|private), code_host (git|github), dev_branch, prod_branch, dev_deploy, prod_deploy,
#     check, test_paths (list), runtime_paths (list), preview, preview_stop, smoke, smoke_prod, e2e, tracker (file, github or
#     agent:NAME), writes (auto|ask|never), moments (object, the eight moment keys, each text or null), sizes (object, may be
#     empty), mutation (on|ready|off), lookups (list). Refused with exit 2, naming the field: a missing field, a wrong type, a
#     value out of its set, and the new-mode-only fields generator, platform, package_manager and test_file.
#     Optional: migrate_old_keys ("yes" only) lets the script remove tracker.set_status and tracker.release_items from an
#     existing agent-kit.json (the owner's yes to the playback). The mutation_* fields and mutation_install_ok work as in new mode.
#   Call: scaffold.sh --answers FILE --yes (one call). No action flag prints the plan and changes nothing.
#   Layout committed: agent-kit.json at the root, scripts under scripts/, the Task tracking section in AGENTS.md (CLAUDE.md when
#     there is no AGENTS.md), ignore lines in .gitignore. One commit on a new branch `kit-setup` cut from the current head.
#     A dirty tree is refused (exit 2, the files named); a repository with no commit is refused (exit 2, "make a first commit").
#   Layout private: private/agent-kit.json, private/scripts/, the section in CLAUDE.local.md at the root, the ignore lines in
#     .git/info/exclude (private/, .worktrees/, CLAUDE.local.md). No commit, no branch.
#   Both: the section sits between the lines `<!-- agent-kit:task-tracking:start -->` and `<!-- agent-kit:task-tracking:end -->`
#     (a rerun replaces what is between them). The script keeps its state in <target>/private/scaffold-state.json (steps named
#     as in new mode where the step is the same: `mutation-tool` and `commit`) and the answers in private/scaffold-answers.json. It ends by running `doctor --project <target>` from the kit's bin and prints
#     every line of it that is not ok. The hand-over output names `kit-setup` and the word merge (committed layout), lists a key
#     whose value is still the template's placeholder on a line with the words `not set` and the key, and lists an existing
#     scripts/land.sh or scripts/tracker.sh that it left alone on a line with the path and the words `left alone`, followed by
#     what the template would change (a diff). The plan has one line with both `commit` and `kit-setup` (committed layout).
# The cases run the script from a copy of the kit whose bin/doctor is a stub; the last case also runs the kit's own doctor on the
# result. The kit's hook tests never run here: they test the kit and not the project, and they took most of this suite's time.
# This suite: the two layouts, the old tracker keys, mutation testing and the real doctor. The rest is in tests/scaffold-adapt/adapt-safety.test.sh.
# reads: kit/skills/scaffold kit/templates/project kit/bin/doctor tests/fixtures/scaffold
# shellcheck source=../setup/scaffold-adapt.sh
source "$(dirname "$0")/../setup/scaffold-adapt.sh"

# =============================================================================================================================
# the committed layout
# =============================================================================================================================
t_committed() {
amk com committed; local c=com
sums "$P" >"$tmp/b/$c.sums"; refs_now "$P" >"$tmp/b/$c.refs"; ls -A "$tmp/ws/$c" >"$tmp/b/$c.parent"
cp "$P/AGENTS.md" "$tmp/o/$c.agents"; cp "$P/.gitignore" "$tmp/o/$c.gitignore"
main0="$(git -C "$P" rev-parse main)"
sc $c --answers "$A" --yes
check "1: adapt mode, committed layout" 0 "$rc"
yes_ "1: the branch kit-setup exists" git -C "$P" rev-parse -q --verify refs/heads/kit-setup
is "1: one commit on kit-setup" 1 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
is "1: kit-setup is cut from the head it started at" "$main0" "$(git -C "$P" rev-parse kit-setup~1 2>&1)"
is "1: main has the same head" "$main0" "$(git -C "$P" rev-parse main 2>&1)"
is "1: every other branch is where it was" "$(cat "$tmp/b/$c.refs")" "$(refs_now "$P" | grep -v '^refs/heads/kit-setup ')"
is "1: a file's executable bit is kept" "$GIT_MODE_EXECUTABLE" "$(git -C "$P" ls-tree kit-setup -- bin/run | awk '{print $1}')"
ktree $c; K="$tmp/k/$c"
is "1: nothing is deleted on kit-setup" "" "$(git -C "$P" diff --name-only --diff-filter=D main kit-setup)"
is "1: the files kit-setup changes" ".gitignore AGENTS.md" "$(git -C "$P" diff --name-only --diff-filter=M main kit-setup | tr '\n' ' ' | sed 's/ $//')"
added="$(git -C "$P" diff --name-only --diff-filter=A main kit-setup | LC_ALL=C sort | tr '\n' ' ')"
for f in agent-kit.json scripts/land.sh scripts/tracker.sh scripts/code-host.sh; do
  case " $added " in *" $f "*) ;; *) echo "  1: kit-setup does not add $f (adds: $added)"; fails=$((fails+1)) ;; esac
done
for f in $added; do case "$f" in agent-kit.json|scripts/*|structure-baseline.json|literals-baseline.json|vue-template-baseline.json) ;; *) echo "  1: kit-setup adds $f, which is no kit file"; fails=$((fails+1)) ;; esac; done
for f in scripts/land.sh scripts/tracker.sh scripts/code-host.sh; do is "1: $f mode in git" "$GIT_MODE_EXECUTABLE" "$(git -C "$P" ls-tree kit-setup -- "$f" | awk '{print $1}')"; done
scripts_check "1" "$K/scripts"
akcheck "1" "$K/agent-kit.json" "$A" "" "$K"
is "1: the stored answers equal the answers" "$(jq -S . "$A")" "$(jq -S . "$P/private/scaffold-answers.json" 2>&1)"
is "1: private/ is not committed" "" "$(git -C "$P" ls-tree -r --name-only kit-setup -- private)"
# the instructions file: the original text, then the marked section
prefix_kept "1: AGENTS.md" "$tmp/o/$c.agents" "$K/AGENTS.md"
section_check "1: AGENTS.md" "$K/AGENTS.md"
only_additions "1: .gitignore" "$tmp/o/$c.gitignore" "$K/.gitignore"
for l in node_modules/ dist/ private/ .worktrees/; do is "1: .gitignore has $l once" 1 "$(grep -cxF -- "$l" "$K/.gitignore")"; done
# 2: no file that existed is deleted or overwritten, but the three
sums "$P" >"$tmp/b/$c.after"; sums "$K" >"$tmp/b/$c.kafter"
is "2: files of the work tree changed or gone, but the three" "" "$(unchanged_except "$tmp/b/$c.sums" "$tmp/b/$c.after" ./AGENTS.md ./agent-kit.json ./.gitignore | tr '\n' ' ')"
is "2: files of kit-setup changed or gone, but the three" "" "$(unchanged_except "$tmp/b/$c.sums" "$tmp/b/$c.kafter" ./AGENTS.md ./agent-kit.json ./.gitignore | tr '\n' ' ')"
is "2: the parent folder holds only the project" "$(cat "$tmp/b/$c.parent")" "$(ls -A "$tmp/ws/$c")"
# the hand-over and the closing doctor run
contains "1: the hand-over names kit-setup" kit-setup "$out"
contains "1: the hand-over says how to merge it" merge "$out"
grep -qF -- "--project $P" "$tmp/log/$c.doctor" 2>/dev/null || { echo "  1: the script did not end with doctor --project $P (log: $(cat "$tmp/log/$c.doctor" 2>&1))"; fails=$((fails+1)); }
contains "1: the doctor lines are shown" "doctor: project" "$out"
# 3: a second run with the same answers changes nothing
snap "$P" "$tmp/b/$c.snap1"
sc $c --answers "$A" --yes
check "3: the second run" 0 "$rc"
snap "$P" "$tmp/b/$c.snap2"
yes_ "3: the second run changed nothing (refs, HEAD, status, files, exclude)" cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2"
cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2" || diff "$tmp/b/$c.snap1" "$tmp/b/$c.snap2" | head -n "$HEAD_LINES_DIFF" | sed 's/^/    /'
is "3: still one commit on kit-setup" 1 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
# 9: the kit's project checks pass on the result
git -C "$P" checkout -q kit-setup 2>/dev/null
is "1: a clean tree on kit-setup" "" "$(git -C "$P" status --porcelain 2>&1)"
project_checks_pass "9: every kit project check passes (committed layout)" "$P"
}

# =============================================================================================================================
# the private layout
# =============================================================================================================================
t_private() {
amk prv private; local c=prv
printf '# my own local ignores\nmy-local-ignore\n' >>"$P/.git/info/exclude"
sums "$P" >"$tmp/b/$c.sums"; refs_now "$P" >"$tmp/b/$c.refs"; cp "$P/.git/info/exclude" "$tmp/o/$c.exclude"; ls -A "$tmp/ws/$c" >"$tmp/b/$c.parent"
head0="$(git -C "$P" rev-parse HEAD)"; commits0="$(git -C "$P" rev-list --all --count)"
sc $c --answers "$A" --yes
check "4: adapt mode, private layout" 0 "$rc"
is "4: no commit is made" "$head0" "$(git -C "$P" rev-parse HEAD 2>&1)"
is "4: no commit on any branch" "$commits0" "$(git -C "$P" rev-list --all --count 2>&1)"
is "4: no branch is made or moved" "$(cat "$tmp/b/$c.refs")" "$(refs_now "$P")"
is "4: git status --porcelain is empty" "" "$(git -C "$P" status --porcelain 2>&1)"
sums "$P" >"$tmp/b/$c.after"
is "4: no file that existed is changed or gone (AGENTS.md and .gitignore stay as they were)" "" "$(unchanged_except "$tmp/b/$c.sums" "$tmp/b/$c.after" | tr '\n' ' ')"
new="$(LC_ALL=C comm "$COMM_ONLY_SECOND" <(cut -d' ' -f1 "$tmp/b/$c.sums") <(cut -d' ' -f1 "$tmp/b/$c.after") | tr '\n' ' ')"
is "4: the only new file outside private/ is CLAUDE.local.md" "./CLAUDE.local.md " "$new"
[ ! -e "$P/agent-kit.json" ] || { echo "  4: agent-kit.json was written at the root"; fails=$((fails+1)); }
[ ! -e "$P/scripts" ] || { echo "  4: a scripts/ folder was made at the root"; fails=$((fails+1)); }
yes_ "4: private/agent-kit.json exists" test -f "$P/private/agent-kit.json"
scripts_check "$LAYOUT_CASE" "$P/private/scripts"
akcheck "$LAYOUT_CASE" "$P/private/agent-kit.json" "$A" "private/" "$P"
is "4: the stored answers equal the answers" "$(jq -S . "$A")" "$(jq -S . "$P/private/scaffold-answers.json" 2>&1)"
only_additions "$LAYOUT_CASE: .git/info/exclude" "$tmp/o/$c.exclude" "$P/.git/info/exclude"
for l in private/ .worktrees/ CLAUDE.local.md my-local-ignore; do is "4: .git/info/exclude has $l once" 1 "$(grep -cxF -- "$l" "$P/.git/info/exclude")"; done
yes_ "4: CLAUDE.local.md is ignored" git -C "$P" check-ignore -q CLAUDE.local.md
yes_ "4: private/agent-kit.json is ignored" git -C "$P" check-ignore -q private/agent-kit.json
section_check "$LAYOUT_CASE: CLAUDE.local.md" "$P/CLAUDE.local.md"
is "4: the parent folder holds only the project" "$(cat "$tmp/b/$c.parent")" "$(ls -A "$tmp/ws/$c")"
grep -qF -- "--project $P" "$tmp/log/$c.doctor" 2>/dev/null || { echo "  4: the script did not end with doctor --project $P"; fails=$((fails+1)); }
snap "$P" "$tmp/b/$c.snap1"
sc $c --answers "$A" --yes
check "3: the second run, private layout" 0 "$rc"
snap "$P" "$tmp/b/$c.snap2"
yes_ "3: the second run changed nothing, private layout" cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2"
cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2" || diff "$tmp/b/$c.snap1" "$tmp/b/$c.snap2" | head -n "$HEAD_LINES_DIFF" | sed 's/^/    /'
project_checks_pass "9: every kit project check passes (private layout)" "$P"
}
# a CLAUDE.local.md that exists already (and is already ignored): its text stays, the section is added, the line is not doubled
t_private_local() {
amk prvl private; local c=prvl
printf 'CLAUDE.local.md\n' >>"$P/.git/info/exclude"
printf '# My local notes\n\nKeep this.\n' >"$P/CLAUDE.local.md"; cp "$P/CLAUDE.local.md" "$tmp/o/$c.local"
sc $c --answers "$A" --yes
check "4: a CLAUDE.local.md that exists" 0 "$rc"
prefix_kept "$LAYOUT_CASE: CLAUDE.local.md" "$tmp/o/$c.local" "$P/CLAUDE.local.md"
section_check "4: existing CLAUDE.local.md" "$P/CLAUDE.local.md"
is "4: the exclude line is not doubled" 1 "$(grep -cxF CLAUDE.local.md "$P/.git/info/exclude")"
is "4: git status --porcelain is empty" "" "$(git -C "$P" status --porcelain 2>&1)"
}

# =============================================================================================================================
# an agent-kit.json with the old tracker keys
# =============================================================================================================================
# migrate_case CASE LAYOUT YESNO: the project has its own agent-kit.json with set_status and release_items. YESNO is the value of
# migrate_old_keys in the answers ("yes", or "none" for no such field).
migrate_case() {
  local c="$1" lay="$2" yn="$3" f="" want have
  if [ "$yn" = none ]; then amk "$c" "$lay"; else amk "$c" "$lay" std ".migrate_old_keys = \"$yn\""; fi
  jq -n --argjson sizes "$SIZES_JSON" --arg preview "echo http://localhost:$PREVIEW_PORT" --argjson nested "$CUSTOM_NESTED_JSON" '{
    check: "make check", test_paths: ["test/**", "**/*.test.*"], risk_paths: ["src/auth/**"], critical_modules: ["src/pay"],
    environments: {
      dev: {branch: "develop", deploy: "echo deploy dev", address: "https://dev.example.invalid", writes: true, deploy_on: "merge"},
      prod: {branch: "main", deploy: "echo deploy prod", address: "https://prod.example.invalid", writes: false}},
    tracker: {name: "the file tracker", show: "task issue:show <N>", new: "task issue:new", create_slice: "task issue:slice <N>",
      file_bug: "task issue:bug", size: "task issue:size <N>", sizes: $sizes, search: "task issue:search",
      set_status: "task issue:status <N>", release_items: "task release:items", custom_note: "keep me"},
    code_host: {open_item: "task host:open-item", open: "task host:open", merge: "task host:merge", revert: "task host:revert <sha>"},
    preview: $preview, preview_stop: "echo stopped", land: "task land",
    smoke: "echo smoke", smoke_prod: "echo smoke prod", e2e: "echo e2e", runtime_paths: ["src/**"],
    custom_top: {nested: $nested, on: true}}' >"$tmp/o/$c.existing.json"
  jq -S '.' "$tmp/o/$c.existing.json" >/dev/null
  jq --argjson s "$SIZES_JSON" '.sizes = $s' "$A" >"$A.new"; mv "$A.new" "$A"
  if [ "$lay" = private ]; then
    mkdir -p "$P/private"; cp "$tmp/o/$c.existing.json" "$P/private/agent-kit.json"; f="$P/private/agent-kit.json"
    printf 'private/\n' >>"$P/.git/info/exclude"
  else
    cp "$tmp/o/$c.existing.json" "$P/agent-kit.json"; git -C "$P" add agent-kit.json; git -C "$P" commit -q -m "own agent-kit.json"
  fi
  sc "$c" --answers "$A" --yes
  check "5: $lay layout, migrate_old_keys $yn" 0 "$rc"
  if [ "$lay" = committed ]; then ktree "$c"; f="$tmp/k/$c/agent-kit.json"; fi
  cs="$(jq -r '.commits_since // ""' "$f" 2>/dev/null)"
  [[ $cs =~ $UTC_TIME_RE ]] || { echo "  5: $lay layout, migrate_old_keys $yn: commits_since is not a UTC time: '$cs'"; fails=$((fails+1)); }
  want="$(jq -S --argjson m "$(jq -c .moments "$A")" --arg yn "$yn" --arg cs "$cs" '
    (if $yn == "yes" then .tracker |= del(.set_status, .release_items) else . end)
    | .tracker.writes = "ask" | .tracker.moments = $m | .mutation = false | .tag_format = "default" | .commits_since = $cs' "$tmp/o/$c.existing.json")"
  # the check gets the new calls in front, and the project a profile (tests/scaffold-checks/ holds which)
  local prefix="" new_check old_check
  [ "$lay" != private ] || prefix="private/"
  old_check="$(jq -r .check <<<"$want")"
  new_check="$(jq -r .check "$f" 2>/dev/null | tr '\n' ' ')"; new_check="${new_check% }"
  [[ "$new_check" == *"${prefix}scripts/structure/check-structure.sh"*"$old_check"* ]] ||
    { echo "  5: $lay layout, migrate_old_keys $yn: check is not the structure check, then '$old_check': $new_check"; fails=$((fails+1)); }
  want="$(jq -S --arg c "$(jq -r .check "$f" 2>/dev/null)" '.check = $c | .layout.profile = "scripts"' <<<"$want")"
  have="$(jq -S . "$f" 2>&1)"
  if [ "$want" != "$have" ]; then
    echo "  5: $lay layout, migrate_old_keys $yn: agent-kit.json is not the old one plus the answers' keys:"
    diff <(echo "$want") <(echo "$have") | head -n "$HEAD_LINES_LONG" | sed 's/^/    /'
    fails=$((fails+1))
  fi
  if [ "$yn" != yes ]; then
    is "5: without the owner's yes the old keys stay (set_status)" "task issue:status <N>" "$(jq -r .tracker.set_status "$f")"
    is "5: without the owner's yes the old keys stay (release_items)" "task release:items" "$(jq -r .tracker.release_items "$f")"
  fi
  [ "$lay" != committed ] || git -C "$P" checkout -q kit-setup 2>/dev/null
  yes_ "5: the tracker-moments project check passes on the result" bash "$src/kit/project-checks/tracker-moments.sh" "$P"
}
t_migrate_committed_yes() { migrate_case mig1 committed yes; }
t_migrate_committed_no() { migrate_case mig2 committed no; }
t_migrate_committed_none() { migrate_case mig3 committed none; }
t_migrate_private_yes() { migrate_case mig4 private yes; }

# A project made from the kit's old template (before moments): tracker.set_status and release_items, and NO tracker.new.
# /build stops without tracker.new, so adapt mode must leave one, whatever the owner said about the old keys.
old_template_json() {
  cat <<'OLDJSON'
{
  "check": "npm run lint && npm test",
  "test_paths": ["test/**", "**/*.test.*", "e2e/**"],
  "risk_paths": ["src/auth/**", "src/billing/**", "migrations/**"],
  "environments": {
    "dev": { "branch": "develop", "deploy": "echo 'set environments.dev.deploy in agent-kit.json' >&2; exit 2", "address": "http://localhost:3000", "writes": true, "deploy_on": "merge" },
    "prod": { "branch": "main", "deploy": "echo 'set environments.prod.deploy in agent-kit.json' >&2; exit 2", "address": "https://example.invalid", "writes": false }
  },
  "tracker": {
    "show": "scripts/tracker.sh show <N>",
    "size": "scripts/tracker.sh size <N>",
    "create_slice": "scripts/tracker.sh create-slice <N>",
    "set_status": "scripts/tracker.sh set-status <N>",
    "file_bug": "scripts/tracker.sh file-bug",
    "release_items": "scripts/tracker.sh release-items"
  },
  "code_host": {
    "open_item": "scripts/code-host.sh open-item",
    "open": "scripts/code-host.sh open",
    "merge": "scripts/code-host.sh merge",
    "revert": "scripts/code-host.sh revert <sha>"
  },
  "preview": "echo 'set preview in agent-kit.json' >&2; exit 2",
  "preview_stop": "echo 'set preview_stop in agent-kit.json' >&2; exit 2",
  "land": "scripts/land.sh",
  "smoke": "echo 'set smoke in agent-kit.json' >&2; exit 2",
  "smoke_prod": "echo 'set smoke_prod in agent-kit.json' >&2; exit 2",
  "e2e": "echo 'set e2e in agent-kit.json' >&2; exit 2",
  "runtime_paths": ["src/**", "package.json", "package-lock.json"],
  "critical_modules": [],
  "mutation": false
}
OLDJSON
}
# oldtpl_case CASE YESNO [FILTER]: an existing agent-kit.json from the old template, adapt, then the keys the stages need
oldtpl_case() {
  local c="$1" yn="$2" key v f
  amk "$c" committed std ".migrate_old_keys = \"$yn\" | .sizes = $SIZES_JSON | ${3:-.}"
  old_template_json >"$P/agent-kit.json"; git -C "$P" add agent-kit.json; git -C "$P" commit -q -m "old kit template"
  sc "$c" --answers "$A" --yes
  check "old template, migrate_old_keys $yn" 0 "$rc"
  ktree "$c"; f="$tmp/k/$c/agent-kit.json"
  for key in writes new show create_slice file_bug moments size sizes name; do
    [ "$(jq -r --arg k "$key" '.tracker[$k] | if . == null then "" else "set" end' "$f" 2>/dev/null)" = set ] ||
      { echo "  old template, migrate_old_keys $yn: agent-kit.json lacks tracker.$key (the stages need it)"; fails=$((fails+1)); }
  done
  v="$(jq -r '.tracker.new | if type == "string" then . else "" end' "$f" 2>/dev/null)"
  [ -n "$v" ] || { echo "  old template, migrate_old_keys $yn: tracker.new is not a non-empty text"; fails=$((fails+1)); }
  ot_new="$v"
}
t_oldtpl_yes() {
local v; oldtpl_case ot1 yes; v="$ot_new"
case "$v" in scripts/tracker.sh*) ;; *) echo "  migrate yes: tracker.new for the file adapter is not a scripts/tracker.sh command: '$v'"; fails=$((fails+1)) ;; esac
}
t_oldtpl_no() {
local v; oldtpl_case ot2 no; v="$ot_new"
case "$v" in scripts/tracker.sh*) ;; *) echo "  migrate no: tracker.new for the file adapter is not a scripts/tracker.sh command: '$v'"; fails=$((fails+1)) ;; esac
is "migrate no: set_status stays" "scripts/tracker.sh set-status <N>" "$(jq -r .tracker.set_status "$tmp/k/ot2/agent-kit.json" 2>&1)"
}
t_oldtpl_agent() {
local v; oldtpl_case ot3 yes '.tracker = "agent:Linear" | .moments["planning-started"] = "agent: use the Linear tools to move item <N> to Planning"
  | .moments["build-started"] = "agent: use the Linear tools to move item <N> to In Progress"
  | .moments["build-finished"] = "owner: move <N> to \"In Review\"" | .moments["released"] = "agent: use the Linear tools to move item <N> to Done"
  | .moments["sent-back"] = null'; v="$ot_new"
case "$v" in 'agent: '*Linear*) ;; *) echo "  agent tracker: tracker.new is not an agent: line naming Linear: '$v'"; fails=$((fails+1)) ;; esac
}

# a project that was adapted and merged, with no state of the script: a run changes nothing and makes no commit
t_migrated_rerun() {
amk mrr committed; local c=mrr
sc $c --answers "$A" --yes; check "rerun: the first run" 0 "$rc"
git -C "$P" checkout -q main; git -C "$P" merge -q --ff-only kit-setup
rm -f "$P/private/scaffold-state.json" "$P/private/scaffold-answers.json"
snap "$P" "$tmp/b/$c.snap1"
sc $c --answers "$A" --yes
check "5: a rerun on a project that is already adapted" 0 "$rc"
snap "$P" "$tmp/b/$c.snap2"
yes_ "5: it changes nothing and makes no commit" cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2"
cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2" || diff "$tmp/b/$c.snap1" "$tmp/b/$c.snap2" | head -n "$HEAD_LINES_DIFF" | sed 's/^/    /'
is "5: no commit after the merge" "" "$(git -C "$P" rev-list main..HEAD)"
}

# an old section between the markers is replaced; the text around it stays
t_stale_section() {
amk stl committed; local c=stl
{ cat "$P/AGENTS.md"; printf '\n%s\n## Task tracking\n\n- Tracker: an old one.\n- A stale line.\n%s\n\n## After the section\n\nMy own closing text.\n' "$START" "$END"; } >"$P/AGENTS.md.new"
mv "$P/AGENTS.md.new" "$P/AGENTS.md"; git -C "$P" add -A; git -C "$P" commit -q -m "old section"
cp "$P/AGENTS.md" "$tmp/o/$c.agents"
sc $c --answers "$A" --yes
check "section: a rerun on an old section" 0 "$rc"
ktree $c; f="$tmp/k/$c/AGENTS.md"
section_check "section" "$f"
! grep -qF 'A stale line.' "$f" || { echo "  section: the stale line is still there"; fails=$((fails+1)); }
! grep -qF 'an old one' "$f" || { echo "  section: the old tracker line is still there"; fails=$((fails+1)); }
contains "section: the text after the section stays" "My own closing text." "$(cat "$f")"
contains "section: the heading after the section stays" "## After the section" "$(cat "$f")"
contains "section: the text before the section stays" "Use tabs." "$(cat "$f")"
is "section: one Task tracking heading" 1 "$(grep -cxF '## Task tracking' "$f")"
}

# no AGENTS.md: the section goes into the instructions file the project's agents already read
t_claudemd_only() {
amk cmo committed claudeonly; local c=cmo
cp "$P/CLAUDE.md" "$tmp/o/$c.claude"
sc $c --answers "$A" --yes
check "instructions file: CLAUDE.md only" 0 "$rc"
ktree $c
prefix_kept "instructions file: CLAUDE.md" "$tmp/o/$c.claude" "$tmp/k/$c/CLAUDE.md"
section_check "instructions file: CLAUDE.md" "$tmp/k/$c/CLAUDE.md"
[ ! -e "$tmp/k/$c/AGENTS.md" ] || { echo "  instructions file: an AGENTS.md was made next to CLAUDE.md"; fails=$((fails+1)); }
}

# =============================================================================================================================
# Mutation testing in adapt mode: the same step, mutation-tool
# =============================================================================================================================
t_mutation_on() {
amk mon committed std "$MUT"; local c=mon
sc $c --answers "$A" --yes
check "mutation on: adapt mode" 0 "$rc"
is "mutation on: the install ran once" 1 "$(installs $c)"
ktree $c
yes_ "mutation on: what the install wrote is in the kit-setup commit" test -f "$tmp/k/$c/mutation-tool.lock"
is "mutation on: still one commit on kit-setup" 1 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
is "mutation on: agent-kit.json holds the object" "$(mutation_want "$A")" "$(jq -S -c .mutation "$tmp/k/$c/agent-kit.json" 2>&1)"
yes_ "mutation on: mutation-tool is recorded" jq -e '.steps | index("mutation-tool") != null' "$P/private/scaffold-state.json"
sc $c --answers "$A" --yes
check "mutation on: a rerun" 0 "$rc"
is "mutation on: the rerun does not install again" 1 "$(installs $c)"
git -C "$P" checkout -q kit-setup 2>/dev/null
project_checks_pass "9: every kit project check passes with the mutation object" "$P"
}
t_mutation_ready() {
amk mrd committed std "$MUT | .mutation = \"ready\""; local c=mrd
sc $c --answers "$A" --yes
check "mutation ready: adapt mode" 0 "$rc"
is "mutation ready: the install ran once" 1 "$(installs $c)"
ktree $c
is "mutation ready: agent-kit.json holds the object with enabled false" "$(mutation_want "$A")" "$(jq -S -c .mutation "$tmp/k/$c/agent-kit.json" 2>&1)"
}
t_mutation_off() {
amk mof committed std "$MUT | .mutation = \"off\" | .mutation_tool = \"\" | .mutation_reader = \"pytest\""; local c=mof
sc $c --answers "$A" --yes
check "mutation off: adapt mode" 0 "$rc"
is "mutation off: nothing was installed" 0 "$(installs $c)"
ktree $c
is "mutation off: agent-kit.json says false" false "$(jq -c .mutation "$tmp/k/$c/agent-kit.json" 2>&1)"
}
t_mutation_fail() {
amk mfl committed std "$MUT | .mutation_install = \"sh \\(\$fix)/mutation-install.sh \\(\$tmp)/mfl.marker\""; local c=mfl
main0="$(git -C "$P" rev-parse main)"
sc $c --answers "$A" --yes
check "mutation install fails: adapt mode is exit 1" 1 "$rc"
is "mutation install fails: main is where it was" "$main0" "$(git -C "$P" rev-parse main 2>&1)"
is "mutation install fails: no commit on kit-setup" 0 "$(git -C "$P" rev-list --count main..kit-setup 2>/dev/null || echo 0)"
sc $c --answers "$A" --yes
check "mutation install fails: the rerun" 0 "$rc"
is "mutation install fails: it ran twice in all" "$WANT_INSTALLS" "$(installs $c)"
is "mutation install fails: one commit on kit-setup after the rerun" 1 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
yes_ "mutation install fails: agent-kit.json is on kit-setup" git -C "$P" cat-file -e kit-setup:agent-kit.json
}

# =============================================================================================================================
# The real doctor on the result, once on the committed layout as the script left it and once with a setting broken. The private
# layout and the mutation object are covered by kit/bin/checks/project-checks, which doctor --project runs, in the cases above.
# =============================================================================================================================
kit_checkout="$(cd "$src" && pwd -P)"
# real_doctor DIR: the kit's own doctor on the project; sets out and rc. --staged comes last and names no file, so doctor leaves
# out every hook test. It would add the files this checkout's index deletes: the ceiling keeps git in kit/ from finding that index.
real_doctor() {
  out="$(cd "$tmp/cwd" && GIT_CEILING_DIRECTORIES="$kit_checkout" "$src/kit/bin/doctor" --project "$1" --staged 2>&1)"; rc=$?
}
# doctor_agrees LABEL DIR: the last real_doctor did the project's checks, with the result they give when run directly, and
# reported nothing else as failed
doctor_agrees() {
  local l="$1" direct direct_rc
  direct="$("$src/kit/bin/checks/project-checks" "$2" --all 2>&1)"; direct_rc=$?
  contains "$l: doctor names the project" "doctor: project $2" "$out"
  check "$l: doctor ends like the project checks" "$direct_rc" "$rc"
  is "$l: doctor fails the checks that fail when run directly, and nothing else" \
    "$(sed -n 's/^FAIL \([a-z0-9-]*\):.*/project check \1/p' <<<"$direct" | sort)" \
    "$(sed -n 's/^  FAIL //p' <<<"$out" | sed 's/^\(project check [a-z0-9-]*\):.*/\1/' | sort)"
  if [ "$direct_rc" -eq 0 ]; then
    contains "$l: doctor counts the checks that passed" "project checks: $(grep -c '^ok ' <<<"$direct") pass," "$out"
    lacks "$l: a check passed" "project checks: 0 pass" "$out"
    contains "$l: doctor ran to its end" "doctor: 0 failed," "$out"
  fi
}
t_real_doctor() {
amk rdc committed; local c=rdc
sc $c --answers "$A" --yes
check "9: adapt mode, committed layout" 0 "$rc"
git -C "$P" checkout -q kit-setup; check "9: the branch kit-setup is checked out" 0 $?
is "9: git in the project finds the project" "$P" "$(git -C "$P" rev-parse --show-toplevel 2>&1)"
no_ "9: under the ceiling git in kit/ finds no checkout" env GIT_CEILING_DIRECTORIES="$kit_checkout" git -C "$kit_checkout/kit" rev-parse --show-toplevel
real_doctor "$P"
check "9: the real doctor passes" 0 "$rc"
doctor_agrees "9, as set up" "$P"
hook_count="$(find "$src/kit/hooks" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
contains "9: no hook test ran" "hook tests left out: $hook_count of $hook_count" "$out"
jq 'del(.tracker.moments)' "$P/agent-kit.json" >"$tmp/b/$c.json"; cp "$tmp/b/$c.json" "$P/agent-kit.json"
real_doctor "$P"
isnt "9: a project without its moments fails the real doctor" 0 "$rc"
contains "9: doctor names the check that failed" "FAIL project check tracker-moments:" "$out"
doctor_agrees "9, moments gone" "$P"
}

# --- run the cases side by side, a few at a time (lib/cases.sh): each has its own folders and logs; a failure line starts with two spaces
cases="$(case_names t_)" || exit 1
for f in $cases; do case_start "$tmp/res" "$f" "$f"; done
cases_finish "$tmp/res"

[ "$fails" -eq 0 ] || exit 1
exit 0
