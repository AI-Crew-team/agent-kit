#!/usr/bin/env bash
# code-checks.mjs literals under oxlint, which cannot be told to ignore disable comments: the runner reads them itself. A
# stand-in linter reports nothing, so every finding here is the runner's own and no real oxlint is needed.
# reads: kit/templates/project/lint
# shellcheck source=lib/code-checks.sh
source "$(dirname "$0")/lib/code-checks.sh"
readonly DISABLED=disabled

mkdir -p "$tmp/fake"
cat >"$tmp/fake/oxlint" <<'SH'
#!/bin/sh
n=0; for a in "$@"; do case "$a" in *.js) n=$((n + 1)) ;; esac; done
printf '{"diagnostics":[],"number_of_files":%s}' "$n"
SH
chmod +x "$tmp/fake/oxlint"

new_repo disabled
settings "{\"code_checks\":{\"literals\":{\"linter\":[\"$tmp/fake/oxlint\"]}}}"
# hidden: comments that switch the rule off
put line.js '// eslint-disable-next-line' 'f();'
put split.js '/*' ' eslint-disable */'
put list.js '/* eslint-disable no-console,' '   house/no-literal-values */'
put long.js '/*' ' oxlint-disable' '   no-console,' '   no-literal-values' '*/'
put reason.js '/* eslint-disable -- generated' '   by a tool */'
# two or more hyphens end the rule list, with or without a space around them
put dashes.js '/* eslint-disable --- why */'
put tight.js '/* eslint-disable --why */'
put tight-line.js '// eslint-disable-next-line --why' 'f();'
# the linter reads any white space after the slashes, a non-breaking space too
printf '//\302\240eslint-disable-next-line\nf();\n' >"$R/nbsp.js"
# a rule list of only commas and blanks names no rule, so every rule is off
put commas.js '/* eslint-disable , */'
put commas-line.js '// eslint-disable-next-line ,' 'f();'
put commas-long.js '/* eslint-disable' '   , ,' '*/'
# fine: comments that leave the rule on
put named-dashes.js '/* eslint-disable no-console --- no-literal-values stays on */'
put named-tight.js '// eslint-disable-next-line no-console --no-literal-values stays on'
put other.js '/* eslint-disable' '   no-console */'
put other-long.js '/*' ' eslint-disable no-console,' '   no-alert' '*/'
put described.js '// eslint-disable-next-line no-console -- keeps no-literal-values on'
put described-long.js '/* eslint-disable no-console' '   -- no-literal-values stays on */'
put after.js '// eslint-disable-next-line no-console' 'f(no-literal-values);'
stage
run
exits "findings" "$EXIT_FINDINGS"
for file in line split list long reason dashes tight tight-line nbsp commas commas-line commas-long; do finds "$file.js" "$file.js:1" "$DISABLED"; done
for file in other other-long described described-long after named-dashes named-tight; do no_path "$file.js leaves the rule on" "$file.js"; done
run --update-baseline
exits "a disable comment is never baselined" "$EXIT_FINDINGS"
exit $((fails > 0))
