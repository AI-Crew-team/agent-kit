#!/usr/bin/env bash
# The question "Show sessions" of both ways of scaffold: the one shared text in options.md, the two hand-overs that point to
# it, and a new and an adapted project with tracker lanify, where a yes turns the folder on for the project's key. Fixture
# generator and check, a kit copy whose doctor does nothing, a temp HOME and a stand-in for the connector's program.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../fixtures/scaffold/lint-tools.sh
source "$src/tests/fixtures/scaffold/lint-tools.sh"
# shellcheck source=program-stub.sh
source "$src/tests/lanify/program-stub.sh"
readonly KEY=LAN
readonly ON_CALL="on $KEY"
readonly PREVIEW_PORT=4173
readonly HANDOVER_STEP=13 LOG_TAIL_LINES=5
readonly WAYS="new adapted"
readonly FIX="$src/tests/fixtures/scaffold"
readonly SKILL_DIR="$src/kit/skills/scaffold"
readonly STEP_NAME="Connect the repository"
readonly LINK_PART="settings?tab=integrations&project="
readonly QUESTION="Show sessions from this project in Lanify?"
readonly REASON="Without this, your sessions do not show on the Lanify board."
readonly STILL_FINISHED="the setup is still finished"
readonly CONNECT="curl -fsSL https://lanify.app/connect.sh | sh"
readonly SUBCOMMANDS="state on no connect"
# what only the shared text may hold
readonly ONCE=("$REASON" "$CONNECT" "$QUESTION" "lanify-sessions on" "lanify-sessions no" "lanify-sessions connect" "$LINK_PART")
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$tmp/gitconfig"
mkdir -p "$HOME" "$tmp/cwd" "$tmp/in"
git config --file "$tmp/gitconfig" user.email t@example.com; git config --file "$tmp/gitconfig" user.name t
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR AGENT_KIT_OS
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }

# --- the texts ---------------------------------------------------------------------------------------------------------------
options="$(cat "$SKILL_DIR/references/options.md")"
contains "options.md: the question" "$QUESTION" "$options"
contains "options.md: why yes is recommended" "$REASON" "$options"
contains "options.md: the connect command" "$CONNECT" "$options"
for sub in $SUBCOMMANDS; do contains "options.md: the subcommand $sub" "lanify-sessions $sub" "$options"; done
contains "options.md: a failed step leaves the setup finished" "$STILL_FINISHED" "$options"
contains "options.md: the step of the hand-over" "$STEP_NAME in Lanify" "$options"
contains "options.md: the step's link" "$LINK_PART" "$options"
is "options.md holds the recommendation once" 1 "$(grep -cF "$REASON" <<<"$options")"
# SKILL.md step 13 and the hand-over of adapt.md
step="$(grep -E "^$HANDOVER_STEP\\. " "$SKILL_DIR/SKILL.md")"
over="$(awk '/^## The hand-over/ {f=1} f' "$SKILL_DIR/references/adapt.md")"
for pair in "SKILL.md:$step" "adapt.md:$over"; do
  file="${pair%%:*}"; text="${pair#*:}"
  contains "$file hand-over: names the question" "Show sessions" "$text"
  contains "$file hand-over: points to options.md" "options.md" "$text"
  contains "$file hand-over: names the repository step" "$STEP_NAME" "$text"
done
for f in "$SKILL_DIR/SKILL.md" "$SKILL_DIR/references/adapt.md"; do
  for phrase in "${ONCE[@]}"; do lacks "${f##*/} holds no second copy" "$phrase" "$(cat "$f")"; done
done

