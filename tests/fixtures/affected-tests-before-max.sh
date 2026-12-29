#!/usr/bin/env bash
# Which existing test files can a change break? Run it in the project worktree before writing the brief's "Existing tests this change can break".
# Usage: kit/bin/affected-tests [--base REF | FILE...]
#   Lists the tracked test files (the adapter's `test_paths`, read as `test-first` reads them) that name a changed file.
#   FILE... are the changed files; --base REF takes the files changed in REF...HEAD. A test file names a changed file when it
#   holds, as a fixed string and not as a pattern, one of two things. The file's path, or its path without the extension,
#   as a whole word (a word is letters, digits, `_` and `-`) on any line. Or the file's base name without the extension, only
#   as the last segment of a path or module string: directly after a `/` or an opening quote, and directly before a closing
#   quote, or before `.EXT` and then a closing quote, whitespace or the line end (`'./index'`, `from 'index'`,
#   `source lib/index.sh`; not `'renders the index page'`). A changed file that is itself a test file is not listed for itself.
#   One level of fixtures: a test file that names a changed file and is itself named by other test files is a fixture; the
#   files that name it are listed too (`uses fixture PATH`). Nothing goes further.
#   The adapter's optional `scan_tests` is a list of test files that scan the whole repo; each tracked one is listed for any
#   change, whether or not it matches `test_paths`, except when it is the only changed file. An entry that is not a tracked
#   file prints one warning on stderr naming it; the exit code stays 0.
#   Output: one line per test file, sorted, `PATH<TAB>REASON`; the reason is `names FILE`, `uses fixture PATH` or
#   `repo-wide scan`, several joined with `; `. Nothing affected: no output. Exit 0 either way, 2 on a usage error, a
#   missing ref or an adapter with no `test_paths`. Adapter: agent-kit.json (see docs/project-adapter.md).
set -uo pipefail
source "$(dirname "$0")/lib.sh"
readonly EXIT_USAGE=2
readonly HELP_LINES='2,18p'
readonly FLAG_AND_VALUE=2
readonly OPT_BASE=--base
readonly KEY_TEST_PATHS='.test_paths[]?'
readonly KEY_SCAN_TESTS='.scan_tests[]?'
readonly KIND_CHANGED=C
readonly KIND_TEST=T
readonly KIND_SCAN=S
usage() { echo "usage: affected-tests [--base REF | FILE...]" >&2; exit "$EXIT_USAGE"; }
base="" files=()
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) sed -n "$HELP_LINES" "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    "$OPT_BASE") [ $# -ge "$FLAG_AND_VALUE" ] || usage; base="$2"; shift "$FLAG_AND_VALUE" ;;
    -*) usage ;;
    *) files+=("$1"); shift ;;
  esac
done
{ [ -n "$base" ] && [ "${#files[@]}" -gt 0 ]; } && usage
{ [ -n "$base" ] || [ "${#files[@]}" -gt 0 ]; } || usage
git rev-parse --show-toplevel >/dev/null 2>&1 || { echo "affected-tests: not in a git worktree" >&2; exit "$EXIT_USAGE"; }
cd "$(git rev-parse --show-toplevel)" || exit "$EXIT_USAGE"
globs="$(project_key "$KEY_TEST_PATHS")"
[ -n "$globs" ] || { echo "affected-tests: no \`test_paths\` key (an array of globs): put the project's test file globs under \"test_paths\" in agent-kit.json (docs/project-adapter.md)" >&2; exit "$EXIT_USAGE"; }
if [ -n "$base" ]; then
  git rev-parse --verify --quiet "$base^{commit}" >/dev/null || { echo "affected-tests: $base is not a commit here" >&2; exit "$EXIT_USAGE"; }
  while IFS= read -r -d "" f; do [ -z "$f" ] || files+=("$f"); done < <(git diff -z --name-only "$base...HEAD")
fi
test_regex=""
while IFS= read -r g; do
  [ -n "$g" ] || continue
  test_regex="${test_regex:+$test_regex|}$(glob_to_regex "$g")"
done <<GLOBS
$globs
GLOBS
scan="$(project_key "$KEY_SCAN_TESTS")"
{
  for f in "${files[@]+"${files[@]}"}"; do printf '%s\t%s\n' "$KIND_CHANGED" "$f"; done
  while IFS= read -r -d '' f; do
    [[ "$f" =~ $test_regex ]] && printf '%s\t%s\n' "$KIND_TEST" "$f"
  done < <(git ls-files -z)
  while IFS= read -r s; do
    [ -n "$s" ] || continue
    if git ls-files --error-unmatch -- "$s" >/dev/null 2>&1; then printf '%s\t%s\n' "$KIND_SCAN" "$s"
    else echo "affected-tests: scan_tests entry is not a tracked file: $s" >&2; fi
  done <<SCAN
$scan
SCAN
} | perl -e '
  my ($KC, $KT, $KS) = @ARGV;
  my (@changed, @tests, @scan, %text);
  while (my $l = <STDIN>) {
    chomp $l; my ($k, $p) = split /\t/, $l, -1;
    if ($k eq $KC) { push @changed, $p } elsif ($k eq $KT) { push @tests, $p } elsif ($k eq $KS) { push @scan, $p }
  }
  for my $t (@tests) {
    open(my $h, "<", $t) or next; local $/; my $c = <$h>; close $h; $text{$t} = defined $c ? $c : "";
  }
  my $W = q{A-Za-z0-9_-};
  sub names {   # does test file T name file F?
    my ($t, $f) = @_;
    (my $noext = $f) =~ s/\.[^.\/]*$//;
    (my $bn = $noext) =~ s{.*/}{};
    my @whole = grep { length } ($f, $noext);
    for my $line (split /\n/, $text{$t}) {
      for my $n (@whole) {
        return 1 if $line =~ /(?<![$W])\Q$n\E(?![$W])/;
      }
      next unless length $bn;
      # The bare base name counts only as the last segment of a path or module string.
      return 1 if $line =~ m{(?:(?<=/)|(?<=["\x27`]))\Q$bn\E(?:(?=["\x27`])|\.[A-Za-z0-9]+(?=["\x27`\s]|$))};
    }
    return 0;
  }
  my %why;   # test => [ [rank, reason] ]
  my $add = sub { my ($t, $rank, $reason) = @_; push @{ $why{$t} }, [$rank, $reason] };
  my %direct;
  for my $f (@changed) {
    for my $t (@tests) {
      next if $t eq $f;
      if (names($t, $f)) { $add->($t, q(a), "names $f"); $direct{$t} = 1 }
    }
  }
  for my $fx (sort keys %direct) {
    for my $t (@tests) {
      next if $t eq $fx;
      $add->($t, q(b), "uses fixture $fx") if names($t, $fx);
    }
  }
  for my $s (@scan) {
    next unless grep { $_ ne $s } @changed;
    $add->($s, q(c), "repo-wide scan");
  }
  for my $t (sort keys %why) {
    my (%seen, @r);
    for my $e (sort { $a->[0] cmp $b->[0] or $a->[1] cmp $b->[1] } @{ $why{$t} }) { push @r, $e->[1] unless $seen{$e->[1]}++ }
    print "$t\t", join("; ", @r), "\n";
  }
' "$KIND_CHANGED" "$KIND_TEST" "$KIND_SCAN"
exit 0
