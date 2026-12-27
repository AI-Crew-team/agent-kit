#!/usr/bin/env bash
# changelog: A project with an ESLint config now needs a comment-limit rule set to error.
# A text search of the ESLint config for a rule id that ends in `comment-limit` and is set to `error` (or 2):
# `'local/comment-limit': 'error'`, `'comment-limit': ['error']`, with either quote style, the array continuing on
# the next lines. A config that builds its rules in code, or sets the rule in an imported file, is not seen: the
# check then reports the rule missing and the project writes the line in the config itself.
# A project with no ESLint config at its root does not apply (an oxlint project waits for its own version).
# The kit's own repo does not apply either: its root ESLint config only runs the kit's literal-value lint.
set -uo pipefail
readonly EXIT_NOT_APPLICABLE=2
readonly LEVEL_ERROR=error
readonly LEVEL_WARN=warn
readonly LEVEL_OFF=off
readonly LEVEL_ERROR_NUMBER=2
readonly LEVEL_WARN_NUMBER=1
readonly LEVEL_OFF_NUMBER=0
readonly KIT_REPO_MARKER=kit/project-checks/comment-limit.sh
readonly ESLINT_CONFIGS=(eslint.config.js eslint.config.mjs eslint.config.cjs eslint.config.ts eslint.config.mts
                         .eslintrc.js .eslintrc.cjs .eslintrc.json .eslintrc.yaml .eslintrc.yml .eslintrc)
dir="$1"
[ -f "$dir/$KIT_REPO_MARKER" ] && exit "$EXIT_NOT_APPLICABLE"
cfg=""
for n in "${ESLINT_CONFIGS[@]}"; do
  if [ -f "$dir/$n" ]; then cfg="$n"; break; fi
done
[ -n "$cfg" ] || exit "$EXIT_NOT_APPLICABLE"
# Level of the first comment-limit rule id in the file, with comments removed first (`//` and `/* */` in JS and JSON,
# `#` lines in .yml and .yaml): the first token after the id's colon, skipping `[`. The id may be quoted or bare.
level="$(perl -e '
  my $f = $ARGV[0]; open(my $h, "<", $f) or exit; local $/; my $t = <$h>;
  if ($f =~ /\.ya?ml$/) { $t =~ s/^[ \t]*#.*$//mg; } else { $t =~ s{/\*.*?\*/}{}gs; $t =~ s{^[ \t]*//.*$}{}mg; }
  if ($t =~ /(?:["\x27][^"\x27]*comment-limit["\x27]|[\w\/@-]*comment-limit)\s*:\s*\[?\s*["\x27]?(error|warn|off|[0-2])\b/) { print $1; }
' "$dir/$cfg" 2>/dev/null)"
case "$level" in
  "$LEVEL_ERROR"|"$LEVEL_ERROR_NUMBER") exit 0 ;;
  "$LEVEL_WARN"|"$LEVEL_WARN_NUMBER") echo "$cfg sets its comment-limit rule to warn, so a comment that breaks the limit does not fail the lint" ;;
  "$LEVEL_OFF"|"$LEVEL_OFF_NUMBER") echo "$cfg turns its comment-limit rule off, so nothing limits comments" ;;
  *) echo "$cfg has no comment-limit rule set to error, so nothing stops an agent from copying a comment-heavy pattern" ;;
esac
echo "Copy the kit's templates/project/lint/eslint/comment-limit.js into the project (for example eslint-rules/comment-limit.js); templates/project/lint/eslint/README.md says how."
echo "Register it as a local plugin rule and set it to error: plugins: { local: { rules: { 'comment-limit': commentLimit } } }, rules: { 'local/comment-limit': 'error' }."
echo "Run its test (comment-limit.test.js in the same folder) with the project's own eslint, and fix or delete the comments it flags."
exit 1
