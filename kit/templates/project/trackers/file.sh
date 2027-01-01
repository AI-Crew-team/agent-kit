#!/usr/bin/env bash
# trackers/file.sh: the default tracker adapter, kept in files. Copy it into your project as scripts/tracker.sh; the
# `tracker.*` keys in templates/project/agent-kit.json already point there. The contract is `project-adapter.md`. Use
# another tracker by filling in `template.sh` (or `github.sh`) instead.
#
# Where it keeps items
#   <main worktree>/<private_dir>/tracker/ (private_dir from the adapter, default `private`; gitignored with it).
#   items/<id>.md: the title on the first line, then header lines (`Size: M`, `Slice of: 12`, `Child of: 12`,
#   `Severity: Bug`), a blank line, and the body. status.md: one line `<id> <status>` per change; the last line that starts
#   with an id is its status. statuses.txt: the statuses a project allows, one per line. The first `statuses` or `move`
#   creates it with the eight defaults; edit it to fit your project. Its last line is the status that ends an item.
#
# Commands (an id is any string of letters, digits, `.`, `_` and `-`, not starting with `.`)
#   new [SIZE]        for the owner: stdin is the title on the first line, then the body. Files an item with the next
#                     number, status `backlog`, and the size when given (XS S M L XL). Prints the id.
#   show N            print the item file, with `status: <status>` under the title when the item has one, and `author:` and
#                     `written-by: owner` as the last header lines: the files are the owner's own private folder. Exit 1 when it
#                     is not found.
#   size N            print its size. Exit 1, printing nothing, when it has none.
#   create-slice N    stdin: the slice's title, then its brief. Files slice `N.<k>` under item N. Prints its id.
#   create-slice N item  the same for a child item of an XL: the next number, with `Child of: N`, not a slice.
#   children N        one line per slice or child item of N, in the order filed: `<id>\t<open|closed>\t<blockers>\t<title>`.
#                     `closed` is the last status. The blockers are the ids of the item's `After:` line, or `-`. Prints nothing
#                     when there is none.
#   move N STATUS [--close]
#                     STATUS is one line of statuses.txt (see `statuses`). An unknown one exits 2 and lists the known ones.
#                     `--close` is accepted and changes nothing: a file has no open or closed state.
#   statuses          print the allowed statuses, one per line.
#   search TEXT       one `<id> <title>` line for each item not in the last status whose title or body holds TEXT
#                     (a fixed string, case as given), in id order.
#   set-spec-link N URL
#                     make the kit's `Spec: ` line in the body read `Spec: URL`, adding it after a blank line when absent. Only
#                     that line changes, and the file is replaced atomically. The kit's line holds nothing but a link to a
#                     `spec.md` under docs/features/ at a full commit; any other `Spec: ` line is a person's and stays, as
#                     does one in a fenced code block. Two of the kit's, or an unclosed fence with none, are refused. Needs `perl`.
#   check-spec-link N URL
#                     exit 0 when the body holds exactly that one line, else 1. Writes nothing.
#   Both exit 3 where there is no record of the item: only the coordinator's clone, which holds it, can confirm its link.
#   file-bug SEV      SEV is Bug or Critical. stdin: the title, then the description. Files an item with the next number.
#
# Exit codes
#   0  done.
#   1  `show`, `create-slice`, `children` or `move` of an item that does not exist; `size` of an item with no size; a spec link that is
#      missing, different, or ambiguous.
#   2  it could not decide: no command or an unknown one, a bad id, size, status or severity, an empty title, no
#      search text, or a missing `jq` when the adapter sets keys. Nothing is written.
#   3  a spec link of an item with no record in this clone.
#
# Never
#   Deletes an item, rewrites a status line, or changes an item beyond its `Spec: ` line. Puts text from stdin or an argument into a shell command.
set -eu

