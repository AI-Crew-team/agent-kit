#!/usr/bin/env bash
# Tests for the push-guard hook: a PreToolUse hook on Bash that denies a `git push` whose target is a long-lived branch
# and says nothing otherwise. Feed it PreToolUse JSON for fixture repos cloned from a local bare repo; read the decision.
# Nothing here pushes through the hook: the fixtures are set up by the test itself. Exit code = number of failures.
#
# Brief, as read here:
#  - Long-lived: main, master, develop, dev, release, release/*, production, prod, staging, every
#    environments.<env>.branch and the `base` of the project adapter, and the remote's default branch when
#    refs/remotes/<remote>/HEAD says it.
#  - The real target counts: explicit refspecs, several of them, none (current branch, upstream, push.default,
#    remote.<name>.push), --delete and :branch, --all, --mirror, git -C, git -c, env prefixes, cd DIR &&, compound
#    commands, bash -c, a heredoc fed to a shell. Quoted text, heredoc bodies and other commands' arguments that only
#    mention a push pass.
#  - A push that creates a tag on the remote needs the owner's word: the tag sits on the tip of the production
#    branch and that tip holds the reviewed commit. Only a repository of push_guard_off_in keeps tag pushes open.
#  - A target it cannot work out (a variable, a detached HEAD with no refspec) is a deny that asks for
#    `git push <remote> <branch>`.
#  - It never answers "allow". Every deny names the branch and says to push a short-lived branch and open a pull
#    request instead.
#  - One exception: when the latest owner turn gives explicit approval, a non-forced push of
#    the adapter's environments.dev.branch passes; never the production or default branch unless the adapter names
#    it as environments.dev.branch, and never without that key.
#  - Works without agent-kit.json. AGENT_KIT_PUSH_GUARD=off turns it off. Each deny is one JSON line in
#    $AGENT_KIT_PUSH_GUARD_LOG. Bad input or a missing tool: no output, exit 0.
#  - A cheap test in bash builtins (guard.sh) goes first: every refused case here passes it too. A harmless command
#    starts no program. After it the check runs under a deadline: too slow or broken is a deny.
# shellcheck disable=SC2016
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
hook="$here/run.sh"
guard_lib="$here/guard.sh"
# shellcheck source=../reviewed-fixture.sh
source "$here/../reviewed-fixture.sh"
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export AGENT_KIT_PUSH_GUARD_LOG="$tmp/state/push-guard.jsonl"
unset AGENT_KIT_PUSH_GUARD AGENT_KIT_PROJECT AGENT_KIT_SETTINGS
for v in $(env | sed -n 's/=.*//;/^GIT_/p'); do unset "$v"; done
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$tmp/gitconfig"
git config --file "$GIT_CONFIG_GLOBAL" user.name tester
git config --file "$GIT_CONFIG_GLOBAL" user.email tester@example.invalid
git config --file "$GIT_CONFIG_GLOBAL" init.defaultBranch main
readonly RAW_JSON_ARRAY='[1, 2]'
readonly LOG_LINES_AFTER_TWO_DENIES=2
readonly EXIT_JQ_MISSING=127
readonly LONG_PAD_CHARS=20000
readonly NOT_A_STRING=7
fails=0
[ -f "$hook" ] || { echo "  the hook does not exist: $hook"; fails=$((fails + 1)); }

# --- Fixtures: one bare remote whose default branch is main, and clones of it. ---
remote="$tmp/remote.git"
git init -q --bare "$remote"
seed="$tmp/seed"; git init -q "$seed"
( cd "$seed" && echo a >a && git add a && git commit -qm init && git remote add origin "$remote"
  for b in develop release/1.2 trunk qa-env integration feat/old feat/2-y; do git branch "$b"; done
  git tag v1.0
  git push -q origin --all && git push -q origin --tags ) || { echo "  fixture setup failed"; exit 1; }
clone() {   # clone NAME [BRANCH]: a clone of the remote, on BRANCH (a new short-lived branch with an upstream by default)
  git clone -q "$remote" "$tmp/$1" && (cd "$tmp/$1" && git checkout -q "${2:-feat/1-x}" 2>/dev/null ||
    (cd "$tmp/$1" && git checkout -q -b "${2:-feat/1-x}" && git push -q -u origin "${2:-feat/1-x}"))
}
clone plain                                      # on feat/1-x, upstream origin/feat/1-x
clone onmain main                                # on main, upstream origin/main
clone trunkrepo; git -C "$tmp/trunkrepo" remote set-head origin trunk   # the remote's default branch is trunk here
clone detached; git -C "$tmp/detached" checkout -q --detach
clone topic; git -C "$tmp/topic" checkout -q -b topic origin/main          # topic, upstream origin/main
clone pushcfg; git -C "$tmp/pushcfg" config remote.origin.push HEAD:main   # a configured push refspec
clone proj; clone projdev develop; clone devmain main; clone nodev main
adapter='{"environments": {"dev": {"branch": "develop"}, "prod": {"branch": "main"}, "qa": {"branch": "qa-env"}}, "base": "origin/integration"}'
for r in proj projdev; do echo "$adapter" >"$tmp/$r/agent-kit.json"; done
echo '{"environments": {"dev": {"branch": "main"}, "prod": {"branch": "main"}}}' >"$tmp/devmain/agent-kit.json"
echo '{"environments": {"prod": {"branch": "main"}}}' >"$tmp/nodev/agent-kit.json"
mkdir -p "$tmp/nogit"

# Transcripts: the owner typed "merge", or did not, or only a headless prompt said it.
human() { jq -nc --arg t "$1" '{type: "user", entrypoint: "cli", origin: {kind: "human"}, message: {role: "user", content: $t}}'; }
headless() { jq -nc --arg t "$1" '{type: "user", entrypoint: "sdk-cli", turnOrigin: "sdk", message: {role: "user", content: $t}}'; }
plain_t="$tmp/plain.jsonl"; human 'fix the typo' >"$plain_t"
word_t="$tmp/word.jsonl"; { human 'looks good'; human 'merge'; } >"$word_t"
headless_t="$tmp/headless.jsonl"; headless 'merge' >"$headless_t"

# run CWD TRANSCRIPT COMMAND [TOOL]: prints the permissionDecision, "" for none.
run() {
  local input out rc
  input="$(jq -nc --arg c "$1" --arg tp "$2" --arg cmd "$3" --arg t "${4:-Bash}" \
    '{hook_event_name: "PreToolUse", tool_name: $t, cwd: $c, transcript_path: $tp, tool_input: {command: $cmd, description: "d"}}')"
  out="$(printf '%s' "$input" | bash "$hook")"; rc=$?
  [ "$rc" = 0 ] || { echo "  exit $rc for: $*"; fails=$((fails + 1)); }
  [ -z "$out" ] || jq -r '.hookSpecificOutput.permissionDecision' <<<"$out"
}
# reason CWD TRANSCRIPT COMMAND: prints the deny reason
reason() {
  jq -nc --arg c "$1" --arg tp "$2" --arg cmd "$3" '{tool_name: "Bash", cwd: $c, transcript_path: $tp, tool_input: {command: $cmd}}' \
    | bash "$hook" | jq -r '.hookSpecificOutput.permissionDecisionReason // ""'
}
# could COMMAND: the cheap test alone says the command could be refused, for every case the hook refuses.
could() {
  [ -f "$guard_lib" ] || { echo "  no cheap test ($guard_lib) for: $1"; fails=$((fails + 1)); return 0; }
  # shellcheck source=/dev/null
  # shellcheck disable=SC2034  # the sourced functions read GUARD_PAYLOAD
  ( source "$guard_lib" && GUARD_PAYLOAD="$(jq -nc --arg cmd "$1" '{tool_name: "Bash", cwd: "/", tool_input: {command: $cmd}}')" && guard_says push ) ||
    { echo "  the cheap test says no to a refused command: $1"; fails=$((fails + 1)); }
}
denies() { local got; got="$(run "$@")"; [ "$got" = deny ] || { echo "  want deny for $*, got '$got'"; fails=$((fails + 1)); }; [ "${4:-Bash}" != Bash ] || could "$3"; }
silent() { local got; got="$(run "$@")"; [ -z "$got" ] || { echo "  want silence for $*, got '$got'"; fails=$((fails + 1)); }; }
says() {   # says CWD TRANSCRIPT COMMAND TEXT...: the deny reason holds each TEXT
  local r t; r="$(reason "$1" "$2" "$3")"
  for t in "${@:4}"; do case "$r" in *"$t"*) ;; *) echo "  reason for '$3' lacks '$t': $r"; fails=$((fails + 1)) ;; esac; done
}
raw() { local out rc; out="$(printf '%s' "$1" | bash "$hook" 2>/dev/null)"; rc=$?; echo "$rc|$out"; }
silent_raw() { local got; got="$(raw "$1")"; [ "$got" = "0|" ] || { echo "  want exit 0 and no output for ${2:-input}, got '$got'"; fails=$((fails + 1)); }; }

P="$tmp/plain"; nl=$'\n'

# --- Short-lived branches and text that only mentions a push: silence. ---
for c in \
  'git push origin feat/1-x' 'git push -u origin feat/1-x' 'git push --set-upstream origin feat/1-x' \
  'git push --force-with-lease origin feat/1-x' 'git push -f origin feat/1-x' 'git push --force origin feat/1-x' \
  'git push origin +feat/1-x' 'git push -fu origin feat/1-x' 'git push origin HEAD' 'git push origin @' 'git push' 'git push origin' \
  'git push origin HEAD:feat/1-x' 'git push origin HEAD:refs/heads/feat/9-new' 'git push origin feat/1-x:feat/3-z' \
  'git push origin feat/1-x feat/2-y' 'git push --follow-tags origin feat/1-x' \
  'git push --delete origin feat/old' 'git push -d origin feat/old' 'git push origin :feat/old' 'git push origin --delete feat/old' \
  'git push -o ci.skip origin feat/1-x' 'git push --push-option=ci.skip origin feat/1-x' 'git push --no-verify origin feat/1-x' \
  'git push origin feat/1-x 2>&1' 'git push origin feat/1-x >/dev/null 2>&1' 'git push -q origin feat/1-x | tail -1' \
  'git push --dry-run origin main' 'git push -n origin main' \
  'git commit -m "git push origin main"' "git commit -m 'never git push origin main'" 'echo git push origin main' \
  'echo "git push origin main"' 'grep -rn "git push origin main" .' 'git log --grep="push origin main"' \
  "cat <<'EOF' >notes.md${nl}git push origin main${nl}git push --force origin develop${nl}EOF" \
  "cat <<EOF${nl}git push origin main${nl}EOF${nl}git push origin feat/1-x" \
  "git commit -F - <<'EOF'${nl}fix: say how to git push origin main${nl}EOF" \
  '# git push origin main' 'git status # then git push origin main' 'git status' 'ls' 'gh pr create --base main --fill' \
  'git pushx origin main' 'git stash push -m main' 'git remote add main x' "printf '%s\n' 'git push origin main'"; do
  silent "$P" "$plain_t" "$c"
done
# Other tools are not Bash calls.
silent "$P" "$plain_t" 'git push origin main' Read
silent "$P" "$plain_t" 'git push origin main' Agent

# --- Long-lived targets, every form: deny. ---
for c in \
  'git push origin main' 'git push origin HEAD:main' 'git push origin +feat/1-x:main' 'git push origin feat/1-x:main' \
  'git push origin feat/1-x:refs/heads/main' 'git push origin refs/heads/main' 'git push origin HEAD:refs/heads/main' \
  'git push origin feat/1-x main' 'git push origin feat/1-x HEAD:develop' 'git push origin feat/1-x:develop' \
  'git push --force origin main' 'git push -f origin main' 'git push --force-with-lease origin main' \
  'git push --delete origin main' 'git push -d origin develop' 'git push origin :main' 'git push origin --delete feat/old main' \
  'git push --all' 'git push --all origin' 'git push --branches origin' 'git push --mirror origin' 'git push --mirror' \
  'git push origin master' 'git push origin dev' 'git push origin release' 'git push origin release/1.2' 'git push origin release/2.0' \
  'git push origin production' 'git push origin prod' 'git push origin staging' 'git push origin feat/1-x:master' \
  'git push origin HEAD:refs/heads/release/3.0' 'git push origin "HEAD:main"' "git push origin 'main'" \
  'FOO=1 git push origin main' 'env GIT_TRACE=0 git push origin main' 'env -u X git push origin main' 'time git push origin main' \
  'command git push origin main' 'nohup git push origin main' '/usr/bin/git push origin main' \
  'git -c push.default=current push origin main' 'git --no-pager push origin main' 'git -P push origin main' \
  'git status && git push origin main' 'git status; git push origin main' 'false || git push origin main' \
  'git push origin feat/1-x && git push origin main' "git fetch${nl}git push origin main" 'git push origin main &' \
  '(git push origin main)' '{ git push origin main; }' 'x=$(git push origin main)' 'echo "$(git push origin main)"' \
  'echo `git push origin main`' 'if true; then git push origin main; fi' '! git push origin main' \
  "bash -c 'git push origin main'" 'bash -c "git push origin main"' "sh -c 'git status && git push origin main'" \
  "bash -lc 'git push origin main'" "zsh -c 'git push origin main'" "eval 'git push origin main'" \
  "bash <<'EOF'${nl}git push origin main${nl}EOF" "sh <<<'git push origin main'" \
  'git push origin $BRANCH' 'git push origin "$BRANCH"' 'git push origin HEAD:${TARGET}' 'git push $REMOTE main' \
  'git push origin `git branch --show-current`:main' 'git push origin $(git branch --show-current)' \
  'for b in main; do git push origin $b; done' 'echo main | xargs git push origin'; do
  denies "$P" "$plain_t" "$c"
