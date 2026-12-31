#!/usr/bin/env bash
# kit/bin/checks/project-checks reads one level of subfolders of the kit's project-checks folder too, except lib folders.
# The runner is run from a made-up kit; also: the three code checks of the real kit live in project-checks/code/.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_DONE=0 EXIT_FAILED=1 EXIT_USAGE=2
readonly NOT_A_CHECK='a helper was run'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "${tmp:?}"' EXIT
k="$tmp/kit"; checks="$k/project-checks"; local_dir="$tmp/local"
mkdir -p "$k/bin/checks" "$checks/lib" "$checks/group/lib" "$local_dir" "$tmp/project"
cp "$src/kit/bin/checks/project-checks" "$k/bin/checks/"
# made FILE EXIT [TEXT]: a check that prints TEXT and exits EXIT
made() { printf 'echo "%s"\nexit %s\n' "${3:-wrong}" "$2" >"$1"; }
made "$checks/top.sh" "$EXIT_DONE"
made "$checks/group/nested.sh" "$EXIT_DONE"
made "$checks/lib/helper.sh" "$EXIT_FAILED" "$NOT_A_CHECK"
made "$checks/group/lib/inner.sh" "$EXIT_FAILED" "$NOT_A_CHECK"
made "$local_dir/own.sh" "$EXIT_DONE"
made "$local_dir/nested.sh" "$EXIT_FAILED" 'the local copy was run'
runner() { out="$(AGENT_KIT_LOCAL_PROJECT_CHECKS="$local_dir" "$k/bin/checks/project-checks" "$tmp/project" "$@" 2>&1)"; rc=$?; }

runner --all
check "all checks pass" "$EXIT_DONE" "$rc"
for name in top nested own; do contains "$name ran" "ok   $name" "$out"; done
check "nested ran once" 1 "$(grep -c 'nested' <<<"$out")"
lacks "no helper is run" "$NOT_A_CHECK" "$out"
lacks "a helper in lib is no check" helper "$out"
lacks "a helper in a subfolder's lib is no check" inner "$out"
lacks "a local check named like a nested kit check is ignored" 'the local copy was run' "$out"
runner --only nested --all
check "--only finds a nested check" "$EXIT_DONE" "$rc"
check "--only runs that one" 'ok   nested' "$out"
runner --only helper
check "--only does not find a helper" "$EXIT_USAGE" "$rc"
made "$checks/group/nested.sh" "$EXIT_FAILED" 'nested is wrong'
runner
check "a nested check fails the run" "$EXIT_FAILED" "$rc"
contains "and is reported by name" 'FAIL nested: nested is wrong' "$out"

real="$src/kit/project-checks"
for name in code-literals vue-template folder-structure; do
  [ -f "$real/code/$name.sh" ] || { echo "  kit/project-checks/code/$name.sh is missing"; fails=$((fails+1)); }
  [ ! -e "$real/$name.sh" ] || { echo "  kit/project-checks/$name.sh is still at the top"; fails=$((fails+1)); }
done
[ -d "$real/code/lib" ] || { echo "  kit/project-checks/code/lib is missing"; fails=$((fails+1)); }
exit "$fails"
