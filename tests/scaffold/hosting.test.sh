#!/usr/bin/env bash
# scaffold.sh and the hosting answers. New answers fields (optional: a file without `hosting` is read as `later`, so every
# older answers file keeps working):
#   hosting       own-machine, managed or later. Anything else: exit 2 naming `hosting`.
#   dev_address, prod_address   http(s) URLs. Required (non-empty, http:// or https://) when hosting is own-machine; refused with
#                 exit 2 naming the field when hosting is later (or absent); allowed with managed.
# own-machine, new mode: agent-kit.json gets environments.dev.deploy `bash scripts/deploy.sh dev`, environments.prod.deploy
#   `bash scripts/deploy.sh prod`, smoke `bash scripts/smoke.sh dev`, smoke_prod `bash scripts/smoke.sh prod`, the addresses
#   from the answers, and `name` (the project's name, for deploy.sh's compose project). No value under a deploy or smoke key holds
#   `exit 2`. scripts/pipeline.sh, deploy.sh and smoke.sh are copies of the kit's templates (executable, executable in the index).
#   The host's pipeline file is written, a copy of the template: code_host gitlab -> .gitlab-ci.yml, github ->
#   .github/workflows/pipeline.yml; git -> none, and the hand-over says `no pipeline file`.
# later: today's placeholders stay, and the hand-over says the hosting is not set up (it names hosting and the smoke command).
# tag_format: agent-kit.json records the answer in the top-level key `tag_format` (default, semver or own); `own` also records
#   `tag_format_text`.
# adapt mode (mode adapt, hosting own-machine, the two addresses): adds only what is missing. An existing pipeline file or script
#   is left alone: the output says `left alone` and names its path, and the file is byte for byte as it was. An empty dev_deploy,
#   prod_deploy, smoke or smoke_prod answer (or the template's placeholder) becomes the scripts' command; a non-empty one stays.
# `--help` documents hosting, dev_address and prod_address and the three hosting words.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../fixtures/scaffold/lint-tools.sh
source "$src/tests/fixtures/scaffold/lint-tools.sh"
readonly EXIT_USAGE=2
readonly PREVIEW_BYTES=300
readonly NOT_TEXT_VALUE=3
readonly PLACEHOLDER_TEXT='exit 2'
readonly PREVIEW_PORT=4173
readonly GIT_EXEC_MODE=100755
readonly DEV_URL="http://localhost:8080"
readonly PROD_URL="https://app.example.test"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/cwd" "$tmp/log" "$tmp/in" "$tmp/ws"
export GIT_CONFIG_NOSYSTEM=1
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR SCAFFOLD_FAIL_AFTER
printf '[user]\n\tname = Test User\n\temail = t@example.com\n[commit]\n\tgpgsign = false\n[init]\n\tdefaultBranch = main\n' >"$tmp/gitconfig"
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"
FIX="$src/tests/fixtures/scaffold"
sc="$src/kit/skills/scaffold/scripts/scaffold.sh"
tpl="$src/kit/templates/project"
tpl_moments="$(jq -c '.tracker.moments' "$tpl/agent-kit.json")"
[ -f "$sc" ] || { echo "  scaffold.sh: $sc does not exist"; exit 1; }

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
matches() { grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/ in: $(head -c "$PREVIEW_BYTES" <<<"$3")"; fails=$((fails+1)); }; }
yes_() { local l="$1"; shift; "$@" >/dev/null 2>&1 || { echo "  $l"; fails=$((fails+1)); }; }
no_() { local l="$1"; shift; ! "$@" >/dev/null 2>&1 || { echo "  $l"; fails=$((fails+1)); }; }

# sc CASE ARGS...: the script run from a neutral folder; sets out (stdout and stderr) and rc
sc() {
  local c="$1"; shift
  out="$(cd "$tmp/cwd" && env AGENT_KIT_CHECK_LOG="$tmp/log/$c.checks" FIXTURE_LOG="$tmp/log/$c.fix" bash "${SC:-$sc}" "$@" 2>&1)"; rc=$?
}
# mk CASE [JQ_FILTER]: a web answers file on the fixture stack (file tracker, code host git, no hosting answer)
mk() {
  mkdir -p "$tmp/ws/$1"
  jq -n --arg t "$tmp/ws/$1/demo-app" --arg f "$FIX" --arg port "$PREVIEW_PORT" --argjson m "$tpl_moments" '{
    name: "demo-app", target: $t, goal: "A small app that says hello to the people at the front desk.",
    platform: "web", package_manager: "none", generator: ("sh " + $f + "/gen.sh"), needs: ["sh"],
    check: ("sh " + $f + "/check.sh"), test_paths: ["test/**"], test_file: "test/app.test.sh",
    runtime_paths: ["src/**", "package.json"], preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped",
    tracker: "file", writes: "auto", moments: $m, code_host: "git", account: "me", visibility: "private",
    design: "no", tag_format: "default", tag_format_text: "", mutation: "off", lookups: []
  }' | jq "${2:-.}" >"$tmp/in/$1.json"
  A="$tmp/in/$1.json"; P="$tmp/ws/$1/demo-app"
}
# own CASE HOST [FILTER]: own-machine hosting with both addresses on code host HOST
own() { mk "$1" ".code_host = \"$2\" | .hosting = \"own-machine\" | .dev_address = \"$DEV_URL\" | .prod_address = \"$PROD_URL\" | .tag_format = \"semver\" | ${3:-.}"; }
# go CASE: the two calls of a new project; sets r1 r2 o2
go() {
  sc "$1" --answers "$A" --yes --stage generate; r1=$rc
  jq '[.generator_paths | . as $a | range(0; length) | {key: $a[.], value: "Generated line \(. + 1)"}] | from_entries' "$P/private/scaffold-state.json" >"$tmp/in/$1.files.json" 2>/dev/null || echo '{}' >"$tmp/in/$1.files.json"
  sc "$1" --answers "$A" --generator-files "$tmp/in/$1.files.json" --yes; r2=$rc; o2=$out
}
k() { jq -r "$1" "$P/agent-kit.json" 2>&1; }

