#!/usr/bin/env bash
# The landing tools compare the reviewed commit themselves (catch-up, auto-land --now, code-host merge), and open-request and
# code-host open record it. No guard hook runs here: this is the tool alone. Throwaway repositories under mktemp, made-up
# sessions, a stub `ps` that puts Claude Code or Codex above the tool, and a made-up code host. Commit dates and message
# times are set here; `reviewed set` records at the time of the run, which is after every "old" date used.
#
# Brief, as read here:
#  - In an agent's session a landing needs the reviewed commit; the branch that moved since is refused and both commits are
#    named; with no record the refusal says the command that makes one, and the same word then lands.
#  - A commit made after the owner's word and recorded afterwards is refused until the owner types "merge" again.
#  - The update itself compares: a commit that arrives while catch-up runs never reaches the target.
#  - In the owner's own terminal nothing is asked.
source "$(dirname "$0")/../lib/lib.sh"
source "$src/kit/hooks/reviewed-fixture.sh"
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export T3CODE_HOME="$HOME/.t3" CODEX_HOME="$HOME/.codex" GROK_HOME="$HOME/.grok" CLAUDE_CONFIG_DIR="$tmp/cfg"
export AGENT_KIT_CHECK_LOG="$tmp/state/checks.jsonl" AGENT_KIT_CHECK_LOCK_DIR="$tmp/check-lock"
export AGENT_KIT_OUTCOME_LOG="$tmp/outcomes.jsonl" AGENT_KIT_MERGE_WORD_LOG="$tmp/mw.jsonl"
export AGENT_KIT_AUTO_LAND_PROJECTS="$tmp/projects.txt" AGENT_KIT_AUTO_LAND_LOG="$tmp/auto-land.jsonl" AGENT_KIT_AUTO_LAND_LOCK_DIR="$tmp/al-lock"
unset AGENT_KIT_PROJECT AGENT_KIT_CATCH_UP AGENT_KIT_MERGE_WORD
readonly R="$src/kit/bin/gates/reviewed" CU="$src/kit/bin/landing/catch-up" AL="$src/kit/bin/landing/auto-land"
readonly CH="$src/kit/bin/host/code-host" OPEN_REQUEST="$src/kit/bin/host/open-request"
readonly DEV=develop BR=feat/7-x ITEM=7 REQ=31 SHORT=7 DONE=0 QUIET_MIN=60
readonly SID=01a2b43a-70d5-7442-af77-fa0eaa556379
# Commits are made before the old word; a late commit is made between the old word and the new one.
readonly BEFORE=2026-01-01T00:00:00Z LATE=2026-03-01T00:00:00Z
readonly OLD_WORD=2026-02-01T00:00:00.000Z NEW_WORD=2099-01-01T00:00:00.000Z
readonly OLD_EPOCH=1769904000 NEW_EPOCH=4070908800
readonly LINK="https://example.invalid/o/r/pull/$REQ"
bad() { echo "  $*"; fails=$((fails + 1)); }
eq() { [ "$2" = "$3" ] || bad "$1: expected '$2', got '$3'"; }
short() { printf '%s' "${1:0:SHORT}"; }
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
commit_at() {   # commit_at DIR DATE NAME: a commit that adds file NAME
  echo "$3" >"$1/$3"; git -C "$1" add -A; GIT_AUTHOR_DATE="$2" GIT_COMMITTER_DATE="$2" git -C "$1" commit -q -m "feat: $3"
}

# --- the suites' own `ps` shows no agent above, whichever tool runs the suite ---------------------------------------------
cat >"$tmp/made-ps" <<'S'
#!/usr/bin/env bash
printf '%s\n' '10 11 ttys001 codex exec x' '11 12 ttys001 node /opt/bin/grok' '12 13 ttys001 agy --x' '13 14 ?? /x/antigravity' \
  '14 15 ?? gemini' '15 16 ?? /x/claude/versions/2.1' '16 1 ttys001 -zsh'