done
# The current branch, its upstream and push.default decide a push with no refspec.
for c in 'git push' 'git push origin' 'git push origin HEAD' 'git push -u origin HEAD' 'git push --force-with-lease' 'git push -f'; do
  denies "$tmp/onmain" "$plain_t" "$c"
done
denies "$tmp/topic" "$plain_t" 'git -c push.default=upstream push'
denies "$tmp/topic" "$plain_t" 'git push'              # simple: the upstream is main
silent "$tmp/topic" "$plain_t" 'git -c push.default=current push'
silent "$tmp/topic" "$plain_t" 'git push origin topic'
denies "$tmp/pushcfg" "$plain_t" 'git push'            # remote.origin.push is HEAD:main
denies "$tmp/pushcfg" "$plain_t" 'git push origin'
silent "$tmp/pushcfg" "$plain_t" 'git push origin feat/1-x'
denies "$tmp/plain" "$plain_t" 'git -c push.default=matching push'   # main exists here and on the remote
silent "$tmp/plain" "$plain_t" 'git -c push.default=nothing push origin feat/1-x'
# A detached HEAD with no refspec cannot be worked out; with one it can.
denies "$tmp/detached" "$plain_t" 'git push'
denies "$tmp/detached" "$plain_t" 'git push origin HEAD'
silent "$tmp/detached" "$plain_t" 'git push origin HEAD:refs/heads/feat/4-w'
# Another folder: git -C, cd DIR &&, a subshell; the cd of a subshell ends with it.
for c in "git -C $tmp/onmain push" "git -C $tmp/onmain push origin" "cd $tmp/onmain && git push" "cd $tmp/onmain; git push origin HEAD" \
  "(cd $tmp/onmain && git push)" "bash -c 'cd $tmp/onmain && git push'" "git -C $tmp -C onmain push" "pushd $tmp/onmain && git push"; do
  denies "$P" "$plain_t" "$c"
done
for c in "git -C $P push" "cd $P && git push" "cd $tmp/onmain && git push origin feat/1-x"; do
  silent "$tmp/onmain" "$plain_t" "$c"
done
silent "$P" "$plain_t" "(cd $tmp/onmain && git status) && git push"
denies "$tmp/onmain" "$plain_t" "(cd $P && git status) && git push"
# Outside any repo the name alone decides.
denies "$tmp/nogit" "$plain_t" 'git push origin main'
silent "$tmp/nogit" "$plain_t" 'git push origin feat/1-x'
denies "$tmp/nogit" "$plain_t" 'git push'              # no repo, no refspec: cannot be worked out

# The remote's default branch, from refs/remotes/<remote>/HEAD.
denies "$tmp/trunkrepo" "$plain_t" 'git push origin trunk'
denies "$tmp/trunkrepo" "$plain_t" 'git push origin HEAD:trunk'
silent "$P" "$plain_t" 'git push origin trunk'
# The adapter's environments and base.
for c in 'git push origin qa-env' 'git push origin integration' 'git push origin develop' 'git push origin main'; do denies "$tmp/proj" "$plain_t" "$c"; done
silent "$tmp/proj" "$plain_t" 'git push origin feat/2-y'
silent "$P" "$plain_t" 'git push origin qa-env'
AGENT_KIT_PROJECT="$tmp/proj/agent-kit.json" denies "$P" "$plain_t" 'git push origin qa-env'

# --- A branch change earlier in the same command counts: the hook follows it through && ; and newlines. ---
for c in 'git switch main && git push' 'git checkout main; git push origin HEAD' "git switch main${nl}git push" \
  "git -C $P switch main && git -C $P push" "git -C $P checkout main && cd $P && git push origin @" 'git checkout -q main && git push -u origin HEAD' \
  'git switch -c main2 && git switch main && git push' 'git switch - && git push' 'git switch $B && git push' 'git checkout "$B" && git push origin HEAD' \
  'git checkout v1.0 && git push' 'git switch --detach && git push origin HEAD' 'git checkout -b release/9.9 && git push -u origin HEAD' \
  '(git switch main) && git push'; do
  denies "$P" "$plain_t" "$c"
done
for c in 'git checkout -b feat/5-v && git push -u origin HEAD' 'git switch -c feat/5-v && git push' 'git checkout -- a && git push' \
  'git checkout main -- a && git push' 'git switch main && git push origin feat/1-x' 'git switch $B && git push origin feat/1-x' \
  'git switch - && git push origin HEAD:feat/1-x' "(cd $tmp/onmain && git switch -c feat/8-s) && git push" 'git switch main && git switch feat/1-x && git push'; do
  silent "$P" "$plain_t" "$c"
done
says "$P" "$plain_t" 'git switch - && git push' 'git push <remote> <branch>'
says "$P" "$plain_t" 'git switch main && git push' 'main'
# The first push of a new branch from main: the normal case, silent.
for c in 'git switch -c feat/2-y && git push -u origin HEAD' 'git switch -C feat/2-y && git push' 'git checkout -b feat/2-w; git push -u origin HEAD' \
  "git switch -c feat/2-y${nl}git push -u origin HEAD" "git -C $tmp/onmain switch -c feat/2-v && git -C $tmp/onmain push -u origin HEAD" \
  "git worktree add -b feat/6-u $tmp/wt6 && cd $tmp/wt6 && git push -u origin HEAD" "git worktree add -b feat/6-u $tmp/wt7 main && git -C $tmp/wt7 push -u origin HEAD" \
  "git worktree add -b feat/6-u $tmp/wt5 && cd $tmp/wt5 && git push"; do
  silent "$tmp/onmain" "$plain_t" "$c"
done
for c in "git worktree add -b feat/6-u $tmp/wt9 && git push origin HEAD" "git worktree add $tmp/wt8 develop && cd $tmp/wt8 && git push origin HEAD" \
  "git worktree add --detach $tmp/wt4 && cd $tmp/wt4 && git push" 'git switch -c feat/2-y && git switch main && git push'; do
  denies "$tmp/onmain" "$plain_t" "$c"
done

# --- The dev-branch exception after the owner's "merge". ---
for c in 'git push origin develop' 'git push origin HEAD:develop' 'git push -q origin develop'; do
  silent "$tmp/projdev" "$word_t" "$c"
  denies "$tmp/projdev" "$plain_t" "$c"
  denies "$tmp/projdev" "$headless_t" "$c"
  denies "$tmp/projdev" "$tmp/missing.jsonl" "$c"
done
silent "$tmp/projdev" "$word_t" 'git push'
silent "$tmp/projdev" "$word_t" "cd $tmp/projdev && git push origin develop"
for c in 'git push --force origin develop' 'git push -f origin develop' 'git push --force-with-lease origin develop' \
  'git push origin +develop' 'git push --delete origin develop' 'git push origin :develop' 'git push origin main' \
  'git push origin develop main' 'git push origin qa-env' 'git push --all origin' 'git push --mirror origin' 'git push origin $B'; do
  denies "$tmp/projdev" "$word_t" "$c"
done
# An explicit delivery is the owner's word too; it still opens only the dev branch, never production.
ship_t="$tmp/ship.jsonl"; human 'ship it to develop' >"$ship_t"
prod_t="$tmp/prod.jsonl"; human 'Deliver this all the way to production.' >"$prod_t"
neg_t="$tmp/neg.jsonl"; human "don't ship it to develop yet" >"$neg_t"
agent_t="$tmp/agent.jsonl"; jq -nc '{type: "assistant", message: {role: "assistant", content: [{type: "text", text: "ship it to develop"}]}}' >"$agent_t"
hl_t="$tmp/hl.jsonl"; headless 'ship it to develop' >"$hl_t"
silent "$tmp/projdev" "$ship_t" 'git push origin develop'
silent "$tmp/projdev" "$prod_t" 'git push origin develop'
denies "$tmp/projdev" "$prod_t" 'git push origin main'
denies "$tmp/projdev" "$ship_t" 'git push --force origin develop'
for t in "$neg_t" "$agent_t" "$hl_t"; do denies "$tmp/projdev" "$t" 'git push origin develop'; done
unapproved_t="$tmp/unapproved.jsonl"
for words in 'do not merge' "don't merge" 'can we merge?' 'Can you ship it to develop?' \
  '"merge"' '> ship it to develop' 'The brief says "merge".'; do
  human "$words" >"$unapproved_t"
  denies "$tmp/projdev" "$unapproved_t" 'git push origin develop'
done
for words in 'do not merge' 'hold off' 'I withdraw my approval' 'please review another change'; do
  { human 'merge'; human "$words"; } >"$unapproved_t"
  denies "$tmp/projdev" "$unapproved_t" 'git push origin develop'
done
silent "$tmp/devmain" "$word_t" 'git push origin main'      # the adapter names main as the dev branch
denies "$tmp/devmain" "$plain_t" 'git push origin main'
denies "$tmp/devmain" "$word_t" 'git push --force origin main'
denies "$tmp/nodev" "$word_t" 'git push origin main'        # no environments.dev.branch: no exception
denies "$tmp/onmain" "$word_t" 'git push origin main'       # no adapter: no exception
denies "$tmp/onmain" "$word_t" 'git push origin develop'

# --- The reason: which branch, and what to do instead. ---
says "$P" "$plain_t" 'git push origin HEAD:main' 'push-guard:' 'main' 'short-lived' 'pull request'
says "$P" "$plain_t" 'git push origin feat/1-x develop' 'develop'
says "$tmp/trunkrepo" "$plain_t" 'git push origin trunk' 'trunk'
says "$tmp/proj" "$plain_t" 'git push origin qa-env' 'qa-env'
says "$tmp/onmain" "$plain_t" 'git push' 'main'
says "$P" "$plain_t" 'git push --delete origin main' 'main' 'delete'
says "$P" "$plain_t" 'git push origin $BRANCH' 'git push <remote> <branch>'
says "$tmp/detached" "$plain_t" 'git push' 'git push <remote> <branch>'
says "$tmp/projdev" "$plain_t" 'git push origin develop' 'develop' 'merge'
says "$P" "$plain_t" 'git push --mirror origin' 'mirror'

# --- Switched off, bad input, a missing tool. ---
AGENT_KIT_PUSH_GUARD=off silent "$P" "$plain_t" 'git push origin main'
AGENT_KIT_PUSH_GUARD=on denies "$P" "$plain_t" 'git push origin main'
silent "$tmp/gone" "$plain_t" 'git push origin feat/1-x'
silent_raw 'not json' 'not json'
silent_raw '' 'empty input'
silent_raw '{"tool_name": "Bash"' 'truncated JSON'
silent_raw "$RAW_JSON_ARRAY" 'a JSON array'
silent_raw "$(jq -nc --arg c "$P" '{tool_name: "Bash", cwd: $c}')" 'no tool_input'
silent_raw "$(jq -nc --arg c "$P" --argjson n "$NOT_A_STRING" '{tool_name: "Bash", cwd: $c, tool_input: {command: $n}}')" 'a command that is not a string'

# --- Never "allow", and the deny JSON. ---
out="$(jq -nc --arg c "$P" '{tool_name: "Bash", cwd: $c, tool_input: {command: "git push origin feat/1-x"}}' | bash "$hook")"
[ -z "$out" ] || { echo "  a short-lived push gave output: $out"; fails=$((fails + 1)); }
out="$(jq -nc --arg c "$tmp/projdev" --arg tp "$word_t" '{tool_name: "Bash", cwd: $c, transcript_path: $tp, tool_input: {command: "git push origin develop"}}' | bash "$hook")"
[ -z "$out" ] || { echo "  the dev exception gave output (it must stay silent, never allow): $out"; fails=$((fails + 1)); }
out="$(jq -nc --arg c "$P" '{tool_name: "Bash", cwd: $c, tool_input: {command: "git push origin main"}}' | bash "$hook")"
[ "$(jq -r '.hookSpecificOutput.hookEventName' <<<"$out")" = PreToolUse ] || { echo "  hookEventName wrong: $out"; fails=$((fails + 1)); }
[ "$(jq -r '.hookSpecificOutput.permissionDecision' <<<"$out")" = deny ] || { echo "  permissionDecision is not deny: $out"; fails=$((fails + 1)); }

