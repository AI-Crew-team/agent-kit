#!/usr/bin/env bash
# scaffold.sh and where feature specs and plans live: the answers feature_docs and feature_docs_approvers in both modes, the
# private layout's refusal of shared, and the --feature-docs switch of an existing adapter. Every project is made in a mktemp
# folder. The kit is copied with a stub doctor, as in adapt.test.sh.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../fixtures/scaffold/lint-tools.sh
source "$src/tests/fixtures/scaffold/lint-tools.sh"
readonly EXIT_USAGE=2
readonly APPROVERS_JSON='[101,202]'
readonly APPROVERS_ARG='303,404'
readonly APPROVERS_ARG_JSON='[303,404]'
readonly FRACTION_ID=1.5
readonly NO_APPROVERS='cannot be verified on another machine'
readonly REMOVED='feature_docs_approvers is removed'
readonly NEEDS_COMMITTED='needs the committed layout'
readonly UNCHANGED_NOTE='Open items finish in the mode they started in'
readonly SKILL_QUESTION='Where should feature specs and plans live? Private: keep them on this machine under private/features/. Shared: commit them under docs/features/ for everyone with repository access.'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/in" "$tmp/cwd"
export GIT_CONFIG_NOSYSTEM=1
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR SCAFFOLD_FAIL_AFTER
printf '[user]\n\tname = Test User\n\temail = t@example.com\n[commit]\n\tgpgsign = false\n' >"$tmp/gitconfig"
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"

