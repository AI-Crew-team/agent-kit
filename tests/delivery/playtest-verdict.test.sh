#!/usr/bin/env bash
# kit/bin/gates/playtest-verdict [--rev REF] FILE: exit 0 when FILE's last two non-empty lines are `Head: <sha>` and
# `Verdict: ready` (or `ready (owner accepted: ...)`) and REF (default HEAD) is Head, or reaches it through merges of
# commits already in the base ref; 1 (one line) otherwise; 2 on a malformed file or bad input. Fixture repo is made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly SHA_ABBREV=7
readonly SHA_ABBREV_LONG=9
readonly SHA_ONE_SHORT=39
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
fv="$src/kit/bin/gates/playtest-verdict"

repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
git -C "$repo" remote add origin "$tmp/origin.git"   # a remote named origin, so the default base stays origin/<branch> (the refs below fake its fetches)
g() { git -C "$repo" "$@"; }
sha() { g rev-parse "$1"; }
commit() { echo "$1" >"$repo/$1.txt"; g add "$1.txt"; g commit -q -m "$1"; }   # commit NAME: a new file on the current branch
merge() { g merge -q --no-ff --no-edit "$1" >/dev/null 2>&1; }                 # merge BRANCH into the current branch

# History (names are branches or tags):
#   main:    c0 - m1 - m2             origin/main = m1 for now (m2 is not in the base yet)
#   feature: c0 - h(H) - M1(+m1) - M2(+m2) - M3(+d1) - f1 - M4(+s1)
#   d1 is on `dev`, s1 on `side`, both from c0; origin/dev = d1; s1 is in no base.
commit c0; g tag c0
g branch dev; g branch side; g checkout -q dev; commit d1; g checkout -q side; commit s1
g checkout -q -b feature c0; commit h;           g tag H
g checkout -q main; commit m1; g update-ref refs/remotes/origin/main "$(sha main)"
g checkout -q feature; merge main;                g tag M1
g checkout -q main; commit m2
g checkout -q feature; merge main;                g tag M2
g update-ref refs/remotes/origin/dev "$(sha dev)"
merge dev;                                        g tag M3
commit f1;                                        g tag F1
merge side;                                       g tag M4
H="$(sha H)"; M1="$(sha M1)"; M2="$(sha M2)"; M3="$(sha M3)"; F1="$(sha F1)"; M4="$(sha M4)"
[ "$(g rev-parse M1^1)" = "$H" ] && [ "$(g rev-parse M2^1)" = "$M1" ] && [ "$(g rev-parse M4^1)" = "$F1" ] || { echo "  fixture: history is not as drawn"; fails=$((fails+1)); }

doc() {   # doc FILE HEAD VERDICT: a playtest.md with a body and the two closing lines
  printf '# Playtest\n\nSummary.\n\nHead: %s\nVerdict: %s\n' "$2" "$3" >"$1"
}
f="$tmp/playtest.md"
run() { ( cd "${DIR:-$repo}" && "$fv" "$@" 2>&1 ); }
unwarned() { grep -v '^playtest-verdict: warning: ' <<<"$1" || true; }   # a missing proof plan is a warning on a passing run (stages.md, "What done means")
oneline() {   # oneline LABEL OUTPUT: exactly one non-empty line
  [ -n "$2" ] && [ "$(printf '%s\n' "$2" | wc -l | tr -d ' ')" = 1 ] || { echo "  $1: expected one line, got: ${2:-nothing}"; fails=$((fails+1)); }
}

# --- exit 0: same commit ------------------------------------------------------------------------------------------------------------------
g checkout -q --detach "$H"
doc "$f" "$H" ready
out="$(run "$f")"; rc=$?; check "ready, HEAD is Head" 0 "$rc"
doc "$f" "$H" "ready (owner accepted: the preview is down, owner saw it elsewhere)"
out="$(run "$f")"; rc=$?; check "ready (owner accepted: ...)" 0 "$rc"
# The autoloop's own form passes exactly as the owner's does
doc "$f" "$H" "ready (autoloop accepted: 2 open findings, listed in the summary)"
out="$(run "$f")"; rc=$?; check "ready (autoloop accepted: ...)" 0 "$rc"; [ -z "$(unwarned "$out")" ] || { echo "  autoloop accepted: a passing verdict printed: $out"; fails=$((fails+1)); }
doc "$f" "$H" "ready (autoloop accepted: x)"
out="$(run "$f")"; rc=$?; check "ready (autoloop accepted: x), a one-letter reason" 0 "$rc"
doc "$f" "$H" "ready"
printf '# Playtest\nHead: %s\nVerdict: ready\n\n\n' "$H" >"$f"
out="$(run "$f")"; rc=$?; check "trailing blank lines are ignored" 0 "$rc"
printf 'Head: %s\nVerdict: ready' "$H" >"$f"
out="$(run "$f")"; rc=$?; check "just the two lines, no final newline" 0 "$rc"
printf 'Head: %s\nHead: %s\nVerdict: ready\n' "$M1" "$H" >"$f"
out="$(run "$f")"; rc=$?; check "only the last two lines count" 0 "$rc"

# --- exit 1: the verdict text -----------------------------------------------------------------------------------------------------------
for v in "not ready" "ready!" "readyish" "ready (owner accepted: x" "ready (owner accepted: x) and more" "ready (owner accepted x)" "ready (accepted: x)" "Ready" "ready, mostly" "ready ()" "not ready (owner accepted: x)" "ready (owner accepted: )" "ready (owner accepted: x) not ready (y)" "ready (autoloop accepted: )" "ready (autoloop accepted:    )" "ready (autoloop accepted:)" "ready (autoloop accepted: x" "ready (autoloop accepted: x) and more" "ready (autoloop accepted x)" "ready (autoloop: x)" "ready (autoloop accepted)" "ready (Autoloop accepted: x)" "ready autoloop accepted: x" "not ready (autoloop accepted: x)" "ready (autoloop accepted: x) not ready (y)" "ready (autoloop accepted: x) (owner accepted: y)"; do
  doc "$f" "$H" "$v"
  out="$(run "$f")"; rc=$?; check "verdict '$v'" 1 "$rc"
  oneline "verdict '$v'" "$out"; contains "verdict '$v' says not ready" "not ready" "$out"
done
doc "$f" "$H" "ready"; out="$(run "$f")"; rc=$?; check "control: ready on the same commit" 0 "$rc"

