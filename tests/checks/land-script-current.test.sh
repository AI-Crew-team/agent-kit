#!/usr/bin/env bash
# kit/project-checks/land-script-current.sh: a project whose land script still calls kit-bin/final-cut-verdict (the template
# from before the rename) is flagged, and the message says to copy the current template or change the one line. Exit codes as kit/project-checks/README.md: 0 done, 1 missing,
# 2 does not apply. Folders and adapters are made up.
#
# Interface these tests fix (the builder implements exactly this):
#   bash land-script-current.sh PROJECT_DIR
#   The adapter is PROJECT_DIR/agent-kit.json, else PROJECT_DIR/private/agent-kit.json; neither: exit 2.
#   The land script is the file named by the first word of the adapter's `land` key (a path relative to PROJECT_DIR) when that
#   file exists, else PROJECT_DIR/scripts/land.sh, else PROJECT_DIR/private/scripts/land.sh. No such file: exit 2.
#   Exit 1 when the script contains the text `final-cut-verdict`. Line 1 of stdout says so in one sentence and names the
#   script's path; the lines after it say to copy the current kit/templates/project/land.sh, or to change the one line to
#   kit-bin/gates/playtest-verdict. Exit 0 and no output otherwise. It reads and never writes. Line 2 of the check is `# changelog: ...`.
# A second reason to flag: a script that calls kit-bin/gates/playtest-verdict (so it is the kit's template or a copy of it) but
#   never calls catch-up is the template from before catch-up, which refuses a main folder with uncommitted files and never merges
#   the dev branch in. Exit 1; line 1 says so in one sentence, names the script's path and `catch-up`; the lines after it say to
#   copy the current kit/templates/project/land.sh. A script that calls neither tool is the project's own and is left alone.
#   tests/fixtures/land-previous-template.sh is the template as it was before catch-up.
source "$(dirname "$0")/../lib/lib.sh"
readonly CHECKSUM_BITS=256
readonly EXIT_NOT_APPLICABLE=2
readonly ITEM_NO=7
readonly WANT_FILES=2
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
chk="$src/kit/project-checks/land-script-current.sh"
[ -f "$chk" ] || { echo "  kit/project-checks/land-script-current.sh is missing"; fails=$((fails+1)); }
oldtpl="$src/tests/fixtures/land-old-template.sh"      # the template as it was before the rename
newtpl="$src/kit/templates/project/land.sh"
prevtpl="$src/tests/fixtures/land-previous-template.sh"   # the template as it was before catch-up (calls playtest-verdict, not catch-up)
p="$tmp/p"
fresh() { rm -rf "$p"; mkdir -p "$p"; }
put() { printf '%s\n' "$2" >"$p/$1"; }                  # put FILE JSON
run() { out="$(bash "$chk" "$p" 2>/dev/null)"; rc=$?; }
script() { mkdir -p "$p/$(dirname "$2")"; cp "$1" "$p/$2"; }   # script TEMPLATE PATH

[ -f "$oldtpl" ] || { echo "  fixture: $oldtpl is missing"; fails=$((fails+1)); }
grep -q 'kit-bin/final-cut-verdict\|final-cut-verdict' "$oldtpl" || { echo "  fixture: the old template does not name final-cut-verdict"; fails=$((fails+1)); }

# --- does not apply: no agent-kit.json, or no land script -----------------------------------------------------------------------------
fresh; run; check "no agent-kit.json" "$EXIT_NOT_APPLICABLE" "$rc"
fresh; put agent-kit.json '{"land": "task land"}'; run; check "an adapter, no land script anywhere" "$EXIT_NOT_APPLICABLE" "$rc"
fresh; put agent-kit.json '{"check": "true"}'; script "$oldtpl" scripts/land.sh; run; check "no land key: scripts/land.sh is still found" 1 "$rc"