# --- --help ------------------------------------------------------------------------------------------------------------------
sc help --help
is "--help: exit" 0 "$rc"
for w in hosting dev_address prod_address own-machine managed later; do
  grep -Fq -- "$w" <<<"$out" || { echo "  --help does not document '$w'"; fails=$((fails+1)); }
done

# --- own-machine on each host ----------------------------------------------------------------------------------------------------
for host in gitlab github git; do
  own "own-$host" "$host"; go "own-$host"
  is "own-machine/$host: both calls succeed" "0 0" "$r1 $r2"
  is "own-machine/$host: environments.dev.deploy" "bash scripts/deploy.sh dev" "$(k .environments.dev.deploy)"
  is "own-machine/$host: environments.prod.deploy" "bash scripts/deploy.sh prod" "$(k .environments.prod.deploy)"
  is "own-machine/$host: smoke" "bash scripts/smoke.sh dev" "$(k .smoke)"
  is "own-machine/$host: smoke_prod" "bash scripts/smoke.sh prod" "$(k .smoke_prod)"
  is "own-machine/$host: dev address" "$DEV_URL" "$(k .environments.dev.address)"
  is "own-machine/$host: prod address" "$PROD_URL" "$(k .environments.prod.address)"
  is "own-machine/$host: name" demo-app "$(k .name)"
  # nothing that would exit 2 is left under a deploy or smoke key (run through the stored file, as the release does)
  left="$(jq -r --arg p "$PLACEHOLDER_TEXT" '[.environments.dev.deploy, .environments.prod.deploy, .smoke, .smoke_prod] | map(select(contains($p))) | length' "$P/agent-kit.json" 2>&1)"
  is "own-machine/$host: no placeholder that exits 2 for deploy or smoke" 0 "$left"
  for f in pipeline deploy smoke; do
    yes_ "own-machine/$host: scripts/$f.sh is the template's" cmp -s "$P/scripts/$f.sh" "$tpl/$f.sh"
    yes_ "own-machine/$host: scripts/$f.sh is executable" test -x "$P/scripts/$f.sh"
    is "own-machine/$host: scripts/$f.sh mode in git" "$GIT_EXEC_MODE" "$(git -C "$P" ls-files -s -- "scripts/$f.sh" | awk '{print $1}')"
  done
  is "own-machine/$host: clean tree after the first commit" "" "$(git -C "$P" status --porcelain 2>&1)"