# --- exit 2: the file is malformed or missing --------------------------------------------------------------------------------------
bad() {   # bad LABEL CONTENT: the file holds CONTENT (as is); exit 2 and a message
  printf '%s' "$2" >"$f"; out="$(run "$f")"; rc=$?; check "$1" "$EXIT_USAGE" "$rc"
  [ -n "$out" ] || { echo "  $1: no message"; fails=$((fails+1)); }
}
bad "empty file" ""
bad "only a Head line" $'Head: '"$H"$'\n'
bad "only a Verdict line" $'Verdict: ready\n'
bad "Verdict before Head" $'Verdict: ready\nHead: '"$H"$'\n'
bad "a line between Head and Verdict" $'Head: '"$H"$'\nnotes\nVerdict: ready\n'
bad "text after the Verdict" $'Head: '"$H"$'\nVerdict: ready\nthanks\n'
bad "Head is short" $'Head: '"${H:0:$SHA_ONE_SHORT}"$'\nVerdict: ready\n'
bad "Head is long" $'Head: '"${H}0"$'\nVerdict: ready\n'
bad "Head is not hex" $'Head: '"${H:0:$SHA_ONE_SHORT}"$'z\nVerdict: ready\n'
bad "Head is a branch name" $'Head: feature\nVerdict: ready\n'
bad "bold Verdict" $'Head: '"$H"$'\n**Verdict:** ready\n'
bad "bold Head" $'**Head:** '"$H"$'\nVerdict: ready\n'
bad "bold verdict text" $'Head: '"$H"$'\nVerdict: **ready**\n'
bad "backticked sha" $'Head: `'"$H"$'`\nVerdict: ready\n'
bad "list marker on Head" $'- Head: '"$H"$'\nVerdict: ready\n'
bad "list marker on Verdict" $'Head: '"$H"$'\n- Verdict: ready\n'
bad "quote marker" $'> Head: '"$H"$'\nVerdict: ready\n'
bad "heading marker" $'Head: '"$H"$'\n# Verdict: ready\n'
bad "a different key" $'Head: '"$H"$'\nResult: ready\n'
out="$(run "$tmp/no-such-file.md")"; rc=$?; check "file does not exist" "$EXIT_USAGE" "$rc"; [ -n "$out" ] || { echo "  missing file: no message"; fails=$((fails+1)); }
out="$(run "$tmp")"; rc=$?; check "file is a folder" "$EXIT_USAGE" "$rc"

# --- exit 2: usage and git errors ---------------------------------------------------------------------------------------------------
doc "$f" "$H" ready
out="$(run)"; rc=$?; check "no argument" "$EXIT_USAGE" "$rc"; [ -n "$out" ] || { echo "  no argument: no message"; fails=$((fails+1)); }
out="$(run "$f" "$f")"; rc=$?; check "two files" "$EXIT_USAGE" "$rc"
out="$(run --nope "$f")"; rc=$?; check "unknown flag" "$EXIT_USAGE" "$rc"
out="$(run --rev)"; rc=$?; check "--rev without a value" "$EXIT_USAGE" "$rc"
out="$(run --rev "$H")"; rc=$?; check "--rev REF but no file" "$EXIT_USAGE" "$rc"
out="$(run --rev no-such-ref "$f")"; rc=$?; check "REF is not a commit" "$EXIT_USAGE" "$rc"; [ -n "$out" ] || { echo "  bad ref: no message"; fails=$((fails+1)); }
out="$(DIR="$tmp" run "$f")"; rc=$?; check "not in a git worktree" "$EXIT_USAGE" "$rc"
out="$(run "$f")"; rc=$?; check "control: still exit 0 after the usage errors" 0 "$rc"

# --- exit 1: Head and REF -----------------------------------------------------------------------------------------------------------
g checkout -q --detach "$M4"
doc "$f" "$H" ready
out="$(run "$f")"; rc=$?; check "HEAD (M4) is not Head and not reached through allowed merges" 1 "$rc"; oneline "HEAD not allowed" "$out"
doc "$f" "$H" "ready (autoloop accepted: two findings are listed)"
out="$(run "$f")"; rc=$?; check "autoloop accepted, but HEAD (M4) is not Head and not reached through allowed merges" 1 "$rc"; oneline "autoloop accepted, wrong Head" "$out"
doc "$f" "$H" ready
doc "$f" "$F1" ready                                                         # F1 -> M4, which merges s1: in no base
out="$(run --rev "$M4" "$f")"; rc=$?; check "merge of a commit that is not in the base" 1 "$rc"; oneline "merge not in base" "$out"
contains "names that merge" "${M4:0:$SHA_ABBREV}" "$out"
doc "$f" "$M3" ready                                                         # M3 -> F1, a plain commit
out="$(run --rev "$F1" "$f")"; rc=$?; check "a plain commit on the way" 1 "$rc"; oneline "plain commit" "$out"
contains "names the plain commit" "${F1:0:$SHA_ABBREV}" "$out"

# Head not an ancestor of REF
doc "$f" "$M4" ready
out="$(run --rev "$F1" "$f")"; rc=$?; check "Head is newer than REF" 1 "$rc"; oneline "Head newer" "$out"
doc "$f" "$(sha dev)" ready
out="$(run --rev "$M1" "$f")"; rc=$?; check "Head is on another branch" 1 "$rc"; oneline "Head elsewhere" "$out"

# --- --rev, and the default HEAD ---------------------------------------------------------------------------------------------------
doc "$f" "$H" ready
g update-ref refs/remotes/origin/main "$(sha main)"                          # base now holds m1 and m2
out="$(run --rev "$H" "$f")"; rc=$?; check "--rev equal to Head" 0 "$rc"
out="$(run --rev "$M1" "$f")"; rc=$?; check "--rev one allowed merge after Head" 0 "$rc"
doc "$f" "$H" "ready (autoloop accepted: two findings are listed)"
out="$(run --rev "$M1" "$f")"; rc=$?; check "autoloop accepted, one allowed merge after Head" 0 "$rc"
out="$(run --rev "$M2" "$f")"; rc=$?; check "autoloop accepted, two allowed merges after Head" 0 "$rc"
out="$(run --rev "$M3" "$f")"; rc=$?; check "autoloop accepted, the merge of d1 is not allowed (base is origin/main)" 1 "$rc"; oneline "autoloop accepted, merge not in base" "$out"
contains "autoloop accepted: names the merge" "${M3:0:$SHA_ABBREV}" "$out"
doc "$f" "$M1" "ready (autoloop accepted: two findings are listed)"
out="$(run --rev "$H" "$f")"; rc=$?; check "autoloop accepted, Head is newer than REF" 1 "$rc"
doc "$f" "$H" ready
out="$(run --rev "$M2" "$f")"; rc=$?; check "--rev two allowed merges after Head (base holds m1 and m2)" 0 "$rc"
out="$(run --rev M2 "$f")"; rc=$?; check "--rev as a tag name" 0 "$rc"
out="$(run --rev "${M2:0:$SHA_ABBREV_LONG}" "$f")"; rc=$?; check "--rev as an abbreviated sha" 0 "$rc"
out="$(run "$f")"; rc=$?; check "default REF is HEAD (M4): not allowed" 1 "$rc"
g checkout -q --detach "$M2"
out="$(run "$f")"; rc=$?; check "default REF is HEAD (M2): allowed" 0 "$rc"
g checkout -q feature
doc "$f" "$H" ready
out="$(run --rev "$H" "$f")"; rc=$?; check "--rev with a branch checked out" 0 "$rc"
out="$(run --rev "$M1" "$f")"; rc=$?; check "--rev M1 while HEAD is the branch tip" 0 "$rc"
out="$(run "$f")"; rc=$?; check "same file, default REF is the branch tip" 1 "$rc"