S
chmod +x "$tmp/made-ps"
readonly MADE_PROCESSES=7
sed "s|^readonly REAL_PS=.*|readonly REAL_PS=$tmp/made-ps|" "$src/tests/lib/terminal-bin/ps" >"$tmp/hidden-ps"
shown_ps="$(bash "$tmp/hidden-ps" -axo pid=,ppid=,tty=,args=)"
eq "the suites' ps keeps every process" "$MADE_PROCESSES" "$(grep -c . <<<"$shown_ps")"
for n in codex grok agy antigravity gemini claude; do lacks "the suites' ps hides $n" "$n" "$shown_ps"; done

# --- the sessions ------------------------------------------------------------------------------------------------------
mkdir -p "$tmp/agent-bin"
cat >"$tmp/agent-bin/ps" <<'S'
#!/usr/bin/env bash
case "$1 $2" in
  "eww "*) echo "$AGENT_NAME HOME=$HOME T3CODE_HOME=$T3CODE_HOME CODEX_HOME=$CODEX_HOME GROK_HOME=$GROK_HOME CODEX_THREAD_ID=${CODEX_THREAD_ID:-} PATH=/x" ;;
  "-axo pid=,ppid=,tty=,args=")
    /bin/ps -axo pid=,ppid= | awk -v me="$PPID" '{p[$1] = $2} END {while (me in p && me > 1) {print me, (p[me] > 1 ? p[me] : 900001), "??", "bash"; me = p[me]}}'
    echo "900001 900002 ttys001 $AGENT_NAME"; echo "900002 1 ttys001 -zsh" ;;
  *) exec /bin/ps "$@" ;;
esac
S
chmod +x "$tmp/agent-bin/ps"
who=""   # "" the owner's own terminal, claude or codex
# claude_says TIME TEXT: the session's transcript holds this one typed message.
claude_says() {
  mkdir -p "$CLAUDE_CONFIG_DIR/projects/p"
  jq -nc --arg at "$1" --arg t "$2" '{type: "user", entrypoint: "cli", timestamp: $at, origin: {kind: "human"}, message: {role: "user", content: $t}}' >"$CLAUDE_CONFIG_DIR/projects/p/$SID.jsonl"
}
# codex_says TIME EPOCH TEXT: a Codex terminal session with this one typed message.
codex_says() {
  local file="$CODEX_HOME/sessions/2026/02/01/rollout-x-$SID.jsonl"
  mkdir -p "${file%/*}"
  jq -nc '{type: "session_meta", payload: {originator: "codex-tui", source: "cli", thread_source: "user"}}' >"$file"
  jq -nc --arg at "$1" --arg x "$3" '{timestamp: $at, type: "response_item", payload: {type: "message", role: "user", content: [{type: "input_text", text: $x}], internal_chat_message_metadata_passthrough: {content_item_kinds: ["user.text"]}}}' >>"$file"
  jq -nc --arg i "$SID" --argjson ts "$2" --arg x "$3" '{session_id: $i, ts: $ts, text: $x}' >"$CODEX_HOME/history.jsonl"
}
# in_session DIR COMMAND...: runs COMMAND in DIR as the session `who`; sets out and rc.
in_session() {
  local dir="$1"; shift
  case "$who" in
    claude) out="$(cd "$dir" && PATH="$tmp/agent-bin:$PATH" AGENT_NAME=claude CLAUDECODE=1 CLAUDE_CODE_SESSION_ID="$SID" "$@" 2>&1)"; rc=$? ;;
    codex) out="$(cd "$dir" && PATH="$tmp/agent-bin:$PATH" AGENT_NAME=codex CODEX_THREAD_ID="$SID" "$@" 2>&1)"; rc=$? ;;
    *) out="$(cd "$dir" && "$@" 2>&1)"; rc=$? ;;
  esac
}
record() { (cd "$w" && "$R" set >/dev/null 2>&1) || bad "reviewed set failed in $w"; }

