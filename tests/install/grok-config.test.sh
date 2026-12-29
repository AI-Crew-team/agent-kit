#!/usr/bin/env bash
# The shapes of a Grok home's config.toml that install --target grok merges into (kit/bin/toml-entries.pl): the deny list
# into permission.deny and BRAIN_DIR into env. Each shape is installed, read back with Python's TOML parser, and
# uninstalled to the same bytes; a shape the kit cannot add to safely stops the install. Fake homes under mktemp; no grok.
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/../lib/fake-kit.sh"
readonly EXIT_CONFLICT=1
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/user"; mkdir -p "$HOME"
kit="$tmp/kit"; brain="$tmp/brain"
fake_kit "$kit" "$brain"
readonly OURS='Bash(rm -r*)'
n=0
case_home() {   # case_home CONFIG-TEXT: a new home holding that config.toml; sets home and config
  n=$((n + 1)); home="$tmp/home-$n"; config="$home/config.toml"; mkdir -p "$home"; printf '%s' "$1" >"$config"
}
gk() { "$kit/bin/install" --target grok --profile "$home" "$@" 2>&1; }
round_trip() {   # round_trip LABEL JQ-FILTER: install, the filter holds, a rerun changes nothing, uninstall restores the bytes
  local label="$1" before out
  before="$(cat "$config")"
  out="$(gk --brain "$brain")"; check "$label: install" 0 $?
  holds "$label" "$config" "$2"
  holds "$label: the kit's rule" "$config" ".permission.deny | index(\"$OURS\") != null"
  holds "$label: BRAIN_DIR" "$config" ".env.BRAIN_DIR == \"$brain\""
  out="$(gk --brain "$brain")"; contains "$label: rerun no-op" "nothing to change" "$out"
  out="$(gk --uninstall)"; check "$label: uninstall" 0 $?
  same "$label: config.toml after uninstall" "$before" "$(cat "$config")"
}
refused_shape() {   # refused_shape LABEL TEXT-IN-MESSAGE: the install stops and writes nothing
  local before out
  before="$(snap_dir "$home")"
  out="$(gk --brain "$brain")"; check "$1: refused" "$EXIT_CONFLICT" $?
  contains "$1: says why" "$2" "$out"
  same "$1: nothing changed" "$before" "$(snap_dir "$home")"
}

case_home $'[permission]\ndeny = ["Bash(sudo *)", \'Read(a)\']\n'
round_trip "an inline list" '.permission.deny | index("Bash(sudo *)") != null and index("Read(a)") != null'
case_home $'[permission]\ndeny = []\n'
round_trip "an empty list" '.permission.deny | length > 1'
case_home $'[permission]\nallow = ["Bash(git *)"]\n\n[ui]\ncompact_mode = true\n'
round_trip "a table with no deny list" '.permission.allow == ["Bash(git *)"] and .ui.compact_mode'
case_home $'[permission]\ndeny = [  # mine\n    "Bash(sudo *)",   # keep\n    "Bash(a [b] # c)"\n]\n'
round_trip "a list over several lines, with comments" '.permission.deny | index("Bash(a [b] # c)") != null and index("Bash(sudo *)") != null'
case_home $'permission.deny = ["Bash(sudo *)"]\nmodel = "x"\n'
round_trip "a dotted key" '.permission.deny | index("Bash(sudo *)") != null'
case_home $'[[permission.rules]]\naction = "deny"\ntool = "bash"\n'
round_trip "rules as an array of tables" '.permission.rules[0].tool == "bash"'
case_home $'notes = """\n[permission]\ndeny = [\n"""\n'
round_trip "the words inside a multi-line string" '.notes | startswith("[permission]")'
case_home $'[env]\nOTHER = "1"\n\n[model.a]\nbase_url = "http://localhost" # [env]\n'
round_trip "another env key" '.env.OTHER == "1" and .model.a.base_url == "http://localhost"'
case_home $'[ models ]\ndefault = "a"\n["permission"]\n"deny" = ["Bash(sudo *)"]\n'
round_trip "quoted names and spaces" '.models.default == "a" and (.permission.deny | index("Bash(sudo *)") != null)'

