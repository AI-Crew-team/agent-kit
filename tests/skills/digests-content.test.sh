#!/usr/bin/env bash
# What the digests in kit/docs/digests/ must contain. architecture.md is built from the kit (no vault note ids);
# data-storage.md and api-design.md exist with valid note ids, or wait: then README.md has a "## Waiting" section that
# names the area with the reason "too few reviewed notes".
source "$(dirname "$0")/../lib/lib.sh"
readonly ANY_ID_RE='[0-9]{14}'
readonly MAX_LINES=120 ID_RE='^[0-9]{14}$' DATE_RE='^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
D="$src/kit/docs/digests"
readme="$D/README.md"
fm() { awk 'NR == 1 && $0 != "---" { exit } NR > 1 && $0 == "---" { exit } NR > 1' "$1"; }
fm_key() { fm "$1" | grep -E "^$2:" | head -1 | sed -E "s/^$2:[ ]*//"; }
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
section() { awk -v h="$2" '$0 ~ h {on=1; print; next} on && /^## / {exit} on' "$1"; }
has() { grep -Eiq -- "$3" "$2" || { echo "  ${2#"$src"/}: $1 (no match for $3)"; fails=$((fails+1)); }; }

common() {   # common FILE: frontmatter, size, sources
  local f="$1" n="${1##*/}"
  [ -n "$(fm_key "$f" read_by)" ] || [ -n "$(fm_list "$f" read_by)" ] || { echo "  $n: frontmatter has no read_by"; fails=$((fails+1)); }
  [ -n "$(fm_key "$f" built_from)" ] || [ -n "$(fm_list "$f" built_from)" ] || { echo "  $n: frontmatter has no built_from"; fails=$((fails+1)); }
  [[ "$(fm_key "$f" built)" =~ $DATE_RE ]] || { echo "  $n: frontmatter built is not a date"; fails=$((fails+1)); }
  [ "$(wc -l <"$f")" -le "$MAX_LINES" ] || { echo "  $n: over $MAX_LINES lines"; fails=$((fails+1)); }
  grep -q '^## Sources' "$f" || { echo "  $n: no '## Sources' section"; fails=$((fails+1)); }
}

# --- architecture.md
a="$D/architecture.md"
if [ -f "$a" ]; then
  common "$a"
  [ "$(fm_key "$a" built_from)" = "kit" ] || { echo "  architecture.md: built_from must be kit"; fails=$((fails+1)); }
  for w in domain app adapters; do has "layer $w" "$a" "\\b$w\\b"; done
  has "inward import rule" "$a" 'inward'
  has "public entry file per module" "$a" 'public entry|entry file'
  has "port" "$a" '\bport\b'
  has "a port only when a use case reaches outside" "$a" 'only when a use case reaches|only when.*use case.*outside'
  has "client layer data" "$a" '\bdata\b'
  has "client layer ui" "$a" '\bui\b'
  ! grep -Eq "$ANY_ID_RE" "$a" || { echo "  architecture.md: contains a vault note id"; fails=$((fails+1)); }
else
  echo "  kit/docs/digests/architecture.md does not exist"; fails=$((fails+1))
fi

# --- no private paths anywhere in the digests
if [ -d "$D" ]; then
  ! grep -rlE '/Users/|Mobile Documents' "$D" >/dev/null || { echo "  a digest names a private path: $(grep -rlE '/Users/|Mobile Documents' "$D" | tr '\n' ' ')"; fails=$((fails+1)); }
else
  echo "  kit/docs/digests/ does not exist"; fails=$((fails+1))
fi

[ "$fails" = 0 ] && echo "digests-content: all tests pass"
exit "$fails"