# the base ref moves back: m2 is not in the base, so M2 is not an allowed merge. The local dev branch counts beside the base,
# so these three lines name a local dev branch `lag` that holds m1 only (the default dev branch, local main, holds m2 and would pass M2).
g branch lag "$(sha main)~1"
printf '{"base": "origin/main", "environments": {"dev": {"branch": "lag"}}}\n' >"$tmp/lag.json"; export AGENT_KIT_PROJECT="$tmp/lag.json"
g update-ref refs/remotes/origin/main "$(sha main~1)"
out="$(run --rev "$M2" "$f")"; rc=$?; check "M2 merges m2, which the base lacks" 1 "$rc"; oneline "m2 not in base" "$out"
contains "names M2" "${M2:0:$SHA_ABBREV}" "$out"
doc "$f" "$M1" ready
out="$(run --rev "$M2" "$f")"; rc=$?; check "Head M1, REF M2, m2 not in the base" 1 "$rc"
out="$(run --rev "$M1" "$f")"; rc=$?; check "Head is REF, base does not matter" 0 "$rc"
doc "$f" "$H" ready
out="$(run --rev "$M2" "$f")"; rc=$?; check "M1 is fine, M2 is not: the failing commit is named" 1 "$rc"
lacks "does not name the good merge" "${M1:0:$SHA_ABBREV}" "$out"
unset AGENT_KIT_PROJECT
# The same history without `lag`: the dev branch is local main, which holds m2 (an item landed but not pushed), so M2 passes
out="$(run --rev "$M2" "$f")"; rc=$?; check "origin/main lacks m2, local main holds it: M2 passes" 0 "$rc"
doc "$f" "$M1" ready
out="$(run --rev "$M2" "$f")"; rc=$?; check "Head M1, REF M2, m2 only in local main" 0 "$rc"
g update-ref refs/remotes/origin/main "$(sha main)"

# --- the base ref: .base, else origin/<environments.dev.branch>, else origin/main ------------------------------------------------------
doc "$f" "$M2" ready                                                         # M2 -> M3 merges d1 (on origin/dev only)
out="$(run --rev "$M3" "$f")"; rc=$?; check "no adapter: base is origin/main, d1 is not in it" 1 "$rc"; oneline "d1 not in origin/main" "$out"
contains "names M3" "${M3:0:$SHA_ABBREV}" "$out"
adapter="$tmp/adapter.json"; export AGENT_KIT_PROJECT="$adapter"
printf '{"environments": {"dev": {"branch": "dev"}}}\n' >"$adapter"
out="$(run --rev "$M3" "$f")"; rc=$?; check "environments.dev.branch: base is origin/dev" 0 "$rc"
printf '{"base": "origin/main", "environments": {"dev": {"branch": "lag"}}}\n' >"$adapter"
out="$(run --rev "$M3" "$f")"; rc=$?; check "base beats environments.dev.branch (local dev branch lag lacks d1 too; origin/lag would be exit 2)" 1 "$rc"
printf '{"base": "origin/main", "environments": {"dev": {"branch": "dev"}}}\n' >"$adapter"
out="$(run --rev "$M3" "$f")"; rc=$?; check "an explicit base does not shut out the local dev branch (it holds d1)" 0 "$rc"
printf '{"base": "origin/dev"}\n' >"$adapter"
out="$(run --rev "$M3" "$f")"; rc=$?; check "base: origin/dev" 0 "$rc"
printf '{"check": "true"}\n' >"$adapter"
out="$(run --rev "$M3" "$f")"; rc=$?; check "adapter with neither key: origin/main" 1 "$rc"
printf '{"environments": {"dev": {"branch": "dev"}}}\n' >"$adapter"
doc "$f" "$M3" ready
out="$(run --rev "$M4" "$f")"; rc=$?; check "origin/dev lacks s1" 1 "$rc"
doc "$f" "$H" ready
out="$(run --rev "$M3" "$f")"; rc=$?; check "H to M3: M1 merges m1, which origin/dev (d1) lacks" 1 "$rc"
g update-ref refs/remotes/origin/dev "$M3"                         # origin/dev now holds everything up to M3
out="$(run --rev "$M3" "$f")"; rc=$?; check "origin/dev holds m1, m2 and d1: whole chain allowed" 0 "$rc"
unset AGENT_KIT_PROJECT

# --- a base ref that does not resolve to a commit is exit 2, naming the ref (a broken setup, not "not ready") ----------------------
export AGENT_KIT_PROJECT="$adapter"
doc "$f" "$H" ready                                                          # Head is not REF, so the base is needed
printf '{"base": "origin/nope"}\n' >"$adapter"
out="$(run --rev "$M1" "$f")"; rc=$?; check "base: origin/nope does not exist" "$EXIT_USAGE" "$rc"
contains "names the missing base" "origin/nope" "$out"
printf '{"environments": {"dev": {"branch": "nobranch"}}}\n' >"$adapter"
out="$(run --rev "$M1" "$f")"; rc=$?; check "environments.dev.branch names a branch with no origin/ ref" "$EXIT_USAGE" "$rc"
contains "names origin/nobranch" "origin/nobranch" "$out"
printf '{"check": "true"}\n' >"$adapter"
mainref="$(sha origin/main)"; g update-ref -d refs/remotes/origin/main
out="$(run --rev "$M1" "$f")"; rc=$?; check "default origin/main was never fetched" "$EXIT_USAGE" "$rc"
contains "names origin/main" "origin/main" "$out"
g update-ref refs/remotes/origin/main "$mainref"
printf '{"base": "%s"}\n' "$(g rev-parse "$H^{tree}")" >"$adapter"
out="$(run --rev "$M1" "$f")"; rc=$?; check "base resolves to a tree, not a commit" "$EXIT_USAGE" "$rc"
printf '{"base": "origin/main"}\n' >"$adapter"
out="$(run --rev "$M1" "$f")"; rc=$?; check "control: a base that exists works again" 0 "$rc"
unset AGENT_KIT_PROJECT

# --- Head only reachable as a second parent, not on the first-parent path --------------------------------------------------------------
g checkout -q -b alt c0; commit a1; g tag A1
g checkout -q -b alt2 c0; commit x1
merge alt;                                                                    # alt2: c0 - x1 - N(+a1)
N="$(sha HEAD)"
g update-ref refs/remotes/origin/x "$(sha A1)"
printf '{"base": "origin/x"}\n' >"$tmp/adapter.json"; export AGENT_KIT_PROJECT="$tmp/adapter.json"
doc "$f" "$(sha A1)" ready
out="$(run --rev "$N" "$f")"; rc=$?; check "Head is N's second parent: not on the first-parent path" 1 "$rc"; oneline "second-parent Head" "$out"
unset AGENT_KIT_PROJECT

