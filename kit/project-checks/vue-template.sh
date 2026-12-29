#!/usr/bin/env bash
# changelog: By hand: run the new code checks in a project
# Applies to a project with a .vue file. Not to a Vue 2 project, nor to one whose templates are all in another language
# than HTML (pug): the check cannot read them. The kit's own repo does not apply.
set -uo pipefail
source "$(dirname "$0")/lib/code-check-wired.sh"
readonly APPLIES='\.vue$'
readonly PACKAGE_FILES='^([^/]+/){0,2}package\.json$'
# the major version of each declared `vue`
readonly VUE_MAJORS='.dependencies.vue, .devDependencies.vue | strings | capture("^[^0-9]*(?<major>[0-9]+)").major'
readonly UNSUPPORTED_VUE=2
readonly TEMPLATE_TAG='^<template([[:space:]/>]|$)'
readonly OTHER_LANGUAGE='[[:space:]]lang='
readonly HTML_LANGUAGE="[[:space:]]lang=[\"']?html"

# each_file PATTERN DIR COMMAND...: run COMMAND on each project file that matches
each_file() {
  local pattern="$1" dir="$2" file
  shift; shift
  project_files "$dir" | grep -E "$pattern" | while IFS= read -r file; do "$@" "$dir/$file" 2>/dev/null; done
}

majors="$(each_file "$PACKAGE_FILES" "$1" jq -r "$VUE_MAJORS" | sort -u)"
[ "$majors" != "$UNSUPPORTED_VUE" ] || exit "$EXIT_NOT_APPLICABLE"
tags="$(each_file "$APPLIES" "$1" grep -E "$TEMPLATE_TAG")"
if [ -n "$tags" ] && ! grep -qvE "$OTHER_LANGUAGE" <<<"$tags" && ! grep -qE "$HTML_LANGUAGE" <<<"$tags"; then
  exit "$EXIT_NOT_APPLICABLE"
fi
report "$1" vue-template "$APPLIES" "logic and text written in Vue templates"
