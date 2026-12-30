# shellcheck shell=bash
# Shared helpers of the stack suites: a new project of a stacks.md row, built from the row's own generator text with stub
# tools. Where the row writes the files itself (printf), they are the real ones. Where a tool writes them (create-vue, the
# Android and winapp templates, `swift package init` of the iOS row, cargo), the stubs write a small guess of its output.
# Only `go env` of the go stub is real: the literals check asks it where the real go is.
# the constants are read by the suites that source this file
# shellcheck disable=SC2034

# the real go and its build cache, asked for before HOME moves to a temporary folder
go_root="$(go env GOROOT 2>/dev/null)" || go_root=""
[ -x "$go_root/bin/go" ] || { echo "  go is not available"; exit 1; }
go_cache="$(go env GOCACHE)"

# shellcheck source=tests/scaffold-checks/lib/adapt.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../scaffold-checks/lib/adapt.sh"
export GOCACHE="$go_cache" GOTOOLCHAIN=local GOPROXY=off
unset GOFLAGS GOWORK

# the go line of a made-up go.mod
readonly GO_DIRECTIVE='go 1.25'
readonly STACKS="$src/kit/skills/scaffold/references/stacks.md" NAME=demo-app
readonly ROW_VUE='Vue 3 (web)' ROW_GO='Go server (server)' ROW_SWIFT='SwiftUI Mac (desktop)' ROW_IOS='SwiftUI iOS (mobile)'
readonly ROW_ANDROID='Compose Android (mobile)' ROW_WINUI='WinUI 3 (desktop)' ROW_GTK='GTK 4 (desktop)'

# val ROW FIELD: the backticked value of a row's "- FIELD: " line
val() {
  awk -v h="### $1" -v k="- $2: \`" '
    $0 == h { f = 1; next }
    /^##/ && f { exit }
    f && index($0, k) == 1 { v = substr($0, length(k) + 1); sub(/`[[:space:]]*$/, "", v); print v; exit }' "$STACKS"
}

# --- the tools the generators and the rows' checks call -----------------------------------------------------------------------
stubs="$tmp/stubs"; mkdir -p "$stubs"
stub() { { echo '#!/bin/sh'; cat; } >"$stubs/$1"; chmod +x "$stubs/$1"; }
for tool in golangci-lint xcodebuild dotnet java curl pkg-config; do stub "$tool" <<<'exit 0'; done
stub go <<EOF
case "\$1" in
  env) exec "$go_root/bin/go" "\$@" ;;
  mod) [ "\$2" != init ] || printf 'module %s\n\ngo 1.25\n' "\$3" >go.mod ;;
esac
exit 0
EOF
# `swift package init --type library --name AppCore`, guessed
stub swift <<'EOF'
[ "$1 $2" = "package init" ] || exit 0
mkdir -p Sources/AppCore Tests/AppCoreTests
printf '%s\n' '// swift-tools-version: 6.0' 'import PackageDescription' '' 'let package = Package(' '    name: "AppCore",' \
  '    products: [.library(name: "AppCore", targets: ["AppCore"])],' '    targets: [' '        .target(name: "AppCore"),' \
  '        .testTarget(name: "AppCoreTests", dependencies: ["AppCore"]),' '    ]' ')' >Package.swift
printf '%s\n' '// The Swift Programming Language' >Sources/AppCore/AppCore.swift
printf '%s\n' 'import Testing' '@testable import AppCore' '' '@Test func example() async throws {' '}' \
  >Tests/AppCoreTests/AppCoreTests.swift
EOF
# `pnpm create vue`, guessed down to the files the analytics wiring edits
stub pnpm <<'EOF'
[ "$1" = create ] || exit 0
mkdir -p src/__tests__
printf '%s\n' '{"name":"demo-app","private":true,"dependencies":{"vue":"^3.5.0"}}' >package.json
printf '%s\n' "import { createApp } from 'vue'" "import App from './App.vue'" '' 'const app = createApp(App)' '' \
  "app.mount('#app')" >src/main.ts
printf '%s\n' '<script setup lang="ts"></script>' '' '<template>' '  <h1>You did it!</h1>' '</template>' >src/App.vue
printf '%s\n' "import { it } from 'vitest'" '' "it('mounts', () => {})" >src/__tests__/App.spec.ts
EOF
# `android create`, guessed
stub android <<'EOF'
main=app/src/main/java/com/example/app
unit=app/src/test/java/com/example/app
mkdir -p "$main" "$unit"
printf '%s\n' 'package com.example.app' '' 'class MainActivity {' '    val greeting = "Hello 42"' '}' >"$main/MainActivity.kt"
printf '%s\n' 'package com.example.app' '' 'class ExampleUnitTest' >"$unit/ExampleUnitTest.kt"
printf '%s\n' 'plugins { }' >build.gradle.kts
printf '%s\n' 'plugins { }' >app/build.gradle.kts
printf '%s\n' '#!/bin/sh' 'exit 0' >gradlew
EOF
# `winapp new`, guessed; `dotnet new winui-unittest` is in the same row, so its file is written here
stub winapp <<'EOF'
mkdir -p Tests
printf '%s\n' 'namespace DemoApp;' '' 'public partial class App { }' >App.xaml.cs
printf '%s\n' '<Project Sdk="Microsoft.NET.Sdk" />' >demo-app.csproj
printf '%s\n' '<Package />' >Package.appxmanifest
printf '%s\n' 'namespace DemoApp.Tests;' '' 'public class UnitTest1 { }' >Tests/UnitTest1.cs
EOF
# cargo, guessed: the row writes src/main.rs itself
stub cargo <<'EOF'
[ "$1" = init ] || exit 0
mkdir -p src
printf '%s\n' '[package]' 'name = "demo-app"' 'version = "0.1.0"' 'edition = "2024"' >Cargo.toml
EOF
export PATH="$stubs:$PATH"

# row_generator ROW: the command that runs the row's generator text, with the stubs, whatever PATH scaffold has
row_generator() {
  local text file
  text="$(val "$1" generator)"
  file="$(mktemp "$tmp/gen/row.XXXXXX")"
  printf 'PATH=%q:$PATH\n%s\n' "$stubs" "${text//<name>/$NAME}" >"$file"
  printf 'bash %s' "$file"
}

# row_answers CASE ROW PLATFORM [JQ]: the answers for a new project of ROW; sets A, P and G (its generator command)
row_answers() {
  local row="$2"
  G="$(row_generator "$row")"
  answers "$1" "$G" ".platform = \"$3\" | .needs = $(val "$row" needs) | .check = $(jq -cn --arg c "$(val "$row" check)" '$c')
    | .test_paths = $(val "$row" test_paths) | .test_file = \"$(val "$row" test_file)\"
    | .runtime_paths = $(val "$row" runtime_paths) | .profile = \"$(val "$row" profile)\""
  if [ -n "${4:-}" ]; then jq "$4" "$A" >"$A.new" && mv "$A.new" "$A"; fi
}
