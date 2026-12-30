#!/usr/bin/env bash
# The sample trees the kit writes pass the folder structure check with no baseline: the Vue, Go and SwiftUI Mac rows of
# references/stacks.md, built from their generator text, and the analytics web files. The tools a generator calls are stubs,
# so only the files the kit itself writes are there. Each stacks.md row also names a shipped structure profile.
# reads: kit/skills/scaffold/references/stacks.md kit/templates/project/structure kit/templates/analytics
# shellcheck source=lib/scaffold.sh
source "$(dirname "$0")/lib/scaffold.sh"
readonly STACKS="$src/kit/skills/scaffold/references/stacks.md" SAMPLE_NAME=demo-app
readonly ROW_VUE='Vue 3 (web)' ROW_GO='Go server (server)' ROW_SWIFT='SwiftUI Mac (desktop)' ROW_IOS='SwiftUI iOS (mobile)'
readonly ROW_ANDROID='Compose Android (mobile)' ROW_WINUI='WinUI 3 (desktop)' ROW_GTK='GTK 4 (desktop)'
readonly -a ROW_PROFILES=("$ROW_VUE|vue" "$ROW_GO|go-server" "$ROW_SWIFT|swift-macos" "$ROW_IOS|swift-ios"
  "$ROW_ANDROID|android" "$ROW_WINUI|winui" "$ROW_GTK|gtk4")

# val ROW FIELD: the backticked value of a row's "- FIELD: " line
val() {
  awk -v h="### $1" -v k="- $2: \`" '
    $0 == h { f = 1; next }
    /^##/ && f { exit }
    f && index($0, k) == 1 { v = substr($0, length(k) + 1); sub(/`[[:space:]]*$/, "", v); print v; exit }' "$STACKS"
}

for entry in "${ROW_PROFILES[@]}"; do
  row="${entry%|*}" want="${entry##*|}"
  is "stacks.md '$row': its profile line" "$want" "$(val "$row" profile)"
  yes_ "the profile $want is shipped" test -f "$TPL/structure/profiles/$want.json"
done

# the tools the generators call: each does nothing, except where the next command of a generator needs a file from it
mkdir -p "$tmp/stubs"
stub() { { echo '#!/bin/sh'; cat; } >"$tmp/stubs/$1"; chmod +x "$tmp/stubs/$1"; }
for tool in pnpm golangci-lint cargo; do stub "$tool" <<<'exit 0'; done
stub go <<<'if [ "$1 $2" = "mod init" ]; then printf "module %s\n" "$3" >go.mod; fi'
stub swift <<<'mkdir -p Sources/AppCore Tests/AppCoreTests; : >Package.swift'

# sample CASE ROW: the row's generator run in an empty folder P, with the row's profile set
sample() {
  local gen; gen="$(val "$2" generator)"; gen="${gen//<name>/$SAMPLE_NAME}"
  P="$tmp/ws/$1/$SAMPLE_NAME"; mkdir -p "$P"
  (cd "$P" && PATH="$tmp/stubs:$PATH" bash -c "$gen") >"$tmp/gen/$1.log" 2>&1 || fail "$1: the generator failed: $(head -c "$SHOWN_BYTES" "$tmp/gen/$1.log")"
}
# clean LABEL PROFILE: the tree passes the structure check, with no baseline
clean() {
  jq -n --arg p "$2" '{layout: {profile: $p}}' >"$P/agent-kit.json"
  git -C "$P" init -q; git -C "$P" add -A; git -C "$P" commit -q -m sample
  out="$(cd "$P" && node "$TPL/structure/check-structure.mjs" . 2>&1)"; rc=$?
  exits "$1: the sample tree passes the structure check" "$EXIT_DONE"
  no_ "$1: no baseline" test -e "$P/$STRUCTURE_BASELINE"
}

sample vue "$ROW_VUE"
yes_ "vue: the sample test is in domain/__tests__/" test -f "$P/src/modules/tasks/domain/__tests__/task.spec.ts"
matches "vue: the sample test imports the file above it" 'from "\.\./task"' "$(cat "$P/src/modules/tasks/domain/__tests__/task.spec.ts" 2>&1)"
no_ "vue: no sample test beside the source" test -e "$P/src/modules/tasks/domain/task.spec.ts"
cp -R "$src/kit/templates/analytics/web/." "$P/"
clean vue vue

sample go "$ROW_GO"
clean go go-server

sample swift "$ROW_SWIFT"
clean swift swift-macos
exit "$fails"
