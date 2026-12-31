#!/usr/bin/env bash
# The answers field `profile` in new mode: a shipped structure profile, derived when exactly one fits the project's files,
# asked for when none or several fit, and left out while a project has no source.
# reads: kit/skills/scaffold kit/templates/project/structure
# shellcheck source=lib/scaffold.sh
source "$(dirname "$0")/lib/scaffold.sh"

# tree CASE LINE...: a generator that makes the files named by the lines "path|content"
tree() {
  local name="$1" line; shift
  { for line in "$@"; do
      printf 'mkdir -p "$(dirname %q)"\nprintf "%%s\\n" %q >%q\n' "${line%%|*}" "${line#*|}" "${line%%|*}"
    done
  } | generator "$name"
}

sc --help
matches "--help documents the profile field" '^ +profile +' "$out"

PACKAGE='package.json|{"name":"demo-app","private":true}'
plain="$(tree plain "$PACKAGE" 'src/app.js|export {};')"

# valid: it wins over what the files would suggest
answers valid "$plain" '.profile = "scripts"'
built "a given profile"
is "a given profile is written" scripts "$(key .layout.profile)"

answers invalid "$plain" '.profile = "angular"'
sc --answers "$A" --yes --stage generate
exits "an unknown profile" "$EXIT_REFUSED"
for word in angular profile vue go-server swift-macos scripts assets; do matches "an unknown profile: names $word" "$word" "$out"; done
no_ "an unknown profile: nothing is created" test -e "$P"
answers not-text "$plain" '.profile = ["vue"]'
sc --answers "$A" --yes --stage generate
exits "a profile that is no text" "$EXIT_REFUSED"
matches "a profile that is no text: names the field" 'profile' "$out"

# derived: exactly one profile fits
derived() {   # derived CASE PROFILE LINE...
  local name="$1" want="$2"; shift; shift
  answers "$name" "$(tree "$name" "$@")"
  built "derived $want"
  is "derived $want: written" "$want" "$(key .layout.profile)"
  matches "derived $want: printed" "(^|[^a-z-])$want([^a-z-]|$)" "$out"
}
derived rust rust 'Cargo.toml|[package]' 'src/main.rs|fn main() {}'
derived astro astro-worker 'package.json|{"dependencies":{"astro":"^5.0.0"}}' 'src/pages/index.astro|<h1></h1>'
derived shellonly scripts 'src/app.sh|echo hello'
# a framework's own files name its profile, also when package.json does not name the framework
derived vue-files vue "$PACKAGE" 'src/App.vue|<template></template>'
derived astro-files astro-worker "$PACKAGE" 'src/pages/index.astro|<h1></h1>'

# none or several fit: stop before a kit file is written, name the candidates, and go on once the profile is given
refused() {   # refused CASE "CANDIDATE..." LINE...
  local name="$1" candidates="$2" word; shift; shift
  answers "$name" "$(tree "$name" "$@")"
  scaffold
  exits "$name" "$EXIT_REFUSED"
  matches "$name: asks for the profile" 'profile' "$out"
  for word in $candidates; do matches "$name: names $word" "$word" "$out"; done
  for word in agent-kit.json AGENTS.md scripts/structure; do no_ "$name: $word is not written" test -e "$P/$word"; done
}
refused two-for-go 'go-server go-command' 'go.mod|module demo-app' 'main.go|package main'
refused three-for-swift 'swift-macos swift-ios swift-shared' 'Package.swift|// a Swift package' 'Sources/App/App.swift|struct App {}'
refused two-for-javascript 'js-service scripts' "$PACKAGE" 'src/app.js|export {};'
jq '.profile = "js-service"' "$A" >"$A.new" && mv "$A.new" "$A"
sc --answers "$A" --generator-files "$A.files" --yes
exits "the refused project goes on with the profile" "$EXIT_DONE"
is "the refused project goes on: written" js-service "$(key .layout.profile)"
# no profile takes the language
refused none-fits '' 'src/App.svelte|<h1></h1>'
matches "none fits: the message names the source that is not covered" 'scripts lacks svelte' "$out"

# no source of its own yet: no profile, and the check still passes with the kit's scripts in place
answers nothing "$(tree nothing 'NOTES.md|nothing built yet')"
built "a project with no source"
is "a project with no source gets no profile" false "$(key '(.layout // {}) | has("profile")')"
same_folder "a project with no source" structure "$P/scripts/structure"
check_passes "a project with no source"
exit "$fails"
