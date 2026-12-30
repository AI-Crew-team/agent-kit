#!/usr/bin/env bash
# kit/bin/host/feature-link and the set-spec-link / check-spec-link commands of the Lanify and file adapters. Offline: the
# stub Lanify server of tests/lib/lanify-stub.sh, and fixture repositories.
# reads: kit
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../lib/lanify-stub.sh
source "$src/tests/lib/lanify-stub.sh"
readonly EXIT_PENDING=1
readonly EXIT_USAGE=2
readonly EXIT_NO_CHECK=3
readonly ITEM=DEM-1
readonly FILE_ITEM=1
readonly ABSENT_ITEM=42
readonly ARG_WORDS=2
readonly ITEM_MODE=640
readonly SHA=0123456789012345678901234567890123456789
readonly LONG_SHA="${SHA}012345678901234567890123"
readonly URL="https://github.com/o/r/blob/$SHA/docs/features/DEM-1-thing/spec.md"
readonly OTHER_URL="https://gitlab.example.com/g/s/r/-/blob/$LONG_SHA/docs/features/DEM-1-thing/spec.md"
OLD_URL=${URL/"$SHA"/"${SHA//0/f}"}
readonly OLD_URL
readonly USER_LINE="Spec: retain the existing export format"
readonly USER_LINK="Spec: https://example.com/spec.md"
readonly tool="$src/kit/bin/host/feature-link"
readonly adapter="$src/kit/templates/project/trackers/lanify.sh"
readonly file_adapter="$src/kit/templates/project/trackers/file.sh"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; stubpid=""
trap '[ -n "$stubpid" ] && kill "$stubpid" 2>/dev/null; rm -rf "$tmp"' EXIT
trap 'exit 1' INT TERM HUP PIPE
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_LANIFY_WRITE
lanify_stub_start
export LANIFY_TOKEN="$token" AGENT_KIT_LANIFY_URL="$url" AGENT_KIT_LANIFY_PROJECT=DEM
setmode ok

is() { [ "$2" = "$3" ] || { echo "  $1: expected [$2], got [$3]"; fails=$((fails+1)); }; }
mkrepo() {   # mkrepo DIR TRACKER-JSON ADAPTER
  git init -q -b main "$1"
  git -C "$1" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m first
  printf '{"tracker":%s}\n' "$2" >"$1/agent-kit.json"
  mkdir -p "$1/scripts"
  [ -z "$3" ] || cp "$3" "$1/scripts/tracker.sh"
}
link() {   # link DIR ARGS...: sets out, rc, bmut
  local dir="$1"; shift
  bmut="$(nmut)"
  out="$(cd "$dir" && bash "$tool" "$@" 2>&1)"; rc=$?
}
sent() { is "$1: mutations sent" "$2" "$(($(nmut) - bmut))"; }
# seed TEXT / desc: put and read the description of DEM-1 byte for byte, as JSON strings
seed() { printf '%b' "$1" >"$state/seed"; }
card() { AGENT_KIT_LANIFY_WRITE=0 bash "$adapter" show "$ITEM" >/dev/null 2>&1; curl -s -H "Authorization: Bearer $token" --data-binary \
  '{"query":"query TaskByIdentifier","variables":{"projectId":"project-1","identifier":"DEM-1"}}' "$url/graphql" | jq '.data.taskByIdentifier.task.description'; }
want() { printf '%b' "$1" | jq -Rs .; }

lan="$tmp/lanify"
mkrepo "$lan" '{"name":"Lanify","writes":"auto","project":"DEM"}' ""
# the kit's own adapter stands for the project's scripts/tracker.sh, which only forwards to it
printf '#!/usr/bin/env bash\nexec bash %q "$@"\n' "$adapter" >"$lan/scripts/tracker.sh"

