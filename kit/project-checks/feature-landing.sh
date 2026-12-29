#!/usr/bin/env bash
# changelog: Work landed with an older kit skips these checks. By hand: in a shared project, copy it to scripts/ and run it in CI.
# It looks for both files of each open item, a path of one machine in them, and a landing without its Publication: line.
# Finds what an older kit let through, from Git history alone. Usage: feature-landing.sh PROJECT_DIR
set -uo pipefail
readonly EXIT_NOT_APPLICABLE=2
readonly DOCS_ROOT=docs/features SPEC=spec.md PLAN=plan.md REGULAR=100644
readonly PRIVATE_PATH='(^|[^[:alnum:]_.-])(private[/\\]|/Users/|/home/)|[[:alpha:]]:[/\\]Users[/\\]'
readonly PUBLICATION='^Publication: ([^ ]+) [1-9][0-9]* ([0-9a-f]{40})[[:space:]]*$' SHA_GROUP=2
readonly SHORT=12 FOLDER_PARTS=3 SECOND_PARENT='^2'
dir="$1"
adapter="$dir/agent-kit.json"
[ -f "$adapter" ] || exit "$EXIT_NOT_APPLICABLE"
command -v jq >/dev/null 2>&1 || { echo "jq is required to read agent-kit.json"; exit 1; }
[ "$(jq -r '.feature_docs // empty' "$adapter" 2>/dev/null)" = shared ] || exit "$EXIT_NOT_APPLICABLE"
problems=()

folders="$(git -C "$dir" ls-files -- "$DOCS_ROOT" | awk -F/ -v parts="$FOLDER_PARTS" 'NF > parts { print $1 "/" $2 "/" $3 }' | sort -u)"
while IFS= read -r folder; do
  [ -n "$folder" ] || continue
  for name in "$SPEC" "$PLAN"; do
    case "$(git -C "$dir" ls-files -s -- "$folder/$name")" in "$REGULAR "*) ;; *) problems+=("$folder has no regular file $name") ;; esac
  done
done <<<"$folders"
while IFS= read -r file; do
  [ -z "$file" ] || problems+=("$file names a path on someone's machine")
done < <(git -C "$dir" grep -lE "$PRIVATE_PATH" -- "$DOCS_ROOT" 2>/dev/null)

dev="$(jq -r '.environments.dev.branch // "main"' "$adapter")"
ref=""
for try in "refs/remotes/origin/$dev" "refs/heads/$dev"; do
  if git -C "$dir" show-ref --verify --quiet "$try"; then ref="$try"; break; fi
done
start=""
[ -z "$ref" ] || start="$(git -C "$dir" rev-list --first-parent --reverse "$ref" -- "$DOCS_ROOT" | sed -n 1p)"

# published_in COMMIT ID: the item's files are in the tree of that commit
published_in() { [ -n "$(git -C "$dir" ls-tree -r --name-only "$1" -- "$DOCS_ROOT/" 2>/dev/null | I="$DOCS_ROOT/$2-" awk 'index($0, ENVIRON["I"]) == 1 { print; exit }')" ]; }
if [ -n "$start" ]; then
  while IFS= read -r commit; do
    # A host may put a merge commit on top of the squash, whose own message holds the trailers.
    message="$(git -C "$dir" show -s --format=%B "$commit")"
    if git -C "$dir" rev-parse --verify --quiet "$commit$SECOND_PARENT" >/dev/null; then message="$message"$'\n'"$(git -C "$dir" show -s --format=%B "$commit$SECOND_PARENT")"; fi
    while IFS= read -r id; do
      [ -n "$id" ] && published_in "$commit^1" "$id" || continue
      sha=""
      while IFS= read -r line; do
        if [[ "$line" =~ $PUBLICATION ]] && [ "${BASH_REMATCH[1]}" = "$id" ]; then sha="${BASH_REMATCH[$SHA_GROUP]}"; fi
      done <<<"$message"
      if [ -z "$sha" ]; then problems+=("${commit:0:$SHORT} lands $id without a Publication: line")
      elif ! git -C "$dir" merge-base --is-ancestor "$sha" "$commit" 2>/dev/null || ! published_in "$sha" "$id"; then
        problems+=("${commit:0:$SHORT} lands $id with a Publication: line that names no published plan of it")
      fi
    done < <(sed -n 's/^Refs:[[:space:]]*//p' <<<"$message" | tr ',' '\n' | sed 's/^[[:space:]]*#\{0,1\}//; s/[[:space:]]*$//')
  done < <(git -C "$dir" rev-list --first-parent "$start..$ref")
fi
[ "${#problems[@]}" -gt 0 ] || exit 0
printf '%s\n' "${problems[@]}"
exit 1