FIX="$src/tests/fixtures/scaffold"
tpl="$src/kit/templates/project"
tpl_moments="$(jq -c '.tracker.moments' "$tpl/agent-kit.json")"
fk="$tmp/fakekit"; mkdir -p "$fk/bin" "$fk/skills"
for e in "$src"/kit/*; do n="$(basename "$e")"; case "$n" in bin|skills) ;; *) ln -s "$e" "$fk/$n" ;; esac; done
for e in "$src"/kit/bin/*; do n="$(basename "$e")"; [ "$n" = doctor ] || ln -s "$e" "$fk/bin/$n"; done
cp -R "$src/kit/skills/scaffold" "$fk/skills/scaffold"
printf '#!/bin/sh\nexit 0\n' >"$fk/bin/doctor"; chmod +x "$fk/bin/doctor"
sc="$fk/skills/scaffold/scripts/scaffold.sh"

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
# run DIR ARGS...: the script from DIR; sets out (stdout and stderr) and rc.
run() { local d="$1"; shift; out="$(cd "$d" && bash "$sc" "$@" 2>&1)"; rc=$?; }
# field FILE JQ: compact jq of the adapter
field() { jq -c "$2" "$1" 2>/dev/null; }
# rest FILE: the adapter without the two feature docs keys, keys in file order
rest() { jq -c 'del(.feature_docs, .feature_docs_approvers)' "$1"; }

# repo CASE: a project with one commit; sets P
repo() {
  P="$tmp/ws/$1/proj"; mkdir -p "$P/src"; git -C "$P" init -q -b main
  printf 'echo hello\n' >"$P/src/app.sh"; printf '# Proj\n' >"$P/AGENTS.md"
  git -C "$P" add -A; git -C "$P" commit -q -m first
}
# adapt CASE LAYOUT [FILTER]: the answers file A for the project P
adapt() {
  A="$tmp/in/$1.json"
  jq -n --arg t "$P" --arg lay "$2" '{
    mode: "adapt", name: "proj", target: $t, layout: $lay, code_host: "git", dev_branch: "develop", prod_branch: "main",
    dev_deploy: "echo deploy dev", prod_deploy: "echo deploy prod", check: "true", test_paths: ["test/**"], runtime_paths: ["src/**"],
    preview: "echo up", preview_stop: "echo stopped", smoke: "echo smoke", smoke_prod: "echo smoke prod", e2e: "echo e2e",
    tracker: "file", writes: "ask", sizes: {}, mutation: "off", lookups: [],
    moments: {"planning-started": null, "spec-approved": null, "build-started": null, "build-finished": null, "landed": null,
      "release-checked": null, "released": null, "sent-back": null}
  }' | jq "${3:-.}" >"$A"
}
# forget: the project forgets its run, state and answers, so a new run starts over
forget() { rm -f "$P/private/scaffold-state.json" "$P/private/scaffold-answers.json"; }
# merged: take kit-setup into the checked out branch and forget the run
merged() { git -C "$P" merge -q kit-setup; git -C "$P" branch -q -d kit-setup; forget; }

# ---- adapt mode ----
repo shared; adapt shared committed ".feature_docs = \"shared\" | .feature_docs_approvers = $APPROVERS_JSON"
run "$tmp/cwd" --answers "$A"
check "plan shared" 0 "$rc"
contains "plan names the public repository risk" "including from history after removal" "$out"
lacks "plan with approvers has no warning" "$NO_APPROVERS" "$out"
run "$tmp/cwd" --answers "$A" --yes
check "adapt shared" 0 "$rc"
merged
is "adapt writes shared" '"shared"' "$(field "$P/agent-kit.json" .feature_docs)"
is "adapt writes approvers" "$APPROVERS_JSON" "$(field "$P/agent-kit.json" .feature_docs_approvers)"

adapt shared committed
run "$tmp/cwd" --answers "$A"
contains "rerun without the field shows the current answer" "Feature docs: shared" "$out"
run "$tmp/cwd" --answers "$A" --yes
check "rerun without the field" 0 "$rc"
is "rerun keeps shared" '"shared"' "$(field "$P/agent-kit.json" .feature_docs)"
is "rerun keeps approvers" "$APPROVERS_JSON" "$(field "$P/agent-kit.json" .feature_docs_approvers)"
forget

adapt shared committed '.feature_docs = "private"'
run "$tmp/cwd" --answers "$A"
contains "plan says the approvers go" "$REMOVED" "$out"
run "$tmp/cwd" --answers "$A" --yes
check "switch to private by answers" 0 "$rc"
contains "hand-over says the approvers went" "$REMOVED" "$out"
merged
is "private written" '"private"' "$(field "$P/agent-kit.json" .feature_docs)"
is "approvers removed" false "$(field "$P/agent-kit.json" 'has("feature_docs_approvers")')"

repo noapp; adapt noapp committed '.feature_docs = "shared"'
run "$tmp/cwd" --answers "$A" --yes
check "shared without approvers" 0 "$rc"
contains "hand-over warns without approvers" "$NO_APPROVERS" "$out"

repo old; adapt old committed
run "$tmp/cwd" --answers "$A" --yes
check "old answers" 0 "$rc"
lacks "old answers say nothing about feature docs" "Feature docs:" "$out"
merged
is "old answers add no key" false "$(field "$P/agent-kit.json" 'has("feature_docs") or has("feature_docs_approvers")')"

repo bad
for filter in '.feature_docs = "public"' '.feature_docs = ""' '.feature_docs = true' \
  '.feature_docs = "private" | .feature_docs_approvers = [1]' '.feature_docs_approvers = [1]' \
  '.feature_docs = "shared" | .feature_docs_approvers = []' '.feature_docs = "shared" | .feature_docs_approvers = ["1"]' \
  ".feature_docs = \"shared\" | .feature_docs_approvers = [$FRACTION_ID]" '.feature_docs = "shared" | .feature_docs_approvers = [0]'; do
  adapt bad committed "$filter"
  run "$tmp/cwd" --answers "$A" --yes
  check "refused: $filter" "$EXIT_USAGE" "$rc"
  contains "refusal names the field: $filter" "feature_docs" "$out"
done
is "refusals wrote nothing" "" "$(git -C "$P" status --porcelain --ignored)"

# ---- private layout ----
repo priv; adapt priv private '.feature_docs = "shared"'
run "$tmp/cwd" --answers "$A" --yes
check "private layout refuses shared" "$EXIT_USAGE" "$rc"
contains "refusal offers the committed layout" "$NEEDS_COMMITTED" "$out"
is "refusal wrote nothing" "" "$(git -C "$P" status --porcelain --ignored)"
adapt priv private '.feature_docs = "private"'
run "$tmp/cwd" --answers "$A" --yes
check "private layout, private docs" 0 "$rc"
is "private layout writes the key" '"private"' "$(field "$P/private/agent-kit.json" .feature_docs)"
is "private setup leaves git status clean" "" "$(git -C "$P" status --porcelain)"

run "$P" --feature-docs shared --yes
check "switch refuses shared in a private layout" "$EXIT_USAGE" "$rc"
contains "switch refusal offers the committed layout" "$NEEDS_COMMITTED" "$out"
is "private adapter unchanged" '"private"' "$(field "$P/private/agent-kit.json" .feature_docs)"

jq '.feature_docs = "shared"' "$P/private/agent-kit.json" >"$tmp/in/priv.ak"; cp "$tmp/in/priv.ak" "$P/private/agent-kit.json"
forget
adapt priv private
run "$tmp/cwd" --answers "$A" --yes
check "private layout refuses a shared adapter" "$EXIT_USAGE" "$rc"

run "$P" --feature-docs private --yes
check "switch a private adapter to private" 0 "$rc"
is "switched in the private adapter" '"private"' "$(field "$P/private/agent-kit.json" .feature_docs)"
is "private switch leaves git status clean" "" "$(git -C "$P" status --porcelain)"

# ---- new mode ----
new() {   # new CASE FILTER: answers file A for a new project at P
  P="$tmp/ws/$1/demo-app"; A="$tmp/in/$1.json"; mkdir -p "$tmp/ws/$1"
  jq -n --arg t "$P" --arg f "$FIX" --argjson m "$tpl_moments" '{
    name: "demo-app", target: $t, goal: "A small app.", platform: "web", package_manager: "none",
    generator: ("sh " + $f + "/gen.sh"), needs: ["sh"], check: ("sh " + $f + "/check.sh"), test_paths: ["test/**"],
    test_file: "test/app.test.sh", runtime_paths: ["src/**"], preview: "echo up", preview_stop: "echo stopped",
    tracker: "file", writes: "auto", moments: $m, code_host: "git", account: "me", visibility: "private",
    design: "no", tag_format: "default", tag_format_text: "", mutation: "off", lookups: []
  }' | jq "$2" >"$A"
}
create() {   # both calls; sets out and rc to the second
  run "$tmp/cwd" --answers "$A" --yes --stage generate
  jq '[.generator_paths[] | {key: ., value: "A generated file"}] | from_entries' "$P/private/scaffold-state.json" >"$tmp/in/files.json"
  run "$tmp/cwd" --answers "$A" --generator-files "$tmp/in/files.json" --yes
}
new newshared ".feature_docs = \"shared\""
run "$tmp/cwd" --answers "$A"
contains "new plan warns without approvers" "$NO_APPROVERS" "$out"
create
check "new shared" 0 "$rc"
contains "new hand-over warns without approvers" "$NO_APPROVERS" "$out"
is "new writes shared" '"shared"' "$(field "$P/agent-kit.json" .feature_docs)"
new newprivate ".feature_docs = \"private\""
create
check "new private" 0 "$rc"
is "new writes private" '"private"' "$(field "$P/agent-kit.json" .feature_docs)"
new newold '.'
create
check "new without the field" 0 "$rc"
is "new without the field adds no key" false "$(field "$P/agent-kit.json" 'has("feature_docs")')"
new newbad '.feature_docs = "both"'
run "$tmp/cwd" --answers "$A" --yes
check "new refuses an unknown value" "$EXIT_USAGE" "$rc"

# ---- the switch ----
P="$tmp/ws/newold/demo-app"; ak="$P/agent-kit.json"
before="$(rest "$ak")"; bytes="$(cat "$ak")"
run "$P" --feature-docs shared --approvers "$APPROVERS_ARG"
check "switch dry run" 0 "$rc"
contains "dry run says so" "Nothing has been changed" "$out"
contains "switch says what happens to open items" "$UNCHANGED_NOTE" "$out"
is "dry run writes nothing" "$bytes" "$(cat "$ak")"
run "$P" --feature-docs shared --approvers "$APPROVERS_ARG" --yes
check "switch to shared" 0 "$rc"
is "switch writes shared" '"shared"' "$(field "$ak" .feature_docs)"
is "switch writes approvers" "$APPROVERS_ARG_JSON" "$(field "$ak" .feature_docs_approvers)"
is "switch to shared changes nothing else" "$before" "$(rest "$ak")"
is "switch commits nothing" " M agent-kit.json" "$(git -C "$P" status --porcelain)"
run "$P" --feature-docs shared --yes
contains "same answer changes nothing" "nothing changes" "$out"
is "approvers kept" "$APPROVERS_ARG_JSON" "$(field "$ak" .feature_docs_approvers)"
run "$P/src" --feature-docs private --yes
check "switch to private from a subfolder" 0 "$rc"
contains "switch says the approvers went" "$REMOVED" "$out"
is "switch writes private" '"private"' "$(field "$ak" .feature_docs)"
is "switch removes approvers" false "$(field "$ak" 'has("feature_docs_approvers")')"
is "switch to private changes nothing else" "$before" "$(rest "$ak")"
run "$P" --feature-docs shared --yes
check "switch to shared without approvers" 0 "$rc"
contains "switch warns without approvers" "$NO_APPROVERS" "$out"

for args in "--feature-docs public" "--feature-docs private --approvers 1" "--feature-docs shared --approvers a,b" \
  "--feature-docs shared --approvers 0" "--feature-docs shared --create-remote" "--approvers 1"; do
  # shellcheck disable=SC2086  # the case is a list of words
  run "$P" $args --yes
  check "refused: $args" "$EXIT_USAGE" "$rc"
done

cp "$ak" "$tmp/in/good.json"
printf '{ not json\n' >"$ak"; run "$P" --feature-docs private --yes
check "invalid JSON refused" "$EXIT_USAGE" "$rc"
is "invalid JSON left alone" '{ not json' "$(cat "$ak")"
printf '{}\n{}\n' >"$ak"; run "$P" --feature-docs private --yes
check "two JSON values refused" "$EXIT_USAGE" "$rc"
jq '.feature_docs = "public"' "$tmp/in/good.json" >"$ak"; run "$P" --feature-docs private --yes
check "unknown value in the adapter refused" "$EXIT_USAGE" "$rc"
is "unknown value left alone" '"public"' "$(field "$ak" .feature_docs)"
rm -f "$ak"; ln -s "$tmp/in/good.json" "$ak"; linked="$(cat "$tmp/in/good.json")"
run "$P" --feature-docs private --yes
check "symlinked adapter refused" "$EXIT_USAGE" "$rc"
is "symlink target left alone" "$linked" "$(cat "$tmp/in/good.json")"

# ---- what the person is asked ----
skill="$src/kit/skills/scaffold"
contains "options.md holds the question" "$SKILL_QUESTION" "$(cat "$skill/references/options.md")"
contains "SKILL.md points at the question" 'options.md), "Feature docs"' "$(cat "$skill/SKILL.md")"
contains "adapt.md points at the question" 'options.md, "Feature docs"' "$(cat "$skill/references/adapt.md")"
contains "adapt.md documents the switch" '--feature-docs private|shared' "$(cat "$skill/references/adapt.md")"

[ "$fails" -eq 0 ]
