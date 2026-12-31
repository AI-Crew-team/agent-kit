#!/usr/bin/env bash
# The text of the /scaffold skill. SKILL.md, references/stacks.md, references/options.md, references/design-item.md,
# the docs the skill touches (stages.md, kit/README.md). Text checks only: no network, no generator
# is run, nothing is written outside a mktemp folder.
#
# The two reference tables are parsed, so their row format is fixed here:
#
#   references/stacks.md, one block per row:            references/options.md, one block per adapter:
#     ### SvelteKit (web)                                 ### GitHub (tracker)         or  (code host)
#     - key: `value`                                      - key: `value`
#   The heading is `### <Technology> (<platform>)`. Each line below it is `- <key>: ` and the value in one pair of backticks, to the
#   end of the line. A block ends at the next heading. A value holds no backtick. A list is a JSON array of strings in the backticks.
#   stacks.md keys (the answers file's keys, so the skill copies a row straight into the answers file): generator, needs (array),
#     check, test_paths (array), test_file, runtime_paths (array), preview, preview_stop, package_manager; plus package (the
#     generator's package name), recommended (yes|no) and sources (array of https links).
#     The web rows also have mutation_tool, mutation_reader, mutation_test and mutation_install; the Flutter rows none.
#   options.md keys: adapter (file|github for a tracker, git|github for a code host), about (two sentences), needs (array),
#     signed_in (the command that proves the sign-in, or none), needs_remote (yes|no), setup (yes|no).
#   options.md also has a section `## Agent wordings` with one line per tracker key: `- show: `agent: ...`` where the tracker's
#     name is written <tracker name>.
source "$(dirname "$0")/../lib/lib.sh"
readonly WANT_STACK_ROWS=7 WANT_ABOUT_SENTENCES=2 SKILL_MAX_LINES=100 ISOLATION_MAX_LINE=30
readonly SECOND_CALL=2 EXIT_USAGE=2
readonly RE_TAG_FORMAT='vX\.Y\.Z.{0,3}\(recommended\)' RE_TAG_FORMAT_DATE='release-YYYY-MM-DD\.N'
readonly PV_FAKE_SLEEP=0.05 PV_POLL=0.1 PV_POLL_TRIES=50 PV_POLLS_PER_SECOND=10 PV_CURL_TIMEOUT=2 PV_TIMEOUT_RC=124
readonly PV_STOP_SECONDS=20 PV_START_SECONDS=100 PV_SNIPPET_CHARS=200 FOREIGN_HTTP_CODE=404

sk="$src/kit/skills/scaffold"
skill="$sk/SKILL.md"
stacks="$sk/references/stacks.md"
options="$sk/references/options.md"
design="$sk/references/design-item.md"
script="$sk/scripts/scaffold.sh"
tpl="$src/kit/templates/project"
bad() { echo "  $1"; fails=$((fails+1)); }
need_file() { [ -f "$1" ] || { bad "${1#"$src"/} does not exist"; return 1; }; }

