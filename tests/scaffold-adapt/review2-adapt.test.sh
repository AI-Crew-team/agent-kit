#!/usr/bin/env bash
# What the scaffold skill writes and says: adapt mode on an own machine, the hosting question, a flat project's lint, and
# exception capture with the analytics features (rules 3, 4, 5 and 7 of the list at the top of tests/scaffold/review2.test.sh).
# reads: kit/skills/scaffold kit/templates/project kit/docs/digests/README.md kit/docs/stages.md kit/skills/release tests/fixtures/scaffold
# shellcheck source=../setup/scaffold-review2.sh
source "$(dirname "$0")/../setup/scaffold-review2.sh"

# --- 3. adapt mode, own-machine: the dev branch and the tag format --------------------------------------------------------------------
fk="$tmp/fakekit"; mkdir -p "$fk/bin" "$fk/skills"
for e in "$src"/kit/*; do n="$(basename "$e")"; case "$n" in bin|skills) ;; *) ln -s "$e" "$fk/$n" ;; esac; done
for e in "$src"/kit/bin/*; do n="$(basename "$e")"; [ "$n" = doctor ] || ln -s "$e" "$fk/bin/$n"; done
cp -R "$sk" "$fk/skills/scaffold"
printf '#!/bin/sh\necho "doctor: stub"\nexit 0\n' >"$fk/bin/doctor"; chmod +x "$fk/bin/doctor"
fksc="$fk/skills/scaffold/scripts/scaffold.sh"
arepo() {   # arepo CASE: a repository with main and the branch $OWN_DEV_BRANCH
  local p="$tmp/ws/$1/proj"; mkdir -p "$p/src"; git -C "$p" init -q -b main
  printf 'echo hello\n' >"$p/src/app.sh"; printf '# Proj\n' >"$p/README.md"; printf '# Rules\n\nUse tabs.\n' >"$p/AGENTS.md"; printf '@AGENTS.md\n' >"$p/CLAUDE.md"
  git -C "$p" add -A; git -C "$p" commit -q -m first; git -C "$p" branch "$OWN_DEV_BRANCH"
}
aans() {   # aans CASE HOST [FILTER]: adapt answers, committed layout, own-machine, dev_branch $OWN_DEV_BRANCH
  jq -n --arg t "$tmp/ws/$1/proj" --arg host "$2" --arg port "$PREVIEW_PORT" --arg da "$DEV_URL" --arg pa "$PROD_URL" --arg db "$OWN_DEV_BRANCH" '{
    mode: "adapt", name: "proj", target: $t, layout: "committed", code_host: $host,
    dev_branch: $db, prod_branch: "main", dev_deploy: "", prod_deploy: "",
    check: "true", test_paths: ["test/**"], runtime_paths: ["src/**"],
    preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped",
    smoke: "", smoke_prod: "", e2e: "echo e2e", tracker: "file", writes: "ask",
    moments: {"planning-started": null, "spec-approved": null, "build-started": null, "build-finished": null,
      "landed": null, "release-checked": null, "released": null, "sent-back": null},
    sizes: {}, mutation: "off", lookups: [], hosting: "own-machine", dev_address: $da, prod_address: $pa
  }' | jq "${3:-.}" >"$tmp/in/$1.json"
  AA="$tmp/in/$1.json"
}
ktree() { rm -rf "${tmp:?}/k-$1"; mkdir -p "$tmp/k-$1"; git -C "$tmp/ws/$1/proj" archive kit-setup | tar -x -C "$tmp/k-$1"; KT="$tmp/k-$1"; }
nocomment() { grep -v '^[[:space:]]*#' "$1"; }
for host in github gitlab; do
  case "$host" in github) pf=".github/workflows/pipeline.yml" ;; gitlab) pf=".gitlab-ci.yml" ;; esac
  arepo "ad-dev-$host"; aans "ad-dev-$host" "$host"
  SC="$fksc" sc "ad-dev-$host" --answers "$AA" --yes; unset SC
  is "adapt $host dev_branch $OWN_DEV_BRANCH: exit" 0 "$rc"
  ktree "ad-dev-$host"
  body="$(nocomment "$KT/$pf" 2>/dev/null)"
  [ -n "$body" ] || bad "adapt $host: $pf was not written"
  lacks "adapt $host: the pipeline does not hard-code develop" "develop" "$body"
  if [ "$host" = github ]; then contains "adapt github: pushes on the dev branch" "branches: [$OWN_DEV_BRANCH, main]" "$body"
  else contains "adapt gitlab: jobs run on the dev branch" "== \"$OWN_DEV_BRANCH\"" "$body"; fi
  # no tag_format in the answers: the tag filter matches the default format of /release
  matches "adapt $host with no tag_format: the tag filter matches release-YYYY-MM-DD.N" 'release-' "$body"
done
# dev and prod branches of the project's own, with the default tag filter: the branch and tag lines, to the character
readonly OWN_DEV=integration OWN_PROD=stable
readonly BRANCH_AND_TAG_LINE='branches:|tags: \[.release|github\.ref == |CI_COMMIT_BRANCH|CI_COMMIT_TAG =~|AGENT_KIT_RELEASE_BASE'
lines_github="$(cat <<'LINES'
branches: [integration, stable]
tags: ['release-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].[0-9]*']
if: github.event_name == 'pull_request' || github.ref == 'refs/heads/integration'
if: github.event_name == 'push' && github.ref_protected && github.ref == 'refs/heads/integration'
if: github.event_name == 'push' && github.ref_protected && github.ref == 'refs/heads/integration'
if: github.ref == 'refs/heads/stable'
AGENT_KIT_RELEASE_BASE: origin/stable
AGENT_KIT_RELEASE_BASE: origin/stable
LINES
)"
lines_gitlab="$(cat <<'LINES'
- if: '$CI_COMMIT_BRANCH == "integration"'
- if: '$CI_PIPELINE_SOURCE == "push" && $CI_COMMIT_REF_PROTECTED == "true" && $CI_COMMIT_BRANCH == "integration"'
- if: '$CI_PIPELINE_SOURCE == "push" && $CI_COMMIT_REF_PROTECTED == "true" && $CI_COMMIT_BRANCH == "integration"'
- if: '$CI_COMMIT_BRANCH == "stable"'
AGENT_KIT_RELEASE_BASE: origin/stable
- if: '$CI_PIPELINE_SOURCE == "push" && $CI_COMMIT_REF_PROTECTED == "true" && $CI_COMMIT_TAG =~ /^release-\d{4}-\d{2}-\d{2}\.\d+$/'
AGENT_KIT_RELEASE_BASE: origin/stable
- if: '$CI_PIPELINE_SOURCE == "push" && $CI_COMMIT_REF_PROTECTED == "true" && $CI_COMMIT_TAG =~ /^release-\d{4}-\d{2}-\d{2}\.\d+$/'
LINES
)"
for host in github gitlab; do
  case "$host" in github) pf=".github/workflows/pipeline.yml" want="$lines_github" ;; gitlab) pf=".gitlab-ci.yml" want="$lines_gitlab" ;; esac
  arepo "ad-own-$host"; git -C "$tmp/ws/ad-own-$host/proj" branch "$OWN_PROD"; git -C "$tmp/ws/ad-own-$host/proj" branch "$OWN_DEV"
  aans "ad-own-$host" "$host" ".dev_branch = \"$OWN_DEV\" | .prod_branch = \"$OWN_PROD\""
  SC="$fksc" sc "ad-own-$host" --answers "$AA" --yes; unset SC
  is "adapt $host, branches of its own: exit" 0 "$rc"
  ktree "ad-own-$host"
  is "adapt $host, branches of its own: the branch and tag lines" "$want" \
    "$(nocomment "$KT/$pf" 2>/dev/null | grep -E -- "$BRANCH_AND_TAG_LINE" | sed 's/^[[:space:]]*//')"