# --- catch-up ----------------------------------------------------------------------------------------------------------
repo=""; w=""
# mk NAME: develop, and BR one commit ahead in its own worktree.
mk() {
  repo="$tmp/$1"; w="$tmp/$1-wt"
  git init -q -b "$DEV" "$repo"; commit_at "$repo" "$BEFORE" a
  git -C "$repo" worktree add -q -b "$BR" "$w"
  commit_at "$w" "$BEFORE" work
  DEV_TIP="$(git -C "$repo" rev-parse "$DEV")"; HEAD1="$(git -C "$w" rev-parse HEAD)"
  printf 'feat: item %s (#%s)\n\nSomething was done.\n\nRefs: #%s\n' "$ITEM" "$ITEM" "$ITEM" >"$tmp/msg"
}
cu() { in_session "$w" "$CU" "$DEV" "$@"; }
tip() { git -C "$repo" rev-parse "$DEV"; }
holds() { git -C "$repo" merge-base --is-ancestor "$1" "$DEV" 2>/dev/null; }
unmoved() { eq "$1: $DEV did not move" "$DEV_TIP" "$(tip)"; }
refused() { [ "$rc" != "$DONE" ] || bad "$1: it landed: $out"; unmoved "$1"; }
landed_at() { eq "$1: exit" "$DONE" "$rc"; eq "$1: $DEV is the reviewed commit" "$2" "$(tip)"; }
MODES=(ff squash project)
# mode_args MODE: the landing options of one mode, in ARGS
mode_args() {
  unset AGENT_KIT_PROJECT
  case "$1" in
    ff) ARGS=(--land ff --no-check) ;;
    squash) ARGS=(--land squash --item "$ITEM" --message-file "$tmp/msg" --no-check) ;;
    *) printf 'touch "%s"; git update-ref refs/heads/%s HEAD\n' "$tmp/land-ran" "$DEV" >"$tmp/land.sh"
      jq -nc --arg l "bash $tmp/land.sh" '{land: $l}' >"$tmp/land-project.json"; export AGENT_KIT_PROJECT="$tmp/land-project.json"
      rm -f "$tmp/land-ran"; ARGS=(--land project --no-check) ;;
  esac
}
for m in "${MODES[@]}"; do
  # the owner's own terminal: as before, with no record
  who=""; mk "term-$m"; mode_args "$m"; cu "${ARGS[@]}"
  eq "terminal $m: exit" "$DONE" "$rc"; [ "$(tip)" != "$DEV_TIP" ] || bad "terminal $m: nothing landed: $out"
  # no record, then the record, under the same word
  who=claude; claude_says "$OLD_WORD" merge; mk "norec-$m"; mode_args "$m"; cu "${ARGS[@]}"
  refused "claude $m, no record"
  contains "claude $m, no record: says the command" "reviewed set" "$out"
  [ ! -e "$tmp/land-ran" ] || bad "claude $m, no record: the land command ran"
  record; cu "${ARGS[@]}"
  eq "claude $m, recorded: exit" "$DONE" "$rc"
  eq "claude $m, recorded: $DEV holds the reviewed tree" "$(git -C "$repo" rev-parse "$HEAD1^{tree}")" "$(git -C "$repo" rev-parse "$DEV^{tree}")"
  rv_gone="$repo/.git/agent-kit/reviewed/$BR.jsonl"; [ ! -e "$rv_gone" ] || bad "claude $m: the record stays after the landing"
  # the branch moved after the review
  mk "moved-$m"; mode_args "$m"; record; commit_at "$w" "$BEFORE" extra; NEW="$(git -C "$w" rev-parse HEAD)"; rm -f "$tmp/land-ran"
  claude_says "$NEW_WORD" merge; cu "${ARGS[@]}"
  refused "claude $m, moved"
  contains "claude $m, moved: names the reviewed commit" "$(short "$HEAD1")" "$out"
  contains "claude $m, moved: names the commit the branch holds" "$(short "$NEW")" "$out"
  [ ! -e "$tmp/land-ran" ] || bad "claude $m, moved: the land command ran"
