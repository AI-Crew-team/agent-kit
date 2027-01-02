#!/usr/bin/env bash
# kit/skills/scaffold/scripts/scaffold.sh, adapt mode: existing scripts, what is refused, the trackers, a failed run and its
# rerun, the plan and the hand-over. The interface these tests fix is at the top of tests/scaffold/adapt.test.sh.
# reads: kit/skills/scaffold kit/templates/project kit/bin/doctor kit/bin/checks/project-checks kit/hooks/reviewed-fixture.sh kit/project-checks/tracker-moments.sh tests/fixtures/scaffold
# shellcheck source=../setup/scaffold-adapt.sh
source "$(dirname "$0")/../setup/scaffold-adapt.sh"

# =============================================================================================================================
# Existing scripts are left alone and listed
# =============================================================================================================================
t_own_scripts() {
amk ows committed scripts; local c=ows
cp "$P/scripts/land.sh" "$tmp/o/$c.land"; cp "$P/scripts/tracker.sh" "$tmp/o/$c.tracker"; cp "$P/scripts/build.sh" "$tmp/o/$c.build"
sc $c --answers "$A" --yes
check "scripts: a project with its own land.sh and tracker.sh" 0 "$rc"
ktree $c; K="$tmp/k/$c"
yes_ "scripts: land.sh is left alone" cmp -s "$tmp/o/$c.land" "$K/scripts/land.sh"
yes_ "scripts: tracker.sh is left alone" cmp -s "$tmp/o/$c.tracker" "$K/scripts/tracker.sh"
yes_ "scripts: build.sh is left alone" cmp -s "$tmp/o/$c.build" "$K/scripts/build.sh"
yes_ "scripts: the missing code-host.sh is copied" cmp -s "$tpl/code-hosts/git.sh" "$K/scripts/code-host.sh"
for f in land.sh tracker.sh; do
  line="$(grep -F "scripts/$f" <<<"$out" | grep -i 'left alone' | head -1)"
  [ -n "$line" ] || { echo "  scripts: the hand-over has no line with scripts/$f and 'left alone'"; fails=$((fails+1)); }
done
contains "scripts: the hand-over shows what the template's land.sh would change" "echo custom land" "$out"
contains "scripts: the hand-over shows what the template's tracker.sh would change" "echo custom tracker" "$out"
yes_ "scripts: the project's own scripts keep their mode" test "$(git -C "$P" ls-tree kit-setup -- scripts/land.sh | awk '{print $1}')" = "$GIT_MODE_EXECUTABLE"
}

