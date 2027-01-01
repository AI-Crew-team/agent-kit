#!/usr/bin/env bash
# Four things in the kit's shell code that work on one system and fail on another:
#  - a basic tool called by its path in /usr/bin. Alpine has grep, sed, stat and others in /bin only. `command -p grep` finds
#    the system's own one everywhere.
#  - `... | grep -q` under pipefail. grep ends at its hit; a command that then still writes runs into the closed pipe, and
#    the hit reads as none. cut of coreutils 9.11, sed on Alpine and bash's own printf write line by line, so a short text
#    is enough. `grep -q TEXT < <(cut ...)` and `grep -q TEXT <<<"$text"` have no such race. In kit/bin a sourced file
#    counts too: the script that sources it sets pipefail.
#  - a quoted replacement inside outer quotes: "${x//a/"$b"}". bash 3.2 writes the inner quotes into the text. In an
#    assignment without outer quotes, x=${x//a/"$b"}, both versions agree, and a command argument goes through a variable.
#    The quotes are counted from the start of each line, line by line: a string that runs over lines is not followed.
#  - a repetition count over 255, such as `.{0,300}`. The grep of a Mac refuses it, Linux accepts it. A count held in a
#    variable counts when the same file gives that variable a number. Perl patterns (`qr/`) may go higher.
# Comments and the texts of messages do not count, nor do the tests of the hooks. The last two rules read tests/ too.
# reads: kit agent-kit install.sh packaging bin tests
source "$(dirname "$0")/../lib/lib.sh"
readonly TOOLS='grep|sed|stat|mktemp|date|ps|cut|sort|cat|ln|cp|mv|rm|mkdir|chmod|sleep|uname|ls|tar|true|false'
# At the start of a command: the line, a pipe, a list, a substitution or a condition comes before it.
readonly BY_PATH="(^[[:space:]]*|[|;&(!][[:space:]]*|(if|then|do|else|while|until|exec)[[:space:]]+)/usr/bin/($TOOLS)([[:space:]]|\$)"
readonly PIPE_RACE='[^|]\|[[:space:]]*(command -p )?grep -[[:alnum:]]*q'
readonly BAD_PATH_LINES=$'1\n2\n3' BAD_PIPE_LINES=$'4\n5' BAD_QUOTE_LINES=$'6\n7\n8\n9\n10\n11\n12\n13\n14'
readonly BAD_REPEAT_LINES=$'1\n3\n4\n5' MAX_REPEAT=255
# this file holds the bad samples
readonly THIS_SUITE=tests/repo/portable-tools.test.sh
# the length of "${" and "$(", and the fields of a hit that name its place
readonly PAIR_LENGTH=2 FILE_AND_LINE=1,2
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

offenders() {   # offenders REGEX FILE...: file:line of each hit that is not in a comment
  local re="$1"; shift
  grep -HnE -- "$re" "$@" 2>/dev/null | grep -vE '^[^:]*:[0-9]+:[[:space:]]*#' || true
}

