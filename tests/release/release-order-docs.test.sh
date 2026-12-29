#!/usr/bin/env bash
# The release order and the version rule, as the texts say them. After the merge of the dev branch into main and the push
# of main, /release waits for the main pipeline (`kit-bin/host/code-host pipeline main`) and only then pushes the tag; the tag's
# pipeline deploys production and runs the production smoke check, so /release no longer does that itself for a project with a
# pipeline file (.gitlab-ci.yml or .github/workflows/pipeline.yml). A project with no pipeline file keeps the old path. The tag
# is vX.Y.Z from kit-bin/landing/next-version when the project's tag_format is semver, else the project's own format.
# Text checks only: each one matches key tokens (case-insensitive), so any sensible wording passes. The sentence about the tag's
# pipeline is checked as "production deploy ... the tag's pipeline" in either order; write it as one sentence.
source "$(dirname "$0")/../lib/lib.sh"
readonly GAP=200
readonly GAP_SENTENCE=120
readonly GAP_APOS=3
cd "$src" || exit 1
rel="kit/skills/release/SKILL.md"; stages="kit/docs/stages.md"; scaf="kit/skills/scaffold/SKILL.md"; driver="kit/docs/code-host-driver.md"
has() { grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/"; fails=$((fails+1)); }; }
hasnt() { ! grep -Eiq -- "$2" <<<"$3" || { echo "  $1: still matches /$2/"; fails=$((fails+1)); }; }
flat() { tr '\n' ' ' <"$1"; }
# offset TEXT REGEX: the character offset of the first match of REGEX in TEXT, or -1
offset() { local rest; rest="$(printf '%s' "$1" | perl -e 'local $/; $_ = <STDIN>; if (/'"$2"'/i) { print $-[0] } else { print -1 }')"; printf '%s' "$rest"; }
# order LABEL TEXT FIRST SECOND: the first match of FIRST comes before the first match of SECOND, and both exist
order() {
  local a b
  a="$(offset "$2" "$3")"; b="$(offset "$2" "$4")"
  if [ "$a" -lt 0 ] || [ "$b" -lt 0 ]; then echo "  $1: missing /$3/ (at $a) or /$4/ (at $b)"; fails=$((fails+1)); return 0; fi
  [ "$a" -lt "$b" ] || { echo "  $1: /$3/ (at $a) does not come before /$4/ (at $b)"; fails=$((fails+1)); }
}
TAG_PUSH='push(es)? the tag'
TAG_PIPELINE_SENTENCE='(production deploy|deploys? production)[^.]{0,'"$GAP_SENTENCE"'}tag.{0,'"$GAP_APOS"'}s? pipeline|tag.{0,'"$GAP_APOS"'}s? pipeline[^.]{0,'"$GAP_SENTENCE"'}(production deploy|deploys? production)'

# --- release/SKILL.md --------------------------------------------------------------------------------------------------------
steps="$(awk '/^## Steps/ {f=1} /^## The stop block/ {f=0} f' "$rel" | tr '\n' ' ')"
[ -n "$steps" ] || { echo "  $rel: no Steps section"; fails=$((fails+1)); }
has "release: waits with kit-bin/host/code-host pipeline <production branch>" 'code-host pipeline <production branch>' "$steps"
has "release: pushes the tag" "$TAG_PUSH" "$steps"
order "release: the tag is pushed after the wait on the pipeline" "$steps" 'code-host pipeline <production branch>' "$TAG_PUSH"
order "release: the wait comes after the merge" "$steps" 'code_host\.merge' 'code-host pipeline <production branch>'
has "release: a green main pipeline proceeds" 'success.{0,'"$GAP"'}proceed|proceed.{0,'"$GAP"'}success' "$steps"
has "release: a failed main pipeline stops and tells the owner" 'failed.{0,'"$GAP"'}stop.{0,'"$GAP"'}owner' "$steps"
has "release: none on a host without pipelines proceeds with a note" 'none.{0,'"$GAP"'}proceed.{0,'"$GAP"'}note|none.{0,'"$GAP"'}note.{0,'"$GAP"'}proceed' "$steps"
has "release: running keeps waiting up to a limit stated in minutes or hours" 'running.{0,'"$GAP"'}(up to|at most|limit).{0,'"$GAP"'}[0-9]+ ?(minutes|min|hours)' "$steps"
has "release: production deploy belongs to the tag's pipeline" "$TAG_PIPELINE_SENTENCE" "$steps"
has "release: names both pipeline files" '\.gitlab-ci\.yml.{0,'"$GAP"'}\.github/workflows/pipeline\.yml|\.github/workflows/pipeline\.yml.{0,'"$GAP"'}\.gitlab-ci\.yml' "$steps"
has "release: a project with no pipeline file deploys and smokes production itself" 'no pipeline file.{0,'"$GAP"'}environments\.prod\.deploy|environments\.prod\.deploy.{0,'"$GAP"'}no pipeline file' "$steps"
has "release: that path still runs smoke_prod" 'no pipeline file.{0,'"$GAP"'}smoke_prod|smoke_prod.{0,'"$GAP"'}no pipeline file' "$steps"
desc="$(awk '/^description:/' "$rel")"
hasnt "release: the description no longer says it deploys production and then tags" 'deploys production, tags' "$desc"
# The tag: vX.Y.Z from next-version for a semver project, the project's own format otherwise.
has "release: the tag is vX.Y.Z from kit-bin/landing/next-version" 'vX\.Y\.Z.{0,'"$GAP"'}kit-bin/landing/next-version|kit-bin/landing/next-version.{0,'"$GAP"'}vX\.Y\.Z' "$steps"
has "release: that holds when the project's format is semver (agent-kit.json tag_format)" 'tag_format.{0,'"$GAP"'}semver|semver.{0,'"$GAP"'}tag_format' "$steps"
has "release: otherwise the project's own format" "project.s own format|own format" "$steps"

# --- stages.md: the Release stage digest ------------------------------------------------------------------------------------------
block="$(awk '/^1\. Run `tracker\.check` when the project has it and fix what it lists/ {f=1} f && !/^[0-9]+\. / {f=0} f' "$stages" | tr '\n' ' ')"
[ -n "$block" ] || { echo "  $stages: cannot find the Release stage's numbered list"; fails=$((fails+1)); }
has "stages: waits with kit-bin/host/code-host pipeline <production branch>" 'code-host pipeline <production branch>' "$block"
has "stages: pushes the tag" "$TAG_PUSH" "$block"
order "stages: the tag is pushed after the wait on the pipeline" "$block" 'code-host pipeline <production branch>' "$TAG_PUSH"
has "stages: production deploy belongs to the tag's pipeline" "$TAG_PIPELINE_SENTENCE" "$block"
has "stages: a project with no pipeline file keeps the old path" 'no pipeline file' "$block"
has "stages: the tag is vX.Y.Z from next-version for a semver project" 'next-version' "$block"

# --- code-host-driver.md -----------------------------------------------------------------------------------------------------------
has "driver doc: the pipeline command is listed with its four states" '`pipeline REF`.{0,'"$GAP"'}success.{0,'"$GAP"'}failed.{0,'"$GAP"'}running.{0,'"$GAP"'}none' "$(flat "$driver")"
has "driver doc: the git driver always answers none" 'git.{0,'"$GAP"'}none|none.{0,'"$GAP"'}git' "$(grep -E '^\| `pipeline REF`' "$driver" || true)"

# --- scaffold/SKILL.md ---------------------------------------------------------------------------------------------------------------------
sk="$(flat "$scaf")"
hasnt "scaffold: /release has a rule for the version number now" 'no rule for choosing a version number' "$sk"
hasnt "scaffold: no sentence says vX.Y.Z is not offered" 'so .?vX\.Y\.Z.? is not offered' "$sk"
has "scaffold: step 8 recommends vX.Y.Z" 'vX\.Y\.Z.{0,'"$GAP_APOS"'}\(recommended\)' "$(grep -E '\*\*Git flow\*\*' "$scaf")"
has "scaffold: step 8 still offers release-YYYY-MM-DD.N" 'release-YYYY-MM-DD\.N' "$(grep -E '\*\*Git flow\*\*' "$scaf")"
exit "$fails"