# --- no origin remote and no refs/remotes/origin/*: the default base is the local dev branch ------------------------------
# solo: c0 - h(H) on `feature`; main = c0 - m1 - m2; feature merges m1 (M1), then m2 (M2); local `dev` = m1.
solo="$tmp/solo"; git init -q -b main "$solo"
git -C "$solo" config user.email t@example.com; git -C "$solo" config user.name t; git -C "$solo" config commit.gpgsign false
s() { git -C "$solo" "$@"; }
scommit() { echo "$1" >"$solo/$1.txt"; s add "$1.txt"; s commit -q -m "$1"; }
scommit c0; s checkout -q -b feature; scommit h; SH="$(s rev-parse HEAD)"
s checkout -q main; scommit m1; s branch dev
s checkout -q feature; s merge -q --no-ff --no-edit main >/dev/null 2>&1; SM1="$(s rev-parse HEAD)"
s checkout -q main; scommit m2
s checkout -q feature; s merge -q --no-ff --no-edit main >/dev/null 2>&1; SM2="$(s rev-parse HEAD)"
[ -z "$(s remote)" ] && [ -z "$(s for-each-ref refs/remotes)" ] || { echo "  fixture: solo has a remote or remote refs"; fails=$((fails+1)); }
doc "$f" "$SH" ready
unset AGENT_KIT_PROJECT; DIR="$solo"
out="$(run --rev "$SM2" "$f")"; rc=$?; check "no remote, no refs, no adapter: base is the local main (holds m1 and m2)" 0 "$rc"
export AGENT_KIT_PROJECT="$tmp/solo-adapter.json"
printf '{"check": "true"}\n' >"$AGENT_KIT_PROJECT"
out="$(run --rev "$SM2" "$f")"; rc=$?; check "no remote, adapter with neither key: base is the local main" 0 "$rc"
printf '{"environments": {"dev": {"branch": "dev"}}}\n' >"$AGENT_KIT_PROJECT"
out="$(run --rev "$SM1" "$f")"; rc=$?; check "no remote: base is the local dev branch, which holds m1" 0 "$rc"
out="$(run --rev "$SM2" "$f")"; rc=$?; check "no remote: the local dev branch lacks m2" 1 "$rc"; oneline "m2 not in the local dev branch" "$out"
contains "names the base" "dev" "$out"
printf '{"base": "dev", "environments": {"dev": {"branch": "main"}}}\n' >"$AGENT_KIT_PROJECT"
out="$(run --rev "$SM2" "$f")"; rc=$?; check "no remote, explicit base dev lacks m2, but the local dev branch (main) holds it" 0 "$rc"
printf '{"base": "dev", "environments": {"dev": {"branch": "lag"}}}\n' >"$AGENT_KIT_PROJECT"
s branch lag "$(s rev-parse main)~1"
out="$(run --rev "$SM2" "$f")"; rc=$?; check "no remote: an explicit base beats environments.dev.branch (both lack m2)" 1 "$rc"
printf '{"base": "main", "environments": {"dev": {"branch": "dev"}}}\n' >"$AGENT_KIT_PROJECT"
out="$(run --rev "$SM2" "$f")"; rc=$?; check "no remote: an explicit base of main beats the dev branch" 0 "$rc"
printf '{"environments": {"dev": {"branch": "nobranch"}}}\n' >"$AGENT_KIT_PROJECT"
out="$(run --rev "$SM2" "$f")"; rc=$?; check "no remote: a dev branch that does not exist is still exit 2" "$EXIT_USAGE" "$rc"
contains "no remote: names the missing branch" "nobranch" "$out"
# an origin ref without a remote still counts as origin: the base stays origin/<branch>
printf '{"check": "true"}\n' >"$AGENT_KIT_PROJECT"
s update-ref refs/remotes/origin/main "$(s rev-parse main~1)"
out="$(run --rev "$SM2" "$f")"; rc=$?; check "no remote but an origin ref lacking m2: local main holds it, so SM2 passes" 0 "$rc"
printf '{"base": "origin/main", "environments": {"dev": {"branch": "dev"}}}\n' >"$AGENT_KIT_PROJECT"
out="$(run --rev "$SM2" "$f")"; rc=$?; check "no remote but an origin ref: origin/main and the local dev branch both lack m2" 1 "$rc"
oneline "origin/main and local dev lack m2" "$out"; contains "names SM2" "${SM2:0:$SHA_ABBREV}" "$out"
printf '{"check": "true"}\n' >"$AGENT_KIT_PROJECT"
s update-ref -d refs/remotes/origin/main
# an origin remote without any fetched ref keeps origin/<branch> (and fails like a never-fetched base)
s remote add origin "$tmp/solo-origin.git"
out="$(run --rev "$SM2" "$f")"; rc=$?; check "origin remote, nothing fetched: base stays origin/main" "$EXIT_USAGE" "$rc"
contains "origin remote: names origin/main" "origin/main" "$out"
printf '{"environments": {"dev": {"branch": "dev"}}}\n' >"$AGENT_KIT_PROJECT"
out="$(run --rev "$SM2" "$f")"; rc=$?; check "origin remote, nothing fetched: base stays origin/dev" "$EXIT_USAGE" "$rc"
contains "origin remote: names origin/dev" "origin/dev" "$out"
unset AGENT_KIT_PROJECT DIR

