#!/usr/bin/env bash
# kit/bin/doctor --staged FILE...: the commit mode runs no hook test, and only the skill checks and agent
# checks the staged files reach.
source "$(dirname "$0")/../lib/lib.sh"
fixture   # $tmp/repo with bin/ copied, fake denylist, git repo
kit="$repo/kit"
mkdir -p "$kit/bin" "$kit/skills/alpha" "$kit/skills/beta" "$kit/hooks/guard" "$kit/hooks/other" "$kit/rules" "$kit/settings/claude" "$kit/agents" "$kit/docs"
cp -R "$src"/kit/bin/. "$kit/bin/"; cp "$src/kit/budgets.json" "$src/kit/tiers.json" "$kit/"
for s in alpha beta; do
  printf -- '---\nname: %s\ndescription: Does %s things.\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nBody\n' "$s" "$s" >"$kit/skills/$s/SKILL.md"
done
for h in guard other; do
  printf 'origin: own\nlicence: MIT\nshare: yes\n' >"$kit/hooks/$h/meta.yaml"
  echo 'exit 0' >"$kit/hooks/$h/test.sh"
done
# guard's script calls a kit/bin tool by its path; other's names nothing.
printf '#!/bin/sh\nexec kit/bin/helper-tool "$@"\n' >"$kit/hooks/guard/run.sh"
printf '#!/bin/sh\necho helper\n' >"$kit/bin/helper-tool"
printf '#!/bin/sh\necho unrelated\n' >"$kit/bin/unrelated-tool"
printf '# rules\n- one\n' >"$kit/rules/AGENTS.global.md"
printf '| Rule | Why |\n|---|---|\n| one | it broke |\n' >"$kit/rules/AGENTS.global.why.md"
echo '{}' >"$kit/settings/claude/base.json"
printf -- '---\nname: finder\ndescription: Finds.\ntier: light\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\n## Report\nRESULT: done\n' >"$kit/agents/finder.md"
printf -- '---\nname: seeker\ndescription: Seeks.\ntier: light\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\n## Report\nRESULT: done\n' >"$kit/agents/seeker.md"
doc() { (cd "$repo" && kit/bin/doctor "$@" 2>&1); }

out="$(doc)"; check "plain run" 0 $?
contains "plain: guard test runs" "hook guard: tests pass" "$out"; contains "plain: other test runs" "hook other: tests pass" "$out"
lacks "plain: nothing left out" "left out" "$out"

# A hook test that leaves a mark and fails: no commit runs it, whatever is staged; the plain run does, and fails.
readonly MARK="$tmp/hook-test-ran"
for h in guard other; do printf 'echo ran >>"%s"; echo boom; exit 1\n' "$MARK" >"$kit/hooks/$h/test.sh"; done
no_mark() { [ ! -e "$MARK" ] || { echo "  $1: a hook test ran"; fails=$((fails + 1)); rm "$MARK"; }; }
quiet() {   # quiet LABEL FILE...: doctor passes on these staged files and runs no hook test
  local label="$1"; shift
  out="$(doc --staged "$@")"; check "$label" 0 $?; no_mark "$label"
  contains "$label: says so" "hook tests left out: 2 of 2" "$out"
}
quiet "a hook's own script" kit/hooks/guard/run.sh
quiet "a hook's test" kit/hooks/guard/test.sh
quiet "a tool that a hook names" kit/bin/helper-tool
quiet "a file that no hook names" kit/bin/unrelated-tool
quiet "an absolute path" "$kit/hooks/other/test.sh"
quiet "no file at all"
out="$(doc)"; check "the plain run fails on them" 1 $?; contains "the plain run names the hook" "hook guard: tests fail" "$out"
[ -e "$MARK" ] || { echo "  the plain run ran no hook test"; fails=$((fails + 1)); }; rm -f "$MARK"
# the other checks of a hook stay at a commit
mv "$kit/hooks/other/test.sh" "$tmp/kept"; out="$(doc --staged kit/hooks/guard/run.sh)"; check "a hook without a test" 1 $?; contains "a hook without a test" "hook other: no test.sh" "$out"
mv "$tmp/kept" "$kit/hooks/other/test.sh"; echo 'origin: own' >"$kit/hooks/other/meta.yaml"
out="$(doc --staged kit/hooks/guard/run.sh)"; check "a hook with bad metadata" 1 $?; contains "a hook with bad metadata" "hook other: meta.yaml lacks licence share" "$out"
printf 'origin: own\nlicence: MIT\nshare: yes\n' >"$kit/hooks/other/meta.yaml"
# the command of lefthook.yml itself, as a commit runs it
command_line="$(awk '/^[a-z-]+:/ { commit = ($0 == "pre-commit:") } commit && /^    doctor:$/ { on = 1; next } on && /run:/ { sub(/^ *run: */, ""); print; exit }' "$src/lefthook.yml")"
contains "lefthook.yml passes doctor the files right in kit/ too" 'glob: "kit/**"' "$(grep -A1 '^    doctor:$' "$src/lefthook.yml")"
contains "lefthook.yml runs doctor at a commit" "doctor --staged {staged_files}" "$command_line"
(cd "$repo" && bash -c "${command_line//\{staged_files\}/kit/hooks/guard/run.sh kit/bin/helper-tool}") >/dev/null 2>&1; check "the command of lefthook.yml" 0 $?; no_mark "the command of lefthook.yml"

