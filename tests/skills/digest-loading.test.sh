#!/usr/bin/env bash
# The loading table of kit/docs/digests/README.md and who may name which digest. A digest may be named only by a
# skill or agent listed in its read_by; scaffold and planning say "only when" they read it; builder, reviewer, playtest,
# build and release name none. A mutated copy proves the check bites.
source "$(dirname "$0")/../lib/lib.sh"
readonly DIGESTS="architecture.md data-storage.md api-design.md"
readonly TABLE_HEADER='Knowledge | Read by | At which moment | Never read by'
readonly COL_READ_BY=2 COL_MOMENT=3 COL_NEVER=4
readonly NEVER_ALL="builder reviewer playtest release"
D="kit/docs/digests"
[ -f "$src/$D/README.md" ] || { echo "  $D/README.md does not exist"; fails=$((fails+1)); }

# fm_list FILE KEY: the values of a frontmatter list (inline [a, b] or "- a" lines), one per line.
fm_list() {
  awk -v k="$2" '
    NR == 1 && $0 != "---" { exit }
    NR > 1 && $0 == "---" { exit }
    $0 ~ "^" k ":" { on = 1; v = $0; sub("^" k ":[ ]*", "", v)
      if (v ~ /^\[/) { gsub(/[\[\]"'"'"']/, "", v); n = split(v, a, ","); for (i = 1; i <= n; i++) { gsub(/^ +| +$/, "", a[i]); if (a[i] != "") print a[i] } on = 0 }
      else if (v != "") { print v; on = 0 }
      next }
    on && /^[ ]*-[ ]/ { v = $0; sub(/^[ ]*-[ ]+/, "", v); gsub(/["'"'"']/, "", v); print v; next }
    on { on = 0 }
  ' "$1"
}
# owner_of FILE (relative to the tree root): the skill or agent name.
owner_of() {
  case "$1" in
    kit/skills/*) local r="${1#kit/skills/}"; echo "${r%%/*}" ;;
    kit/agents/*) local b="${1##*/}"; echo "${b%.md}" ;;
  esac
}
# loading_check ROOT: prints "file:line: text" for each naming by an owner outside read_by; returns 1 when any.
loading_check() {
  local root="$1" d f line owner allowed bad=0 hit
  for d in $DIGESTS; do
    if [ -f "$root/$D/$d" ]; then allowed="$(fm_list "$root/$D/$d" read_by 2>/dev/null | tr '\n' ' ')"
    else allowed="$(grep -iE "^\|[^|]*$(sed 's/\.md$//; s/-/[ -]/' <<<"$d")" "$root/$D/README.md" 2>/dev/null | head -1 | awk -F'|' '{ gsub(/`/, "", $3); gsub(/,/, " ", $3); print $3 }')"; fi
    while IFS= read -r hit; do
      [ -n "$hit" ] || continue
      f="${hit%%:*}"; line="${hit#*:}"; owner="$(owner_of "$f")"
      case " $allowed " in *" $owner "*) ;; *) echo "  $f:$line names $d but $owner is not in its read_by"; bad=1 ;; esac
    done < <(cd "$root" && grep -rnE "digests/$d|$d" kit/skills kit/agents 2>/dev/null | grep -v "^kit/skills/[^:]*/digests/" | sed -E 's/^([^:]+):([0-9]+):.*/\1:\2/')
  done
  return "$bad"
}