# --- a merge after Head passes when its other parent is in the LOCAL dev branch, whatever origin/<dev> holds ---------------
# ldev (local dev branch): c0 - l1. origin/ldev is behind at c0 (the item landed on ldev but was never pushed).
# lfeat: c0 - lh(LH) - LM(+ldev). lother: c0 - o1, in no dev branch.
g checkout -q -b ldev c0; commit l1
g update-ref refs/remotes/origin/ldev "$(sha c0)"
g checkout -q -b lother c0; commit o1
g checkout -q -b lfeat c0; commit lh; g tag LH
merge ldev;                                                                   g tag LM
LH="$(sha LH)"; LM="$(sha LM)"
export AGENT_KIT_PROJECT="$tmp/ldev.json"; printf '{"environments": {"dev": {"branch": "ldev"}}}\n' >"$AGENT_KIT_PROJECT"
doc "$f" "$LH" ready
out="$(run --rev "$LM" "$f")"; rc=$?; check "LM merges l1, which only the local ldev holds (origin/ldev is behind)" 0 "$rc"
out="$(run --rev "$LH" "$f")"; rc=$?; check "control: REF equal to Head" 0 "$rc"
g checkout -q --detach "$LM"
out="$(run "$f")"; rc=$?; check "default REF is HEAD (LM)" 0 "$rc"
g checkout -q ldev; commit l2; g checkout -q --detach "$LM"
out="$(run --rev "$LM" "$f")"; rc=$?; check "the local dev branch moved on past l1: LM still passes" 0 "$rc"
printf '{"base": "origin/ldev", "environments": {"dev": {"branch": "ldev"}}}\n' >"$AGENT_KIT_PROJECT"
out="$(run --rev "$LM" "$f")"; rc=$?; check "an explicit base origin/ldev (behind) does not hide the local dev branch" 0 "$rc"
printf '{"environments": {"dev": {"branch": "ldev"}}}\n' >"$AGENT_KIT_PROJECT"
# a merge whose other parent is NOT in the local dev branch still fails
g checkout -q lfeat; merge lother; g tag LM2; LM2="$(sha LM2)"
out="$(run --rev "$LM2" "$f")"; rc=$?; check "LM2 merges o1, which the local dev branch lacks" 1 "$rc"; oneline "o1 not in local dev" "$out"
contains "names LM2" "${LM2:0:$SHA_ABBREV}" "$out"
doc "$f" "$LM" ready
out="$(run --rev "$LM2" "$f")"; rc=$?; check "Head LM, one merge of o1 after it" 1 "$rc"
# own work after Head is still not allowed, even beside a good merge
g checkout -q -b lfeat2 "$LM"; commit lf; g tag LF; LF="$(sha LF)"
doc "$f" "$LH" ready
out="$(run --rev "$LF" "$f")"; rc=$?; check "a plain commit after the merge from the local dev branch" 1 "$rc"; oneline "plain commit after LM" "$out"
contains "names the plain commit" "${LF:0:$SHA_ABBREV}" "$out"
unset AGENT_KIT_PROJECT

# --- the door check (a folder with playtest-handoff.md) ---------------------------------------------------------------------------------------
# FILE sits in the item's handoff folder. The check runs only there, and only on a verdict that is otherwise ready. Each slice's last
# review (highest N in its folder, among the review-N.md paths the handoff names in backticks) needs a `Door:` line; a two-way line needs
# `(reason: ...)` unless `Door candidates: none`; item.md needs `Door: <one-way|two-way> (playtest, <date>)`; one-way slice, two-way item: fail.
# Absolute paths in the handoff, the way the existing suites write them.
g checkout -q --detach "$H"
item="$tmp/item"; fi="$item/playtest.md"
sa="$item/slice-a"; sb="$item/slice-b"
none_line="Door candidates: none"; two="Door: two-way"
write_review() {   # write_review FILE CANDIDATES-LINE DOOR-LINE: an empty line argument leaves the line out
  mkdir -p "$(dirname "$1")"
  { printf '# Review\n\n### Done when\nmet\n\n### Correctness\nChecked the edge cases.\n'
    [ -z "$2" ] || printf '%s\n' "$2"
    [ -z "$3" ] || printf '%s\n' "$3"
    printf 'Axis: pass\n\nVerdict: merge\n'; } >"$1"
}
write_item() {   # write_item LINE...: item.md with a title and a size, then the given lines
  { printf 'Title: A made-up item\nSize: M (owner, 2026-12-01)\n'; printf '%s\n' "$@"; } >"$item/item.md"
}
write_handoff() {   # write_handoff PATH...: the handoff names these paths in backticks
  { printf '# Playtest handoff\n\nIntegration branch: feature\nHead: %s\nManual check: none\n\n' "$H"
    for p in "$@"; do printf -- '- `%s`\n' "$p"; done; } >"$item/playtest-handoff.md"
}
good_item() {   # two slices, two-way everywhere, the verdict ready for H
  rm -rf "$item"; mkdir -p "$sa" "$sb"
  write_review "$sa/review-1.md" "" ""                 # an older review without door lines: only the last one counts
  write_review "$sa/review-2.md" "$none_line" "$two"
  write_review "$sb/review-1.md" "$none_line" "$two"
  : >"$sa/brief.md"; : >"$sb/brief.md"
  write_handoff "$sa/brief.md" "$sa/review-1.md" "$sa/review-2.md" "$sb/brief.md" "$sb/review-1.md"
  write_item "Door: two-way (playtest, 2026-12-14)"
  doc "$fi" "$H" ready
}
door_ok() {   # door_ok LABEL: exit 0 and silent
  out="$(run "$fi")"; rc=$?; check "$1" 0 "$rc"
  [ -z "$(unwarned "$out")" ] || { echo "  $1: a passing verdict printed: $out"; fails=$((fails+1)); }
}
door_fail() {   # door_fail LABEL: exit 1, one `playtest-verdict: not ready: ...` line
  out="$(run "$fi")"; rc=$?; check "$1" 1 "$rc"; oneline "$1" "$out"
  contains "$1: says why in the usual form" "playtest-verdict: not ready: " "$out"
}

# D1: every slice's last review needs a Door: line; the highest N per folder is the last review
good_item;  door_ok "D1 control: two slices, valid door lines, an older review without any"
good_item; write_review "$sb/review-1.md" "$none_line" ""
door_fail "D1 the last review of slice-b has no Door: line"
contains "D1 names the review" "$sb/review-1.md" "$out"
contains "D1 says it has no Door: line" "has no Door: line" "$out"
good_item; write_review "$sa/review-2.md" "$none_line" ""
door_fail "D1 the last review of slice-a (review-2) has no Door: line, review-1 has none either"
contains "D1 names review-2" "$sa/review-2.md" "$out"
good_item; write_review "$sa/review-1.md" "$none_line" "$two"; write_review "$sa/review-2.md" "$none_line" ""
door_fail "D1 review-1 is fine but the last review (review-2) is not"
contains "D1 names the last review, not the older one" "$sa/review-2.md" "$out"
lacks "D1 does not name the older review" "$sa/review-1.md" "$out"
good_item; write_review "$sa/review-1.md" "$none_line" "$two"; write_review "$sa/review-2.md" "$none_line" "$two"
write_review "$sa/review-10.md" "$none_line" ""
write_handoff "$sa/review-1.md" "$sa/review-2.md" "$sa/review-10.md" "$sb/review-1.md"
door_fail "D1 review-10 is the last review of slice-a (10 is higher than 2), and it has no Door: line"
contains "D1 names review-10" "$sa/review-10.md" "$out"
good_item; write_review "$sa/review-9.md" "$none_line" ""; write_review "$sa/review-10.md" "$none_line" "$two"
write_handoff "$sa/review-9.md" "$sa/review-10.md" "$sb/review-1.md"
door_ok "D1 review-10 has the door line and review-9 does not: numbers compare as numbers"
good_item; write_review "$sa/review-2.md" "$none_line" ""; write_review "$sb/review-1.md" "$none_line" ""
door_fail "D1 two slices fail at once: still one line"

# D2: the format of the Door: line (^Door: (one-way|two-way)( \(.*\))?$); a one-way slice needs item.md to be one-way too
for badline in "Door: maybe" "Door: One-way" "Door: two-way and more" "  Door: two-way" "**Door:** two-way" "Door:two-way" "door: two-way" "Door: two-way(reason: x)" "  - Door: two-way" "-Door: two-way" "- **Door:** two-way"; do
  good_item; write_review "$sa/review-2.md" "$none_line" "$badline"
  door_fail "D2 not a Door: line: '$badline'"
  contains "D2 '$badline' counts as no Door: line" "has no Door: line" "$out"
