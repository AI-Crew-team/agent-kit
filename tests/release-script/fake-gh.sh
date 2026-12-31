#!/usr/bin/env bash
# Stand-in `gh` for the release suites. It never reaches the network and fails loudly on a call it does not know.
#
# INTERFACE, for whoever writes bin/release. Every run, workflow, variable and release command takes
# `-R AI-Crew-team/agent-kit` (or --repo); `gh api` takes the repository in the path. Options may come in any order.
# `--json FIELDS` with `--jq`/`-q` works as in gh, and only with the fields real gh has for that command.
#   auth status
#   api repos/R                                   (.permissions.admin)
#   api repos/R/actions/variables/LINUX_PACKAGES  | variable get LINUX_PACKAGES | variable list
#   api repos/R/actions/runs[?q] | .../workflows/FILE/runs[?q] | .../runs/ID | .../runs/ID/jobs
#   api repos/R/releases | .../releases/latest | .../releases/tags/TAG (published only, as GitHub) | .../releases/ID
#   api repos/R/releases/assets/ID                (the file's bytes)
#   api repos/R/actions/workflows/FILE/dispatches -f ref=main -f inputs[version]=.. -f inputs[from]=..
#   workflow run FILE [--ref main] [-f version=.. -f from=..]      (prints nothing)
#   run list [--workflow FILE] [--event E] [--branch B] [--commit SHA] [--status S] [--limit N] --json ...
#   run view ID --json ...           run download ID [-n linux-release] [-D DIR]
#   release view [TAG] --json ...    release list [--limit N] --json ...   (30 entries without --limit, as gh)
#   release create TAG [--verify-tag] [--draft] [--latest] --title T --notes-file F [FILE...]
#   release upload TAG FILE... [--clobber]
#   release edit TAG [--draft=false] [--latest] [--tag TAG --verify-tag] [--title T] [--notes-file F]
#     (as gh, edit looks for the tag only when --tag is given; publishing needs both)
#   release download TAG [-p PATTERN] [-D DIR | -O FILE] [--clobber]
# Polling: a run advances one state each time it is returned, so the script must read it again. Waits are counted in polls,
# not in clock time: the suites' `sleep` returns at once.
#
# The state is $FAKE_GH_DIR/state.json (the suites edit it with jq). Every call is a line of $FAKE_GH_DIR/calls.log,
# `gh WORDS | ARGV`, so the command reads first wherever its options stood. What must never happen is a line of
# $FAKE_GH_DIR/violations.log.
set -uo pipefail
readonly REPO=AI-Crew-team/agent-kit
readonly WEB="https://github.com/$REPO"
readonly PREFIX="repos/$REPO"
readonly STATE="$FAKE_GH_DIR/state.json" CALLS="$FAKE_GH_DIR/calls.log" VIOLATIONS="$FAKE_GH_DIR/violations.log"
readonly ASSETS="$FAKE_GH_DIR/assets" ARTIFACT="$FAKE_GH_DIR/artifact"
readonly ARTIFACT_NAME=linux-release VARIABLE=LINUX_PACKAGES FORBIDDEN=403 MAIN=main
readonly ZIP_SUFFIX=-windows.zip SUM_SUFFIX=.sha256 SHA_BITS=256 TWO_WORDS=2
readonly EXIT_ERROR=1 EXIT_AUTH=4 EXIT_UNKNOWN=97
readonly DEFAULT_LIST_LIMIT=30
readonly ARGV="$*"

append() { printf '%s' "$2" | tr '\n' ' ' >>"$1"; echo >>"$1"; }
violation() { append "$VIOLATIONS" "$1"; }
die() { echo "$1" >&2; exit "${2:-$EXIT_ERROR}"; }
unknown() {
  violation "unknown call: gh $ARGV"
  die "fake gh: unknown call: gh $ARGV (see the interface at the top of tests/release-script/fake-gh.sh)" "$EXIT_UNKNOWN"
}
st() { local f="$1"; shift; jq "$@" "$f" "$STATE" >"$STATE.new" && mv "$STATE.new" "$STATE"; }
sg() { local f="$1"; shift; jq -r "$@" "$f" "$STATE"; }
sha() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a "$SHA_BITS" "$1"; fi | cut -d' ' -f1; }

