#!/usr/bin/env bash
# `code-host ask` against a fake glab and gh, the real sequence that followed its question, the land commands an approval
# covers, and the pushes that stay strict. These runs use the real `reviewed` records (see merge-approval.test.sh for the
# other full runs of the hook).
# The runtime inputs of merge-word (bin/hook-inputs.tsv), since every case here runs the hook whole.
# reads: kit/hooks/merge-word kit/bin/lib.sh kit/bin/gates/reviewed kit/bin/gates/ship-plan kit/bin/gates/spec-approved
# reads: kit/bin/landing/branch-cleanup.sh kit/bin/landing/owner-record.sh kit/bin/landing/removal-setting.sh
# reads: kit/bin/ship/prerequisites kit/bin/ship/prerequisites.sh kit/bin/ship/related-repo kit/bin/stages/feature-docs
# reads: kit/hooks/push-guard/alone.pl kit/hooks/push-guard/guard.sh kit/hooks/push-guard/push-options.pl
# reads: kit/hooks/push-guard/shell-reader.pl kit/hooks/push-guard/tags.sh
# The push cases run push-guard whole.
# reads: kit/hooks/push-guard kit/bin/open-repos.pl
# The commands are literal text for the hook: nothing is expanded here.
# shellcheck disable=SC2016
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/fixture.sh"

readonly PUSH_GUARD="$src/kit/hooks/push-guard/run.sh" CODE_HOST="$src/kit/bin/host/code-host"
readonly GH_HOST_URL=https://github.example.invalid
readonly SHORT_SHA=7 REPLAY_MERGES=3
readonly LAND='kit-bin/landing/catch-up main'
export FAKE_HOST="$tmp/host"
mkdir -p "$FAKE_HOST" "$HOME/bin"
cat >"$HOME/bin/glab" <<'FAKE'
#!/usr/bin/env bash
if [ "$1 $2" = "mr merge" ]; then echo "$(basename "$PWD") $3" >>"$FAKE_HOST/merged"; exit 0; fi
path="${@: -1}"
case "$path" in
  user) echo '{"username": "me"}' ;;
  */discussions*) echo '[]' ;;
  */repository/commits/*) echo '{"committed_date": "2019-01-01T00:00:00Z"}' ;;
  */merge_requests/*) p="${path#projects/g%2F}"; cat "$FAKE_HOST/${p%%/*}-${p##*/}.json" ;;
  *) echo "404" >&2; exit 1 ;;
esac
FAKE
cat >"$HOME/bin/gh" <<'FAKE'
#!/usr/bin/env bash
if [ "$1 $2" = "pr merge" ]; then echo "$(basename "$PWD") $3" >>"$FAKE_HOST/merged"; exit 0; fi
for a in "$@"; do case "$a" in number=*) n="${a#number=}" ;; name=*) r="${a#name=}" ;; esac; done
cat "$FAKE_HOST/$r-$n.json"
FAKE
chmod +x "$HOME/bin/glab" "$HOME/bin/gh"
export PATH="$HOME/bin:$PATH"
# gl_open NAME NUMBER [STATUS]: the merge request of feat/NAME on the fake GitLab.
gl_open() {
  printf '{"web_url":"%s","state":"opened","title":"Change of feat/%s","target_branch":"main","source_branch":"feat/%s","sha":"%s","detailed_merge_status":"%s","created_at":"2019-01-01T00:00:00Z"}\n' \
    "$(gl_link "$1" "$2")" "$1" "$1" "$(head_of "$1")" "${3:-mergeable}" >"$FAKE_HOST/$1-$2.json"
}
gl_open ra "$A"; gl_open rb "$B"; gl_open rc "$C"