# Every byte comes back, also when the file does not end in a line break, which $(cat) would hide.
for text in 'model = "x"' $'[env]\nOTHER = "1"' '[env]' $'[permission]\ndeny = ["a"]' $'model = "x"\n\n' $'# only a comment'; do
  case_home "$text"; cp "$config" "$tmp/bytes.toml"
  gk --brain "$brain" >/dev/null; gk --uninstall >/dev/null
  cmp -s "$tmp/bytes.toml" "$config" || { echo "  not the same bytes after uninstall: $(jq -Rs . <"$tmp/bytes.toml") became $(jq -Rs . <"$config")"; fails=$((fails+1)); }
done
# Comments the person wrote on the kit's own lines stay after uninstall; a line they added later keeps its line break.
case_home 'model = "x"'; gk --brain "$brain" >/dev/null
perl -pi -e 's/^(\[env\])$/$1 # my shell/; s/^(BRAIN_DIR = .*)$/$1 # my brain/' "$config"; printf 'EXTRA = "1"\n' >>"$config"
out="$(gk --uninstall)"; check "comments on the kit's lines: uninstall" 0 $?
for text in '# my shell' '# my brain' 'EXTRA = "1"'; do contains "comments on the kit's lines" "$text" "$(cat "$config")"; done
lacks "comments on the kit's lines: the value is gone" BRAIN_DIR "$(cat "$config")"
holds "comments on the kit's lines: still TOML" "$config" '.env == {"EXTRA": "1"}'
case_home ''; gk --brain "$brain" >/dev/null; perl -pi -e 's/^(\[env\])$/$1 # my shell/' "$config"
gk --uninstall >/dev/null; contains "a comment on a table that is empty again" "# my shell" "$(cat "$config" 2>/dev/null)"

# A rule the person already has is theirs: not added twice, and uninstall leaves it.
case_home "$(printf '[permission]\ndeny = ["%s"]\n' "$OURS")"
out="$(gk)"; check "own copy of a rule" 0 $?
holds "the rule is there once" "$config" "[.permission.deny[] | select(. == \"$OURS\")] | length == 1"
out="$(gk --uninstall)"; holds "the person's copy stays" "$config" ".permission.deny == [\"$OURS\"]"

# Entries the person adds to what the kit made stay, with the table.
case_home ''; rm "$config"
out="$(gk --brain "$brain")"; check "no file yet" 0 $?
python3 -I - "$config" <<'PY'
import sys
path = sys.argv[1]
text = open(path).read().replace("deny = [\n", "deny = [\n  \"Bash(mine)\",\n", 1).replace("[env]\n", "[env]\nMINE = \"1\"\n", 1)
open(path, "w").write(text)
PY
out="$(gk --uninstall)"; check "uninstall with their additions" 0 $?
holds "their additions stay" "$config" '.permission.deny == ["Bash(mine)"] and .env == {"MINE": "1"}'

# Shapes the kit cannot add to without breaking the file.
case_home $'permission = { deny = ["Bash(sudo *)"] }\n'
refused_shape "an inline table" "config.toml"
case_home $'permission.mode = "ask"\n'
refused_shape "a dotted table with no list" "config.toml"
case_home $'[permission]\ndeny = "Bash(sudo *)"\n'
refused_shape "a deny that is no list" "config.toml"
case_home $'[permission\ndeny = [\n'
refused_shape "a file that is not TOML" "config.toml"
case_home $'[env]\nBRAIN_DIR = "/elsewhere"\n'
refused_shape "another BRAIN_DIR" "BRAIN_DIR"
case_home $'env = { OTHER = "1" }\n'
refused_shape "an inline env table" "config.toml"

# The file may hold the person's keys, so it is never written in place: a temp file beside the real target, its mode, a
# rename. Stand-ins for cat and mv make the write fail, stop it halfway, and record the temp file's mode at the rename.
readonly MODE_OWNER=600 MODE_GROUP=640 MODE_LOCKED=500 MODE_FOLDER=700 MODE_CHARS=10
stubs="$tmp/stubs"; mkdir -p "$stubs"
cat >"$stubs/cat" <<'S'
#!/usr/bin/env bash
case "${1:-}" in */toml.plan)
  printf 'cut'
  [ -z "${KILL_DURING_WRITE:-}" ] || kill -TERM "$PPID"
  [ -z "${FAIL_WRITE:-}" ] || exit 1 ;;
