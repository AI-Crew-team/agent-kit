#!/usr/bin/env perl
# merge-word's grammar for what stays approved: the agent's question, the owner's answer and what takes an approval back.
# grants.sh runs it. It only reads text.
#
# Standard input: one line per event of the transcript, oldest first, fields split by \x1f, newlines inside a field as \x1e:
#   kind  at  cwd  ask_at  ask_cwd  text  ask
# kind "m" is an owner message (text empty: its author cannot be told), "a" an answer the owner picked in AskUserQuestion,
# "i" an interrupt. ask is the agent's message directly before an owner message, empty when there is none.
#
# Standard output, newest first, down to the latest message that takes approvals back:
#   G  ask_at  ask_cwd  name       the owner answered yes: the question asked to merge name, at the commit recorded by ask_at
#   C  at  ask_at  cwd  ask_cwd  names  text     a message that may itself be the word; names are what the question named
#   D  name|*                      the owner held name back (* : said no to a question, so no approval by item id holds either)
#   R  ask_at  ask_cwd  name       the latest message orders a merge after a general stop: name was in the last question
#   K  name                        a later message ended everything, and this was asked about or named before it
#   T  text                        a later message, to match against the branch or item recorded for an approved request
#   B  names                       the latest message followed one that links requests without a question that was read
#   N  unclear|unnamed             the latest message answers yes, and no approval can be read from it
# A name is REQUESTNO-<number> or link:<host/owner/repo>#<number>, the forms named_requests prints.
#
# The rules, all of which fail towards asking again:
#   - A clear stop in a later message ends every approval (takes_back). One that names a request and is neither a plain
#     status question nor an order to merge it ends that request's (holds_back). Every other message keeps them. One in
#     another script ends all, since a stop cannot be read there.
#   - The message that approves is read strictly: what stands beside the approving words has to be read (rest.pl).
#   - HTML, link titles, reference definitions and a link whose text names another request make the whole message count
#     for nothing: the owner would read something else than the hook.
use strict;
use warnings;
use Encode qw(decode);
use File::Basename qw(dirname);
require(dirname(__FILE__) . '/rest.pl');

my $FIELD = "\x1f";
my $LINE = "\x1e";
my $MARK = "\x01";
my $APOS = "(?:\x27|\xe2\x80\x99)";
my $REQUEST = 'REQUESTNO-';
my $LINKED = 'link:';