done
unset AGENT_KIT_PROJECT

# A commit made after the word and then recorded waits for a new word.
who=claude; mk after; claude_says "$OLD_WORD" merge; record; commit_at "$w" "$LATE" extra; NEW="$(git -C "$w" rev-parse HEAD)"; record
cu --land ff --no-check; refused "a commit after the word, recorded"
contains "a commit after the word: names it" "$(short "$NEW")" "$out"
claude_says "$NEW_WORD" merge; cu --land ff --no-check; landed_at "after a new merge" "$NEW"
# The same in a Codex terminal, whose record gives the time.
who=codex; mk codex; codex_says "$OLD_WORD" "$OLD_EPOCH" merge
cu --land ff --no-check; refused "codex, no record"; contains "codex, no record: says the command" "reviewed set" "$out"
record; commit_at "$w" "$LATE" extra; NEW="$(git -C "$w" rev-parse HEAD)"; record
cu --land ff --no-check; refused "codex, a commit after the word, recorded"
codex_says "$NEW_WORD" "$NEW_EPOCH" merge; cu --land ff --no-check; landed_at "codex, after a new merge" "$NEW"
# No transcript to be found: the time is unknown and the last record counts.
who=claude; rm -rf "$CLAUDE_CONFIG_DIR/projects"; mk notime; record; commit_at "$w" "$LATE" extra; record; NEW="$(git -C "$w" rev-parse HEAD)"
cu --land ff --no-check; landed_at "no transcript: the last record" "$NEW"

# A clean merge of the target keeps the review: the usual catch-up after develop moved.
claude_says "$NEW_WORD" merge; mk caught; record; commit_at "$repo" "$BEFORE" other
cu --land ff --no-check
eq "develop moved, clean merge: exit" "$DONE" "$rc"; holds "$HEAD1" || bad "develop moved, clean merge: nothing landed: $out"
# --no-land is not asked.
mk noland; cu --no-land --no-check; eq "--no-land with no record: exit" "$DONE" "$rc"

# A commit that arrives while catch-up runs never reaches the target. Each writes its sha to $tmp/late.
late_not_landed() {   # late_not_landed LABEL
  [ -s "$tmp/late" ] || { bad "$1: the late commit was never made: $out"; return; }
  ! holds "$(cat "$tmp/late")" || bad "$1: the unreviewed commit is in $DEV"
}
mk race-check; record; rm -f "$tmp/late"
cu --land ff --check "echo x >late-file && git add late-file && git commit -q -m late && git rev-parse HEAD >'$tmp/late'"
late_not_landed "a commit by the check command"
mk race-shim; record; rm -f "$tmp/late"; mkdir -p "$tmp/shim"
cat >"$tmp/shim/git" <<S
#!/usr/bin/env bash
if [[ " \$* " == *" update-ref refs/heads/$DEV "* ]] && [ ! -e "$tmp/late" ]; then
  new="\$("$(command -v git)" -C "$w" commit-tree "HEAD^{tree}" -p HEAD -m late)" && "$(command -v git)" -C "$w" reset -q --soft "\$new" && echo "\$new" >"$tmp/late"
