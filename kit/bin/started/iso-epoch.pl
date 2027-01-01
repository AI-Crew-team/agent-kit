#!/usr/bin/env perl
# iso-epoch.pl TEXT: prints the epoch seconds of a time as docker writes it: 2026-12-18T12:46:41.841446263Z,
# 2026-12-31T12:56:56+02:00 or 2026-12-18 12:46:41.84 +0000 UTC. Exit 1 and no output for anything else. Core Perl only.
use strict;
use warnings;
use Time::Local qw(timegm);

my $SECONDS_PER_HOUR = 3600;
my $SECONDS_PER_MINUTE = 60;
my $text = shift // '';
$text =~ /^\s*(\d{4})-(\d\d)-(\d\d)[T ](\d\d):(\d\d):(\d\d)(?:\.\d+)?\s*(Z|[+-]\d\d:?\d\d)?/ or exit 1;
my ($year, $month, $day, $hour, $minute, $second, $zone) = ($1, $2, $3, $4, $5, $6, $7);
my $epoch = eval { timegm($second, $minute, $hour, $day, $month - 1, $year) };
defined $epoch or exit 1;
if (defined $zone && $zone =~ /^([+-])(\d\d):?(\d\d)$/) {
  my $offset = $2 * $SECONDS_PER_HOUR + $3 * $SECONDS_PER_MINUTE;
  $epoch += $1 eq '-' ? $offset : -$offset;
}
print "$epoch\n";