# The private layout, a project with NO private/ folder, the moments in the plain form adapt.md tells the session to write
# (scripts/tracker.sh move <N> <status>). Every command the kit runs must name a script that exists, under private/scripts/.
t_private_plain_moments() {
amk ppm private std '.moments |= with_entries(.value |= (if type == "string" then sub("^private/"; "") else . end))'; local c=ppm k w v
[ ! -e "$P/private" ] || { echo "  the fixture has a private/ folder already"; fails=$((fails+1)); }
contains "the answers use the plain form" '"scripts/tracker.sh move <N> planning"' "$(jq -c .moments "$A")"
sc $c --answers "$A" --yes
check "private layout, plain moments" 0 "$rc"
k="$P/private/agent-kit.json"
while IFS= read -r v; do
  w="${v%% *}"
  case "$w" in private/scripts/*) ;; *) echo "  the command '$v' does not run from private/scripts/"; fails=$((fails+1)); continue ;; esac
  (cd "$P" && test -x "$w") || { echo "  the command '$v': its first word $w is not an executable file from the project root"; fails=$((fails+1)); }
done < <(jq -r '[(.tracker.moments[]?), .tracker.show, .tracker.new, .tracker.size, .tracker.create_slice, .tracker.file_bug, .tracker.search, .land, (.code_host[]?)]
  | .[] | select(type == "string" and (startswith("agent:") | not) and (startswith("owner:") | not))' "$k" 2>/dev/null)
is "a moment is rewritten to the private path" "private/scripts/tracker.sh move <N> planning" "$(jq -r '.tracker.moments["planning-started"]' "$k" 2>&1)"
is "the released moment keeps its flag" "private/scripts/tracker.sh move <N> done --close" "$(jq -r '.tracker.moments.released' "$k" 2>&1)"
is "an owner: moment is left as it is" 'owner: move <N> to "In QA"' "$(jq -r '.tracker.moments.landed' "$k" 2>&1)"
}

# N1: committed layout. Back on the branch the script started from, the script's own files in private/ must not show as untracked.
t_committed_private_ignored() {
amk cpi committed; local c=cpi
sc $c --answers "$A" --yes
check "N1: adapt mode, committed layout" 0 "$rc"
is "N1: the script ends on the branch it started from" main "$(git -C "$P" symbolic-ref --short HEAD 2>&1)"
is "N1: git status --porcelain is empty on the original branch" "" "$(git -C "$P" status --porcelain 2>&1)"
for f in private/scaffold-answers.json private/scaffold-state.json; do
  yes_ "N1: $f is ignored on the original branch" git -C "$P" check-ignore -q "$f"
done
}

# N2: the mutation install fails in the committed layout. The script stops where it is: its files stay uncommitted on
# kit-setup, main is untouched, and the same command finishes.
t_mutation_fail_stop() {
amk mfr committed std "$MUT | .mutation_install = \"sh \\(\$fix)/mutation-install.sh \\(\$tmp)/mfr.marker\""; local c=mfr
main0="$(git -C "$P" rev-parse main)"
sc $c --answers "$A" --yes
check "N2: the install fails" 1 "$rc"
is "N2: HEAD stays on kit-setup" kit-setup "$(git -C "$P" symbolic-ref --short HEAD 2>&1)"
is "N2: nothing is committed" 0 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
is "N2: main is where it was" "$main0" "$(git -C "$P" rev-parse main 2>&1)"
yes_ "N2: the kit's agent-kit.json stays" test -f "$P/agent-kit.json"
contains "N2: the message points to git status" "git status" "$out"
yes_ "N2: the state file is there" test -f "$P/private/scaffold-state.json"
no_ "N2: the state file does not record mutation-tool" jq -e '.steps | index("mutation-tool") != null' "$P/private/scaffold-state.json"
sc $c --answers "$A" --yes
check "N2: the rerun" 0 "$rc"
is "N2: the rerun ends on the original branch" main "$(git -C "$P" symbolic-ref --short HEAD 2>&1)"
is "N2: after the rerun, one commit on kit-setup" 1 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
yes_ "N2: after the rerun, agent-kit.json is on kit-setup" git -C "$P" cat-file -e kit-setup:agent-kit.json
yes_ "N2: after the rerun, what the install wrote is on kit-setup" git -C "$P" cat-file -e kit-setup:mutation-tool.lock
is "N2: after the rerun, git status --porcelain is empty" "" "$(git -C "$P" status --porcelain 2>&1)"
}

# N3: an own scripts/tracker.sh that has no `move` is left alone, and the hand-over says the moments need it.
t_own_tracker_nomove() {
amk onm committed scripts; local c=onm line
sc $c --answers "$A" --yes
check "N3: an own tracker.sh without move" 0 "$rc"
line="$(grep -F 'scripts/tracker.sh' <<<"${out//"$src"/}" | grep -w 'move' | grep -vE '^    [-+ @]' | head -1 || true)"
[ -n "$line" ] || { echo "  N3: no hand-over line names scripts/tracker.sh and the word move (the moments need it)"; fails=$((fails+1)); }
# an own tracker.sh that does handle move: no such line
amk onm2 committed scripts; c=onm2
printf '#!/bin/sh\ncase "$1" in\n  move) echo moved ;;\n  *) echo custom tracker ;;\nesac\n' >"$P/scripts/tracker.sh"
git -C "$P" add -A; git -C "$P" commit -q -m "tracker with move"
sc $c --answers "$A" --yes
check "N3: an own tracker.sh with move" 0 "$rc"
line="$(grep -F 'scripts/tracker.sh' <<<"${out//"$src"/}" | grep -w 'move' | grep -vE '^    [-+ @]' | head -1 || true)"
[ -z "$line" ] || { echo "  N3: the hand-over warns about move although the own tracker.sh has it: $line"; fails=$((fails+1)); }
}

# =============================================================================================================================
# what adapt mode refuses
# =============================================================================================================================
t_refuse_nogit() {
local w="$tmp/ws/wrap/wrapper"; mkdir -p "$w/alpha" "$w/beta" "$w/docs"
git -C "$w/alpha" init -q -b main; git -C "$w/beta" init -q -b main; echo x >"$w/docs/a.txt"; echo y >"$w/notes.txt"
amk wrapa committed; jq --arg t "$w" '.target = $t' "$A" >"$tmp/in/wrap.json"
ls -A "$w" >"$tmp/b/wrap.list"
sc wrap --answers "$tmp/in/wrap.json" --yes
check "6: a folder that is not a git repository" "$EXIT_USAGE" "$rc"
contains "6: it names the repository alpha" alpha "$out"
contains "6: it names the repository beta" beta "$out"
lacks "6: it does not call docs a repository" docs "$out"
is "6: the folder is as it was (no git init, no files)" "$(cat "$tmp/b/wrap.list")" "$(ls -A "$w")"
[ ! -e "$w/.git" ] || { echo "  6: adapt mode ran git init in the wrapper folder"; fails=$((fails+1)); }
is "6: nothing was made in the parent" "wrapper" "$(ls -A "$tmp/ws/wrap")"
# a folder of files with no repository anywhere below it
local p="$tmp/ws/plain/proj"; mkdir -p "$p/src"; echo x >"$p/src/a.txt"
amk plaina committed; jq --arg t "$p" '.target = $t' "$A" >"$tmp/in/plain.json"
sc plain --answers "$tmp/in/plain.json" --yes
check "6: a folder with files and no repository" "$EXIT_USAGE" "$rc"
[ ! -e "$p/.git" ] || { echo "  6: adapt mode ran git init in a plain folder"; fails=$((fails+1)); }
is "6: the plain folder is as it was" "src" "$(ls -A "$p")"
}
t_refuse_dirty() {
amk drt committed; local c=drt
echo "changed" >>"$P/src/app.sh"; echo "new" >"$P/untracked-file.txt"
sums "$P" >"$tmp/b/$c.sums"; refs_now "$P" >"$tmp/b/$c.refs"
sc $c --answers "$A" --yes
check "6: uncommitted changes, committed layout" "$EXIT_USAGE" "$rc"
contains "6: the changed file is named" src/app.sh "$out"
contains "6: the untracked file is named" untracked-file.txt "$out"
sums "$P" >"$tmp/b/$c.after"
is "6: nothing changed" "$(cat "$tmp/b/$c.sums")" "$(cat "$tmp/b/$c.after")"
is "6: no branch was made" "$(cat "$tmp/b/$c.refs")" "$(refs_now "$P")"
[ ! -e "$P/private" ] || { echo "  6: a private/ folder was made before the refusal"; fails=$((fails+1)); }
}
t_nocommits() {
amk nco committed nocommits; local c=nco
sc $c --answers "$A" --yes
check "no commits, committed layout" "$EXIT_USAGE" "$rc"
contains "no commits: it says to make a first commit" "make a first commit" "$out"
is "no commits: nothing was written" "notes.txt" "$(cd "$P" && find . -mindepth 1 -maxdepth 1 -not -name .git | sed 's|^\./||' | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')"
amk ncp private nocommits; local p=ncp
sc $p --answers "$A" --yes
check "no commits, private layout" 0 "$rc"
no_ "no commits: no commit is made" git -C "$P" rev-parse -q --verify HEAD
yes_ "no commits: private/agent-kit.json exists" test -f "$P/private/agent-kit.json"
is "no commits: the file that was there is as it was" "my notes" "$(cat "$P/notes.txt")"
is "no commits: git status shows only the file that was there" "?? notes.txt" "$(git -C "$P" status --porcelain 2>&1)"
}
# a private layout works on a dirty tree: it commits nothing
t_private_dirty() {
amk pdr private; local c=pdr
echo "changed" >>"$P/src/app.sh"; echo "new" >"$P/untracked-file.txt"
sc $c --answers "$A" --yes
check "6: uncommitted changes, private layout" 0 "$rc"
is "6: git status shows the same two files" " M src/app.sh
?? untracked-file.txt" "$(git -C "$P" status --porcelain 2>&1)"
}

# =============================================================================================================================
# the answers file of adapt mode
# =============================================================================================================================
# arefuse N LABEL FILTER WORD [LAYOUT]: exit 2, WORD is named, the repository is as it was
arefuse() {
  local c="ar$1" lay="${5:-committed}"
  amk "$c" "$lay" std "$3"
  refs_now "$P" >"$tmp/b/$c.refs"
  sc "$c" --answers "$A" --yes
  check "$2" "$EXIT_USAGE" "$rc"; contains "$2: names $4" "$4" "$out"
  is "$2: no branch was made" "$(cat "$tmp/b/$c.refs")" "$(refs_now "$P")"
  [ ! -e "$P/private" ] && [ ! -e "$P/agent-kit.json" ] || { echo "  $2: files were written before the refusal"; fails=$((fails+1)); }
}
t_adapt_missing() {
local f n=0
for f in name target layout code_host dev_branch prod_branch dev_deploy prod_deploy check test_paths runtime_paths preview preview_stop \
  smoke smoke_prod e2e tracker writes moments sizes mutation lookups; do
  n=$((n+1)); arefuse "m$n" "adapt: no $f" "del(.$f)" "$f"
done
}
t_adapt_forbidden() {
local f n=0
for f in generator platform package_manager test_file; do
  n=$((n+1)); arefuse "f$n" "adapt: the new-mode field $f" ".$f = \"x\"" "$f"
done
}
t_adapt_values() {
arefuse v1 "adapt: layout both" '.layout = "both"' layout
arefuse v2 "adapt: writes sometimes" '.writes = "sometimes"' writes
arefuse v3 "adapt: mode bogus" '.mode = "bogus"' mode
arefuse v4 "adapt: code_host svn" '.code_host = "svn"' code_host
arefuse v5 "adapt: tracker bogus" '.tracker = "bogus"' tracker
arefuse v6 "adapt: test_paths is text" '.test_paths = "test/**"' test_paths
arefuse v7 "adapt: runtime_paths is a number" ".runtime_paths = $BAD_NUMBER" runtime_paths
arefuse v8 "adapt: moments is a list" '.moments = []' moments
arefuse v9 "adapt: sizes is a list" '.sizes = ["XS"]' sizes
arefuse v10 "adapt: lookups is text" '.lookups = "none"' lookups
arefuse v11 "adapt: mutation maybe" '.mutation = "maybe"' mutation
arefuse v12 "adapt: tracker agent: with no name" '.tracker = "agent:"' tracker
arefuse v13 "adapt: layout bogus, private" '.layout = "x"' layout private
}
# a moment key missing from the answers is refused, and so is a moment that is not text or null (8)
t_adapt_moments() {
local m n=0
for m in planning-started spec-approved build-started build-finished landed release-checked released sent-back; do
  n=$((n+1)); arefuse "mm$n" "adapt: moments without $m" "del(.moments[\"$m\"])" "$m"
done
arefuse mn1 "adapt: a moment that is a number" ".moments[\"landed\"] = $BAD_NUMBER" landed
arefuse mn2 "adapt: a moment that is a list" '.moments["released"] = ["x"]' released
}
t_adapt_mutation_refusals() {
local k n=0
for k in tool reader test install; do
  n=$((n+1)); arefuse "mu$n" "adapt: on without mutation_$k" "$MUT | del(.mutation_$k)" "mutation_$k"
  n=$((n+1)); arefuse "mu$n" "adapt: ready without mutation_$k" "$MUT | .mutation = \"ready\" | del(.mutation_$k)" "mutation_$k"
done
arefuse mu20 "adapt: an unsupported reader" "$MUT | .mutation_reader = \"pytest\"" mutation_reader
arefuse mu21 "adapt: on without a yes to the install" "$MUT | del(.mutation_install_ok)" mutation_install_ok
arefuse mu22 "adapt: ready with a no to the install" "$MUT | .mutation = \"ready\" | .mutation_install_ok = \"no\"" mutation_install_ok
}
# mode defaults to new: an answers file of adapt fields without "mode" is a new-mode file, and refused as one
t_adapt_nomode() {
amk nmd committed std 'del(.mode)'; local c=nmd
sc $c --answers "$A" --yes
check "adapt fields with no mode are read as new mode" "$EXIT_USAGE" "$rc"
no_ "no kit-setup branch" git -C "$P" rev-parse -q --verify refs/heads/kit-setup
}

# =============================================================================================================================
# Trackers: an agent: tracker gets agent: lines, no script
# =============================================================================================================================
t_agent_tracker() {
amk agt committed std '.tracker = "agent:Linear" | .tracker_mcp_server = "none" | .moments["planning-started"] = "agent: use the Linear tools to move item <N> to Planning"
  | .moments["build-started"] = "agent: use the Linear tools to move item <N> to In Progress"
  | .moments["build-finished"] = "owner: move <N> to \"In Review\"" | .moments["released"] = "agent: use the Linear tools to move item <N> to Done"
  | .moments["sent-back"] = null'; local c=agt
sc $c --answers "$A" --yes
check "agent tracker: adapt mode" 0 "$rc"
ktree $c; k="$tmp/k/$c/agent-kit.json"
for key in show size create_slice new file_bug; do
  v="$(jq -r --arg k "$key" '.tracker[$k]' "$k" 2>&1)"
  case "$v" in 'agent: '*) ;; *) echo "  agent tracker: tracker.$key is not an agent: value: $v"; fails=$((fails+1)) ;; esac
  contains "agent tracker: tracker.$key names the tracker" Linear "$v"
done
is "agent tracker: tracker.mcp_server" none "$(jq -r .tracker.mcp_server "$k" 2>&1)"
is "agent tracker: tracker.name" Linear "$(jq -r .tracker.name "$k" 2>&1)"
is "agent tracker: moments are the answers'" "$(jq -S -c .moments "$A")" "$(jq -S -c .tracker.moments "$k" 2>&1)"
for key in set_status release_items; do is "agent tracker: no tracker.$key" false "$(jq --arg k "$key" '.tracker | has($k)' "$k" 2>&1)"; done
[ ! -e "$tmp/k/$c/scripts/tracker.sh" ] || { echo "  agent tracker: scripts/tracker.sh was copied"; fails=$((fails+1)); }
contains "agent tracker: the section names the tracker" Linear "$(marked "$tmp/k/$c/AGENTS.md")"
}
t_github_tracker() {
amk ght committed std '.tracker = "github" | .code_host = "github"'; local c=ght
sc $c --answers "$A" --yes
check "github tracker: adapt mode" 0 "$rc"
ktree $c
yes_ "github tracker: scripts/tracker.sh is the GitHub adapter" cmp -s "$tmp/k/$c/scripts/tracker.sh" "$tpl/trackers/github.sh"
yes_ "github tracker: scripts/code-host.sh is the GitHub adapter" cmp -s "$tmp/k/$c/scripts/code-host.sh" "$tpl/code-hosts/github.sh"
is "github tracker: tracker.name" "GitHub issues" "$(jq -r .tracker.name "$tmp/k/$c/agent-kit.json" 2>&1)"
}

# =============================================================================================================================
# Round 2 of the review: a failed run and its rerun never touch what the owner made.
# =============================================================================================================================
# owner_work P: an edit to a tracked file and a new untracked file, as the owner makes them between two runs
owner_work() { printf 'owner edit\n' >>"$1/src/app.sh"; printf 'owner untracked\n' >"$1/owner-new.txt"; }
# owner_kept LABEL P APPSUM NEWSUM: both files are there, byte for byte as the owner left them
owner_kept() {
  is "$1: the owner's edit to a tracked file is as left" "$3" "$(shasum <"$2/src/app.sh" 2>&1)"
  is "$1: the owner's untracked file is as left" "$4" "$(shasum <"$2/owner-new.txt" 2>&1)"
}
# The install string that always fails, and the one that kills the script (its parent) the first time and fails after that.
INST_FAIL='echo mutation-install >>"$FIXTURE_LOG"; echo "mutation install: no network" >&2; exit 1'
inst_kill() { echo "if [ -f '$1' ]; then echo mutation-install >>\"\$FIXTURE_LOG\"; echo 'mutation install: no network' >&2; exit 1; else touch '$1'; echo partial >mutation-tool.lock; kill -9 \$PPID; fi"; }

# R5: the install fails and the script stops on kit-setup. The owner then works there and reruns, the install failing again.
# A rerun holds a state file and the tree is not as the script left it: it refuses.
t_rollback_rerun_fails() {
INST="$INST_FAIL" amk rrf committed std "$MUT | .mutation_install = \$ENV.INST"; local c=rrf a n
sc $c --answers "$A" --yes
check "R5: the first run fails" 1 "$rc"
is "R5: the stop stays on kit-setup" kit-setup "$(git -C "$P" symbolic-ref --short HEAD 2>&1)"
owner_work "$P"
a="$(shasum <"$P/src/app.sh")"; n="$(shasum <"$P/owner-new.txt")"
snap "$P" "$tmp/b/$c.snap1"
sc $c --answers "$A" --yes
check "R5: the rerun refuses" "$EXIT_USAGE" "$rc"
contains "R5: the message names the uncommitted changes" "uncommitted" "$out"
contains "R5: the message names the owner's tracked file" "src/app.sh" "$out"
contains "R5: the message names the owner's untracked file" "owner-new.txt" "$out"
owner_kept "R5" "$P" "$a" "$n"
snap "$P" "$tmp/b/$c.snap2"
yes_ "R5: the rerun changed nothing (refs, HEAD, status, files)" cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2"
is "R5: the install did not run again" 1 "$(installs $c)"
is "R5: nothing is committed" 0 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
}
# The same, the install passing on the rerun: the owner's work must not go into the kit's commit or be wiped either.
t_rollback_rerun_passes() {
amk rrp committed std "$MUT | .mutation_install = \"sh \\(\$fix)/mutation-install.sh \\(\$tmp)/rrp.marker\""; local c=rrp a n
sc $c --answers "$A" --yes
check "R5: the first run fails" 1 "$rc"
owner_work "$P"
a="$(shasum <"$P/src/app.sh")"; n="$(shasum <"$P/owner-new.txt")"
snap "$P" "$tmp/b/$c.snap1"
sc $c --answers "$A" --yes
check "R5: the rerun refuses although the install would pass" "$EXIT_USAGE" "$rc"
contains "R5: the message names the uncommitted changes" "uncommitted" "$out"
owner_kept "R5 (install passes)" "$P" "$a" "$n"
snap "$P" "$tmp/b/$c.snap2"
yes_ "R5: the rerun changed nothing (refs, HEAD, status, files)" cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2"
is "R5: the install did not run again" 1 "$(installs $c)"
is "R5: nothing is committed" 0 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
# the owner takes the work out again: the same command picks up where it stopped
git -C "$P" checkout -q -- src/app.sh; mv "$P/owner-new.txt" "$tmp/b/$c.owner-new"
sc $c --answers "$A" --yes
check "R5: without the owner's changes the rerun goes through" 0 "$rc"
is "R5: one commit on kit-setup" 1 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
}

# R2: the run is killed during the install (state records the branch, HEAD is on kit-setup, the kit's files are not committed).
# The owner commits on kit-setup, edits a file and adds one; the rerun's install fails. Nothing of theirs may go.
t_rollback_killed_owner_commit() {
local c=rkc inst; inst="$(inst_kill "$tmp/$c.marker")"
INST="$inst" amk $c committed std "$MUT | .mutation_install = \$ENV.INST"; local a n oc
sc $c --answers "$A" --yes
isnt "R2: the first run was killed in the install" 0 "$rc"
is "R2: the state records the branch" kit-setup "$(jq -r '.branch // ""' "$P/private/scaffold-state.json" 2>&1)"
is "R2: HEAD is on kit-setup" kit-setup "$(git -C "$P" symbolic-ref --short HEAD 2>&1)"
printf 'owner work\n' >"$P/src/owner.sh"; git -C "$P" add src/owner.sh; git -C "$P" commit -q -m "owner commit on kit-setup"
oc="$(git -C "$P" rev-parse HEAD)"
owner_work "$P"
a="$(shasum <"$P/src/app.sh")"; n="$(shasum <"$P/owner-new.txt")"
snap "$P" "$tmp/b/$c.snap1"
sc $c --answers "$A" --yes
check "R2: the rerun refuses to roll back" "$EXIT_USAGE" "$rc"
contains "R2: the message names the branch" "kit-setup" "$out"
lacks "R2: the script does not claim it removed the branch" "removed the branch" "$out"
owner_kept "R2" "$P" "$a" "$n"
is "R2: kit-setup still holds the owner's commit" "$oc" "$(git -C "$P" rev-parse kit-setup 2>&1)"
is "R2: HEAD is where the owner left it" "$oc" "$(git -C "$P" rev-parse HEAD 2>&1)"
is "R2: the owner's committed file is there" "owner work" "$(cat "$P/src/owner.sh" 2>&1)"
snap "$P" "$tmp/b/$c.snap2"
yes_ "R2: the rerun changed nothing (refs, HEAD, status, files)" cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2"
}

# R3: the same killed state, but the owner went back to main (the kit's files set aside) and edited a file there.
t_rollback_killed_on_main() {
local c=rkm inst; inst="$(inst_kill "$tmp/$c.marker")"
INST="$inst" amk $c committed std "$MUT | .mutation_install = \$ENV.INST"; local a n
sc $c --answers "$A" --yes
isnt "R3: the first run was killed in the install" 0 "$rc"
git -C "$P" stash -q -u; git -C "$P" checkout -q main
owner_work "$P"
a="$(shasum <"$P/src/app.sh")"; n="$(shasum <"$P/owner-new.txt")"
snap "$P" "$tmp/b/$c.snap1"
sc $c --answers "$A" --yes
check "R3: the rerun stops" "$EXIT_USAGE" "$rc"
[ -n "$out" ] || { echo "  R3: the script stopped without a message"; fails=$((fails+1)); }
lacks "R3: the script does not claim it put the project back" "put the project back" "$out"
owner_kept "R3" "$P" "$a" "$n"
is "R3: HEAD is on main" main "$(git -C "$P" symbolic-ref --short HEAD 2>&1)"
snap "$P" "$tmp/b/$c.snap2"
yes_ "R3: the rerun changed nothing (refs, HEAD, status, files)" cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2"
}

# =============================================================================================================================
# A stop undoes nothing: no restore, no delete, no reset, no checkout. A rerun that finds the files changed refuses, names
# them and leaves the owner's lines as they are.
# =============================================================================================================================
# left_alone LABEL TEXT: the message says the owner's files were left as they were
left_alone() {
  grep -Eqi 'left alone|left as (it|they|you)|untouched|not touched' <<<"$2" || { echo "  $1: the message does not say the owner's files were left alone"; fails=$((fails+1)); }
}
# has_line LABEL FILE LINE: the file still has the owner's line
has_line() { grep -qxF -- "$3" "$2" 2>/dev/null || { echo "  $1: the owner's line '$3' is gone from $2"; fails=$((fails+1)); }; }

# V7b: the run is killed inside the kit-files step (before the step is recorded), so the script has recorded nothing it wrote.
# The owner edits AGENTS.md and .gitignore, which the script had touched; the rerun's install fails. Both lines must survive.
t_rollback_killed_in_kit_files() {
local c=rkf; INST="$INST_FAIL" amk $c committed std "$MUT | .mutation_install = \$ENV.INST"
XE=(PATH="$shim:$PATH" KILLFLAG="$tmp/$c.kill")
sc $c --answers "$A" --yes
XE=()
isnt "V7b: the first run was killed in the kit-files step" 0 "$rc"
no_ "V7b: the state does not record kit-files" jq -e '.steps | index("kit-files") != null' "$P/private/scaffold-state.json"
is "V7b: the state records the branch" kit-setup "$(jq -r '.branch // ""' "$P/private/scaffold-state.json" 2>&1)"
printf 'OWNER LINE\n' >>"$P/AGENTS.md"; printf 'owner-key-note\n' >>"$P/.gitignore"
sc $c --answers "$A" --yes
isnt "V7b: the rerun does not succeed" 0 "$rc"
has_line "V7b" "$P/AGENTS.md" "OWNER LINE"
has_line "V7b" "$P/.gitignore" "owner-key-note"
contains "V7b: the message names AGENTS.md" "AGENTS.md" "$out"
contains "V7b: the message names .gitignore" ".gitignore" "$out"
left_alone "V7b" "$out"
}

# V8: the owner edits a tracked file and adds a file while the install runs, and the install fails. Both survive byte for
# byte and are not listed as the script's; nothing is undone, and a rerun refuses and names them.
t_rollback_owner_edits_during_install() {
local c=roi path; INST="touch '$tmp/$c.started'; sleep 3; echo 'mutation install: no network' >&2; exit 1" amk $c committed std "$MUT | .mutation_install = \$ENV.INST"
( i=0; while [ ! -f "$tmp/$c.started" ] && [ "$i" -lt "$START_WAIT_POLLS" ]; do sleep "$START_POLL_SECONDS"; i=$((i+1)); done
  printf 'EDIT DURING INSTALL\n' >>"$P/src/app.sh"; printf 'note\n' >"$P/notes.txt" ) &
local bg=$!
sc $c --answers "$A" --yes
wait "$bg"
check "V8: the install fails, so does the run" 1 "$rc"
is "V8: src/app.sh is as the owner left it" "$(printf 'echo hello\nEDIT DURING INSTALL\n' | shasum)" "$(shasum <"$P/src/app.sh" 2>&1)"
is "V8: notes.txt is as the owner left it" "$(printf 'note\n' | shasum)" "$(shasum <"$P/notes.txt" 2>&1)"
for path in 'src/app\.sh' 'notes\.txt'; do
  no_ "V8: $path is listed as the script's" grep -qE "^[[:space:]]*([-*][[:space:]]+)?${path}[[:space:]]*\$" <<<"$out"
done
is "V8: HEAD stays on kit-setup" kit-setup "$(git -C "$P" symbolic-ref --short HEAD 2>&1)"
[ -f "$P/agent-kit.json" ] || { echo "  V8: the kit's agent-kit.json is gone"; fails=$((fails+1)); }
no_ "V8: the state file does not record mutation-tool" jq -e '.steps | index("mutation-tool") != null' "$P/private/scaffold-state.json"
snap "$P" "$tmp/b/$c.snap1"
sc $c --answers "$A" --yes
check "V8: the rerun refuses" "$EXIT_USAGE" "$rc"
contains "V8: the rerun names src/app.sh" "src/app.sh" "$out"
contains "V8: the rerun names notes.txt" "notes.txt" "$out"
snap "$P" "$tmp/b/$c.snap2"
yes_ "V8: the rerun changed nothing (refs, HEAD, status, files)" cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2"
}

# V9: killed during the install; the owner adds a file under .worktrees/, which only the kit's new .gitignore line hides.
# The rerun's install fails. The owner's file must survive.
t_rollback_ignored_owner_file() {
local c=rig inst
# the install leaves no partial file, so the tree is as the script recorded it and the rerun goes on to the install
inst="if [ -f '$tmp/$c.marker' ]; then echo 'mutation install: no network' >&2; exit 1; else touch '$tmp/$c.marker'; kill -9 \$PPID; fi"
INST="$inst" amk $c committed std "$MUT | .mutation_install = \$ENV.INST"
sc $c --answers "$A" --yes
isnt "V9: the first run was killed in the install" 0 "$rc"
yes_ "V9: the state records kit-files" jq -e '.steps | index("kit-files") != null' "$P/private/scaffold-state.json"
mkdir -p "$P/.worktrees/plan"; printf 'owner plan\n' >"$P/.worktrees/plan/notes.md"
sc $c --answers "$A" --yes
isnt "V9: the rerun does not succeed (the install fails)" 0 "$rc"
is "V9: .worktrees/plan/notes.md is as the owner left it" "$(printf 'owner plan\n' | shasum)" "$(shasum <"$P/.worktrees/plan/notes.md" 2>&1)"
}

# V3: a submodule with ignore=all hides the owner's edits inside it from git status, and submodule.recurse makes a reset reach
# into it. The install fails; the owner's edit and new file inside sub/ stay.
t_rollback_submodule() {
local c=rsm sub; INST="$INST_FAIL" amk $c committed std "$MUT | .mutation_install = \$ENV.INST"
sub="$tmp/ws/$c/sublib"; mkdir -p "$sub"; git -C "$sub" init -q -b main; printf 's\n' >"$sub/s.txt"; git -C "$sub" add -A; git -C "$sub" commit -q -m s
git -C "$P" -c protocol.file.allow=always submodule add -q "$sub" sub >/dev/null 2>&1
git -C "$P" config -f .gitmodules submodule.sub.ignore all
git -C "$P" add -A; git -C "$P" commit -q -m "add a submodule"
git -C "$P" config submodule.recurse true
printf 'OWNER-SUB-WIP\n' >>"$P/sub/s.txt"; printf 'newsub\n' >"$P/sub/n.txt"
yes_ "V3: the fixture has the submodule" test -f "$P/sub/s.txt"
sc $c --answers "$A" --yes
isnt "V3: the install fails, so does the run" 0 "$rc"
is "V3: the owner's edit inside sub/ is as left" "$(printf 's\nOWNER-SUB-WIP\n' | shasum)" "$(shasum <"$P/sub/s.txt" 2>&1)"
is "V3: the owner's new file inside sub/ is as left" "$(printf 'newsub\n' | shasum)" "$(shasum <"$P/sub/n.txt" 2>&1)"
}

# V5b: killed right after the script's own git commit. The branch kit-setup is exactly one commit above its base, with the
# script's commit. A rerun accepts that and finishes like an uninterrupted run; it does not call those commits foreign.
t_resume_after_own_commit() {
local c=rac main0; amk $c committed
main0="$(git -C "$P" rev-parse main)"
XE=(PATH="$shim:$PATH" GITFLAG="$tmp/$c.git")
sc $c --answers "$A" --yes
XE=()
isnt "V5b: the first run was killed right after its commit" 0 "$rc"
is "V5b: the commit was made" 1 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
no_ "V5b: the state does not record commit" jq -e '.steps | index("commit") != null' "$P/private/scaffold-state.json"
sc $c --answers "$A" --yes
check "V5b: the rerun finishes" 0 "$rc"
lacks "V5b: the rerun does not call the commit foreign" "did not make" "$out"
is "V5b: still one commit on kit-setup" 1 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
is "V5b: kit-setup is cut from where main is" "$main0" "$(git -C "$P" rev-parse kit-setup~1 2>&1)"
is "V5b: main is where it was" "$main0" "$(git -C "$P" rev-parse main 2>&1)"
yes_ "V5b: agent-kit.json is on kit-setup" git -C "$P" cat-file -e kit-setup:agent-kit.json
is "V5b: HEAD is on the original branch" main "$(git -C "$P" symbolic-ref --short HEAD 2>&1)"
is "V5b: git status --porcelain is empty" "" "$(git -C "$P" status --porcelain 2>&1)"
yes_ "V5b: the state records commit" jq -e '.steps | index("commit") != null' "$P/private/scaffold-state.json"
}

# Note 3: the private layout writes private/scripts/ for scripts/ anywhere a kit command names it, after an optional interpreter
# word. owner: and agent: values are prose for people and the agent; they stay as written.
t_private_moment_paths() {
amk pmp private std '.moments = {
  "planning-started": "sh scripts/tracker.sh move <N> planning", "spec-approved": null,
  "build-started": "scripts/tracker.sh move <N> in-progress",
  "build-finished": "bash scripts/tracker.sh move <N> review", "landed": "owner: run scripts/tracker.sh move <N> by hand",
  "release-checked": "agent: run scripts/tracker.sh move <N> ready", "released": "bash scripts/tracker.sh move <N> done --close",
  "sent-back": null}'; local c=pmp k
sc $c --answers "$A" --yes
check "note 3: private layout, interpreter words before the path" 0 "$rc"
k="$P/private/agent-kit.json"
is "note 3: bash scripts/ is rewritten" "bash private/scripts/tracker.sh move <N> review" "$(jq -r '.tracker.moments["build-finished"]' "$k" 2>&1)"
is "note 3: sh scripts/ is rewritten" "sh private/scripts/tracker.sh move <N> planning" "$(jq -r '.tracker.moments["planning-started"]' "$k" 2>&1)"
is "note 3: a flag after the path stays" "bash private/scripts/tracker.sh move <N> done --close" "$(jq -r '.tracker.moments.released' "$k" 2>&1)"
is "note 3: a bare scripts/ path is rewritten" "private/scripts/tracker.sh move <N> in-progress" "$(jq -r '.tracker.moments["build-started"]' "$k" 2>&1)"
is "note 3: an owner: value is left as it is" "owner: run scripts/tracker.sh move <N> by hand" "$(jq -r '.tracker.moments.landed' "$k" 2>&1)"
is "note 3: an agent: value is left as it is" "agent: run scripts/tracker.sh move <N> ready" "$(jq -r '.tracker.moments["release-checked"]' "$k" 2>&1)"
yes_ "note 3: the script the rewritten commands name exists" test -x "$P/private/scripts/tracker.sh"
}

# =============================================================================================================================
# The plan, and its order
# =============================================================================================================================
t_plan() {
amk pln committed std "$MUT"; local c=pln
snap "$P" "$tmp/b/$c.snap1"; ls -A "$tmp/ws/$c" >"$tmp/b/$c.parent"
sc $c --answers "$A"
check "plan: no action flag" 0 "$rc"
plan="$out"
snap "$P" "$tmp/b/$c.snap2"
yes_ "plan: nothing was changed" cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2"
[ ! -e "$P/private" ] || { echo "  plan: a private/ folder was made"; fails=$((fails+1)); }
is "plan: the parent folder is as it was" "$(cat "$tmp/b/$c.parent")" "$(ls -A "$tmp/ws/$c")"
is "plan: the install did not run" 0 "$(installs $c)"
for w in kit-setup agent-kit.json scripts/ "Task tracking" mutation-install.sh; do contains "plan: names $w" "$w" "$plan"; done
n_mut="$(grep -nF 'mutation-install.sh' <<<"$plan" | head -1 | cut -d: -f1)"
n_commit="$(grep -n 'commit' <<<"$plan" | grep 'kit-setup' | tail -1 | cut -d: -f1)"
{ [ -n "$n_mut" ] && [ -n "$n_commit" ]; } || { echo "  plan: no line for the mutation install ($n_mut) or no line with both 'commit' and 'kit-setup' ($n_commit)"; fails=$((fails+1)); }
plan_order="$(printf '%s mutation-tool\n%s commit\n' "${n_mut:-0}" "${n_commit:-0}" | sort -n | awk '{print $2}' | tr '\n' ' ')"
sc $c --answers "$A" --yes
check "plan: the run" 0 "$rc"
run_order="$(jq -r '.steps[] | select(. == "mutation-tool" or . == "commit")' "$P/private/scaffold-state.json" 2>&1 | tr '\n' ' ')"
is "plan: the plan lists the steps in the order they ran" "$run_order" "$plan_order"
}
t_plan_private() {
amk plp private; local c=plp
snap "$P" "$tmp/b/$c.snap1"
sc $c --answers "$A"
check "plan, private layout: no action flag" 0 "$rc"
snap "$P" "$tmp/b/$c.snap2"
yes_ "plan, private layout: nothing was changed" cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2"
[ ! -e "$P/private" ] || { echo "  plan, private layout: a private/ folder was made"; fails=$((fails+1)); }
contains "plan, private layout: names private/" "private/" "$out"
contains "plan, private layout: names CLAUDE.local.md" "CLAUDE.local.md" "$out"
}

# =============================================================================================================================
# The hand-over
# =============================================================================================================================
t_handover() {
amk hov committed std ".smoke = \"$tpl_smoke\""; local c=hov
sc $c --answers "$A" --yes
check "hand-over: a key still at the template's placeholder" 0 "$rc"
line="$(grep -i 'not set' <<<"$out")"
grep -qw smoke <<<"$line" || { echo "  hand-over: no line with 'not set' and smoke: $line"; fails=$((fails+1)); }
! grep -qw smoke_prod <<<"$line" || { echo "  hand-over: smoke_prod, which is set, is listed as not set"; fails=$((fails+1)); }
! grep -qw e2e <<<"$line" || { echo "  hand-over: e2e, which is set, is listed as not set"; fails=$((fails+1)); }
amk hv2 committed; c=hv2
sc $c --answers "$A" --yes
check "hand-over: every key set" 0 "$rc"
lacks "hand-over: nothing is listed as not set" "not set" "$out"
}
t_doctor_lines() {
amk dlf committed; local c=dlf
XE=(STUB_DOCTOR_FAIL=1); sc $c --answers "$A" --yes; XE=()
contains "doctor: a line that is not ok is shown" "FAIL stub: a made-up failure line" "$out"
}

# --- run the cases side by side, a few at a time (lib/cases.sh): each has its own folders and logs; a failure line starts with two spaces
cases="$(case_names t_)" || exit 1
for f in $cases; do case_start "$tmp/res" "$f" "$f"; done
cases_finish "$tmp/res"

[ "$fails" -eq 0 ] || exit 1
exit 0