done
arepo ad-tag-def; aans ad-tag-def github '.tag_format = "default"'
SC="$fksc" sc ad-tag-def --answers "$AA" --yes; unset SC
is "adapt own-machine with tag_format default: refused" "$EXIT_USAGE" "$rc"
matches "adapt own-machine with tag_format default: names semver" 'semver' "$out"
arepo ad-tag-own; aans ad-tag-own github '.tag_format = "own" | .tag_format_text = "v-{date}"'
SC="$fksc" sc ad-tag-own --answers "$AA" --yes; unset SC
is "adapt own-machine with an own tag_format: refused" "$EXIT_USAGE" "$rc"
arepo ad-tag-sem; aans ad-tag-sem github '.tag_format = "semver"'
SC="$fksc" sc ad-tag-sem --answers "$AA" --yes; unset SC
is "adapt own-machine with tag_format semver: exit" 0 "$rc"
ktree ad-tag-sem
body="$(nocomment "$KT/.github/workflows/pipeline.yml" 2>/dev/null)"
matches "adapt semver: the tag filter is the vX.Y.Z one" "tags: \['v" "$body"
lacks "adapt semver: no default-format tag filter" "release-" "$body"

# --- 4. SKILL.md asks the hosting question ------------------------------------------------------------------------------------------------
skill="$sk/SKILL.md"
sk_hosting="$(grep -i 'hosting' "$skill" || true)"
[ -n "$sk_hosting" ] || bad "SKILL.md has no step that asks about hosting"
matches "SKILL.md hosting step: own machine is the default" '(own machine|own-machine).*(default|recommend)|(default|recommend).*(own machine|own-machine)' "$sk_hosting"
matches "SKILL.md hosting step: the answers field dev_address" 'dev_address' "$(cat "$skill")"
matches "SKILL.md hosting step: the answers field prod_address" 'prod_address' "$(cat "$skill")"
matches "SKILL.md hosting step: the answers field hosting" '`hosting`' "$(cat "$skill")"
is "SKILL.md stays within $SKILL_MAX_LINES lines" "ok" "$([ "$(wc -l <"$skill" | tr -d ' ')" -le "$SKILL_MAX_LINES" ] && echo ok || echo long)"