words=(); fields=()
o_repo="" o_json="" o_jq="" o_ref="" o_workflow="" o_event="" o_branch="" o_commit="" o_status="" o_limit=""
o_tag="" o_name="" o_dir="" o_title="" o_notes_file="" o_notes="" o_pattern="" o_output="" o_method=""
f_draft="" f_latest="" f_verify="" f_clobber="" f_nodrafts="" f_nopre=""
option() {   # option NAME VALUE
  case "$1" in
    -R|--repo) o_repo="$2" ;;
    --json) o_json="$2" ;;
    --jq|-q) o_jq="$2" ;;
    --ref|-r) o_ref="$2" ;;
    -f|-F|--field|--raw-field) fields[${#fields[@]}]="$2" ;;
    -w|--workflow) o_workflow="$2" ;;
    -e|--event) o_event="$2" ;;
    -b|--branch) o_branch="$2" ;;
    -c|--commit) o_commit="$2" ;;
    -s|--status) o_status="$2" ;;
    -L|--limit) o_limit="$2" ;;
    -n|--name) o_name="$2" ;;
    -D|--dir) o_dir="$2" ;;
    -t|--title) o_title="$2" ;;
    --notes-file) o_notes_file="$2" ;;
    --notes) o_notes="$2" ;;
    --tag) o_tag="$2" ;;
    -p|--pattern) o_pattern="$2" ;;
    -O|--output) o_output="$2" ;;
    -X|--method) o_method="$2" ;;
    -H|--header|--hostname) ;;
    *) unknown ;;
  esac
}
while [ $# -gt 0 ]; do
  value=true; name="$1"
  case "$1" in
    --*=*) name="${1%%=*}"; value="${1#*=}" ;;
  esac
  case "$name" in
    --draft|-d) f_draft="$value" ;;
    --latest) f_latest="$value" ;;
    --verify-tag) f_verify="$value" ;;
    --clobber) f_clobber="$value" ;;
    --exclude-drafts) f_nodrafts="$value" ;;
    --exclude-pre-releases) f_nopre="$value" ;;
    --paginate|--slurp|--failed|--all) ;;
    -) words[${#words[@]}]="$1" ;;
    -*)
      if [ "$name" != "$1" ]; then option "$name" "$value"
      else [ $# -ge "$TWO_WORDS" ] || unknown; option "$1" "$2"; shift; fi ;;
    *) words[${#words[@]}]="$1" ;;
  esac
  shift
done
[ "${#words[@]}" -gt 0 ] || unknown
# the words without the repository, for the hooks
said="${words[*]}"
# words by position, empty when not given
set -- "${words[@]}"
w1="${1:-}" w2="${2:-}" w3="${3:-}"
if [ $# -ge "$TWO_WORDS" ]; then shift "$TWO_WORDS"; else set --; fi
[ $# -eq 0 ] || shift
rest_files=("$@")

line="$said | $ARGV"
append "$CALLS" "gh $line"
st '.gh_calls += 1'

emit() {   # emit JSON
  if [ -n "$o_jq" ]; then printf '%s' "$1" | jq -rc "[$o_jq] | .[] | if . == null then \"\" else . end"
  else printf '%s\n' "$1"; fi
}
select_fields() {   # select_fields JSON ALLOWED-FIELDS: the --json fields of an object or of a list of objects
  [ -n "$o_json" ] || unknown
  printf '%s' "$1" | jq -c --arg wanted "$o_json" --arg allowed "$2" '
    ($wanted | split(",")) as $w | ($allowed | split(",")) as $a |
    if ($w - $a | length) > 0 then error("unknown JSON field: \($w - $a | join(","))") else . end |
    def pick: . as $o | reduce $w[] as $k ({}; .[$k] = $o[$k]);
    if type == "array" then map(pick) else pick end'
}
show() { local j; j="$(select_fields "$1" "$2")" || exit "$EXIT_ERROR"; emit "$j"; }
readonly LIST_FIELDS=databaseId,number,workflowName,name,event,headBranch,headSha,status,conclusion,displayTitle,url,createdAt,workflowDatabaseId,attempt
readonly VIEW_FIELDS="$LIST_FIELDS,jobs"
readonly RELEASE_VIEW_FIELDS=tagName,name,isDraft,isPrerelease,body,url,assets,databaseId,id,publishedAt
readonly RELEASE_LIST_FIELDS=tagName,name,isDraft,isPrerelease,isLatest,publishedAt

# read_runs ID WORKFLOW EVENT BRANCH COMMIT STATUS: the matching runs, newest first, each moved one state on. Prints
# a list of {cli, rest}. An empty argument matches anything.
read_runs() {
  local answer
  answer="$(jq -c --arg id "$1" --arg wf "$2" --arg ev "$3" --arg br "$4" --arg co "$5" --arg status "$6" --arg web "$WEB" '
    def now: .seq[[.pos, (.seq | length) - 1] | min];
    def matches:
      ($id == "" or (.id | tostring) == $id) and ($wf == "" or .workflow == $wf or .workflow == $wf + ".yml")
      and ($ev == "" or .event == $ev) and ($br == "" or .headBranch == $br) and ($co == "" or .headSha == $co)
      and ($status == "" or (now | index($status)) != null);
    def views:
      now as [$s, $c] | . as $r | "\($web)/actions/runs/\(.id)" as $url | (.workflow | rtrimstr(".yml")) as $n |
      [.jobs | to_entries[] | {name: .value.name, status: (if $s == "completed" then "completed" else $s end),
        conclusion: (if $s == "completed" then .value.conclusion else "" end), databaseId: .key, id: .key,
        url: "\($url)/job/\($r.id)\(.key)", html_url: "\($url)/job/\($r.id)\(.key)"}] as $jobs |
      {cli: {databaseId: .id, number: .id, workflowName: $n, name: $n, event, headBranch, headSha, status: $s,
          conclusion: $c, displayTitle, url: $url, jobs: $jobs, createdAt, workflowDatabaseId: .id, attempt: 1},
       rest: {id, run_number: .id, name: $n, path: ".github/workflows/\(.workflow)", event, head_branch: .headBranch,
          head_sha: .headSha, status: $s, conclusion: (if $c == "" then null else $c end),
          display_title: .displayTitle, html_url: $url, created_at: .createdAt}};
    {found: ([.runs[] | select(matches and (.hidden // 0) == 0) | views] | sort_by(- .cli.databaseId)),
     state: (.runs |= map(if matches then (if (.hidden // 0) > 0 then .hidden -= 1 else .pos += 1 end) else . end))}
  ' "$STATE")" || exit "$EXIT_ERROR"
  printf '%s' "$answer" | jq '.state' >"$STATE.new" && mv "$STATE.new" "$STATE"
  printf '%s' "$answer" | jq -c '.found'
}
one_run() {   # one_run ID: {cli, rest} of the run
  local found
  found="$(read_runs "$1" "" "" "" "" "")" || exit "$EXIT_ERROR"
  printf '%s' "$found" | jq -ce '.[0] // empty' || die "could not find any run with ID $1 (HTTP 404)"
}

field() {   # field KEY: the value of -f KEY=VALUE
  local item
  for item in ${fields[@]+"${fields[@]}"}; do
    case "$item" in "$1="*) printf '%s' "${item#*=}"; return 0 ;; esac
  done
}
dispatch() {   # dispatch WORKFLOW REF VERSION FROM
  local wf="$1" title head
  [ "$(sg '.dispatch | has($w)' --arg w "$wf")" = true ] || unknown
  [ "$2" = "$MAIN" ] || violation "dispatch on ref $2"
  head="$(git --git-dir "$(sg .origin)" rev-parse "refs/heads/$MAIN")"
  title="${wf%.yml}"
  if [ "$wf" = published.yml ]; then
    [ -n "$3" ] && [ -n "$4" ] || die "published.yml needs the inputs version and from (HTTP 422)"
    title="published $3 $4"
    append "$CALLS" "dispatched $title"
  else
    append "$CALLS" "dispatched $wf"
  fi
  st '.next_run += 1 | (.dispatch[$key] // .dispatch[$w]) as $plan |
    .runs += [{id: .next_run, workflow: $w, event: "workflow_dispatch", headBranch: $ref, headSha: $head,
      displayTitle: $title, seq: $plan.seq, pos: 0, jobs: $plan.jobs, hidden: .hide_new,
      createdAt: "2030-01-01T00:00:00Z"}]' \
    --arg w "$wf" --arg key "$wf $4" --arg ref "$2" --arg head "$head" --arg title "$title"
}

has_release() { [ "$(sg '[.releases[] | select(.tag == $t)] | length > 0' --arg t "$1")" = true ]; }
need_release() { has_release "$1" || die "release not found (HTTP 404)"; }
latest_tag() { sg 'first(.releases[] | select(.latest and (.draft | not)) | .tag) // ""'; }
release_views() {   # release_views TAG|"": {cli, rest} of that release, or a list of all
  jq -c --arg t "$1" --arg web "$WEB" --arg repo "$REPO" '
    def views:
      . as $r | "\($web)/releases/tag/\(.tag)" as $url | (.tag | contains("-")) as $pre |
      (if .draft then null else "2030-01-01T00:00:00Z" end) as $at |
      [.assets[] | {name, digest, size, state: "uploaded", id,
        down: "\($web)/releases/download/\($r.tag)/\(.name)",
        api: "https://api.github.com/repos/\($repo)/releases/assets/\(.id)"}] as $f |
      {cli: {tagName: .tag, name: .title, isDraft: .draft, isPrerelease: $pre, body: .notes, url: $url,
          assets: [$f[] | {name, digest, size, state, id: (.id | tostring), url: .down, apiUrl: .api}],
          databaseId: .id, id: (.id | tostring), publishedAt: $at, isLatest: (.latest == true)},
       rest: {id, tag_name: .tag, name: .title, draft: .draft, prerelease: $pre, body: .notes, html_url: $url,
          assets: [$f[] | {name, digest, size, state, id, url: .api, browser_download_url: .down}], published_at: $at}};
    if $t == "" then [.releases[] | views] else first(.releases[] | select(.tag == $t) | views) end' "$STATE"
}
check_tag() {
  [ "$f_verify" = true ] || return 0
  git --git-dir "$(sg .origin)" rev-parse --verify -q "refs/tags/$1" >/dev/null || die "tag $1 doesn't exist in the repo $REPO"
}
digest_of() { sg '.releases[] | select(.tag == $t) | .assets[] | select(.name == $n) | .digest' --arg t "$1" --arg n "$2"; }
upload() {   # upload TAG CLOBBER FILE...
  local tag="$1" clobber="$2" source name old data; shift "$TWO_WORDS"
  [ "$(sg '.releases[] | select(.tag == $t) | .draft' --arg t "$tag")" = true ] || violation "upload to the published release $tag"
  mkdir -p "$ASSETS/$tag"
  for source in "$@"; do
    source="${source%%#*}"; name="${source##*/}"
    [ -f "$source" ] || die "no such file: $source"
    old="$(digest_of "$tag" "$name")"
    [ -z "$old" ] || [ "$clobber" = true ] || die "asset under the same name already exists: [$name]"
    append "$CALLS" "uploaded $name"
    # the Windows pair is built anew for every run on a draft, so it may go up again
    case "$name" in
      *"$ZIP_SUFFIX"|*"$ZIP_SUFFIX$SUM_SUFFIX") ;;
      *) [ "$old" != "sha256:$(sha "$source")" ] || violation "upload of $name, whose digest was right already" ;;
    esac
    [ "$(sg '.drop | index($n) != null' --arg n "$name")" = false ] || continue
    data="$ASSETS/$tag/$name"
    if [ "$(sg '.corrupt | index($n) != null' --arg n "$name")" = true ]; then echo "corrupted on the way" >"$data"
    else cp "$source" "$data"; fi
    st '.next_asset += 1 | .next_asset as $id | .releases |= map(if .tag == $t then
      .assets = ([.assets[] | select(.name != $n)] + [{name: $n, digest: $d, size: 1, id: $id}]) else . end)' \
      --arg t "$tag" --arg n "$name" --arg d "sha256:$(sha "$data")"
  done
}
notes() { if [ -n "$o_notes_file" ]; then cat "$o_notes_file"; else printf '%s' "$o_notes"; fi; }
publish() {   # publish TAG
  append "$CALLS" "published-page $1"
  st '.releases |= map(if .tag == $t then .draft = false else . end)' --arg t "$1"
  [ "$f_latest" = false ] || st '.releases |= map(.latest = (.tag == $t))' --arg t "$1"
}
variable_value() {
  local v; v="$(sg .variable)"
  if [ "$v" = "$FORBIDDEN" ]; then
    echo "{\"message\": \"Resource not accessible\", \"status\": \"$FORBIDDEN\"}"
    die "gh: Resource not accessible (HTTP $FORBIDDEN)"
  fi
  printf '%s' "$v"
}
send_asset() { cat "$ASSETS/$1/$2"; }

cmd_release() {
  local action="$w2" tag="$w3" json names name folder
  case "$action" in
    view)
      # one of gh's two lookups failed: it says "not found" although the page is there
      if [ -n "$tag" ] && [ "$(sg '.unseen > 0')" = true ]; then st '.unseen -= 1'; die "release not found"; fi
      [ -n "$tag" ] || tag="$(latest_tag)"
      need_release "$tag"
      json="$(release_views "$tag" | jq -c .cli)"
      show "$json" "$RELEASE_VIEW_FIELDS" ;;
    list)
      json="$(release_views "" | jq -c --arg d "$f_nodrafts" --arg p "$f_nopre" --arg l "${o_limit:-$DEFAULT_LIST_LIMIT}" '
        [.[].cli | select(($d != "true" or (.isDraft | not)) and ($p != "true" or (.isPrerelease | not)))] |
        .[:($l | tonumber)]')"
      show "$json" "$RELEASE_LIST_FIELDS" ;;
    create)
      [ -n "$tag" ] || unknown
      check_tag "$tag"
      ! has_release "$tag" || violation "a second release was created for $tag"
      st '.next_release += 1 | .releases = [{tag: $t, draft: true, latest: false, title: $title, notes: $notes,
        assets: [], id: .next_release}] + .releases' --arg t "$tag" --arg title "${o_title:-$tag}" --arg notes "$(notes)"
      upload "$tag" false ${rest_files[@]+"${rest_files[@]}"}
      if [ "$f_draft" != true ]; then violation "release create without --draft publishes"; publish "$tag"; fi
      echo "$WEB/releases/tag/$tag" ;;
    upload)
      need_release "$tag"
      upload "$tag" "$f_clobber" ${rest_files[@]+"${rest_files[@]}"} ;;
    edit)
      need_release "$tag"
      if [ -n "$o_tag" ]; then
        [ "$o_tag" = "$tag" ] || violation "edit of $tag moves it to the tag $o_tag"
        check_tag "$o_tag"
      fi
      if [ "$f_draft" = false ]; then
        [ "$f_verify" = true ] && [ -n "$o_tag" ] || violation "publish without --tag and --verify-tag"
      fi
      [ "$(sg '.releases[] | select(.tag == $t) | .draft' --arg t "$tag")" = true ] || violation "edit of the published release $tag"
      if [ -n "$o_notes_file$o_notes" ]; then st '.releases |= map(if .tag == $t then .notes = $v else . end)' --arg t "$tag" --arg v "$(notes)"; fi
      if [ -n "$o_title" ]; then st '.releases |= map(if .tag == $t then .title = $v else . end)' --arg t "$tag" --arg v "$o_title"; fi
      [ "$f_draft" != false ] || publish "$tag"
      echo "$WEB/releases/tag/$tag" ;;
    download)
      need_release "$tag"
      names="$(sg '.releases[] | select(.tag == $t) | .assets[].name' --arg t "$tag")"
      folder="${o_dir:-.}"; json=""
      for name in $names; do
        # shellcheck disable=SC2254  # the pattern is meant
        case "$name" in ${o_pattern:-*}) ;; *) continue ;; esac
        json=found
        if [ "$o_output" = - ]; then send_asset "$tag" "$name"
        elif [ -n "$o_output" ]; then cp "$ASSETS/$tag/$name" "$o_output"
        else
          mkdir -p "$folder"
          [ ! -e "$folder/$name" ] || [ "$f_clobber" = true ] || die "$name already exists"
          cp "$ASSETS/$tag/$name" "$folder/$name"
        fi
      done
      [ -n "$json" ] || die "no assets match the file pattern" ;;
    delete|delete-asset) violation "gh release $action"; die "fake gh: refused" ;;
    *) unknown ;;
  esac
}