done
good_item; write_review "$sa/review-2.md" "Door candidates: db/002_drop.sql" "Door: one-way"
write_item "Door: one-way (playtest, 2026-12-14)"
door_ok "D2 a bare 'Door: one-way' is a Door: line"
good_item; write_review "$sa/review-2.md" "Door candidates: db/002_drop.sql" "Door: one-way (drops the legacy_id column; a revert does not bring the values back)"
write_item "Door: one-way (playtest, 2026-12-14)"
door_ok "D2 'Door: one-way (what can't be undone)' with the item one-way: no reason needed on a one-way line"
good_item; write_review "$sa/review-2.md" "" "Door: one-way (sends an email)"
write_item "Door: one-way (playtest, 2026-12-14)"
door_ok "D2 a one-way slice needs no Door candidates line"
good_item; write_review "$sa/review-2.md" "$none_line" "Door: two-way (nothing stored or sent)"
door_ok "D2 two-way with a note in parentheses when the candidates line says none"

# D3: a two-way line needs (reason: ...) unless the same file's Door candidates: line says none
good_item; write_review "$sa/review-2.md" "Door candidates: db/002_drop.sql" "$two"
door_fail "D3 two-way, a path listed as a candidate, no reason"
contains "D3 names the review" "$sa/review-2.md" "$out"
good_item; write_review "$sa/review-2.md" "Door candidates: db/002_drop.sql, api/v1.json" "$two"
door_fail "D3 two-way, two candidates, no reason"
good_item; write_review "$sa/review-2.md" "Door candidates: db/002_drop.sql" "Door: two-way (reason: the migration only adds a nullable column, a revert drops it again)"
door_ok "D3 two-way with a reason when a path matched"
good_item; write_review "$sa/review-2.md" "Door candidates: db/002_drop.sql" "Door: two-way (reason: x)"
door_ok "D3 a one-letter reason is a reason"
for badreason in "Door: two-way (reason: )" "Door: two-way (reason:    )" "Door: two-way (reason:)" "Door: two-way (because it is fine)" "Door: two-way ()"; do
  good_item; write_review "$sa/review-2.md" "Door candidates: db/002_drop.sql" "$badreason"
  door_fail "D3 candidates listed and no real reason: '$badreason'"
done
good_item; write_review "$sa/review-2.md" "" "$two"
door_fail "D3 no Door candidates: line at all counts as a candidates line that lists paths: two-way without a reason fails"
good_item; write_review "$sa/review-2.md" "" "Door: two-way (reason: nothing stored or sent changes)"
door_ok "D3 no Door candidates: line, two-way with a reason"
good_item; write_review "$sa/review-2.md" "$none_line" "Door: two-way (reason: nothing stored or sent changes)"
door_ok "D3 candidates none and a reason too"
good_item; write_review "$sa/review-1.md" "Door candidates: db/002_drop.sql" "$two"
door_ok "D3 an older review that would fail the rule does not count"
good_item; write_review "$sb/review-1.md" "Door candidates: api/v1.json" "$two"
door_fail "D3 the rule applies to every slice's last review"
contains "D3 names slice-b's review" "$sb/review-1.md" "$out"

# D4: item.md in the handoff folder needs Door: <one-way|two-way> (playtest, <date>)
good_item; rm -f "$item/item.md"
door_fail "D4 no item.md"
contains "D4 names item.md" "item.md" "$out"
good_item; write_item
door_fail "D4 item.md has no Door: line"
contains "D4 names item.md and Door" "item.md" "$out"
good_item; write_item "Door: two-way (guess: only text, 2026-12-10)"
door_fail "D4 item.md has only the intake guess, not playtest's line"
good_item; write_item "Door: two-way (guess: only text, 2026-12-10)" "Door: two-way (playtest, 2026-12-14)"
door_ok "D4 the guess line and playtest's line side by side"
good_item; write_item "Door: two-way (playtest, 2026-12-14)" "Mutation: off (owner, /build, 2026-12-12)"
door_ok "D4 the door line among others"
for badline in "Door: two-way" "Door: two-way (playtest)" "Door: two-way (playtest, )" "Door: maybe (playtest, 2026-12-14)" "Door: Two-way (playtest, 2026-12-14)" "Door: two-way (playtest, 2026-12-14) extra" "- Door: two-way (playtest, 2026-12-14)" "**Door:** two-way (playtest, 2026-12-14)" "Door: two-way (Playtest, 2026-12-14)"; do
  good_item; write_item "$badline"
  door_fail "D4 item.md door line is not in the form: '$badline'"
done
good_item; write_item "Door: one-way (playtest, 2026-12-14)"
door_ok "D4 item one-way over two-way slices: allowed (a tiny change or the guess can make the item one-way)"

# D4b: the door line may carry a note in parentheses before (playtest, <date>)
good_item; write_review "$sa/review-2.md" "Door candidates: db/002_drop.sql" "Door: one-way (drops the price column)"
write_item "Door: one-way (drops the price column) (playtest, 2026-12-14)"
door_ok "D4b item.md 'Door: one-way (<what>) (playtest, <date>)' is accepted"
good_item; write_item "Door: two-way (playtest, 2026-12-14)"
door_ok "D4b item.md 'Door: two-way (playtest, <date>)' is still accepted"
good_item; write_item "Door: one-way (x)"
door_fail "D4b item.md 'Door: one-way (x)' has no (playtest, <date>) part and is still refused"
good_item; write_item "Door: one-way (drops the price column) (playtest)"
door_fail "D4b item.md note then '(playtest)' with no date is refused"

# D3b: nested parentheses inside the reason are part of the reason
good_item; write_review "$sa/review-2.md" "Door candidates: db/002_drop.sql" "Door: two-way (reason: the change is additive (a new column) only)"
door_ok "D3b a two-way reason with nested parentheses is a reason"
good_item; write_review "$sa/review-2.md" "Door candidates: db/002_drop.sql" "Door: two-way (reason: )"
door_fail "D3b an empty reason is still refused"

# D3c: reviewers write both lines as list bullets, sometimes with a sentence after the parentheses
reason="Door: two-way (reason: new script and new tests)"
for mark in "-" "*"; do
  good_item; write_review "$sa/review-2.md" "$mark Door candidates: none" "$mark $reason"
  door_ok "D3c both lines as '$mark' bullets"
  good_item; write_review "$sa/review-2.md" "$mark Door candidates: none" "$mark $two"
  door_ok "D3c '$mark Door candidates: none' counts as none: a bare two-way bullet under it passes"
