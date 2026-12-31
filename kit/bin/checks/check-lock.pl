# Machine-wide lock for one full check at a time: take an exclusive kernel lock on a file, run a command under it.
# Usage: perl check-lock.pl LOCKFILE TIMEOUT POLL STATUSFILE -- COMMAND [ARG...]
#   Opens LOCKFILE (creating it and its folder) and tries flock(LOCK_EX | LOCK_NB) every POLL seconds until it gets the
#   lock or TIMEOUT seconds pass. The kernel releases the lock when the last process holding the open file ends, so
#   the lock never goes stale. COMMAND runs as a child that inherits the open file: the lock stays held
#   while the child runs even if this runner is killed. When COMMAND ends, the runner unlocks explicitly (the lock belongs to
#   the open file description, so this frees it even while a process COMMAND left behind still holds the descriptor).
#   TERM goes on to the child. INT does not: a terminal sends INT to the whole process group, so the child already gets
#   it, and a second one makes some tools force-quit; the runner keeps waiting and reports the child's status.
#   Once it holds the lock it writes "PID SECONDS-SINCE-EPOCH" into LOCKFILE, for the timeout message only; nothing reads
#   it to decide who holds the lock. A runner whose first attempt failed (it had to wait, however briefly) prints
#   `check lock: waiting for PID <n>` on stderr at once (n is the PID in LOCKFILE, `unknown` when none is written yet),
#   and `check lock: waited <N>s` when it gets the lock; N is the whole seconds waited, at least 1 once an attempt failed.
#   Turns, first come, first served: every runner puts a ticket in LOCKFILE.queue/ when it starts, a file named
#   <microseconds since the epoch, 20 digits>-<PID> that it holds an exclusive flock on, and tries the lock only while no
#   older live ticket is there. Live means held and renewed (modification time, at each poll) at most 60 seconds ago.
#   It is made as .<name>, locked, then renamed, so a published ticket that nobody holds is dead and any runner deletes
#   it; a held one that is not renewed (a suspended process) is passed over and kept. A runner deletes its own ticket
#   when it gets the lock, times out or fails, and COMMAND never gets it. Waiting for an older ticket counts as waiting.
#   Only the flock on LOCKFILE decides who runs: when the queue cannot be used (Time::HiRes, which Debian's perl-base
#   leaves out, is missing too), the runner prints `check lock: no queue ...` and goes on without turns. Runners of older
#   kits take no ticket: they exclude each other with these but may go first.
#   STATUSFILE tells the caller what happened, without guessing from the exit code. Its one line is
#     ran <N>       the lock was taken after N seconds and COMMAND ran: the exit code is COMMAND's own (128 + the signal
#                   number when COMMAND was killed by a signal)
#     timeout <N>   the lock was not free after N seconds: nothing ran, exit code 75, and a message naming the PID in LOCKFILE
#     error         the lock file could not be opened or the arguments were wrong: nothing ran, exit code 70
#   A missing or empty STATUSFILE means the runner itself failed; the caller treats it as an error.
#   With AGENT_KIT_CHECK_QUEUE_FILE set, a runner that has to wait appends `<its PID> <epoch it began>` to that file, and
#   `<PID> <began> <ended>` when it gets the lock or gives up, so that a watcher counts the wait as no idle time.
#   COMMAND does not get the variable.
use strict;
use warnings;
use Fcntl qw(:flock O_RDWR O_WRONLY O_CREAT O_EXCL F_GETFD F_SETFD FD_CLOEXEC);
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
use constant QUEUE_SUFFIX      => '.queue';
use constant STAGING_PREFIX    => '.';
use constant TICKET_NAME       => qr/^\d{20,}-\d+$/;
use constant TICKET_TIME_WIDTH => 20;
use constant TICKET_STALE_S    => 60;
use constant USEC_PER_SEC      => 1_000_000;
use constant STAT_MTIME        => 9;

my ($lockfile, $timeout, $poll, $statusfile, $dashes, @cmd) = @ARGV;

my $waits_file = delete $ENV{AGENT_KIT_CHECK_QUEUE_FILE};
sub note_wait {
    my (@fields) = @_;
    return unless defined $waits_file && length $waits_file;
    open(my $fh, '>>', $waits_file) or return;
    print $fh "@fields\n";
    close $fh;
    return;
}