# --- replace, append, idempotent --------------------------------------------------------------------------------------
seed "Intro\n\nSpec: $OLD_URL\n- [ ] accept [a](https://example.com)\n\n\n"
link "$lan" "$ITEM" "$URL"; check "replace" 0 "$rc"; sent "replace" 1
is "only the spec line changes" "$(want "Intro\n\nSpec: $URL\n- [ ] accept [a](https://example.com)\n\n\n")" "$(card)"
is "only the description is sent" '["description"]' "$(lastmut | jq -c '.body.variables.input | keys')"
link "$lan" "$ITEM" "$URL"; check "rerun" 0 "$rc"; sent "rerun" 0
bmut="$(nmut)"; AGENT_KIT_LANIFY_WRITE=1 bash "$adapter" set-spec-link "$ITEM" "$URL"; check "adapter rerun" 0 $?; sent "adapter rerun" 0

append() {   # append LABEL BEFORE AFTER
  seed "$2"
  link "$lan" "$ITEM" "$URL"; check "$1" 0 "$rc"
  is "$1" "$(want "$3")" "$(card)"
}
append "append, no newline" 'Text' "Text\n\nSpec: $URL"
append "append, one newline" 'Text\n' "Text\n\nSpec: $URL\n"
append "append, blank line already" 'Text\n\n' "Text\n\nSpec: $URL\n"
append "append, empty" '' "Spec: $URL"
append "append, CRLF" 'One\r\nTwo\r\n' "One\r\nTwo\r\n\r\nSpec: $URL\r\n"
append "replace keeps CRLF" "One\r\nSpec: $OLD_URL\r\nTwo\r\n\r\n" "One\r\nSpec: $URL\r\nTwo\r\n\r\n"
append "fenced line is not the kit's" '```\nSpec: example\n```\n' "\`\`\`\nSpec: example\n\`\`\`\n\nSpec: $URL\n"
append "fenced line stays beside the kit's" "~~~~\nSpec: example\n~~~\n~~~~\nSpec: $OLD_URL\n" "~~~~\nSpec: example\n~~~\n~~~~\nSpec: $URL\n"
append "a person's own Spec: line stays" "$USER_LINE\n" "$USER_LINE\n\nSpec: $URL\n"
append "a person's own link stays" "$USER_LINK\n" "$USER_LINK\n\nSpec: $URL\n"
append "text after the kit's link is a person's" "Spec: $OLD_URL and more\n" "Spec: $OLD_URL and more\n\nSpec: $URL\n"
append "a person's line beside the kit's" "$USER_LINE\nSpec: $OLD_URL\n" "$USER_LINE\nSpec: $URL\n"
link "$lan" "$ITEM" "$URL" --check; check "check beside a person's line" 0 "$rc"

# --- refusals that change nothing -------------------------------------------------------------------------------------
refused() {   # refused LABEL DESCRIPTION
  seed "$2"
  link "$lan" "$ITEM" "$URL"; check "$1" "$EXIT_PENDING" "$rc"; sent "$1" 0
  is "$1: unchanged" "$(want "$2")" "$(card)"
}
refused "two spec lines" "Spec: $OLD_URL\nSpec: $OTHER_URL\n"
refused "unclosed fence" 'Text\n```\ncode\n'

# --- a write that does not go through ---------------------------------------------------------------------------------
for m in race forbidden stale drop mangle http502 gqlerror; do
  seed 'Spec: old\n'; setmode "$m"
  link "$lan" "$ITEM" "$URL"; check "$m" "$EXIT_PENDING" "$rc"; sent "$m: one try, no retry" 1
  contains "$m says pending" "ublication is pending" "$out"
  contains "$m prints the URL" "$URL" "$out"
  [ "$m" != race ] || { is "race: the person's edit stays" "$(want "$STUB_HUMAN_EDIT")" "$(card)"; contains "race names the code" STALE_REVISION "$out"; }
  setmode ok
done

# --- --check never writes ---------------------------------------------------------------------------------------------
seed 'Spec: old\n'
link "$lan" "$ITEM" "$URL" --check; check "check, different" "$EXIT_PENDING" "$rc"; sent "check, different" 0
seed "Spec: $URL\n"
link "$lan" "$ITEM" "$URL" --check; check "check, same" 0 "$rc"; sent "check, same" 0
link "$lan" "$ITEM" "$OTHER_URL" --check; check "check, other GitLab URL" "$EXIT_PENDING" "$rc"; sent "check, other" 0
link "$lan" "$ITEM" "$OTHER_URL"; check "GitLab URL with a long sha" 0 "$rc"

# --- write modes ------------------------------------------------------------------------------------------------------
mode() { printf '{"tracker":{"name":"Lanify","writes":"%s","project":"DEM"}}\n' "$1" >"$lan/agent-kit.json"; }
for m in never ask; do
  mode "$m"; seed 'Spec: old\n'
  link "$lan" "$ITEM" "$URL"; check "$m" "$EXIT_PENDING" "$rc"; sent "$m" 0
  contains "$m: the owner's line" "Tracker: put \`Spec: $URL\`" "$out"
  seed "Spec: $URL\n"
  link "$lan" "$ITEM" "$URL"; check "$m, already linked" 0 "$rc"; sent "$m, already linked" 0
done
mode never; seed 'Spec: old\n'
link "$lan" "$ITEM" "$URL" --approved; check "never ignores --approved" "$EXIT_PENDING" "$rc"; sent "never, approved" 0
mode ask; seed 'Spec: old\n'
link "$lan" "$ITEM" "$URL" --approved; check "ask, approved" 0 "$rc"; sent "ask, approved" 1
mode sometimes
link "$lan" "$ITEM" "$URL"; check "unknown mode" "$EXIT_USAGE" "$rc"; sent "unknown mode" 0
mode auto

# --- configured commands, other trackers ------------------------------------------------------------------------------
own="$tmp/own"
mkrepo "$own" '{"name":"Jira","writes":"auto","link_spec":"sh put.sh","check_spec_link":"sh has.sh"}' ""
printf 'printf "%%s|%%s|%%s" "$#" "$1" "$2" >card\n' >"$own/put.sh"
printf '[ "$(cat card 2>/dev/null)" = "%s|$1|$2" ]\n' "$ARG_WORDS" >"$own/has.sh"
link "$own" "$ITEM" "$URL"; check "configured commands" 0 "$rc"
is "ID and URL are two words" "$ARG_WORDS|$ITEM|$URL" "$(cat "$own/card")"
printf 'exit 0\n' >"$own/put.sh"; rm "$own/card"
link "$own" "$ITEM" "$URL"; check "a write the check does not see" "$EXIT_PENDING" "$rc"
contains "unconfirmed prints the URL" "$URL" "$out"
other="$tmp/other"
mkrepo "$other" '{"name":"GitHub issues","writes":"auto"}' "$file_adapter"
link "$other" "$ITEM" "$URL"; check "another tracker" "$EXIT_PENDING" "$rc"
contains "another tracker: by hand" "Tracker: put \`Spec: $URL\`" "$out"
link "$other" "$ITEM" "$URL" --check; check "another tracker: nothing can check it" "$EXIT_NO_CHECK" "$rc"

# --- unsafe input -----------------------------------------------------------------------------------------------------
base="https://github.com/o/r/blob/$SHA/docs/features"
for bad in "http://github.com/o/r/blob/$SHA/docs/features/a.md" "https://github.com/o/r/blob/main/docs/features/a.md" \
  "https://github.com/o/r/blob/${SHA:1}/docs/features/a.md" "https://github.com/o/r/blob/$SHA/docs/other/a.md" \
  "https://u:p@github.com/o/r/blob/$SHA/docs/features/a.md" "$base/a.md?x=1" "$base/a.md#x" "$base/a b.md" $'https://github.com/o/r/blob/'"$SHA"$'/docs/features/a\n.md' \
  "$base/../private/a.md" "$base/private/a.md" "$base/%2e%2e/a.md" "$base/a\\b.md"; do
  link "$lan" "$ITEM" "$bad"; check "unsafe URL $bad" "$EXIT_USAGE" "$rc"; sent "unsafe URL" 0
done
for bad in ../x .hidden 'a b' 'a;b' ''; do
  link "$lan" "$bad" "$URL"; check "unsafe ID '$bad'" "$EXIT_USAGE" "$rc"
done

# --- the file tracker -------------------------------------------------------------------------------------------------
fil="$tmp/file"
mkrepo "$fil" '{"name":"the file tracker","writes":"auto"}' "$file_adapter"
printf 'Title\nSize: M\n\nBody.\n\n' | (cd "$fil" && bash scripts/tracker.sh new >/dev/null)
item="$fil/private/tracker/items/$FILE_ITEM.md"
printf 'Spec: title\nSize: M\n\nBody\r\n\r\n```\r\nSpec: example\r\n```\r\n' >"$item"
chmod "$ITEM_MODE" "$item"
cp "$item" "$tmp/expected"; printf '\r\nSpec: %s\r\n' "$URL" >>"$tmp/expected"
link "$fil" "$FILE_ITEM" "$URL" --check; check "file: not linked yet" "$EXIT_PENDING" "$rc"
link "$fil" "$FILE_ITEM" "$URL"; check "file: link" 0 "$rc"
cmp -s "$tmp/expected" "$item" || { echo "  file: the item differs beyond the appended line"; fails=$((fails+1)); }
[ -n "$(find "$item" -perm "$ITEM_MODE")" ] || { echo "  file: the mode changed"; fails=$((fails+1)); }
link "$fil" "$FILE_ITEM" "$OTHER_URL"; check "file: replace" 0 "$rc"
is "file: one kit line after a replace" 1 "$(grep -c "^Spec: https" "$item")"
is "file: no temporary file left" 1 "$(find "${item%/*}" -type f | wc -l | tr -d ' ')"
printf 'T\n\n%s\n%s\n' "$USER_LINE" "$USER_LINK" >"$item"; cp "$item" "$tmp/expected"; printf '\nSpec: %s\n' "$URL" >>"$tmp/expected"
link "$fil" "$FILE_ITEM" "$URL"; check "file: beside a person's lines" 0 "$rc"
cmp -s "$tmp/expected" "$item" || { echo "  file: a person's Spec: line changed"; fails=$((fails+1)); }
link "$fil" "$FILE_ITEM" "$URL" --check; check "file: check beside a person's lines" 0 "$rc"
printf 'T\n\nSpec: %s\nSpec: %s\n' "$OLD_URL" "$OTHER_URL" >"$item"; cp "$item" "$tmp/expected"
link "$fil" "$FILE_ITEM" "$URL"; check "file: ambiguous" "$EXIT_PENDING" "$rc"
cmp -s "$tmp/expected" "$item" || { echo "  file: an ambiguous item changed"; fails=$((fails+1)); }
for flag in --check ""; do
  want_rc="$EXIT_PENDING"; [ -z "$flag" ] || want_rc="$EXIT_NO_CHECK"
  link "$fil" "$ABSENT_ITEM" "$URL" $flag; check "file: no record $flag" "$want_rc" "$rc"
  contains "file: only the coordinator $flag" "coordinator's clone" "$out"
done
[ ! -e "$fil/private/tracker/items/$ABSENT_ITEM.md" ] || { echo "  file: a record was made"; fails=$((fails+1)); }

exit $((fails > 0))