readonly EXIT_NOT_FOUND=1
readonly EXIT_NO_RECORD=3
readonly EXIT_USAGE=2
readonly DECIMAL=10
readonly SLICE_MAX_ARGS=2
readonly MOVE_ARGS=2
readonly MOVE_MAX_ARGS=3
readonly ADAPTER_NAME="agent-kit.json"
readonly DEFAULT_PRIVATE_DIR="private"
readonly NEED_JQ="jq"
readonly TRACKER_DIR="tracker"
readonly ITEMS_DIR="items"
readonly ITEM_EXT=".md"
readonly STATUS_LOG="status.md"
readonly STATUSES_FILE="statuses.txt"
readonly OLD_STATUSES="backlog to-do planning in-progress review dev-testing ready-for-release done"
readonly STATUS_NEW="backlog"
readonly HEADER_SIZE="Size"
readonly SLICE_KIND_ITEM="item"
readonly FLAG_CLOSE="--close"
readonly ID_PATTERN='^[A-Za-z0-9._-]+$'
readonly NUMBER_PATTERN='^[0-9]+$'
readonly SIZE_PATTERN='^(XS|S|M|L|XL)$'
readonly SEVERITY_PATTERN='^(Bug|Critical)$'
readonly CMD_NEW="new"
readonly CMD_SHOW="show"
readonly CMD_SIZE="size"
readonly CMD_CREATE_SLICE="create-slice"
readonly CMD_CHILDREN="children"
readonly HEADER_SLICE_OF="Slice of" HEADER_CHILD_OF="Child of"
readonly AFTER_LABEL="After:"
readonly STATE_OPEN="open" STATE_CLOSED="closed" NO_BLOCKERS="-"
readonly CMD_MOVE="move"
readonly CMD_STATUSES="statuses"
readonly CMD_SEARCH="search"
readonly CMD_FILE_BUG="file-bug"
readonly CMD_SET_SPEC_LINK="set-spec-link"
readonly CMD_CHECK_SPEC_LINK="check-spec-link"
readonly SPEC_ARGS=2
readonly NEED_PERL="perl"
readonly SPEC_LINE_PREFIX="Spec: "
readonly SPEC_URL_PATTERN='^https://[^[:space:][:cntrl:]]+$'
# What the kit itself writes: a spec under docs/features/ at one commit. Any other `Spec: ` line is a person's and stays.
readonly SPEC_KIT_URL='https://[A-Za-z0-9.-]+(:[0-9]+)?(/[^/?#\\\s]+)+/blob/([0-9a-f]{40}|[0-9a-f]{64})/docs/features/[^?#\\\s]+/spec[.]md'
readonly SPEC_SAME="same"
readonly SPEC_CHANGED="changed"
readonly SPEC_AMBIGUOUS="ambiguous"
# Arguments: URL, prefix, the pattern of a kit link, the three state words, the item file, the file to write.
# Prints the state. The body starts after the first empty line; a fenced line is not the kit's line; every byte but that line stays.
readonly SPEC_PERL='
  my ($url, $prefix, $kit, $same, $changed, $ambiguous, $in, $out) = @ARGV;
  open my $r, "<:raw", $in or die "cannot read $in: $!\n";
  my @lines = <$r>;
  my $head = @lines;
  for my $i (1 .. $#lines) { if ($lines[$i] =~ /\A\r?\n\z/) { $head = $i + 1; last } }
  my @body = splice @lines, $head;
  my ($fence, @hits);
  for my $i (0 .. $#body) {
    (my $t = $body[$i]) =~ s/\r?\n\z|\r\z//;
    my ($m, $rest) = $t =~ /\A {0,3}(`{3,}|~{3,})(.*)\z/;
    if (!defined $fence) {
      if (defined $m && (index($m, "~") == 0 || index($rest, "`") < 0)) { $fence = $m }
      elsif ($t eq $prefix . $url || $t =~ /\A\Q$prefix\E[ \t]*(?:$kit)[ \t]*\z/) { push @hits, $i }
    } elsif (defined $m && substr($m, 0, 1) eq substr($fence, 0, 1) && length($m) >= length($fence) && $rest =~ /\A\s*\z/) {
      undef $fence;
    }
  }
  if (@hits > 1 || (!@hits && defined $fence)) { print $ambiguous; exit }
  my $want = $prefix . $url;
  my $state = $changed;
  my $body = join "", @body;
  if (@hits) {
    my ($text, $end) = $body[$hits[0]] =~ /\A(.*?)(\r?\n|\r)?\z/s;
    if ($text eq $want) { $state = $same } else { $body[$hits[0]] = $want . ($end // ""); $body = join "", @body }
  } else {
    my $nl = (join "", @lines, @body) =~ /\r\n/ ? "\r\n" : "\n";
    my $all = join "", @lines, @body;
    if ($all =~ /(\A|\n)\r?\n\z/) { $body .= $want . $nl }
    elsif ($all =~ /\n\z/) { $body .= $nl . $want . $nl }
    else { $body .= $nl . $nl . $want }
  }
  if ($out ne "") {
    open my $w, ">:raw", $out or die "cannot write $out: $!\n";
    print {$w} @lines, $body or die "cannot write $out: $!\n";
    close $w or die "cannot write $out: $!\n";
  }
  print $state;'

die() { echo "tracker file.sh: $1" >&2; exit "${2:-$EXIT_USAGE}"; }

store() {   # the tracker folder in the main worktree
  local common main file="" pd="$DEFAULT_PRIVATE_DIR" top
  common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || die "not inside a git repository"
  main="$(dirname "$common")"
  if [ -n "${AGENT_KIT_PROJECT:-}" ] && [ -f "$AGENT_KIT_PROJECT" ]; then
    file="$AGENT_KIT_PROJECT"
  else
    top="$(git rev-parse --show-toplevel)"
    if [ -f "$top/$ADAPTER_NAME" ]; then file="$top/$ADAPTER_NAME"
    elif [ -f "$main/$DEFAULT_PRIVATE_DIR/$ADAPTER_NAME" ]; then file="$main/$DEFAULT_PRIVATE_DIR/$ADAPTER_NAME"; fi
  fi
  if [ -n "$file" ]; then
    command -v "$NEED_JQ" >/dev/null 2>&1 || die "jq is not installed (this script reads the adapter with it)"
    pd="$(jq -r --arg d "$DEFAULT_PRIVATE_DIR" '.private_dir // $d' "$file")"
  fi
  printf '%s/%s/%s\n' "$main" "$pd" "$TRACKER_DIR"
}

valid_id() {
  case "$1" in ''|.*|*..*) die "bad id '$1'" ;; esac
  [[ "$1" =~ $ID_PATTERN ]] || die "bad id '$1'"
}

item_file() { valid_id "$1"; printf '%s/%s/%s%s\n' "$dir" "$ITEMS_DIR" "$1" "$ITEM_EXT"; }

need_item() { valid_id "$1"; [ -f "$(item_file "$1")" ] || die "item $1 not found in $dir/$ITEMS_DIR" "$EXIT_NOT_FOUND"; }

header() { awk -v k="$2" 'NR == 1 { next } /^$/ { exit } index($0, k ": ") == 1 { print substr($0, length(k ": ") + 1); exit }' "$1"; }

next_number() {   # one more than the highest all-digit id
  local n=0 f b
  for f in "$dir/$ITEMS_DIR"/*"$ITEM_EXT"; do
    [ -e "$f" ] || continue
    b="${f##*/}"; b="${b%"$ITEM_EXT"}"
    [[ "$b" =~ $NUMBER_PATTERN ]] && [ "$((${DECIMAL}#$b))" -gt "$n" ] && n="$((${DECIMAL}#$b))"
  done
  echo $((n + 1))
}

write_item() {   # write_item ID HEADER-LINES...: stdin is the title, then the body
  local id="$1" title body f; shift
  IFS= read -r title || title=""
  [ -n "${title//[[:space:]]/}" ] || die "the title (the first line of stdin) is empty"
  body="$(cat)"
  f="$(item_file "$id")"
  mkdir -p "$dir/$ITEMS_DIR"
  { printf '%s\n' "$title"; for h in "$@"; do printf '%s\n' "$h"; done; printf '\n%s\n' "$body"; } >"$f"
}

add_status() { printf '%s %s\n' "$1" "$2" >>"$dir/$STATUS_LOG"; }

statuses_file() {   # the project's statuses, made with the eight defaults on first use
  local f="$dir/$STATUSES_FILE" s
  if [ ! -f "$f" ]; then
    mkdir -p "$dir"
    for s in $OLD_STATUSES; do printf '%s\n' "$s"; done >"$f"
  fi
  printf '%s\n' "$f"
}

move_item() {   # move_item N STATUS: the item must exist and STATUS be one of statuses.txt
  local f line known=""
  need_item "$1"
  f="$(statuses_file)"
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    known="$known${known:+, }$line"
    [ "$line" != "$2" ] || known_ok=1
  done <"$f"
  [ -n "${known_ok:-}" ] || die "bad status '$2' (known: $known)"
  add_status "$1" "$2"
}

status_of() { [ -f "$dir/$STATUS_LOG" ] && awk -v id="$1" '$1 "" == id "" { s = $2 } END { print s }' "$dir/$STATUS_LOG"; }

# blockers FILE: the ids of the body's `After:` line, comma separated; reasons in brackets are not ids.
blockers() {
  awk -v label="$AFTER_LABEL" '
    !body { if (/^\r?$/) body = 1; next }
    index($0, label) == 1 {
      s = substr($0, length(label) + 1)
      while (gsub(/\([^()]*\)/, "", s)) {}
      gsub(/[ \t]and[ \t]|&/, ",", s)
      n = split(s, part, ",")
      for (i = 1; i <= n; i++) {
        t = part[i]; sub(/^[ \t#]+/, "", t)
        if (!match(t, /^[A-Za-z0-9._-]+/)) continue
        id = substr(t, 1, RLENGTH); sub(/[._-]+$/, "", id)
        if (id ~ /[0-9]/) out = out (out == "" ? "" : ",") id
      }
      print out; exit
    }' "$1"
}

subtask_ids() {   # every item id, in the order filed (status.md), then any item with no status line
  {
    [ ! -f "$dir/$STATUS_LOG" ] || awk '{ print $1 }' "$dir/$STATUS_LOG"
    for f in "$dir/$ITEMS_DIR"/*"$ITEM_EXT"; do
      [ -e "$f" ] || continue
      f="${f##*/}"; printf '%s\n' "${f%"$ITEM_EXT"}"
    done | sort -V
  } | awk '!seen[$0]++'
}

children() {   # children N
  local id f last state after title
  need_item "$1"
  last="$(awk 'NF { s = $0 } END { print s }' "$(statuses_file)")"
  while IFS= read -r id; do
    f="$dir/$ITEMS_DIR/$id$ITEM_EXT"
    [ -f "$f" ] || continue
    [ "$(header "$f" "$HEADER_SLICE_OF")" = "$1" ] || [ "$(header "$f" "$HEADER_CHILD_OF")" = "$1" ] || continue
    state="$STATE_OPEN"; [ "$(status_of "$id")" != "$last" ] || state="$STATE_CLOSED"
    after="$(blockers "$f")"
    title="$(awk 'NR == 1 { gsub(/[[:cntrl:]]+/, " "); print; exit }' "$f")"
    printf '%s\t%s\t%s\t%s\n' "$id" "$state" "${after:-$NO_BLOCKERS}" "$title"
  done < <(subtask_ids)
}

need_record() {   # need_record N: the item of a spec link, which only the clone that files the items holds
  valid_id "$1"
  [ -f "$(item_file "$1")" ] \
    || die "no local record of item $1 in $dir/$ITEMS_DIR: only the coordinator's clone can confirm its spec link" "$EXIT_NO_RECORD"
}

spec_state() {   # spec_state FILE URL OUT: the state word; OUT, when not empty, gets the edited file
  command -v "$NEED_PERL" >/dev/null 2>&1 || die "perl is not installed"
  "$NEED_PERL" -e "$SPEC_PERL" -- "$2" "$SPEC_LINE_PREFIX" "$SPEC_KIT_URL" "$SPEC_SAME" "$SPEC_CHANGED" "$SPEC_AMBIGUOUS" "$1" "$3" \
    || die "could not read or write $1" "$EXIT_NOT_FOUND"
}

refuse_ambiguous() {   # refuse_ambiguous STATE FILE
  [ "$1" != "$SPEC_AMBIGUOUS" ] \
    || die "$2 has more than one '$SPEC_LINE_PREFIX' line with a spec link, or an unclosed code fence: nothing changed. Fix it by hand" "$EXIT_NOT_FOUND"
}

check_spec_link() {   # check_spec_link N URL
  local f state
  need_record "$1"
  f="$(item_file "$1")"
  state="$(spec_state "$f" "$2" "")"
  refuse_ambiguous "$state" "$f"
  [ "$state" = "$SPEC_SAME" ] || exit "$EXIT_NOT_FOUND"
}

set_spec_link() {   # set_spec_link N URL; tmp is global: the EXIT trap reads it after this returns
  local f state
  need_record "$1"
  f="$(item_file "$1")"
  tmp="$(mktemp "$f.XXXXXX")" || die "could not make a temporary file beside $f" "$EXIT_NOT_FOUND"
  trap 'rm -f "$tmp"' EXIT
  cp -p "$f" "$tmp"   # the new file keeps the old one's mode
  state="$(spec_state "$f" "$2" "$tmp")"
  refuse_ambiguous "$state" "$f"
  [ "$state" = "$SPEC_SAME" ] || mv "$tmp" "$f"
}

cmd="${1:-}"
[ $# -eq 0 ] || shift
case "$cmd" in
  "$CMD_NEW"|"$CMD_SHOW"|"$CMD_SIZE"|"$CMD_CREATE_SLICE"|"$CMD_CHILDREN"|"$CMD_MOVE"|"$CMD_STATUSES"|"$CMD_SEARCH"|"$CMD_FILE_BUG"|"$CMD_SET_SPEC_LINK"|"$CMD_CHECK_SPEC_LINK") dir="$(store)" ;;
  '') die "usage: file.sh new [SIZE] | show N | size N | create-slice N [item] | children N | file-bug Bug|Critical | move N STATUS [--close] | statuses | search TEXT | set-spec-link N URL | check-spec-link N URL" ;;
  *) die "unknown command (usage: file.sh new | show | size | create-slice | children | file-bug | move | statuses | search | set-spec-link | check-spec-link)" ;;