sub status { my ($text) = @_; open(my $fh, '>', $statusfile) or return; print $fh "$text\n"; close $fh; return; }

my ($queue, $ticket_name, $ticket_path, $ticket_fh);

sub leave_queue {
    return unless defined $ticket_fh;
    unlink $ticket_path;
    close $ticket_fh;
    undef $ticket_fh;
    return;
}

sub no_queue {
    my ($why) = @_;
    leave_queue();
    undef $queue;
    print STDERR "check lock: no queue ($why); going on without turns\n";
    return;
}

sub join_queue {
    eval { require Time::HiRes; 1 } or return no_queue('Time::HiRes is missing');
    $queue = $lockfile . QUEUE_SUFFIX;
    mkdir $queue;
    return no_queue("cannot make the folder $queue") unless -d $queue;
    my ($seconds, $microseconds) = Time::HiRes::gettimeofday();
    $ticket_name = sprintf('%0*.0f-%d', TICKET_TIME_WIDTH, $seconds * USEC_PER_SEC + $microseconds, $$);
    $ticket_path = "$queue/" . STAGING_PREFIX . $ticket_name;
    sysopen($ticket_fh, $ticket_path, O_WRONLY | O_CREAT | O_EXCL, FILE_MODE) or return no_queue("cannot make a ticket: $!");
    flock($ticket_fh, LOCK_EX) && rename($ticket_path, "$queue/$ticket_name") or return no_queue("cannot publish a ticket: $!");
    $ticket_path = "$queue/$ticket_name";
    return;
}

# Renews our ticket, deletes dead ones, and says whether an older live one is waiting. Another's flock is tested with a
# shared lock, so that two runners testing it do not take each other for its owner.
sub older_waiter {
    return 0 unless defined $queue;
    utime(undef, undef, $ticket_path);
    opendir(my $dir, $queue) or do { no_queue("cannot read $queue: $!"); return 0 };
    my $older = 0;
    for my $name (readdir $dir) {
        my $staged = index($name, STAGING_PREFIX) == 0;
        my $bare = $staged ? substr($name, length STAGING_PREFIX) : $name;
        next unless $bare =~ TICKET_NAME && $name ne $ticket_name;
        my $path = "$queue/$name";
        my $renewed = (stat $path)[STAT_MTIME];
        next unless defined $renewed;
        my $fresh = time() - $renewed <= TICKET_STALE_S;
        # a fresh staged file may be one its owner has not locked yet
        next if $staged && $fresh;
        open(my $other, '<', $path) or next;
        if (flock($other, LOCK_SH | LOCK_NB)) { unlink $path }
        elsif ($fresh && $name lt $ticket_name) { $older = 1 }
        close $other;
    }
    closedir $dir;
    return $older;
}

sub fail {
    my ($message) = @_;
    leave_queue();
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

join_queue();
my $began  = time();
my $polled = 0;
until (!older_waiter() && flock($fh, LOCK_EX | LOCK_NB)) {
    my $waited = time() - $began;
    if ($waited >= $timeout) {
        seek($fh, 0, 0);
        my $line = <$fh>;
        my ($pid, $since) = defined $line ? split(' ', $line) : ();
        my $held = defined $since ? (time() - $since) . 's' : 'an unknown time';
        leave_queue();
        note_wait($$, $began, time()) if $polled;
        status("timeout $waited");
        print STDERR 'check lock: gave up after ' . $waited . 's; the lock file names PID ' . ($pid // 'unknown') . " (held for $held), which may be gone: `lsof $lockfile` shows who holds the lock\n";
        exit EXIT_TIMEOUT;
    }
    unless ($polled) {
        seek($fh, 0, 0);
        my $line = <$fh>;
        my ($pid) = defined $line ? split(' ', $line) : ();
        print STDERR 'check lock: waiting for PID ' . ($pid // 'unknown') . "\n";
        note_wait($$, $began);
    }
    $polled = 1;
    select(undef, undef, undef, $poll);
}
leave_queue();
my $waited = time() - $began;
$waited = 1 if $polled && $waited < 1;
note_wait($$, $began, time()) if $polled;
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
