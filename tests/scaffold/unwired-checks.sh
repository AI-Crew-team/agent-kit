# shellcheck shell=bash disable=SC2154  # src comes from tests/lib/lib.sh
# Sourced by scaffold.test.sh and adapt.test.sh: every kit project check passes on the project /scaffold leaves, except
# these, which report it until /scaffold wires them. The change that wires them removes this file.
readonly UNWIRED_CHECKS=(code-literals vue-template)
readonly UNWIRED_MISSING=1 UNWIRED_NOT_APPLICABLE=2

# unwired_trigger NAME DIR: add what makes NAME apply to a project it skips
unwired_trigger() {
  local file
  case "$1" in
    code-literals) file=package.json; printf '{}\n' >"$2/$file" ;;
    vue-template) file=Trigger.vue; printf '<template />\n' >"$2/$file" ;;
  esac
  git -C "$2" add -f -- "$file"
}

# project_checks_pass LABEL DIR: no other check fails, and each unwired one reports the project
project_checks_pass() {
  local label="$1" dir="$2" runner="$src/kit/bin/checks/project-checks" out rc name copy unexpected
  out="$("$runner" "$dir" 2>&1)"; rc=$?
  unexpected="$(sed -n 's/^FAIL \([a-z0-9-]*\):.*/\1/p' <<<"$out" | grep -vxF -f <(printf '%s\n' "${UNWIRED_CHECKS[@]}"))"
  if [ -n "$unexpected" ] || [ "$rc" -gt "$UNWIRED_MISSING" ]; then
    echo "  $label: project checks fail (exit $rc): $unexpected"; fails=$((fails+1))
  fi
  for name in "${UNWIRED_CHECKS[@]}"; do
    out="$("$runner" "$dir" --only "$name" 2>&1)"; rc=$?
    if [ "$rc" = "$UNWIRED_NOT_APPLICABLE" ]; then
      copy="$(mktemp -d)"; cp -R "$dir/." "$copy/"
      unwired_trigger "$name" "$copy"
      out="$("$runner" "$copy" --only "$name" 2>&1)"; rc=$?
      rm -rf "${copy:?}"
    fi
    if [ "$rc" != "$UNWIRED_MISSING" ] || ! grep -q "^FAIL $name: Nothing runs" <<<"$out"; then
      echo "  $label: $name does not report this project (exit $rc); once /scaffold wires it, take it off UNWIRED_CHECKS"
      fails=$((fails+1))
    fi
  done
}