cmd_run() {
  local found run folder name
  case "$w2" in
    list)
      found="$(read_runs "" "$o_workflow" "$o_event" "$o_branch" "$o_commit" "$o_status")" || exit "$EXIT_ERROR"
      found="$(printf '%s' "$found" | jq -c --arg l "$o_limit" '[.[].cli] | if $l == "" then . else .[:($l | tonumber)] end')"
      show "$found" "$LIST_FIELDS" ;;
    view)
      run="$(one_run "$w3")" || exit "$EXIT_ERROR"
      show "$(printf '%s' "$run" | jq -c .cli)" "$VIEW_FIELDS" ;;
    download)
      run="$(one_run "$w3")" || exit "$EXIT_ERROR"
      [ "$(printf '%s' "$run" | jq -r .cli.workflowName)" = linux ] && [ "${o_name:-$ARTIFACT_NAME}" = "$ARTIFACT_NAME" ] \
        || die "no valid artifacts found to download"
      folder="${o_dir:-.}"
      [ -n "$o_name" ] || folder="$folder/$ARTIFACT_NAME"
      mkdir -p "$folder"
      for name in "$ARTIFACT"/*; do
        [ ! -e "$folder/${name##*/}" ] || die "${name##*/}: file exists"
        cp "$name" "$folder/"
      done ;;
    *) unknown ;;
  esac
}

