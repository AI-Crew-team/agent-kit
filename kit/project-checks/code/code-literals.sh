#!/usr/bin/env bash
# changelog: By hand: run the new code checks in a project
# Applies to a project with tracked source code at any depth, or with a package.json, an oxlint or ESLint config, or a
# Python project file at the root or up to two folders down. Code in a language the check cannot read counts too and is
# named. The kit's own repo does not apply.
set -uo pipefail
source "$(dirname "$0")/lib/wired.sh"
readonly APPLIES='^([^/]+/){0,2}(package\.json|\.oxlintrc\.jsonc?|oxlint\.config\.ts|eslint\.config\.[cm]?[jt]s|\.eslintrc(\.[a-z]+)?|pyproject\.toml|requirements[^/]*\.txt|setup\.py)$'
readonly LEGACY_ESLINT='(^|/)\.eslintrc(\.[a-z]+)?$'
# what the check leaves out of the tracked files: dependencies, and a Go vendor folder with its list of modules
readonly LEFT_OUT='(^|/)node_modules/'
readonly GO_VENDOR_LIST='(^|/)vendor/modules\.txt$'
readonly COVERED='\.([cm]?[jt]s|[jt]sx|vue|py|sh|go|swift)$'
readonly SCRIPT_SHEBANG='^#!.*(python|node|swift|ruby|php|perl|lua|[^[:alnum:]_]sh([^[:alnum:]_]|$)|bash|zsh|fish)'
# NAME|PATTERN of each language the check cannot read
readonly NOT_COVERED=('Kotlin|\.kts?$' 'Java|\.java$' 'Rust|\.rs$' 'Ruby|\.rb$' 'PHP|\.php$' 'C|\.[ch]$'
  'C++|\.(cc|cpp|cxx|hh|hpp|hxx)$' 'Objective-C|\.mm?$' 'C#|\.cs$' 'Dart|\.dart$' 'Svelte|\.svelte$' 'Astro|\.astro$'
  'Elixir|\.exs?$' 'Scala|\.(scala|sc)$' 'Lua|\.lua$' 'Groovy|\.groovy$' 'Clojure|\.clj[cs]?$' 'Erlang|\.erl$' 'Haskell|\.hs$'
  'OCaml|\.mli?$' 'F#|\.fsx?$' 'Perl|\.p[lm]$' 'R|\.[rR]$' 'Julia|\.jl$' 'Zig|\.zig$' 'PowerShell|\.psm?1$'
  'Zsh|\.zsh$' 'Bash|\.bash$' 'Fish|\.fish$' 'Gradle|\.gradle$' 'Metal|\.metal$' 'Solidity|\.sol$' 'SQL|\.sql$')
# NAME|PATTERN of each of them that a script without an extension names in its first line
readonly NOT_COVERED_SHEBANGS=('Ruby|ruby' 'PHP|php' 'Perl|perl' 'Lua|lua' 'Zsh|zsh([^[:alnum:]_]|$)' 'Fish|fish([^[:alnum:]_]|$)')
readonly USABLE_CONFIG='(^|/)(\.oxlintrc\.jsonc?|oxlint\.config\.ts|eslint\.config\.[cm]?[jt]s)$'
first_step=""
listed="$(project_files "$1")"
if grep -qE "$LEGACY_ESLINT" <<<"$listed" && ! grep -qE "$USABLE_CONFIG" <<<"$listed"; then
  first_step="The runner cannot use a .eslintrc file: add oxlint or a flat ESLint config first."
fi
tracked="$(git -C "$1" -c core.quotePath=false ls-files --cached 2>/dev/null | grep -vE "$LEFT_OUT")"
go_vendors="$(grep -E "$GO_VENDOR_LIST" <<<"$tracked" | sed 's|modules\.txt$||')"
# own_lines: stdin without the lines that begin with a Go vendor folder
own_lines() {
  GO_VENDORS="$go_vendors" awk 'BEGIN { count = split(ENVIRON["GO_VENDORS"], folders, "\n") }
    { for (i = 1; i <= count; i++) if (index($0, folders[i]) == 1) next; print }'
}
sources="$(own_lines <<<"$tracked")"
# scripts whose name tells no language, by their first line, as `path:1:line`
named="${COVERED%\$}:1:"
for language in "${NOT_COVERED[@]}"; do pattern="${language#*|}"; named="$named|${pattern%\$}:1:"; done
first_lines="$(git -C "$1" -c core.quotePath=false grep --cached -n -I -E "$SCRIPT_SHEBANG" 2>/dev/null | grep -E '^[^:]*:1:' | grep -vE "$LEFT_OUT|^[^:]*($named)" | own_lines)"
uncovered=""
for language in "${NOT_COVERED[@]}"; do
  count="$(grep -cE "${language#*|}" <<<"$sources")"
  for shebang in "${NOT_COVERED_SHEBANGS[@]}"; do
    [ "${shebang%%|*}" != "${language%%|*}" ] || count=$((count + $(grep -cE ":1:#!.*${shebang#*|}" <<<"$first_lines")))
  done
  [ "$count" = 0 ] || uncovered="$uncovered${uncovered:+, }${language%%|*} ($count)"
done
note=""
[ -z "$uncovered" ] || note="The check does not read these, so values in them are not covered: $uncovered files."
# source code is a reason by itself, whatever the project's files are called
applies="$APPLIES"
if [ -n "$uncovered$first_lines" ] || grep -qE "$COVERED" <<<"$sources"; then applies=""; fi
report "$1" literals "$applies" "hard-coded values" "$first_step" "$note"