done
yes_ "gitlab: .gitlab-ci.yml is the template's" cmp -s "$tmp/ws/own-gitlab/demo-app/.gitlab-ci.yml" "$tpl/pipelines/gitlab-ci.yml"
no_ "gitlab: no GitHub workflow" test -e "$tmp/ws/own-gitlab/demo-app/.github/workflows/pipeline.yml"
is "gitlab: .gitlab-ci.yml is committed" ".gitlab-ci.yml" "$(git -C "$tmp/ws/own-gitlab/demo-app" ls-files -- .gitlab-ci.yml)"
yes_ "github: .github/workflows/pipeline.yml is the template's" cmp -s "$tmp/ws/own-github/demo-app/.github/workflows/pipeline.yml" "$tpl/pipelines/github-actions.yml"
no_ "github: no .gitlab-ci.yml" test -e "$tmp/ws/own-github/demo-app/.gitlab-ci.yml"
is "github: the workflow is committed" ".github/workflows/pipeline.yml" "$(git -C "$tmp/ws/own-github/demo-app" ls-files -- .github/workflows/pipeline.yml)"
no_ "git: no .gitlab-ci.yml" test -e "$tmp/ws/own-git/demo-app/.gitlab-ci.yml"
no_ "git: no GitHub workflow" test -e "$tmp/ws/own-git/demo-app/.github/workflows/pipeline.yml"
matches "git: the hand-over says there is no pipeline file" 'no pipeline file' "$o2"
# A scaffolded project's pipeline job lines name scripts that the project holds.
for f in "$tmp/ws/own-gitlab/demo-app/.gitlab-ci.yml" "$tmp/ws/own-github/demo-app/.github/workflows/pipeline.yml"; do
  for s in $(grep -oE 'scripts/[a-z-]+\.sh' "$f" | sort -u); do
    yes_ "$(basename "$f"): $s exists in the project" test -f "$tmp/ws/$([ "${f##*/}" = pipeline.yml ] && echo own-github || echo own-gitlab)/demo-app/$s"
  done
done

# --- later (and no answer): today's placeholders --------------------------------------------------------------------------------
for c in later none; do
  if [ "$c" = later ]; then mk later '.code_host = "gitlab" | .hosting = "later"'; else mk none '.code_host = "gitlab"'; fi
  go "$c"
  is "$c: both calls succeed" "0 0" "$r1 $r2"
  for key in .environments.dev.deploy .environments.prod.deploy .smoke .smoke_prod; do
    is "$c: $key stays the template's placeholder" "$(jq -c "$key" "$tpl/agent-kit.json")" "$(jq -c "$key" "$P/agent-kit.json" 2>&1)"
  done
  is "$c: the dev address stays the template's" "$(jq -r .environments.dev.address "$tpl/agent-kit.json")" "$(k .environments.dev.address)"
  no_ "$c: no .gitlab-ci.yml without hosting" test -e "$P/.gitlab-ci.yml"
done
matches "later: the hand-over says what is missing" 'hosting' "$o2"
matches "later: the hand-over names the deploy and smoke commands" 'deploy' "$o2"
matches "later: the hand-over names smoke" 'smoke' "$o2"

# --- managed ----------------------------------------------------------------------------------------------------------------------------------
mk managed ".hosting = \"managed\" | .dev_address = \"$DEV_URL\" | .prod_address = \"$PROD_URL\""; go managed
is "managed with addresses: both calls succeed" "0 0" "$r1 $r2"
is "managed: dev address recorded" "$DEV_URL" "$(k .environments.dev.address)"
is "managed: prod address recorded" "$PROD_URL" "$(k .environments.prod.address)"
mk managed2 '.hosting = "managed"'; sc managed2 --answers "$A"
is "managed without addresses is accepted" 0 "$rc"

# --- refusals: nothing is created -----------------------------------------------------------------------------------------------------------
refuse() {   # refuse LABEL CASE FILTER FIELD: exit 2 naming FIELD, no folder
  mk "$2" "$3"; sc "$2" --answers "$A"
  is "$1: exit" "$EXIT_USAGE" "$rc"; contains "$1: names $4" "$4" "$out"
  no_ "$1: no project folder" test -e "$P"
}
refuse "own-machine without dev_address" r1 ".hosting = \"own-machine\" | .tag_format = \"semver\" | .prod_address = \"$PROD_URL\"" dev_address
refuse "own-machine without prod_address" r2 ".hosting = \"own-machine\" | .tag_format = \"semver\" | .dev_address = \"$DEV_URL\"" prod_address
refuse "own-machine with an empty dev_address" r3 ".hosting = \"own-machine\" | .tag_format = \"semver\" | .dev_address = \"\" | .prod_address = \"$PROD_URL\"" dev_address
refuse "dev_address without a scheme" r4 ".hosting = \"own-machine\" | .tag_format = \"semver\" | .dev_address = \"localhost:8080\" | .prod_address = \"$PROD_URL\"" dev_address
refuse "prod_address with another scheme" r5 ".hosting = \"own-machine\" | .tag_format = \"semver\" | .dev_address = \"$DEV_URL\" | .prod_address = \"ftp://app.example.test\"" prod_address
refuse "an address with hosting later" r6 ".hosting = \"later\" | .dev_address = \"$DEV_URL\"" dev_address
refuse "an address with no hosting answer" r7 ".prod_address = \"$PROD_URL\"" prod_address
refuse "an unknown hosting" r8 '.hosting = "cloud"' hosting
refuse "hosting that is not text" r9 ".hosting = $NOT_TEXT_VALUE" hosting

# own-machine pipelines deploy only on a vX.Y.Z tag: another tag format is refused naming semver; managed keeps all formats
refuse "own-machine with the default tag format" r10 ".hosting = \"own-machine\" | .dev_address = \"$DEV_URL\" | .prod_address = \"$PROD_URL\" | .tag_format = \"default\"" semver
refuse "own-machine with an own tag format" r11 ".hosting = \"own-machine\" | .dev_address = \"$DEV_URL\" | .prod_address = \"$PROD_URL\" | .tag_format = \"own\" | .tag_format_text = \"v-{date}\"" semver
mk tagown-managed ".hosting = \"managed\" | .tag_format = \"own\" | .tag_format_text = \"v-{date}\""; sc tagown-managed --answers "$A"
is "managed with an own tag format is accepted" 0 "$rc"
mk tagdef-managed '.hosting = "managed" | .tag_format = "default"'; sc tagdef-managed --answers "$A"
is "managed with the default tag format is accepted" 0 "$rc"
mk tagsem-own ".hosting = \"own-machine\" | .dev_address = \"$DEV_URL\" | .prod_address = \"$PROD_URL\" | .tag_format = \"semver\""; sc tagsem-own --answers "$A"
is "own-machine with semver is accepted" 0 "$rc"

# --- tag_format in agent-kit.json ------------------------------------------------------------------------------------------------------------------
mk tagsemver '.tag_format = "semver"'; go tagsemver
is "tag_format semver: recorded in agent-kit.json" semver "$(k .tag_format)"
mk tagdef '.tag_format = "default"'; go tagdef
is "tag_format default: recorded in agent-kit.json" default "$(k .tag_format)"
mk tagown '.tag_format = "own" | .tag_format_text = "ship-N, where N counts up from 1"'; go tagown
is "tag_format own: recorded in agent-kit.json" own "$(k .tag_format)"
is "tag_format own: the text is recorded too" "ship-N, where N counts up from 1" "$(k .tag_format_text)"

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
