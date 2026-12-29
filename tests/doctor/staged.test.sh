#!/usr/bin/env bash
# kit/bin/doctor --staged FILE...: the commit mode runs only the hook tests, skill checks and agent checks the staged files reach.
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

out="$(doc --staged kit/hooks/guard/run.sh)"; check "staged file in hook A" 0 $?
contains "A's test runs" "hook guard: tests pass" "$out"; lacks "B's test does not run" "hook other" "$out"
contains "hook count" "hook tests left out: 1 of 2" "$out"

out="$(doc --staged kit/bin/helper-tool)"; check "staged file a hook's files name" 0 $?
contains "named file runs A's test" "hook guard: tests pass" "$out"; lacks "named file: B skipped" "hook other" "$out"

out="$(doc --staged kit/bin/unrelated-tool)"; check "staged file no hook names" 0 $?
lacks "no hook test runs" "tests pass" "$out"; contains "both hook tests counted" "hook tests left out: 2 of 2" "$out"

echo 'echo boom; exit 1' >"$kit/hooks/guard/test.sh"; echo 'echo bang; exit 1' >"$kit/hooks/other/test.sh"
out="$(doc --staged kit/hooks/guard/run.sh)"; check "failing staged hook test fails the run" 1 $?
contains "failure named" "hook guard: tests fail" "$out"; lacks "unstaged failing test does not run" "hook other" "$out"
out="$(doc --staged kit/bin/unrelated-tool)"; check "unstaged failing tests do not fail the run" 0 $?
echo 'exit 0' >"$kit/hooks/guard/test.sh"; echo 'exit 0' >"$kit/hooks/other/test.sh"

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
contains "deleted script runs the hook test that names it" "hook guard: tests pass" "$out"; lacks "deletion: other hook skipped" "hook other" "$out"
git -C "$repo" restore -q --staged --worktree kit/bin/helper-tool
git -C "$repo" mv kit/bin/helper-tool kit/bin/helper-renamed
out="$(doc --staged kit/bin/helper-renamed)"; check "staged rename run" 0 $?
contains "renamed script runs the hook test that names its old path" "hook guard: tests pass" "$out"; lacks "rename: other hook skipped" "hook other" "$out"
git -C "$repo" mv kit/bin/helper-renamed kit/bin/helper-tool
git -C "$repo" rm -q kit/skills/beta/references/x.md
out="$(doc --staged kit/bin/unrelated-tool)"; contains "deletion in a skill folder checks that skill" "skills checked: 1" "$out"; contains "deletion: one skill checked" "skills left out: 1 of 2" "$out"
git -C "$repo" restore -q --staged --worktree kit/skills/beta/references/x.md
out="$(doc --staged kit/bin/unrelated-tool)"; contains "clean index adds nothing" "hook tests left out: 2 of 2" "$out"

# Absolute staged paths work too; the other checks still run.
out="$(doc --staged "$kit/hooks/other/test.sh")"; contains "absolute path" "hook other: tests pass" "$out"
contains "settings still checked" "settings fragments are JSON objects" "$out"
echo '{bad' >"$kit/settings/claude/broken.json"; out="$(doc --staged kit/bin/unrelated-tool)"; check "other checks still fail the run" 1 $?
exit "$fails"