# --- The log: one JSON line per deny, nothing for silence. ---
rm -rf "$tmp/state"
silent "$P" "$plain_t" 'git push origin feat/1-x'
silent "$tmp/projdev" "$word_t" 'git push origin develop'
[ ! -e "$AGENT_KIT_PUSH_GUARD_LOG" ] || { echo "  silence wrote the log"; fails=$((fails + 1)); }
denies "$P/" "$plain_t" 'git push origin main'
[ "$(wc -l <"$AGENT_KIT_PUSH_GUARD_LOG" 2>/dev/null | tr -d ' ')" = 1 ] || { echo "  want one log line after one deny"; fails=$((fails + 1)); }
tail -1 "$AGENT_KIT_PUSH_GUARD_LOG" | jq -e --arg c "$P/" '.cwd == $c and .command == "git push origin main" and .branch == "main" and (.ts | length) > 0' >/dev/null 2>&1 ||
  { echo "  log line wrong: $(tail -1 "$AGENT_KIT_PUSH_GUARD_LOG" 2>/dev/null)"; fails=$((fails + 1)); }
denies "$P" "$plain_t" 'git push origin $X'
[ "$(wc -l <"$AGENT_KIT_PUSH_GUARD_LOG" | tr -d ' ')" = "$LOG_LINES_AFTER_TWO_DENIES" ] || { echo "  want two log lines after two denies"; fails=$((fails + 1)); }
out="$(jq -nc --arg c "$P" '{tool_name: "Bash", cwd: $c, tool_input: {command: "git push origin main"}}' | env -u AGENT_KIT_PUSH_GUARD_LOG bash "$hook")"
[ -s "$HOME/.local/state/agent-kit/push-guard.jsonl" ] || { echo "  no default log at ~/.local/state/agent-kit/push-guard.jsonl"; fails=$((fails + 1)); }
: >"$tmp/notadir"
got="$(jq -nc --arg c "$P" '{tool_name: "Bash", cwd: $c, tool_input: {command: "git push origin main"}}' \
  | AGENT_KIT_PUSH_GUARD_LOG="$tmp/notadir/x/log.jsonl" bash "$hook" 2>/dev/null)"
[ "$(jq -r '.hookSpecificOutput.permissionDecision' <<<"$got" 2>/dev/null)" = deny ] || { echo "  an unwritable log lost the deny: '$got'"; fails=$((fails + 1)); }

# --- After "merge #N" the dev branch push carries item N only. ---
readonly NAMED=5 LANDING=6 KEY_NO=42
clone items5 develop; clone itemsmix develop; clone itemsnone develop; clone itemsempty develop; clone itemskey develop
for r in items5 itemsmix itemsnone itemsempty itemskey; do echo "$adapter" >"$tmp/$r/agent-kit.json"; done
landed() { git -C "$tmp/$1" commit -q --allow-empty -m "feat: x" ${2:+-m "Refs: $2"}; }   # landed CLONE [ID]
landed items5 "#${NAMED}"
landed itemsmix "#${NAMED}"; landed itemsmix "#${LANDING}"
landed itemsnone
landed itemskey ENG-${KEY_NO}; landed itemskey
named_t="$tmp/named.jsonl"
with() { human "$1" >"$named_t"; }
push='git push origin develop'
with "merge #${NAMED}"
silent "$tmp/items5" "$named_t" "$push"
silent "$tmp/items5" "$named_t" 'git push'
silent "$P" "$named_t" "cd $tmp/items5 && $push"
denies "$tmp/itemsmix" "$named_t" "$push"
denies "$tmp/itemsnone" "$named_t" "$push"
denies "$tmp/itemsempty" "$named_t" "$push"
denies "$tmp/itemskey" "$named_t" "$push"
says "$tmp/itemsmix" "$named_t" "$push" 'push-guard:' "names item ${NAMED}" "${LANDING}"
denies "$tmp/items5" "$named_t" "git merge feat/2-y && $push"
denies "$tmp/items5" "$named_t" "git commit --allow-empty -m y && $push"
denies "$tmp/items5" "$named_t" "$push && cd $tmp/itemsmix && $push"
with "merge #${LANDING}"
denies "$tmp/items5" "$named_t" "$push"
denies "$tmp/items5" "$named_t" 'git push origin HEAD:develop'
with "merge ENG-${KEY_NO}"
silent "$tmp/itemskey" "$named_t" "$push"
with "merge #${NAMED}. merge #${LANDING}"
silent "$tmp/itemsmix" "$named_t" "$push"
with "ship #${LANDING} to develop"
denies "$tmp/items5" "$named_t" "$push"
for r in items5 itemsmix itemsnone itemsempty; do silent "$tmp/$r" "$word_t" "$push"; done

# After a named item the line may hold only literal `cd`s and the one push.
with "merge #${NAMED}"
git -C "$tmp/items5" branch -q "feat/${LANDING}-x" origin/develop
git -C "$tmp/items5" config alias.m merge
W="$tmp/items5"; other="feat/${LANDING}-x"
for c in "git fetch . $other:develop && $push" "git checkout -B develop $other && $push" "git switch -C develop $other && $push" \
  "git worktree add -B develop $tmp/wtx $other && $push" "git m $other && $push" "git update-ref refs/heads/develop $other; $push" \
  "git push . $other:refs/remotes/origin/develop && $push" "eval \"git merge $other\"; $push" "gh pr checkout ${LANDING} && $push" \
  "git status && $push" "$push | tail -1" "$push >out.txt" "env -C $W $push" "GIT_DIR=$W/.git $push" "bash -c '$push'" "time $push" \
  "git -c core.sshCommand=x push origin develop" "git push --receive-pack=x origin develop" "cd ../items5 && $push" \
  "git push origin develop \$(git m $other)" "cd \$W && $push"; do
  denies "$W" "$named_t" "$c"
done
for c in "$push" "git push -u origin develop" "git push -q origin develop 2>&1" "git push origin develop >/dev/null" "cd $W && $push" \
  "git -C $W push origin develop" "git --no-pager push origin develop # item $NAMED"; do
  silent "$W" "$named_t" "$c"
done
silent "$W" "$word_t" "git status && $push"
says "$W" "$named_t" "git status && $push" "names item ${NAMED}" 'on its own'
# A push behind `env -C` is still a push.
denies "$P" "$plain_t" "env -C $tmp/onmain git push"
denies "$P" "$plain_t" "env -S 'git push origin main'"
denies "$P" "$plain_t" "git commit -m \"\$(cat <<'EOF'${nl}don't (stop${nl}EOF${nl})\" && git push origin main"
silent "$P" "$plain_t" "git commit -m \"\$(cat <<'EOF'${nl}don't (stop${nl}EOF${nl})\" && git push origin feat/1-x"

# env's clustered flags and more wrappers.
for c in "env -iC $tmp/onmain git push" "env -iC$tmp/onmain git push" "env -iS 'git push origin main'" \
  "env -iu X git push origin main" "/usr/bin/env git push origin main" "caffeinate -i git push origin main" \
  "script -F log git push origin main" "timeout --signal KILL 5 git push origin main" "timeout --kill-after 9 5 git push origin main" \
  "arch -x86_64 git push origin main" "flock /tmp/l git push origin main" "script -q /dev/null git push origin main" \
  "script -qc 'git push origin main' /dev/null"; do
  denies "$P" "$plain_t" "$c"
done
for c in "env -iC $tmp/onmain git status" "env -iC $tmp/plain git push" "caffeinate -i git push origin feat/1-x" \
  "env -iu X git push origin feat/1-x" "caffeinate -i echo git push origin main"; do
  silent "$P" "$plain_t" "$c"
done

# --- The folder the push runs in decides the project: cwd outside any kit project. ---
clone integproj integ; echo '{"environments": {"dev": {"branch": "integ"}}}' >"$tmp/integproj/agent-kit.json"
for c in "cd $tmp/proj && git push origin main" "cd $tmp/proj && git push origin qa-env" "cd $tmp/integproj && git push origin integ" \
  "cd $tmp/integproj && git push" "pushd $tmp/integproj && git push origin integ" "(cd $tmp/integproj && git push origin integ)" \
  "env -C $tmp/integproj git push origin integ" "eval 'cd $tmp/integproj' && git push origin integ" "bash -c 'cd $tmp/integproj && git push origin integ'"; do
  denies "$tmp/nogit" "$plain_t" "$c"
done
# The project's own dev branch is pushed after the owner's word, from outside too.
silent "$tmp/nogit" "$word_t" "cd $tmp/integproj && git push origin integ"
silent "$tmp/nogit" "$word_t" "cd $tmp/projdev && git push origin develop"
denies "$tmp/nogit" "$plain_t" "cd $tmp/projdev && git push origin develop"
silent "$tmp/nogit" "$plain_t" "cd $tmp/integproj && git push origin feat/1-x"

# --- The cheap test reads words the way the shell does. ---
for c in "git pu''sh origin main" 'git p\ush origin main' "git pu\\${nl}sh origin main" 'git "pu"sh origin main'; do
  denies "$P" "$plain_t" "$c"
done

# --- Review findings: wrappers, and a session folder that is gone or none. ---
for c in 'mise exec -- git push origin main' 'with-secret T=i -- git push origin main' 'op run -- git push origin main' \
  'direnv exec . git push origin main' "mise -C $tmp/onmain x -- git push" "mise x -C $tmp/onmain -- git push" 'mise x -c "git push origin main"' \
  'npx -y git push origin main' 'xcrun git push origin main'; do
  denies "$P" "$plain_t" "$c"
done
for c in 'mise exec -- git push origin feat/1-x' "echo 'mise exec -- git push origin main'" 'mise exec -- git log --grep push'; do
  silent "$P" "$plain_t" "$c"
done
gone="$tmp/was-here"
for c in 'git push origin main' 'git push' "cd $tmp/onmain && git push"; do
  denies "$gone" "$plain_t" "$c"
  denies "" "$plain_t" "$c"
done
for c in 'git push origin feat/1-x' 'git status' 'grep push notes'; do
  silent "$gone" "$plain_t" "$c"
  silent "" "$plain_t" "$c"
done
# A long payload is read by the full check.
pad=x; while [ "${#pad}" -lt "$LONG_PAD_CHARS" ]; do pad="$pad$pad"; done
denies "$P" "$plain_t" "echo $pad; git push origin main"
silent "$P" "$plain_t" "echo $pad; git push origin feat/1-x"

# --- A harmless command starts no program: in a kit project, outside one, and in a linked worktree. ---
readonly STARTED_LOG="$tmp/started.log"
watch="$tmp/watch"; mkdir -p "$watch"
for p in jq git perl cat dirname basename sed awk grep tr cut head date mktemp sleep ps mkdir; do
  printf '#!/bin/sh\necho "%s" >>"%s"\nexit 0\n' "$p" "$STARTED_LOG" >"$watch/$p"; chmod +x "$watch/$p"
done
kitp="$tmp/kitp"; git init -q -b main "$kitp"; git -C "$kitp" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m init
echo '{"land": "just ship --to dev"}' >"$kitp/agent-kit.json"
git -C "$kitp" worktree add -q -b feat/8-w "$tmp/kitlw"; mkdir -p "$tmp/plaindir"
payload() { jq -nc --arg c "$1" --arg cmd "$2" '{tool_name: "Bash", cwd: $c, tool_input: {command: $cmd, description: "push nothing"}}'; }
for d in "$kitp" "$tmp/plaindir" "$tmp/kitlw"; do
  for c in 'git status --short' 'ls -la' 'npm test' 'git commit -m "fix: the typo"' "cd $kitp && git log --oneline" 'git fetch origin' 'pkill node' './land.sh'; do
    in="$(payload "$d" "$c")"
    : >"$STARTED_LOG"
    out="$(PATH="$watch:$PATH" bash "$hook" <<<"$in" 2>&1)"; rc=$?
    { [ "$rc" = 0 ] && [ -z "$out" ] && [ ! -s "$STARTED_LOG" ]; } || { echo "  harmless '$c' in $d: rc=$rc out='$out' started: $(tr '\n' ' ' <"$STARTED_LOG")"; fails=$((fails + 1)); }
  done
done

