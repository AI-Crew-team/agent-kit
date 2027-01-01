#!/usr/bin/env perl
# Every phrase of the merge approval, in one process: the messages of a case against the letters of the requests that may
# merge after them (tables.pl, rule.pl). Run by ../merge-phrases.test.sh, which sets MA_KIT (the kit) and LP (request.sh's
# link pattern, for rest.pl). Prints each failing case, then the counts; exit 1 on a failure, an empty table or no case.
use strict;
use warnings;
use FindBin qw($Bin);

require "$ENV{MA_KIT}/hooks/merge-word/rest.pl";
require "$ENV{MA_KIT}/hooks/merge-word/asks.pl";
require "$Bin/rule.pl";
require "$Bin/tables.pl";

my (%seen, $run, $repeats, $failed);
$run = $repeats = $failed = 0;
my @tables = Tables::tables();
die "merge-phrases: no table\n" unless @tables;
for my $table (@tables) {
  my ($name, $cases) = @$table;
  unless (@$cases) { print "  $name: the table is empty\n"; $failed++; next }
  for my $case (@$cases) {
    my ($group, $messages, $want, $folder, $layout) = @$case;
    $group =~ s/\n/\\n/g;
    my $shown = join ' | ', map { "$_->[0]:" . ($_->[1] // '') } @$messages;
    my $key = join "\0", $folder, (map { "@$_" } map { $layout->{$_} } sort keys %$layout), $shown;
    if (exists $seen{$key}) {
      $repeats++;
      next if $seen{$key} eq $want;
      print "  $group: one case, expected '$seen{$key}' and '$want': $shown\n";
      $failed++;
      next;
    }
    $seen{$key} = $want;
    $run++;
    my $got = Rule::may_merge($messages, $folder, $layout);
    next if $got eq $want;
    (my $flat = $shown) =~ s/\n/\\n/g;
    print "  $group: in $folder, after [$flat] expected '$want', got '$got'\n";
    $failed++;
  }
}
print "merge-phrases: $run cases run, $repeats repeats, $failed failed\n";
exit($failed || !$run ? 1 : 0);