fi
exec "$(command -v git)" "\$@"
S
chmod +x "$tmp/shim/git"
PATH="$tmp/shim:$PATH" cu --land ff --no-check
late_not_landed "a commit just before the branch moves"
eq "a commit just before the branch moves: $DEV is the checked head" "$HEAD1" "$(tip)"
mk race-hook; record; rm -f "$tmp/late"
cat >"$repo/.git/hooks/commit-msg" <<S
#!/usr/bin/env bash
[ -e "$tmp/late" ] && exit 0
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE
cd "$w" || exit 0
echo x >late-file; git add late-file
new="\$(git commit-tree "\$(git write-tree)" -p HEAD -m late)" && git reset -q --soft "\$new" && echo "\$new" >"$tmp/late"
S
chmod +x "$repo/.git/hooks/commit-msg"
cu --land squash --item "$ITEM" --message-file "$tmp/msg" --no-check
[ ! -e "$tmp/late" ] || ! git -C "$repo" cat-file -e "$DEV:late-file" 2>/dev/null || bad "a commit by the commit-msg hook: its file is in $DEV"
# The project's land command takes more than the checked head: catch-up says what landed and fails.
mk race-project; record; rm -f "$tmp/late"
printf 'echo x >late-file && git add late-file && git commit -q -m late && git rev-parse HEAD >"%s" && git update-ref refs/heads/%s HEAD\n' "$tmp/late" "$DEV" >"$tmp/land-late.sh"
jq -nc --arg l "bash $tmp/land-late.sh" '{land: $l}' >"$tmp/late-project.json"
AGENT_KIT_PROJECT="$tmp/late-project.json" cu --land project --no-check
[ "$rc" != "$DONE" ] || bad "the land command landed more than the checked head and catch-up exits 0: $out"
[ ! -s "$tmp/late" ] || contains "the land command landed more: says what" "$(short "$(cat "$tmp/late")")" "$out"

# A head that differs from the target is checked even when its tree is the target's.
who=claude; claude_says "$NEW_WORD" merge
for m in ff project; do
  for how in empty reverted; do
    mk "same-$how-$m"; mode_args "$m"; record
    if [ "$how" = empty ]; then git -C "$w" reset -q --hard "$DEV_TIP"; record; git -C "$w" commit -q --allow-empty -m late
    else git -C "$w" reset -q --hard "$DEV_TIP"; record; commit_at "$w" "$BEFORE" x; git -C "$w" revert --no-edit HEAD >/dev/null; fi
    cu "${ARGS[@]}"; refused "$m, $how commits that were not shown"
    [ ! -e "$tmp/land-ran" ] || bad "$m, $how commits that were not shown: the land command ran"
  done
done
unset AGENT_KIT_PROJECT
# Where nothing moves, nothing is asked: the head is the target, or a squash of the same tree.
mk at-target; git -C "$w" reset -q --hard "$DEV_TIP"; cu --land ff --no-check
eq "the head is the target, no record: exit" "$DONE" "$rc"; unmoved "the head is the target"
mk squash-same; git -C "$w" reset -q --hard "$DEV_TIP"; git -C "$w" commit -q --allow-empty -m nothing
printf 'feat: item %s (#%s)\n\nSomething was done.\n\nRefs: #%s\n' "$ITEM" "$ITEM" "$ITEM" >"$tmp/msg"
cu --land squash --item "$ITEM" --message-file "$tmp/msg" --no-check
eq "squash of the same tree, no record: exit" "$DONE" "$rc"; unmoved "squash of the same tree"
contains "squash of the same tree: says so" "nothing to land" "$out"

calls() { local n; n="$(grep -c '^merge ' "$1" 2>/dev/null)"; printf '%s\n' "${n:-0}"; }   # calls FILE: the merge calls a host got
# --- code-host merge, a request outside the workflow -------------------------------------------------------------------
cat >"$tmp/host.sh" <<'S'
#!/usr/bin/env bash
dir="$(git rev-parse --path-format=absolute --git-common-dir)/host"
case "$1" in
  snapshot) cat "$dir/snap.json" ;;
  find) cat "$dir/found" 2>/dev/null; true ;;
  open) cat >/dev/null; cat "$dir/link" ;;
  merge) echo "merge ${2:-}" >>"$dir/merges" ;;
  *) exit 3 ;;
