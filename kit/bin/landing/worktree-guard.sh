# shellcheck shell=bash
# The checks that sweep and retire-worktree share before a linked worktree goes, and the ref that keeps a lone commit.
# Sourced, never run. bash 3.2.
#   wt_keep_reason PATH       prints why PATH must stay and exits 0; prints nothing and exits 1 when nothing keeps it.
#                             The reasons: the main folder, locked, uncommitted files, files whose changes git was told
#                             to skip, an unfinished rebase, merge or bisect, another worktree inside it. Ignored files
#                             do not keep a worktree: they are held.
#   wt_users PATH             PATH is a real path. Prints a process that has its folder or an open file in it, exit 0; exit
#                             WT_USE_NONE when none has; exit WT_USE_UNKNOWN when lsof gives no sure answer.
#   wt_admin_dir TOP          prints the administrative folder of the linked worktree at the real path TOP. Exit 1 when TOP
#                             is none, or a copy of one: a copy has the same `.git` file, but the folder it names belongs to
#                             the original. Runs no git, so it changes nothing there.
#   wt_hold_entries TOP MAIN  prints, NUL separated, each ignored entry of TOP (a path relative to TOP) that holds a file
#                             a removal would lose. What a tool makes again, logs, links and files equal to the same path in MAIN do
#                             not count. `dist`, `build`, `out`, `target` and `.wrangler` do: people keep files there too
#                             (a cache that carries a CACHEDIR.TAG does not), and so does a folder that is a repository.
#                             Exit 1 when git cannot list the ignored files.
#   wt_is_generic ENTRY       exit 0 when a held entry is one of those folders itself, so a short hold is enough.
#   wt_pin_head OWNER HEAD ID keeps commit HEAD under refs/agent-kit/held/ID in repository OWNER when no branch, tag or
#                             remote ref has it.
#   wt_in_session_folder PATH MAIN
#                             exit 0 when PATH is below a folder where sessions make worktrees: `.worktrees/` or
#                             `.claude/worktrees/` in the main folder MAIN, `MAIN.worktrees/`, or `~/.t3/worktrees/`. Both
#                             sides are compared by real path, so a link or a name that only looks alike does not count.
#                             Any doubt is exit 1. Apply it before any other check of a removal that nobody asked for.
# Folders and files that a build, a test run or a tool makes again.
readonly OUTPUT_DIRS=".derived .export .astro .vercel .expo node_modules .build .swiftpm DerivedData .gradle .next .nuxt .svelte-kit .output .turbo .parcel-cache .vite .cache .venv venv __pycache__ .pytest_cache .mypy_cache .ruff_cache .tox coverage .nyc_output playwright-report test-results"
# Names that builds use and people use too, and .wrangler, which can hold a local database.
readonly GENERIC_DIRS="dist build out target .wrangler"
readonly CACHE_TAG_FILE=CACHEDIR.TAG
readonly CACHE_TAG_START='Signature: 8a477f597d28d172789f06886806bc55'
readonly OUTPUT_FILES='^(\.DS_Store|\.eslintcache|\.coverage|.*\.(log|pyc|o|tsbuildinfo))$'
readonly WHY_MAIN="it is the main folder"
readonly WHY_LOCKED=locked
readonly WHY_DIRTY="uncommitted files"
readonly WHY_HIDDEN="files whose changes git was told to skip"
readonly WHY_INNER="another worktree is inside it"
readonly WHY_BUSY="a rebase, merge or bisect is not finished there"
readonly UNFINISHED="rebase-merge rebase-apply sequencer MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD BISECT_LOG"
readonly WT_USE_NONE=1 WT_USE_UNKNOWN=2
# wt_users reads `lsof -Fpn`: prints the first process with a path at or under DIR, and exits 0 only when SELF was listed too.
readonly WT_USERS_PROGRAM='BEGIN { d = tolower(ENVIRON["USE_DIR"]) }
  /^p/ { pid = substr($0, 2); if (pid == ENVIRON["USE_SELF"]) seen = 1; next }
  /^n/ && !hit { n = tolower(substr($0, 2)); if (n == d || index(n, d "/") == 1) hit = pid }
  END { if (hit) print hit; exit seen ? 0 : 1 }'