# --- A check that is too slow or breaks off is a deny, made without the programs that failed; nothing is left running. ---
readonly STUB_SLEEP_S=40 SHORT_DEADLINE_S=8 GONE_TRIES=20 GONE_PAUSE_S=0.1
# Values that are no shorter deadline: none of them may turn the deny into silence.
readonly -a ODD_DEADLINES=(0 -5 abc 999999999999999999999 '' 1)
readonly EXIT_STUB_ERROR=1
pids="$tmp/stub.pids"
slow_stub() {   # slow_stub DIR PROGRAM
  mkdir -p "$1"; printf '#!/bin/sh\necho $$ >>"%s"\nexec sleep %s\n' "$pids" "$STUB_SLEEP_S" >"$1/$2"; chmod +x "$1/$2"
}
gone() {   # every stand-in that started has ended
  local pid i
  while IFS= read -r pid; do
    for ((i = 0; i < GONE_TRIES; i++)); do kill -0 "$pid" 2>/dev/null || break; sleep "$GONE_PAUSE_S"; done
    ! kill -0 "$pid" 2>/dev/null || { echo "  process $pid of the check is still running"; fails=$((fails + 1)); kill "$pid"; }
  done <"$pids"
}
verdict() { jq -r '.hookSpecificOutput.permissionDecision' <<<"$1" 2>/dev/null; }
why() { jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$1" 2>/dev/null; }
in="$(payload "$kitp" 'git push origin main')"
for p in jq perl git; do
  : >"$pids"; slow_stub "$tmp/slow-$p" "$p"
  out="$(PATH="$tmp/slow-$p:$PATH" AGENT_KIT_GUARD_DEADLINE="$SHORT_DEADLINE_S" bash "$hook" <<<"$in" 2>/dev/null)"; rc=$?
  { [ "$rc" = 0 ] && [ "$(verdict "$out")" = deny ]; } || { echo "  slow $p: want a deny with exit 0, got $rc '$out'"; fails=$((fails + 1)); }
  case "$(why "$out")" in *"too slow"*"by itself"*) ;; *) echo "  slow $p: the reason does not say the machine was too slow and to run it by itself: $out"; fails=$((fails + 1)) ;; esac
  [ -s "$pids" ] || { echo "  slow $p: the stand-in never started"; fails=$((fails + 1)); }
  gone
  for code in "$EXIT_STUB_ERROR" "$EXIT_JQ_MISSING"; do
    mkdir -p "$tmp/broke-$p-$code"; printf '#!/bin/sh\nexit %s\n' "$code" >"$tmp/broke-$p-$code/$p"; chmod +x "$tmp/broke-$p-$code/$p"
    out="$(PATH="$tmp/broke-$p-$code:$PATH" bash "$hook" <<<"$in" 2>/dev/null)"; rc=$?
    { [ "$rc" = 0 ] && [ "$(verdict "$out")" = deny ]; } || { echo "  broken $p (exit $code): want a deny with exit 0, got $rc '$out'"; fails=$((fails + 1)); }
    case "$(why "$out")" in *"broke off"*"by itself"*) ;; *) echo "  broken $p (exit $code): the reason does not say the check broke off: $out"; fails=$((fails + 1)) ;; esac
    out="$(PATH="$tmp/broke-$p-$code:$PATH" bash "$hook" <<<"$(payload "$kitp" 'git status')" 2>&1)"
    [ -z "$out" ] || { echo "  broken $p, a harmless command: want silence, got '$out'"; fails=$((fails + 1)); }
  done
done
for v in "${ODD_DEADLINES[@]}"; do
  out="$(AGENT_KIT_GUARD_DEADLINE="$v" bash "$hook" <<<"$in" 2>/dev/null)"
  [ "$(verdict "$out")" = deny ] || { echo "  AGENT_KIT_GUARD_DEADLINE='$v' lost the deny: '$out'"; fails=$((fails + 1)); }
done

# --- The owner's machine settings: push_guard_off_in. ---
# A plain line (literal `cd`s and `git [-C PATH] push`, nothing else) whose pushes all run in listed repositories passes
# with no output and no log line. Every other line is judged as without the key.
# Every `denies` here targets a long-lived branch, so it also holds without the key.
SETTINGS="$HOME/.config/agent-kit/settings.json"; mkdir -p "$(dirname "$SETTINGS")"
listing() { jq -nc '{push_guard_off_in: $ARGS.positional}' --args "$@"; }
list() { listing "$@" >"$SETTINGS"; }
log_lines() { if [ -f "$AGENT_KIT_PUSH_GUARD_LOG" ]; then wc -l <"$AGENT_KIT_PUSH_GUARD_LOG" | tr -d ' '; else echo 0; fi; }
quiet() {   # quiet CWD COMMAND: no output at all (never "allow") and no log line
  local before out; before="$(log_lines)"
  out="$(jq -nc --arg c "$1" --arg tp "$plain_t" --arg cmd "$2" '{tool_name: "Bash", cwd: $c, transcript_path: $tp, tool_input: {command: $cmd}}' | bash "$hook")"
  [ -z "$out" ] || { echo "  want silence for '$2' in $1 (listed), got: $out"; fails=$((fails + 1)); }
  [ "$(log_lines)" = "$before" ] || { echo "  a passing push wrote a log line: $2"; fails=$((fails + 1)); }
}
guarded() { denies "$1" "$plain_t" "$2"; }   # guarded CWD COMMAND
full_reason() { reason "$1" "$plain_t" "$2"; }
no_key_names() {   # no_key_names REASON: names neither the key nor any JSON
  case "$1" in *push_guard_off_in* | *'{'* | *'['* | *'settings.json'*'":'*) echo "  the deny reason names the key or shows JSON: $1"; fails=$((fails + 1)) ;; esac
}

clone listed main
L="$tmp/listed"; U="$tmp/onmain"; mkdir -p "$L/sub"
git -C "$L" worktree add -q -b release/wt "$tmp/listed-wt"
git -C "$L" worktree add -q -b release/in "$L/.worktrees/in"
ln -s "$L" "$tmp/listed-link"; ln -s "$U" "$tmp/unlisted-link"

# No file and a file without the key answer alike, byte for byte.
rm -f "$SETTINGS"; today="$(full_reason "$L" 'git push origin main')"
printf '{"remove_finished_worktrees": "all"}\n' >"$SETTINGS"
[ -n "$today" ] && [ "$(full_reason "$L" 'git push origin main')" = "$today" ] ||
  { echo "  a settings file without the key changes the deny"; fails=$((fails + 1)); }
silent "$L" "$plain_t" 'git push origin feat/1-x'

# A1 and A4: every kind of push passes in a listed repo.
list "$L"
for c in 'git push origin main' 'git push' 'git push origin HEAD' 'git push -f origin main' 'git push --force origin develop' \
  'git push --force-with-lease origin main' 'git push origin +main' 'git push --mirror origin' 'git push --delete origin main' \
  'git push origin :develop' 'git push --all origin' 'git push --prune origin'; do
  quiet "$L" "$c"
done
for c in 'git push origin $BRANCH' 'git push $REMOTE main' 'echo main | xargs git push origin'; do   # not a plain line
  guarded "$L" "$c"
done
# The push decides, not the session folder: an unlisted session and a folder outside any repo.
for c in "cd $L && git push origin main" "git -C $L push origin main" "cd $L/sub && git push origin main"; do
  quiet "$U" "$c"
  quiet "$tmp/nogit" "$c"
done
for c in "git --git-dir=$L/.git push origin main" "git --git-dir $L/.git push origin main" "env -C $L git push origin main" \
  "(cd $L && git push origin main)" "bash -c 'cd $L && git push origin main'" "bash -c 'git -C $L push --force origin main'"; do
  guarded "$U" "$c"
  guarded "$tmp/nogit" "$c"
done
# And a listed session does not open an unlisted repo.
for c in "git -C $U push origin main" "cd $U && git push origin main" "cd $U; git push" "git --git-dir=$U/.git push origin main" \
  "env -C $U git push origin main" "(cd $U && git push origin main)" "bash -c 'cd $U && git push origin main'"; do
  guarded "$L" "$c"
done
# Both in one line, either order: judged as without the key, so denied for the first long-lived push.
c="git -C $L push origin develop && git -C $U push origin main"
guarded "$L" "$c"
says "$L" "$plain_t" "$c" 'would update develop'
c="git -C $U push origin main && git -C $L push origin develop"
guarded "$L" "$c"
says "$L" "$plain_t" "$c" 'would update main'

# Linked worktrees: the entry stands for the whole repository, whichever of its folders it names.
quiet "$tmp/listed-wt" 'git push origin main'
quiet "$tmp/listed-wt" 'git push origin release/wt'
quiet "$L/.worktrees/in" 'git push origin main'
quiet "$U" "git -C $tmp/listed-wt push origin main"
list "$tmp/listed-wt"
quiet "$L" 'git push origin main'
quiet "$L/.worktrees/in" 'git push origin main'
guarded "$U" 'git push origin main'

# Symlinks, on the entry's side and on the push's side.
list "$tmp/listed-link"
quiet "$L" 'git push origin main'
quiet "$tmp/listed-link" 'git push origin main'
list "$L"
quiet "$tmp/listed-link" 'git push origin main'
quiet "$U" "cd $tmp/listed-link && git push origin main"
quiet "$U" "git -C $tmp/listed-link push origin main"
guarded "$L" "cd $tmp/unlisted-link && git push origin main"
guarded "$L" "git -C $tmp/unlisted-link push origin main"

# AGENT_KIT_SETTINGS names another file, and then the default one is not read.
listing "$L" >"$tmp/elsewhere.json"; rm -f "$SETTINGS"
AGENT_KIT_SETTINGS="$tmp/elsewhere.json" quiet "$L" 'git push origin main'
list "$L"
AGENT_KIT_SETTINGS="$tmp/nowhere.json" guarded "$L" 'git push origin main'

# The ~/ form.
mkdir -p "$HOME/group"; clone home/homerepo main
# shellcheck disable=SC2088  # the tilde stays as written
list '~/homerepo'
quiet "$HOME/homerepo" 'git push origin main'
quiet "$U" 'cd ~/homerepo && git push origin main'
for c in 'cd $HOME/homerepo; git push origin main' 'cd "$HOME/homerepo" && git push origin main'; do
  guarded "$U" "$c"
done
guarded "$U" 'git push origin main'

# A2: a bad entry opens nothing, and the good one next to it still counts.
group="$tmp/group"; mkdir -p "$group/plainfolder"; git init -q "$group/a"; mkdir -p "$group/a/deep"
bad_entry() {   # bad_entry ENTRY-AS-JSON CWD
  jq -nc --argjson bad "$1" --arg good "$HOME/homerepo" '{push_guard_off_in: [$bad, $good]}' >"$SETTINGS"
  guarded "$2" 'git push origin main'
  quiet "$HOME/homerepo" 'git push origin main'
}
bad_string() { bad_entry "$(jq -nc --arg e "$1" '$e')" "$2"; }
for e in "$NOT_A_STRING" null true '{}' "$(jq -nc --arg p "$L" '[$p]')"; do bad_entry "$e" "$L"; done
bad_string '' "$L"
here_was="$PWD"; cd "$tmp" || exit 1   # a relative entry that would resolve from the hook's own folder
bad_string 'listed' "$L"
bad_string './listed' "$L"
cd "$here_was" || exit 1
bad_string "$tmp/does-not-exist" "$L"
bad_string "$group/plainfolder" "$group/plainfolder"
bad_string "$group/a/deep" "$group/a"
bad_string "$L/sub" "$L"
bad_string "$L/.git" "$L"
bad_string "$group" "$group/a"
bad_string / "$L"
# The home folder and every folder above it, also when it is a git repo.
above="$tmp/above"; git init -q "$above"; git init -q "$above/me"
# shellcheck disable=SC2088  # the tilde stays as written
for e in "$above/me" "$above" "~/" "$above/me/"; do
  listing "$e" "$L" >"$tmp/above.json"
  HOME="$above/me" AGENT_KIT_SETTINGS="$tmp/above.json" quiet "$L" 'git push origin main'
  HOME="$above/me" AGENT_KIT_SETTINGS="$tmp/above.json" guarded "$above/me" 'git push origin main'
  HOME="$above/me" AGENT_KIT_SETTINGS="$tmp/above.json" guarded "$above" 'git push origin main'
done

# A2: a file that cannot be used opens nothing.
for body in 'not json' '{"push_guard_off_in": ["' "$(jq -nc --arg p "$L" '[$p]')" "$(jq -nc --arg p "$L" '$p')" \
  "$(jq -nc --arg p "$L" '{push_guard_off_in: $p}')" "$(jq -nc --arg p "$L" '{push_guard_off_in: {($p): true}}')" ''; do
  printf '%s\n' "$body" >"$SETTINGS"
  guarded "$L" 'git push origin main'
  silent "$L" "$plain_t" 'git push origin feat/1-x'
done
list "$L"; chmod 000 "$SETTINGS"
[ -r "$SETTINGS" ] || guarded "$L" 'git push origin main'   # root reads it anyway
chmod u+rw "$SETTINGS"
AGENT_KIT_SETTINGS="$group" guarded "$L" 'git push origin main'

