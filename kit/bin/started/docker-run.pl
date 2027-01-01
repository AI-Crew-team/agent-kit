#!/usr/bin/env perl
# docker-run.pl SECONDS COMMAND [ARG...]: runs COMMAND (the docker client) for at most SECONDS and reaps it. At the limit it ends the
# client with TERM, then KILL half a second later, because a Go program ignores SIGALRM and may ignore TERM. The same happens when
# this runner gets TERM, INT, HUP or ALRM, so no client stays behind when `started` is ended from outside. Output and input pass
# through. Exit codes: the client's own; 128 + the signal when it died of one; 142 at the limit; 143 when this runner was ended; 127
# when COMMAND cannot start.
# Core Perl only (Time::HiRes when the perl has it).
use strict;
use warnings;
use POSIX qw(WNOHANG);

my $EXIT_LIMIT = 142;
my $EXIT_NOT_FOUND = 127;
my $EXIT_SIGNAL_BASE = 128;
my $SIGNAL_MASK = 127;
my $STATUS_SHIFT = 8;
my $KILL_GRACE_S = 0.5;
my $REAP_S = 5;
my $EXIT_ENDED = 143;
my $POLL_S = 0.02;
my @ENDING = qw(TERM INT HUP ALRM);

my ($limit, @command) = @ARGV;
exit $EXIT_NOT_FOUND unless defined $limit && $limit =~ /^\d+$/ && @command;
my $now = eval { require Time::HiRes; \&Time::HiRes::time } || sub { time };

my $child = fork();
exit $EXIT_NOT_FOUND unless defined $child;
if ($child == 0) {
  { no warnings 'exec'; exec { $command[0] } @command; }
  POSIX::_exit($EXIT_NOT_FOUND);
}
my $interrupted = 0;
$SIG{$_} = sub { $interrupted = 1 } for @ENDING;

# waits for the client for up to $seconds; returns its raw status, or undef while it still runs.
sub reaped {
  my ($seconds) = @_;
  my $until = $now->() + $seconds;
  while (1) {
    my $got = waitpid($child, WNOHANG);
    return $? if $got == $child;
    return 0 if $got == -1 && !$!{EINTR};
    return undef if $now->() >= $until;
    select(undef, undef, undef, $POLL_S);
  }
}
sub exit_code {
  my ($raw) = @_;
  return $raw & $SIGNAL_MASK ? $EXIT_SIGNAL_BASE + ($raw & $SIGNAL_MASK) : $raw >> $STATUS_SHIFT;
}

my $deadline = $now->() + $limit;
while (1) {
  my $raw = reaped($POLL_S);
  exit exit_code($raw) if defined $raw;
  last if $interrupted || $now->() >= $deadline;
}
kill 'TERM', $child;
kill 'KILL', $child unless defined reaped($KILL_GRACE_S);
reaped($REAP_S);
exit($interrupted ? $EXIT_ENDED : $EXIT_LIMIT);