# --- the old template fails, with the message --------------------------------------------------------------------------------------------
fresh; put agent-kit.json '{"land": "scripts/land.sh"}'; script "$oldtpl" scripts/land.sh; run
check "old template at the land key's path" 1 "$rc"
first="$(head -n 1 <<<"$out")"
[ -n "$first" ] || { echo "  old template: line 1 is empty"; fails=$((fails+1)); }
contains "line 1 names the old script" "final-cut-verdict" "$first"
contains "line 1 names the land script" "scripts/land.sh" "$first"
contains "the message names the new script" "playtest-verdict" "$out"
contains "the message says to copy the current template" "land.sh" "$out"
contains "the message names the template path" "templates/project/land.sh" "$out"
contains "final-cut: the message protects a project's own script" "is the project's own script, keep it and change only this" "$out"
# The shim is gone, so the message must not say the old name still runs, and the script no longer reads final-cut.md
lacks "no shim is mentioned (kit-bin/final-cut-verdict no longer exists)" "shim" "$out"
lacks "the old name does not still run" "Until then" "$out"
lacks "the fix does not offer the old summary name as a fallback" "else final-cut.md" "$out"
contains "the message names playtest.md" "playtest.md" "$out"
lacks "the check's own comment describes no shim" "shim" "$(sed -n 1,8p "$chk")"

# --- the template from before catch-up is flagged -------------------------------------------------------------------------------------
[ -f "$prevtpl" ] || { echo "  fixture: $prevtpl is missing"; fails=$((fails+1)); }
grep -q 'playtest-verdict' "$prevtpl" && ! grep -q 'catch-up' "$prevtpl" || { echo "  fixture: the previous template must call playtest-verdict and not catch-up"; fails=$((fails+1)); }
fresh; put agent-kit.json '{"land": "scripts/land.sh"}'; script "$prevtpl" scripts/land.sh; run
check "the template from before catch-up" 1 "$rc"
first="$(head -n 1 <<<"$out")"
contains "no catch-up: line 1 names the land script" "scripts/land.sh" "$first"
contains "no catch-up: line 1 names catch-up" "catch-up" "$first"
contains "no catch-up: the message says to copy the current template" "templates/project/land.sh" "$out"
contains "no catch-up: the message protects a project's own script" "is the project's own script, keep it and change only this" "$out"
lacks "no catch-up: it is not the old final-cut message" "final-cut" "$out"
fresh; put agent-kit.json '{"land": "task land"}'; script "$prevtpl" scripts/land.sh; run
check "land is a task name: scripts/land.sh is read, previous template" 1 "$rc"
fresh; mkdir -p "$p/private"; echo '{"land": "private/scripts/land.sh"}' >"$p/private/agent-kit.json"; script "$prevtpl" private/scripts/land.sh; run
check "private layout, previous template" 1 "$rc"; contains "private layout, previous template: names the file under private/" "private/scripts/land.sh" "$out"
fresh; put agent-kit.json '{"land": "scripts/land.sh"}'; script "$prevtpl" scripts/land.sh
before="$(find "$p" -type f -exec shasum -a "$CHECKSUM_BITS" {} + | sort)"; run
[ "$before" = "$(find "$p" -type f -exec shasum -a "$CHECKSUM_BITS" {} + | sort)" ] || { echo "  template without catch-up: the check changed a file"; fails=$((fails+1)); }

# --- the template from before the squash landing (calls catch-up --land noff) is flagged ------------------------------------------------
noufftpl="$src/tests/fixtures/land-noff-template.sh"   # the template as it was before the squash landing: catch-up --land noff, a merge commit
grep -q 'catch-up' "$noufftpl" && grep -q 'noff' "$noufftpl" || { echo "  fixture: the noff template must call catch-up and name noff"; fails=$((fails+1)); }
fresh; put agent-kit.json '{"land": "scripts/land.sh"}'; script "$noufftpl" scripts/land.sh; run
check "the template from before the squash landing" 1 "$rc"
first="$(head -n 1 <<<"$out")"
contains "--land noff: line 1 names the land script" "scripts/land.sh" "$first"
contains "--land noff: line 1 names --land noff" "--land noff" "$first"
contains "--land noff: the message names landing-message" "landing-message" "$out"
contains "--land noff: the message says to copy the current template" "templates/project/land.sh" "$out"
contains "--land noff: the message protects a project's own script" "is the project's own script, keep it and change only this" "$out"
fresh; put agent-kit.json '{"land": "scripts/land.sh"}'; script "$prevtpl" scripts/land.sh; run
check "the template from before catch-up is still flagged, for its own reason" 1 "$rc"; contains "and says catch-up" "calls kit-bin/gates/playtest-verdict but not kit-bin/landing/catch-up" "$out"

