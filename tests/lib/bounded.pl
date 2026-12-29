#!/usr/bin/env perl
# bounded.pl SECONDS COMMAND [ARG...]: runs the command; one still running after SECONDS is killed with its children, with a line
# on stderr and exit 124 (as timeout(1), which macOS lacks). Else the command's own exit code.
use strict;
use warnings;
use constant EXIT_HUNG    => 124;
use constant EXIT_NO_EXEC => 127;
use constant STATUS_SHIFT => 8;

my ($seconds, @command) = @ARGV;
die "usage: bounded.pl SECONDS COMMAND [ARG...]\n" unless @command;
my $child = fork;
die "bounded.pl: cannot fork: $!\n" unless defined $child;
if (!$child) {
    setpgrp;
    exec @command;
    exit EXIT_NO_EXEC;
}
local $SIG{ALRM} = sub {
    kill 'KILL', -$child;
    print STDERR "did not end in ${seconds}s\n";
    exit EXIT_HUNG;
};
alarm $seconds;
waitpid $child, 0;
exit($? >> STATUS_SHIFT);
