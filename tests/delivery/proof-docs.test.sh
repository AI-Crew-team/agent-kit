#!/usr/bin/env bash
# Proof of done, the text: stages.md defines done, valid and no bugs, both line formats, the staleness rule with its known limit
# and who decides; the planning, build and playtest skills and the three agents carry their part. Text checks only: each one
# matches key tokens (case-insensitive), not whole sentences, so any sensible wording passes. The gate itself is tested in
# playtest-verdict.test.sh and playtest-proof.test.sh.
source "$(dirname "$0")/../lib/lib.sh"
readonly GAP=200
readonly EXIT_MALFORMED=2
readonly GAP_TINY=3
readonly GAP_SHORT=10
readonly GAP_CLOSE=40
readonly GAP_NEAR=80
cd "$src" || exit 1
stages="kit/docs/stages.md"; plan="kit/skills/planning/SKILL.md"; build="kit/skills/build/SKILL.md"; play="kit/skills/playtest/SKILL.md"
author="kit/agents/test-author.md"; reviewer="kit/agents/reviewer.md"; tester="kit/agents/manual-tester.md"; gate="kit/bin/gates/playtest-verdict"
has() { grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/"; fails=$((fails+1)); }; }
hasnt() { ! grep -Eiq -- "$2" <<<"$3" || { echo "  $1: still matches /$2/"; fails=$((fails+1)); }; }
flat() { tr '\n' ' ' <"$1"; }
S="$(flat "$stages")"; P="$(flat "$plan")"; B="$(flat "$build")"; Y="$(flat "$play")"; G="$(flat "$gate")"

# stages.md: the three words
has "stages: a section on what done means" '^## What done means' "$(cat "$stages")"
has "stages: Done is every planned line with a valid proof row" 'Done:?\*\*[^.]{0,'"$GAP"'}every planned line[^.]{0,'"$GAP"'}proof row' "$S"
has "stages: Valid is the check pass on the tip and a merge verdict on every slice" 'Valid:?\*\*[^.]{0,'"$GAP"'}check[^.]{0,'"$GAP"'}tip[^.]{0,'"$GAP"'}Verdict: merge' "$S"
has "stages: Valid is set once per project" 'once per project' "$S"
has "stages: No bugs cannot be proven, and means bad cases and nearby features passed" 'absence cannot be proven|cannot be proven[^.]{0,'"$GAP_NEAR"'}absence' "$S"
has "stages: no Critical finding and no defect of this change is open" 'no Critical finding[^.]{0,'"$GAP"'}defect of this change' "$S"
has "stages: an older Bug goes to the backlog and does not stop the merge" 'older Bug.{0,'"$GAP"'}backlog.{0,'"$GAP"'}(does not|never) stop' "$S"
# the plan format
has "stages: the plan line format" 'Proof: <test\|run\|look\|late> \| <what is done> \| <what it must show>' "$S"
has "stages: the plan lives in item.md, the spec keeps the full text" 'item\.md[^.]{0,'"$GAP"'}spec keeps the full text' "$S"
has "stages: the four types" 'look.{0,'"$GAP_CLOSE"'}screen.{0,'"$GAP"'}run.{0,'"$GAP_CLOSE"'}command.{0,'"$GAP"'}test.{0,'"$GAP_NEAR"'}check.{0,'"$GAP"'}late.{0,'"$GAP_NEAR"'}(after the merge|desktop)' "$S"
has "stages: Must not break limits" 'at most five for M and up, two for XS and S' "$S"
has "stages: the checkpoint shows them under its single yes" 'Must not break[^.]{0,'"$GAP"'}(same|single|existing)[^.]{0,'"$GAP_CLOSE"'}yes|yes[^.]{0,'"$GAP"'}Must not break' "$S"
has "stages: Changed: line, shown in the stop block" 'Changed: <old type> \(<reason>\)[^.]{0,'"$GAP"'}stop block' "$S"
has "stages: no line becomes late after planning" 'No line may become .?late.? after planning' "$S"
has "stages: --plan checks the format alone" '--plan.{0,'"$GAP"'}format alone' "$S"
# the record
has "stages: the Proof section sits above Head and Verdict" '## Proof.{0,'"$GAP"'}above .{0,'"$GAP_TINY"'}Head:' "$S"
has "stages: the table header" '\| Status \| Line \| What was tested \| How \| Result \| Evidence \| Commit \|' "$S"
has "stages: the icons and states" '✅.{0,'"$GAP_SHORT"'}pass.{0,'"$GAP_CLOSE"'}⚠️.{0,'"$GAP_SHORT"'}late.{0,'"$GAP_CLOSE"'}accepted.{0,'"$GAP_CLOSE"'}❌.{0,'"$GAP_SHORT"'}fail.{0,'"$GAP_CLOSE"'}unproven' "$S"
has "stages: every warning or failed row is explained" 'Every ⚠️ or ❌ row has one line under the table' "$S"
has "stages: the older list form is still read" 'older list form.{0,'"$GAP"'}still accepted' "$S"
hasnt "stages: the list is no longer the written form" '\- 1 \| pass \| look' "$S"
has "release step 4: a list file is rewritten as the table first" 'older list form is first rewritten as the table' "$(flat kit/skills/release/SKILL.md)"
has "stages: Open findings is none or older" 'Open findings:.{0,'"$GAP_CLOSE"'}none.{0,'"$GAP_CLOSE"'}older: <filed ids>' "$S"
has "stages: evidence paths are relative to the handoff folder" 'Evidence paths are relative to the handoff folder' "$S"
# the gate and staleness
has "stages: the exit codes of the gate" 'exits 0 when every planned id[^.]{0,'"$GAP"'}(pass|late)[^.]{0,'"$GAP"'}accepted' "$S"
has "stages: exit 1 names the line and the next step" 'exits 1[^.]{0,'"$GAP_NEAR"'}naming the line and what to do next' "$S"
has "stages: exit 2 is a malformed line or unreadable plan" 'exits '"$EXIT_MALFORMED"' for a malformed line or an unreadable plan' "$S"
has "stages: proof is keyed on contents" 'keyed on contents, not on the commit' "$S"
has "stages: test rows never go stale" 'test.{0,'"$GAP_SHORT"'} row never goes stale' "$S"
has "stages: stale look and run rows, files the item changed at the commit" 'stale only when a file the item had changed at C' "$S"
has "stages: test_paths ignored, runtime_paths count alone" 'test_paths.{0,'"$GAP_CLOSE"'}ignored[^.]{0,'"$GAP"'}runtime_paths[^.]{0,'"$GAP_NEAR"'}only those' "$S"
has "stages: the base is the nearer of the project base and the local dev branch" 'nearer of the project base and the local dev branch' "$S"
has "stages: only stale rows are done again" 'Only stale rows are done again' "$S"
has "stages: the known limit" 'Known limit[^.]{0,'"$GAP"'}another file[^.]{0,'"$GAP"'}/release' "$S"
hasnt "stages: the old both-sides rule is gone" 'both (sides )?touch .?runtime_paths' "$S"
has "stages: unproven means not ready, the owner decides, the autoloop never accepts" 'unproven.{0,'"$GAP"'}not ready.{0,'"$GAP"'}owner decides.{0,'"$GAP"'}autoloop never writes .?accepted' "$S"
has "stages: where the owner acts names the proof at the checkpoint" 'checkpoint, which shows each line.s proof' "$S"
has "stages: where the owner acts names accepting a line" 'only way a line becomes .?accepted' "$S"
# the gate's own header says the same
has "gate header: the Proof section and Open findings" '## Proof' "$G"
has "gate header: Open findings" 'Open findings: none' "$G"
has "gate header: --plan" '--plan FILE.{0,'"$GAP_CLOSE"'}format alone' "$G"
# the skills
has "planning: writes the plan into item.md" 'plan into .?item\.md' "$P"
has "planning: runs --plan" 'playtest-verdict --plan' "$P"
has "planning: the checkpoint shows the proof types and Must not break under one yes" 'proof type[^.]{0,'"$GAP"'}Must not break[^.]{0,'"$GAP"'}(single|same)' "$P"
has "build: XS and S write the plan in their short plan, same go" 'Proof:[^.]{0,'"$GAP"'}(same go|the same go)|same go[^.]{0,'"$GAP"'}(them|plan)' "$B"
has "build: --plan" 'playtest-verdict --plan' "$B"
has "build: the brief copies the Proof lines" 'Must not break.{0,'"$GAP"'}Proof:.{0,'"$GAP"'}copied' "$B"
has "playtest: writes the Proof section" '## Proof' "$Y"
has "playtest: test rows from the reviews, look from the tester, run by running" 'test.{0,'"$GAP_SHORT"'} rows come from the reviews[^.]{0,'"$GAP"'}look.{0,'"$GAP_SHORT"'} rows[^.]{0,'"$GAP"'}tester[^.]{0,'"$GAP"'}run.{0,'"$GAP_SHORT"'} rows[^.]{0,'"$GAP"'}exit code' "$Y"
has "playtest: only stale rows are done again" 'Only stale rows are done again' "$Y"
has "playtest: runs the gate before the stop block" 'playtest-verdict --rev.{0,'"$GAP"'}before the stop block' "$Y"
has "playtest: never writes accepted, and not in the loop" 'never write .?accepted.? yourself' "$Y"
has "playtest: the stop block shows Changed: lines" 'Proof:.{0,'"$GAP"'}Changed:' "$Y"
has "playtest: an owner-accepted slice gives ready (owner accepted: ...)" 'owner accepts[^.]{0,'"$GAP"'}not .?Verdict: merge[^.]{0,'"$GAP"'}ready \(owner accepted' "$Y"
# the agents
has "test-author: covers Must not break lines" 'Must not break' "$(flat "$author")"
has "reviewer: covers Must not break lines" 'Must not break' "$(flat "$reviewer")"
has "manual-tester: one saved file per line" 'one file per line' "$(flat "$tester")"
# the fast track
# A skill and the shared procedure it follows are read together: a rule may stand in either.
readonly SHIP_DOC=kit/docs/ship-workflow.md
ft="$(flat "$SHIP_DOC")"; fs="$(flat kit/skills/auto-ship/SKILL.md) $ft"; fp="$(flat kit/skills/approve-ship/SKILL.md) $ft"; drv="$(flat kit/docs/code-host-driver.md)"
has "fast track: the plan comes at step 1" 'Proof: <test\|run\|look\|late>' "$ft"
has "fast track: no agent-kit.json keeps plan and record under the git common dir" 'git common dir>/agent-kit/proof/<branch>' "$ft"
has "fast track: the record is written before the merge, with the fast track verdict" 'Verdict: ready \(fast track: <cr link>\)' "$ft"
has "fast track: a check row for a project with no check key" '✅ pass \(run\) \| check \|' "$ft"
has "auto-ship: merge passes --record" 'code-host merge <cr>[^.]{0,'"$GAP"'}--record' "$fs"
has "approve-ship: the owner's merge carries --record" 'code-host merge <cr>[^.]{0,'"$GAP"'}--record' "$fp"
has "auto-ship: no item id lands with a merge, without --message" 'no item id[^.]{0,'"$GAP"'}`merge`.{0,'"$GAP"'}Leave out `--message`' "$fs"
has "approve-ship: no item id gets the merge method, without --message" 'no item id[^.]{0,'"$GAP"'}--method merge --record' "$fp"
has "auto-ship: the body is composed first, with --body-only" 'landing-message <cr> --item <N> --body-only' "$fs"
has "approve-ship: the body is composed first, with --body-only" 'landing-message <cr> --item <N> --body-only' "$fp"
has "auto-ship: the merge takes the composed text with the squash method" 'code-host merge <cr> --method squash --message "\$\(cat <file>\)"' "$fs"
has "approve-ship: the merge takes the composed text with the squash method" 'code-host merge <cr> --method squash --message "\$\(cat <file>\)"' "$fp"
has "auto-ship: a failed compose is a blocker" 'non-zero exit is a blocker' "$fs"
has "approve-ship: a failed compose says nothing is merged" 'non-zero exit means nothing is merged' "$fp"
hasnt "auto-ship: no command substitution of landing-message" '\$\(kit-bin/landing/landing-message' "$fs"
hasnt "approve-ship: no command substitution of landing-message" '\$\(kit-bin/landing/landing-message' "$fp"
hasnt "fast track: no command substitution of landing-message" '\$\(kit-bin/landing/landing-message' "$ft"
hasnt "auto-ship: the project's land command is not the fast track's way to land" 'run it from the branch|When the project has a `land` command' "$fs"
hasnt "auto-ship: no land command in the merge step" 'land command' "$(for f in kit/skills/auto-ship/SKILL.md "$SHIP_DOC"; do sed -n '/^## Merge/,/^## /p' "$f"; done | grep -v 'Do not run the project')"
hasnt "approve-ship: the land command is not given to the owner" 'land` command, run from the branch' "$fp"
hasnt "fast track: no merge commit with two messages" 'Merge <branch> into <base>' "$ft"
has "fast track: a host without change requests runs the steps open printed, which the driver alone lists" 'steps .?kit-bin/host/code-host open.? printed' "$ft"
has "approve-ship: a host without change requests runs the steps open printed" 'steps .?kit-bin/host/code-host open.? printed' "$fp"
hasnt "fast track: no second list of the git commands" 'git merge --squash' "$ft"
hasnt "approve-ship: no second list of the git commands" 'git merge --squash' "$fp"
gd="$(flat kit/bin/host/code-host-git)"
has "git driver: the steps start with the staged-files check, in the base folder, not the worktree" 'in the folder that has .{0,'"$GAP_CLOSE"'} checked out[^.]{0,'"$GAP"'}not in the item.s worktree[^.]{0,'"$GAP"'}git diff --cached --quiet[^.]{0,'"$GAP"'}staged files are a blocker' "$gd"
has "git driver: fetch, switch only on another branch, squash, commit, check, push" 'git fetch .{0,'"$GAP_CLOSE"'}git switch .{0,'"$GAP_CLOSE"'}only when that folder is on another branch.{0,'"$GAP_CLOSE"'}git merge --squash.{0,'"$GAP_CLOSE"'}git commit -F.{0,'"$GAP_NEAR"'}--check HEAD.{0,'"$GAP_CLOSE"'}git push' "$gd"
has "auto-ship: step 1 writes the composed body to a file" 'landing-message <cr> --item <N> --body-only > <file>' "$fs"
has "approve-ship: step 1 writes the composed body to a file" 'landing-message <cr> --item <N> --body-only > <file>' "$fp"
has "auto-ship: step 2 passes the file's text" '--message "\$\(cat <file>\)"' "$fs"
has "approve-ship: step 2 passes the file's text" '--message "\$\(cat <file>\)"' "$fp"
hasnt "auto-ship: the body is not kept in a variable" 'in a variable' "$fs"
hasnt "approve-ship: the body is not kept in a variable" 'in a variable' "$fp"
has "auto-ship: an empty --message is refused by the front door" 'empty.{0,'"$GAP_CLOSE"'}refused' "$fs"
has "driver contract: an empty --message is refused" 'empty.{0,'"$GAP_CLOSE"'}--message.{0,'"$GAP_CLOSE"'}refused|--message.{0,'"$GAP_CLOSE"'}empty.{0,'"$GAP_CLOSE"'}refused' "$drv"
has "driver contract: a squash with a message lands the CR's title as the subject" 'squash.{0,'"$GAP"'}subject is the CR.s title' "$drv"
has "driver contract: merge takes --record at the front door and strips it" '--record.{0,'"$GAP"'}strips' "$drv"
has "stages: the fast track merge needs --record, and the release merge is not an item" 'code-host merge.{0,'"$GAP"'}--record.{0,'"$GAP"'}ready \(fast track: <url>\).{0,'"$GAP"'}proof/<branch>.{0,'"$GAP"'}check. row.{0,'"$GAP"'}release merge is not an item' "$S"
# late lines
rel="$(flat kit/skills/release/SKILL.md)"
has "stages: late lines are proven by /release, --release refuses a late row with no later pass" 'Late lines.{0,'"$GAP"'}--release.{0,'"$GAP"'}refuses a .?late.? row with no later .?pass' "$S"
has "stages: the exception heading is the way out" 'After release \(exception\).{0,'"$GAP"'}- <id>: <reason>' "$S"
has "stages: a missing plan stays a warning for now" 'missing plan stays a warning' "$S"
has "release step 4: the tester adds a pass row for each late row" 'late.{0,'"$GAP"'}row.{0,'"$GAP"'}add a .?pass.? row' "$rel"
has "release step 7: runs playtest-verdict --release" 'playtest-verdict --release' "$rel"
exit "$fails"