query() {   # query KEY: from the ?a=b&c=d of an api path, or from -f
  local v
  v="$(printf '%s' "$q" | tr '&' '\n' | sed -n "s/^$1=//p")"
  [ -n "$v" ] || v="$(field "$1")"
  printf '%s' "$v"
}
api_runs() {   # api_runs WORKFLOW
  local found
  found="$(read_runs "" "$1" "$(query event)" "$(query branch)" "$(query head_sha)" "$(query status)")" || exit "$EXIT_ERROR"
  emit "$(printf '%s' "$found" | jq -c '{total_count: length, workflow_runs: [.[].rest]}')"
}
cmd_api() {
  local path="${w2#/}" q="" rest="" id wf tag json release name
  [ -z "$w3" ] || unknown
  case "$path" in *\?*) q="${path#*\?}"; path="${path%%\?*}" ;; esac
  path="${path/\{owner\}\/\{repo\}/$REPO}"
  case "$path" in
    "$PREFIX") ;;
    "$PREFIX"/*) rest="${path#"$PREFIX"/}" ;;
    *) unknown ;;
  esac
  case "$rest" in
    actions/workflows/*/dispatches)
      wf="${rest#actions/workflows/}"
      name="$(field ref)"
      dispatch "${wf%/dispatches}" "${name#refs/heads/}" "$(field 'inputs[version]')" "$(field 'inputs[from]')"
      return ;;
  esac
  case "$o_method" in
    ''|GET) ;;
    *) violation "gh api write: $ARGV"; unknown ;;
  esac
  if [ "${#fields[@]}" -gt 0 ] && [ "$o_method" != GET ]; then violation "gh api write: $ARGV"; unknown; fi
  case "$rest" in
    '') emit "$(sg '{full_name: $r, default_branch: "main", permissions: {admin: .admin, push: true, pull: true}} | tojson' --arg r "$REPO")" ;;
    "actions/variables/$VARIABLE")
      json="$(variable_value)" || { printf '%s\n' "$json"; exit "$EXIT_ERROR"; }
      emit "$(jq -nc --arg n "$VARIABLE" --arg v "$json" '{name: $n, value: $v}')" ;;
    actions/runs) api_runs "" ;;
    actions/workflows/*/runs) wf="${rest#actions/workflows/}"; api_runs "${wf%/runs}" ;;
    actions/runs/*/jobs)
      id="${rest#actions/runs/}"
      json="$(one_run "${id%/jobs}")" || exit "$EXIT_ERROR"
      emit "$(printf '%s' "$json" | jq -c '{total_count: (.cli.jobs | length), jobs: .cli.jobs}')" ;;
    actions/runs/*)
      json="$(one_run "${rest#actions/runs/}")" || exit "$EXIT_ERROR"
      emit "$(printf '%s' "$json" | jq -c .rest)" ;;
    releases) emit "$(release_views "" | jq -c '[.[].rest]')" ;;
    releases/latest)
      tag="$(latest_tag)"; need_release "$tag"
      emit "$(release_views "$tag" | jq -c .rest)" ;;
    releases/tags/*)
      tag="${rest#releases/tags/}"; need_release "$tag"
      release="$(release_views "$tag" | jq -c .rest)"
      [ "$(printf '%s' "$release" | jq .draft)" = false ] || die "gh: Not Found (HTTP 404)"
      emit "$release" ;;
    releases/assets/*)
      release="$(sg 'first(.releases[] | .tag as $t | .assets[] | select((.id | tostring) == $i) | "\($t) \(.name)") // ""' --arg i "${rest#releases/assets/}")"
      [ -n "$release" ] || die "gh: Not Found (HTTP 404)"
      send_asset "${release%% *}" "${release#* }" ;;
    releases/*)
      tag="$(sg 'first(.releases[] | select((.id | tostring) == $i) | .tag) // ""' --arg i "${rest#releases/}")"
      [ -n "$tag" ] || die "gh: Not Found (HTTP 404)"
      emit "$(release_views "$tag" | jq -c .rest)" ;;
    *) unknown ;;
  esac
}

# rules that make calls fail: {match, skip, times}; the first rule that matches counts
failing() {
  local i=0 n match
  n="$(sg '.fail | length')"
  while [ "$i" -lt "$n" ]; do
    match="$(sg ".fail[$i].match")"
    if grep -qE -- "$match" <<<"$line"; then
      if [ "$(sg ".fail[$i].skip > 0")" = true ]; then st ".fail[$i].skip -= 1"
      elif [ "$(sg ".fail[$i].times > 0")" = true ]; then st ".fail[$i].times -= 1"; return 0; fi
    fi
    i=$((i + 1))
  done
  return 1
}
handle() {
  [ "$(sg .signed_out)" = false ] || die "You are not logged into any GitHub hosts. To log in, run: gh auth login" "$EXIT_AUTH"
  if failing; then append "$CALLS" gh-error; die "error connecting to api.github.com"; fi
  case "$w1" in
    release|run|workflow|variable)
      [ "$o_repo" = "$REPO" ] || { violation "gh $w1 without -R $REPO: $ARGV"; die "fake gh: give -R $REPO" "$EXIT_UNKNOWN"; } ;;
  esac
  case "$w1" in
    auth) [ "$w2" = status ] || unknown; echo "Logged in to github.com" ;;
    api) cmd_api ;;
    run) cmd_run ;;
    release) cmd_release ;;
    workflow)
      [ "$w2" = run ] && [ -n "$w3" ] || unknown
      dispatch "$w3" "${o_ref:-$MAIN}" "$(field version)" "$(field from)" ;;
    variable)
      local value
      value="$(variable_value)" || { printf '%s\n' "$value"; exit "$EXIT_ERROR"; }
      case "$w2 $w3" in
        "get $VARIABLE")
          if [ -n "$o_json" ]; then show "$(jq -nc --arg n "$VARIABLE" --arg v "$value" '{name: $n, value: $v}')" name,value
          else echo "$value"; fi ;;
        "list ")
          if [ -n "$o_json" ]; then show "$(jq -nc --arg n "$VARIABLE" --arg v "$value" '[{name: $n, value: $v}]')" name,value
          else printf '%s\t%s\n' "$VARIABLE" "$value"; fi ;;
        *) unknown ;;
      esac ;;
    pr) violation "gh $ARGV"; die "fake gh: refused" ;;
    *) unknown ;;
  esac
}

( handle ); code=$?
# hooks: {match, sh}, each run once, after the first call it matches
i=0
while [ "$i" -lt "$(sg '.hooks | length')" ]; do
  if grep -qE -- "$(sg ".hooks[$i].match")" <<<"$said"; then
    hook="$(sg ".hooks[$i].sh")"; st "del(.hooks[$i])"; sh -c "$hook" >/dev/null
  else
    i=$((i + 1))
  fi
done
# the whole run dies here, as when the terminal is closed; the suites start it in a process group of its own
[ "$(sg '.gh_calls == .kill_after')" = false ] || kill -KILL 0
exit "$code"
