# Machine-wide lock for one full check at a time: take an exclusive kernel lock on a file, run a command under it.
# Usage: perl check-lock.pl LOCKFILE TIMEOUT POLL STATUSFILE -- COMMAND [ARG...]
#   Opens LOCKFILE (creating it and its folder) and tries flock(LOCK_EX | LOCK_NB) every POLL seconds until it gets the
#   lock or TIMEOUT seconds pass. The kernel releases the lock when the last process holding the open file ends, so
#   nothing goes stale and nothing is cleaned up. COMMAND runs as a child that inherits the open file: the lock stays held
#   while the child runs even if this runner is killed. When COMMAND ends, the runner unlocks explicitly (the lock belongs to
#   the open file description, so this frees it even while a process COMMAND left behind still holds the descriptor).
#   TERM goes on to the child. INT does not: a terminal sends INT to the whole process group, so the child already gets
#   it, and a second one makes some tools force-quit; the runner keeps waiting and reports the child's status.
#   Once it holds the lock it writes "PID SECONDS-SINCE-EPOCH" into LOCKFILE, for the timeout message only; nothing reads
#   it to decide who holds the lock. A runner whose first attempt failed (it had to wait, however briefly) prints
#   `check lock: waiting for PID <n>` on stderr at once (n is the PID in LOCKFILE, `unknown` when none is written yet),
#   and `check lock: waited <N>s` when it gets the lock; N is the whole seconds waited, at least 1 once an attempt failed.
#   STATUSFILE tells the caller what happened, without guessing from the exit code. Its one line is
#     ran <N>       the lock was taken after N seconds and COMMAND ran: the exit code is COMMAND's own (128 + the signal
#                   number when COMMAND was killed by a signal)
#     timeout <N>   the lock was not free after N seconds: nothing ran, exit code 75, and a message naming the PID in LOCKFILE
#     error         the lock file could not be opened or the arguments were wrong: nothing ran, exit code 70
#   A missing or empty STATUSFILE means the runner itself failed; the caller treats it as an error.
use strict;
use warnings;
use Fcntl qw(:flock O_RDWR O_CREAT F_GETFD F_SETFD FD_CLOEXEC);
use File::Basename qw(dirname);
use File::Path qw(make_path);
use POSIX ();

use constant EXIT_TIMEOUT      => 75;
use constant EXIT_ERROR        => 70;
use constant EXIT_SIGNAL_BASE  => 128;
use constant EXIT_STATUS_SHIFT => 8;
use constant SIGNAL_MASK       => 127;
use constant ARGS_BEFORE_CMD   => 5;
use constant FILE_MODE         => oct('644');

my ($lockfile, $timeout, $poll, $statusfile, $dashes, @cmd) = @ARGV;

sub status { my ($text) = @_; open(my $fh, '>', $statusfile) or return; print $fh "$text\n"; close $fh; return; }

sub fail {
    my ($message) = @_;
    status('error') if defined $statusfile;
    print STDERR "check lock: $message\n";
    exit EXIT_ERROR;
}

fail('usage: check-lock.pl LOCKFILE TIMEOUT POLL STATUSFILE -- COMMAND [ARG...]')
    unless @ARGV > ARGS_BEFORE_CMD && $dashes eq '--';
fail("bad timeout or poll: $timeout $poll")
    unless $timeout =~ /^\d+(?:\.\d+)?$/ && $poll =~ /^\d+(?:\.\d+)?$/ && $poll > 0;

eval { make_path(dirname($lockfile)); 1 } or fail("cannot make the folder of $lockfile");
my $fh;
sysopen($fh, $lockfile, O_RDWR | O_CREAT, FILE_MODE) or fail("cannot open $lockfile: $!");
# The child must inherit the open file: clear close-on-exec.
my $flags = fcntl($fh, F_GETFD, 0);
fcntl($fh, F_SETFD, $flags & ~FD_CLOEXEC) if defined $flags;

my $began  = time();
my $polled = 0;
until (flock($fh, LOCK_EX | LOCK_NB)) {
    my $waited = time() - $began;
    if ($waited >= $timeout) {
        seek($fh, 0, 0);
        my $line = <$fh>;
        my ($pid, $since) = defined $line ? split(' ', $line) : ();
        my $held = defined $since ? (time() - $since) . 's' : 'an unknown time';
        status("timeout $waited");
        print STDERR 'check lock: gave up after ' . $waited . 's; the lock file names PID ' . ($pid // 'unknown') . " (held for $held), which may be gone: `lsof $lockfile` shows who holds the lock\n";
        exit EXIT_TIMEOUT;
    }
    unless ($polled) {
        seek($fh, 0, 0);
        my $line = <$fh>;
        my ($pid) = defined $line ? split(' ', $line) : ();
        print STDERR 'check lock: waiting for PID ' . ($pid // 'unknown') . "\n";
    }
    $polled = 1;
    select(undef, undef, undef, $poll);
}
my $waited = time() - $began;
$waited = 1 if $polled && $waited < 1;
truncate($fh, 0);
seek($fh, 0, 0);
{ my $old = select($fh); $| = 1; select($old); }
print $fh "$$ " . time() . "\n";
status("ran $waited");
print STDERR "check lock: waited ${waited}s\n" if $polled;

my $child = fork();
fail("cannot fork: $!") unless defined $child;
if ($child == 0) {
    { no warnings "exec"; exec { $cmd[0] } @cmd; }
    print STDERR "check lock: cannot run $cmd[0]: $!\n";
    POSIX::_exit(EXIT_ERROR);
}
$SIG{TERM} = sub { kill 'TERM', $child };
$SIG{INT}  = sub { };
my $got;
do { $got = waitpid($child, 0) } while ($got == -1 && $!{EINTR});
my $raw = $?;
flock($fh, LOCK_UN);
exit(($raw & SIGNAL_MASK) ? EXIT_SIGNAL_BASE + ($raw & SIGNAL_MASK) : $raw >> EXIT_STATUS_SHIFT);