done
good_item; write_review "$sa/review-2.md" "- $none_line" "$two"
door_ok "D3c a bare two-way line under a bulleted 'none'"
for line in "$reason. This matches the item's guess." "- $reason. This matches the item's guess." "- $reason This matches (see the brief)."; do
  good_item; write_review "$sa/review-2.md" "Door candidates: db/002_drop.sql" "$line"
  door_ok "D3c a sentence after the reason: '$line'"
done
good_item; write_review "$sa/review-2.md" "- Door candidates: db/002_drop.sql" ""
door_fail "D3c bulleted candidates and no Door: line"
contains "D3c says it has no Door: line" "has no Door: line" "$out"
for badreason in "- $two" "- Door: two-way (reason: ). It is fine (really)." "- Door: two-way (see below). Not a (reason: x)"; do
  good_item; write_review "$sa/review-2.md" "- Door candidates: db/002_drop.sql" "$badreason"
  door_fail "D3c bulleted candidates list a path and no reason: '$badreason'"
  contains "D3c '$badreason' is refused for the reason" "no (reason: ...)" "$out"
done
for line in "- Door: one-way (drops a column)" "* Door: one-way (drops a column). The rows are gone." "- Door: one-way"; do
  good_item; write_review "$sb/review-1.md" "- Door candidates: db/002_drop.sql" "$line"
  door_fail "D3c a slice says one-way, item.md two-way: '$line'"
  contains "D3c '$line' is refused for the one-way slice" "a slice review says Door: one-way" "$out"
done

# D5: an item is one-way when any slice is
good_item; write_review "$sb/review-1.md" "Door candidates: db/002_drop.sql" "Door: one-way (drops a column)"
write_item "Door: two-way (playtest, 2026-12-14)"
door_fail "D5 a slice says one-way and item.md says two-way"
contains "D5 says the door of item.md" "item.md" "$out"
write_item "Door: one-way (playtest, 2026-12-14)"
door_ok "D5 the same slice and item.md one-way"
good_item; write_review "$sa/review-1.md" "$none_line" "Door: one-way (an older review)"
door_ok "D5 a one-way in an older review does not count"
good_item; write_review "$sa/review-2.md" "$none_line" "Door: one-way"
write_item "Door: two-way (guess: only text, 2026-12-10)" "Door: two-way (playtest, 2026-12-14)"
door_fail "D5 one-way slice, item.md two-way beside its guess"

# D6: no slice reviews named (a tiny change): only item.md is checked
good_item; rm -rf "$sa" "$sb"; write_handoff "$item/brief.md" "$item/tests.md"
door_ok "D6 no review paths in the handoff, item.md has its Door: line"
write_item "Title: A made-up item"
door_fail "D6 no review paths in the handoff, item.md has no Door: line"
contains "D6 names item.md" "item.md" "$out"
rm -f "$item/item.md"
door_fail "D6 no review paths, no item.md"
good_item; write_handoff "$sa/brief.md" "$sa/mutation.md" "$sb/tests.md"
door_ok "D6 only brief, tests and mutation paths: the review files on disk are not looked at"
rm -f "$item/item.md"
door_fail "D6 the same with no item.md"

# D7: the check runs only where playtest-handoff.md sits beside FILE
good_item; write_item
rm -rf "$sa" "$sb"; mkdir -p "$sa"; write_review "$sa/review-1.md" "Door candidates: db/002_drop.sql" ""
write_handoff "$sa/review-1.md"
door_fail "D7 with the handoff beside FILE the door is checked (no Door lines anywhere)"
rm -f "$item/playtest-handoff.md"
door_ok "D7 the same folder without playtest-handoff.md: today's behaviour, no door check"
good_item; write_item; write_review "$sa/review-2.md" "" ""
mkdir -p "$tmp/other"; cp "$item/playtest-handoff.md" "$tmp/other/playtest-handoff.md"; doc "$tmp/other/playtest.md" "$H" ready
rm -f "$item/playtest-handoff.md"
out="$(run "$tmp/other/playtest.md")"; rc=$?; check "D7 the copy of the handoff beside the other playtest.md counts there (it has no item.md)" 1 "$rc"
out="$(run "$fi")"; rc=$?; check "D7 FILE's own folder has no handoff: exit 0, whatever its review files say" 0 "$rc"

# D8: only a verdict that is otherwise ready reaches the door check (both exit paths)
good_item; write_item; write_review "$sa/review-2.md" "" ""
door_fail "D8 control: ready, the door lines are missing: refused for the door"
contains "D8 control: the reason is the door" "Door" "$out"
doc "$fi" "$H" "not ready"
out="$(run "$fi")"; rc=$?; check "D8 verdict not ready, door lines missing" 1 "$rc"; oneline "D8 not ready" "$out"
contains "D8 says the verdict" "not ready: not ready" "$out"
lacks "D8 does not mention the door" "Door" "$out"
doc "$fi" "$H" "ready (owner accepted: x"
out="$(run "$fi")"; rc=$?; check "D8 a malformed verdict, door lines missing" 1 "$rc"; lacks "D8 malformed verdict: no mention of the door" "Door" "$out"
doc "$fi" "$M4" ready
out="$(run "$fi")"; rc=$?; check "D8 Head not an ancestor of REV, door lines missing" 1 "$rc"; lacks "D8 not an ancestor: no mention of the door" "Door" "$out"
printf '# Playtest\nHead: nothex\nVerdict: ready\n' >"$fi"
out="$(run "$fi")"; rc=$?; check "D8 a malformed file with a handoff beside it stays exit 2" "$EXIT_USAGE" "$rc"
lacks "D8 malformed file: no mention of the door" "Door" "$out"

# D9: the merges-only path (REV is Head plus merges from the base) gets the same check
g update-ref refs/remotes/origin/main "$(sha main)"
good_item
out="$(run --rev "$M1" "$fi")"; rc=$?; check "D9 control: REV is one allowed merge after Head, door lines valid" 0 "$rc"
good_item; write_review "$sb/review-1.md" "$none_line" ""
out="$(run --rev "$M1" "$fi")"; rc=$?; check "D9 REV is one allowed merge after Head, a slice has no Door: line" 1 "$rc"; oneline "D9 merges-only path" "$out"
contains "D9 names the review" "$sb/review-1.md" "$out"
good_item; write_review "$sa/review-2.md" "$none_line" "Door: one-way (drops a column)"
out="$(run --rev "$M2" "$fi")"; rc=$?; check "D9 two allowed merges after Head: one-way slice, two-way item" 1 "$rc"; oneline "D9 merges-only path, rule 4" "$out"
good_item; rm -f "$item/item.md"
out="$(run --rev "$M2" "$fi")"; rc=$?; check "D9 two allowed merges after Head: no item.md" 1 "$rc"
good_item
out="$(run --rev "$M4" "$fi")"; rc=$?; check "D9 a merge that is not in the base is refused for the merge" 1 "$rc"
contains "D9 names the merge, not the door" "${M4:0:$SHA_ABBREV}" "$out"
lacks "D9 a merge refusal is not a door refusal" "Door" "$out"
out="$(run --rev "$M1" "$fi")"; rc=$?; check "D9 control: valid door lines pass on the merges-only path" 0 "$rc"

