#!/usr/bin/env bash
# The Go file the kit copies to scripts/lint/ stays out of a Go project's own build, vet and tests, also with go.mod at the
# project root: the real go runs `./...` in an adapted project, and lists the packages of a new one.
# reads: kit/skills/scaffold kit/templates/project
# shellcheck source=lib/stacks.sh
source "$(dirname "$0")/lib/stacks.sh"
readonly GO="$go_root/bin/go" SCANNER=scripts/lint/literals/literals.go

# own_packages LABEL: no package of the project is below scripts/
own_packages() {
  out="$(cd "$P" && "$GO" list -e -f '{{.Dir}}' ./... 2>&1)"; rc=$?
  exits "$1: go list ./..." "$EXIT_DONE"
  matches "$1: go list finds the project's package" "^$P\$" "$out"
  no_ "$1: go list finds nothing below scripts/" grep -qF "$P/scripts" <<<"$out"
}

repo adapted; put go.mod 'module demo' '' "$GO_DIRECTIVE"; put main.go 'package main' '' 'func main() {}'
put main_test.go 'package main' '' 'import "testing"' '' 'func TestMain_(t *testing.T) {}'; commit
adapt_answers committed '.profile = "go-server"'
adapt
exits "adapted: adapt" "$EXIT_DONE"
on_kit_branch adapted
yes_ "adapted: the scanner is copied" test -f "$P/$SCANNER"
for command in build vet test; do
  out="$(cd "$P" && "$GO" "$command" ./... 2>&1)"; rc=$?
  exits "adapted: go $command ./..." "$EXIT_DONE"
  no_ "adapted: go $command says nothing of scripts/" grep -qF 'scripts/' <<<"$out"
done
own_packages adapted

# a new project of the Go row: its libraries are not downloaded here, so the packages are listed and not built
row_answers new "$ROW_GO" server
built new
yes_ "new: the scanner is copied" test -f "$P/$SCANNER"
own_packages new
exit "$fails"
