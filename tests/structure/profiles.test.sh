#!/usr/bin/env bash
# Every shipped profile loads, passes a tree of its shape and fails a folder of 13; unproven ones say so. The program runs
# from a copy, without the kit; its loader refuses a profile with an unknown or missing field.
# reads: kit/templates/project/structure
# shellcheck source=lib/project.sh
source "$(dirname "$0")/lib/project.sh"
readonly PROVEN=(vue astro-worker go-server go-command swift-macos js-service scripts assets)
readonly UNPROVEN=(swift-ios swift-shared android winui gtk4 python rust)

# tree PROFILE: a passing tree; sets PILE (its folder that takes more files) and SUFFIX
tree() {
  case "$1" in
    vue) put package.json '{}'; put src/main.ts; put src/modules/tasks/index.ts; put src/modules/tasks/ui/Board.vue
      PILE=src/modules/tasks/domain SUFFIX=.ts ;;
    astro-worker) put package.json '{}'; put src/pages/index.astro; put src/worker/index.ts
      PILE=src/components SUFFIX=.astro ;;
    go-server|go-command) put go.mod 'module example.com/app'; put cmd/app/main.go; put internal/tasks/app/create.go
      PILE=internal/tasks/domain SUFFIX=.go ;;
    swift-macos|swift-ios|swift-shared) put Package.swift '// swift-tools-version'; put Sources/Planner/Tasks/ui/View.swift
      PILE=Sources/Planner/Tasks/domain SUFFIX=.swift ;;
    android) put build.gradle.kts; put app/build.gradle.kts; put app/src/main/java/tasks/Screen.kt
      PILE=app/src/main/java/billing SUFFIX=.kt ;;
    winui) put Planner/Planner.csproj '<Project/>'; put Planner/App.xaml '<Application/>'
      PILE=Planner/Tasks SUFFIX=.cs ;;
    gtk4) put src/main.vala; put data/window.blp
      PILE=src/tasks SUFFIX=.vala ;;
    python) put pyproject.toml '[project]'; put tests/test_tasks.py
      PILE=billing SUFFIX=.py ;;
    rust) put Cargo.toml '[package]'; put src/main.rs
      PILE=src/billing SUFFIX=.rs ;;
    js-service) put package.json '{}'; put src/platform/log.js; put src/modules/tasks/index.js; put test/api.test.js
      PILE=src/modules/tasks/domain SUFFIX=.js ;;
    scripts) put package.json '{}'; put bin/release.py; put bin/clean.ps1
      PILE=tools SUFFIX=.sh ;;
    assets) put schema/api.proto; put styles/site.css
      PILE=queries SUFFIX=.graphql ;;
  esac
}

shipped="$(cd "$PROGRAM_DIR/profiles" 2>/dev/null && printf '%s\n' *.json | LC_ALL=C sort)"
expected="$(printf '%s.json\n' "${PROVEN[@]}" "${UNPROVEN[@]}" | LC_ALL=C sort)"
is "the shipped profiles" "$expected" "$shipped"

for profile in "${PROVEN[@]}" "${UNPROVEN[@]}"; do
  unproven=""; [[ " ${UNPROVEN[*]} " != *" $profile "* ]] || unproven=1
  new_repo "p-$profile"; flat "$profile"
  tree "$profile"
  files "$PILE" "$LIMIT" "$SUFFIX"
  checked
  clean "$profile: the passing tree"
  note="$(grep "^$NOTE_PREFIX" <<<"$all" | grep -wF -- "$profile")"
  if [ -n "$unproven" ]; then [ -n "$note" ] || fail "$profile is unproven but has no note"
  else is "$profile is proven: no note" "" "$note"; fi
  files "$PILE" "$OVER" "$SUFFIX"
  checked
  counts "$profile: 13 files fail" folder-size "$PILE" "$OVER" "$LIMIT"
  total "$profile: only the pile" 1
done

# the program is copied into projects: it runs from a copy, and reads its profiles from beside itself
new_repo copy; flat vue; put src/main.ts; stage
copy="$tmp/copy"; mkdir -p "$copy"; cp -R "$PROGRAM_DIR/." "$copy/" 2>/dev/null || fail "no program to copy"
from_copy() { out="$(bash "$copy/check-structure.sh" "$R" 2>"$tmp/stderr")"; rc=$?; err="$(<"$tmp/stderr")"; all="$out"$'\n'"$err"; }
from_copy
clean "the copied program"
# edit_profile CODE: change the copied vue profile
edit_profile() {
  cp "$PROGRAM_DIR/profiles/vue.json" "$copy/profiles/vue.json" 2>/dev/null
  node -e 'const [file, code] = process.argv.slice(1); const fs = require("fs"); const p = JSON.parse(fs.readFileSync(file, "utf8"));
    new Function("p", code)(p); fs.writeFileSync(file, JSON.stringify(p));' "$copy/profiles/vue.json" "$1" 2>/dev/null
}
edit_profile 'p.limit = true'; from_copy; broken "a profile with an unknown field" limit
for field in name status summary languages builds modules familyRoots routes fixed tests goCounts uncounted; do
  edit_profile "delete p.$field"; from_copy; broken "a profile without $field" "$field"
done

lib_files="$(cd "$PROGRAM_DIR/lib" 2>/dev/null && printf '%s\n' *.mjs | grep -c .)"
[ "${lib_files:-0}" -le "$LIMIT" ] || fail "the program's lib holds $lib_files files"
exit "$fails"
