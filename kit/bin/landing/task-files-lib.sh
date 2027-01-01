# shellcheck shell=bash
# shellcheck disable=SC2034 # the scripts that source this file use these names
# What task-files and handoff-archive share about a task folder: which files stay, how a folder moves to the holding
# folder without losing a file, and what git says about a landing and a release. Sourced after lib.sh and
# stages/tracker-lib.sh, never run. bash 3.2. next-step and build-ended source it for tf_state.
#   tf_state FILE            sets TF_STATE (landed, reopened or empty), TF_STATE_SHA and TF_STATE_EPOCH from the first
#                            line of a cleanup.md.
#   tf_keep DIR MAIN XL      sets TF_KEEP to the paths in DIR that stay. A folder that says landed is all record.
#   tf_id_of NAME            sets TF_ID to the item id a folder or branch name starts with; a local child such as 304.1 has
#                            a dot.
#   tf_inside MAIN PATH...   every PATH that exists really lies inside MAIN, links resolved.
#   tf_move DIR DEST STATE   keeps TF_KEEP in DEST and moves the whole of DIR to the holding folder. The order is: finish
#                            the kept copy as .<name>.cleaning beside DIR, rename DIR to .<name>.going, put the copy at
#                            DEST, give .<name>.going to held under DIR's path. When held cannot take it, DIR is put back.
#   tf_recover FEATURES      finishes or undoes what a killed run left, only for names with an item id. A .going folder is
#                            finished (put back when it is all there is), a .cleaning copy that is not needed goes to held,
#                            and a .live folder (what restore set aside) goes back on top.
#   tf_lock COMMON SECONDS   one lock for each repository, a stale one taken over. tf_unlock releases it.
readonly TF_PRIVATE_FEATURES=features TF_PRIVATE_SHIPPED=shipped
readonly TF_ITEM_FILE=item.md TF_PLAYTEST_FILE=playtest.md TF_MANUAL_FILE=manual-check.md
readonly TF_HANDOFF_FILE=playtest-handoff.md TF_PLAN_FILE=planning-handoff.md
readonly TF_UNRECORDED_FILE=unrecorded.md TF_STATUS_FILE=status.md TF_STATE_FILE=cleanup.md
readonly TF_STATE_LABEL="State: " TF_LANDED=landed TF_REOPENED=reopened
readonly TF_SHA_LENGTH=12
readonly TF_KEEP_DAYS=30
readonly TF_DAY_SECONDS=86400
readonly TF_COPY_SUFFIX=.cleaning TF_GOING_SUFFIX=.going TF_LIVE_SUFFIX=.live
readonly TF_ID_NUMBER_RE='^([0-9]+([.][0-9]+)*)-'
readonly TF_ID_KEY_RE='^([A-Z][A-Z0-9]*-[0-9]+([.][0-9]+)*)-'
readonly TF_MARKDOWN_NAME='[.](md|markdown)$'
readonly TF_STATE_SUBDIR=agent-kit
readonly TF_LOCK_NAME=task-files.lock TF_LOCK_PID=pid
readonly TF_LOCK_STALE_SECONDS=600
readonly TF_LOCK_POLL_SECONDS=1
readonly TF_HELD=held
readonly TF_LANDED_REFS=landed-refs
readonly TF_BY_SUBJECT=--by-subject
readonly TF_IDS_FORMAT='%(trailers:key=Refs,valueonly,separator=%x2C)%x09%s'
readonly TF_REVERT_SUBJECT='^revert(\([^)]*\))?!?: '
readonly TF_RESTORE_COMMAND="kit-bin/landing/task-files restore"
readonly TF_PARENT_LINE='^Parent:'
readonly TF_RECORDED_LINE='^Recorded:'
readonly TF_XL_LINE='^Size:[[:space:]]*XL([[:space:]]|$)'
readonly TF_SPEC_WORD=spec
readonly TF_STATUS_DONE="done"
readonly TF_KEY_PROD_BRANCH=.environments.prod.branch
readonly TF_REVERTS_PREFIX='This reverts commit '
readonly TF_MERGED_PARENT='^2'
readonly TF_KEEP_INSIDE_ARGS=2
readonly TF_MTIME_PROGRAM='my @s = lstat(shift) or exit 1; print $s[9]'
# The evidence of every pass row whose id also has a late row (playtest-verdict --release looks for that file), from
# the table form and the older list form of a playtest.md.
# shellcheck disable=SC2016 # awk program text
readonly TF_EVIDENCE_PROGRAM='function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t\r]+$/, "", s); return s }
function row(id, state, ev) { if (state == "late") late[id] = 1; else if (state == "pass") { n++; rid[n] = id; rev[n] = ev } }
/^[ \t]*\|/ { s = trim($0); gsub(/\\\|/, "\001", s); k = split(s, c, /\|/); if (k >= 8) { split(trim(c[2]), w, /[ ]+/); row(trim(c[3]), w[2], trim(c[7])) } next }
/^[ \t]*- / { s = trim($0); k = split(substr(s, 3), c, /\|/); if (k > 1) row(trim(c[1]), trim(c[2]), trim(c[5])) }
END { for (i = 1; i <= n; i++) if (rid[i] in late) { v = rev[i]; gsub(/`/, "", v); gsub(/\001/, "|", v); sub(/#.*/, "", v); if (v != "" && v != "-") print v } }'

# tf_date EPOCH: the day, in local time. perl: `date` takes an epoch in another way on each system.
tf_date() { perl -MPOSIX -e 'print strftime("%Y-%m-%d", localtime(shift))' "$1"; }

tf_state() {
  local word label=""
  TF_STATE="" TF_STATE_SHA="" TF_STATE_EPOCH=0
  [ -f "$1" ] || return 0
  IFS= read -r word <"$1" || [ -n "$word" ] || return 0
  case "$word" in
    "$TF_STATE_LABEL$TF_LANDED "*) label="${word#"$TF_STATE_LABEL$TF_LANDED "}"; TF_STATE="$TF_LANDED"; TF_STATE_SHA="${label%% *}"; TF_STATE_EPOCH="${label##* }" ;;
    "$TF_STATE_LABEL$TF_REOPENED "*) TF_STATE="$TF_REOPENED"; TF_STATE_EPOCH="${word##* }" ;;
  esac
  case "$TF_STATE_EPOCH" in '' | *[!0-9]*) TF_STATE_EPOCH=0 ;; esac
}

tf_id_of() {
  if [[ $1 =~ $TF_ID_NUMBER_RE ]] || [[ $1 =~ $TF_ID_KEY_RE ]]; then TF_ID="${BASH_REMATCH[1]}"; else TF_ID=""; return 1; fi
}

tf_inside() {
  local main p real
  main="$(cd "$1" && pwd -P)" || return 1
  shift
  for p in "$@"; do
    [ -e "$p" ] || [ -L "$p" ] || continue
    real="$(cd "$p" 2>/dev/null && pwd -P)" || return 1
    case "$real" in "$main" | "$main"/*) ;; *) return 1 ;; esac
  done
  return 0
}

# tf_state_text landed|reopened SHA ID WHAT: the text of a cleanup.md. WHAT is the sentence that says what happened.
tf_state_text() {
  local now until
  now="$(date +%s)"
  until="$(tf_date $((now + TF_KEEP_DAYS * TF_DAY_SECONDS)))"
  if [ "$1" = "$TF_LANDED" ]; then
    printf '%s%s %s %s\n\n%s The rest is in the holding folder until %s; `%s %s` brings it back.\n' \
      "$TF_STATE_LABEL" "$TF_LANDED" "${2:0:$TF_SHA_LENGTH}" "$now" "$4" "$until" "$TF_RESTORE_COMMAND" "$3"
  else
    printf '%s%s %s\n\n%s `%s %s` brings back anything that is still in the holding folder.\n' \
      "$TF_STATE_LABEL" "$TF_REOPENED" "$now" "$4" "$TF_RESTORE_COMMAND" "$3"
  fi
}

# tf_is_xl DIR: item.md says Size: XL. No fork: the scan asks it for every folder that is not cleaned yet.
tf_is_xl() {
  local line
  [ -f "$1/$TF_ITEM_FILE" ] || return 1
  while IFS= read -r line || [ -n "$line" ]; do [[ $line =~ $TF_XL_LINE ]] && return 0; done <"$1/$TF_ITEM_FILE"
  return 1
}

# tf_build_order PLAN: the ids in the `## Build order` section: the first word of each list line, without Markdown marks.
tf_build_order() {
  [ -f "$1" ] || return 0
  awk '
    /^#/ { on = ($0 ~ /^##[ \t]+Build order[ \t\r]*$/); next }
    on && /^[ \t]*([-*+]|[0-9]+[.)])[ \t]+/ {
      sub(/^[ \t]*([-*+]|[0-9]+[.)])[ \t]+/, "")
      gsub(/^[*_`#\[]+/, "")
      if (match($0, /^[A-Za-z0-9._-]+/)) print substr($0, 1, RLENGTH)
    }' "$1"
}
# tf_status_done DIR ID: the last status.md line of ID says done.
tf_status_done() {
  [ -f "$1/$TF_STATUS_FILE" ] &&
    [ "$(awk -v id="$2" '$1 == id { s = $2 } END { print s }' "$1/$TF_STATUS_FILE")" = "$TF_STATUS_DONE" ]
}

# tf_keep_add REL: once.
tf_keep_add() { tf_is_kept "$1" || TF_KEEP+=("$1"); }
tf_is_kept() {
  local k
  for k in ${TF_KEEP[@]+"${TF_KEEP[@]}"}; do [ "$k" != "$1" ] || return 0; done
  return 1
}
# tf_keep_inside DIR PATH BASE...: keeps PATH when it names a plain file inside DIR, read from each of the BASE folders.
tf_keep_inside() {
  local dir="$1" p="$2" cand real real_dir
  shift "$TF_KEEP_INSIDE_ARGS"
  real_dir="$(cd "$dir" && pwd -P)"
  for cand in "$p" "$@"; do
    case "$cand" in /*) ;; *) continue ;; esac
    [ -f "$cand" ] && [ ! -L "$cand" ] || continue
    real="$(cd "$(dirname "$cand")" && pwd -P)/${cand##*/}"
    case "$real" in "$real_dir"/*) ;; *) continue ;; esac
    tf_keep_add "${real#"$real_dir"/}"
    return 0
  done
  return 0
}
tf_files() { ( cd "$1" && find . \( -type f -o -type l \) | LC_ALL=C sort ); }
tf_keep() {
  local dir="$1" main="$2" xl="$3" f p plan
  TF_KEEP=()
  tf_state "$dir/$TF_STATE_FILE"
  if [ "$TF_STATE" = "$TF_LANDED" ]; then
    while IFS= read -r f; do f="${f#./}"; [ "$f" = "$TF_STATE_FILE" ] || tf_keep_add "$f"; done < <(tf_files "$dir")
    return 0
  fi
  for f in "$TF_ITEM_FILE" "$TF_PLAYTEST_FILE" "$TF_MANUAL_FILE" "$TF_UNRECORDED_FILE"; do
    { [ ! -f "$dir/$f" ] && [ ! -L "$dir/$f" ]; } || tf_keep_add "$f"
  done
  f="$dir/$TF_HANDOFF_FILE"
  if [ -f "$f" ] && [ ! -L "$f" ] && [ -n "$(handoff_slices "$f")" ]; then tf_keep_add "$TF_HANDOFF_FILE"; fi
  plan="$dir/$TF_PLAN_FILE"
  if [ -f "$plan" ]; then
    ! grep -q "$TF_PARENT_LINE" "$plan" || tf_keep_add "$TF_PLAN_FILE"
    # A spec kept in the folder, until item.md says it is recorded: a path on a "spec" line that resolves inside it.
    if ! { [ -f "$dir/$TF_ITEM_FILE" ] && grep -q "$TF_RECORDED_LINE" "$dir/$TF_ITEM_FILE"; }; then
      while IFS= read -r p; do tf_keep_inside "$dir" "$p" "$main/$p" "$dir/$p"; done \
        < <(grep -i "$TF_SPEC_WORD" "$plan" | grep -o '`[^`]*`' | tr -d '`' | grep -v '[[:space:]]')
    fi
  fi
  if [ -f "$dir/$TF_PLAYTEST_FILE" ]; then
    while IFS= read -r p; do tf_keep_inside "$dir" "$p" "$dir/$p"; done < <(awk "$TF_EVIDENCE_PROGRAM" "$dir/$TF_PLAYTEST_FILE")
  fi
  if [ "$xl" = 1 ]; then
    [ ! -f "$dir/$TF_STATUS_FILE" ] || tf_keep_add "$TF_STATUS_FILE"
    [ ! -f "$plan" ] || tf_keep_add "$TF_PLAN_FILE"
  fi
  return 0
}

# tf_copy_kept DIR COPY: TF_KEEP from DIR into the new folder COPY.
tf_copy_kept() {
  local f
  mkdir "$2" || return 1
  for f in ${TF_KEEP[@]+"${TF_KEEP[@]}"}; do
    mkdir -p "$2/$(dirname "$f")" && cp -pR "$1/$f" "$2/$f" || return 1
  done
}

# tf_hold PATH [ORIGINAL]: PATH goes to the holding folder for 30 days, as ORIGINAL when given. Both the exit code and
# the printed id must say it is there.
tf_hold() {
  local id as=()
  [ -z "${2:-}" ] || as=(--as "$2")
  id="$("$(kit_tool "$TF_HELD")" put --keep "$TF_KEEP_DAYS" ${as[@]+"${as[@]}"} "$1" 2>/dev/null)" && [ -n "$id" ] && [ ! -e "$1" ]
}

tf_there() { [ -e "$1" ] || [ -L "$1" ]; }
# tf_beside DIR SUFFIX: the dot name beside DIR.
tf_beside() { printf '%s/.%s%s' "${1%/*}" "${1##*/}" "$2"; }
# tf_drop_copy COPY: a kept copy whose folder is whole and in place holds nothing of its own.
tf_drop_copy() { rm -rf -- "${1:?}"; }

tf_move() {
  local dir="$1" dest="$2" text="$3" copy going old=""
  copy="$(tf_beside "$dir" "$TF_COPY_SUFFIX")"
  going="$(tf_beside "$dir" "$TF_GOING_SUFFIX")"
  ! tf_there "$dest" || [ "$dest" = "$dir" ] || return 1
  # A folder renamed before and not finished: a second rename would put this one inside it.
  ! tf_there "$going" || return 1
  ! tf_there "$copy" || tf_hold "$copy" || return 1
  mkdir -p "${dest%/*}" || return 1
  [ ! -f "$dir/$TF_STATE_FILE" ] || old="$(cat "$dir/$TF_STATE_FILE")"
  # Until the folder is renamed, the copy holds nothing that the folder does not.
  if ! tf_copy_kept "$dir" "$copy" 2>/dev/null; then tf_drop_copy "$copy"; return 1; fi
  if [ -n "$text" ]; then
    printf '%s\n' "$text" >"$copy/$TF_STATE_FILE" || { tf_drop_copy "$copy"; return 1; }
  elif [ -n "$old" ]; then
    cp -p "$dir/$TF_STATE_FILE" "$copy/$TF_STATE_FILE" || { tf_drop_copy "$copy"; return 1; }
  fi
  mv -- "$dir" "$going" || { tf_drop_copy "$copy"; return 1; }
  if ! mv -- "$copy" "$dest"; then
    mv -- "$going" "$dir" && tf_drop_copy "$copy"
    return 1
  fi
  tf_hold "$going" "$dir" && return 0
  tf_put_back "$dir" "$dest" "$old"
  return 1
}

# tf_put_back DIR DEST OLD: after held failed, DIR is the folder again, with the kept copy from DEST on top (a move to
# another disk that stopped half way may have taken files) and the state file it had before (OLD, empty for none).
tf_put_back() {
  local dir="$1" dest="$2" old="$3" copy going
  copy="$(tf_beside "$dir" "$TF_COPY_SUFFIX")"
  going="$(tf_beside "$dir" "$TF_GOING_SUFFIX")"
  [ -d "$going" ] || return 1
  mv -- "$dest" "$copy" || return 1
  rm -f -- "${copy:?}/${TF_STATE_FILE:?}"
  cp -pRf "$copy/." "$going/" || return 1
  if [ -n "$old" ] && [ ! -f "$going/$TF_STATE_FILE" ]; then printf '%s\n' "$old" >"$going/$TF_STATE_FILE" || return 1; fi
  mv -- "$going" "$dir" && tf_drop_copy "$copy"
}

# tf_leftovers FEATURES SUFFIX: the dot folders with that suffix whose name has an item id, one path per line.
tf_leftovers() {
  local left name
  for left in "$1"/.*"$2"; do
    [ -d "$left" ] && [ ! -L "$left" ] || continue
    name="${left##*/.}"
    ! tf_id_of "${name%"$2"}" || printf '%s\n' "$left"
  done
}
# tf_dir_of LEFT SUFFIX: the folder a leftover belongs to.
tf_dir_of() {
  local name="${1##*/.}"
  printf '%s/%s' "${1%/*}" "${name%"$2"}"
}

tf_recover() {
  local features="$1" shipped="${1%/*}/$TF_PRIVATE_SHIPPED" left dir copy
  while IFS= read -r left; do
    [ -n "$left" ] || continue
    dir="$(tf_dir_of "$left" "$TF_GOING_SUFFIX")"
    copy="$(tf_beside "$dir" "$TF_COPY_SUFFIX")"
    if [ -d "$copy" ]; then
      # Killed before the kept copy was in place. A folder made since then goes back together with the renamed one.
      if tf_there "$dir"; then
        cp -pRf "$dir/." "$left/" 2>/dev/null && tf_hold "$dir" && mv -- "$left" "$dir"
        continue
      fi
      mv -- "$copy" "$dir" || continue
    elif ! tf_there "$dir" && ! tf_there "$shipped/${dir##*/}"; then
      mv -- "$left" "$dir"
      continue
    fi
    tf_hold "$left" "$dir"
  done < <(tf_leftovers "$features" "$TF_GOING_SUFFIX")
  while IFS= read -r left; do
    [ -n "$left" ] || continue
    dir="$(tf_dir_of "$left" "$TF_COPY_SUFFIX")"
    if tf_there "$dir" || tf_there "$shipped/${dir##*/}"; then tf_hold "$left"
    else mv -- "$left" "$dir"; fi
  done < <(tf_leftovers "$features" "$TF_COPY_SUFFIX")
  while IFS= read -r left; do
    [ -n "$left" ] || continue
    dir="$(tf_dir_of "$left" "$TF_LIVE_SUFFIX")"
    if [ -d "$dir" ]; then
      cp -pRf "$left/." "$dir/" 2>/dev/null && rm -rf -- "${left:?}"
    else mv -- "$left" "$dir"; fi
  done < <(tf_leftovers "$features" "$TF_LIVE_SUFFIX")
  return 0
}

# tf_mtime PATH: its own change time.
tf_mtime() { perl -e "$TF_MTIME_PROGRAM" "$1"; }

# tf_lock COMMON SECONDS: the lock folder holds the holder's PID. It is stale when that process is gone, or when the
# folder is old (a PID used again, or a run killed before it wrote one).
tf_lock() {
  local wait="$2" pid seen aside deadline
  TF_LOCK="$1/$TF_STATE_SUBDIR/$TF_LOCK_NAME"
  mkdir -p "$1/$TF_STATE_SUBDIR" 2>/dev/null || return 1
  deadline=$((SECONDS + wait))
  while ! mkdir "$TF_LOCK" 2>/dev/null; do
    pid=""; [ ! -f "$TF_LOCK/$TF_LOCK_PID" ] || IFS= read -r pid <"$TF_LOCK/$TF_LOCK_PID"
    # No time means no lock folder: released just now, or it cannot be made here, so the deadline still counts.
    seen="$(tf_mtime "$TF_LOCK" 2>/dev/null)" || seen=""
    if [ -n "$seen" ] && { { [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null; } || [ $(($(date +%s) - seen)) -gt "$TF_LOCK_STALE_SECONDS" ]; }; then
      aside="$TF_LOCK.stale.$$"
      if mv -- "$TF_LOCK" "$aside" 2>/dev/null; then
        seen=""; [ ! -f "$aside/$TF_LOCK_PID" ] || IFS= read -r seen <"$aside/$TF_LOCK_PID"
        # Another run took the stale lock first and this one moved its new lock: give it back.
        if [ "$seen" != "$pid" ]; then mv -- "$aside" "$TF_LOCK" 2>/dev/null; else rm -rf -- "$aside"; fi
        continue
      fi
    fi
    [ "$SECONDS" -lt "$deadline" ] || { TF_LOCK=""; return 1; }
    sleep "$TF_LOCK_POLL_SECONDS"
  done
  echo "$$" >"$TF_LOCK/$TF_LOCK_PID"
}
tf_unlock() { [ -z "${TF_LOCK:-}" ] || rm -rf -- "$TF_LOCK"; TF_LOCK=""; }

# tf_refs: sets TF_REFS to the dev and production branches that exist, here and on origin, and TF_PROD_REFS to the
# production ones.
tf_refs() {
  local dev prod ref
  dev="$(project_key "$LIB_KEY_DEV_BRANCH")"; dev="${dev:-$LIB_DEFAULT_BRANCH}"
  prod="$(project_key "$TF_KEY_PROD_BRANCH")"; prod="${prod:-$LIB_DEFAULT_BRANCH}"
  TF_REFS=() TF_PROD_REFS=()
  for ref in "$LIB_ORIGIN_REFS$prod" "$LIB_HEADS_PREFIX$prod"; do
    git show-ref --verify --quiet "$ref" && TF_PROD_REFS+=("$ref")
  done
  TF_REFS=(${TF_PROD_REFS[@]+"${TF_PROD_REFS[@]}"})
  [ "$dev" != "$prod" ] || return 0
  for ref in "$LIB_ORIGIN_REFS$dev" "$LIB_HEADS_PREFIX$dev"; do
    git show-ref --verify --quiet "$ref" && TF_REFS+=("$ref")
  done
  return 0
}

# tf_reverted SHA ID: a later commit reverts the landing SHA (or the merge that brought it in), or names ID in `Reverts:`.
tf_reverted() {
  local found x
  [ ${#TF_REFS[@]} -gt 0 ] || return 1
  found="$(git log --ancestry-path --format='%x01%(trailers:key=Reverts,valueonly,separator=%x2C)%n%B' "^$1" "${TF_REFS[@]}" 2>/dev/null |
    ID="$2" PREFIX="$TF_REVERTS_PREFIX" awk '
      sub(/^\001/, "") { n = split($0, a, ","); for (i = 1; i <= n; i++) { v = a[i]; gsub(/[ \t#\r]/, "", v); if (v "" == ENVIRON["ID"] "") print "id" } next }
      index($0, ENVIRON["PREFIX"]) == 1 { v = substr($0, length(ENVIRON["PREFIX"]) + 1); sub(/[^0-9a-f].*/, "", v); if (v != "") print v }')"
  for x in $found; do
    [ "$x" != id ] || return 0
    [ "$x" != "$1" ] || return 0
    [ "$(git rev-parse --verify --quiet "$x$TF_MERGED_PARENT" 2>/dev/null)" != "$1" ] || return 0
  done
  return 1
}

# tf_is_revert SHA: the commit is itself a revert: a `Reverts:` trailer, a `This reverts commit` line or a `revert:` subject.
tf_is_revert() {
  local text
  ! grep -qE "$TF_REVERT_SUBJECT" < <(git show -s --format=%s "$1") || return 0
  # The first line is the trailer's values, empty without one; the message follows.
  text="$(git show -s --format='%(trailers:key=Reverts,valueonly,separator=%x2C)%n%B' "$1")"
  case "$text" in $'\n'*) ;; *) return 0 ;; esac
  case "$text" in *$'\n'"$TF_REVERTS_PREFIX"*) return 0 ;; esac
  return 1
}

# tf_more_than_markdown SHA: the landing changes a file that is not Markdown: a landed plan is no landed task.
tf_more_than_markdown() {
  grep -qvE "$TF_MARKDOWN_NAME" < <(git diff --name-only "$1^" "$1" 2>/dev/null || git show --name-only --format= "$1")
}

# tf_ids ARGS...: the ids that the commits of `git log ARGS` land, as one text with a space around each: the `Refs:` trailers,
# and for a commit without one the keyed id at the end of its subject. A quick first look; tf_landing decides.
tf_ids() {
  git log --format="$TF_IDS_FORMAT" "$@" 2>/dev/null |
    KEYED="$LIB_LANDING_KEYED_RE" awk -F'\t' '
      $1 == "" && match($2, ENVIRON["KEYED"]) { v = substr($2, RSTART); gsub(/[ ()]/, "", v); $1 = v }
      { k = split($1, a, ","); for (i = 1; i <= k; i++) { v = a[i]; gsub(/[[:space:]#]/, "", v); if (v != "" && !seen[v]++) printf "%s ", v } }'
}

# tf_landing ID: the newest landing of ID. Sets TF_SHA and TF_CT; fails with TF_WHY when there is none, it was reverted or
# it is itself a revert.
tf_landing() {
  local line
  TF_WHY="not landed"
  line="$("$(kit_tool "$TF_LANDED_REFS")" "$TF_BY_SUBJECT" "$1" 2>/dev/null)" || return 1
  TF_SHA="$(git rev-parse --verify --quiet "${line%% *}^{commit}")" || return 1
  if tf_is_revert "$TF_SHA" || tf_reverted "$TF_SHA" "$1"; then TF_WHY="the landing was reverted"; return 1; fi
  TF_CT="$(git show -s --format=%ct "$TF_SHA")"
}

# tf_release_time SHA: the time of the commit on a production branch's own line that brought SHA in; fails when
# production does not have it.
tf_release_time() {
  local ref commit
  for ref in ${TF_PROD_REFS[@]+"${TF_PROD_REFS[@]}"}; do
    git merge-base --is-ancestor "$1" "$ref" 2>/dev/null || continue
    commit="$(awk 'NR == FNR { after[$1] = 1; next } ($1 in after) { last = $1 } END { print last }' \
      <(echo "$1"; git rev-list --ancestry-path "$1..$ref") <(git rev-list --first-parent "$ref" --not "$1^@"))"
    [ -n "$commit" ] || continue
    git show -s --format=%ct "$commit"
    return 0
  done
  return 1
}
