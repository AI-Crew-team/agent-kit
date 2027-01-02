#!/usr/bin/env bash
# scaffold.sh and the hosting answers in adapt mode, and auto_merge. The answers fields these tests fix are at the top of
# tests/scaffold/hosting.test.sh.
# reads: kit/skills/scaffold kit/templates/project tests/fixtures/scaffold
# shellcheck source=../setup/scaffold-hosting.sh
source "$(dirname "$0")/../setup/scaffold-hosting.sh"

# --- adapt mode ---------------------------------------------------------------------------------------------------------------------------------------
fk="$tmp/fakekit"; mkdir -p "$fk/bin" "$fk/skills"
for e in "$src"/kit/*; do n="$(basename "$e")"; case "$n" in bin|skills) ;; *) ln -s "$e" "$fk/$n" ;; esac; done
for e in "$src"/kit/bin/*; do n="$(basename "$e")"; [ "$n" = doctor ] || ln -s "$e" "$fk/bin/$n"; done
cp -R "$src/kit/skills/scaffold" "$fk/skills/scaffold"
printf '#!/bin/sh\necho "doctor: stub"\nexit 0\n' >"$fk/bin/doctor"; chmod +x "$fk/bin/doctor"
fksc="$fk/skills/scaffold/scripts/scaffold.sh"
# arepo CASE: a repository with commits, main and develop
arepo() {
  local p="$tmp/ws/$1/proj"; mkdir -p "$p/src"; git -C "$p" init -q -b main
  printf 'echo hello\n' >"$p/src/app.sh"; printf '# Proj\n' >"$p/README.md"; printf '# Rules\n\nUse tabs.\n' >"$p/AGENTS.md"; printf '@AGENTS.md\n' >"$p/CLAUDE.md"
  git -C "$p" add -A; git -C "$p" commit -q -m first; git -C "$p" branch develop
}
# aans CASE HOST [FILTER]: adapt answers, committed layout, hosting own-machine
aans() {
  jq -n --arg t "$tmp/ws/$1/proj" --arg host "$2" --arg port "$PREVIEW_PORT" --arg da "$DEV_URL" --arg pa "$PROD_URL" '{
    mode: "adapt", name: "proj", target: $t, layout: "committed", code_host: $host,
    dev_branch: "develop", prod_branch: "main", dev_deploy: "", prod_deploy: "echo custom prod deploy",
    check: "true", test_paths: ["test/**"], runtime_paths: ["src/**"],
    preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped",
    smoke: "", smoke_prod: "", e2e: "echo e2e", tracker: "file", writes: "ask",
    moments: {"planning-started": null, "spec-approved": null, "build-started": null, "build-finished": null,
      "landed": null, "release-checked": null, "released": null, "sent-back": null},
    sizes: {}, mutation: "off", lookups: [], hosting: "own-machine", dev_address: $da, prod_address: $pa
  }' | jq "${3:-.}" >"$tmp/in/$1.json"
  AA="$tmp/in/$1.json"; AP="$tmp/ws/$1/proj"
}
ktree() { rm -rf "${tmp:?}/k-$1"; mkdir -p "$tmp/k-$1"; git -C "$tmp/ws/$1/proj" archive kit-setup | tar -x -C "$tmp/k-$1"; KT="$tmp/k-$1"; }
ak() { jq -r "$1" "$KT/agent-kit.json" 2>&1; }

# a GitLab project with no pipeline file
arepo adgl; aans adgl gitlab
SC="$fksc" sc adgl --answers "$AA" --yes; unset SC
is "adapt gitlab: exit" 0 "$rc"
ktree adgl
# With no tag_format answer the tag filter is the default release- format, so the file is the template but for the tag lines
yes_ "adapt gitlab: .gitlab-ci.yml is the template's, but for the tag filter" cmp -s <(grep -v 'CI_COMMIT_TAG\|a tag ' "$KT/.gitlab-ci.yml") <(grep -v 'CI_COMMIT_TAG\|a tag ' "$tpl/pipelines/gitlab-ci.yml")
for f in pipeline deploy smoke; do yes_ "adapt gitlab: scripts/$f.sh is the template's" cmp -s "$KT/scripts/$f.sh" "$tpl/$f.sh"; done
is "adapt: an empty dev_deploy becomes the script's command" "bash scripts/deploy.sh dev" "$(ak .environments.dev.deploy)"
is "adapt: a non-empty prod_deploy stays" "echo custom prod deploy" "$(ak .environments.prod.deploy)"
is "adapt: an empty smoke becomes the script's command" "bash scripts/smoke.sh dev" "$(ak .smoke)"
is "adapt: an empty smoke_prod becomes the script's command" "bash scripts/smoke.sh prod" "$(ak .smoke_prod)"
is "adapt: the dev address" "$DEV_URL" "$(ak .environments.dev.address)"
is "adapt: the prod address" "$PROD_URL" "$(ak .environments.prod.address)"
no_ "adapt gitlab: no GitHub workflow" test -e "$KT/.github/workflows/pipeline.yml"

# a GitHub project that already has a pipeline file and its own deploy script: both are left alone and named
arepo adgh; aans adgh github
mkdir -p "$AP/.github/workflows" "$AP/scripts"
printf 'name: mine\non: push\njobs: {}\n' >"$AP/.github/workflows/pipeline.yml"
printf '#!/bin/sh\necho my own deploy\n' >"$AP/scripts/deploy.sh"
git -C "$AP" add -A; git -C "$AP" commit -q -m "own pipeline"
SC="$fksc" sc adgh --answers "$AA" --yes; unset SC
is "adapt github with a pipeline file: exit" 0 "$rc"
ktree adgh
is "adapt github: the existing pipeline file is as it was" "name: mine on: push jobs: {}" "$(tr '\n' ' ' <"$KT/.github/workflows/pipeline.yml" | sed 's/ *$//')"
matches "adapt github: the output says the pipeline file is left alone and names it" 'left alone.*\.github/workflows/pipeline\.yml|\.github/workflows/pipeline\.yml.*left alone' "$out"
is "adapt github: the existing deploy script is as it was" "echo my own deploy" "$(sed -n 2p "$KT/scripts/deploy.sh")"
yes_ "adapt github: the missing scripts are added" cmp -s "$KT/scripts/pipeline.sh" "$tpl/pipeline.sh"
yes_ "adapt github: scripts/smoke.sh is added" cmp -s "$KT/scripts/smoke.sh" "$tpl/smoke.sh"

# --- auto_merge: off by default, "off" writes false, "on" writes the key ------------------------------------------------
readonly ON_LINE='Hourly merge: on'
readonly OFF_LINE='Hourly merge: off'
readonly AUTO_MERGE_KEY='{"after_minutes":60}'
sc amhelp --help; matches "--help documents auto_merge" 'auto_merge' "$out"
mk amdef '.code_host = "gitlab"'; sc amdef --answers "$A"; matches "plan, gitlab: the hourly merge is off" "$OFF_LINE" "$out"
go amdef; is "no auto_merge answer: both calls succeed" "0 0" "$r1 $r2"
is "no auto_merge answer: no key" false "$(k 'has("auto_merge")')"
matches "hand-over: the hourly merge is off" "$OFF_LINE" "$o2"
mk amnew '.code_host = "gitlab" | .auto_merge = "on"'; sc amnew --answers "$A"; matches "auto_merge on: the plan says so" "$ON_LINE.*--add.*--install-job" "$out"
go amnew; is "auto_merge on: the key" "$AUTO_MERGE_KEY" "$(k '.auto_merge | tojson')"
matches "auto_merge on: the hand-over says so" "$ON_LINE.*--add.*--install-job" "$o2"
matches "auto_merge on: the hand-over says whose requests merge" "$ON_LINE.*own agents opened" "$o2"
mk amoff '.code_host = "gitlab" | .auto_merge = "off"'; go amoff
is "auto_merge off: false in agent-kit.json" false "$(k .auto_merge)"
matches "auto_merge off: the hand-over says so" "$OFF_LINE" "$o2"
mk amgit; sc amgit --answers "$A"; matches "plan, plain git: it does not apply" 'Hourly merge: does not apply' "$out"
mk ambad '.auto_merge = "maybe"'; sc ambad --answers "$A"
is "auto_merge maybe: refused" "$EXIT_USAGE" "$rc"
matches "auto_merge maybe: the field is named" 'auto_merge' "$out"

# adapt: off writes false, on writes the key and keeps an object that is there, no answer keeps the file's value
for c in "amkeep|.|false|false" "amon|.auto_merge = \"on\"|$AUTO_MERGE_KEY|false" "amown|.auto_merge = \"on\"|{\"after_minutes\":5}|{\"after_minutes\":5}" "amset|.auto_merge = \"off\"|false|"; do
  IFS='|' read -r name filter want have <<<"$c"
  arepo "$name"; aans "$name" gitlab "$filter"
  [ -z "$have" ] || { printf '{"auto_merge": %s}\n' "$have" >"$AP/agent-kit.json"; git -C "$AP" add -A; git -C "$AP" commit -q -m "keeps manual merging"; }
  SC="$fksc" sc "$name" --answers "$AA" --yes; unset SC
  is "adapt $name: exit" 0 "$rc"
  ktree "$name"
  is "adapt $name: auto_merge" "$want" "$(ak '.auto_merge | tojson')"
done

# adapt, the plan: without an answer it reads the hourly merge from the project's own file, in both layouts
readonly PLAN_ADAPTERS="committed|agent-kit.json private|private/agent-kit.json"
for c in $PLAN_ADAPTERS; do
  IFS='|' read -r layout file <<<"$c"
  arepo "amplan-$layout"; aans "amplan-$layout" gitlab ".layout = \"$layout\""
  mkdir -p "$(dirname "$AP/$file")"
  printf '{"auto_merge": %s}\n' "$AUTO_MERGE_KEY" >"$AP/$file"
  sc "amplan-$layout" --answers "$AA"
  is "adapt plan, $layout: exit" 0 "$rc"
  matches "adapt plan, $layout: the hourly merge that is on stays on" "$ON_LINE" "$out"
  printf '{"auto_merge": false}\n' >"$AP/$file"
  sc "amplan-$layout" --answers "$AA"
  matches "adapt plan, $layout: the hourly merge that is off stays off" "$OFF_LINE" "$out"
done
exit "$fails"
