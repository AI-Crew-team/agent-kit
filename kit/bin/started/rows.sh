# shellcheck shell=bash disable=SC2154
# The rows file of kit/bin/stages/started. Sourced by it, never run. Uses die, $tsv, $owner, $session, $label, and the constants of
# `started`. Every write of the file is under one lock, copy-and-replace, so two sessions never lose each other's rows and a failed
# copy never replaces the file. The lock is an flock on $tsv.lock held through file descriptor 9 (the kit's check lock, check-lock.pl,
# runs a whole command with a queue and a 2 hour wait; a write here takes a moment). The kernel frees an flock when its holder
# ends, so a killed writer keeps nothing. The lock is never held while docker runs or a process is waited for.
readonly LOCK_SECONDS=10
readonly LOCK_FD=9
readonly LOCK_SUFFIX=.lock
TMP_ROWS=""

rows_lock() {
  mkdir -p "$(dirname "$tsv")" 2>/dev/null || die "cannot write $(dirname "$tsv")"
  exec 9>>"$tsv$LOCK_SUFFIX" || die "cannot open $tsv$LOCK_SUFFIX"
  perl -e 'use Fcntl qw(:flock); open(my $f, ">>&=", shift) or exit 1; $SIG{ALRM} = sub { exit 1 }; alarm shift; flock($f, LOCK_EX) or exit 1' \
    "$LOCK_FD" "$LOCK_SECONDS" || { exec 9>&-; die "another session holds the lock of $tsv for more than $LOCK_SECONDS seconds"; }
}
rows_unlock() { exec 9>&-; }
# rows_begin: takes the lock and makes the new file (TMP_ROWS) that rows_commit moves over the rows file. The caller fills it
# first: rows_filter copies the rows an awk program keeps, a printf adds one.
rows_begin() {
  rows_lock
  TMP_ROWS="$(mktemp "$tsv.XXXXXX")" || { rows_unlock; die "cannot write $tsv"; }
}
rows_commit() {
  mv "$TMP_ROWS" "$tsv" || { drop_copy; rows_unlock; die "cannot write $tsv"; }
  TMP_ROWS=""; rows_unlock
}
drop_copy() { [ -z "$TMP_ROWS" ] || rm -f "$TMP_ROWS"; TMP_ROWS=""; }
# rows_filter AWK-PROGRAM: copies the rows the program keeps into TMP_ROWS; a failing awk ends the tool with the file as it was.
rows_filter() {
  [ ! -f "$tsv" ] || ROW_OWNER="$owner" ROW_TARGET="${ROW_TARGET:-}" ROW_LINE="${ROW_LINE:-}" awk -F'\t' "$1" "$tsv" >"$TMP_ROWS" || { drop_copy; rows_unlock; die "cannot write $tsv"; }
}
# append_row TARGET IDENTITY: the owner's row for TARGET, replacing one it already has (the new label wins). Item rows have five
# columns, session rows a sixth for the time of a keep (0: none).
append_row() {
  rows_begin
  ROW_TARGET="$1" rows_filter '!($1 == ENVIRON["ROW_OWNER"] && $2 == ENVIRON["ROW_TARGET"])'
  if [ "$session" = 1 ]; then printf '%s\t%s\t%s\t%s\t%s\t0\n' "$owner" "$1" "$2" "$label" "$(date +%s)" >>"$TMP_ROWS"
  else printf '%s\t%s\t%s\t%s\t%s\n' "$owner" "$1" "$2" "$label" "$(date +%s)" >>"$TMP_ROWS"; fi
  rows_commit
}
# drop_owner: removes the rows of the owner.
drop_owner() {
  [ -f "$tsv" ] || return 0
  rows_begin
  rows_filter '$1 != ENVIRON["ROW_OWNER"]'
  rows_commit
}
# remove_row ROW: removes one row (fields separated by FIELD_SEP, as owner_rows prints them), once its outcome is stopped, gone or reused.
remove_row() {
  [ -f "$tsv" ] || return 0
  rows_begin
  ROW_LINE="${1//$FIELD_SEP/$TAB}" rows_filter '$0 != ENVIRON["ROW_LINE"]'
  rows_commit
}
# owner_rows: the owner's rows, fields separated by FIELD_SEP so an empty label survives `read`.
owner_rows() { [ -f "$tsv" ] || return 0; awk -F'\t' -v n="$owner" '$1 == n' "$tsv" | tr '\t' "$FIELD_SEP"; }
# keep_rows TARGET...: marks the owner's rows (all, or the named ones) with the time of now; names that match no row are printed.
keep_rows() {
  local unmatched
  [ -f "$tsv" ] || die "nothing is recorded for this session"
  rows_begin
  unmatched="$(WANTED="$targets" NOW="$(date +%s)" OWNER="$owner" awk -F'\t' -v OFS='\t' -v out="$TMP_ROWS" '
    BEGIN { n = split(ENVIRON["WANTED"], want, "\n"); all = (ENVIRON["WANTED"] == "") }
    function hit(a, tg, idn,   ka, kt) {
      if (a == tg) return 1
      ka = index(a, ":"); kt = index(tg, ":")
      if (ka == 0 || kt == 0 || substr(a, 1, ka) != substr(tg, 1, kt)) return 0
      return index(tg, a) == 1 || substr(a, ka + 1) == idn
    }
    { if ($1 == ENVIRON["OWNER"]) {
        mark = all
        for (i = 1; i <= n; i++) if (want[i] != "" && hit(want[i], $2, $3)) { mark = 1; used[i] = 1 }
        if (mark) { $6 = ENVIRON["NOW"] }
      }
      print > out }
    END { for (i = 1; i <= n; i++) if (want[i] != "" && !used[i]) print want[i] }' "$tsv")" || { drop_copy; rows_unlock; die "cannot write $tsv"; }
  rows_commit
  [ -z "$unmatched" ] || die "nothing recorded for this session matches: $(tr '\n' ' ' <<<"$unmatched")"
}
