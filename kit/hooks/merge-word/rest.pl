#!/usr/bin/env perl
# The one reader of a message that may approve a merge. lib.sh runs it for a typed "merge" (owner_order_items) and
# merge-word's asks.pl asks it about an answer to the agent's question. Pushes and tags keep lib.sh's strict reader.
#
# The WHOLE message has to be in this short list, or it approves nothing: yes, thanks and the like; "merge", alone or with
# it, them, all, both or requests; "don't merge 9" beside a named order; one further everyday order without a number.
# Beside a "merge" also the answer to another question, in a fixed shape: "second review yes", "yes to the second review".
# "I approve 9cb74e14" says yes to that commit only: merge-word compares it with what merges (named_commits).
# Once, at the start: a report of a finished step ("merged !9, merge"); its requests are not approved by the message.
use strict;
use warnings;
use Encode qw(decode encode);

my $REQUEST_NAMED = 'REQUESTNO-';
my $LINK_NAMED = 'link:';
my $REQUESTS_OPT = '--requests';
my $ITEMS_OPT = '--items';
my $COMMITS_OPT = '--commits';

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

# "I approve", "approve it", "approved 9cb74e14": what ends it is a separator, so that "approve the design" stays unread.
# Any 7 to 40 hex digits there are a commit, also without a letter: a wrong guess is compared, and refuses.
my $COMMIT = qr/(?:commit\s+)?([0-9a-f]{7,40})(?![\w-])/i;
my $APPROVE = qr/(?:i\s+)?approved?(?:\s+(?:it|this|that|them)\b|\s+$COMMIT)?(?=[\s,:-]*(?:$|[,:]|\b(?:and|merge)\b))[\s,:-]*/i;
# The yes to another review, and the item or request it is for. A "no" to one is not read: beside "merge" it could be meant
# for the merge.
my $REVIEW = qr/(?:(?:the|a)\s+)?(?:second|third|2nd|3rd)\s+review(?:\s+(?:for|of)\s+($REF))?/i;
my $AGREED = qr/(?:yes|yeah|yep|yup|ok|okay|sure)/i;
my $ASIDE = qr/(?:$REVIEW\s*[:,]?\s*$AGREED|$AGREED\s+to\s+$REVIEW)(?=\s*(?:,|and\b|$))/i;
# With such an answer these could make the merge wait for the review.
my $IN_ORDER = qr/\b(?:then|so|after|afterwards|before|once|first|next|when|until)\b/i;