# Skills and agents: only those with a staged file.
printf -- '---\nname: alpha\ndescription: Does alpha things.\nmetadata:\n  origin: own\n---\nBody\n' >"$kit/skills/alpha/SKILL.md"
printf -- '---\nname: beta\ndescription: x\n---\nBody\n' >"$kit/skills/beta/SKILL.md"
out="$(doc --staged kit/skills/alpha/SKILL.md)"; check "bad staged skill fails" 1 $?
contains "alpha checked" "skill alpha: metadata lacks licence share" "$out"; lacks "beta not checked" "skill beta" "$out"
contains "skills counted" "skills left out: 1 of 2" "$out"; contains "one skill checked" "skills checked: 1" "$out"
out="$(doc --staged kit/skills/beta/references/x.md)"; contains "any file of a skill stages it" "skill beta: metadata lacks" "$out"
out="$(doc --staged kit/bin/unrelated-tool)"; check "bad unstaged skills are not read" 0 $?
contains "both skills counted" "skills left out: 2 of 2" "$out"
for s in alpha beta; do
  printf -- '---\nname: %s\ndescription: Does %s things.\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nBody\n' "$s" "$s" >"$kit/skills/$s/SKILL.md"
done
printf -- '---\nname: finder\ndescription: Finds.\nmodel: opus\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\n' >"$kit/agents/finder.md"
out="$(doc --staged kit/agents/finder.md)"; check "bad staged agent fails" 1 $?
contains "agent checked" "agent finder: names a model" "$out"; contains "agents counted" "agents left out: 1 of 2" "$out"
out="$(doc --staged kit/bin/unrelated-tool)"; check "bad unstaged agent is not read" 0 $?
contains "both agents counted" "agents left out: 2 of 2" "$out"

# Deleted paths and the old side of a rename come from the index; lefthook leaves them out of its file list.
mkdir -p "$kit/skills/beta/references"; echo ref >"$kit/skills/beta/references/x.md"
git -C "$repo" add -A && git -C "$repo" commit -qm base
git -C "$repo" rm -q kit/bin/helper-tool
out="$(doc --staged kit/bin/unrelated-tool)"; check "staged deletion run" 0 $?
no_mark "a deleted tool that a hook names"
git -C "$repo" restore -q --staged --worktree kit/bin/helper-tool
git -C "$repo" mv kit/bin/helper-tool kit/bin/helper-renamed
out="$(doc --staged kit/bin/helper-renamed)"; check "staged rename run" 0 $?
no_mark "a renamed tool that a hook names"
git -C "$repo" mv kit/bin/helper-renamed kit/bin/helper-tool
git -C "$repo" rm -q kit/skills/beta/references/x.md
out="$(doc --staged kit/bin/unrelated-tool)"; contains "deletion in a skill folder checks that skill" "skills checked: 1" "$out"; contains "deletion: one skill checked" "skills left out: 1 of 2" "$out"
git -C "$repo" restore -q --staged --worktree kit/skills/beta/references/x.md
out="$(doc --staged kit/bin/unrelated-tool)"; contains "clean index adds nothing" "hook tests left out: 2 of 2" "$out"

# Absolute staged paths work too; the other checks still run.
out="$(doc --staged "$kit/skills/alpha/SKILL.md")"; contains "an absolute path" "skills checked: 1" "$out"
contains "settings still checked" "settings fragments are JSON objects" "$out"
echo '{bad' >"$kit/settings/claude/broken.json"; out="$(doc --staged kit/bin/unrelated-tool)"; check "other checks still fail the run" 1 $?
exit "$fails"