esac
S
host_repo() {   # host_repo NAME
  mk "$1"; mkdir -p "$repo/.git/host"
  jq -nc --arg d "bash $tmp/host.sh" '{code_host: {driver: $d}}' >"$tmp/$1.json"; export AGENT_KIT_PROJECT="$tmp/$1.json"
  echo "$LINK" >"$repo/.git/host/link"
}
snap() { jq -nc --arg h "$1" --arg b "$BR" '{branch: $b, head: $h, base: "develop"}' >"$repo/.git/host/snap.json"; }
merges() { calls "$repo/.git/host/merges"; }
ch_merge() { in_session "$w" "$CH" merge "$REQ" --method squash --outside-workflow --expected-head "$1"; }
who=claude; claude_says "$NEW_WORD" merge; host_repo ch; snap "$HEAD1"
ch_merge "$HEAD1"
[ "$rc" != "$DONE" ] || bad "code-host, no record: it merged"; eq "code-host, no record: no merge call" 0 "$(merges)"
contains "code-host, no record: says the command" "reviewed set" "$out"
rv_record "$repo" "$BR" "$HEAD1" "$ITEM" "$LINK"; ch_merge "$HEAD1"
eq "code-host, recorded: exit" "$DONE" "$rc"; eq "code-host, recorded: one merge call" 1 "$(merges)"
commit_at "$w" "$BEFORE" extra; NEW="$(git -C "$w" rev-parse HEAD)"; snap "$NEW"; rv_record "$repo" "$BR" "$HEAD1" "$ITEM" "$LINK"; : >"$repo/.git/host/merges"
ch_merge "$NEW"
[ "$rc" != "$DONE" ] || bad "code-host, moved: it merged"; eq "code-host, moved: no merge call" 0 "$(merges)"
contains "code-host, moved: the reviewed commit" "$(short "$HEAD1")" "$out"; contains "code-host, moved: the commit that would land" "$(short "$NEW")" "$out"
ch_merge "$HEAD1"   # the caller still pins the old head, the request holds the new one
contains "code-host, the head changed: keeps its words" "the reviewed head changed" "$out"
for part in "$(short "$HEAD1")" "$(short "$NEW")" 'reviewed set' '"merge"'; do contains "code-host, the head changed: says $part" "$part" "$out"; done
who=""; : >"$repo/.git/host/merges"; ch_merge "$NEW"; eq "code-host in the owner's terminal: exit" "$DONE" "$rc"
unset AGENT_KIT_PROJECT

# --- code-host open and open-request record the head they hand over -----------------------------------------------------
recorded() {   # recorded LABEL HEAD: the branch's record names the request and HEAD
  local f="$repo/.git/agent-kit/reviewed/$BR.jsonl"
  [ -f "$f" ] || { bad "$1: nothing recorded: $out"; return; }
  eq "$1: the head" "$2" "$(tail -n 1 "$f" | jq -r .head)"
  eq "$1: the link" "$LINK" "$(tail -n 1 "$f" | jq -r .cr)"
}
host_repo open; in_session "$w" bash -c "printf 'T\n\nD\n' | '$CH' open develop"
recorded "code-host open" "$HEAD1"
echo "$LINK" >"$repo/.git/host/found"; commit_at "$w" "$BEFORE" extra
in_session "$w" bash -c "printf 'T\n\nD\n' | '$CH' open develop"
recorded "code-host open again, this clone's own request" "$(git -C "$w" rev-parse HEAD)"
host_repo request
jq -nc --arg d "bash $tmp/host.sh" --arg o "cat >/dev/null; echo $LINK; echo 'text: written'" '{code_host: {driver: $d, open_item: $o}, environments: {dev: {branch: "develop"}}}' >"$AGENT_KIT_PROJECT"
in_session "$w" bash -c "printf 'feat: add work\n\nSomething was done.\n' | '$OPEN_REQUEST' --no-check"
recorded "open-request" "$HEAD1"
unset AGENT_KIT_PROJECT