readonly WT_GITDIR_PREFIX='gitdir: '
readonly WHY_NO_LIST="git cannot list its worktrees"
readonly HELD_REF_PREFIX=refs/agent-kit/held/
# In the git common dir: one line for each folder git removed only in part. retire-worktree adds it, sweep says it.
# shellcheck disable=SC2034  # read by the scripts that source this file
readonly WT_HALF_LIST=agent-kit/half-removed.tsv
readonly KEPT_REF_PATTERNS="refs/heads refs/tags refs/remotes"
readonly WT_SESSION_SUBDIRS=".worktrees .claude/worktrees"
readonly WT_T3_SUBDIR=.t3/worktrees
readonly WT_PORCELAIN_LOCKED_PROGRAM='/^worktree / { p = substr($0, 10) } /^locked/ { if (p == ENVIRON["WT_A"] || p == ENVIRON["WT_B"]) { found = 1 } } END { exit found ? 0 : 1 }'

# wt_is_output REL: a folder in the path, or the file itself, is build output.
wt_is_output() {
  local rest="$1" part
  [[ "${1##*/}" =~ $OUTPUT_FILES ]] && return 0
  while [ -n "$rest" ]; do
    part="${rest%%/*}"
    case " $OUTPUT_DIRS " in *" $part "*) return 0 ;; esac
    case "$rest" in */*) rest="${rest#*/}" ;; *) rest="" ;; esac
  done
  return 1
}

# wt_hidden PATH: exit 0 when a file on disk is marked assume-unchanged or skip-worktree, or git cannot say: `git status` shows no edit in it.
wt_hidden() {
  local e tags status=1
  tags="$(mktemp)" || return 0
  if git -C "$1" ls-files -v -z >"$tags" 2>/dev/null; then
    while IFS= read -r -d '' e; do
      case "$e" in [Sabcdefghijklmnopqrstuvwxyz]" "*) [ ! -e "$1/${e#* }" ] && [ ! -L "$1/${e#* }" ] || { status=0; break; } ;; esac
    done <"$tags"
  else status=0; fi
  rm -f "$tags"
  return "$status"
}

# wt_unfinished PATH: exit 0 when git has an operation in progress there: `git status` can be clean, while its folder holds the only
# name of a commit (a rebase's autostash).
wt_unfinished() {
  local gd f
  gd="$(git -C "$1" rev-parse --absolute-git-dir 2>/dev/null)" || return 0
  for f in $UNFINISHED; do [ ! -e "$gd/$f" ] || return 0; done
  return 1
}

# wt_users PATH: see the header.
wt_users() {
  local pid
  local LC_ALL=C   # in a UTF-8 locale bash 3.2 counts an accented letter as A-Z; lsof prints other characters in another form
  case "$1" in *[!A-Za-z0-9\ ./_@+~,=:-]*) return "$WT_USE_UNKNOWN" ;; esac
  pid="$(LC_ALL=C lsof -nP -w -Fpn 2>/dev/null | USE_DIR="$1" USE_SELF="$$" LC_ALL=C awk "$WT_USERS_PROGRAM"; exit "${PIPESTATUS[1]}")" || return "$WT_USE_UNKNOWN"
  [ -n "$pid" ] || return "$WT_USE_NONE"
  echo "$pid"
}

# wt_admin_dir TOP: see the header.
wt_admin_dir() {
  local gd back
  [ -f "$1/.git" ] || return 1
  IFS= read -r gd <"$1/.git"
  case "$gd" in "$WT_GITDIR_PREFIX"*) gd="${gd#"$WT_GITDIR_PREFIX"}" ;; *) return 1 ;; esac
  case "$gd" in /*) ;; *) gd="$1/$gd" ;; esac
  gd="$(cd "$gd" 2>/dev/null && pwd -P)" && [ -f "$gd/gitdir" ] || return 1
  IFS= read -r back <"$gd/gitdir"
  case "$back" in /*) ;; *) back="$gd/$back" ;; esac
  [ "$(cd "$(dirname "$back")" 2>/dev/null && pwd -P)" = "$1" ] || return 1
  echo "$gd"
}

# wt_keep_reason PATH: see the header.
wt_keep_reason() {
  local real list main line p
  real="$(cd "$1" 2>/dev/null && pwd -P)" || { echo "it is not a folder"; return 0; }
  list="$(git -C "$real" worktree list --porcelain 2>/dev/null)" || { echo "$WHY_NO_LIST"; return 0; }
  main="$(sed -n '1s/^worktree //p' <<<"$list")"
  if [ "$real" = "$(cd "$main" 2>/dev/null && pwd -P)" ]; then echo "$WHY_MAIN"; return 0; fi
  if WT_A="$1" WT_B="$real" awk "$WT_PORCELAIN_LOCKED_PROGRAM" <<<"$list"; then echo "$WHY_LOCKED"; return 0; fi
  if ! line="$(git -C "$real" status --porcelain --untracked-files=all 2>/dev/null)" || [ -n "$line" ]; then echo "$WHY_DIRTY"; return 0; fi
  if wt_hidden "$real"; then echo "$WHY_HIDDEN"; return 0; fi
  if wt_unfinished "$real"; then echo "$WHY_BUSY"; return 0; fi
  while IFS= read -r line; do
    p="${line#worktree }"
    case "$line" in "worktree $1/"* | "worktree $real/"*) [ ! -d "$p" ] || { echo "$WHY_INNER"; return 0; } ;; esac
  done <<<"$list"
  return 1
}

# wt_is_generic ENTRY: see the header.
wt_is_generic() { case " $GENERIC_DIRS " in *" ${1##*/} "*) return 0 ;; esac; return 1; }