# --- 5. a flat project's check holds the stack's lint --------------------------------------------------------------------------------------
LINT_MARK="lint-ran-here"
mk flat-lint ".lint = \"echo $LINT_MARK\""; go flat-lint
is "flat project with lint: both calls succeed" "0 0" "$r1 $r2"
chk="$(k .check)"
contains "flat project: the check runs the lint command" "$LINT_MARK" "$chk"
before "flat project: the lint runs before the tests" "$chk" "$LINT_MARK" "check.sh"
mk flat-nolint; go flat-nolint
lacks "flat project with no lint answer: the check holds no lint" "$LINT_MARK" "$(k .check)"

# --- 7. exception capture and analytics features ---------------------------------------------------------------------------------------------
# posthog-js docs (context7, /posthog/posthog-js, config reference): the init option is `capture_exceptions` (boolean or object),
# unset means the project setting applies. Other option names: disable_session_recording, disable_surveys, advanced_disable_feature_flags.
contains "posthog.ts template enables exception capture" "$OPT_EXCEPTIONS_ON" "$(cat "$src/kit/templates/analytics/web/src/analytics/posthog.ts")"
matches "analytics.md names the features question" 'analytics_features' "$(cat "$sk/references/analytics.md")"
for f in $FEATURES; do matches "analytics.md names $f" "$f" "$(cat "$sk/references/analytics.md")"; done
matches "analytics.md: the non-technical track gets the features off by default" 'non-technical.*(default|off)|(default|off).*non-technical' "$(cat "$sk/references/analytics.md")"
matches "SKILL.md names the answers field analytics_features" 'analytics_features' "$(cat "$skill")"
cat >"$tmp/vuegen.sh" <<'GEN'
#!/bin/sh
mkdir -p src test public
printf '{"name":"demo-app","version":"0.0.0","private":true,"type":"module","scripts":{"test":"vitest run"},"dependencies":{"vue":"^3.5.0"}}\n' >package.json
printf "import { createApp } from 'vue'\n\nimport App from './App.vue'\n\nconst app = createApp(App)\n\napp.mount('#app')\n" >src/main.ts
printf '<script setup lang="ts"></script>\n\n<template>\n  <h1>You did it!</h1>\n</template>\n' >src/App.vue
printf '<!doctype html>\n<html><body><div id="app"></div></body></html>\n' >index.html
echo 'exit 0' >test/app.test.sh
GEN
amk() { mk "$1" ".generator = \"sh $tmp/vuegen.sh\" | .analytics = \"on\" | ${2:-.}"; }
amk feat-none; go feat-none
is "analytics on, no features: both calls succeed" "0 0" "$r1 $r2"
ph="$(cat "$P/src/analytics/posthog.ts" 2>/dev/null)"
contains "analytics on: exception capture is on in the project's init" "$OPT_EXCEPTIONS_ON" "$ph"
for o in $OPT_REPLAY $OPT_SURVEYS $OPT_FLAGS; do contains "no features chosen: $o is disabled" "$o: true" "$ph"; done
amk feat-replay '.analytics_features = ["replay"]'; go feat-replay
is "analytics_features replay: both calls succeed" "0 0" "$r1 $r2"
ph="$(cat "$P/src/analytics/posthog.ts" 2>/dev/null)"
lacks "replay chosen: session recording is not disabled" "$OPT_REPLAY: true" "$ph"
contains "replay chosen: surveys stay disabled" "$OPT_SURVEYS: true" "$ph"
contains "replay chosen: flags stay disabled" "$OPT_FLAGS: true" "$ph"
amk feat-exp '.analytics_features = ["experiments", "surveys"]'; go feat-exp
is "analytics_features experiments, surveys: both calls succeed" "0 0" "$r1 $r2"
ph="$(cat "$P/src/analytics/posthog.ts" 2>/dev/null)"
lacks "experiments chosen: flags are not disabled (experiments need them)" "$OPT_FLAGS: true" "$ph"
lacks "surveys chosen: surveys are not disabled" "$OPT_SURVEYS: true" "$ph"
contains "experiments and surveys chosen: replay stays disabled" "$OPT_REPLAY: true" "$ph"
amk feat-bad '.analytics_features = ["telepathy"]'; sc feat-bad --answers "$A"
is "an unknown feature: exit" "$EXIT_USAGE" "$rc"; contains "an unknown feature names the field" "analytics_features" "$out"
mk feat-off '.analytics = "off" | .analytics_features = ["replay"]'; sc feat-off --answers "$A"
is "analytics_features with analytics off: exit" "$EXIT_USAGE" "$rc"; contains "features with analytics off names the field" "analytics_features" "$out"
amk feat-text '.analytics_features = "replay"'; sc feat-text --answers "$A"
is "analytics_features that is not a list: exit" "$EXIT_USAGE" "$rc"

[ "$fails" = 0 ] && echo "review2 (adapt and analytics): all tests pass"
exit "$fails"