# --- the table
readme="$src/$D/README.md"
header_want="$(tr -d " |" <<<"$TABLE_HEADER")"
grep -qxF "$header_want" <(tr -d " " <"$(if [ -f "$readme" ]; then echo "$readme"; else echo /dev/null; fi)" | sed "s/^|//; s/|$//; s/|//g") || { echo "  README.md has no table with columns: $TABLE_HEADER"; fails=$((fails+1)); }
row_for() { grep -iE "^\|[^|]*$1" "$readme" 2>/dev/null | head -1; }
cell() { awk -F'|' -v n="$2" '{ v = $(n + 1); gsub(/^ +| +$/, "", v); gsub(/`/, "", v); print v }' <<<"$1"; }
names_in() { tr ',' '\n' <<<"$1" | sed 's/^ *//; s/ *$//' | sed '/^$/d' | sort | tr '\n' ' '; }
check_row() {   # check_row LABEL ROW_PATTERN FILE EXPECTED_READ_BY NEVER_EXTRA
  local label="$1" row file="$3" want="$4" never="$5" n got
  row="$(row_for "$2")"
  [ -n "$row" ] || { echo "  README.md has no table row for $label"; fails=$((fails+1)); return; }
  got="$(names_in "$(cell "$row" "$COL_READ_BY")")"
  [ "$got" = "$(names_in "$want")" ] || { echo "  $label: Read by is '$got', expected '$want'"; fails=$((fails+1)); }
  for n in $NEVER_ALL $never; do contains "$label Never read by names $n" "$n" "$(cell "$row" "$COL_NEVER")"; done
  if [ -f "$src/$D/$file" ]; then
    got="$(fm_list "$src/$D/$file" read_by | tr '\n' ',')"
    [ "$(names_in "$got")" = "$(names_in "$(cell "$row" "$COL_READ_BY")")" ] || { echo "  $file: frontmatter read_by '$got' differs from the table's Read by"; fails=$((fails+1)); }
  fi
}
check_row "architecture" "architecture" architecture.md "scaffold, planning" ""
[ -n "$(cell "$(row_for architecture)" "$COL_MOMENT")" ] || { echo "  architecture row: the 'At which moment' cell is empty"; fails=$((fails+1)); }

# --- who names which digest
lo="$(loading_check "$src" 2>&1)" || { echo "$lo"; fails=$((fails+1)); }
for d in architecture.md; do
  grep -rqE "$d" "$src/kit/skills/scaffold" || { echo "  kit/skills/scaffold/ does not name $d"; fails=$((fails+1)); }
done
for d in architecture.md; do
  grep -qE "$d" "$src/kit/skills/planning/SKILL.md" || { echo "  planning SKILL.md does not name $d"; fails=$((fails+1)); }
done
grep -qE "data-storage" "$src/kit/skills/planning/SKILL.md" && { echo "  planning SKILL.md names data-storage"; fails=$((fails+1)); }
for f in "$src/kit/skills/planning/SKILL.md" $(grep -rlE "architecture\.md|data-storage\.md|api-design\.md" "$src/kit/skills/scaffold" 2>/dev/null); do
  while IFS= read -r l; do
    grep -qi 'only when' <<<"$l" || { echo "  ${f#"$src"/}: a line naming a digest lacks 'only when': $l"; fails=$((fails+1)); }
  done < <(grep -E "architecture\.md|data-storage\.md|api-design\.md" "$f")
done
for f in kit/agents/reviewer.md kit/agents/builder.md kit/skills/playtest kit/skills/build kit/skills/release; do
  ! grep -rqE "digests/|architecture\.md|data-storage\.md|api-design\.md" "$src/$f" || { echo "  $f names a digest"; fails=$((fails+1)); }
done

# --- the check bites: a mutated copy where the builder agent names data-storage
mt="$(mktemp -d)"; trap 'rm -rf "$mt"' EXIT
mkdir -p "$mt/kit/docs"; cp -R "$src/kit/skills" "$src/kit/agents" "$mt/kit/" && cp -R "$src/$D" "$mt/$D" 2>/dev/null
mkdir -p "$mt/$D"
for d in $DIGESTS; do   # a baseline that is clean: every digest read by scaffold only
  printf -- '---\nread_by: [scaffold]\nbuilt: 2026-12-20\n---\n' >"$mt/$D/$d"
done
find "$mt/kit/skills" "$mt/kit/agents" -type f -exec perl -ni -e 'print unless /architecture\.md|data-storage\.md|api-design\.md/' {} +
loading_check "$mt" >/dev/null 2>&1 || { echo "  mutation baseline is not clean"; fails=$((fails+1)); }
printf '\nRead digests/data-storage.md before you build.\n' >>"$mt/kit/agents/builder.md"
if loading_check "$mt" >"$mt/out" 2>&1; then echo "  the loading check did not fail on a builder that names data-storage"; fails=$((fails+1)); else
  contains "mutation names the file" "kit/agents/builder.md" "$(cat "$mt/out")"
fi

[ "$fails" = 0 ] && echo "digest-loading: all tests pass"
exit "$fails"