# val FILE HEADING KEY: the backticked value of `- KEY: ` under `### HEADING` (empty when absent).
val() {
  awk -v h="### $2" -v k="- $3: \`" '
    $0 == h { f = 1; next }
    /^##/ && f { exit }
    f && index($0, k) == 1 { v = substr($0, length(k) + 1); if (v ~ /`[[:space:]]*$/) { sub(/`[[:space:]]*$/, "", v); print v }; exit }' "$1"
}
# wording FILE KEY: the backticked value of `- KEY: ` under `## Agent wordings`.
wording() {
  awk -v k="- $2: \`" '
    $0 == "## Agent wordings" { f = 1; next }
    /^## / && f { exit }
    f && index($0, k) == 1 { v = substr($0, length(k) + 1); sub(/`[[:space:]]*$/, "", v); print v; exit }' "$1"
}
heads() { grep -E '^### ' "$1" | sed 's/^### //'; }
section() { awk -v h="## $2" '$0 == h {f=1; next} /^## / {f=0} f' "$1"; }   # section FILE HEADING: lines under "## HEADING"
glob_match() {   # glob_match GLOB PATH: the glob (** * ? {a,b}) matches the whole path
  perl -e 'my ($g, $f) = @ARGV; my ($re, $i, $n) = ("", 0, length $g); my ($deep_dir, $deep) = ("**/", "**");
    while ($i < $n) { my $c = substr($g, $i, 1);
      if (substr($g, $i, length $deep_dir) eq $deep_dir) { $re .= "(?:.*/)?"; $i += length $deep_dir; next }
      if (substr($g, $i, length $deep) eq $deep) { $re .= ".*"; $i += length $deep; next }
      if ($c eq "*") { $re .= "[^/]*" } elsif ($c eq "?") { $re .= "[^/]" } elsif ($c eq "{") { $re .= "(?:" }
      elsif ($c eq "}") { $re .= ")" } elsif ($c eq ",") { $re .= "|" } else { $re .= quotemeta($c) }
      $i++ }
    exit(($f =~ /^$re$/) ? 0 : 1)' "$1" "$2"
}
is_list() { jq -e 'type == "array" and length > 0 and all(type == "string" and length > 0)' >/dev/null 2>&1 <<<"$1"; }

tpl_preview="$(jq -r .preview "$tpl/agent-kit.json")"
tpl_pstop="$(jq -r .preview_stop "$tpl/agent-kit.json")"
# =====================================================================================================================
# references/stacks.md, the house rows. Three proven rows and four unproven ones.
# =====================================================================================================================
readonly ROW_VUE="Vue 3 (web)" ROW_GO="Go server (server)" ROW_SWIFT="SwiftUI Mac (desktop)"
readonly PROVEN_ROWS=("$ROW_VUE" "$ROW_GO" "$ROW_SWIFT")
readonly RE_VUE_CREATE="pnpm[[:space:]]+create[[:space:]]+vue@3([[:space:]]|\$)" RE_RUN_LINE="^Run on [0-9]+ Dec [0-9]+:" TAIL_LINES=3 PROOF_PORT=8080
readonly UNPROVEN_ROWS=('SwiftUI iOS (mobile)' 'Compose Android (mobile)' 'WinUI 3 (desktop)' 'GTK 4 (desktop)')
readonly OLD_STACK_RE='SvelteKit|Angular|Flutter|sv@'
readonly WATCH_NAMES=('Laravel' 'oxfmt' 'TypeScript 7' 'Gir.Core')
readonly WANT_WATCH_ENTRIES=4
readonly RE_WATCH_LINE='^- [^:]+: when: [^;]+; then: .+'
row_pkg()  { case "$1" in "$ROW_VUE") echo create-vue ;; "$ROW_GO") echo go ;; "$ROW_SWIFT") echo swift ;; esac; }
row_pm()   { case "$1" in "$ROW_VUE") echo pnpm ;; *) echo none ;; esac; }
row_rec()  { case "$1" in "$ROW_VUE"|"$ROW_GO"|"$ROW_SWIFT") echo yes ;; *) echo no ;; esac; }
if need_file "$stacks"; then
  want="$(printf '%s\n' "${PROVEN_ROWS[@]}" "${UNPROVEN_ROWS[@]}" | LC_ALL=C sort)"
  got="$(heads "$stacks" | LC_ALL=C sort)"
  [ "$got" = "$want" ] || bad "stacks.md rows: expected exactly the $WANT_STACK_ROWS house rows; got: $(tr '\n' ';' <<<"$got")"
  [ "$(grep -c '^### ' "$stacks")" = "$WANT_STACK_ROWS" ] || bad "stacks.md has $(grep -c '^### ' "$stacks") '### ' headings, expected $WANT_STACK_ROWS"
  for h in "${PROVEN_ROWS[@]}" "${UNPROVEN_ROWS[@]}"; do
    [ "$(grep -cxF "### $h" "$stacks")" = 1 ] || bad "stacks.md: the heading '### $h' is not there exactly once"
  done
  ! grep -Eq "$OLD_STACK_RE" <(sed -n '/^## Rows/,$p' "$stacks") || bad "stacks.md rows still name SvelteKit, Angular, Flutter or sv@"
  ! grep -Eq "$OLD_STACK_RE" <(awk '/^### /{f=1} f' "$stacks") || bad "stacks.md: text under a row still names SvelteKit, Angular, Flutter or sv@"

  for h in "${PROVEN_ROWS[@]}" "${UNPROVEN_ROWS[@]}"; do
    L="stacks.md '$h'"
    gen="$(val "$stacks" "$h" generator)"
    for k in generator check test_file preview preview_stop package_manager package recommended; do
      [ -n "$(val "$stacks" "$h" "$k")" ] || bad "$L: no '- $k: \`...\`' line"
    done
    for k in needs test_paths runtime_paths sources; do
      is_list "$(val "$stacks" "$h" "$k")" || bad "$L: '$k' is not a JSON array of strings in backticks"
    done
    [ "$(val "$stacks" "$h" recommended)" = "$(row_rec "$h")" ] || bad "$L: recommended should be '$(row_rec "$h")'"
    ! grep -Eiq 'ai-config|--ai([[:space:]=]|$)|mcp|AGENTS\.md|CLAUDE\.md' <<<"$gen" || bad "$L: the generator makes the tool write AGENTS.md or CLAUDE.md: scaffold.sh overwrites both"
    ! grep -Eq '<[^>]*>' <<<"$(sed 's/<name>//g' <<<"$gen")" || bad "$L: the generator holds a placeholder other than <name>: $gen"
    needs="$(val "$stacks" "$h" needs)"
    for cmd in "${gen%% *}" "$(val "$stacks" "$h" check | awk '{print $1}')"; do
      [ -z "$cmd" ] || jq -e --arg c "$cmd" 'index($c) != null' >/dev/null 2>&1 <<<"$needs" || bad "$L: needs does not list '$cmd', which the generator or the check runs first"
    done
    jq -e 'all(startswith("https://"))' >/dev/null 2>&1 <<<"$(val "$stacks" "$h" sources)" || bad "$L: a source is not an https link"
    tf="$(val "$stacks" "$h" test_file)"; matched=0
    while IFS= read -r g; do [ -z "$g" ] || { glob_match "$g" "$tf" && matched=1; }; done < <(jq -r '.[]?' <<<"$(val "$stacks" "$h" test_paths)" 2>/dev/null)
    [ "$matched" = 1 ] || bad "$L: test_file '$tf' matches none of test_paths"
    # a generator that is a package runner runs in the current folder (a lone '.') and asks nothing
    if grep -Eq '(^|[[:space:]])(npx|pnpm[[:space:]]+(create|dlx)|npm[[:space:]]+(create|init))([[:space:]]|$)' <<<"$gen"; then
      grep -Eq '(^|[[:space:]])\.([[:space:]]|$)' <<<"$gen" || bad "$L: a package-runner generator has no lone '.' argument: $gen"
    fi
    # the prose of the row: proven or not
    block="$(awk -v h="### $h" '$0 == h {f = 1; next} /^##/ {f = 0} f' "$stacks")"
    if [[ " ${PROVEN_ROWS[*]} " == *" $h "* ]]; then
      grep -Eq "$RE_RUN_LINE" <<<"$block" || bad "$L: no line 'Run on <d> Dec 2026:' in its prose"
      [ "$(val "$stacks" "$h" package)" = "$(row_pkg "$h")" ] || bad "$L: package should be '$(row_pkg "$h")'"
      [ "$(val "$stacks" "$h" package_manager)" = "$(row_pm "$h")" ] || bad "$L: package_manager should be '$(row_pm "$h")'"
    else
      grep -q 'Not run here' <<<"$block" || bad "$L: the prose lacks 'Not run here' (and what the first real run must confirm)"
      ! grep -Eq "$RE_RUN_LINE" <<<"$block" || bad "$L: an unproven row has a 'Run on ... Dec 2026:' line"
      [ "$(val "$stacks" "$h" recommended)" = no ] || bad "$L: an unproven row is not recommended: no"
    fi
    chk="$(val "$stacks" "$h" check)"; pv="$(val "$stacks" "$h" preview)"; ps="$(val "$stacks" "$h" preview_stop)"
    case "$h" in
      "$ROW_VUE"|"$ROW_GO")   # a real preview
        grep -Eq '&' <<<"$pv" || bad "$L: preview does not start the app in the background (no '&'): $pv"
        grep -Eq 'http://localhost:[0-9]+' <<<"$pv" || bad "$L: preview does not print the app's address (http://localhost:PORT)"
        [ "$pv" != "$tpl_preview" ] || bad "$L: preview is still the template placeholder"
        grep -Eq 'kill' <<<"$ps" || bad "$L: preview_stop does not kill the process preview started"
        [ "$ps" != "$tpl_pstop" ] || bad "$L: preview_stop is still the template placeholder" ;;
      *)
        [ "$pv" = "$tpl_preview" ] || bad "$L: preview is not the template's placeholder, byte for byte"
        [ "$ps" = "$tpl_pstop" ] || bad "$L: preview_stop is not the template's placeholder, byte for byte" ;;
    esac
    case "$h" in
      "$ROW_VUE")
        grep -Eq 'pnpm[[:space:]]+(run[[:space:]]+)?dev' <<<"$pv" || bad "$L: preview does not start the dev server (pnpm dev)"
        grep -Eq "$RE_VUE_CREATE" <<<"$gen" || bad "$L: the generator must use pnpm create vue (major 3): $gen"
        grep -Eq -- '--default([[:space:]]|$)' <<<"$gen" || { grep -q -- '--vitest' <<<"$gen" && grep -q -- '--ts' <<<"$gen"; } || bad "$L: the generator asks questions (needs --default or every feature flag): $gen"
        grep -Eq '(^|[[:space:]])\.([[:space:]]|$)' <<<"$gen" || bad "$L: pnpm create vue needs the lone '.': $gen"
        grep -Eq '^pnpm (run )?test([[:space:]]|$)|^pnpm vitest run([[:space:]]|$)' <<<"$chk" || bad "$L: check must run once and exit (pnpm test or pnpm vitest run): $chk"
        ! grep -Eq -- '--watch([[:space:]]|$)|vitest[[:space:]]*$' <<<"$chk" || bad "$L: check is the watch mode: $chk" ;;
      "$ROW_GO")
        [ "$chk" = 'go test ./...' ] || bad "$L: check should be 'go test ./...': $chk"
        jq -e 'index("golangci-lint") != null and index("go") != null' >/dev/null 2>&1 <<<"$needs" || bad "$L: needs lists neither go nor golangci-lint"
        grep -q 'go run' <<<"$pv" || bad "$L: preview does not start the server with go run" ;;
      "$ROW_SWIFT")
        [ "$chk" = 'swift test' ] || bad "$L: check should be 'swift test': $chk"
        jq -e 'index("swift") != null' >/dev/null 2>&1 <<<"$needs" || bad "$L: needs does not list swift" ;;
    esac
    # the mutation keys: Vue only
    if [ "$h" = "$ROW_VUE" ]; then
      for k in mutation_tool mutation_test mutation_install; do
        [ -n "$(val "$stacks" "$h" "$k")" ] || bad "$L: no '- $k: \`...\`' line"
      done
      [ "$(val "$stacks" "$h" mutation_reader)" = stryker ] || bad "$L: mutation_reader should be 'stryker'"
      grep -qF '@stryker-mutator/core' <<<"$(val "$stacks" "$h" mutation_install)" || bad "$L: mutation_install does not install @stryker-mutator/core"
      grep -q 'vitest-runner' <<<"$(val "$stacks" "$h" mutation_install)" || bad "$L: mutation_install lacks the Stryker vitest runner"
    else
      ! grep -qE '^- mutation_' <<<"$block" || bad "$L: has mutation fields; only the Vue row has them (mutation testing is off elsewhere)"
    fi
  done

  # the watch list
  wl="$(section "$stacks" 'Watch list')"
  [ -n "$wl" ] || bad "stacks.md has no '## Watch list' section"
  entries="$(grep -E '^- ' <<<"$wl" || true)"
  [ "$(grep -c . <<<"$entries")" = "$WANT_WATCH_ENTRIES" ] || bad "stacks.md watch list has $(grep -c . <<<"$entries") entries, expected $WANT_WATCH_ENTRIES"
  while IFS= read -r e; do
    [ -z "$e" ] || grep -Eq "$RE_WATCH_LINE" <<<"$e" || bad "stacks.md watch entry is not '- <name>: when: <condition>; then: <what to propose>': $e"
  done <<<"$entries"
  for w in "${WATCH_NAMES[@]}"; do
    [ "$(grep -ciF -- "$w" <<<"$entries")" = 1 ] || bad "stacks.md watch list: no single entry naming '$w'"
  done
fi

# the lookup section of SKILL.md names the watch list
if need_file "$skill"; then
  lk="$(section "$skill" Lookups)"
  grep -Eiq 'every run' <<<"$lk" || bad "SKILL.md Lookups: no line with 'every run'"
  grep -Eiq 'watch list' <<<"$lk" || bad "SKILL.md Lookups: does not mention the watch list"
  grep -Eiq 'researcher' <<<"$lk" || bad "SKILL.md Lookups: does not name researcher"
  grep -Ei 'every run' <<<"$lk" | grep -Eiq 'watch list|researcher' || {
    near="$(grep -Ei -B1 -A1 'every run' <<<"$lk")"
    { grep -Eiq 'watch list' <<<"$near" && grep -Eiq 'researcher' <<<"$near"; } || bad "SKILL.md Lookups: 'every run' is not on or next to a line naming the watch list and researcher"
  }
  grep -Eiq 'condition|met' <<<"$lk" || bad "SKILL.md Lookups: does not say a switch is proposed only when a condition is met"
fi

# =====================================================================================================================
# Platform server, and the proof: each proven row builds a project whose stack check passes. This uses the network and
# the real toolchains (pnpm, go, swift) on purpose; a missing tool in `needs` fails its row by name.
# =====================================================================================================================
readonly PROOF_NAME=house-proof
real_home="$HOME"
export MISE_DATA_DIR="${MISE_DATA_DIR:-$real_home/.local/share/mise}" MISE_CONFIG_DIR="${MISE_CONFIG_DIR:-$real_home/.config/mise}" MISE_CACHE_DIR="${MISE_CACHE_DIR:-$real_home/.cache/mise}"
proof_tmp="$(mktemp -d)"; proof_tmp="$(cd "$proof_tmp" && pwd -P)"
printf '[user]\n\tname = Test User\n\temail = t@example.com\n[commit]\n\tgpgsign = false\n' >"$proof_tmp/gitconfig"
moments="$(jq -c '.tracker.moments' "$tpl/agent-kit.json")"

# proof_answers ROW TARGET: the answers file for a row, built with jq from the row (SKILL.md step 3).
proof_answers() {
  local h="$1" t="$2" plat="${1##*(}"; plat="${plat%)}"
  local gen; gen="$(val "$stacks" "$h" generator)"; gen="${gen//<name>/$PROOF_NAME}"
  jq -n --arg t "$t" --arg plat "$plat" --arg gen "$gen" --arg name "$PROOF_NAME" --argjson m "$moments" \
    --arg chk "$(val "$stacks" "$h" check)" --arg tf "$(val "$stacks" "$h" test_file)" --arg pm "$(val "$stacks" "$h" package_manager)" \
    --arg pv "$(val "$stacks" "$h" preview)" --arg ps "$(val "$stacks" "$h" preview_stop)" --arg prof "$(val "$stacks" "$h" profile)" \
    --argjson needs "$(val "$stacks" "$h" needs)" --argjson tp "$(val "$stacks" "$h" test_paths)" --argjson rp "$(val "$stacks" "$h" runtime_paths)" '
    { name: $name, target: $t, goal: "A small proof that the house stack row works.", platform: $plat, package_manager: $pm, profile: $prof,
      generator: $gen, needs: $needs, check: $chk, test_paths: $tp, test_file: $tf, runtime_paths: $rp,
      preview: $pv, preview_stop: $ps, tracker: "file", writes: "auto", moments: $m, code_host: "git", account: "me",
      visibility: "private", design: "no", tag_format: "default", tag_format_text: "", mutation: "off", lookups: [] }'
}

proof_row() {   # proof_row ROW
  local h="$1" L t a files tool rc
  L="proof '$h'"; echo "  proof: running row '$h'"
  while IFS= read -r tool; do
    [ -z "$tool" ] || command -v "$tool" >/dev/null 2>&1 || bad "$L: the tool '$tool' from needs is not on PATH"
  done < <(jq -r '.[]' <<<"$(val "$stacks" "$h" needs)" 2>/dev/null)
  t="$proof_tmp/${h//[^A-Za-z0-9]/_}/$PROOF_NAME"; mkdir -p "$(dirname "$t")"
  a="$proof_tmp/$(basename "$(dirname "$t")").answers.json"; files="$proof_tmp/$(basename "$(dirname "$t")").files.json"
  proof_answers "$h" "$t" >"$a" 2>/dev/null || { bad "$L: cannot build the answers file from the row"; return; }
  (cd "$proof_tmp" && HOME="$proof_tmp/home" GIT_CONFIG_GLOBAL="$proof_tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1 bash "$script" --answers "$a" --yes --stage generate >"$a.out1" 2>&1); rc=$?
  [ "$rc" = 0 ] || { bad "$L: the generator call exited $rc: $(tail -n "$TAIL_LINES" "$a.out1" | tr '\n' ' ')"; return; }
  jq '[.generator_paths | . as $p | range(0; length) | {key: $p[.], value: "Generated line"}] | from_entries' "$t/private/scaffold-state.json" >"$files" 2>/dev/null || echo '{}' >"$files"
  (cd "$proof_tmp" && HOME="$proof_tmp/home" GIT_CONFIG_GLOBAL="$proof_tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1 bash "$script" --answers "$a" --generator-files "$files" --yes >"$a.out2" 2>&1); rc=$?
  [ "$rc" = 0 ] || { bad "$L: the create call (the stack check) exited $rc: $(tail -n "$TAIL_LINES" "$a.out2" | tr '\n' ' ')"; return; }
  [ -f "$t/$(val "$stacks" "$h" test_file)" ] || bad "$L: the created project has no $(val "$stacks" "$h" test_file)"
  (cd "$t" && HOME="$proof_tmp/home" bash -c "$(val "$stacks" "$h" check)" >"$a.out3" 2>&1); rc=$?
  [ "$rc" = 0 ] || bad "$L: the row's check run again in the project exited $rc: $(tail -n "$TAIL_LINES" "$a.out3" | tr '\n' ' ')"
}

if need_file "$stacks"; then
  mkdir -p "$proof_tmp/home"
  for h in "${PROVEN_ROWS[@]}"; do proof_row "$h"; done
fi

# platform server in the script: accepted with a trivial generator, and the help names it
if need_file "$script"; then
  srv="$proof_tmp/server-case"; mkdir -p "$srv"
  jq -n --arg t "$srv/target/demo-app" --argjson m "$moments" --arg f "$src/tests/fixtures/scaffold" --arg port "$PROOF_PORT" '{
    name: "demo-app", target: $t, goal: "A small server.", platform: "server", package_manager: "none",
    generator: ("sh " + $f + "/gen.sh"), needs: ["sh"], check: ("sh " + $f + "/check.sh"), test_paths: ["test/**"],
    test_file: "test/app.test.sh", runtime_paths: ["src/**"], preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped",
    tracker: "file", writes: "auto", moments: $m, code_host: "git", account: "me", visibility: "private", design: "no",
    tag_format: "default", tag_format_text: "", mutation: "off", lookups: [] }' >"$srv/answers.json"
  out="$(cd "$srv" && HOME="$proof_tmp/home" GIT_CONFIG_GLOBAL="$proof_tmp/gitconfig" bash "$script" --answers "$srv/answers.json" 2>&1)"; rc=$?
  check "platform server is accepted (plan only)" 0 "$rc"
  lacks "platform server is accepted (plan only)" "platform must be" "$out"
  helptext="$(bash "$script" --help 2>&1)"
  grep -Eq '^ *platform .*server' <<<"$helptext" || bad "--help does not name the platform server on the platform line"
fi


# =====================================================================================================================
# options.md: one row per shipped adapter, and the six agent: wordings equal the script's
# =====================================================================================================================
if need_file "$options"; then
  want="$(printf '%s\n' 'tracker/file' 'tracker/github' 'tracker/linear' 'tracker/jira' 'tracker/lanify' 'code host/git' 'code host/github' 'code host/gitlab' | LC_ALL=C sort)"
  got=""
  while IFS= read -r h; do
    case "$h" in
      *' (tracker)') k='tracker' ;;
      *' (code host)') k='code host' ;;
      *) bad "options.md: heading '### $h' is not '### <name> (tracker)' or '### <name> (code host)'"; continue ;;
    esac
    a="$(val "$options" "$h" adapter)"
    got="$got$k/$a"$'\n'
    L="options.md '$h' (adapter $a)"
    for key in adapter about needs signed_in needs_remote setup; do
      [ -n "$(val "$options" "$h" "$key")" ] || bad "$L: no '- $key: \`...\`' line"
    done
    is_list "$(val "$options" "$h" needs)" || bad "$L: needs is not a JSON array of strings"
    about="$(val "$options" "$h" about)"
    [ "$(grep -oE '[.!?]([[:space:]]|$)' <<<"$about" | wc -l | tr -d ' ')" = "$WANT_ABOUT_SENTENCES" ] || bad "$L: about is not two sentences: $about"
    grep -Eiq 'free|cost|paid|pay|price|nothing' <<<"$about" || bad "$L: about does not say what it costs"
    case "$k/$a" in
      tracker/file)       sin=none;           rem=no;  set=no ;;
      tracker/github)     sin='gh auth status'; rem=yes; set=yes ;;
      tracker/linear)     sin='bash <skill folder>/../../templates/project/trackers/linear.sh statuses'; rem=no; set=no ;;
      tracker/jira)       sin='bash <skill folder>/../../templates/project/trackers/jira.sh statuses'; rem=no; set=no ;;
      tracker/lanify)     sin='bash <skill folder>/../../bin/host/lanify statuses'; rem=no; set=no ;;
      'code host/git')    sin=none;           rem=no;  set=no ;;
      'code host/github') sin='gh auth status'; rem=yes; set=no ;;
      'code host/gitlab') sin='glab auth status'; rem=yes; set=no ;;
      *) bad "$L: unknown adapter"; continue ;;
    esac
    [ "$(val "$options" "$h" signed_in)" = "$sin" ] || bad "$L: signed_in should be '$sin'"
    [ "$(val "$options" "$h" needs_remote)" = "$rem" ] || bad "$L: needs_remote should be '$rem'"
    [ "$(val "$options" "$h" setup)" = "$set" ] || bad "$L: setup should be '$set'"
    case "$a" in github) jq -e 'index("gh") != null' >/dev/null 2>&1 <<<"$(val "$options" "$h" needs)" || bad "$L: needs does not list gh" ;; esac
    case "$k/$a" in 'code host/git') jq -e 'index("git") != null' >/dev/null 2>&1 <<<"$(val "$options" "$h" needs)" || bad "$L: needs does not list git" ;; esac
    case "$k/$a" in
      tracker/linear|tracker/jira|tracker/lanify)
        nd="$(val "$options" "$h" needs)"
        jq -e 'index("curl") != null and index("jq") != null' >/dev/null 2>&1 <<<"$nd" || bad "$L: needs does not list curl and jq"
        sinv="$(val "$options" "$h" signed_in)"
        # signed_in only reads, and no secret or login goes on its command line
        grep -Eq ' statuses$' <<<"$sinv" || bad "$L: signed_in is not the adapter's read-only statuses command: $sinv"
        grep -Eiq -- '(^|[[:space:]])(-u|--user|-H|--header)([[:space:]=]|$)|authorization|bearer|[A-Z_]+=|lin_api_' <<<"$sinv" && bad "$L: signed_in puts a credential or login on the command line: $sinv"
        cr="$(val "$options" "$h" credentials)"
        is_list "$cr" || bad "$L: credentials is not a JSON array of strings"
        case "$a" in
          linear) want_cr='["LINEAR_API_KEY"]' ;;
          jira)   want_cr='["JIRA_API_TOKEN","JIRA_EMAIL","JIRA_SITE"]' ;;
          lanify) want_cr='["LANIFY_TOKEN"]' ;;
        esac
        jq -e --argjson w "$want_cr" '. as $c | all($w[]; . as $x | $c | index($x) != null)' >/dev/null 2>&1 <<<"$cr" || bad "$L: credentials should name at least $want_cr: $cr" ;;
    esac
  done < <(heads "$options")
  got="$(printf '%s' "$got" | LC_ALL=C sort)"
  [ "$got" = "$want" ] || bad "options.md rows: expected one each of tracker/file, tracker/github, tracker/linear, tracker/jira, tracker/lanify, code host/git, code host/github, code host/gitlab; got: $(tr '\n' ';' <<<"$got")"

  # The five agent: lines (show, size, create_slice, new, file_bug) equal what scaffold.sh writes for a tracker
  # named 'Zorbo Tracker'. The old set_status and release_items wordings are gone from the script and from options.md: the
  # moments (agent: or owner: lines) come from the answers, and release_items is no key.
  if need_file "$script"; then
    fn="$(awk '/^agent_tracker_json\(\) \{/ {f=1} f {print} f && /^\}/ {exit}' "$script")"
    if [ -z "$fn" ]; then bad "scaffold.sh has no agent_tracker_json function to compare against"
    else
      tracker_name="Zorbo Tracker"
      eval "$fn"
      made="$(agent_tracker_json)"
      for key in show size create_slice new file_bug; do
        want_line="$(jq -r --arg k "$key" '.[$k] // empty' <<<"$made")"
        [ -n "$want_line" ] || { bad "scaffold.sh's agent_tracker_json has no '$key' wording"; continue; }
        have="$(wording "$options" "$key")"
        have="${have//'<tracker name>'/$tracker_name}"
        [ "$have" = "$want_line" ] || bad "options.md Agent wordings '$key' differs from scaffold.sh's wording (with <tracker name> for the name): expected '$want_line', got '$have'"
      done
      want_line="$(jq -r '.children // empty' <<<"$made")"
      [ -n "$want_line" ] || bad "scaffold.sh's agent_tracker_json has no 'children' wording"
      have="$(wording "$options" children)"
      [ "${have//'<tracker name>'/$tracker_name}" = "$want_line" ] || bad "options.md Agent wordings 'children' differs from scaffold.sh's wording: expected '$want_line', got '$have'"
      for key in set_status release_items; do
        [ "$(jq --arg k "$key" 'has($k)' <<<"$made")" = false ] || bad "scaffold.sh's agent_tracker_json still writes '$key' (2b drops it)"
        [ -z "$(wording "$options" "$key")" ] || bad "options.md Agent wordings still has a '$key' line (2b drops it)"
      done
    fi
  fi
fi

# =====================================================================================================================
# references/design-item.md
# =====================================================================================================================
if need_file "$design"; then
  d="$(cat "$design")"
  dl() { grep -Eiq -- "$2" <<<"$d" || bad "design-item.md: $1 (no match for /$2/)"; }
  dl "three variants" 'three variants'
  dl "variants differ in layout" 'layout'
  dl "variants differ in information hierarchy" 'hierarchy'
  dl "variants differ in the main action" 'main action'
  dl "not only in colour" 'not only[^.]*(colour|color)|(colour|color)[^.]*not (the )?only|more than (colour|color)'
  dl "the question the prototype answers" 'question'
  q="$(grep -nEi 'question' "$design" | head -n 1 | cut -d: -f1)"; v="$(grep -nEi 'three variants' "$design" | head -n 1 | cut -d: -f1)"
  { [ -n "$q" ] && [ -n "$v" ] && [ "$q" -le "$v" ]; } || bad "design-item.md: the question is not stated before the variants (first 'question' line ${q:-none}, first 'three variants' line ${v:-none})"
  dl "the winner lands as docs/design/<N>-direction.md" 'docs/design/<N>-direction\.md'
  dl "losing variants are deleted" 'los(e|ing)[^.]*(delete|remov)|(delete|remov)[^.]*los(e|ing)'
  dl "web: a ?variant= parameter on one route" '\?variant='
  grep -Eiq 'desktop' <<<"$d" && grep -Ei 'desktop' "$design" | grep -Eiq 'window|screen' || bad "design-item.md: no desktop wording (three windows or screens behind a switch)"
  grep -Ei 'mobile' "$design" | grep -Eiq 'screen' || bad "design-item.md: no mobile wording (three screens behind a switch)"
  dl "a switch for desktop and mobile" 'switch'
fi

# =====================================================================================================================
# SKILL.md: shape, isolation rule, lookup prompt, links to the references
# =====================================================================================================================
if need_file "$skill"; then
  # Shape: under 100 lines, front matter, no lint failure
  [ "$(wc -l <"$skill" | tr -d ' ')" -lt "$SKILL_MAX_LINES" ] || bad "SKILL.md has $(wc -l <"$skill" | tr -d ' ') lines; the limit is under $SKILL_MAX_LINES"
  fm="$(awk 'NR == 1 && $0 == "---" {f=1; next} f && $0 == "---" {exit} f' "$skill")"
  grep -qx 'name: scaffold' <<<"$fm" || bad "SKILL.md front matter: name is not scaffold"
  grep -qx 'disable-model-invocation: true' <<<"$fm" || bad "SKILL.md front matter: disable-model-invocation is not true"
  grep -Eq '^[[:space:]]+share: yes$' <<<"$fm" || bad "SKILL.md front matter: share is not yes"
  if command -v node >/dev/null 2>&1; then lint="$(AGENT_KIT_CHECK_LOG="${AGENT_KIT_CHECK_LOG:-/dev/null}" node "$src/kit/bin/checks/check-skill.mjs" "$sk" 2>&1)"; lrc=$?
  else lint="$(mise exec -- node "$src/kit/bin/checks/check-skill.mjs" "$sk" 2>&1)"; lrc=$?; fi
  { [ "$lrc" = 0 ] && ! grep -q '^FAIL' <<<"$lint"; } || { bad "check-skill.mjs reports a failure (exit $lrc)"; grep -E '^FAIL' <<<"$lint" | sed 's/^/    /'; }

  # the conversation is written, and it uses the references and the script
  ! grep -qi 'not written yet' "$skill" || bad "SKILL.md still says the conversation part is not written yet"
  for f in references/options.md references/stacks.md references/design-item.md scripts/scaffold.sh; do
    grep -qF "$f" "$skill" || bad "SKILL.md does not name $f"
  done
  grep -qF 'researcher' "$skill" || bad "SKILL.md does not name the researcher agent"
  # The skill may write agent: values for a tracker it reaches through MCP tools
  ! grep -qF 'Never write an `agent:` key' "$skill" || bad "SKILL.md still says 'Never write an \`agent:\` key' (the sentence must go)"
  grep -Eq "I.m not sure" "$skill" || bad "SKILL.md has no \"I'm not sure\" option for the choice questions (The conversation)"
  grep -q 'Recommended' "$skill" || bad "SKILL.md has no 'Recommended: <letter>, because <reason>' line (The conversation)"

  # The isolation rule, near the top
  para="$(awk -v RS='' '/[Aa]nother project/ { print; exit }' "$skill")"
  if [ -z "$para" ]; then bad "SKILL.md never says 'another project' (the isolation rule)"
  else
    for w in 'never' 'open' 'list' 'search' 'cop(y|ies)' 'subagent'; do
      grep -Eiq "$w" <<<"$para" || bad "SKILL.md isolation paragraph lacks /$w/ (never opens, lists, searches or copies another project; never asks a subagent to)"
    done
    for w in 'answers' 'kit' 'lookup'; do
      grep -Eiq "$w" <<<"$para" || bad "SKILL.md isolation paragraph lacks /$w/ (built only from the answers, the kit's files and the fixed fields of lookup reports)"
    done
    ln="$(grep -nEi 'another project' "$skill" | head -n 1 | cut -d: -f1)"
    [ "$ln" -le "$ISOLATION_MAX_LINE" ] || bad "SKILL.md: the isolation rule is on line $ln, not near the top (line $ISOLATION_MAX_LINE or earlier)"
  fi
  # The lookup prompt says there is no project to read and no lockfile (SKILL.md or a reference)
  found=0
  for f in "$skill" "$sk"/references/*.md; do
    [ -f "$f" ] || continue
    grep -Eiq 'no project to read' "$f" && grep -Eiq 'no lockfile' "$f" && found=1
  done
  [ "$found" = 1 ] || bad "no file of the skill says, for the lookup prompt, 'no project to read' and 'no lockfile'"
fi

# =====================================================================================================================
# The docs
# =====================================================================================================================
st="$src/kit/docs/stages.md"
if need_file "$st"; then
  sec="$(section "$st" 'What a project adds')"
  grep -qF '`/scaffold` starts a new project or adapts an existing one.' <<<"$sec" ||
    bad "stages.md 'What a project adds' lacks the sentence: \`/scaffold\` starts a new project or adapts an existing one."
  ! grep -qiF 'starts only new projects' <<<"$sec" || bad "stages.md 'What a project adds' still says /scaffold starts only new projects"
  ! grep -qF 'an existing project adds these by hand' <<<"$sec" || bad "stages.md 'What a project adds' still says an existing project adds these by hand"
fi

# =====================================================================================================================
# Guards from "Gotchas for part 3": the skill folder's own text
# =====================================================================================================================
# a backticked scripts/, references/ or templates/ path (outside a fenced block) names a file in the skill folder
for f in "$sk"/SKILL.md "$sk"/references/*.md; do
  [ -f "$f" ] || continue
  while IFS= read -r p; do
    case "$p" in *[\<\>\*\{\}\$]*) continue ;; esac
    [ -e "$sk/$p" ] || [ -e "$(dirname "$f")/$p" ] || bad "${f#"$src"/}: backticked path '$p' does not exist in the skill folder (the project's own paths go in a fenced block)"
  done < <(awk '/^```/ {f = !f; next} !f' "$f" | grep -oE '`(scripts|references|templates)/[^`[:space:]]+`' | tr -d '`' | sort -u)
done
# a kit/, kit-docs/ or kit-bin/ path in the skill must exist
while IFS= read -r tok; do
  case "$tok" in kit-docs/*) t="docs/${tok#kit-docs/}" ;; kit-bin/*) t="bin/${tok#kit-bin/}" ;; *) t="${tok#kit/}" ;; esac
  [ -e "$src/kit/$t" ] || bad "the skill folder names '$tok', which the kit does not have"
done < <(grep -rhoIE '(^|[^A-Za-z0-9_.$-])kit(-docs|-bin)?/[A-Za-z0-9_][A-Za-z0-9._/-]*[A-Za-z0-9_]' "$sk" 2>/dev/null | grep -oE 'kit(-docs|-bin)?/[A-Za-z0-9_][A-Za-z0-9._/-]*[A-Za-z0-9_]' | sort -u)
# the banned phrases of tests/delivery/one-path.test.sh (its pattern is read from there) and tests/tracker/contract-docs.test.sh
pat="$(sed -n "s/^pat='\(.*\)'\$/\1/p" "$src/tests/delivery/one-path.test.sh" | head -n 1)"
if [ -z "$pat" ]; then bad "tests/delivery/one-path.test.sh has no pat='...' line to read"
else
  hits="$(grep -rnIiE -- "$pat" "$sk" | cut -c1-140 || true)"
  [ -z "$hits" ] || { bad "the skill folder uses a phrase tests/delivery/one-path.test.sh bans:"; sed 's/^/    /' <<<"$hits"; }
fi
for w in 'item number' 'lone issue' 'issue branch'; do
  hits="$(grep -rniIF -- "$w" "$sk" | cut -c1-140 || true)"
  [ -z "$hits" ] || { bad "the skill folder says '$w' (tests/tracker/contract-docs.test.sh bans it):"; sed 's/^/    /' <<<"$hits"; }
done

# =====================================================================================================================
# What a web row and the skill text must hold. The words are chosen here.
# =====================================================================================================================
# line_has FILE REGEX...: succeeds when one line of FILE matches every regex (case-insensitive, extended).
line_has() {
  local f="$1" r data; shift
  data="$(cat "$f")"
  for r in "$@"; do data="$(grep -Ei -- "$r" <<<"$data")" || return 1; done
  [ -n "$data" ]
}

# --- a web row's preview and preview_stop must not touch a process the preview did not start --------------------
# Each web row runs on a spare port, in a temp project folder, with a fake npm, npx and sleep first on PATH. Every process
# started here is started by this test and is stopped by its PID; nothing is ever stopped by port or by name.
pv_tmp="$(mktemp -d)"
pv_pids=""
pv_cleanup() {
  local p
  for p in $pv_pids; do
    if ps -o command= -p "$p" 2>/dev/null | grep -q 'pv-server\.pl'; then kill "$p" 2>/dev/null; fi
  done
  rm -rf "$pv_tmp" "${proof_tmp:-}"
}
trap pv_cleanup EXIT
pv_fake="$pv_tmp/fake"; pv_proj="$pv_tmp/proj"; pv_out="$pv_tmp/out"
mkdir -p "$pv_fake"
cat >"$pv_fake/pv-server.pl" <<'PERL'
use strict; use IO::Socket::INET;
my ($port, $code) = @ARGV;
$| = 1;
my $s = IO::Socket::INET->new(Listen => 5, LocalAddr => '127.0.0.1', LocalPort => $port, ReuseAddr => 1) or die "listen: $!";
while (my $c = $s->accept) {
  eval { local $SIG{ALRM} = sub { die "t\n" }; alarm 2; my $l = <$c>; alarm 0; };
  print $c "HTTP/1.0 $code X\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
  close $c;
}
PERL
cat >"$pv_fake/npm" <<'SH'
#!/bin/bash
# the fake dev server: FAKE_MODE=serve answers 200 on the --port it is given, hang never listens, anything else exits 1
port=""; prev=""
for a in "$@"; do
  [ "$prev" = "--port" ] && port="$a"
  case "$a" in --port=*) port="${a#--port=}" ;; esac
  prev="$a"
done
port="${port:-${PORT:-}}"
case "${FAKE_MODE:-}" in
  serve) echo "$$" >"$FAKE_DIR/server.pid"; exec perl "$FAKE_DIR/pv-server.pl" "${port:-0}" 200 ;;
  hang) exec /bin/sleep 8 ;;
  *) exit 1 ;;
esac
SH
cp "$pv_fake/npm" "$pv_fake/npx"; cp "$pv_fake/npm" "$pv_fake/pnpm"; cp "$pv_fake/npm" "$pv_fake/go"
printf '#!/bin/bash\nexec /bin/sleep %s\n' "$PV_FAKE_SLEEP" >"$pv_fake/sleep"
chmod +x "$pv_fake/npm" "$pv_fake/npx" "$pv_fake/pnpm" "$pv_fake/go" "$pv_fake/sleep"

pv_port() { perl -MIO::Socket::INET -e 'my $s = IO::Socket::INET->new(Listen => 1, LocalAddr => "127.0.0.1", LocalPort => 0) or die; print $s->sockport'; }
pv_up() { curl -s -o /dev/null --max-time "$PV_CURL_TIMEOUT" "http://127.0.0.1:$1" 2>/dev/null; }
pv_listen() {   # pv_listen PORT CODE: a listener this test owns; its PID is in $lpid
  perl "$pv_fake/pv-server.pl" "$1" "$2" >/dev/null 2>&1 </dev/null &
  lpid=$!; pv_pids="$pv_pids $lpid"
  local n=0
  until pv_up "$1"; do n=$((n+1)); [ "$n" -gt "$PV_POLL_TRIES" ] && return 1; /bin/sleep "$PV_POLL"; done
  return 0
}
pv_unlisten() {   # pv_unlisten PORT: stops the listener of pv_listen by its PID and waits until the port is free
  kill "$lpid" 2>/dev/null; wait "$lpid" 2>/dev/null
  local n=0
  while pv_up "$1"; do n=$((n+1)); [ "$n" -gt "$PV_POLL_TRIES" ] && return 1; /bin/sleep "$PV_POLL"; done
  return 0
}
pv_fresh() { rm -rf "$pv_proj" "$pv_fake/server.pid"; mkdir -p "$pv_proj/private"; }
pv_in() { ( cd "$pv_proj" && PATH="$pv_fake:$PATH" FAKE_DIR="$pv_fake" FAKE_MODE="$1" exec bash -c "$2" ); }
pv_run() {   # pv_run SECONDS MODE COMMAND: runs it in the project folder; $pv_rc is its exit code ($PV_TIMEOUT_RC: it ran out of time)
  local secs="$1" p n=0
  pv_in "$2" "$3" >"$pv_out" 2>&1 </dev/null &
  p=$!
  while kill -0 "$p" 2>/dev/null; do
    n=$((n+1)); [ "$n" -gt $((secs * PV_POLLS_PER_SECOND)) ] && break
    /bin/sleep "$PV_POLL"
  done
  if kill -0 "$p" 2>/dev/null; then kill "$p" 2>/dev/null; wait "$p" 2>/dev/null; pv_rc=$PV_TIMEOUT_RC
  else wait "$p"; pv_rc=$?; fi
}

pv_row() {   # pv_row HEADING
  local h="$1" L prev stop port spare prev_r stop_r spid n
  L="stacks.md '$h' preview safety"
  prev="$(val "$stacks" "$h" preview)"; stop="$(val "$stacks" "$h" preview_stop)"
  port="$(grep -oE 'localhost:[0-9]+' <<<"$prev" | head -n 1 | cut -d: -f2)"
  if [ -z "$prev" ] || [ -z "$stop" ] || [ -z "$port" ]; then bad "$L: no preview, preview_stop or http://localhost:PORT to run"; return; fi
  # static: the stop command ends the PID that preview recorded, never whatever holds a port or matches a name
  grep -Eq 'lsof|pkill|killall|pgrep|fuser' <<<"$stop" && bad "$L: preview_stop finds its target by port or by name (lsof, pkill, killall, pgrep or fuser); it must stop the PID preview recorded"
  grep -Eq 'kill' <<<"$stop" || bad "$L: preview_stop does not kill anything"
  { grep -qF -- '$!' <<<"$prev" || grep -qF 'BASHPID' <<<"$prev"; } || bad "$L: preview does not record the PID it started (no \$! or \$BASHPID)"
  spare="$(pv_port)"
  [ -n "$spare" ] || { bad "$L: test setup: no spare port"; return; }
  prev_r="$(sed -E "s/$port/$spare/g; s/seq 1 [0-9]+/seq 1 4/g" <<<"$prev")"
  stop_r="$(sed -E "s/$port/$spare/g" <<<"$stop")"

  # nothing started and nothing listening: preview_stop ends, killing nothing
  pv_fresh; pv_run "$PV_STOP_SECONDS" none "$stop_r"
  [ "$pv_rc" != "$PV_TIMEOUT_RC" ] || bad "$L: preview_stop with nothing started did not finish within $PV_STOP_SECONDS s"

  # nothing started, a foreign listener (it answers $FOREIGN_HTTP_CODE) holds the port: preview_stop must leave it alone
  pv_fresh
  if pv_listen "$spare" "$FOREIGN_HTTP_CODE"; then
    pv_run "$PV_STOP_SECONDS" none "$stop_r"
    kill -0 "$lpid" 2>/dev/null || bad "$L: preview_stop killed the listener on port $spare, which preview never started"
    pv_unlisten "$spare" || bad "$L: test cleanup: the listener on $spare did not stop"
  else bad "$L: test setup: the listener on $spare did not come up"; fi

  # the server comes up: preview exits 0, prints the address and records the PID; preview_stop stops that PID
  pv_fresh; pv_run "$PV_START_SECONDS" serve "$prev_r"
  [ "$pv_rc" = 0 ] || bad "$L: preview exited $pv_rc with a server that answers: $(head -c "$PV_SNIPPET_CHARS" "$pv_out" | tr '\n' ' ')"
  grep -qF "http://localhost:$spare" "$pv_out" || bad "$L: preview did not print http://localhost:$spare"
  spid="$(cat "$pv_fake/server.pid" 2>/dev/null)"
  if [ -z "$spid" ]; then bad "$L: the fake server never started"
  else
    pv_pids="$pv_pids $spid"
    grep -rqw -- "$spid" "$pv_proj" 2>/dev/null || bad "$L: preview records no PID: no file in the project folder holds the server's PID $spid"
    pv_run "$PV_STOP_SECONDS" none "$stop_r"
    n=0; while kill -0 "$spid" 2>/dev/null; do n=$((n+1)); [ "$n" -gt "$PV_POLL_TRIES" ] && break; /bin/sleep "$PV_POLL"; done
    ! kill -0 "$spid" 2>/dev/null || bad "$L: preview_stop did not stop the server preview started (PID $spid)"
  fi

  # the server never comes up (it stays alive without listening, or it exits): preview exits non-zero
  for mode in hang die; do
    pv_fresh; pv_run "$PV_START_SECONDS" "$mode" "$prev_r"
    [ "$pv_rc" != "$PV_TIMEOUT_RC" ] || bad "$L: preview did not finish within $PV_START_SECONDS s when the server ($mode) never listens"
    [ "$pv_rc" != 0 ] || bad "$L: preview exits 0 and prints its address though the server ($mode) never came up"
  done

  # a foreign listener (404) holds the port and the server cannot start: preview fails, and neither command touches the listener
  pv_fresh
  if pv_listen "$spare" "$FOREIGN_HTTP_CODE"; then
    pv_run "$PV_START_SECONDS" hang "$prev_r"
    [ "$pv_rc" != 0 ] || bad "$L: preview exits 0 with another listener on the port and no server of its own"
    pv_run "$PV_STOP_SECONDS" none "$stop_r"
    kill -0 "$lpid" 2>/dev/null || bad "$L: preview or preview_stop killed the listener on port $spare, which preview never started"
    pv_unlisten "$spare" || bad "$L: test cleanup: the listener on $spare did not stop"
  else bad "$L: test setup: the listener on $spare did not come up"; fi
}

if need_file "$stacks"; then
  command -v perl >/dev/null 2>&1 && command -v curl >/dev/null 2>&1 || bad "preview safety tests need perl and curl"
  while IFS= read -r h; do pv_row "$h"; done < <(heads "$stacks" | grep -F '(web)')
fi

# --- the skill text ---------------------------------------------------------------------
if need_file "$skill"; then
  # One line for each script exit, with these words
  line_has "$skill" 'call 1' 'exit 1' 'gone' 'corrected lookup' 'new run' ||
    bad "SKILL.md: no line for exit 1 of call 1 with the words: call 1, exit 1, gone, corrected lookup, new run (the folder is gone)"
  ! line_has "$skill" 'call 1' 'in place' ||
    bad "SKILL.md: a line says the folder stays 'in place' after call 1; the script removes or empties it when the generator fails"
  line_has "$skill" "call $SECOND_CALL" 'exit 1' 'stack check' 'stored answers' 'removed first' 'what is removed' 'yes' ||
    bad "SKILL.md: no line for exit 1 of call 2 with the words: call 2, exit 1, stack check, stored answers, removed first, what is removed, yes"
  line_has "$skill" "exit $EXIT_USAGE" 'refusal' 'nothing changed' 'show the message' ||
    bad "SKILL.md: no line for exit 2 with the words: exit 2, refusal, nothing changed, show the message"
  line_has "$skill" '(push failed|failed push)' 'create-remote' 'remote stays' 'link' 'rerun pushes' ||
    bad "SKILL.md: no line for a failed push with the words: push failed (or failed push), create-remote, remote stays, link, rerun pushes"

  # Outward yeses only when needed; a no gets what breaks and the command for later; items after the setup
  line_has "$skill" 'ask' 'only when' 'plain git' 'file tracker' ||
    bad "SKILL.md: no line saying the outward yeses are asked only when the code host or tracker needs them (words: ask, only when, plain git, file tracker)"
  for fl in '--create-remote' '--tracker-setup'; do
    line_has "$skill" 'breaks' 'exact command' 'later' "$fl" ||
      bad "SKILL.md: no line for a no to $fl with the words: breaks, exact command, later, $fl"
  done
  line_has "$skill" 'only after the tracker setup' ||
    bad "SKILL.md: no line saying the items are filed 'only after the tracker setup'"

  # The order of the first items; no line says the design item comes first
  line_has "$skill" 'must.*pick the visual direction.*set up deploy and smoke checks' ||
    bad "SKILL.md: no line with the first items in order: must-do items, 'pick the visual direction', 'set up deploy and smoke checks'"
  hits="$(grep -Ei 'design-item|visual direction|design item' "$skill" | grep -Ei 'item first|first item([^s]|$)|comes first' || true)"
  [ -z "$hits" ] || { bad "SKILL.md says the design item comes first (it follows the must-do items):"; cut -c1-160 <<<"$hits" | sed 's/^/    /'; }

  # note 1: the tag format; /release derives vX.Y.Z from the commits (kit-bin/landing/next-version), so it is the recommended format;
  # release-YYYY-MM-DD.N stays valid, and so does the person's own
  line_has "$skill" "$RE_TAG_FORMAT" 'their own' ||
    bad "SKILL.md: the tag format line lacks 'vX.Y.Z' followed by (recommended), or the person's own format"
  line_has "$skill" "$RE_TAG_FORMAT" "$RE_TAG_FORMAT_DATE" ||
    bad "SKILL.md: the tag format line lacks 'release-YYYY-MM-DD.N' as the other kept format"
  hits="$(grep -F 'no rule for choosing a version number' "$skill" || true)"
  [ -z "$hits" ] || { bad "SKILL.md still says /release has no rule for choosing a version number (it has one):"; cut -c1-160 <<<"$hits" | sed 's/^/    /'; }

  # note 1: something else is platform other; note 2: the playback is read back from the stored answers file
  line_has "$skill" 'something else' 'platform' '`other`' ||
    bad "SKILL.md: nothing says 'something else' becomes platform \`other\` in the answers file (words: something else, platform, \`other\`)"
  line_has "$skill" 'playback' 'stored answers file' '(read back|shown from)' ||
    bad "SKILL.md: nothing says the playback is read back from the stored answers file (words: playback, stored answers file, read back or shown from)"
fi
if need_file "$design"; then
  # design-item.md agrees with SKILL.md
  hits="$(grep -Ei 'item first|first item([^s]|$)|comes first' "$design" || true)"
  [ -z "$hits" ] || { bad "design-item.md says the design item comes first (it follows the must-do items):"; cut -c1-160 <<<"$hits" | sed 's/^/    /'; }
  line_has "$design" 'after' 'must-do' 'deploy and smoke' ||
    bad "design-item.md: no line placing the item after the must-do items and before 'set up deploy and smoke checks' (words: after, must-do, deploy and smoke)"
  # note 3: no aphorism
  ! grep -qF 'A prototype with no question is decoration' "$design" || bad "design-item.md still has the line 'A prototype with no question is decoration.'"
fi

[ "$fails" -eq 0 ] || exit 1
exit 0