# --- `code-host ask`: records, checks and prints the question; the hook reads its own output. --------------------------
ask_all() { (cd "$SESSION" && "$CODE_HOST" ask --dir "$tmp/ra" "$A" --dir "$tmp/rb" "$B" --dir "$tmp/rc" "$C" 2>&1); }
question="$(ask_all)" || { echo "  code-host ask failed: $question"; fails=$((fails + 1)); }
for part in "Can I merge $LA, $LB and $LC?" "$LA at $(head_of ra | cut -c1-"$SHORT_SHA"): Change of feat/ra"; do contains 'ask output' "$part" "$question"; done
[ "$(tail -n 1 <<<"$question")" = "Can I merge $LA, $LB and $LC?" ] || { echo "  the question is not the last line: $question"; fails=$((fails + 1)); }
# The real sequence: one question, three yeses, a second record, a question from the owner, then the merges.
new_session; owner finish; says "$question"; owner '1. Yes 2. Yes 3. Yes'; record "$A" "$B" "$C"
says 'Recorded.'; owner 'Why did the hook ask me so often before?'; says 'It read only the word merge.'
for n in "$A" "$B" "$C"; do
  cmd="$(merge_cmd "$n")"; decide "$cmd"
  if [ -z "$DECISION" ]; then bash -c "$cmd"; else echo "  replay: refused: $REASON"; fails=$((fails + 1)); fi
  calls "$cmd"; result merged; says "Merged $n."
done
[ "$(wc -l <"$FAKE_HOST/merged" | tr -d ' ')" = "$REPLAY_MERGES" ] || { echo '  replay: not three merges on the fake host'; fails=$((fails + 1)); }
[ "$(grep -c 'Can I merge' "$T")" = 1 ] || { echo '  replay: the owner was asked more than once'; fails=$((fails + 1)); }
# It refuses what it cannot ask about, records nothing and prints no question.
rm -rf "$tmp/ra/.git/agent-kit" "$tmp/rb/.git/agent-kit" "$tmp/rc/.git/agent-kit"; RECORDS=(); gl_open rb "$B" conflict
if out="$(ask_all)"; then echo "  ask passed a conflicting request"; fails=$((fails + 1)); fi
contains 'ask conflict' 'Next step' "$out"; lacks 'ask conflict' 'Can I merge' "$out"
[ ! -e "$tmp/ra/.git/agent-kit" ] || { echo '  ask recorded a head although one request failed'; fails=$((fails + 1)); }
gl_open rb "$B"
git -C "$tmp/rb" commit -q --allow-empty -m unpushed
if out="$(ask_all)"; then echo "  ask passed an unpushed branch"; fails=$((fails + 1)); fi
contains 'ask unpushed' 'push them' "$out"
git -C "$tmp/rb" reset -q --hard HEAD^

# Where the pipeline is the check, a request into a branch of `environments` needs its pass; one into an item's branch does not.
FILE_MODE=100644
adapter_tree="$(printf '{"check": "x", "check_pipeline": {"jobs": ["check"]}, "environments": {"dev": {"branch": "main"}}}' | git -C "$tmp/ra" hash-object -w --stdin)"
adapter_tree="$(printf "%s blob %s\tagent-kit.json\n" "$FILE_MODE" "$adapter_tree" | git -C "$tmp/ra" mktree)"
git -C "$tmp/ra" update-ref refs/remotes/origin/main "$(git -C "$tmp/ra" commit-tree "$adapter_tree" -m adapter)"
ask_one() { (cd "$tmp/ra" && "$CODE_HOST" ask "$A" 2>&1); }
if out="$(ask_one)"; then echo "  ask passed a request with no pipeline result: $out"; fails=$((fails + 1)); fi
jq '.target_branch = "feat/5-item"' "$FAKE_HOST/ra-$A.json" >"$FAKE_HOST/into" && mv "$FAKE_HOST/into" "$FAKE_HOST/ra-$A.json"
out="$(ask_one)" || { echo "  ask wants a pipeline for a request into an item's branch: $out"; fails=$((fails + 1)); }
git -C "$tmp/ra" update-ref -d refs/remotes/origin/main; gl_open ra "$A"

# --- GitHub, in a project with an agent-kit.json: the merge, the front door and the land commands. ---------------------
mk_repo gh "$GH_HOST_URL"; gh="$tmp/gh"
echo '{"land": "just ship --to dev"}' >"$gh/agent-kit.json"
link="$GH_HOST_URL/g/gh/pull/$A"; H="$(head_of gh)"
jq -nc --arg u "$link" --arg h "$H" '{data: {viewer: {login: "me"}, repository: {pullRequest: {url: $u, state: "OPEN", title: "Login fix? <b>", body: "", isDraft: false,
  baseRefName: "main", headRefName: "feat/gh", mergeStateStatus: "CLEAN", headRefOid: $h, commits: {nodes: []}, comments: {nodes: []}, reviews: {nodes: []}, reviewThreads: {nodes: []}}}}}' >"$FAKE_HOST/gh-$A.json"