# quoted_replacements FILE...: file:line of each replacement with a double quote of its own, in an expansion that stands in
# double quotes. A stack of what is open: c code, s $( or ( , d double quotes, p an expansion. Comments are left out.
# LC_ALL=C: the awk of macOS stops at a byte sequence that is no character, and the files after it would not be read.
quoted_replacements() {
  LC_ALL=C awk -v pair="$PAIR_LENGTH" '
    function push(k) { kind[++n] = k }
    # opens "${...": whether it stands in outer quotes, and whether a replacement follows its name and index
    function expansion(   outer, c, open) {
      outer = kind[n] == "d" || (kind[n] == "p" && quoted[n])
      push("p"); quoted[n] = outer; part[n] = ""; i += pair
      if (substr($0, i, 1) ~ /[#!]/) i++
      while (substr($0, i, 1) ~ /[A-Za-z0-9_@*]/) i++
      if (substr($0, i, 1) == "[") {
        open = 0
        do { c = substr($0, i++, 1); if (c == "[") open++; else if (c == "]") open-- } while (open && i <= length($0))
      }
      if (substr($0, i, 1) == "/") { part[n] = "pattern"; i++; if (substr($0, i, 1) ~ /[\/#%]/) i++ }
      i--
    }
    {
      n = 1; kind[1] = "c"; hit = 0
      for (i = 1; i <= length($0); i++) {
        c = substr($0, i, 1); k = kind[n]; two = substr($0, i, pair)
        if (k == "q") { if (c == "\047") n--; continue }
        if (c == "\\") { i++; continue }
        if (two == "${") { expansion(); continue }
        if (two == "$(") { push("s"); i++; continue }
        if (k == "d") { if (c == "\"") n--; continue }
        if (c == "\"") { if (k == "p" && part[n] == "replacement" && quoted[n]) hit = 1; push("d"); continue }
        if (k == "p") {
          if (c == "}") n--
          else if (c == "/" && part[n] == "pattern") part[n] = "replacement"
          else if (c == "\047" && !(quoted[n] && part[n] != "pattern")) push("q")
          continue
        }
        if (c == "\047") { push("q"); continue }
        if (c == "#" && (i == 1 || substr($0, i - 1, 1) ~ /[ \t]/)) break
        if (c == "(") push("s")
        else if (c == ")" && k == "s") n--
      }
      if (hit) print FILENAME ":" FNR ":" $0
    }' "$@"
}

# long_repeats FILE...: file:line of each {n,m} with a count over what every grep takes, outside comments
long_repeats() {
  perl -e '
    my $max = shift;
    my $count = qr/\d+|\$\{?[A-Za-z_]\w*\}?/;
    for my $f (@ARGV) {
      open my $h, "<", $f or next; my @lines = <$h>; close $h;
      my %value;
      for (@lines) { while (/\b([A-Za-z_]\w*)=(\d+)\b/g) { $value{$1} = $2 if $2 > ($value{$1} // 0) } }
      for my $i (0 .. $#lines) {
        next if $lines[$i] =~ /^\s*#|qr\//;
        (my $s = $lines[$i]) =~ tr/"\x27//d;
        my $hit = 0;
        while ($s =~ /\{($count)?(,?)($count)?\}/g) {
          my ($low, $comma, $high) = ($1, $2, $3);
          next unless $comma || ($low // "") =~ /^\$/;
          for my $c (grep { defined } $low, $high) {
            my $n = $c =~ /^\d+$/ ? $c : $c =~ /([A-Za-z_]\w*)/ ? $value{$1} // 0 : 0;
            $hit = 1 if $n > $max;
          }
        }
        print "$f:", $i + 1, "\n" if $hit;
      }
    }' "$MAX_REPEAT" "$@"
}

cat >"$tmp/bad-repeat.sh" <<'BAD'
grep -E 'a.{0,300}b' f
readonly WIDE=400
has "x" "a[^.]{0,${WIDE}}b" "$t"
has "x" 'a.{0,'"$WIDE"'}b' "$t"
grep -E "x{$WIDE}" f
BAD
cat >"$tmp/good-repeat.sh" <<'GOOD'
# a.{0,300}b
readonly NEAR=255 BIG=1000
grep -E "a.{0,$NEAR}.{0,$NEAR}b" f
echo "${BIG}" "{$BIG_UNSET}" '{2019}'
[ qr/a{0,256}/ ]
GOOD
check "the long counts in the bad sample are found" "$BAD_REPEAT_LINES" "$(long_repeats "$tmp/bad-repeat.sh" | cut -d: -f2)"
check "the good sample of counts is clean" "" "$(long_repeats "$tmp/good-repeat.sh")"

cat >"$tmp/bad.sh" <<'BAD'
if entries | /usr/bin/grep -q x; then :; fi
/usr/bin/stat -c %a f
x="$(/usr/bin/mktemp -d)"
cut -f1 f | grep -qxF -- "$1"
printf '%s\n' "$text" | grep -Eiq x
echo "${x/A/"B"}"
l="${l//"A"/"B"}"
l="${l//"A"/", $b]"}"
l="${l/#A/"B"}"; m="${m/%A/x"B"}"
y="${x[1]//A/"B"}"
y="text before ${x//A/"$B"} and after"
f "$a" "${x//"$A"/"$B"}"
y="$(f "${x/A/"B"}")"
y="${z:-${x/A/"B"}}"
BAD
cat >"$tmp/good.sh" <<'GOOD'
# /usr/bin/grep in a comment; cut -f1 f | grep -q x
echo "use /usr/bin/grep -rS"
command -p grep -q x f
grep -qxF -- "$1" < <(cut -f1 f)
cut -f1 f | sort
grep -q x f || grep -qF y f
l=${l//"$A"/"$B"}
f "$a"; l=${l//"$A"/"$B"}
y="${x//"$A"/$B}"
esc="${esc//\"/\\\"}"
y="${text//@A@/$(f "$b")}"
y="${x:-"$b"}"; z="${x//\//_}"
echo "a" # "${x/A/"B"}"
GOOD
check "the paths in the bad sample are found" "$BAD_PATH_LINES" "$(offenders "$BY_PATH" "$tmp/bad.sh" | cut -d: -f2)"
check "the race in the bad sample is found" "$BAD_PIPE_LINES" "$(offenders "$PIPE_RACE" "$tmp/bad.sh" | cut -d: -f2)"
check "the quoted replacements in the bad sample are found" "$BAD_QUOTE_LINES" "$(quoted_replacements "$tmp/bad.sh" | cut -d: -f2)"
check "the good sample is clean" "" "$(offenders "$BY_PATH" "$tmp/good.sh")$(offenders "$PIPE_RACE" "$tmp/good.sh")$(quoted_replacements "$tmp/good.sh")"

# shell_file PATH: by its name or its first line
shell_file() { case "$1" in *.sh) ;; *) head -n 1 "$src/$1" 2>/dev/null | grep -E '^#!.*sh$' >/dev/null ;; esac; }

files=() racing=()
while IFS= read -r f; do
  case "$f" in */test.sh) continue ;; esac
  ! shell_file "$f" || files+=("$src/$f")
  case "$f" in kit/bin/*.sh) racing+=("$src/$f") ;; *) ! grep -q pipefail "$src/$f" || racing+=("$src/$f") ;; esac
done < <(cd "$src" && find kit bin packaging agent-kit install.sh -type f)
[ "${#files[@]}" -gt 0 ] || { echo "  no shell files found"; fails=$((fails + 1)); }
quoting=("${files[@]}")
while IFS= read -r f; do
  if [ "$f" != "$THIS_SUITE" ] && shell_file "$f"; then quoting+=("$src/$f"); fi
done < <(cd "$src" && find tests -type f)
check "no quoted replacement stands inside outer quotes" "" "$(quoted_replacements "${quoting[@]}" | sed "s|^$src/||" | cut -d: -f"$FILE_AND_LINE")"
check "no repetition count is over $MAX_REPEAT" "" "$(long_repeats "${quoting[@]}" | sed "s|^$src/||")"
check "no basic tool is called by its path in /usr/bin" "" "$(offenders "$BY_PATH" "${files[@]}")"
check "nothing is piped into grep -q where pipefail is on" "" "$(offenders "$PIPE_RACE" "${racing[@]}")"
echo "$fails failed"; exit "$fails"