my $REQUEST_URL = qr{https?://(?:[^\s/\@()<>]*\@)?([^\s/:()<>]+)(?::\d+)?/([^\s?#()<>]+?)(?:/-)?/(?:pull|pulls|merge_requests)/(\d+)(?:/(?:files|commits|diffs))?/?(?:\#[\w.-]*)?(?![\w/=&%-]|\?[^\s])};

# --- the agent's message ---------------------------------------------------------------------------------------------

# The message with each code block as one word, or undef when a block is never closed. A fence closes only with its own
# character, at least as long as the one that opened it: a shorter or different run is a line of the block.
sub unfenced {
  my ($t) = @_;
  my (@out, $fence);
  for my $line (split /\n/, $t, -1) {
    if (defined $fence) {
      undef $fence if $line =~ /^ {0,3}\Q$fence\E+[ \t]*$/;
    } elsif ($line =~ /^(?: {4,}|\t)[ \t]*(?:`{3}|~{3})/) {
      return undef;
    } elsif ($line =~ /^ {0,3}(`{3,}|~{3,})/) {
      $fence = $1;
      push @out, ' CODE ';
    } else { push @out, $line }
  }
  return defined $fence ? undef : join "\n", @out;
}

# Returns (text with every request link as MARK<index>MARK, [names of the links]), or () when the message cannot be read
# the way the owner sees it.
sub readable {
  my ($t) = @_;
  my @links;
  $t =~ s/[\x00-\x08\x0b-\x1f]//g;
  # Characters the owner cannot see: soft hyphen, zero width, direction marks.
  return () if $t =~ /\xc2\xad|\xe2\x80[\x8b-\x8f\xaa-\xae]|\xe2\x81[\xa0-\xaf]|\xef\xbb\xbf/;
  $t = unfenced($t) // return ();
  $t =~ s/^[ \t]*>.*$/QUOTE/mg;
  $t =~ s/`[^`\n]*`/CODE/g;
  return () if $t =~ /^[ \t]*\[[^\]]*\]:/m || $t =~ /!\[/ || $t =~ /~~/;
  $t =~ s/<(https?:\/\/[^\s<>]+)>/$1/g;
  return () if $t =~ /<[A-Za-z!\/?]/;
  my $name = sub {
    my ($url) = @_;
    return undef unless $url =~ /^$REQUEST_URL$/;
    push @links, { name => $LINKED . lc("$1/$2") . "#$3", number => $3 };
    return $MARK . $#links . $MARK;
  };
  my $bad = 0;
  $t =~ s{\[([^\[\]\n]*)\]\(([^()\s]+)\)}{
    my ($label, $url) = ($1, $2);
    my $ref = $name->($url);
    if (defined $ref) {
      # The owner reads the label, not the address, and a number does not say which repository: the label is the address.
      $bad = 1 unless $label eq $url;
      $ref
    } else { $bad = 1 if $label =~ /(?:[#!]|\b(?:PR|MR)\s*[#!]?)\d|:\/\// || $label !~ /\S/; $label }
  }ge;
  return () if $bad || $t =~ /\]\(/;
  $t =~ s{($REQUEST_URL)}{ $name->($1) }ge;
  $t =~ s{https?://[^\s\x01]+}{URL}g;
  $t =~ s/\*\*|__|(?<![\w*])\*(?=\S)|(?<=\S)\*(?![\w*])//g;
  return ($t, \@links);
}

my $SPEAKS_OF_WORK = qr/\b(?:merg\w*|ship\w*|land(?:ing|s)?|deploy\w*|releas\w*|push\w*|continue|proceed|go\s+ahead)\b/i;

# The names the question SENTENCE asks to merge, or () when it is not in the fixed shape.
sub question_names {
  my ($s, $links, $branches) = @_;
  my $lead = qr/(?:(?:and|so|ok|okay)\b\s*,?\s*)?/i;
  my $ask = qr/(?:(?:can|could|may|shall|should)\s+i\s+|(?:do\s+you\s+want|would\s+you\s+like)\s+me\s+to\s+|want\s+me\s+to\s+|(?:is\s+it\s+)?(?:ok|okay)\s+(?:(?:for\s+me\s+)?to\s+)|ready\s+to\s+)?/i;
  my $word = qr/(?:pull\s+requests?|merge\s+requests?|requests?|PRs?|MRs?)/i;
  my $sha = qr/(?:\s*\(\s*(?:at\s+)?[0-9a-f]{7,40}\s*\)|\s+at\s+[0-9a-f]{7,40})?/i;
  my $one = qr/(?:(?:$word\s*)?(?:$MARK\d+$MARK|[#!]\d+)|$word\s*\d+)$sha/i;
  my $join = qr/\s*(?:,\s*and\b|,|\band\b|&)\s*/i;
  my $tail = qr/(?:\s+(?:now|too|as\s+well|all|both))*(?:\s+into\s+(?:$branches))?/i;
  my $intro = qr/(?:(?:all|both)(?:\s+(?:two|three|four|five|six|\d+))?(?:\s+of\s+them)?\s*:?\s*)?/i;
  return () unless $s =~ /^\s*$lead$ask(?:now\s+)?(?:go\s+ahead\s+and\s+)?(?:squash[- ])?merge\s+$intro(?:$word\s*:?\s*)?((?:$one|\d+)(?:$join(?:$one|\d+))*)$tail\s*\?\s*$/i;
  my $list = $1;
  my $keyed = $s =~ /$word\s*:?\s*\Q$list\E/i || $list =~ /^\s*$word/i;
  my @names;
  for my $item (split /$join/, $list) {
    $item =~ s/$sha\s*$//;
    if ($item =~ /$MARK(\d+)$MARK/) { push @names, $links->[$1]{name} }
    elsif ($item =~ /[#!](\d+)/) { push @names, "$REQUEST$1" }
    elsif ($item =~ /$word\s*(\d+)/i) { $keyed = 1; push @names, "$REQUEST$1" }
    elsif ($keyed && $item =~ /^\s*(\d+)\s*$/) { push @names, "$REQUEST$1" }
    else { return () }
  }
  return @names;
}

sub last_sentence {
  my ($line) = @_;
  my @parts = split /(?<=[.!?])\s+/, $line;
  return @parts ? $parts[-1] : '';
}

# The questions of the agent's message: { numbered => {N => [names]} } or { single => [names], clear => 0|1 }, plus all
# => every name a merge question in the message asks about. undef when the message cannot be read.
sub questions {
  my ($raw, $branches) = @_;
  my ($t, $links) = readable($raw) or return undef;
  my @lines = grep { /\S/ } split /\n/, $t;
  my (%numbered, %work, %seen, $asked, $broken, @all);
  my $marks = () = $t =~ /\?/g;
  for my $line (@lines) {
    for my $s (split /(?<=[.!?])\s+/, $line) {
      (my $bare = $s) =~ s/^\s*(?:\d+[.)]|[-*+])\s+//;
      push @all, question_names($bare, $links, $branches);
    }
  }
  my $in_lines = 0;
  # Markdown shows a list counted up from its first number, so other numbers in the source are not what the owner sees.
  my $previous;
  for my $line (@lines) {
    next unless $line =~ /^\s*(\d+)[.)]\s/;
    $broken = 1 if defined $previous && $1 != $previous + 1;
    $previous = $1;
  }
  for my $line (@lines) {
    next unless $line =~ /^\s*(\d+)[.)]\s+(.*?)\s*$/;
    my ($n, $body) = ($1, $2);
    $seen{$n}++;
    my $count = () = $body =~ /\?/g;
    next unless $count;
    $asked = 1;
    $in_lines += $count;
    $broken = 1 unless $count == 1 && $body =~ /\?\s*$/;
    $numbered{$n} = [question_names(last_sentence($body), $links, $branches)];
    $work{$n} = $body =~ $SPEAKS_OF_WORK ? 1 : 0;
  }
  my %q = (all => \@all, marks => $marks);
  if ($asked) {
    $broken = 1 if $in_lines != $marks || grep { $seen{$_} != 1 || !exists $numbered{$_} } keys %seen;
    $q{numbered} = \%numbered unless $broken;
    $q{work} = \%work;
    return \%q;
  }
  my $tail = @lines ? last_sentence($lines[-1]) : '';
  $tail =~ s/^\s*[-*+]\s+//;
  my @single = $marks == 1 ? question_names($tail, $links, $branches) : ();
  $q{single} = \@single;
  $q{listed} = %seen ? 1 : 0;
  return \%q;
}

# --- the owner's message ---------------------------------------------------------------------------------------------

sub plain {
  my ($t) = @_;
  $t =~ s/<pasted_content\b[^>]*>.*?<\/pasted_content[^>]*>/ /gs;
  $t =~ s/```.*?```/ /gs;
  $t =~ s/^[ \t]*>.*$/ /gm;
  $t =~ s/\xe2\x80\x99/\x27/g;
  return lc $t;
}

# The owner repeating the order or the approval.
my $REPEAT = qr/^\W*(?:(?:ok|okay|yes|please)\W+)*(?:just\s+(?:merge|do)(?:\s+(?:it|them|this))?|i(?:\x27ve)?\s+(?:have\s+)?(?:already\s+)?(?:approved|said\s+yes)(?:\s+(?:this|it|them))?)\W*$/;

# What a sentence may open with and still be the owner's own order, or a question that asks for one.
my $OPENING = qr/(?:(?:please|pls|ok|okay|actually|no|oh|well|hmm|um|and|but|so|hey|yes|just|wait|maybe|i\s+think)\b[\s,]*|(?:(?:can|could|would|will)\s+you|(?:we|you|i)\s+(?:should|need\s+to|have\s+to|must)|(?:how|what)\s+(?:about|if)(?:\s+we)?|why\s+(?:don\x27?t\s+(?:we|you)|not))\s+(?:please\s+)?)*/;
# A word that stops or cancels. It ends wherever it stands: what comes after it cannot all be listed.
my $STOP = qr/\b(?:stop|wait|hold|hang\s+on|pause|cancel\w*|abort\w*|halt|revert|undo|roll\s?back|withdr[ae]w\w*|revok\w+|retract\w*|rescind\w*|never\s*mind|nvm|scratch\s+that|(?:on\s+)?second\s+thoughts?|call\s+it\s+off|take\s+(?:it|that)\s+back|forget\s+(?:it|that)|not\s+so\s+fast|not\s+yet|not\s+now|changed?\s+my\s+mind|let\x27?s\s+not)\b/;
# The known harmless forms: stopping something else than the merge and the agent.
my $ELSEWHERE = qr/\b(?:stop|cancel|pause|abort|hold)\s+(?:the|that|a|my)\s+(?:[\w-]+\s+)?(?:server|preview|watcher|timer|job|container|build|tunnel|simulator|emulator|label|(?<=old )thread|(?<=other )thread|(?<=old )session|(?<=other )session)\b(?!.*\b(?:merg|ship|land))/;
# Other ways to say "not now".
my $PUT_OFF = qr/\b(?:(?:leave|keep)\s+(?:it|them|these)\s+open|do\s+nothing|(?:merge(?:\s+(?:it|them|this|these))?|do\s+(?:it|them))\s+(?:later|tomorrow|tonight))\b/;

sub takes_back {
  my ($t) = @_;
  return 1 if $t =~ /request interrupted by user/;
  my @parts = split /((?:[!?;]|(?<!\d)\.|\.(?!\d))+|\n+)/, $t;
  for (my $i = 0; $i < @parts; $i += 2) {
    my ($s, $end) = ($parts[$i], $parts[$i + 1] // '');
    $s =~ s/\b(?:don\x27?t|do not|no need to)\s+(?:stop|pause|wait|hesitat|worr|ask|forget)\w*//g;
    next if $s =~ $REPEAT;
    my $question = $end =~ /\?/;
    # "Why haven't you merged?" asks for the merge.
    next if $question && $s =~ /^\W*(?:why|how come)\s+(?:(?:have|has|did|is|was|are|were|ca|wo)n\x27t\b|(?:is|was|are|were)\s+(?:it|this|that|they|you)\s+(?:still\s+)?not\b)/;
    return 1 if $s =~ /^\W*(?:(?:actually|oh|well|hmm|um|please|ok|okay|sorry)\W+)*(?:no|nope|nah)\b(?!\s+(?:need|idea|worries|problem))/;
    return 1 if $s =~ /^\W*$OPENING(?:don\x27?t|do not)\W*$/;
    return 1 if $s =~ /\b(?:don\x27?t|do not)\s+(?:do\s+(?:it|that|this|them)|go\s+ahead|continue|proceed)\b/;
    return 1 if $s =~ /\bare\s+you\s+sure\b/;
    return 1 if $question && $s =~ /^\W*$OPENING\bshould\s+(?:we|i|you)\b/ && $s =~ /\b(?:merg|ship|land)/;
    next if $question && $s !~ /^\W*(?:how|what)\s+(?:about|if)\b/ && $s =~ /^\W*(?:why|how|what|where|which|who|did|does|is|are|was|were|has|have)\b/ && $s !~ /n\x27t\b|\bnot\b/;
    (my $here = $s) =~ s/$ELSEWHERE//g;
    return 1 if $here =~ $STOP || $here =~ $PUT_OFF;
    return 1 if $s =~ /n\x27t\b|\b(?:not|never|dont|without|no)\b/ && $s =~ /\b(?:merg\w*|ship\w*|land(?:ing|ed|s)?|deliver\w*)\b/;
    return 1 if !$question && $s =~ /^\W*$OPENING(?:(?:then|only)\W+)*(?:merge|ship|land)\b/ && $s =~ /\b(?:when|if|after|once|until|unless|before|later)\b/;
  }
  return 0;
}

my $YES = qr/(?:yes|yeah|yep|yup|ok|okay|sure|approved|lgtm|go\s+ahead|go\s+for\s+it|do\s+it|please\s+do|merge)/;
my $MORE = qr/(?:\W+(?:please|pls|thanks|thank\s+you|go\s+ahead|go|do\s+it|(?:and\s+)?merge|it|them|now|yes)\b)*/;
my $ALL = qr/(?:(?:yes|ok|okay)\W+(?:to\s+)?(?:all|both)|all\W+yes|(?:yes|ok|okay)\W+(?:merge\W+)?(?:all|both)|merge\W+all)(?:\W+(?:of\s+them|two|three|four|five|six|\d+))?/;
# A plain "no" answers its own question; "wait", "hold" and "later" hold the work back whatever was asked.
my $REFUSAL = qr/(?:no|nope|nah|no\s+thanks)/;
my $NO = qr/(?:no|nope|nah|not\s+now|no\s+thanks|later|wait|hold|don\x27?t)/;
# What the owner's message answers: (['yes'], ['all'], ['both'] or ['numbers', {N => 1|0}, {N => 1}], the sentences that
# follow the approving words) or ().
sub answer {
  my ($t) = @_;
  (my $whole = $t) =~ s/^\s+|\s+$//g;
  return () if $whole =~ /["\x22`?]|\xe2\x80[\x98-\x9f]/;
  my $item = qr/\d+\s*[.):-]?\s*(?:$YES$MORE|$NO)/;
  if ($whole =~ /^(?:$item)(?:[\s,;.!]+(?:and\s+)?(?:$item))*[\s.!]*$/) {
    my (%got, %waits, $twice);
    while ($whole =~ /(\d+)\s*[.):-]?\s*($YES$MORE|$NO)(?![a-z])/g) {
      $twice = 1 if exists $got{$1};
      my ($n, $word) = ($1, $2);
      $got{$n} = $word =~ /^$NO$/ ? 0 : 1;
      $waits{$n} = 1 if !$got{$n} && $word !~ /^$REFUSAL$/;
    }
    return $twice ? () : (['numbers', \%got, \%waits]);
  }
  # "!5" names a request: a mark ends a sentence only before a space or at the end.
  my ($head, @rest) = split /[!;.]+(?=\s|$)|\n+/, $whole;
  return () unless defined $head;
  # "yes, and continue": the order follows the yes in one sentence.
  # After "merge" it stays one sentence: lib.sh reads that order.
  if ($head =~ /^(\W*(?!merge\b)$YES$MORE)(?:\s*,\s*|\s+)((?:and|then)\b(?!\s+merge\b).*)$/) { ($head, @rest) = ($1, $2, @rest) }
  # "both" is two, so it counts only when the question named exactly two (judge).
  return (['both'], @rest) if $head =~ /^\W*(?:$YES\W+)?(?:merge\W+(?:(?:them|these)\W+)?)?both(?:\W+of\s+them)?$MORE\W*$/;
  return ([ $head =~ /\bboth\b/ ? 'both' : 'all' ], @rest) if $head =~ /^\W*$ALL$MORE\W*$/;
  return (['yes'], @rest) if $head =~ /^\W*$YES$MORE\W*$/;
  return ();
}

