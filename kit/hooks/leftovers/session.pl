# Reads a Claude Code transcript (path in ARGV) and prints how many of the session's own Bash commands finished work, then
# each folder the session worked in, one per line. Finished work is `tracker-moment landed|released` or a push of a version
# tag, in command position. Subagents' lines do not count. Prints nothing when no command finished work. Used by run.sh.
use strict;
use warnings;
use JSON::PP;

my $BOUNDARY = qr/(?:^|[\n;&|(])\s*/;
my $PATHED   = qr{(?:bash\s+)?["']?(?:[^\s"';&|]*/)?};
my $OPTIONS  = qr/(?:\s+--\S+)*/;
my $MOMENT   = qr/$BOUNDARY${PATHED}tracker-moment["']?$OPTIONS\s+(?:landed|released)\b/;
my $TAG_PUSH = qr/${BOUNDARY}git\b[^\n;&|]*\spush\b[^\n;&|]*\sv\d+\.\d+\.\d+/;
my $FOLDER   = qr/(?:"([^"]+)"|'([^']+)'|([^\s;&|)"']+))/;

open(my $in, '<', $ARGV[0] // '') or exit 0;
my ($finished, %seen, @folders) = (0);
sub add {
  my ($dir) = @_;
  $dir =~ s/^~(?=\/|$)/$ENV{HOME}/;
  push @folders, $dir if $dir =~ m{^/} && $dir !~ /[\$`\n]/ && !$seen{$dir}++;
}
while (my $line = <$in>) {
  next unless index($line, '"tool_use"') >= 0;
  my $row = eval { decode_json($line) } or next;
  next unless ref $row eq 'HASH' && ($row->{type} // '') eq 'assistant' && !$row->{isSidechain};
  my $content = ref $row->{message} eq 'HASH' ? $row->{message}{content} : undef;
  next unless ref $content eq 'ARRAY';
  add($row->{cwd}) if defined $row->{cwd} && !ref $row->{cwd};
  for my $part (@$content) {
    next unless ref $part eq 'HASH' && ($part->{type} // '') eq 'tool_use' && ref $part->{input} eq 'HASH';
    my $command = $part->{input}{command};
    next unless defined $command && !ref $command;
    $finished++ if $command =~ $MOMENT || $command =~ $TAG_PUSH;
    while ($command =~ /${BOUNDARY}cd\s+$FOLDER|\bgit\s+-C\s+$FOLDER/g) { add($1 // $2 // $3 // $4 // $5 // $6) }
  }
}
exit 0 unless $finished;
binmode(STDOUT, ':utf8');
print join("\n", $finished, @folders), "\n";
