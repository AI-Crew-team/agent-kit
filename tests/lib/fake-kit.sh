# shellcheck shell=bash
# shellcheck disable=SC2034,SC2154  # kit and brain are shared with the suites that source this file; src is lib.sh's
# A made-up kit for the suites of the install targets: the real bin, guard hooks and session reminder, fake rules, skills and deny list.
# Source it after lib.sh. fake_kit KIT BRAIN makes both folders.
readonly FAKE_META='metadata:\n  origin: own\n  licence: own\n  share: yes\n'
readonly -a GUARD_HOOKS=(command-guard agy-guard merge-word push-guard kill-guard check-guard bg-job temp-rm spec-guard)

fake_skill() {   # fake_skill DIR NAME TOOLS [FRONTMATTER-LINE]
  mkdir -p "$1/$2"
  printf -- "---\nname: %s\ndescription: %s.\n${4:+$4\n}$FAKE_META  tools: [%s]\n---\nBody.\n" "$2" "$2" "$3" >"$1/$2/SKILL.md"
}

fake_kit() {   # fake_kit KIT BRAIN
  local k="$1" b="$2" h
  mkdir -p "$k/bin" "$k/rules" "$k/agents" "$k/docs" "$k/settings/claude" "$k/hooks" "$b/skills"
  cp -R "$src"/kit/bin/. "$k/bin/"; cp "$src/kit/tiers.json" "$src/kit/budgets.json" "$src/kit/models.json" "$k/"
  for h in "${GUARD_HOOKS[@]}" lanify-reminder leftovers thread-leave; do [ ! -d "$src/kit/hooks/$h" ] || cp -R "$src/kit/hooks/$h" "$k/hooks/"; done
  # doctor runs every hook's test.sh; the real ones have their own suites
  for h in "$k"/hooks/*/; do [ ! -f "$h/test.sh" ] || echo 'exit 0' >"$h/test.sh"; done
  for h in grok codex antigravity; do [ ! -d "$src/kit/settings/$h" ] || cp -R "$src/kit/settings/$h" "$k/settings/"; done
  echo '# global rules' >"$k/rules/AGENTS.global.md"; echo doc >"$k/docs/note.txt"
  printf -- "---\nname: reviewer\ndescription: Reviews.\ntier: light\n$FAKE_META---\nReview.\n" >"$k/agents/reviewer.md"
  cat >"$k/settings/claude/deny.json" <<'J'
{"permissions": {"deny": [
  "Bash(git reset --hard*)", "Bash(rm -r*)", "Bash(security find-generic-password * -w*)",
  "Read(~/.ssh/**)", "Read(.env)", "Read(.env.*.local)", "Read(/.claude.json)", "Edit(/hooks/**)"]}}
J
  echo '# index' >"$b/index.md"; echo '- brain rule' >"$b/rules.local.md"
}

# Every file and link of a home except the kit's state folder, with contents hashed.
snap_dir() {   # snap_dir DIR
  (cd "$1" && find . -path ./.agent-kit -prune -o -print | LC_ALL=C sort | while IFS= read -r p; do
    if [ -L "$p" ]; then echo "L $p -> $(readlink "$p")"; elif [ -d "$p" ]; then echo "D $p"; else echo "F $p $(shasum "$p" | cut -d' ' -f1)"; fi; done)
}

same() {   # same LABEL EXPECTED ACTUAL
  [ "$2" = "$3" ] && return 0
  echo "  $1:"; diff <(printf '%s\n' "$2") <(printf '%s\n' "$3") | sed 's/^/    /'; fails=$((fails+1))
}
# The first Python that has a TOML parser of its own (3.11 and later); the python3 of macOS has none.
TOML_PYTHON=python3
for name in python3 python3.11 python3.12 python3.13 python3.14 python3.15; do
  if "$name" -I -c 'import tomllib' 2>/dev/null; then TOML_PYTHON="$name"; break; fi
done
# toml FILE JQ-FILTER: the file as TOML read by Python's own parser, then asked through jq
toml() {
  "$TOML_PYTHON" -I -c 'import json, sys, tomllib; json.dump(tomllib.load(open(sys.argv[1], "rb")), sys.stdout)' "$1" | jq -c "$2"
}
# holds LABEL FILE JQ-FILTER: the filter is true for that TOML file
holds() {
  local got; got="$(toml "$2" "$3" 2>&1)"
  [ "$got" = true ] || { echo "  $1: not true of $2: $got"; sed 's/^/    /' "$2" 2>/dev/null; fails=$((fails+1)); }
}
