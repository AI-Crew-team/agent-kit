#!/usr/bin/env bash
# Every path under kit/ can be checked out on Windows: no two differ only by case, and no name holds a character Windows
# refuses, ends in a dot or a space, or is a reserved device name (CON, NUL, COM1 ..., with or without an extension).
# reads: kit
source "$(dirname "$0")/../lib/lib.sh"
readonly KIT_PATHS="$src/kit"

# bad_names: reads paths on stdin, one per line; prints one line for each problem.
bad_names() {
  perl -CSD -e '
    my %seen;
    while (my $path = <STDIN>) {
      chomp $path;
      my $walk = "";
      for my $part (split m{/}, $path) {
        $walk = $walk eq "" ? $part : "$walk/$part";
        my $low = lc $walk;
        if (exists $seen{$low} && $seen{$low} ne $walk) { print "case: $seen{$low} and $walk\n" unless $seen{"!$walk"}++ }
        else { $seen{$low} = $walk }
        print "character: $walk\n" if $part =~ /[<>:"|?*\\\x00-\x1f]/;
        print "trailing dot or space: $walk\n" if $part =~ /[. ]$/;
        print "reserved name: $walk\n" if $part =~ /^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\..*)?$/i;
      }
    }'
}

# The check itself sees what it should, and nothing else.
for bad in 'kit/a/B.md
kit/a/b.md' 'kit/A/x
kit/a/y' 'kit/a:b' 'kit/a?.md' 'kit/x.' 'kit/x /y' 'kit/con' 'kit/NUL.txt' 'kit/d/Com1.sh' 'kit/a\b'; do
  [ -n "$(bad_names <<<"$bad")" ] || { echo "  the check misses: $bad"; fails=$((fails + 1)); }
done
good="$(bad_names <<<$'kit/console/a.md\nkit/com10.txt\nkit/a.b/.gitignore\nkit/a b/c.md')"
[ -z "$good" ] || { echo "  the check refuses good names: $good"; fails=$((fails + 1)); }

list="$(git -C "$src" -c core.quotePath=false ls-files --cached --others --exclude-standard -- kit)" || { echo "  git ls-files failed"; fails=$((fails + 1)); }
[ -d "$KIT_PATHS" ] && [ -n "$list" ] || { echo "  no paths listed under kit/"; fails=$((fails + 1)); }
found="$(bad_names <<<"$list")"
[ -z "$found" ] || { sed 's/^/  /' <<<"$found"; fails=$((fails + 1)); }
exit "$((fails > 0))"
