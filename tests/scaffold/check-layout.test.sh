#!/usr/bin/env bash
# kit/templates/project/check-layout.sh and `scaffold/scripts/audit.sh layout DIR`.
# check-layout.sh [DIR] (default the git toplevel) exits 1 with one line per problem, in a project whose agent-kit.json has `parts`:
#   (a) a top-level folder outside server web site clients contracts services packages docs scripts private node_modules and dot-folders;
#   (b) a clients/ subfolder that is no plain lowercase name (letters, digits, hyphens), or a vague one: apple mobile desktop native.
#       The line says which names to use, and for apple the git mv and the files to change;
#   (c) a module named differently between parts (equal after lowercasing, removing - and _, and one trailing s, but not equal);
#       module sets: server/internal/*, web/src/modules/*, site/src/modules/*, services/*/internal/*. The line names both folders.
# A flat project (no `parts` key) is not checked for (a). Exit 0 and no output when clean.
# audit.sh layout DIR is shallow (two folder levels and manifests, never a source file) and prints `layout<TAB>ok`, or one
# `layout<TAB>outside<TAB><folder>` per folder outside the names, and `layout<TAB>shape<TAB>yes|no` when a server folder exists.
source "$(dirname "$0")/../lib/lib.sh"
readonly CL="$src/kit/templates/project/check-layout.sh"
readonly AUDIT="$src/kit/skills/scaffold/scripts/audit.sh"
readonly TAB=$'\t'
readonly TWO=2 MODE_READABLE=644
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
printf '[user]\n\tname = T\n\temail = t@example.com\n[commit]\n\tgpgsign = false\n[init]\n\tdefaultBranch = main\n' >"$tmp/gitconfig"
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
[ -f "$CL" ] || { echo "  $CL does not exist"; fails=$((fails+1)); }

# mk CASE DIR...: a git project with agent-kit.json that has parts; each DIR is made (with a .gitkeep)
mk() {
  R="$tmp/$1"; shift; mkdir -p "$R"; local d
  for d in "$@"; do mkdir -p "$R/$d"; : >"$R/$d/.gitkeep"; done
  echo '{"parts":{"server":{"path":"server"}}}' >"$R/agent-kit.json"
  git -C "$R" init -q -b main; git -C "$R" add -A; git -C "$R" commit -q -m one
}
run() { out="$(bash "$CL" "$R" 2>&1)"; rc=$?; lines="$(grep -c . <<<"$out")"; }
GOOD="server/internal/tasks web/src/modules/tasks contracts docs scripts private node_modules .github .claude"

mk clean $GOOD site/src/modules/tasks clients/macos clients/iphone clients/ipad clients/android clients/windows clients/linux clients/ios clients/web clients/apple-tv clients/tizen9 services/billing/internal/invoices packages/apple
run
is "clean project: exit" 0 "$rc"
is "clean project: no output" "" "$out"

# (a) top-level folders
mk a1 $GOOD backend
run; is "(a) outside folder: exit" 1 "$rc"; contains "(a) names backend" backend "$out"; is "(a) one line" 1 "$lines"
mk a2 $GOOD backend misc
run; is "(a) two folders: exit" 1 "$rc"; is "(a) two lines" "$TWO" "$lines"
contains "(a) names backend" backend "$out"; contains "(a) names misc" misc "$out"
mk a3 $GOOD
echo '{"parts":{"server":{"path":"server"}}}' >"$R/agent-kit.json"
mkdir -p "$R/src"; run; is "(a) src/ in a parts project: exit" 1 "$rc"
# a flat project is not checked for (a)
mk flat src test backend
echo '{"check":"true"}' >"$R/agent-kit.json"
run; is "flat project: exit" 0 "$rc"; is "flat project: no output" "" "$out"

# (b) clients subfolders
vague_no=0   # numbers the projects: on a disk that ignores letter case b-apple and b-Apple are one folder
vague() {   # vague NAME WANTED...: clients/NAME is refused in one line that names the folder and each wanted name
  local n="$1" w; shift
  vague_no=$((vague_no+1)); mk "b-$vague_no" $GOOD "clients/$n" clients/linux
  run
  is "(b) clients/$n: exit" 1 "$rc"; is "(b) clients/$n: one line" 1 "$lines"
  for w in "clients/$n" "$@"; do contains "(b) clients/$n: names $w" "$w" "$out"; done
}
vague apple macos iphone ipad 'git mv clients/apple clients/macos' agent-kit.json 'CI files' 'native project' 'other files that name it'
vague mobile iphone ipad android
vague desktop macos windows linux
vague native macos iphone ipad android windows linux
vague Apple macos 'git mv clients/Apple clients/macos'
for n in macOS my_app 'smart tv' -tv tv- a--b; do
  mk "b-odd" $GOOD "clients/$n"
  run; is "(b) clients/$n: exit" 1 "$rc"; contains "(b) names clients/$n" "clients/$n" "$out"; contains "(b) clients/$n: says what a name holds" "lowercase letters, digits and hyphens" "$out"; is "(b) clients/$n: one line" 1 "$lines"
  rm -rf "$R"