# --- the current template passes ------------------------------------------------------------------------------------------------------------
fresh; put agent-kit.json '{"land": "scripts/land.sh"}'; script "$newtpl" scripts/land.sh; run
check "current template" 0 "$rc"; [ -z "$out" ] || { echo "  current template: a passing check printed: $out"; fails=$((fails+1)); }

# --- how the land script is found ------------------------------------------------------------------------------------------------------------
fresh; put agent-kit.json '{"land": "task land"}'; script "$oldtpl" scripts/land.sh; run
check "land is a task name: scripts/land.sh is read, old template" 1 "$rc"
fresh; put agent-kit.json '{"land": "task land"}'; script "$newtpl" scripts/land.sh; run
check "land is a task name: scripts/land.sh is read, current template" 0 "$rc"
fresh; put agent-kit.json '{"land": "tools/ship.sh"}'; script "$oldtpl" tools/ship.sh; run
check "the land key names another path: that file is read, old template" 1 "$rc"; contains "names tools/ship.sh" "tools/ship.sh" "$out"
fresh; put agent-kit.json '{"land": "tools/ship.sh"}'; script "$newtpl" tools/ship.sh; run
check "the land key names another path: that file is read, current template" 0 "$rc"
fresh; put agent-kit.json '{"land": "tools/ship.sh"}'; script "$newtpl" tools/ship.sh; script "$oldtpl" scripts/land.sh; run
check "the land key's file wins over scripts/land.sh" 0 "$rc"
# the private layout: the adapter and the scripts sit under private/
fresh; mkdir -p "$p/private"; echo '{"land": "private/scripts/land.sh"}' >"$p/private/agent-kit.json"; script "$oldtpl" private/scripts/land.sh; run
check "private layout, old template" 1 "$rc"; contains "private layout: names the file under private/" "private/scripts/land.sh" "$out"
fresh; mkdir -p "$p/private"; echo '{"land": "private/scripts/land.sh"}' >"$p/private/agent-kit.json"; script "$newtpl" private/scripts/land.sh; run
check "private layout, current template" 0 "$rc"
fresh; mkdir -p "$p/private"; echo '{"land": "task land"}' >"$p/private/agent-kit.json"; script "$oldtpl" private/scripts/land.sh; run
check "private layout, no path in the land key: private/scripts/land.sh is read" 1 "$rc"

# --- only the old script name counts ------------------------------------------------------------------------------------------------------
fresh; put agent-kit.json '{"land": "scripts/land.sh"}'; mkdir -p "$p/scripts"
printf '#!/usr/bin/env bash\n# a land script of the project'"'"'s own\nset -eu\ngit merge --no-ff "$1"\n' >"$p/scripts/land.sh"; run
check "a land script of the project's own" 0 "$rc"
printf '#!/usr/bin/env bash\n"$CLAUDE_CONFIG_DIR/kit-bin/final-cut-verdict" --rev "$1" final-cut.md\n' >"$p/scripts/land.sh"; run
check "a land script that calls the old name in its own way" 1 "$rc"
printf '#!/usr/bin/env bash\n"$CLAUDE_CONFIG_DIR/kit-bin/gates/playtest-verdict" --rev "$1" playtest.md\n' >"$p/scripts/land.sh"; run
check "a land script that calls the new verdict name but not catch-up (flagged)" 1 "$rc"; contains "no catch-up: the message names catch-up" "catch-up" "$out"
printf '#!/usr/bin/env bash\n"$CLAUDE_CONFIG_DIR/kit-bin/gates/playtest-verdict" --rev "$1" playtest.md\n"$CLAUDE_CONFIG_DIR/kit-bin/landing/catch-up" develop --land squash --item %s --message-file m.txt\n' "$ITEM_NO" >"$p/scripts/land.sh"; run
check "a land script that calls the new verdict name and catch-up" 0 "$rc"
printf '#!/usr/bin/env bash\n"$CLAUDE_CONFIG_DIR/kit-bin/landing/catch-up" develop --land noff --item %s\n' "$ITEM_NO" >"$p/scripts/land.sh"; run
check "a land script of the project's own that calls catch-up --land noff" 1 "$rc"; contains "--land noff: the message names catch-up --land noff" "catch-up --land noff" "$out"

