# What a session did, as far as the leftovers hook asks. Used by run.sh and record.sh.
#   session.pl transcript FILE     reads a Claude Code transcript; subagents' lines do not count
#   session.pl record FILE FOLDER  reads one command on stdin and adds what is new in it to the record FILE
#   session.pl facts FILE          reads such a record
# transcript and facts print, when a command finished work, and nothing otherwise:
#   finished <count>   how many commands did: `tracker-moment landed|released` or a push of a version tag, in command position
#   folder <path>      each folder the session worked in
#   temp <path>        each entry right under a temp root that a command named and that was made after that
# A record holds those facts with times, never the text of a command, which can hold a secret.
use strict;
use warnings;
use Cwd qw(realpath);
use JSON::PP;
use Time::Local qw(timegm);

my $BOUNDARY = qr/(?:^|[\n;&|(])\s*/;
my $PATHED   = qr{(?:bash\s+)?["']?(?:[^\s"';&|]*/)?};
my $OPTIONS  = qr/(?:\s+--\S+)*/;
my $MOMENT   = qr/$BOUNDARY${PATHED}tracker-moment["']?$OPTIONS\s+(?:landed|released)\b/;
my $TAG_PUSH = qr/${BOUNDARY}git\b[^\n;&|]*\spush\b[^\n;&|]*\sv\d+\.\d+\.\d+/;
my $FOLDER   = qr/(?:"([^"]+)"|'([^']+)'|([^\s;&|)"']+))/;
my $STAMP    = qr/^(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)/;
my $NAME     = qr/([A-Za-z0-9_][A-Za-z0-9_.@%+=-]*)(?![A-Za-z0-9_.@%+=*?\[\{\$-])/;
my $SESSIONS = qr/^claude-/;   # the agents' own session folders: run.sh finds this session's by its id
my $CLOCK_SLACK_S = 2;
my @STAT_BIRTH = $^O eq 'darwin' ? qw(stat -f %B) : qw(stat -c %W);

my $tmpdir = $ENV{TMPDIR} // '';
$tmpdir =~ s{/+$}{};
my %roots;   # as written => real path
for my $root ($ENV{AGENT_KIT_LEFTOVERS_TMP} ? $ENV{AGENT_KIT_LEFTOVERS_TMP} : ('/tmp', '/private/tmp', $tmpdir)) {
  my $real = $root =~ m{^/.} ? realpath($root) : undef;
  $roots{$root} = $roots{$real} = $real if defined $real;
}

my ($finished, @folders, %folder_seen, @temps, %temp_seen) = (0);
sub folder {
  my ($dir) = @_;
  $dir =~ s/^~(?=\/|$)/$ENV{HOME}/;
  return if $dir !~ m{^/} || $dir =~ /[\$`\n\t]/ || $folder_seen{$dir}++;
  push @folders, $dir;
}
sub temp {
  my ($path, $at) = @_;
  push @temps, [$path, $at] unless $temp_seen{$path}++;
}
# command TEXT EPOCH: takes in one command that ran, or is about to run, at that time.
sub command {
  my ($text, $at) = @_;
  $finished++ if $text =~ $MOMENT || $text =~ $TAG_PUSH;
  while ($text =~ /${BOUNDARY}cd\s+$FOLDER|\bgit\s+-C\s+$FOLDER/g) { folder($1 // $2 // $3 // $4 // $5 // $6) }
  $text =~ s/\$(?:TMPDIR\b|\{TMPDIR(?::?-[^}]*)?\})/$tmpdir/g if $tmpdir ne '';
  for my $root (keys %roots) {
    while ($text =~ m{(?<![A-Za-z0-9_./-])\Q$root\E/+$NAME}g) { temp("$roots{$root}/$1", $at) unless $1 =~ $SESSIONS }
  }
}

sub read_transcript {
  open(my $in, '<', $_[0]) or exit 0;
  while (my $line = <$in>) {
    next unless index($line, '"tool_use"') >= 0;
    my $row = eval { decode_json($line) } or next;
    next unless ref $row eq 'HASH' && ($row->{type} // '') eq 'assistant' && !$row->{isSidechain};
    my $content = ref $row->{message} eq 'HASH' ? $row->{message}{content} : undef;
    next unless ref $content eq 'ARRAY';
    folder($row->{cwd}) if defined $row->{cwd} && !ref $row->{cwd};
    # Without a time nothing can be called made after it.
    my $at = ($row->{timestamp} // '') =~ $STAMP ? timegm($6, $5, $4, $3, $2 - 1, $1) : time;
    for my $part (@$content) {
      next unless ref $part eq 'HASH' && ($part->{type} // '') eq 'tool_use' && ref $part->{input} eq 'HASH';
      my $text = $part->{input}{command};
      command($text, $at) if defined $text && !ref $text;
    }
  }
}
sub read_record {
  open(my $in, '<', $_[0]) or return;
  while (my $line = <$in>) {
    chomp $line;
    my ($kind, $value, $at) = split /\t/, $line;
    if (!defined $value) { next }
    elsif ($kind eq 'finished') { $finished++ }
    elsif ($kind eq 'folder') { folder($value) }
    elsif ($kind eq 'temp' && defined $at) { temp($value, $at) }
  }
}
# made_after PATH EPOCH: this user made PATH after that time. A system that knows no birth time says no.
sub made_after {
  my ($path, $at) = @_;
  my @stat = lstat($path) or return 0;
  return 0 unless $stat[4] == $<;
  open(my $out, '-|', @STAT_BIRTH, $path) or return 0;
  my $born = <$out> // 0;
  close $out;
  return $born =~ /^\d+/ && $born + $CLOCK_SLACK_S >= $at;
}
sub report {
  exit 0 unless $finished;
  print "finished\t$finished\n", map({ "folder\t$_\n" } @folders), map({ "temp\t$_->[0]\n" } grep { made_after(@$_) } @temps);
}

my ($mode, $file, $here) = @ARGV;
exit 0 unless defined $file;
if ($mode eq 'transcript') { read_transcript($file); report() }
elsif ($mode eq 'facts') { read_record($file); report() }
elsif ($mode eq 'record') {
  read_record($file);
  my ($done, $dirs, $paths) = ($finished, scalar @folders, scalar @temps);
  folder($here) if defined $here;
  local $/;
  command(<STDIN> // '', time);
  my @new = (("finished\t" . time) x ($finished - $done), map({ "folder\t$_" } @folders[$dirs .. $#folders]),
    map({ "temp\t$_->[0]\t$_->[1]" } @temps[$paths .. $#temps]));
  exit 0 unless @new;
  open(my $out, '>>', $file) or exit 0;
  print $out map({ "$_\n" } @new);
}