done

# (c) module names
check_pair() {   # check_pair LABEL FOLDER_A FOLDER_B: the two module folders are named differently, so the check fails and names both
  local l="$1" a="$2" b="$3"
  mk "c-${l// /-}" server/internal/other contracts "$a" "$b"
  run
  is "(c) $l: exit" 1 "$rc"; contains "(c) $l: names $a" "$a" "$out"; contains "(c) $l: names $b" "$b" "$out"; is "(c) $l: one line" 1 "$lines"
}
check_pair "task and tasks" server/internal/tasks web/src/modules/task
check_pair "user_profile and user-profile" server/internal/user_profile web/src/modules/user-profile
check_pair "case" server/internal/UserProfile web/src/modules/userprofile
check_pair "a service module and the server" server/internal/invoices services/billing/internal/invoice
check_pair "server and site" server/internal/posts site/src/modules/post
mk same server/internal/tasks web/src/modules/tasks site/src/modules/tasks services/a/internal/tasks
run; is "(c) same names in every part: exit" 0 "$rc"; is "(c) same names: no output" "" "$out"
mk onlyone server/internal/billing web/src/modules/tasks
run; is "(c) a module in one part only: exit" 0 "$rc"; is "(c) one part only: no output" "" "$out"
mk dash server/internal/user-profile web/src/modules/user-profile
run; is "(c) the same name with a dash: exit" 0 "$rc"

# default DIR is the git toplevel
mk top $GOOD backend
out="$(cd "$R/server" && bash "$CL" 2>&1)"; rc=$?
is "default DIR: exit from a subfolder" 1 "$rc"; contains "default DIR: names backend" backend "$out"

# --- audit.sh layout ----------------------------------------------------------------------------------------------------------
aud() { aout="$(bash "$AUDIT" layout "$R" 2>&1)"; arc=$?; }
mk au1 $GOOD site/src/modules/tasks clients/macos packages/apple
mkdir -p "$R/server/internal/tasks/domain" "$R/server/internal/tasks/app" "$R/server/internal/tasks/adapters"
aud
is "audit layout, clean: exit" 0 "$arc"
contains "audit layout, clean: ok line" "layout${TAB}ok" "$aout"
contains "audit layout, shape yes" "layout${TAB}shape${TAB}yes" "$aout"
lacks "audit layout, clean: no outside line" "layout${TAB}outside" "$aout"
mk au2 $GOOD backend misc
mkdir -p "$R/server/internal/tasks/domain" "$R/server/internal/tasks/app"
aud
is "audit layout, outside folders: exit" 0 "$arc"
contains "audit layout: outside backend" "layout${TAB}outside${TAB}backend" "$aout"
contains "audit layout: outside misc" "layout${TAB}outside${TAB}misc" "$aout"
lacks "audit layout: no ok line with outside folders" "layout${TAB}ok" "$aout"
contains "audit layout: shape no when adapters is missing" "layout${TAB}shape${TAB}no" "$aout"
mk au3 src test
echo '{"name":"flat"}' >"$R/package.json"
aud
contains "audit layout, flat single part: ok" "layout${TAB}ok" "$aout"
lacks "audit layout, flat: no shape line" "layout${TAB}shape" "$aout"
mk au4 $GOOD
aud
lacks "audit layout, server with no module: no yes" "layout${TAB}shape${TAB}yes" "$aout"
# it opens no source file: unreadable sources change nothing
mk au5 $GOOD
mkdir -p "$R/server/internal/tasks/domain" "$R/server/internal/tasks/app" "$R/server/internal/tasks/adapters" "$R/web/src/modules/tasks/ui"
printf 'package domain\n' >"$R/server/internal/tasks/domain/task.go"; echo 'export {}' >"$R/web/src/main.ts"; echo '{}' >"$R/web/src/modules/tasks/ui/a.vue"
aud; before="$aout"; brc=$arc
chmod 000 "$R/server/internal/tasks/domain/task.go" "$R/web/src/main.ts" "$R/web/src/modules/tasks/ui/a.vue"
aud
is "audit layout, unreadable sources: exit" "$brc" "$arc"
is "audit layout, unreadable sources: same output" "$before" "$aout"
contains "audit layout, unreadable sources: still prints a layout line" "layout${TAB}" "$aout"
chmod "$MODE_READABLE" "$R/server/internal/tasks/domain/task.go" "$R/web/src/main.ts" "$R/web/src/modules/tasks/ui/a.vue"
exit "$fails"
