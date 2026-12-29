#!/usr/bin/env bash
# kit/templates/project/check-branch.sh: the branch name rule, the tracker rule, the names it never checks, and the
# pre-push form (only branches the push creates).
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_FOUND=1
readonly EXIT_USAGE=2
readonly ZERO=0000000000000000000000000000000000000000
readonly SHA_A=1111111111111111111111111111111111111111
readonly SHA_B=2222222222222222222222222222222222222222
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
unset AGENT_KIT_PROJECT
tool="$src/kit/templates/project/check-branch.sh"
r="$tmp/repo"; git init -q -b main "$r"; cd "$r" || exit 1
# name NAME EXPECTED_CODE
name() { bash "$tool" "$1" >/dev/null 2>&1; check "$1" "$2" $?; }

for n in feat/123-login-page fix/ENG-42-retry-sync feat/AB2-7-x feat/12.1-empty-state chore/bump-deps docs/readme \
  revert/9-undo-x main master develop dev release/1.2.0 release/v2 release/1.0.0-rc.1 dependabot/npm_and_yarn/x-1.2 \
  renovate/lodash-4.x; do
  name "$n" 0
done
for n in feature/12-login hotfix/7-checkout-crash slice/3-x codex/fix-bug claude/x feat feat/ feat/Login feat/a--b feat/-x feat/x- \
  feat/a_b feat/a/b FEAT/1-x hotfix worktree-agent-1 release/next; do
  name "$n" "$EXIT_FOUND"
done

echo '{"tracker": {"show": "true"}, "environments": {"dev": {"branch": "staging"}, "prod": {"branch": "live"}}}' >agent-kit.json
name feat/123-login 0
name fix/ENG-42-x 0
name staging 0
name live 0
name chore/bump-deps "$EXIT_FOUND"
name fix/eng-42-x "$EXIT_FOUND"
out="$(bash "$tool" chore/bump-deps 2>&1)"
contains "tracker: says the id is needed" "the project has a tracker" "$out"
contains "tracker: prints the format" "<type>/<id>-<slug>" "$out"
rm agent-kit.json

# pre-push: a new branch is checked; one the remote has, a deletion and a tag are not.
out="$(printf 'refs/heads/x %s refs/heads/bad %s\n' "$SHA_A" "$ZERO" | bash "$tool" --pre-push 2>&1)"; rc=$?
check "pre-push: a new bad branch" "$EXIT_FOUND" "$rc"
contains "pre-push: names it" "branch 'bad'" "$out"
printf 'refs/heads/x %s refs/heads/feat/1-x %s\n' "$SHA_A" "$ZERO" | bash "$tool" --pre-push >/dev/null 2>&1
check "pre-push: a new good branch" 0 $?
printf 'refs/heads/x %s refs/heads/bad %s\n' "$SHA_A" "$SHA_B" | bash "$tool" --pre-push >/dev/null 2>&1
check "pre-push: a branch the remote has" 0 $?
printf '(delete) %s refs/heads/bad %s\n' "$ZERO" "$SHA_B" | bash "$tool" --pre-push >/dev/null 2>&1
check "pre-push: a deletion" 0 $?
printf 'refs/tags/v1 %s refs/tags/v1 %s\n' "$SHA_A" "$ZERO" | bash "$tool" --pre-push >/dev/null 2>&1
check "pre-push: a tag" 0 $?
bash "$tool" --pre-push </dev/null >/dev/null 2>&1; check "pre-push: nothing pushed" 0 $?

bash "$tool" >/dev/null 2>&1; check "no argument" "$EXIT_USAGE" $?
bash "$tool" --nope >/dev/null 2>&1; check "unknown flag" "$EXIT_USAGE" $?
bash "$tool" --pre-push x >/dev/null 2>&1; check "--pre-push with a name" "$EXIT_USAGE" $?
echo '{bad' >agent-kit.json; bash "$tool" feat/x >/dev/null 2>&1; check "an adapter jq cannot read" "$EXIT_USAGE" $?
rm agent-kit.json
# a broken adapter or no jq never blocks a push that creates no branch
echo '{bad' >agent-kit.json
printf 'refs/heads/main %s refs/heads/main %s\nrefs/tags/v1 %s refs/tags/v1 %s\n' "$SHA_A" "$SHA_B" "$SHA_A" "$ZERO" | bash "$tool" --pre-push >/dev/null 2>&1
check "pre-push, broken adapter, no new branch" 0 $?
printf 'refs/heads/x %s refs/heads/feat/1-x %s\n' "$SHA_A" "$ZERO" | bash "$tool" --pre-push >/dev/null 2>&1
check "pre-push, broken adapter, a new branch" "$EXIT_USAGE" $?
rm agent-kit.json
(cd "$tmp" && bash "$tool" feat/x >/dev/null 2>&1); check "not a git repo" "$EXIT_USAGE" $?

exit "$fails"