esac

case "$cmd" in
  "$CMD_NEW")
    size="${1:-}"; hdr=()
    if [ -n "$size" ]; then
      [[ "$size" =~ $SIZE_PATTERN ]] || die "bad size '$size' (XS S M L XL)"
      hdr+=("$HEADER_SIZE: $size")
    fi
    id="$(next_number)"
    write_item "$id" ${hdr[@]+"${hdr[@]}"}
    add_status "$id" "$STATUS_NEW"
    echo "$id"
    ;;
  "$CMD_SHOW")
    [ $# -eq 1 ] || die "usage: file.sh show N"
    need_item "$1"
    author="$(git config user.name 2>/dev/null | tr -d '[:cntrl:]')" || author=""
    STATE="$(status_of "$1" || true)" AUTHOR="${author:-unknown}" awk '
      function who() { print "author: " ENVIRON["AUTHOR"]; print "written-by: owner"; said = 1 }
      NR > 1 && !said && /^\r?$/ { who(); print ""; next }
      NR > 1 && !said && /^(author|written-by): / { next }
      { print }
      NR == 1 && ENVIRON["STATE"] != "" { print "status: " ENVIRON["STATE"] }
      END { if (!said) who() }' "$(item_file "$1")"
    ;;
  "$CMD_SIZE")
    [ $# -eq 1 ] || die "usage: file.sh size N"
    need_item "$1"
    s="$(header "$(item_file "$1")" "$HEADER_SIZE")"
    [[ "$s" =~ $SIZE_PATTERN ]] || exit "$EXIT_NOT_FOUND"
    echo "$s"
    ;;
  "$CMD_CREATE_SLICE")
    [ $# -ge 1 ] && [ $# -le "$SLICE_MAX_ARGS" ] || die "usage: file.sh create-slice N [item]"
    need_item "$1"
    if [ "${2:-}" = "$SLICE_KIND_ITEM" ]; then
      id="$(next_number)"; write_item "$id" "Child of: $1"
    elif [ -z "${2:-}" ]; then
      k=1; while [ -e "$(item_file "$1.$k")" ]; do k=$((k + 1)); done
      id="$1.$k"; write_item "$id" "Slice of: $1"
    else
      die "usage: file.sh create-slice N [item]"
    fi
    add_status "$id" "$STATUS_NEW"
    echo "$id"
    ;;
  "$CMD_CHILDREN")
    [ $# -eq 1 ] || die "usage: file.sh children N"
    children "$1"
    ;;
  "$CMD_MOVE")
    [ $# -ge "$MOVE_ARGS" ] && [ $# -le "$MOVE_MAX_ARGS" ] || die "usage: file.sh move N STATUS [--close]"
    [ $# -eq "$MOVE_ARGS" ] || [ "$3" = "$FLAG_CLOSE" ] || die "usage: file.sh move N STATUS [--close]"
    move_item "$1" "$2"
    ;;
  "$CMD_STATUSES")
    [ $# -eq 0 ] || die "usage: file.sh statuses"
    cat "$(statuses_file)"
    ;;
  "$CMD_SEARCH")
    [ $# -eq 1 ] && [ -n "$1" ] || die "usage: file.sh search TEXT"
    [ -d "$dir/$ITEMS_DIR" ] || exit 0
    last="$(awk 'NF { s = $0 } END { print s }' "$(statuses_file)")"
    for f in "$dir/$ITEMS_DIR"/*"$ITEM_EXT"; do
      [ -e "$f" ] || continue
      id="${f##*/}"; id="${id%"$ITEM_EXT"}"
      [ "$(status_of "$id")" != "$last" ] || continue
      # title and body only: a fixed-string match, with the text passed through the environment so awk reads no escapes
      if TEXT="$1" awk 'NR == 1 { if (index($0, ENVIRON["TEXT"])) f = 1; next } body { if (index($0, ENVIRON["TEXT"])) f = 1; next } /^$/ { body = 1 } END { exit !f }' "$f"; then
        printf '%s %s\n' "$id" "$(head -n 1 "$f")"
      fi
    done | sort -V
    ;;
  "$CMD_SET_SPEC_LINK"|"$CMD_CHECK_SPEC_LINK")
    [ $# -eq "$SPEC_ARGS" ] || die "usage: file.sh $cmd N URL"
    [[ "$2" =~ $SPEC_URL_PATTERN ]] || die "the URL must be one https address with no spaces"
    if [ "$cmd" = "$CMD_SET_SPEC_LINK" ]; then set_spec_link "$1" "$2"; else check_spec_link "$1" "$2"; fi
    ;;
  "$CMD_FILE_BUG")
    [ $# -eq 1 ] || die "usage: file.sh file-bug Bug|Critical"
    [[ "$1" =~ $SEVERITY_PATTERN ]] || die "bad severity '$1' (Bug or Critical)"
    id="$(next_number)"; write_item "$id" "Severity: $1"
    add_status "$id" "$STATUS_NEW"
    echo "$id"
    ;;
esac
