#!/usr/bin/env perl
# The one reader of a message that may approve a merge. lib.sh runs it for a typed "merge" (owner_order_items) and
# merge-word's asks.pl asks it about an answer to the agent's question. Pushes and tags keep lib.sh's strict reader.
#
# The WHOLE message has to be in this short list, or it approves nothing: yes, thanks and the like; "merge", alone or with
# it, them, all, both or requests; "don't merge 9" beside a named order; one further everyday order without a number.
# Once, at the start: a report of a finished step ("merged !9, merge"); its requests are not approved by the message.
use strict;
use warnings;
use Encode qw(decode encode);

my $REQUEST_NAMED = 'REQUESTNO-';
my $LINK_NAMED = 'link:';
my $REQUESTS_OPT = '--requests';

my $ID = qr/(?:[a-z][a-z0-9]*-)?\d+(?:\.\d+)*/i;   # 9, ENG-42, 5.2, REQUESTNO-9, LINK0-9
my $REF = qr/(?:(?:pr|mr)\s*)?[#!]?\s*$ID(?![\w%-])/i;
my $YES = qr/(?:yes|yeah|yep|yup|ok|okay|sure|approved|lgtm|go\s+ahead|go\s+for\s+it|do\s+it|please\s+do|go)/i;
my $FILL = qr/(?:please|pls|thanks|thank\s+you|all\s+green|looks?\s+good|great|good|perfect|nice|alright|all\s+right|fine|now|just|and|so|then|also|you\s+(?:can|may|could)|feel\s+free\s+to|let\x27?s|too|as\s+well)/i;
my $WIDE = qr/(?:to\s+)?\b(?:all|both)(?:\s+(?:of\s+them|two|three|four|five|six|\d+))?/i;   # "yes to all", "both"
my $ACK = qr/(?:(?:$YES|$FILL|$WIDE)\b[\s,:-]*)/i;

my $NOUN = qr/(?:(?:a|an|the|this|that|another|all|my|our)\s+)?(?:(?:new|old|next)\s+)*(?:threads?|sessions?|agents?|tests?|checks?|suites?|tasks?|cards?|issues?|items?|reviews?|mutes?|branch(?:es)?|worktrees?|labels?|docs|changelog|readme)\b/i;
# A version right after a model's name is part of the name ("on sonnet 5.6"), and no number of a request.
my $MODEL = qr/(?:sonnet|opus|haiku|fable|gpt|gemini|grok|codex|claude|astra)(?:[\s-]\d+(?:\.\d+)*)?/i;
my $PURPOSE = qr/(?:\s+on\s+$MODEL)?(?:\s+to\s+(?:fix|solve|check|do|handle)\s+(?:(?:the|these|those|this)\s+)?(?:problems?|issues?|bugs?|it|them|that|this)\b)?/i;
# The everyday orders. "close it" is none: it may turn the request itself down.
my $ORDER = qr/(?:continue(?:\s+with\s+(?:the\s+)?(?:next|rest)(?:\s+one)?)?(?:\s+with\s+it)?|carry\s+on|run\s+\/[a-z][a-z-]*|(?:release|deploy|push|ship|report|tell\s+me)(?:\s+(?:it|them|this))?|(?:run|open|start|create|make|launch|spawn|do|send|write|update|check|finish|move|add|fix)\s+(?:(?:it|them)\b|$NOUN$PURPOSE)|(?:close|delete|remove|clean\s+up)\s+$NOUN$PURPOSE)/i;
my $FURTHER = qr/(?:after\s+the\s+merge\b\s*,?\s*)?$ORDER(?:[\s,]+(?:please|pls|now|thanks)\b)*/i;

my $REFS = qr/$REF(?:(?:\s*,\s*|\s+and\s+)$REF)*/i;
my $REPORT = qr/^\s*(?:(?:i(?:\x27ve|\s+have)?|we)\s+)?(?:already\s+)?(?:merged|done|finished|deployed|released|landed)(?:\s+(?:it|them|that|($REFS)))?(?:\s*[,.]|[ \t]*\n|\s+and\b)/i;

# (\%read) for TEXT, or nothing when any part of it is not read. yes: it says yes; merge: it says merge; all, both: the
# words; ids: named by a merge; loose: named on their own; no: named by a refusal; done: named by the report.
sub read_message {
  my ($t) = @_;
  my $chars = decode('UTF-8', $t);
  return if $chars =~ /(?=\p{L})\P{Latin}/;
  $chars =~ s/\x{2019}/\x27/g;
  # An emoji changes nothing and a dash or an ellipsis ends a sentence; a quotation mark stays, and makes it unread.
  $chars =~ s/[\p{So}\p{Mn}\p{Me}\x{200D}\x{1F3FB}-\x{1F3FF}\x{A0}]+/ /g;
  $chars =~ s/[\x{2013}\x{2014}\x{2026}]+/ . /g;
  $t = encode('UTF-8', $chars);
  $t =~ s{<pasted_content\b[^>]*>.*?</pasted_content[^>]*>}{ }gs;
  $t =~ s{```.*?```}{ }gs;
  $t =~ s{(?<![a-z0-9])[`"\x27][ \t]*(#?$ID)[ \t]*[`"\x27](?![a-z0-9])}{ $1 }gi;
  return if $t =~ /\?/;
  # A picking word beside a number: which one is meant is not parsed.
  return if $t =~ /\b(?:only|just|except|alone|but\s+not)\b/i && $t =~ /\d/;
  my %m = (yes => 0, merge => 0, all => 0, both => 0, ids => [], loose => [], no => [], done => []);
  my $orders = 0;
  my $ids = sub { return map { uc } $_[0] =~ /($ID)/g };
  my $reported = $t =~ s/$REPORT//;
  push @{ $m{done} }, $ids->($1) if $reported && defined $1;
  for my $sentence (split /(?:[;]|!(?!\d)|(?<!\d)\.|\.(?!\d))+|\n+/, $t) {
    (my $s = $sentence) =~ s/^[\s,:()*_-]+|[\s,:()*_-]+$//g;
    next unless $s =~ /\S/;
    if ($s =~ /^(?:(?:and|but|also|please|pls)\b[\s,]*)*(?:don\x27?t|do\s+not|never)\s+(?:merge|ship|land|deliver)\s+($REF(?:(?:\s*,|\s+(?:and|or|nor)\b)+\s*$REF)*)$/i
      || $s =~ /^($REF)\s+(?:no|nope|nah|nor)$/i) {
      push @{ $m{no} }, $ids->($1);
      next;
    }
    my $lead = $s =~ /^($ACK*)/ ? $1 : '';
    my $rest = substr $s, length $lead;
    $m{yes} = 1 if $lead =~ /\b$YES\b/i;
    $m{all} = 1 if $lead =~ /\ball\b(?!\s+(?:green|right))/i;
    $m{both} = 1 if $lead =~ /\bboth\b/i;
    next if $rest eq '';
    if ($rest =~ s/^merge\b//i) {
      $m{merge} = 1;
      while ($rest =~ s/^(?:[\s,&]|\b(?:and|then|first)\b)*(?:(it|them|this|that|these|everything|all|both)\b(?:\s+of\s+them\b)?|($REF))//i) {
        my ($word, $ref) = (lc($1 // ''), $2);
        $m{$word} = 1 if $word eq 'all' || $word eq 'both';
        push @{ $m{ids} }, $ids->($ref) if defined $ref;
      }
      $rest =~ s/^(?:[\s,]*\b(?:please|pls|thanks|thank\s+you|now|too|as\s+well|yes|first|go(?:\s+ahead)?|do\s+it)\b)+//i;
      next unless $rest =~ /[^\s,]/;
      return unless $rest =~ /^[\s,]*(?:(?:and|then|also)\b[\s,]*)*$FURTHER$/i;
      $orders++;
    } elsif ($rest =~ /^$FURTHER$/i) {
      $orders++;
    } elsif ($rest =~ /^$REF(?:(?:[\s,&]|\b(?:and|then)\b)+$REF)*(?:[\s,]*\b(?:please|pls|now|first|too)\b)*$/i) {
      push @{ $m{loose} }, $ids->($rest);
    } else {
      return;
    }
  }
  return if $orders > 1;
  # What follows a report has to be an approval by itself.
  return if $reported && !($m{yes} || $m{merge} || $m{all} || $m{both});
  return \%m;
}

# The items the "merge" of TEXT names, sorted, none for a bare one; undef when TEXT is no approval. "both" needs a
# question, which only asks.pl has.
sub ordered_items {
  my ($t) = @_;
  my $m = defined $t && read_message($t) or return undef;
  return undef unless $m->{merge} && !$m->{both};
  my %named = map { $_ => 1 } @{ $m->{ids} } ? @{ $m->{ids} } : @{ $m->{loose} };
  # A request reported as finished is not approved.
  my $count = keys %named;
  delete @named{ @{ $m->{done} } };
  return undef if $count && !%named;
  # A refusal stands only beside a named order, and may not take back what that order names.
  my $number = sub { (my $n = $_[0]) =~ s/^(?:REQUESTNO|LINK\d+)-//; return $n };
  my %refused = map { $number->($_) => 1 } @{ $m->{no} };
  return undef if %refused && (!%named || grep { $refused{ $number->($_) } } keys %named);
  return [ sort keys %named ];
}

# request.sh's request_words, line by line as its `perl -pe` reads them: every way of naming a request is marked.
sub mark_requests {
  my ($message, $link) = @_;
  my $n = 0;
  my @lines = split /^/, "$message\n";
  for (@lines) {
    s{<?$link>?}{"#LINK" . $n++ . "-$3"}ge;
    s/\bmerge\s+request\s*#?(?=\d)/merge #$REQUEST_NAMED/gi;
    s/(?<![A-Za-z])(?:pull\s+request|request|pr|mr)\s*#?(?=\d)/#$REQUEST_NAMED/gi;
    s/(?<![^\s(])!(?=\d)/#$REQUEST_NAMED/g;
  }
  return join '', @lines;
}

# The names MESSAGE approves as the owner's latest message: undef for no approval, [] for a bare "merge". It is request.sh's
# named_requests with owner_order_items, without starting a program. The link pattern is request.sh's LINK_PERL, in LP.
sub named_requests {
  my ($message) = @_;
  die "no link pattern\n" unless $ENV{LP};
  my $link = qr{$ENV{LP}};
  # Bash variables hold no NUL, and a command substitution drops the trailing newlines.
  (my $text = $message) =~ tr/\0//d;
  (my $words = mark_requests($text, $link)) =~ s/\n+\z//;
  my $named = ordered_items("$words\n") // return undef;
  my @links;
  for (split /^/, "$text\n") { push @links, [ lc("$1/$2"), $3 ] while /$link/g }
  my @names;
  for my $name (@$named) {
    if ($name =~ /\ALINK([0-9]+)-[0-9]+\z/) {
      my $i = $1;
      # Bash arithmetic reads a leading 0 as octal, and fails on an 8 or a 9 in it.
      next if $i =~ /\A0.*[89]/;
      $i = oct $i if $i =~ /\A0/;
      my $found = $links[$i] or next;
      push @names, "$LINK_NAMED$found->[0]#$found->[1]";
    } else { push @names, $name }
  }
  return \@names;
}

# As a script: the message on standard input; prints the names one a line and exits 1 when it is no approval. Plain, for
# lib.sh, these are the items ordered_items gives; with --requests, for merge-word, what named_requests gives.
sub main {
  local $/;
  my $t = <STDIN>;
  my $named;
  if (@ARGV && $ARGV[0] eq $REQUESTS_OPT) {
    ($t //= '') =~ s/\n\z//;
    $named = named_requests($t);
  } else { $named = ordered_items($t) }
  return 1 unless defined $named;
  print "$_\n" for @$named;
  return 0;
}

exit main() unless caller;
1;
