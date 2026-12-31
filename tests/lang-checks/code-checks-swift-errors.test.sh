#!/usr/bin/env bash
# code-checks.mjs literals on Swift it cannot read to the end: exit 2 naming the file and the line, never a pass.
# A `/*!*/` in a fixture marks the line the message has to name.
# reads: kit/templates/project/lint
# shellcheck source=../code-checks/lib/code-checks.sh
source "$(dirname "$0")/../code-checks/lib/code-checks.sh"
readonly NOT_DIGIT='[^0-9]'

# unreadable LABEL: stdin is bad.swift, beside a good file that has a finding
unreadable() {
  local label="$1" line
  new_repo unreadable
  source_file good.swift <<'SWIFT'
show(42)
SWIFT
  source_file bad.swift
  stage
  run
  broken "$label" bad.swift
  line="$(grep -nF '/*!*/' "$R/bad.swift" | cut -d: -f1)"
  [ -n "$line" ] || line='[0-9]+'
  grep -qE "bad\.swift$NOT_DIGIT*$line($NOT_DIGIT|\$)" <<<"$err" || fail "$label: stderr does not name bad.swift and line $line: $err"
}

unreadable "a string without an end" <<'SWIFT'
func f() {
  show(1)
  show(/*!*/ "abc)
}
SWIFT
unreadable "a string that ends in an escape" <<'SWIFT'
func f() {
  show(/*!*/ "abc\")
}
SWIFT
unreadable "a multi-line string without an end" <<'SWIFT'
func f() {
  show("""
    abc
    "")
}
SWIFT
unreadable "a raw string closed with too few #" <<'SWIFT'
show(##"abc"#)
SWIFT
unreadable "a raw multi-line string without an end" <<'SWIFT'
show(#"""
  abc
  """)
SWIFT
unreadable "a block comment without an end" <<'SWIFT'
func f() {}
/* starts
SWIFT
unreadable "a nested comment closed once" <<'SWIFT'
/* a /* b */
func f() {}
SWIFT
unreadable "a regex without an end" <<'SWIFT'
func f() {
  let r = /*!*/ /abc
}
SWIFT
# a slash that is no operator reference is an unfinished regex, whatever the regex begins with
unreadable "a regex without an end that begins with a comma" <<'SWIFT'
let split = /*!*/ /,\s*
print(42)
SWIFT
unreadable "a regex without an end before a closing parenthesis" <<'SWIFT'
func f() { print(/*!*/ /abc) }
SWIFT
unreadable "a regex without an end as a labelled argument" <<'SWIFT'
print(name.split(separator: /*!*/ /,\s*))
SWIFT
unreadable "a regex without an end before a closing bracket and parenthesis" <<'SWIFT'
print([/*!*/ /abc])
SWIFT
unreadable "an extended regex without an end" <<'SWIFT'
let r = #/abc
SWIFT
unreadable "an interpolation without an end" <<'SWIFT'
func f() {
  show(/*!*/ "\(a")
}
SWIFT
unreadable "a brace that is not closed" <<'SWIFT'
func f() {
  if a {
  }
SWIFT
unreadable "a brace too many" <<'SWIFT'
func f() {
}
}
SWIFT
unreadable "a parenthesis that is not closed" <<'SWIFT'
show(a
SWIFT
unreadable "a bracket too many" <<'SWIFT'
let a = x]
SWIFT
unreadable "brackets that cross" <<'SWIFT'
show([a)]
SWIFT
unreadable "a bracket closed only inside a string" <<'SWIFT'
func f() {
  show("}")
SWIFT

new_repo encoding
printf 'let a = "\377"\n' >"$R/bytes.swift"
stage
run; broken "a Swift file that is not UTF-8" bytes.swift

new_repo no-baseline
source_file bad.swift <<'SWIFT'
show("abc
SWIFT
stage
run --update-baseline; broken "no baseline from a file that cannot be read" bad.swift
[ ! -e "$R/$LITERALS_BASELINE" ] || fail "a baseline was written from a run that could not check"
run --list; broken "--list with a file that cannot be read" bad.swift
exit $((fails > 0))