# A2: entries are resolved without git's own variables, so GIT_DIR cannot turn an entry into another repository.
list "$group/plainfolder"
GIT_DIR="$L/.git" guarded "$group/plainfolder" 'git push origin main'
list "$L"
GIT_DIR="$U/.git" guarded "$L" 'git push origin main'
GIT_COMMON_DIR="$U/.git" guarded "$U" 'git push origin main'

# A3: a key in the project's agent-kit.json does nothing.
rm -f "$SETTINGS"; listing "$L" >"$L/agent-kit.json"
guarded "$L" 'git push origin main'
rm -f "$L/agent-kit.json"
# A settings file a commit could change opens nothing: inside the pushed repo or the session's repo, any worktree of either.
for f in "$L/machine.json" "$tmp/listed-wt/machine.json"; do
  listing "$L" >"$f"
  AGENT_KIT_SETTINGS="$f" guarded "$L" 'git push origin main'
  AGENT_KIT_SETTINGS="$f" guarded "$U" "git -C $L push origin main"
  rm -f "$f"
done
git -C "$U" worktree add -q -b feat/286-u "$tmp/unlisted-wt"
for f in "$U/machine.json" "$tmp/unlisted-wt/machine.json"; do
  listing "$L" >"$f"
  AGENT_KIT_SETTINGS="$f" guarded "$U" "git -C $L push origin main"
  AGENT_KIT_SETTINGS="$f" guarded "$U" "cd $L && git push origin main"
  AGENT_KIT_SETTINGS="$f" quiet "$tmp/nogit" "git -C $L push origin main"   # neither pushed nor session repo holds it
  rm -f "$f"
done
# By real path: a link from outside into the repo opens nothing, a link in the repo to a file outside works.
listing "$L" >"$L/machine.json"; ln -s "$L/machine.json" "$tmp/link-in.json"
AGENT_KIT_SETTINGS="$tmp/link-in.json" guarded "$L" 'git push origin main'
rm -f "$L/machine.json" "$tmp/link-in.json"
listing "$L" >"$tmp/outside.json"; ln -s "$tmp/outside.json" "$L/link-out.json"
AGENT_KIT_SETTINGS="$L/link-out.json" quiet "$L" 'git push origin main'
rm -f "$L/link-out.json"

# Ordinary lines in a listed session: only the plain ones pass.
list "$L" "$HOME/homerepo"
for c in 'cd ./sub && git push origin main' 'git push --recurse-submodules=no origin main'; do quiet "$L" "$c"; done
for c in 'git add -A && git commit -m "x" && git push origin main' 'git status; git push origin main' "git fetch${nl}git push origin main" \
  "git commit -m \"\$(cat <<'EOF'${nl}fix: don't (stop${nl}EOF${nl})\" && git push origin main" \
  "git commit -F - <<'EOF'${nl}fix: say it${nl}EOF${nl}git push origin main" \
  'git push origin main 2>&1 | tail -1' 'git push origin main && git status' \
  'git push --recurse-submodules=check origin main' 'git -c submodule.recurse=false push origin main'; do
  guarded "$L" "$c"
done
for c in "cd $L && git push origin main" "cd $L; git push origin main" "cd $L${nl}git push origin main"; do
  quiet "$U" "$c"
done
for c in "true && cd $L && git push origin main" "pushd $L && git push origin main" "git status; cd $L && git push"; do
  guarded "$U" "$c"
done
quiet "$tmp" 'cd ./listed && git push origin main'

# A5: a cd the hook cannot be sure of keeps the guard on, from an unlisted session going in ...
for c in "D=$L; cd \"\$D\" && git push origin main" "cd \$(echo $L) && git push origin main" "cd \`echo $L\`; git push origin main" \
  'cd - && git push origin main' "cd $L/sub/.. && git push origin main" "cd $L/nope; git push origin main" \
  "true || cd $L; git push origin main" "false || cd $L && git push origin main" "cd $L | cat; git push origin main" \
  "echo x | cd $L; git push origin main" "cd $L & git push origin main" "true && cd $L; git push origin main" \
  "true && cd $L${nl}git push origin main" "if true; then cd $L; fi; git push origin main" \
  "while false; do cd $L; done; git push origin main" "until true; do cd $L; done; git push origin main" \
  "for i in 1; do cd $L; done; git push origin main" "case x in x) cd $L ;; esac; git push origin main" \
  "f() { cd $L; }; git push origin main" "function f { cd $L; }; git push origin main" \
  "cd $L; popd; git push origin main" "eval true; cd $L && git push origin main" "source /dev/null; cd $L && git push origin main" \
  ". /dev/null; cd $L && git push origin main" "alias g=git; cd $L && git push origin main" "trap 'cd $U' DEBUG; cd $L && git push origin main" \
  "builtin cd $L; git push origin main" "chdir $L; git push origin main" "\$MOVE; cd $L && git push origin main" \
  "cd $L && sudo git push origin main" "CDPATH=$tmp; cd $L && git push origin main" "HOME=$tmp; cd $L && git push origin main"; do
  guarded "$U" "$c"
done
guarded "$tmp" 'cd listed && git push origin main'   # a bare name: CDPATH may send it elsewhere
guarded "$L" 'cd .. && git push origin main'
# ... and from a listed session going out, where a wrong reader would open an unlisted push.
for c in "D=$U; cd \"\$D\" && git push origin main" "cd \$(echo $U) && git push origin main" 'cd - && git push origin main' \
  "cd ../onmain && git push origin main" 'cd onmain && git push origin main' "cd $tmp/later; git push origin main" \
  "git clone -q $remote $tmp/later && cd $tmp/later && git push origin main" \
  "false || cd $U; git push origin main" "echo x | cd $U; git push origin main" "cd $U | cat; git push origin main" \
  "cd $U & git push origin main" "false && cd $U; git push origin main" "true && cd $U; git push origin main" \
  "if true; then cd $U; fi; git push origin main" "while true; do cd $U; break; done; git push origin main" \
  "for i in 1; do cd $U; done; git push origin main" "case x in x) cd $U ;; esac; git push origin main" \
  "for i in 1 2; do git push origin main; cd $U; done" "f() { cd $U; }; f; git push origin main" "function f { cd $U; }; f; git push origin main" \
  "pushd $U; popd; git push origin main" "eval 'cd $U'; git push origin main" "source $tmp/move.sh; git push origin main" \
  ". $tmp/move.sh; git push origin main" "alias go='cd $U'${nl}go${nl}git push origin main" "trap 'cd $U' DEBUG; git push origin main" \
  "builtin cd $U; git push origin main" "chdir $U; git push origin main" "\$MOVE $U; git push origin main" 'sudo git push origin main' \
  "GIT_DIR=$U/.git git push origin main" "export GIT_DIR=$U/.git; git push origin main" "GIT_COMMON_DIR=$U/.git git push origin main" \
  "GIT_WORK_TREE=$U git push origin main" "GIT_CEILING_DIRECTORIES=$tmp git push origin main" \
  "GIT_DISCOVERY_ACROSS_FILESYSTEM=1 git push origin main" "HOME=$tmp git push origin main" "CDPATH=$tmp git push origin main"; do
  guarded "$L" "$c"
done

# The push that also pushes submodules is another repository's push too.
for c in 'git push --recurse-submodules=on-demand origin main' 'git push --recurse-submodules=only origin main' \
  'git -c push.recurseSubmodules=on-demand push origin main' 'git -c push.recurseSubmodules=only push origin main' \
  'git -c submodule.recurse=true push origin main'; do
  guarded "$L" "$c"
done
for k in push.recurseSubmodules:on-demand submodule.recurse:true; do
  git -C "$L" config "${k%:*}" "${k#*:}"
  guarded "$L" 'git push origin main'
  git -C "$L" config --unset "${k%:*}"
done

# A submodule, a nested repo and another repo's worktree inside a listed repo are other repositories.
git -C "$L" -c protocol.file.allow=always submodule add -q "$remote" subm >/dev/null 2>&1 || { echo "  fixture: submodule add failed"; fails=$((fails + 1)); }
git init -q "$L/nested"; git -C "$U" worktree add -q -b feat/286-n "$L/otherwt"
quiet "$L" 'git push origin main'
for d in subm nested otherwt; do
  guarded "$L/$d" 'git push origin main'
  guarded "$L" "cd $L/$d && git push origin main"
  guarded "$L" "git -C $d push origin main"
done

# session_cwd: a wrapper whose call names its own folder gives the session's folder apart. A settings file in that
# repository opens nothing, and so does a value that is no existing folder.
in_session() {   # in_session SESSION-JSON: push main from the listed repository, with that session_cwd
  jq -nc --arg c "$L" --argjson s "$1" '{tool_name: "Bash", cwd: $c, session_cwd: $s, tool_input: {command: "git push origin main"}}' | bash "$hook"
}
listing "$L" >"$U/machine.json"
got="$(AGENT_KIT_SETTINGS="$U/machine.json" in_session "$(jq -nc --arg d "$U" '$d')")"
[ "$(verdict "$got")" = deny ] || { echo "  session_cwd holding the settings file: want deny, got '$got'"; fails=$((fails + 1)); }
rm -f "$U/machine.json"; list "$L"
for s in '""' 'null' "$(jq -nc --arg d "$tmp/gone" '$d')" '"."'; do
  got="$(in_session "$s")"
  [ "$(verdict "$got")" = deny ] || { echo "  session_cwd $s: want deny, got '$got'"; fails=$((fails + 1)); }
done
got="$(in_session "$(jq -nc --arg d "$U" '$d')")"
[ -z "$got" ] || { echo "  session_cwd outside the settings file: want silence, got '$got'"; fails=$((fails + 1)); }

# A6: the reason names neither the key nor JSON; if it speaks of the settings, it says they are the owner's.
r="$(full_reason "$U" 'git push origin main')"; no_key_names "$r"
case "$r" in
  *'machine settings'*) case "$r" in *[Oo]wner*) ;; *) echo "  the reason speaks of machine settings and not of the owner: $r"; fails=$((fails + 1)) ;; esac ;;
esac
# A listed repo the hook is not certain of: the reason gives the form that works.
for c in "true && cd $L; git push origin main" "if true; then cd $L; fi; git push origin main"; do
  r="$(full_reason "$U" "$c")"; no_key_names "$r"
  case "$r" in *'git -C '*) ;; *) echo "  reason for uncertain '$c' lacks the git -C form: $r"; fails=$((fails + 1)) ;; esac
done

guarded "$U" "cd $L; popd; git push origin main"

# A line that can make a folder another repository (init, clone, submodule, worktree, --recurse-submodules) holds another
# command than a push, so it stays guarded.
clone super main
git -C "$tmp/super" -c protocol.file.allow=always submodule add -q "$remote" lib >/dev/null 2>&1 &&
  git -C "$tmp/super" commit -qm lib && git -C "$tmp/super" worktree add -q -b release/fresh "$tmp/super-wt" ||
  { echo "  fixture: unfilled submodule failed"; fails=$((fails + 1)); }
mkdir -p "$L/newpkg" "$L/np2"
list "$L" "$tmp/super"
for c in 'git submodule update --init -q && (cd ./lib && git push origin HEAD:main)' \
  'git submodule update --init && git -C lib push origin HEAD:main'; do
  guarded "$tmp/super-wt" "$c"
done
for c in '(cd ./newpkg && git init -q && git commit -q --allow-empty -m x) && git -C newpkg push -f origin main' \
  '(git init -q ./newpkg); git -C newpkg push origin main' \
  "bash -c 'git init -q newpkg' && git -C newpkg push origin main" \
  "(git clone -q $U ./np2) && git -C np2 push origin main" \
  'for i in a b; do git -C newpkg push origin main; git init -q newpkg; done' \
  'git worktree prune && git -C newpkg push origin main' \
  'git pull --recurse-submodules && git -C newpkg push origin main' \
  'git commit -m init && git -C sub push origin main'; do
  guarded "$L" "$c"
done
says "$L" "$plain_t" 'git commit -m init && cd ./sub && git push origin main' 'git -C '
guarded "$tmp/super-wt" 'git submodule update --init && git push origin main'
for c in 'git submodule update --init && git push origin main' 'git init && git push origin main' \
  'git commit -m "init" && git push origin main' 'git fetch --recurse-submodules && git push origin main'; do
  guarded "$L" "$c"
done
guarded "$U" "git init -q $tmp/elsewhere-new && git -C $L push origin main"
guarded "$tmp/listed-wt" 'git worktree list && git push origin main'

# A line that defines a function may give `git` another meaning: no push in it is sure.
for c in "git() { command git -C $U \"\$@\"; }; git push origin main" "git () ( command git -C $U \"\$@\" ); git push origin main" \
  "function git { command git -C $U \"\$@\"; }; git push origin main" "true && git()${nl}{ command git -C $U \"\$@\"; }${nl}git push origin main"; do
  guarded "$L" "$c"
