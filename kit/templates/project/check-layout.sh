#!/usr/bin/env bash
# check-layout.sh [DIR]: check the folder layout of a project whose agent-kit.json has `parts`. DIR defaults to the git
# toplevel. It reads folder names only, never a file. Needs bash, git and jq. A flat project (no `parts`) is not checked.
#   (a) a top-level folder outside the allowed names (dot-folders are always allowed);
#   (b) a clients/ subfolder outside the platform names;
#   (c) a module named differently between parts: names equal after lowercasing, removing - and _, and one trailing s,
#       but not equal as written. Module folders: server/internal/*, web/src/modules/*, site/src/modules/*,
#       services/*/internal/*.
# Output and exit codes: exit 0 and no output when clean; exit 1 with one line per problem; exit 2 on a usage or setup error.

readonly EXIT_FOUND=1
readonly EXIT_USAGE=2
readonly ADAPTER_NAME="agent-kit.json"
readonly TOP_ALLOWED="server web site clients contracts services docs scripts private node_modules"
readonly CLIENT_ALLOWED="apple android windows linux"
readonly MODULE_GLOBS="server/internal/* web/src/modules/* site/src/modules/* services/*/internal/*"
readonly CLIENTS_DIR="clients"

die() { echo "check-layout: $*" >&2; exit "$EXIT_USAGE"; }

[ $# -le 1 ] || die "usage: check-layout.sh [DIR]"
command -v jq >/dev/null 2>&1 || die "jq is needed"
dir="${1:-}"
if [ -z "$dir" ]; then dir="$(git rev-parse --show-toplevel 2>/dev/null)" || die "not inside a git repo"; fi
[ -d "$dir" ] || die "no such folder: $dir"
adapter="$dir/$ADAPTER_NAME"
[ -f "$adapter" ] || exit 0
jq -e -s 'length == 1 and (.[0] | .parts | type == "object")' "$adapter" >/dev/null 2>&1 || exit 0   # a flat project

bad=0
problem() { echo "check-layout: $*"; bad=1; }
in_list() { case " $1 " in *" $2 "*) return 0 ;; esac; return 1; }

shopt -s nullglob
for d in "$dir"/*/; do   # (a)
  n="$(basename "$d")"
  in_list "$TOP_ALLOWED" "$n" || problem "top-level folder '$n' is outside the allowed folders (${TOP_ALLOWED// /, })"
done
for d in "$dir/$CLIENTS_DIR"/*/; do   # (b)
  n="$(basename "$d")"
  in_list "$CLIENT_ALLOWED" "$n" || problem "$CLIENTS_DIR/$n is not a platform folder (${CLIENT_ALLOWED// /, })"
done

# (c) one record per module folder: key, name, path
records=""
read -ra globs <<<"$MODULE_GLOBS"
for g in "${globs[@]}"; do
  for d in "$dir"/$g/; do
    name="$(basename "$d")"
    key="$(tr '[:upper:]' '[:lower:]' <<<"$name" | tr -d '_-')"
    key="${key%s}"
    records="${records}${key}"$'\t'"${name}"$'\t'"${d#"$dir"/}"$'\n'
  done
done
while IFS= read -r key; do
  [ -n "$key" ] || continue
  group="$(awk -F'\t' -v k="$key" '$1 == k' <<<"$records")"
  [ "$(cut -f2 <<<"$group" | sort -u | grep -c .)" -gt 1 ] || continue
  paths="$(cut -f3 <<<"$group" | sed 's#/$##' | sort | tr '\n' ' ' | sed 's/ $//; s/ /, /g')"
  problem "the same module has different names: $paths"
done <<<"$(cut -f1 <<<"$records" | sort -u)"

[ "$bad" -eq 0 ] || exit "$EXIT_FOUND"
exit 0