question="$(cd "$gh" && "$CODE_HOST" ask "$A" 2>&1)" || { echo "  code-host ask on GitHub failed: $question"; fails=$((fails + 1)); }
contains 'ask github' "- $link at ${H:0:SHORT_SHA}: Login fix b" "$question"
[ "$(grep -o '?' <<<"$question" | wc -l | tr -d ' ')" = 1 ] || { echo "  a title added a second question: $question"; fails=$((fails + 1)); }
new_session; SESSION="$gh"; owner finish; says "$question"; owner yes; says ok; owner 'what else?'; SESSION="$tmp/session"
for cmd in "gh pr merge $A --match-head-commit $H" "kit-bin/host/code-host merge $A --method squash --outside-workflow --expected-head $H" \
  "kit-bin/landing/auto-land --now $A" './land.sh' 'just ship --to dev' 'kit-bin/landing/catch-up main'; do
  expect 'github' '' "$cmd" "$gh"
done
# The land command stands alone, and what it lands is the approved commit.
expect 'github: a land with a commit before it' deny 'git commit -q --allow-empty -m x && ./land.sh' "$gh"
git -C "$gh" commit -q --allow-empty -m 'after the word'
for cmd in './land.sh' 'kit-bin/landing/catch-up main' "gh pr merge $A --match-head-commit $(git -C "$gh" rev-parse HEAD)"; do
  expect 'github: a new commit' deny "$cmd" "$gh"
done

# --- A landing takes the approval of its branch's request. --------------------------------------------------------------
setup "$ask_ab"; owner merge
expect 'landing an asked branch' '' "$LAND" "$tmp/ra"
expect 'landing a branch the question did not name' deny "$LAND" "$tmp/rc"
setup "Can I merge $LA?"; owner yes; says ok; owner thanks
expect 'landing the one yes' '' "$LAND" "$tmp/ra"
expect 'landing another than the one yes' deny "$LAND" "$tmp/rb"
expect 'a landing with another command before it' deny "make deploy && $LAND" "$tmp/ra"
setup "$ask_ab"; owner yes; says ok; owner 'drop feat/rb'; says ok; owner thanks
expect 'landing beside a branch taken back' '' "$LAND" "$tmp/ra"
expect 'landing a branch taken back' deny "$LAND" "$tmp/rb"

# --- A request linked to another branch after the yes does not let that branch land. ------------------------------------
# The lines are written by hand, in the shape the tool gives them: the fixture's clock runs ahead of the real one.
link_late() { record_line "$tmp/rb" feat/rb "$(head_of rb)" "$(gl_link rb "$A")"; }
setup "Can I merge $(gl_link rb "$A")?"; owner yes; link_late
expect 'landing a branch linked after the yes' deny "$LAND" "$tmp/rb"
setup "Can I merge $LB?"; owner yes; link_late
expect 'landing the branch of the yes, linked anew since' '' "$LAND" "$tmp/rb"

# --- A landing whose line moves to another branch is refused. -----------------------------------------------------------
git -C "$tmp/rb" branch -q feat/other
setup "$ask_ab"; owner merge
expect 'landing the approved branch' '' 'kit-bin/landing/catch-up main' "$tmp/rb"
expect 'a branch change in the landing line' deny 'git checkout -q feat/other && kit-bin/landing/catch-up main' "$tmp/rb"
git -C "$tmp/rb" branch -q -D feat/other

# --- Pushes stay as strict: neither a yes nor an order in a longer message opens one. ----------------------------------
pushes="$tmp/pushes"; git init -q -b develop "$pushes"; git -C "$pushes" commit -q --allow-empty -m init; git -C "$pushes" remote add origin "$GL_HOST/g/pushes.git"
for w in yes 'Merge and run the tests' 'merge, then continue'; do
  new_session; says 'Can I merge !1?'; owner "$w"; write_transcript
  json_text "$pushes"; cwd="$JSON"; json_text "$T"
  out="$(bash "$PUSH_GUARD" <<<"{\"tool_name\":\"Bash\",\"cwd\":$cwd,\"transcript_path\":$JSON,\"tool_input\":{\"command\":\"git push origin develop\"}}")"
  case "$out" in *'"deny"'*) ;; *) echo "  push-guard: '$w' opened a push of develop"; fails=$((fails + 1)) ;; esac
done

finish merge-ask