# --- auto-land --now ---------------------------------------------------------------------------------------------------
cat >"$tmp/al-host.sh" <<'S'
#!/usr/bin/env bash
fix="$(git rev-parse --path-format=absolute --git-common-dir)/fix"
case "$1" in
  info) cat "$fix/info.json" ;;
  list) cat "$fix/list" ;;
  snapshot) cat "$fix/snap.json" ;;
  merge)
    echo "merge ${2:-}" >>"$fix/merges"; o="$(git remote get-url origin)"; head="$(jq -r .head "$fix/snap.json")"
    new="$(git --git-dir="$o" commit-tree "$head^{tree}" -p refs/heads/develop -m "feat: add thing (#7)" -m "Something was done." -m "Refs: #7")"; git --git-dir="$o" update-ref refs/heads/develop "$new"
    jq --arg c "$new" '.state = "merged" | .merge_commit = $c' "$fix/snap.json" >"$fix/snap.t" && mv "$fix/snap.t" "$fix/snap.json"
    echo "merged $new" ;;
  *) exit 3 ;;
esac
S
# al_project NAME: a project with a bare origin and a green request $LINK of BR that this clone's agents opened.
al_project() {
  repo="$tmp/$1"; w="$tmp/$1-wt"; local o="$tmp/$1-origin.git" fix="$tmp/$1/.git/fix"
  git init -q --bare -b main "$o"; git init -q -b main "$repo"; mkdir -p "$fix"
  git -C "$repo" remote add origin "$o"; commit_at "$repo" "$BEFORE" a; git -C "$repo" checkout -q -b "$DEV"
  jq -nc --arg d "bash $tmp/al-host.sh" --argjson quiet "$QUIET_MIN" '{environments: {dev: {branch: "develop"}, prod: {branch: "main"}}, auto_merge: {after_minutes: $quiet}, check: "true", code_host: {driver: $d}, tracker: {writes: "auto", moments: {"planning-started": null, "spec-approved": null, "build-started": null, "build-finished": null, landed: "true", "release-checked": null, released: null, "sent-back": null}}}' >"$repo/agent-kit.json"
  git -C "$repo" add agent-kit.json; git -C "$repo" commit -q -m "chore: adapter"; git -C "$repo" push -q origin main "$DEV"
  git -C "$repo" worktree add -q -b "$BR" "$w" "$DEV"; commit_at "$w" "$BEFORE" work; git -C "$w" push -q origin "$BR"
  HEAD1="$(git -C "$w" rev-parse HEAD)"
  echo '{"driver":"fake","change_requests":true,"viewer":"v","default_branch":"develop","merge_methods":["merge","squash"],"closes":null}' >"$fix/info.json"
  echo "$LINK" >"$fix/list"
  jq -nc --arg url "$LINK" --arg head "$HEAD1" --arg br "$BR" --arg at "$BEFORE" --arg title "feat: add thing (#$ITEM)" '
    {url: $url, state: "open", draft: false, title: $title, body: "## Why\n\nMissing.\n\n## What changes\n\nAdds it.", base: "develop", branch: $br, head: $head,
     head_date: $at, labels: [], created: $at, merge: "clean", decision: "none", queued: false, merge_commit: null, viewer: "v",
     checks: [{id: "1", name: "ci", required: true, url: "u", started: $at, bucket: "pass"}], talk: [], head_marks: [], unresolved: []}' >"$fix/snap.json"
  (cd "$repo" && "$src/kit/bin/host/cr-record" add --branch "$BR" --origin other --item "$ITEM" --cr "$LINK" --config-dir "$CLAUDE_CONFIG_DIR" >/dev/null)
  printf '%s\n' "$repo" >"$AGENT_KIT_AUTO_LAND_PROJECTS"
}
al_now() { in_session "$repo" "$AL" --now "$LINK"; }
al_merges() { calls "$repo/.git/fix/merges"; }
who=claude; claude_says "$NEW_WORD" merge; al_project al
al_now; eq "auto-land --now, no record: no merge call" 0 "$(al_merges)"; contains "auto-land --now, no record: says the command" "reviewed set" "$out"
rv_record "$repo" "$BR" "$HEAD1" "$ITEM" "$LINK"; al_now
eq "auto-land --now, recorded: exit" "$DONE" "$rc"; eq "auto-land --now, recorded: one merge call" 1 "$(al_merges)"
al_project al-moved; rv_record "$repo" "$BR" "$HEAD1" "$ITEM" "$LINK"
commit_at "$w" "$BEFORE" extra; NEW="$(git -C "$w" rev-parse HEAD)"; git -C "$w" push -q origin "$BR"
jq --arg h "$NEW" '.head = $h' "$repo/.git/fix/snap.json" >"$tmp/snap.t"; mv "$tmp/snap.t" "$repo/.git/fix/snap.json"
al_now; eq "auto-land --now, moved: no merge call" 0 "$(al_merges)"
contains "auto-land --now, moved: the reviewed commit" "$(short "$HEAD1")" "$out"; contains "auto-land --now, moved: the commit that would land" "$(short "$NEW")" "$out"
who=""; al_now; eq "auto-land --now in the owner's terminal: one merge call" 1 "$(al_merges)"