# wt_is_cache DIR: DIR carries the tag that marks a cache folder (cargo writes one into `target`).
wt_is_cache() {
  local line
  [ -f "$1/$CACHE_TAG_FILE" ] && IFS= read -r line <"$1/$CACHE_TAG_FILE" || return 1
  case "$line" in "$CACHE_TAG_START"*) return 0 ;; esac
  return 1
}

# wt_hold_entries TOP MAIN: see the header.
wt_hold_entries() {
  local top="$1" main="$2" e entry f rel d list p inside rc=0
  local prune=() printed=()
  for d in $OUTPUT_DIRS; do prune+=(-name "$d" -o); done
  list="$(mktemp)" || return 1
  if git -C "$top" ls-files -z --others --ignored --exclude-standard --directory >"$list" 2>/dev/null; then
    while IFS= read -r -d '' e; do
      entry="${e%/}"
      if [ -e "$top/$entry/.git" ]; then printf '%s\0' "$entry"; printed+=("$entry"); continue; fi
      if wt_is_output "$entry" || wt_is_cache "$top/$entry"; then continue; fi
      # git lists a folder and a file inside it as two entries: the folder moves whole.
      inside=0
      for p in ${printed[@]+"${printed[@]}"}; do case "$entry" in "$p"/*) inside=1 ;; esac; done
      [ "$inside" -eq 0 ] || continue
      while IFS= read -r -d '' f; do
        rel="${f#"$top"/}"
        if wt_is_output "$rel" || [ -L "$f" ]; then continue; fi
        # The same file through a link (-ef) is the only copy, not a second one.
        if [ -f "$f" ] && [ -f "$main/$rel" ] && [ ! "$f" -ef "$main/$rel" ] && cmp -s "$f" "$main/$rel"; then continue; fi
        printf '%s\0' "$entry"; printed+=("$entry")
        break
      done < <(find "$top/$entry" -type d \( "${prune[@]}" -false \) -prune -o ! -type d -print0 2>/dev/null)
    done <"$list"
  else rc=1; fi
  rm -f "$list"
  return "$rc"
}

# wt_pin_head OWNER HEAD ID: see the header.
wt_pin_head() {
  [ -z "$(git -C "$1" for-each-ref --count=1 --contains "$2" $KEPT_REF_PATTERNS 2>/dev/null)" ] || return 0
  git -C "$1" update-ref "$HELD_REF_PREFIX$3" "$2" 2>/dev/null
}

# wt_below REAL FOLDER: REAL is strictly inside FOLDER; both are real paths, FOLDER is a folder that exists and is not "/".
wt_below() {
  local folder
  folder="$(cd "$2" 2>/dev/null && pwd -P)" || return 1
  [ "$folder" != / ] || return 1
  case "$1" in "$folder"/?*) return 0 ;; esac
  return 1
}

# wt_in_session_folder PATH MAIN: see the header.
wt_in_session_folder() {
  local real main sub home
  real="$(cd "$1" 2>/dev/null && pwd -P)" || return 1
  main="$(cd "$2" 2>/dev/null && pwd -P)" || return 1
  for sub in $WT_SESSION_SUBDIRS; do wt_below "$real" "$main/$sub" && return 0; done
  wt_below "$real" "$main.worktrees" && return 0
  home="$(cd "${HOME:-}" 2>/dev/null && pwd -P)" && [ -n "$home" ] && wt_below "$real" "$home/$WT_T3_SUBDIR" && return 0
  return 1
}