# R1: under plain `ready`, every slice's last review must say `Verdict: merge`; an owner or autoloop acceptance is the way past
set_verdict() {   # set_verdict REVIEW TEXT: the review's last line becomes `Verdict: TEXT`
  { sed '$d' "$1"; printf 'Verdict: %s\n' "$2"; } >"$1.new"; mv "$1.new" "$1"
}
good_item
door_ok "R1 control: every last review says Verdict: merge"
good_item; set_verdict "$sb/review-1.md" "fix first"
door_fail "R1 a slice's last review says fix first, verdict plain ready"
contains "R1 names the review" "$sb/review-1.md" "$out"
contains "R1 says what to do next" "owner accepted" "$out"
good_item; set_verdict "$sa/review-1.md" "fix first"
door_ok "R1 an older review that says fix first does not count"
good_item; set_verdict "$sa/review-2.md" "fix first"
door_fail "R1 the last review of slice-a (review-2) says fix first"
contains "R1 names review-2" "$sa/review-2.md" "$out"
good_item; set_verdict "$sa/review-2.md" "merge (autoloop: 2 open findings)"
door_fail "R1 an autoloop open-findings verdict under plain ready is refused"
good_item; set_verdict "$sa/review-2.md" "merge (autoloop: 2 open findings)"; doc "$fi" "$H" "ready (autoloop accepted: two findings left for the owner)"
door_ok "R1 the autoloop's own accepted form still passes"
good_item; set_verdict "$sa/review-2.md" "fix first"; doc "$fi" "$H" "ready (owner accepted: slice-a finding is cosmetic)"
door_ok "R1 an owner-accepted slice gives ready (owner accepted: ...)"
good_item; { sed '$d' "$sb/review-1.md"; printf 'Verdict: fix first\nVerdict: merge\n'; } >"$sb/review-1.md.new"; mv "$sb/review-1.md.new" "$sb/review-1.md"
door_ok "R1 the last Verdict: line of the review counts"
good_item; { sed '$d' "$sb/review-1.md"; } >"$sb/review-1.md.new"; mv "$sb/review-1.md.new" "$sb/review-1.md"
door_fail "R1 a review with no Verdict: line is not merge"
good_item; set_verdict "$sa/review-2.md" "fix first"
out="$(run --rev "$M1" "$fi")"; rc=$?; check "R1 the merges-only path gets the same check" 1 "$rc"
contains "R1 merges-only path names the review" "$sa/review-2.md" "$out"

# --- After: a ready item whose merge waits for another one is exit 3 (kit/bin/gates/may-merge) ------------------------------------
readonly EXIT_MERGE_WAITS=3
readonly AFTER_ID=12
readonly AFTER_REASON="shares the table"
readonly WAITS_LINE="playtest-verdict: ready, but the merge waits: after $AFTER_ID ($AFTER_REASON): not on main yet"
g checkout -q --detach "$H"
wd="$repo/private/features/7-x"; wf="$wd/playtest.md"; mkdir -p "$wd" "$repo/private/features/$AFTER_ID-y"
printf 'Title: the awaited one\n' >"$repo/private/features/$AFTER_ID-y/item.md"
after_item() { printf 'Title: t\n%s\n' "$1" >"$wd/item.md"; }
after_item "After: $AFTER_ID ($AFTER_REASON)"
doc "$wf" "$H" ready
out="$(run "$wf")"; rc=$?; check "After: ready, but the merge waits" "$EXIT_MERGE_WAITS" "$rc"
[ "$(unwarned "$out")" = "$WAITS_LINE" ] || { echo "  After: the line: $out"; fails=$((fails+1)); }
doc "$wf" "$H" "ready (owner accepted: seen by the owner)"
out="$(run "$wf")"; rc=$?; check "After: an owner acceptance waits too" "$EXIT_MERGE_WAITS" "$rc"
doc "$wf" "$H" ready
out="$(DIR="$wd" run playtest.md)"; rc=$?; check "After: a bare file name still finds its folder" "$EXIT_MERGE_WAITS" "$rc"
doc "$wf" "$H" "not ready"
out="$(run "$wf")"; rc=$?; check "After: not ready stays exit 1" 1 "$rc"; lacks "After: not ready says nothing of the wait" "merge waits" "$out"
printf 'Head: %s\n' "$H" >"$wf"
out="$(run "$wf")"; rc=$?; check "After: a malformed file stays exit 2" "$EXIT_USAGE" "$rc"
doc "$wf" "$M4" ready
out="$(run --rev "$F1" "$wf")"; rc=$?; check "After: a wrong Head stays exit 1" 1 "$rc"
doc "$wf" "$H" ready
out="$(run --plan "$wd/item.md")"; rc=$?; lacks "After: --plan does not ask" "merge waits" "$out"
[ "$rc" != "$EXIT_MERGE_WAITS" ] || { echo "  After: --plan exits $rc"; fails=$((fails+1)); }
out="$(run --release "$wf")"; rc=$?; check "After: --release does not ask" 0 "$rc"
out="$(run --owner-checks "$wf")"; rc=$?; check "After: --owner-checks does not ask" 0 "$rc"
after_item "after: $AFTER_ID ($AFTER_REASON)"
out="$(run "$wf")"; rc=$?; check "After: a line that cannot be read is exit 3" "$EXIT_MERGE_WAITS" "$rc"
contains "After: unreadable: the gate's line" "playtest-verdict: ready, but the merge waits: " "$out"
contains "After: unreadable: names the item.md" "features/7-x/item.md" "$out"
lacks "After: unreadable: the may-merge prefix is off" "may-merge: " "$out"
after_item "After: $AFTER_ID ($AFTER_REASON)"
g update-ref refs/heads/main "$(g commit-tree "main^{tree}" -p main -m "feat: the awaited item" -m "Refs: #$AFTER_ID")"
out="$(run "$wf")"; rc=$?; check "After: landed: exit 0" 0 "$rc"
[ -z "$(unwarned "$out")" ] || { echo "  After: landed: printed: $out"; fails=$((fails+1)); }

# --- missing jq is exit 2 (an adapter is present, so the script has a reason to need jq) -----------------------------------
g checkout -q --detach "$H"; doc "$f" "$H" ready
out="$(run "$f")"; rc=$?; check "control: ready on the same commit" 0 "$rc"
printf '{"check": "true"}\n' >"$tmp/adapter.json"; export AGENT_KIT_PROJECT="$tmp/adapter.json"
nojq="$tmp/nojq"; nojq_bin "$nojq"
out="$(cd "$repo" && PATH="$nojq" "$fv" "$f" 2>&1)"; rc=$?; check "jq missing" "$EXIT_USAGE" "$rc"
contains "jq missing says jq" "jq" "$out"

exit "$fails"