# --- a new and an adapted project --------------------------------------------------------------------------------------------
fk="$tmp/kitcopy/kit"; mkdir -p "$fk/bin"   # the real kit, with a doctor that does nothing: a real run takes minutes
for e in "$src"/kit/*; do [ "${e##*/}" = bin ] || cp -R "$e" "$fk/"; done
for e in "$src"/kit/bin/*; do [ "${e##*/}" = doctor ] || ln -s "$e" "$fk/bin/${e##*/}"; done
printf '#!/bin/sh\nexit 0\n' >"$fk/bin/doctor"; chmod +x "$fk/bin/doctor"
sx() { (cd "$tmp/cwd" && env -i PATH="$PATH" NODE_PATH="$NODE_PATH" HOME="$HOME" GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1 bash "$fk/skills/scaffold/scripts/scaffold.sh" "$@" 2>&1); }

scaffold_new() {   # prints the project's folder on the last line
  local in="$tmp/in/new.json" target="$tmp/ws/new/demo-app" out
  jq -n --arg t "$target" --arg f "$FIX" --arg port "$PREVIEW_PORT" --arg k "$KEY" \
    --argjson m "$(jq -c '.tracker.moments' "$src/kit/templates/project/agent-kit.json")" '{
    name: "demo-app", target: $t, goal: "A small app that says hello to the people at the front desk.",
    platform: "web", package_manager: "none", generator: ("sh " + $f + "/gen.sh"), needs: ["sh"],
    check: ("sh " + $f + "/check.sh"), test_paths: ["test/**"], test_file: "test/app.test.sh", runtime_paths: ["src/**", "package.json"],
    preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped",
    tracker: "lanify", tracker_project: $k, writes: "auto", moments: $m, code_host: "git", account: "me", visibility: "private",
    design: "no", tag_format: "default", tag_format_text: "", mutation: "off", lookups: []
  }' >"$in"
  out="$(sx --answers "$in" --yes --stage generate)" || { echo "$out"; return 1; }
  jq 'reduce .generator_paths[] as $p ({}; .[$p] = "a part of the app")' "$target/private/scaffold-state.json" >"$tmp/in/new-files.json"
  out="$(sx --answers "$in" --generator-files "$tmp/in/new-files.json" --yes)" || { echo "$out"; return 1; }
  echo "$target"
}
scaffold_adapted() {
  local in="$tmp/in/adapted.json" target="$tmp/ws/adapted/proj" out
  mkdir -p "$target"; git -C "$target" init -q -b main; echo x >"$target/f"; git -C "$target" add f
  git -C "$target" commit -q -m first; git -C "$target" branch develop
  jq -n --arg t "$target" --arg port "$PREVIEW_PORT" --arg k "$KEY" '{
    mode: "adapt", name: "proj", target: $t, layout: "private", code_host: "git",
    dev_branch: "develop", prod_branch: "main", dev_deploy: "echo deploy dev", prod_deploy: "echo deploy prod",
    check: "make check", test_paths: ["test/**"], runtime_paths: ["src/**"],
    preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped", smoke: "echo smoke", smoke_prod: "echo smoke prod", e2e: "echo e2e",
    tracker: "lanify", tracker_project: $k, writes: "ask",
    moments: {"planning-started": null, "spec-approved": null, "build-started": null, "build-finished": null,
      "landed": null, "release-checked": null, "released": null, "sent-back": null},
    sizes: {}, mutation: "off", lookups: []
  }' >"$in"
  out="$(sx --answers "$in" --yes)" || { echo "$out"; return 1; }
  echo "$target"
}
# one_way WAY: build the project, then ask for its state and answer yes, in a HOME and with a stand-in of its own
one_way() {
  local dir out
  dir="$("scaffold_$1")" || { echo "  $1: scaffold failed: $(tail -n "$LOG_TAIL_LINES" <<<"$dir")"; fails=$((fails+1)); return; }
  dir="$(tail -n 1 <<<"$dir")"
  export HOME="$tmp/$1-home"; mkdir -p "$HOME"
  lanify_program_start "$tmp/$1-stub"; lanify_program_install links
  is "$1: a clean project after scaffold" "" "$(git -C "$dir" status --porcelain)"
  out="$(cd "$dir" && bash "$src/kit/bin/host/lanify-sessions" state 2>&1)"
  is "$1: state before the yes" off "$out"
  is "$1: state turns nothing on" "" "$(lanify_program_ons)"
  out="$(cd "$dir" && bash "$src/kit/bin/host/lanify-sessions" on 2>&1)"; check "$1: the yes" 0 $?
  is "$1: a yes makes one call, with the project's key" "$ON_CALL" "$(lanify_program_ons)"
  is "$1: git status after the yes" "" "$(git -C "$dir" status --porcelain)"
}
for way in $WAYS; do
  ( fails=0; one_way "$way" >"$tmp/$way.out" 2>&1; echo "$fails" >"$tmp/$way.fails" ) &
done
wait
for way in $WAYS; do
  cat "$tmp/$way.out"
  count="$(cat "$tmp/$way.fails" 2>/dev/null)"; fails=$((fails + ${count:-1}))
done
exit "$((fails > 0))"