esac
exec /bin/cat "$@"
S
cat >"$stubs/mv" <<'S'
#!/usr/bin/env bash
case "${@: -1}" in */config.toml|*/real.toml)
  ls -ld "${@: -2:1}" >>"$MODE_LOG"
  [ -z "${FAIL_RENAME:-}" ] || exit 1 ;;
esac
exec /bin/mv "$@"
S
chmod +x "$stubs/cat" "$stubs/mv"
export MODE_LOG="$tmp/modes"
mode_of() { ls -ld "$1" | cut -c "1-$MODE_CHARS"; }
inode_of() { ls -di "$1" | awk '{print $1}'; }
left_beside() { find "$1" -maxdepth 1 -name '*.agent-kit.*' | head -n 1; }
stubbed() { PATH="$stubs:$PATH" gk "$@"; }
keys=$'[mcp_servers.x]\ntoken = "keep"\n'

for mode in $MODE_OWNER $MODE_GROUP; do
  case_home "$keys"; chmod "$mode" "$config"; was_mode="$(mode_of "$config")"; was_inode="$(inode_of "$config")"; : >"$MODE_LOG"
  out="$(stubbed)"; check "replace ($mode): install" 0 $?
  [ "$(inode_of "$config")" != "$was_inode" ] || { echo "  replace ($mode): config.toml was written in place"; fails=$((fails+1)); }
  same "replace ($mode): the mode after" "$was_mode" "$(mode_of "$config")"
  same "replace ($mode): the temp file's mode at the rename" "$was_mode" "$(cut -c "1-$MODE_CHARS" "$MODE_LOG")"
  same "replace ($mode): nothing left beside it" "" "$(left_beside "$home")"
done

case_home ''; rm "$config"; : >"$MODE_LOG"
out="$(stubbed --brain "$brain")"; check "a new config.toml" 0 $?
same "a new config.toml is the owner's alone" "-rw-------" "$(mode_of "$config")"

case_home "$keys"; mkdir -p "$tmp/dotfiles"; mv "$config" "$tmp/dotfiles/real.toml"; ln -s "../dotfiles/real.toml" "$config"
out="$(gk)"; check "linked config.toml: install" 0 $?
[ -L "$config" ] && [ "$(readlink "$config")" = ../dotfiles/real.toml ] || { echo "  the link did not stay a link"; fails=$((fails+1)); }
contains "linked config.toml: the target got the rules" "$OURS" "$(cat "$tmp/dotfiles/real.toml")"
out="$(gk --uninstall)"; check "linked config.toml: uninstall" 0 $?
[ -L "$config" ] || { echo "  uninstall replaced the link"; fails=$((fails+1)); }
same "linked config.toml: the target after uninstall" "${keys%$'\n'}" "$(cat "$tmp/dotfiles/real.toml")"

for how in FAIL_WRITE FAIL_RENAME KILL_DURING_WRITE; do
  case_home "$keys"; cp "$config" "$tmp/before.toml"
  out="$(export "$how=1"; stubbed)"; rc=$?
  [ "$rc" -ne 0 ] || { echo "  $how: the install reported success"; fails=$((fails+1)); }
  cmp -s "$tmp/before.toml" "$config" || { echo "  $how: config.toml was changed or cut:"; sed 's/^/    /' "$config"; fails=$((fails+1)); }
  same "$how: no temp file left" "" "$(left_beside "$home")"
  [ "$how" = KILL_DURING_WRITE ] || contains "$how: says so" "could not replace config.toml" "$out"
done

if [ "$(id -u)" -ne 0 ]; then   # root writes into a locked folder all the same
  case_home "$keys"; mkdir -p "$tmp/locked"; mv "$config" "$tmp/locked/real.toml"; ln -s "$tmp/locked/real.toml" "$config"
  cp "$tmp/locked/real.toml" "$tmp/before.toml"; chmod "$MODE_LOCKED" "$tmp/locked"
  refused_shape "a folder that cannot be written" "is not writable"
  cmp -s "$tmp/before.toml" "$tmp/locked/real.toml" || { echo "  the file in the locked folder changed"; fails=$((fails+1)); }
  chmod "$MODE_FOLDER" "$tmp/locked"
fi
exit "$((fails > 0))"
