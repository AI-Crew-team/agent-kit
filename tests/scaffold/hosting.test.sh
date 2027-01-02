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
# reads: kit/skills/scaffold kit/templates/project kit/bin/doctor tests/fixtures/scaffold
# shellcheck source=../setup/scaffold-hosting.sh
source "$(dirname "$0")/../setup/scaffold-hosting.sh"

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

exit "$fails"