done
guarded "$L" 'files=(); git push origin main'
guarded "$L" 'git commit -m function && git push origin main'

# A wrapper is another command than a push, so no wrapped push is a plain line.
list "$L"
echo 'true' >"$L/x"
for c in 'source ./x && git push origin main' '. ./x; git push origin main' 'builtin true; git push origin main' \
  "coproc cd $U; git push origin main" "coproc cd $U${nl}git push origin main" 'sudo git push origin main' 'doas git push origin main' \
  "mise -C $U exec -- git push origin main" 'mise exec -- git push origin main' "uv run --directory $U git push origin main" \
  'uvx git push origin main' 'npm exec -w pkg -- git push origin main' 'npx -y git push origin main' 'pnpm exec git push origin main' \
  'yarn exec git push origin main' 'bun x git push origin main' 'bunx git push origin main' 'poetry run git push origin main' \
  'bundle exec git push origin main' "direnv exec $U git push origin main" 'op run -- git push origin main' \
  'with-secret T=i -- git push origin main' 'xcrun git push origin main' "watch -n 5 git push origin main" \
  'corepack git push origin main' "env --chd=$U git push origin main" 'env -C "$(echo ../onmain)" git push origin main' \
  'env -C `echo ../onmain` git push origin main' "env -C $U git push origin main"; do
  guarded "$L" "$c"
done
for c in "timeout 60 git push origin main" "gtimeout 60 git push origin main" 'nohup git push origin main' \
  'env X=1 git push origin main' 'env -i X=1 git push origin main' 'env --unset=X git push origin main' 'time git push origin main' \
  'command git push origin main' 'exec git push origin main' "nice -n 5 git push origin main" 'gnice git push origin main' \
  'xargs git push origin main' 'caffeinate -i git push origin main' 'stdbuf -oL git push origin main' \
  "ionice -c 3 git push origin main" 'taskpolicy -b git push origin main' 'arch -x86_64 git push origin main' \
  'setsid git push origin main' 'chronic git push origin main' 'unbuffer git push origin main' 'flock /tmp/l git push origin main' \
  'script -q /dev/null git push origin main' 'noglob git push origin main' 'nocorrect git push origin main' \
  "env -C $L git push origin main" "cd ./sub && timeout 60 git push origin main"; do
  guarded "$L" "$c"
done
for c in "env -C $L git push origin main" "cd $L && timeout 60 git push origin main" "cd $L && nohup git push origin main" \
  "cd $L && env X=1 git push origin main"; do
  guarded "$U" "$c"
done

# A payload longer than the cheap test reads. A session folder that is gone or none opens nothing.
guarded "$L" "echo $pad; git push origin main"
quiet "$L" "git push origin main # $pad"
for d in "$gone" ""; do
  guarded "$d" "git -C $L push origin main"
  guarded "$d" 'git push origin main'
  guarded "$d" 'git -C ./listed push origin main'
done

# A long list stays well under the deadline, and each entry is resolved once, however many folders the line pushes from.
readonly MANY_ENTRIES=40 MANY_LIMIT_S=12
entries=()
for ((i = 0; i < MANY_ENTRIES; i++)); do git init -q "$tmp/many/$i"; entries+=("$tmp/many/$i"); done
list "${entries[@]}" "$L"
real_git="$(command -v git)"; mkdir -p "$tmp/count"
printf '#!/bin/sh\necho "$*" >>"%s"\nexec "%s" "$@"\n' "$tmp/git.log" "$real_git" >"$tmp/count/git"; chmod +x "$tmp/count/git"
started=$SECONDS
PATH="$tmp/count:$PATH" quiet "$U" "git -C $L push origin main; git -C $L/sub push origin main; git -C $tmp/listed-wt push origin main; git -C $L/.worktrees/in push origin main"
[ $((SECONDS - started)) -lt "$MANY_LIMIT_S" ] || { echo "  $MANY_ENTRIES entries took $((SECONDS - started))s"; fails=$((fails + 1)); }
asked="$(grep -cxF -- "-C $tmp/many/0 rev-parse --show-toplevel" "$tmp/git.log")"
[ "$asked" = 1 ] || { echo "  an entry was resolved $asked times in one run"; fails=$((fails + 1)); }
rm -f "$SETTINGS"

# --- The plain-line rule: what must pass, what must not, and what a refusal says. ---
list "$L" "$HOME/homerepo"
# One of each form that passes.
quiet "$L" 'git push origin main'
quiet "$U" "git -C $L push origin main"
# shellcheck disable=SC2088  # the tilde stays as written
quiet "$U" 'git -C ~/homerepo push origin main'
quiet "$U" "cd $L && git push origin main"
quiet "$U" "cd $L; git push origin main"
quiet "$L" "cd ./sub${nl}git push origin main"
quiet "$L" 'git push --force origin main 2>&1'
quiet "$L" 'git push --force origin main >/dev/null'
quiet "$L" 'git push origin main && git push origin --delete x'
quiet "$L" 'git push --recurse-submodules=no origin main'
quiet "$tmp/listed-wt" 'git push origin main'
for c in 'git push origin main  # ship it' "git push origin 'main'" 'git push origin "main"' 'git push --no-recurse-submodules origin main' \
  'git -C sub push origin main' "cd $U && git -C $L push origin main" 'cd ~/homerepo && git push --mirror origin' \
  "git -C $L push origin main; git -C $HOME/homerepo push --all origin${nl}git -C $tmp/listed-wt push origin main"; do
  quiet "$L" "$c"
done

# Refused: a push that reaches another repository, or a line that is not plain. From the listed repository ...
for c in "echo \"$U\" | xargs -I. git -C . push origin main" 'echo x | xargs -I sub git -C sub push origin main' \
  "echo \"$U/.git\" | xargs -I .git git --git-dir .git push origin main" \
  'echo --recurse-submodules=on-demand | xargs git push origin main' \
  "env GIT_\"\"DIR=\"$U/.git\" git push origin main" "export GIT_\"\"DIR=\"$U/.git\"; git push origin main" \
  'git -C sub i""nit && git -C sub push origin main' \
  'git c""onfig push.recurseSubmodules on-demand && git push origin main' \
  'git submodule update --init && git -C sub push origin main' \
  '(git init sub) ; git -C sub push origin main' 'bash -c "git clone X sub"; git -C sub push origin main' \
  "git() { command git -C $U \"\$@\"; }; git push origin main" \
  "ln -sfn $U ./other && git -C other push origin main" "ln -sfn $U/.git ./sub/.git; git -C sub push origin main" \
  "mv sub was && ln -s $U sub && git -C sub push origin main" "mv sub was; git -C sub push origin main" \
  "hash -p $tmp/fake-git git; git push origin main" "PATH=$tmp/bin:\$PATH git push origin main" "PATH=$tmp/bin; git push origin main" \
  "z $U; git push origin main" "$U; git push origin main"; do
  guarded "$L" "$c"
done
# ... from an unlisted one ...
for c in 'cd "$L" || git push origin main' 'cd "$L" || true; git push origin main' 'cd "$L" && false || git push origin main' \
  "cd $L || git push origin main" "cd $L || true; git push origin main" "cd $L && false || git push origin main"; do
  guarded "$U" "$c"
done
# ... and both in one line.
for c in "git -C $L push origin main && git -C $U push origin main" "git -C $U push origin main && git -C $L push origin main"; do
  guarded "$L" "$c"
  guarded "$U" "$c"
done
# Not the plain form: another spelling of git, more than one -C, any other option before push, another joint, redirection,
# expansion, or a ~ that is not an unquoted ~/ (the shell may read it as another folder than git -C would here).
mkdir -p "$L/~root" "$L/~"
for c in '/usr/bin/git push origin main' "git -C $L -C sub push origin main" 'git -C . -C . push origin main' \
  'git --no-pager push origin main' 'git -P push origin main' 'git push origin main &' 'git push origin main || true' \
  '(git push origin main)' '{ git push origin main; }' 'git push origin main >pushed.log' 'git push origin main 2>pushed.log' \
  'x=1; git push origin main' 'git push origin main; echo done' 'git push origin main && true' 'git push origin "$BRANCH"' \
  'git push origin main $(true)' 'git -C "$PWD" push origin main' 'git -C ~root push origin main' "git -C '~root' push origin main" \
  "git -C '~' push origin main" 'git -C ~ push origin main' 'cd ~ && git push origin main'; do
  guarded "$L" "$c"
done

# A --recurse-submodules argument, however git lets it be cut short, keeps the guard on unless it is exactly =no.
for f in '--recu=on-demand' '--recurse=only' '--recurse-sub=on-demand' '--recurse-submodules on-demand' '--recurse-submodules=check' \
  '--recurse-submodules=false' '--recurse-submodules=off' '--recurse-sub=no' '--recurse-submodules no' "'--recurse-submodules=on-demand'" \
  '--recurse-submodules=no --recurse-submodules=on-demand' '--recurse-submodules=on-demand --no-recurse-submodules'; do
  guarded "$L" "git push $f origin main"
  guarded "$L" "git push origin main $f"
done
# The two flags that say no submodules also answer for a config that says otherwise.
git -C "$L" config push.recurseSubmodules on-demand
quiet "$L" 'git push --recurse-submodules=no origin main'
quiet "$L" 'git push --no-recurse-submodules origin main'
guarded "$L" 'git push origin main'
git -C "$L" config --unset push.recurseSubmodules

# A word after an option that may take a value is that value, not a flag: git still pushes the submodules. The flag counts
# only after `push`, a word without a dash, a push flag known to take no value, or --name=value.
readonly -a NO_SUBMODULE_FLAGS=(--no-recurse-submodules --recurse-submodules=no)
readonly -a VALUE_OPTIONS=(-o --push-option --push-o -qo -fqo --repo --rep --receive-pack --rece --exec --ex)
readonly IPV4_SHORT=-4 IPV6_SHORT=-6
readonly -a VALUELESS_FLAGS=(-u --set-upstream -q --quiet -v --verbose --porcelain --no-verify --atomic -f --force
  --force-with-lease --force-if-includes --all --branches --mirror -d --delete --tags --follow-tags -n --dry-run --prune
  --thin --no-thin --progress --no-progress "$IPV4_SHORT" --ipv4 "$IPV6_SHORT" --ipv6 "${NO_SUBMODULE_FLAGS[@]}")
for k in push.recurseSubmodules:on-demand submodule.recurse:true; do
  git -C "$L" config "${k%%:*}" "${k#*:}"
  for f in "${NO_SUBMODULE_FLAGS[@]}"; do
    for o in "${VALUE_OPTIONS[@]}"; do guarded "$L" "git push $o $f origin main"; done
    guarded "$L" "git push -o -- $f origin main"
    quiet "$L" "git push $f origin main"
    quiet "$L" "git push origin main $f"
    for o in "${VALUELESS_FLAGS[@]}" '-o ci.skip' '--push-option=x'; do quiet "$L" "git push $o $f origin main"; done
  done
  git -C "$L" config --unset "${k%%:*}"
done
# Without such a config the value changes nothing ...
quiet "$L" 'git push -o ci.skip origin main'
for f in "${NO_SUBMODULE_FLAGS[@]}"; do quiet "$L" "git push -o $f origin main"; done
# ... but a value that reads as any other --recurse-submodules argument keeps the guard on.
for f in '--recu' '--recurse-submodules=on-demand'; do guarded "$L" "git push -o $f origin main"; done

# The hook's own environment: a GIT_* variable keeps the guard on, even one that points at the listed repository ...
for kv in "GIT_DIR=$L/.git" "GIT_WORK_TREE=$L" "GIT_COMMON_DIR=$L/.git" "GIT_CEILING_DIRECTORIES=$tmp" GIT_DISCOVERY_ACROSS_FILESYSTEM=1 \
  GIT_NAMESPACE=x "GIT_INDEX_FILE=$L/.git/index" "GIT_OBJECT_DIRECTORY=$L/.git/objects" "GIT_EXEC_PATH=$(git --exec-path)" \
  "GIT_TEMPLATE_DIR=$tmp" GIT_ALLOW_PROTOCOL=file GIT_SOMETHING_NEW=1; do
  export "${kv?}"
  guarded "$L" 'git push origin main'
  unset "${kv%%=*}"
done
# ... except the few that cannot move git to another repository.
readonly -a HARMLESS_GIT_ENV=(GIT_EDITOR=true GIT_SEQUENCE_EDITOR=true GIT_PAGER=cat GIT_ASKPASS=true GIT_SSH=ssh GIT_SSH_COMMAND=ssh
  GIT_TERMINAL_PROMPT=0 GIT_OPTIONAL_LOCKS=0 GIT_MERGE_AUTOEDIT=no GIT_AUTHOR_NAME=a GIT_AUTHOR_EMAIL=a@example.invalid
  GIT_COMMITTER_NAME=a GIT_COMMITTER_EMAIL=a@example.invalid GIT_TRACE=0 GIT_TRACE2=0 GIT_TRACE_PACKET=0 GIT_CONFIG_COUNT=0)