# Returns (\@approved, \@refused, $note, $ends) for an answer to QUESTIONS. $ends: a "no" or a "wait" to a question that
# named no request the hook can read holds back every approval, when the question spoke of the work or the answer waits.
sub judge {
  my ($answer, $q) = @_;
  my ($kind, $got, $waits) = @$answer;
  my (@yes, @no, $ends);
  if ($kind eq 'both') {
    my %named = map { $_ => 1 } $q->{numbered} ? (map { @$_ } values %{ $q->{numbered} }) : @{ $q->{single} // [] };
    return keys %named == 2 ? ([ sort keys %named ], [], '') : ([], [], 'both');
  }
  if ($q->{numbered}) {
    my $all = $q->{numbered};
    my @merges = grep { @{ $all->{$_} } } keys %$all;
    if ($kind eq 'numbers') {
      return ([], [], 'unclear') if grep { !exists $all->{$_} } keys %$got;
      for my $n (keys %$got) {
        push @{ $got->{$n} ? \@yes : \@no }, @{ $all->{$n} };
        $ends = 1 if !$got->{$n} && !@{ $all->{$n} } && ($waits->{$n} || $q->{work}{$n});
      }
    } elsif ($kind eq 'all' || keys %$all == 1) {
      push @yes, map { @{ $all->{$_} } } @merges;
    } else { return ([], [], 'unclear') }
  } else {
    my @names = @{ $q->{single} // [] };
    return ([], [], $q->{marks} > 1 || @{ $q->{all} } ? 'unclear' : 'unnamed') unless @names;
    if ($kind eq 'numbers') {
      my @n = sort { $a <=> $b } keys %$got;
      my $in_order = !grep { $n[$_] != $_ + 1 } 0 .. $#n;
      return ([], [], 'unclear') if $q->{listed} || !$in_order || @n != @names;
      if (grep { !$got->{$_} } @n) {
        return ([], [], 'unclear') if grep { $got->{$_} } @n;
        @no = @names;
      } else { @yes = @names }
    } else { @yes = @names }
  }
  return (\@yes, \@no, '', $ends);
}

# --- a later message that names a request ------------------------------------------------------------------------------

# A question that asks how things are, not for a change.
my $STATUS = qr/^\W*(?:(?:and|so|ok|okay|also|but|hey)\W+)*(?!(?:how|what)\s+(?:about|if)\b)(?:why|how|what|when|where|which|who|did|does|do|is|are|was|were|has|have)(?:n\x27t)?\b/;
# "why don't you close 9?" asks for a change.
my $ASKS_FOR = qr/^\W*(?:(?:and|so|ok|okay|also|but|hey)\W+)*why\s+(?:don\x27?t|not)\b/;
# An order to merge, with what it lists: the requests it names are approved by it, not held back.
my $ORDER = qr/^\W*(?:(?:please|ok|okay|yes|sure|and|then|also|just|only)\W+)*(?:merge|ship|land)\b(?:[\s,&]*(?:(?:and|then|only|just|pr|mr|request|it|them|these|those|both|all)\b|[#!]?\d+|\x01\d+|[\w.-]+\/[\w.\/-]*\w))*/;
# What may follow the list of an order: the end of the sentence, or a further everyday order.
my $FOLLOWS = qr/^[\s,]*(?:(?:and|then|also|please|now|too|thanks|as\s+well|into\s+[\w\/.-]+)\b[\s,]*)*(?:(?:run|open|start|remove|update|continue|release|deploy|report)\b.*)?\W*$/;

# A request as a pick writes it: "8", "#8", "PR 8", or a marked link.
my $PICKED = qr/(?:(?:[#!]|\b(?:pr|mr))\s*)?\x01?\d+/;

# What a later message holds back: (ALL, TEXT, the names of the requests). ALL: every approval before it ends ("pick": by naming what stays). TEXT: what
# of it may name the branch or item of a request, which only grants.sh can tell.
sub holds_back {
  my ($said) = @_;
  return (1, '') if decode('UTF-8', $said) =~ /(?=\p{L})\P{Latin}/;
  my @links;
  (my $t = $said) =~ s{$REQUEST_URL}{push @links, $LINKED . lc("$1/$2") . "#$3"; " \x01$#links "}ge;
  $t =~ s/^[ \t]*\d{1,2}[.)](?=\s)//mg;
  $t =~ s/\b(?:pr|mr)(?=\d)/#/g;
  my @parts = split /((?:[?;]|!(?!\d)|(?<!\d)\.|\.(?!\d))+|\n+)/, $t;
  my (%held, $all, @texts);
  for (my $i = 0; $i < @parts; $i += 2) {
    my ($s, $end) = ($parts[$i], $parts[$i + 1] // '');
    next if $end =~ /\?/ && $s =~ $STATUS && !($s =~ $ASKS_FOR && $s !~ /\bmerg/);
    next if $s =~ $REPEAT;
    my $rest = $s;
    if ($s =~ $ORDER) {
      my $after = substr $s, $+[0];
      $rest = $after if $after =~ $FOLLOWS;
    }
    $held{"$REQUEST$_"} = 1 for $rest =~ /(?:[#!]|(?<![\w.\/#!\x01-]))(\d+)(?!\w|\.\d|%)/g;
    $held{ $links[$_] } = 1 for $rest =~ /\x01(\d+)/g;
    # A pick ("only #5", "merge only #5") leaves out what it does not name.
    $all = 'pick' if $s =~ /\b(?:only|just|alone)\s+(?:(?:merge|do)\s+)?(?:the\s+)?$PICKED(?![\w%]|\.\d)|$PICKED\s+(?:only|alone|just)\b/;
    push @texts, $rest;
  }
  return ($all || 0, join(' ; ', @texts), sort keys %held);
}

# What stands beside the approving words of the approving message: (OWN, the requests its further orders to merge name,
# each a number or a link's name). OWN: something there is not read, so the message approves nothing.
sub beside {
  my (@sentences) = @_;
  my ($own, @links, @named) = (0);
  for my $sentence (@sentences) {
    (my $s = $sentence) =~ s{$REQUEST_URL}{push @links, $LINKED . lc("$1/$2") . "#$3"; " #LINK$#links-$3 "}ge;
    my ($does, @refs) = rest_of($s);
    $own = 1 if $does eq 'unread';
    push @named, map { /^link(\d+)-/i ? $links[$1] : /(\d+)$/ } @refs;
  }
  return ($own, @named);
}

# Whether the request REF, a number or a link's name, is the request NAME.
sub same_request {
  my ($ref, $name) = @_;
  return $ref =~ /^\Q$LINKED\E/ ? $ref eq $name : $name =~ /(?<!\d)$ref$/;
}

# --- the replay ------------------------------------------------------------------------------------------------------

my $branches = join '|', map { quotemeta } qw(main master dev develop production prod), split(' ', $ENV{ASKS_BRANCHES} // '');
my @events = <STDIN>;
# ENDED: a later message took everything back. What came before is listed, so that a bare word leaves it out. After a
# general stop (no PICKED), an order that says "merge" (AGAIN) approves the requests of the last question ASKED anew.
my ($latest, $ended, $picked, $again, $asked) = (1, 0, 0, 0);
for my $line (reverse @events) {
  chomp $line;
  my ($kind, $at, $cwd, $ask_at, $ask_cwd, $text, $ask) = split /$FIELD/, $line, -1;
  next unless defined $text;
  s/$LINE/\n/g for $text, $ask //= '';
  my $said = plain($text);
  if ($kind ne 'm') {
    # Nothing older than the last question holds one of its requests back.
    next if $ended && $asked;
    my ($all, $named, @held) = holds_back($said);
    print join($FIELD, 'D', $_), "\n" for @held;
    print join($FIELD, 'T', $named), "\n" if $named =~ /\S/;
    $picked = 1 if $all eq 'pick';
    $ended = 1 if $all || takes_back($said);
    next;
  }
  last unless $text =~ /\S/;
  my $q = $ask =~ /\S/ ? questions($ask, $branches) : undef;
  # The owner typed after the question was there; a time that is missing proves nothing.
  my $after = $ask_at ne '' && $at ne '' && $ask_at le $at;
  my $asks_here = !$asked && $q && $after && @{ $q->{all} };
  if ($ended) {
    my @old = $q ? @{ $q->{all} } : ();
    push @old, map { "$REQUEST$_" } $said =~ /[#!](\d+)/g if $said =~ /\bmerge\b/;
    print join($FIELD, 'K', $_), "\n" for @old;
    next if $asked;
    my ($all, $named, @held) = holds_back($said);
    # A numbered "no" to that question stays.
    my ($answer) = answer($said);
    push @held, @{ (judge($answer, $q))[1] } if $answer && $asks_here;
    print join($FIELD, 'D', $_), "\n" for @held;
    print join($FIELD, 'T', $named), "\n" if $named =~ /\S/;
    $picked = 1 if $all eq 'pick';
    $asked = [ $ask_at, $ask_cwd, @{ $q->{all} } ] if $asks_here;
    next;
  }
  $asked = [ $ask_at, $ask_cwd, @{ $q->{all} } ] if $asks_here;
  my ($answer, @beside) = answer($said);
  my $numbers = $answer && $answer->[0] eq 'numbers';
  my ($yes, $no, $note, $ends) = $answer && $q && $after ? judge($answer, $q) : ();
  # A numbered answer says which question its "no" is for, when it was read against one.
  my $counted = $numbers && defined $note && !$note;
  my ($all, $own, $later, @held) = (0, 0, '');
  if ($answer && !$numbers) {
    my @named;
    ($own, @named) = beside(@beside);
    if (@named && $yes && @$yes) {
      $own = 1 if grep { my $ref = $_; !grep { same_request($ref, $_) } @$yes } @named;
      $yes = [ grep { my $name = $_; grep { same_request($_, $name) } @named } @$yes ];
    }
    ($all, $later, @held) = holds_back($said) if $own;
  } elsif (!$counted) {
    # "1) yes 2) no" that answers no question the hook can read: a list with a refusal holds everything back.
    my @n = $numbers ? sort { $a <=> $b } keys %{ $answer->[1] } : ();
    if (@n > 1 && !(grep { $n[$_] != $_ + 1 } 0 .. $#n) && grep { !$answer->[1]{$_} } @n) { $all = 1 }
    else { ($all, $later, @held) = holds_back($said) }
  }
  # The owner's latest words about a merge, or a yes that was not read, for a refusal to quote.
  if ($latest && ($own || $said =~ /\bmerg/)) {
    (my $words = $text) =~ s/\s+/ /g;
    print join($FIELD, 'S', $words), "\n";
  }
  # What this message holds back is printed before what it approves, so that it wins.
  print join($FIELD, 'D', $_), "\n" for @held;
  if (defined $note) {
    $all ||= $ends;
    print join($FIELD, 'D', $_), "\n" for @$no, (@$no ? '*' : ());
    print join($FIELD, 'G', $ask_at, $ask_cwd, $_), "\n" for $own ? () : @$yes;
    print join($FIELD, 'N', $note), "\n" if $latest && $note;
  } elsif ($answer && $latest && $said !~ /\bmerge\b/) {
    print join($FIELD, 'N', 'unnamed'), "\n";
  }
  # A message that links requests without a question the hook reads still says which ones a bare word speaks of.
  if ($latest && !($q && @{ $q->{all} })) {
    my @linked;
    push @linked, $LINKED . lc("$1/$2") . "#$3" while $ask =~ /$REQUEST_URL/g;
    print join($FIELD, 'B', "@linked"), "\n" if @linked;
  }
  if ($said =~ /\b(?:merge|deliver|ship|land|push|release|bring|take)/) {
    my @named = $q && $after ? @{ $q->{all} } : ();
    # A name no request has keeps every merge beyond the question.
    @named = ("${REQUEST}0") if @named && $own;
    (my $flat = $text) =~ s/\n/$LINE/g;
    print join($FIELD, 'C', $at, $ask_at, $cwd, $ask_cwd, "@named", $flat), "\n";
  }
  if ($latest) {
    # A latest message that answers a question of its own speaks of that one.
    $again = !$own && !($q && @{ $q->{all} }) && $said =~ /\bmerge\b/ && !takes_back($said);
    $asked = undef unless $again;
  }
  $latest = 0;
  $picked = 1 if $all eq 'pick';
  print join($FIELD, 'T', $later), "\n" if $later =~ /\S/;
  # A message that holds back ends what came before it, for the requests it names (above) or for all.
  $ended = 1 if $all || (!$counted && takes_back($said));
}
if ($again && $ended && $asked && !$picked) {
  my ($ask_at, $ask_cwd, @names) = @$asked;
  print join($FIELD, 'R', $ask_at, $ask_cwd, $_), "\n" for @names;
}