# --- auto-land --now holds a request of the delivery flow to the reviewed commit too ------------------------------------
# flow_head HEAD: the request record makes the request one of the flow, and its playtest record passes for HEAD.
flow_head() {
  mkdir -p "$repo/private/features/$ITEM-x"; echo private/ >"$repo/.git/info/exclude"
  printf '# Playtest\n\nHead: %s\nVerdict: ready\n' "$1" >"$repo/private/features/$ITEM-x/playtest.md"
  jq '.origin = "workflow"' "$repo/.git/agent-kit/requests/$BR.json" >"$tmp/req.t" && mv "$tmp/req.t" "$repo/.git/agent-kit/requests/$BR.json"
}
# late_head: one commit after the old word, pushed, on the request, in the playtest record and recorded as reviewed.
late_head() {
  commit_at "$w" "$LATE" extra; NEW="$(git -C "$w" rev-parse HEAD)"; git -C "$w" push -q origin "$BR"
  jq --arg h "$NEW" '.head = $h' "$repo/.git/fix/snap.json" >"$tmp/snap.t"; mv "$tmp/snap.t" "$repo/.git/fix/snap.json"
  flow_head "$NEW"; record
}
who=claude; claude_says "$NEW_WORD" merge; al_project wf; flow_head "$HEAD1"; record; al_now
eq "auto-land --now, flow request, recorded: exit" "$DONE" "$rc"; eq "auto-land --now, flow request, recorded: one merge call" 1 "$(al_merges)"
claude_says "$OLD_WORD" merge; al_project wf-late; record; late_head
in_session "$repo" "$AL" --dry-run --now "$LINK"; contains "auto-land --dry-run is not held" "would merge" "$out"
al_now
[ "$rc" != "$DONE" ] || bad "auto-land --now, flow request, a commit after the word: exit 0: $out"
eq "auto-land --now, flow request, a commit after the word: no merge call" 0 "$(al_merges)"
contains "auto-land --now, flow request, a commit after the word: says which" "$(short "$NEW")" "$out"
who=""; al_now; eq "auto-land --now, flow request, the owner's terminal: one merge call" 1 "$(al_merges)"
who=claude; al_project wf-timer; record; late_head; AGENT_KIT_AUTO_LAND_NOW="$NEW_EPOCH" in_session "$repo" "$AL"
eq "the timer's own run is not held: one merge call" 1 "$(al_merges)"

[ "$fails" = 0 ] && echo "reviewed-landing: all tests pass"
exit "$fails"