printf '#!/usr/bin/env bash\nVERDICT_TOOL="playtest-verdict"\nCATCH_UP_TOOL="catch-up"\n"$CLAUDE_CONFIG_DIR/kit-bin/$VERDICT_TOOL" --rev "$1" playtest.md\n"$CLAUDE_CONFIG_DIR/kit-bin/$CATCH_UP_TOOL" develop --land squash --item %s --message-file m.txt\n' "$ITEM_NO" >"$p/scripts/land.sh"; run
check "a land script that joins the flat kit-bin path (before the group folders): flagged" 1 "$rc"; contains "the message names the group folder" "gates/playtest-verdict" "$out"
contains "the message offers the template copy" "If scripts/land.sh is a copy of the kit template, copy the current" "$out"
contains "the message protects a project's own script" "If scripts/land.sh is the project's own script, keep it and change only this" "$out"
for t in kit-bin/gates/playtest-verdict kit-bin/landing/catch-up kit-bin/landing/landing-message kit-bin/host/code-host; do
  contains "the message names $t" "$t" "$out"
done
# only the verdict path fixed: catch-up, landing-message and code-host are still flat, so landing still breaks
printf '#!/usr/bin/env bash\nVERDICT_TOOL="gates/playtest-verdict"\nCATCH_UP_TOOL="catch-up"\nMESSAGE_TOOL="landing-message"\nCODE_HOST_TOOL="code-host"\n"$CLAUDE_CONFIG_DIR/kit-bin/$VERDICT_TOOL" --rev "$1" playtest.md\n"$CLAUDE_CONFIG_DIR/kit-bin/$CATCH_UP_TOOL" develop --land squash --item %s --message-file m.txt\n' "$ITEM_NO" >"$p/scripts/land.sh"; run
check "only the verdict path moved to its group: the flat catch-up is flagged" 1 "$rc"
contains "it names kit-bin/catch-up as the flat path" "kit-bin/catch-up -> kit-bin/landing/catch-up" "$out"
contains "it names the project's own script" "is the project's own script, keep it and change only this" "$out"
printf '#!/usr/bin/env bash\n"$CLAUDE_CONFIG_DIR/kit-bin/gates/playtest-verdict" --rev "$1" playtest.md\n"$CLAUDE_CONFIG_DIR/kit-bin/landing/catch-up" develop --land squash --item %s --message-file m.txt\n' "$ITEM_NO" >"$p/scripts/land.sh"; run
check "every tool at its group path: not flagged" 0 "$rc"

# --- the check reads and never writes; line 2 is the changelog comment (kit/project-checks/README.md) ---------------------------------------
fresh; put agent-kit.json '{"land": "scripts/land.sh"}'; script "$oldtpl" scripts/land.sh
before="$(find "$p" -type f -exec shasum -a "$CHECKSUM_BITS" {} + | sort)"; run
[ "$before" = "$(find "$p" -type f -exec shasum -a "$CHECKSUM_BITS" {} + | sort)" ] || { echo "  the check changed a file"; fails=$((fails+1)); }
[ "$(find "$p" -type f | wc -l | tr -d ' ')" = "$WANT_FILES" ] || { echo "  the check wrote a file"; fails=$((fails+1)); }
line2="$(sed -n 2p "$chk" 2>/dev/null)"
case "$line2" in "# changelog: "?*) ;; *) echo "  line 2 of land-script-current.sh is not a '# changelog: <first words>' comment: '$line2'"; fails=$((fails+1)) ;; esac

exit "$fails"
