#!/usr/bin/env bash
# code-checks.mjs literals names each language of the project that it cannot read, also when it passes, and the lint
# README says what is covered.
# reads: kit/templates/project/lint
# shellcheck source=../code-checks/lib/code-checks.sh
source "$(dirname "$0")/../code-checks/lib/code-checks.sh"
readonly TWO=2 THREE=3

# note LABEL LANGUAGE COUNT
note() { grep -qE "^$NOTE_PREFIX not covered: ${2//+/\\+} \($3 files?\)" <<<"$out" || fail "$1: no note for $2 with $3 in: $(shown)"; }
no_note() { ! grep -qF 'not covered' <<<"$out" || fail "$1: unexpected note: $(grep -F 'not covered' <<<"$out")"; }
# touch_files PATH...: empty files
touch_files() { local path; for path; do mkdir -p "$(dirname "$R/$path")"; : >"$R/$path"; done; }

# one language at a time: NAME|FILE|FILE
while IFS='|' read -r name first second; do
  new_repo one
  touch_files "$first" "$second"
  stage
  run; clean "$name alone"
  note "$name alone" "$name" "$TWO"
done <<'CASES'
Kotlin|A.kt|b/build.gradle.kts
Java|A.java|b/B.java
Rust|src/main.rs|src/lib.rs
Ruby|a.rb|lib/b.rb
PHP|a.php|b/c.php
C|a.c|b/c.c
C++|a.cpp|b/c.cc
Objective-C|a.m|b/c.mm
C#|A.cs|b/B.cs
Dart|lib/a.dart|lib/b.dart
Svelte|A.svelte|b/B.svelte
Astro|a.astro|b/b.astro
Elixir|a.ex|test/b.exs
Scala|A.scala|b/B.scala
Lua|a.lua|b/b.lua
Zsh|a.zsh|b/b.zsh
Bash|a.bash|b/b.bash
Fish|a.fish|b/b.fish
Gradle|build.gradle|app/build.gradle
Metal|a.metal|b/b.metal
Clojure|a.clj|b/b.cljs
Solidity|a.sol|b/B.sol
SQL|a.sql|db/b.sql
CASES

new_repo mixed
touch_files a.rs b.rs c.rs d.kt e.kt vendor/x.rs vendor/modules.txt node_modules/p/x.rs ignored/x.rs gen/x.rs
printf 'ignored/\n' >"$R/.gitignore"
touch_files README.md data.json ci.yml page.html style.css image.png
source_file ok.py <<'PY'
LIMIT = 30
PY
settings '{"code_checks":{"literals":{"exclude":["gen/**"]}}}'
stage
run; clean "two uncovered languages beside clean code"
note "dependencies, ignored and excluded files are not counted" Rust "$THREE"
note "a second language" Kotlin "$TWO"
[ "$(grep -c 'not covered' <<<"$out")" = "$TWO" ] || fail "only code is named, one note a language: $(grep 'not covered' <<<"$out")"
run --list; note "--list" Rust "$THREE"
run --update-baseline; note "--update-baseline" Rust "$THREE"
source_file ok.py <<'PY'
send(30)
PY
run; exits "findings and uncovered code" "$EXIT_FINDINGS"
note "with findings" Rust "$THREE"

new_repo shebang
source_file bin/tool <<'RUBY'
#!/usr/bin/env ruby
RUBY
source_file bin/other <<'RUBY'
#!/usr/bin/ruby
RUBY
stage
run; note "a Ruby script without an extension" Ruby "$TWO"

for shell in Zsh:zsh Fish:fish; do
  new_repo shell-shebang
  for file in bin/tool bin/other; do source_file "$file" <<<"#!/usr/bin/env ${shell#*:}"; done
  stage
  run; note "a ${shell%:*} script without an extension" "${shell%:*}" "$TWO"
done

new_repo covered
source_file a.go <<'GO'
package a
GO
source_file a.swift <<'SWIFT'
let a = 30
SWIFT
source_file a.py <<'PY'
LIMIT = 30
PY
source_file a.sh <<'SH'
readonly LIMIT=30
SH
touch_files README.md x.json
stage
go_root="$(PATH="$HOST_PATH" go env GOROOT 2>/dev/null)" && ln -sf "$go_root/bin/go" "$tmp/bin/go"
run; clean "only covered languages"
no_note "Go and Swift are covered"

# the template check has nothing to say about other languages
new_repo template
touch_files a.rs b.rs
stage
run_check vue-template; no_note "vue-template"

readme="$src/kit/templates/project/lint/README.md"
for text in Swift '\bGo\b' 'not covered' 'static let' 't\.Run' 'String\(localized:' NSLocalizedString 'regexp\.MustCompile' 'errors\.New' \
    '@Test' 'DO NOT EDIT'; do
  grep -qE -- "$text" "$readme" || fail "the lint README does not say: $text"
done
! grep -qF 'Go and every other language' "$readme" || fail "the lint README still says Go is not covered"
exit $((fails > 0))
