# Whether request N may merge after a case's messages: the question the hook asks of approvals() and, for the latest owner
# message, named_requests(). The rule follows run.sh (check, request_reason, merges_named) and grants.sh (beyond_question,
# covered, asked_in, all_granted, merge_named, named_since, grant_names), less commits and records, which the full runs of
# the hook prove (../merge-commits.test.sh). Loaded with require after rest.pl and asks.pl.
package Rule;
use strict;
use warnings;

our $FIELD = "\x1f";
our $NEWLINE = "\x1e";
our $HOST = 'gitlab.example.invalid/g';
our $LINK = 'link:';
our $REQUEST = 'REQUESTNO-';
our $BARE = 'bare';
our $TIME_FORMAT = '%010d';   # asks.pl compares times as text
our $INTERRUPTED = '[Request interrupted by user]';
our $SESSION = 'session';      # the folder the session runs in: no repository

# A message is [kind, text]: o the owner's, a the agent's, p an answer picked in AskUserQuestion, i an interrupt, b a
# record that is no message and ends the agent's turn (a tool call, its result, a task notice). The agent's texts directly
# before an owner message are what it answers (GRANT_EVENTS_JQ in grants.sh).
sub events {
  my ($messages, $folder) = @_;
  my (@lines, @turn, $latest);
  my $n = 0;
  my $clean = sub {
    (my $t = $_[0]) =~ s/[\x00-\x09\x0b-\x1f]/ /g;
    $t =~ s/\n/$NEWLINE/g;
    return $t;
  };
  for my $m (@$messages) {
    my ($kind, $text) = @$m;
    my $at = sprintf $TIME_FORMAT, ++$n;
    if ($kind eq 'a') {
      push @lines, join $FIELD, 't', $at, $folder, '', '', $clean->($text), '';
      push @turn, [ $text, $at ];
      next;
    }
    if ($kind eq 'o') {
      $latest = $text;
      push @lines, join $FIELD, 'm', $at, $folder, @turn ? ($turn[0][1], $folder) : ('', ''), $clean->($text),
        $clean->(join "\n", map { $_->[0] } @turn), scalar @lines;
    } elsif ($kind eq 'p') {
      push @lines, join $FIELD, 'a', '', '', '', '', $clean->($text), '';
    } elsif ($kind eq 'i') {
      push @lines, join $FIELD, 'i', '', '', '', '', $INTERRUPTED, '';
    }
    @turn = ();
  }
  return ($latest, @lines);
}

# The names that mean request NUMBER of repository REPO (merge_named, without records or branch items).
sub names {
  my ($named, $number, $repo) = @_;
  my %means = map { lc($_) => 1 } "$LINK$HOST/$repo#$number", "$REQUEST$number", $number;
  return scalar grep { $means{ lc $_ } } @$named;
}

# named_since: a later message under AT names the branch of the request.
sub named_since {
  my ($held, $at, $branch) = @_;
  my $later = join '', map { "$_->[1] ; " } grep { $_->[0] eq $at } @{ $held->{since} };
  return $later =~ /(?<!\w)\Q$branch\E(?!\w)/i;
}

sub repo_of_folder { return $_[0] eq $SESSION ? '' : $_[0] }

# A number alone counts in the repository it was asked or typed in (asked_in, grant_names).
sub here {
  my ($name, $folder, $repo) = @_;
  return index($name, $LINK) == 0 || repo_of_folder($folder) eq $repo;
}

sub covered {
  my ($held, $number, $repo, $branch) = @_;
  return 0 if grep { $_ eq $number } @{ $held->{gone} };
  return 0 if named_since($held, $BARE, $branch);
  return 1 unless $held->{scoped};
  my @asked = grep { length && here($_, $held->{asked_at}, $repo) } @{ $held->{asked} };
  return names(\@asked, $number, $repo);
}

sub granted {
  my ($held, $number, $repo, $branch) = @_;
  for my $grant (@{ $held->{grants} }) {
    my (undef, $at, $folder, undef, $about, $name) = @$grant;
    next if length $about && !names([ split ' ', $about ], $number, $repo);
    next unless here($name, $folder, $repo) && names([$name], $number, $repo);
    return 1 unless named_since($held, $at, $branch);
  }
  return 0;
}

# The requests of LAYOUT ({letter => [number, repo, branch]}) that may merge after the transcript's event LINES (the
# input of asks.pl), LATEST being the text of the owner's latest message, as their letters in order.
sub may_after {
  my ($latest, $lines, $layout) = @_;
  my $named = defined $latest && length $latest ? ::named_requests($latest) : undef;
  my %held = ::approvals('', @$lines);
  my $scoped = $held{scoped} || @{ $held{gone} } || @{ $held{since} };
  my $may = '';
  for my $letter (sort keys %$layout) {
    my @request = @{ $layout->{$letter} };
    my ($number, $repo) = @request;
    my $ok = defined $named && (!@$named || names($named, $number, $repo));
    $ok &&= !($scoped && !covered(\%held, @request));
    $may .= $letter if $ok || granted(\%held, @request);
  }
  return $may;
}
sub may_merge {
  my ($messages, $folder, $layout) = @_;
  my ($latest, @lines) = events($messages, $folder);
  return may_after($latest, \@lines, $layout);
}
1;