# A block the reader leaves out: pasted content or a code block.
my $BLOCK = qr{<pasted_content\b[^>]*>.*?</pasted_content[^>]*>|```.*?```}s;
my $UNREAD_COMMIT = 'unread';
# What looks like a commit. Digits alone after "#", "!" or "-" are the number of a request or an item.
my $SHA = qr/(?<![a-z0-9])(?!(?<=[#!-])\d+(?![a-z0-9]))[0-9a-f]{7,40}(?![a-z0-9])/i;
# A yes or a merge right before a commit, whatever marks stand between them. Digits alone may be an item there.
my $YES_TO = qr/\b(?:merge|$YES)\b[^a-z0-9]*(?:(?:it|this|that|them|the|for|to|of|at|on|commit)\b[^a-z0-9]*)*(?!\d+(?![a-z0-9]))$SHA/i;

# Whether TEXT approves something and holds a commit that is not one of READ, in a block too. Such a message may be about that
# commit in words the reader does not know, so it approves nothing, and callers end what was approved before it.
sub stray_commit {
  my ($t, @read) = @_;
  my %read = map { $_ => 1 } @read;
  my $outside = $t;
  # A block that holds a commit and nothing else is the commit. Any other counts only beside "approve".
  $outside =~ s{($BLOCK)}{ (my $in = $1) =~ s/^<[^>]*>|<[^>]*>$|```//g; $in =~ /^\W*(?:commit\s+)?($SHA)\W*$/i ? " commit $1 " : ' ' }ge;
  my $approves = $outside =~ /\bapprov/i;
  return 0 unless $approves || $outside =~ $YES_TO || $outside ne $t && $outside =~ /\bcommit $SHA /;
  return scalar grep { !$read{ lc $_ } } ($approves ? $t : $outside) =~ /($SHA)/g;
}

# (\%read) for TEXT, or nothing when any part of it is not read. yes: it says yes; merge: it says merge; all, both: the
# words; ids: named by a merge; loose: named on their own; no: named by a refusal; done: named by the report; about: what
# the answer to another question names, where the merge names nothing; commits: the commits approved, in lower case.
sub read_message {
  my ($t) = @_;
  my $typed = $t;
  my $chars = decode('UTF-8', $t);
  return if $chars =~ /(?=\p{L})\P{Latin}/;
  $chars =~ s/\x{2019}/\x27/g;
  # An emoji changes nothing and a dash or an ellipsis ends a sentence; a quotation mark stays, and makes it unread.
  $chars =~ s/[\p{So}\p{Mn}\p{Me}\x{200D}\x{1F3FB}-\x{1F3FF}\x{A0}]+/ /g;
  $chars =~ s/[\x{2013}\x{2014}\x{2026}]+/ . /g;
  $t = encode('UTF-8', $chars);
  $t =~ s{<pasted_content\b[^>]*>.*?</pasted_content[^>]*>}{ }gs;
  $t =~ s{```.*?```}{ }gs;
  $t =~ s{(?<![a-z0-9])[`"\x27][ \t]*([0-9a-f]{7,40})[ \t]*[`"\x27](?![a-z0-9])}{ $1 }gi;
  $t =~ s{(?<![a-z0-9])[`"\x27][ \t]*(#?$ID)[ \t]*[`"\x27](?![a-z0-9])}{ $1 }gi;
  return if $t =~ /\?/;
  # A picking word beside a number: which one is meant is not parsed.
  return if $t =~ /\b(?:only|just|except|alone|but\s+not)\b/i && $t =~ /\d/;
  my %m = (yes => 0, merge => 0, all => 0, both => 0, ids => [], loose => [], no => [], done => [], about => [], commits => []);
  my ($orders, $asides) = (0, 0);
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
    my ($lead, $rest) = ('', $s);
    while (1) {
      if ($rest =~ s/^$ASIDE[\s,]*//) {
        $asides++;
        push @{ $m{about} }, $ids->($1 // $2 // '');
      } elsif ($rest =~ s/^$APPROVE//) {
        $m{yes} = 1;
        push @{ $m{commits} }, lc $1 if defined $1;
      } elsif ($rest =~ s/^($ACK)//) { $lead .= $1 }
      else { last }
    }
    $m{yes} = 1 if $lead =~ /\b$YES\b/i;
    $m{all} = 1 if $lead =~ /\ball\b(?!\s+(?:green|right))/i;
    $m{both} = 1 if $lead =~ /\bboth\b/i;
    next if $rest eq '';
    if ($rest =~ s/^merge\b//i) {
      $m{merge} = 1;
      while ($rest =~ s/(?:\s*,\s*(?:and\s+)?|\s+and\s+)$ASIDE\s*$//) {
        $asides++;
        push @{ $m{about} }, $ids->($1 // $2 // '');
      }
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
  if ($asides) {
    # A yes to another question approves no merge by itself, and one that puts the two in order makes the merge wait.
    return if !$m{merge} || $t =~ $IN_ORDER;
    # What it names has to be what the merge names, or is what merges when the merge names nothing.
    my %named = map { plain_number($_) => 1 } @{ $m{ids} }, @{ $m{loose} };
    my %about = map { plain_number($_) => 1 } @{ $m{about} };
    if (%about) {
      return if $m{all} || $m{both} || keys %about > 1 || %named && grep { !$named{$_} } keys %about;
      $m{about} = %named ? [] : [ $m{about}[0] ];
    }
  }
  return if stray_commit($typed, @{ $m{commits} });
  # What follows a report has to be an approval by itself.
  return if $reported && !($m{yes} || $m{merge} || $m{all} || $m{both});
  return \%m;
}

# A request or an item as its number or id alone: a request and an item of one number are held against each other.
sub plain_number { return $_[0] =~ s/^(?:REQUESTNO|LINK\d+)-//r }

# The items the "merge" of TEXT names, sorted, none for a bare one; undef when TEXT is no approval. "both" needs a
# question, which only asks.pl has.
sub ordered_items {
  my ($t) = @_;
  my $m = defined $t && read_message($t) or return undef;
  return undef unless $m->{merge} && !$m->{both};
  my %named = map { $_ => 1 } @{ $m->{ids} } ? @{ $m->{ids} } : @{ $m->{loose} } ? @{ $m->{loose} } : @{ $m->{about} };
  # A request reported as finished is not approved.
  my $count = keys %named;
  delete @named{ @{ $m->{done} } };
  return undef if $count && !%named;
  # A refusal stands only beside a named order, and may not take back what that order names.
  my %refused = map { plain_number($_) => 1 } @{ $m->{no} };
  return undef if %refused && (!%named || grep { $refused{ plain_number($_) } } keys %named);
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

# The message as request.sh's request_words gives it to its reader, without a program.
sub marked {
  my ($message) = @_;
  die "no link pattern\n" unless $ENV{LP};
  # Bash variables hold no NUL, and a command substitution drops the trailing newlines.
  (my $text = $message) =~ tr/\0//d;
  (my $words = mark_requests($text, qr{$ENV{LP}})) =~ s/\n+\z//;
  return ($text, "$words\n");
}

# The commits MESSAGE approves: what merges on its word has to be each of them. None when the message is not read, and
# UNREAD_COMMIT, which no commit starts with, when it approves something and holds a commit that was not read.
sub named_commits {
  my (undef, $words) = marked($_[0]);
  my $m = read_message($words) or return stray_commit($words) ? ($UNREAD_COMMIT) : ();
  return @{ $m->{commits} };
}

sub unread_commit { return grep { $_ eq $UNREAD_COMMIT } named_commits($_[0]) }

# What the answer to another question in MESSAGE names, as named_requests gives it: the merge itself named nothing, so this
# only narrows what it covers.
sub about_requests {
  my (undef, $words) = marked($_[0]);
  my $m = read_message($words) or return ();
  return @{ $m->{about} } ? @{ named_requests($_[0]) // [] } : ();
}

# The names MESSAGE approves as the owner's latest message: undef for no approval, [] for a bare "merge". It is request.sh's
# named_requests with owner_order_items, without starting a program. The link pattern is request.sh's LINK_PERL, in LP.
sub named_requests {
  my ($message) = @_;
  my ($text, $words) = marked($message);
  my $link = qr{$ENV{LP}};
  my $named = ordered_items($words) // return undef;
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
# lib.sh, these are the items ordered_items gives, and a message that names a commit is no approval, since that caller
# compares none. For merge-word, which does: --items, the same with such a message; --requests, what named_requests gives;
# --commits, what named_commits gives.
sub main {
  local $/;
  my $t = <STDIN>;
  my $named;
  my $want = $ARGV[0] // '';
  if ($want eq $REQUESTS_OPT || $want eq $COMMITS_OPT) {
    ($t //= '') =~ s/\n\z//;
    $named = $want eq $REQUESTS_OPT ? named_requests($t) : [ named_commits($t) ];
  } else {
    $named = ordered_items($t);
    return 1 if defined $named && $want ne $ITEMS_OPT && @{ read_message($t)->{commits} };
  }
  return 1 unless defined $named;
  print "$_\n" for @$named;
  return 0;
}

exit main() unless caller;
1;