export "${HARMLESS_GIT_ENV[@]}"
quiet "$L" 'git push origin main'
unset "${HARMLESS_GIT_ENV[@]%%=*}"
# GIT_CONFIG_* passes because git config reads it, so the submodule check sees what it sets.
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=push.recurseSubmodules GIT_CONFIG_VALUE_0=on-demand
guarded "$L" 'git push origin main'
unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0
# A git alias cannot replace the builtin push.
git -C "$L" config alias.push '!echo the-alias-ran'
case "$(git -C "$L" push --dry-run origin main 2>&1)" in
  *the-alias-ran*) echo "  a git alias replaced the builtin push"; fails=$((fails + 1)) ;;
esac
quiet "$L" 'git push origin main'
git -C "$L" config --unset alias.push

# Without the key, judged the same: a short-lived branch passes in lines that are not plain, in a listed repository too.
for c in 'git add -A && git commit -m "x" && git push origin feat/1-x' 'git status; git push -u origin feat/1-x' \
  'git push origin feat/1-x 2>&1 | tail -1' "timeout 60 git push origin feat/1-x" "bash -c 'git push origin feat/1-x'" \
  'X=1 git push origin feat/1-x' 'git -c push.default=current push origin feat/1-x' 'git --git-dir=.git push origin feat/1-x' \
  '(git push origin feat/1-x) || true' 'echo x; git push origin --delete feat/old'; do
  quiet "$L" "$c"
done

# A refusal that involves an opened repository is the reason given without the key plus a hint at the form that passes.
keyless() {   # keyless CWD TRANSCRIPT COMMAND: the reason with no settings file
  AGENT_KIT_SETTINGS="$tmp/nowhere.json" reason "$1" "$2" "$3"
}
hinted() {   # hinted CWD COMMAND [TRANSCRIPT]
  local t="${3:-$plain_t}" without with hint
  without="$(keyless "$1" "$t" "$2")"; with="$(reason "$1" "$t" "$2")"; no_key_names "$with"
  [ -n "$without" ] || { echo "  want a deny without the key for '$2'"; fails=$((fails + 1)); return; }
  case "$with" in "$without"*) ;; *) echo "  the reason for '$2' is not the keyless one with a hint: $with"; fails=$((fails + 1)); return ;; esac
  hint="${with#"$without"}"
  case "$hint" in *'git -C '*) ;; *) echo "  no hint with the git -C form for '$2' in $1: $with"; fails=$((fails + 1)) ;; esac
  case "$hint" in *[Oo]'nly the owner'*) ;; *) echo "  the hint for '$2' does not say only the owner: $with"; fails=$((fails + 1)) ;; esac
}
unhinted() {   # unhinted CWD COMMAND: no opened repository involved, so byte for byte the keyless reason
  local without with
  without="$(keyless "$1" "$plain_t" "$2")"; with="$(reason "$1" "$plain_t" "$2")"
  [ -n "$without" ] && [ "$with" = "$without" ] || { echo "  want the keyless reason for '$2' in $1, got: $with"; fails=$((fails + 1)); }
}
# The push is in an opened repository.
for c in "git status && git -C $L push origin main" "cd $L && git status && git push origin main" "bash -c 'git -C $L push origin main'"; do
  hinted "$U" "$c"
done
hinted "$L" 'git status && git push origin main'
hinted "$L" "timeout 60 git push origin main"
hinted "$L" 'git push --recurse-submodules=on-demand origin main'
hinted "$L" 'git push origin "$BRANCH"'
# Only the start folder is.
hinted "$L" "git -C $U push origin main"
hinted "$L" "cd $U && git status && git push origin main"
# Neither is.
unhinted "$U" 'git push origin main'
unhinted "$U" 'git status && git push origin main'
unhinted "$U" "git -C $U push origin main"
unhinted "$tmp/nogit" 'git push origin main'
# The refusal that names merge items gets the hint too, and the plain push of an opened repository needs no item.
list "$tmp/itemsmix"
with "merge #${NAMED}"
quiet "$tmp/itemsmix" "$push"
hinted "$tmp/itemsmix" "git status && $push" "$named_t"
rm -f "$SETTINGS"

# --- every way git lets a push option be written. ---
git clone -q "$remote" "$tmp/nolong" && git -C "$tmp/nolong" checkout -q -b feat/9-z && git -C "$tmp/nolong" branch -q -D main
clone localonly; git -C "$tmp/localonly" branch -q -D main; git -C "$tmp/localonly" branch -q staging   # the remote has no staging
for c in 'git push -ofoo origin main' 'git push -fofoo origin main' 'git push -uo foo origin main' \
  'git push origin :' 'git push origin +:' 'git push -f origin :' \
  'git push --del origin main' 'git push --dele origin main' 'git push --mir' 'git push --mir origin' 'git push --al origin' \
  'git push -n --no-dry-run origin main'; do
  denies "$P" "$plain_t" "$c"
done
denies "$tmp/onmain" "$plain_t" 'git push --tags --no-tags origin'
denies "$tmp/nogit" "$plain_t" 'git push origin :'
for c in 'git push -ofoo origin feat/1-x' 'git push -ofoo origin feat/x' 'git push -fofoo origin feat/1-x' 'git push -uo foo origin feat/1-x' \
  'git push --push-opt=ci.skip origin feat/1-x' 'git push --push-o ci.skip origin feat/1-x' 'git push --del origin feat/old' 'git push --dry origin main'; do
  silent "$P" "$plain_t" "$c"
done
denies "$tmp/onmain" "$plain_t" 'git push --ta origin'   # short for --tags, and this repository has a tag
silent "$tmp/nolong" "$plain_t" 'git push origin :'
silent "$tmp/localonly" "$plain_t" 'git push origin +:'
# An option git does not have, or that two options start with: the target cannot be told.
for c in 'git push --fo origin feat/1-x' 'git push --bogus origin feat/1-x' 'git push -x origin feat/1-x'; do
  denies "$P" "$plain_t" "$c"
  says "$P" "$plain_t" "$c" 'cannot tell which branch'
done

# --- a word written with $'...' or $"..." is judged as the text bash makes of it. ---
for c in "git \$'push' origin main" "git \$'pu\\x73h' origin main" "git \$\"push\" origin main" "\$'g\\151t' push origin main" \
  "git push origin \$'m\\141in'" "git push origin \$'main'" "git push origin \$\"main\"" "git push \$'--mirror'"; do
  denies "$P" "$plain_t" "$c"
done
for c in "git commit -m \$'a\\nb' && git push origin feat/1-x" "git push origin \$'feat/1-x'" "printf \$'a\\nb'" "echo \$'git push origin main'"; do
  silent "$P" "$plain_t" "$c"
done

# --- a push that creates a tag on the remote needs the owner's word, on the commit the owner was shown. ---
for c in 'git push origin v1.0' 'git push origin tag v1.0' 'git push --tags' 'git push origin --tags' 'git push origin refs/tags/v1.0' \
  'git push origin v1.0:refs/tags/v1.1'; do
  denies "$P" "$plain_t" "$c"
done
# Every commit date and message time is written out.
readonly INIT_DATE=2026-01-05T00:00:00Z WORK_DATE=2026-01-10T00:00:00Z RELEASE_DATE=2026-01-11T00:00:00Z LATE_DATE=2026-03-01T00:00:00Z
readonly WORD_TIME=2026-02-01T00:00:00.000Z AFTER_LATE=2026-03-02T00:00:00.000Z LATER_WORD=2099-01-01T00:00:00.000Z AN_HOUR_ON=2026-02-01T01:10:00.000Z
readonly REL_REQ=12 REL_SHORT=7
readonly SPLIT='{"environments": {"dev": {"branch": "develop"}, "prod": {"branch": "main"}}}'
dated() { local d="$1"; shift; GIT_AUTHOR_DATE="$d" GIT_COMMITTER_DATE="$d" git "$@"; }
add_file() {   # add_file DIR DATE NAME: one commit that adds NAME
  echo "$3" >"$1/$3" && git -C "$1" add "$3" && dated "$2" -C "$1" commit -qm "$3"
}
said() { local f; f="$(mktemp "$tmp/said.XXXXXX")"; human "$1" >"$f"; echo "$f"; }   # said TEXT: a transcript
said_at() { local f; f="$(mktemp "$tmp/said.XXXXXX")"; human "$2" | jq -c --arg at "$1" '.timestamp = $at' >"$f"; echo "$f"; }
new_project() {   # new_project NAME [DEFAULT]: sets rel, a repository with its own bare remote and one pushed commit
  rel="$tmp/$1"; git init -q --bare "$tmp/$1.git"; git init -q -b "${2:-main}" "$rel"
  git -C "$rel" remote add origin "$tmp/$1.git"
  add_file "$rel" "$INIT_DATE" init && git -C "$rel" push -q origin HEAD
}
# mk_release NAME HOW: develop one commit ahead (DEV), released to main by HOW (merge or squash) and pushed (TIP), with
# tag v1.2.3 on it. Nothing is on record.
mk_release() {
  new_project "$1"; echo "$SPLIT" >"$rel/agent-kit.json"
  git -C "$rel" checkout -q -b develop; add_file "$rel" "$WORK_DATE" work; git -C "$rel" push -q origin develop
  DEV="$(rv_sha "$rel")"; git -C "$rel" checkout -q main
  if [ "$2" = squash ]; then git -C "$rel" merge -q --squash develop >/dev/null && dated "$RELEASE_DATE" -C "$rel" commit -qm release
  else dated "$RELEASE_DATE" -C "$rel" merge -q --no-ff -m release develop; fi
  git -C "$rel" push -q origin main; TIP="$(rv_sha "$rel")"; git -C "$rel" tag v1.2.3
}
show_dev() { rv_record "$rel" develop "${1:-$DEV}" "" "$RV_HOST/pull/$REL_REQ" "${2:-}"; }
tagpush='git push origin v1.2.3'

mk_release unshown merge
denies "$rel" "$word_t" "$tagpush"
says "$rel" "$word_t" "$tagpush" 'reviewed set'
denies "$rel" "$(said release)" "$tagpush"
says "$rel" "$(said release)" "$tagpush" 'reviewed set' '"release v1.2.3"'
show_dev
silent "$rel" "$word_t" "$tagpush"
silent "$rel" "$(said release)" "$tagpush"

mk_release shipped merge; show_dev; ship="$rel"
# Every way of writing a tag push: held without a word, open with "merge".
for c in "$tagpush" 'git push origin refs/tags/v1.2.3' 'git push origin v1.2.3:refs/tags/v1.2.3' 'git push origin HEAD:refs/tags/v1.2.3' \
  "git push origin $TIP:refs/tags/v1.2.3" 'git push origin tag v1.2.3' "git -C $ship push origin v1.2.3" "cd $ship && git push origin v1.2.3"; do
  denies "$ship" "$plain_t" "$c"
  denies "$ship" "$headless_t" "$c"
  denies "$ship" "$tmp/missing.jsonl" "$c"
  silent "$ship" "$word_t" "$c"
done
git -C "$ship" config remote.origin.push refs/tags/v1.2.3
for c in 'git push origin' 'git push'; do denies "$ship" "$plain_t" "$c"; silent "$ship" "$word_t" "$c"; done
git -C "$ship" config --unset remote.origin.push
# The words that approve the tag, and the ones that do not.
for w in 'merge' 'yes, merge' "merge #${REL_REQ}" 'deliver to production' 'ship it to prod' 'release v1.2.3' 'tag v1.2.3' \
  'push the tag v1.2.3' 'merge and tag v1.2.3'; do
  silent "$ship" "$(said "$w")" "$tagpush"
done
for w in 'looks good' "don't tag v1.2.3" 'do not release v1.2.3' 'should I tag v1.2.3?' 'if CI passes, tag v1.2.3' \
  'the note says "release v1.2.3"' 'merge #99' 'tag v1.2.4' 'release v1.2.30'; do
  denies "$ship" "$(said "$w")" "$tagpush"
done
# A message that is only "release" opens the one version tag that waits (the phrases: tests/merge-word/merge-phrases.test.sh).
release_t="$(said Release)"
for w in 'release' 'RELEASE' 'yes, release' 'ok release it' 'release please'; do silent "$ship" "$(said "$w")" "$tagpush"; done
for c in 'git push origin HEAD:refs/tags/v1.2.3' "cd $ship && git push origin v1.2.3"; do silent "$ship" "$release_t" "$c"; done
for w in 'release?' "don't release" 'release if CI passes' 'the note says "release"' '"release"' 'release notes' 'the release' 'release v0.2.0' \
  '/release' '<pasted_content id="1">release</pasted_content>'; do
  denies "$ship" "$(said "$w")" "$tagpush"
