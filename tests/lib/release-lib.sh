# shellcheck shell=bash
# shellcheck disable=SC2034  # prof and orig are read by the tests that source this file
# Fixtures shared by the release-copy tests: update.test.sh, install-relink.test.sh,
# doctor-release.test.sh. Source it; it is not a test. Everything lives under one mktemp dir,
# and HOME points into it, so a wrong build can't reach the real ~/.local/share/agent-kit.
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
# shellcheck source=../kit/bin/lib.sh
source "$src/kit/bin/lib.sh"
readonly TESTLIB_MAC_BASH_MAJOR=3
readonly TESTLIB_JQ_ARGS_SHIFT=3
readonly TESTLIB_SNIPPET_CHARS=160
readonly TESTLIB_DIFF_LINES=6

tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'chmod -R u+w "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT   # release copies are read-only
mkdir -p "$tmp/home"; export HOME="$tmp/home"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null

# The kit must work with macOS's bash 3.2; PATH's bash is newer here. Make "env bash" mean /bin/bash.
if [ -x /bin/bash ] && /bin/bash -c '[ "${BASH_VERSINFO[0]}" = "$1" ]' _ "$TESTLIB_MAC_BASH_MAJOR"; then
  mkdir -p "$tmp/bash3"; ln -s /bin/bash "$tmp/bash3/bash"; export PATH="$tmp/bash3:$PATH"
fi

fail() { echo "  $*"; fails=$((fails + 1)); }
ok_if() {   # ok_if LABEL CMD ARGS...: the command must succeed
  local label="$1"; shift
  "$@" >/dev/null 2>&1 || fail "$label: failed: $*"
}
jq_ok() {   # jq_ok LABEL FILTER FILE [JQ-ARGS...]: the filter must come out true
  local label="$1" f="$2" file="$3"; shift "$TESTLIB_JQ_ARGS_SHIFT"
  jq -e "$@" "$f" "$file" >/dev/null 2>&1 || fail "$label: jq says no: $f ($(jq -c . "$file" 2>&1 | head -c "$TESTLIB_SNIPPET_CHARS"))"
}
matches() {   # matches LABEL REGEX TEXT: case-insensitive extended regex somewhere in TEXT
  grep -qiE -- "$2" <<<"$3" || fail "$1: output lacks /$2/: $(head -c "$TESTLIB_SNIPPET_CHARS" <<<"$3")"
}
rc_in() {   # rc_in LABEL "1 2" RC
  case " $2 " in *" $3 "*) ;; *) fail "$1: expected exit $2, got $3" ;; esac
}

mode() { if [ "$(uname)" = Darwin ]; then stat -f %Lp "$1"; else stat -c %a "$1"; fi; }
snap() {   # snap PATH: every entry with its type, link target or content hash and mode; "absent" if none
  if [ ! -e "$1" ] && [ ! -L "$1" ]; then echo absent; return; fi
  ( cd "$1" || exit 1
    find . | LC_ALL=C sort | while IFS= read -r p; do
      if [ -L "$p" ]; then echo "L $p -> $(readlink "$p")"
      elif [ -d "$p" ]; then echo "D $p $(mode "$p")"
      else echo "F $p $(file_hash "$p") $(mode "$p")"; fi
    done )
}
same_snap() {   # same_snap LABEL BEFORE AFTER
  [ "$2" = "$3" ] || fail "$1: changed: $(diff <(echo "$2") <(echo "$3") | head -"$TESTLIB_DIFF_LINES" | tr '\n' '|')"
}

# One fixture kit under DIR/kit. Version 1 has skill "gone", version 2 has skill "fresh" instead,
# a different rules text and a different @KIT@ settings value. Complete enough for doctor.
write_kit() {   # write_kit DIR VERSION
  local d="$1" v="$2" extra=gone
  [ "$v" = 1 ] || extra=fresh
  rm -rf "$d/kit"
  mkdir -p "$d/kit/bin" "$d/kit/rules" "$d/kit/settings/claude" "$d/kit/skills/alpha" "$d/kit/skills/$extra" "$d/kit/agents" "$d/kit/docs"
  cp -R "$src"/kit/bin/. "$d/kit/bin/"; cp "$src/kit/tiers.json" "$src/kit/budgets.json" "$d/kit/"
  printf '# rules v%s\n- one\n' "$v" >"$d/kit/rules/AGENTS.global.md"
  printf '| Rule | Why |\n|---|---|\n| one | it broke |\n' >"$d/kit/rules/AGENTS.global.why.md"
  printf -- '---\nname: alpha\ndescription: Does alpha things.\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nBody v%s\n' "$v" >"$d/kit/skills/alpha/SKILL.md"
  printf -- '---\nname: %s\ndescription: Extra skill.\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nBody\n' "$extra" >"$d/kit/skills/$extra/SKILL.md"
  printf -- '---\nname: finder\ndescription: Finds.\ntier: light\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nFind v%s.\n' "$v" >"$d/kit/agents/finder.md"
  printf '{"env": {"KIT_DIR": "@KIT@", "KIT_MARK": "@KIT@/mark-v%s"}, "permissions": {"deny": ["NotebookEdit"]}}\n' "$v" >"$d/kit/settings/claude/base.json"
  printf 'note v%s\n' "$v" >"$d/kit/docs/note.txt"
}

# A release folder as update would build it, made by hand: DIR/kit and DIR/RELEASE.
write_release() {   # write_release DIR TAG SHA
  jq -n --arg t "$2" --arg s "$3" --arg h "$(tree_hash "$1/kit")" '{tag: $t, sha: $s, hash: $h}' >"$1/RELEASE"
}

# A throwaway profile with settings the kit must leave alone. Sets prof and orig.
new_profile() {   # new_profile NAME
  prof="$tmp/$1"; mkdir -p "$prof"
  printf '{"model": "sonnet", "permissions": {"deny": ["Existing"]}}\n' >"$prof/settings.json"
  orig="$(jq -S . "$prof/settings.json")"
}