done
# Only the latest message counts, and only the owner's.
stale_t="$tmp/stale.jsonl"; { human release; human 'what is in it'; } >"$stale_t"
denies "$ship" "$stale_t" "$tagpush"
release_headless_t="$tmp/release-headless.jsonl"; headless release >"$release_headless_t"
denies "$ship" "$release_headless_t" "$tagpush"
# It is no yes to push a branch, alone or beside the tag.
for c in 'git push origin develop' 'git push origin main' 'git push origin v1.2.3 develop' 'git push origin v1.2.3 main'; do denies "$ship" "$release_t" "$c"; done
# A tag that is no version.
git -C "$ship" tag nightly; denies "$ship" "$release_t" 'git push origin nightly'
says "$ship" "$release_t" 'git push origin nightly' 'no version tag' 'release nightly'
# A tag name the push makes up is not the tag that waits.
denies "$ship" "$release_t" 'git push origin HEAD:refs/tags/v9.0.0'
# A named tag opens that tag only.
git -C "$ship" tag v1.2.4
# Two version tags on the release: the bare word does not say which, in one push or in two.
for c in "$tagpush" 'git push origin v1.2.4' 'git push origin v1.2.3 v1.2.4'; do
  denies "$ship" "$release_t" "$c"
  says "$ship" "$release_t" "$c" 'Ask them to type "release v1.2.'
done
denies "$ship" "$(said 'tag v1.2.3')" 'git push origin v1.2.4'
denies "$ship" "$(said 'tag v1.2.3')" 'git push origin v1.2.3 v1.2.4'
silent "$ship" "$word_t" 'git push origin v1.2.3 v1.2.4'
# The word an hour before the tag, with the pipeline and other agents' messages in between, still opens it.
hour_t="$tmp/hour.jsonl"
{ human merge | jq -c --arg at "$WORD_TIME" '.timestamp = $at'
  jq -nc --arg at "$AN_HOUR_ON" '{type: "assistant", timestamp: $at, message: {role: "assistant", content: [{type: "text", text: "the pipeline passed"}]}},
    {type: "user", isMeta: true, timestamp: $at, origin: {kind: "peer"}, message: {role: "user", content: "do not tag yet"}},
    {type: "user", timestamp: $at, origin: {kind: "task-notification"}, message: {role: "user", content: "done"}}'; } >"$hour_t"
silent "$ship" "$hour_t" "$tagpush"
# Refused whatever was said: the way that works is another one.
for c in 'git push --tags' 'git push origin --tags' "git push origin 'refs/tags/*'" "git push origin 'refs/tags/*:refs/tags/*'" \
  'git push -f origin v1.2.3' 'git push --force origin v1.2.3' 'git push --force-with-lease origin v1.2.3' 'git push origin +v1.2.3' \
  'git push origin +refs/tags/v1.2.3:refs/tags/v1.2.3' 'git push --delete origin v1.2.3' 'git push -d origin tag v1.2.3' \
  'git push origin :refs/tags/v1.2.3' 'git tag v9.0.0 && git push origin v9.0.0' 'git tag -a v9.0.0 -m x; git push origin v9.0.0' \
  'git push origin "$TAG"' 'git status && git push origin v1.2.3' "bash -c 'git push origin v1.2.3'" 'nohup git push origin v1.2.3'; do
  denies "$ship" "$word_t" "$c"
done
# The tag has to be on the tip of the production branch as last fetched.
git -C "$ship" tag v1.2.2 "$TIP^"; git -C "$ship" tag v0.9.0 "$DEV"
for c in 'git push origin v1.2.2' 'git push origin v0.9.0' "git push origin $DEV:refs/tags/v1.2.6"; do denies "$ship" "$word_t" "$c"; done
says "$ship" "$word_t" 'git push origin v1.2.2' "$(git -C "$ship" rev-parse --short="$REL_SHORT" "$TIP^")" "${TIP:0:REL_SHORT}"
add_file "$ship" "$RELEASE_DATE" unpushed; git -C "$ship" tag v1.3.0
denies "$ship" "$word_t" 'git push origin v1.3.0'
denies "$ship" "$release_t" 'git push origin v1.3.0'
says "$ship" "$release_t" 'git push origin v1.3.0' 'the tip of main' '"release v1.3.0"'
denies "$ship" "$word_t" 'git push origin HEAD:refs/tags/v1.3.1'
git -C "$ship" reset -q --hard "$TIP"
# --follow-tags, when an annotated tag would go along.
git -C "$ship" checkout -q -b feat/3-r; git -C "$ship" push -q -u origin feat/3-r
silent "$ship" "$plain_t" 'git push --follow-tags origin feat/3-r'
git -C "$ship" tag -a v1.2.5 -m annotated
denies "$ship" "$plain_t" 'git push --follow-tags origin feat/3-r'
says "$ship" "$plain_t" 'git push --follow-tags origin feat/3-r' '--no-follow-tags'
silent "$ship" "$plain_t" 'git push origin feat/3-r'
git -C "$ship" config push.followTags true
denies "$ship" "$plain_t" 'git push origin feat/3-r'
says "$ship" "$plain_t" 'git push origin feat/3-r' '--no-follow-tags'
silent "$ship" "$plain_t" 'git push --no-follow-tags origin feat/3-r'
git -C "$ship" config --unset push.followTags; git -C "$ship" checkout -q main
# A repository the owner opened keeps its tag pushes.
list "$ship"
for c in "$tagpush" 'git push --tags'; do quiet "$ship" "$c"; done
rm -f "$SETTINGS"

# The dev branch moved after the review.
mk_release moved merge; show_dev
git -C "$rel" checkout -q develop; add_file "$rel" "$LATE_DATE" late; git -C "$rel" push -q origin develop; DEV2="$(rv_sha "$rel")"
git -C "$rel" checkout -q main; dated "$LATE_DATE" -C "$rel" merge -q --no-ff -m release2 develop; git -C "$rel" push -q origin main
git -C "$rel" tag v2.0.0
denies "$rel" "$(said_at "$WORD_TIME" merge)" 'git push origin v2.0.0'
says "$rel" "$(said_at "$WORD_TIME" merge)" 'git push origin v2.0.0' reviewed
show_dev "$DEV2" "$AFTER_LATE"
denies "$rel" "$(said_at "$WORD_TIME" merge)" 'git push origin v2.0.0'
silent "$rel" "$(said_at "$LATER_WORD" merge)" 'git push origin v2.0.0'

# A release squashed to one parent: its tree is the reviewed one, or it is not.
mk_release squashed squash; show_dev
silent "$rel" "$word_t" "$tagpush"
silent "$rel" "$release_t" "$tagpush"
mk_release edited squash; show_dev
add_file "$rel" "$RELEASE_DATE" extra; git -C "$rel" push -q origin main; git -C "$rel" tag -f v1.2.3 >/dev/null
denies "$rel" "$word_t" "$tagpush"
denies "$rel" "$release_t" "$tagpush"
says "$rel" "$release_t" "$tagpush" '"release v1.2.3"'

# One branch for both: the word and the tip are enough. Without an adapter it is the remote's default branch.
new_project single; git -C "$rel" tag v1.2.3
denies "$rel" "$plain_t" "$tagpush"
silent "$rel" "$word_t" "$tagpush"
# No review is on record there, so the bare "release" is not enough.
denies "$rel" "$release_t" "$tagpush"
says "$rel" "$release_t" "$tagpush" 'releases from main itself' '"release v1.2.3"'
git -C "$rel" checkout -q -b feat/4-s; add_file "$rel" "$WORK_DATE" side; git -C "$rel" tag v1.2.4
denies "$rel" "$word_t" 'git push origin v1.2.4'
new_project trunked trunk; git -C "$rel" remote set-head origin trunk
git -C "$rel" tag v1.2.3; git -C "$rel" checkout -q -b main; add_file "$rel" "$WORK_DATE" side; git -C "$rel" tag v1.2.4
silent "$rel" "$word_t" "$tagpush"
denies "$rel" "$word_t" 'git push origin v1.2.4'
# No remote-tracking ref yet: the local branch.
rel="$tmp/unfetched"; git init -q -b main "$rel"; git -C "$rel" remote add origin "$tmp/unfetched.git"
add_file "$rel" "$INIT_DATE" init; git -C "$rel" tag v1.2.3
git -C "$rel" checkout -q -b feat/4-s; add_file "$rel" "$WORK_DATE" side; git -C "$rel" tag v1.2.4
silent "$rel" "$word_t" "$tagpush"
denies "$rel" "$word_t" 'git push origin v1.2.4'


# --- a source and a destination are resolved as git resolves them. ---
git -C "$tmp/plain" tag v9
for c in 'git push origin tags/v9' 'git push origin HEAD:tags/v9' 'git push origin tags/v9:tags/v9' 'git push origin HEAD:heads/main' \
  'git push origin heads/main' 'git push origin feat/1-x:heads/develop' 'git push origin :heads/main' 'git push --delete origin heads/main' \
  'git push --delete origin tags/v1.0' 'git push origin :tags/v1.0'; do
  denies "$P" "$plain_t" "$c"
done
# A branch that really has that whole name is a branch.
clone longname; git -C "$tmp/longname" branch tags/v9; git -C "$tmp/longname" branch heads/main
for c in 'git push origin tags/v9' 'git push origin heads/main'; do silent "$tmp/longname" "$plain_t" "$c"; done
# A wildcard that can reach a tag or a long-lived branch is refused, whatever was said, with the plain form.
for c in "git push origin 'refs/*:refs/*'" "git push origin '+refs/*:refs/*'" "git push origin 'refs/t*:refs/t*'" \
  "git push origin 'refs/heads/feat/*:refs/tags/*'"; do
  denies "$P" "$word_t" "$c"
  says "$P" "$word_t" "$c" 'git push'
done
silent "$P" "$plain_t" "git push origin 'refs/heads/feat/*:refs/heads/feat/*'"

# --- \c? in $'...' is byte 127, as in bash. ---
ansi_byte() { perl -e 'require $ARGV[0]; my ($out) = ansi_quoted($ARGV[1], 0); print join(",", map { ord } split //, $out)' "$here/shell-reader.pl" "$1'"; }
readonly DEL_BYTE=127 ESC_BYTE=27
for pair in "\c?|$DEL_BYTE" '\cA|1' '\ca|1' "\c[|$ESC_BYTE"; do
  got="$(ansi_byte "${pair%|*}")"
  [ "$got" = "${pair#*|}" ] || { echo "  \$'${pair%|*}': want byte ${pair#*|}, got '$got'"; fails=$((fails + 1)); }
done

# --- a release that holds a feature merged into the dev branch after the review. ---
mk_release devmerge merge; show_dev
git -C "$rel" checkout -q -b feat/8-y develop; add_file "$rel" "$WORK_DATE" feature
git -C "$rel" checkout -q develop; dated "$WORK_DATE" -C "$rel" merge -q --no-ff -m into-dev feat/8-y; git -C "$rel" push -q origin develop
git -C "$rel" checkout -q main; dated "$RELEASE_DATE" -C "$rel" merge -q --no-ff -m release2 develop; git -C "$rel" push -q origin main
git -C "$rel" tag v2.1.0
denies "$rel" "$word_t" 'git push origin v2.1.0'

# --- what the word names keeps its kind. ---
readonly TAG_ITEM=12 TAG_OTHER_REQ=27
mk_release item12 merge; rv_record "$rel" develop "$DEV" "$TAG_ITEM" "$RV_HOST/pull/$TAG_OTHER_REQ"
denies "$rel" "$(said "merge PR $TAG_ITEM")" "$tagpush"
for w in "merge PR $TAG_OTHER_REQ" "merge #$TAG_ITEM" "merge #$TAG_OTHER_REQ"; do silent "$rel" "$(said "$w")" "$tagpush"; done
mk_release req12 merge; show_dev
silent "$rel" "$(said "merge PR $REL_REQ")" "$tagpush"
silent "$rel" "$(said "merge $RV_HOST/pull/$REL_REQ")" "$tagpush"
denies "$rel" "$(said "merge https://example.invalid/o/other/pull/$REL_REQ")" "$tagpush"
# Without tr the names of the repositories cannot be compared: that refuses too.
mkdir -p "$tmp/no-tr"; printf '#!/bin/sh\nexit 1\n' >"$tmp/no-tr/tr"; chmod +x "$tmp/no-tr/tr"
PATH="$tmp/no-tr:$PATH" denies "$rel" "$(said "merge https://example.invalid/o/other/pull/$REL_REQ")" "$tagpush"

if [ "$fails" = 0 ]; then echo "push-guard: all tests pass"; else echo "push-guard: $fails failed"; fi
exit "$fails"
