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
#   D  name|*                      the owner answered no to name (* : to a question, so no approval by item id holds either)
#   N  unclear|unnamed             the latest message answers yes, and no approval can be read from it
# A name is REQUESTNO-<number> or link:<host/owner/repo>#<number>, the forms named_requests prints.
#
# The rules, all of which fail towards asking again:
#   - A later message ends the approval of each request it names, unless it is a plain question about it or an order to
#     merge it. One that holds back or points at the work and names none, one that picks, and one in another script end
#     every approval (holds_back).
#   - A question counts only in the fixed shape of QUESTION below: "Can I merge <requests>?", <requests> being links or
#     #N. One such question as the last sentence, or numbered lines that are each one question.
#   - A yes counts only as the whole answer (or its first sentence, with nothing after it that holds back), and only
#     when it is clear which question it answers.
#   - HTML, link titles, reference definitions and a link whose text names another request make the whole message count
#     for nothing: the owner would read something else than the hook.
use strict;
use warnings;
use Encode qw(decode);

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
      undef $fence if $line =~ /^[ \t]*\Q$fence\E+[ \t]*$/;
    } elsif ($line =~ /^[ \t]*(`{3,}|~{3,})/) {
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

my $CONDITION = qr/\b(?:if|unless|when|once|after|before|until|whether|while|maybe|perhaps|might|later|not|never|no|without|only|or|but|instead|except|first)\b|n\x27t\b|\bdont\b/;

sub takes_back {
  my ($t) = @_;
  return 1 if $t =~ /request interrupted by user/;
  my @parts = split /((?:[!?;]|(?<!\d)\.|\.(?!\d))+|\n+)/, $t;
  for (my $i = 0; $i < @parts; $i += 2) {
    my ($s, $end) = ($parts[$i], $parts[$i + 1] // '');
    $s =~ s/\b(?:don\x27?t|do not|no need to)\s+(?:wait|hesitat|worr|ask|forget)\w*//g;
    my $question = $end =~ /\?/;
    # "Why haven't you merged?" asks for the merge, and "stop the dev server" is about something else.
    next if $question && $s =~ /^\W*(?:why|how come)\s+(?:(?:have|has|did|is|was|are|were)n\x27t\b|(?:is|was|are|were)\s+(?:it|this|that|they)\s+(?:still\s+)?not\b)/;
    next if $s =~ /^\W*(?:please\W+)?(?:stop|cancel|pause|abort)\s+(?:the|that|a|my|this)\s+(?:[\w-]+\s+)?(?:server|preview|watcher|timer|process|job|container|build|tunnel|simulator|emulator|(?<=old )thread|(?<=other )thread|(?<=old )session|(?<=other )session)\b(?!.*\b(?:merg|ship|land))/;
    # Leaving one out after the approval.
    return 1 if $s =~ /\b(?:skip|drop|exclude|omit)\b|\bleave\b.*\bout\b|^\W*(?:(?:actually|oh|well|please|ok|okay)\W+)*(?:just|only)\s+(?!(?:asking|curious|wondering|checking|a\s+question)\b)|^\W*not\s+(?:https?:|[#!]\s*\d|(?:pr|mr)\b|that\s+one|this\s+one)|(?:\bnot|n\x27t|\bisnt|\barent)\s+ready\b|\bneeds?\s+(?:(?:some|more|further)\s+)?(?:work|changes|fixing)\b/;
    my $asks_how = $question && $s =~ /^\W*(?:why|how|what|where|which|who|did|does|is|are|was|were|has|have)\b/ && $s !~ /n\x27t\b|\bnot\b/;
    return 1 if $s =~ /^\W*(?:(?:actually|oh|well|hmm|um|please)\W+)*(?:no|nope|nah)\b(?!\s+(?:need|idea|worries|problem))/;
    return 1 if $s =~ /^\W*(?:(?:actually|oh|well|hmm|um|please|ok|okay)\W+)*(?:don\x27?t|do not)\W*$/;
    return 1 if $s =~ /\bhang\s+on\b|\b(?:one|a)\s+(?:sec|second|moment|minute)\b|\bjust\s+a\s+(?:sec|second|moment|minute)\b|\bbelay\b|\bchanged?\s+my\s+mind\b|\blet\x27?s\s+not\b|\b(?:leave|keep)\s+(?:it|them|that|this|these|those)\b|\bnot\s+until\b|\blet\s+me\s+(?:check|look|review|see|test|read|think)\b|\bnot\s+(?:so\s+)?sure\b|\bon\s+hold\b|\b(?:scrap|ignore|disregard)\s+(?:that|it|my)\b|\bnvm\b|\bback\s+out\b/;
    return 1 if $s =~ /^\W*(?:please\W+)?(?:undo|revert|roll\s?back)\b/;
    return 1 if $s =~ /\bare\s+you\s+sure\b/;
    return 1 if $question && $s =~ /^\W*(?:(?:so|and|but|hmm|wait|actually)\W+)*should\s+(?:we|i|you)\b/ && $s =~ /\b(?:merg|ship|land)/;
    next if $asks_how;
    return 1 if $s =~ /\b(?:stop|wait|hold|cancel\w*|abort\w*|pause|halt|withdr[ae]w\w*|revok\w+|retract\w*|rescind\w*)\b|never\s*mind|scratch\s+that|second\s+thoughts?|call\s+it\s+off|take\s+(?:it|that)\s+back|forget\s+(?:it|that)|not\s+so\s+fast|not\s+yet|not\s+now/;
    return 1 if $s =~ /n\x27t\b|\b(?:not|never|dont|without|no)\b/ && $s =~ /\b(?:merg\w*|ship\w*|land(?:ing|ed|s)?|deliver\w*)\b/;
    return 1 if !$question && $s =~ /^\W*(?:(?:please|ok|okay|yes|and|but|then|only)\W+)*(?:merge|ship|land)\b/ && $s =~ /\b(?:when|if|after|once|until|unless|before)\b/;
  }
  return 0;
}

my $YES = qr/(?:yes|yeah|yep|yup|ok|okay|sure|approved|lgtm|go\s+ahead|go\s+for\s+it|do\s+it|please\s+do|merge)/;
my $MORE = qr/(?:\W+(?:please|pls|thanks|thank\s+you|go\s+ahead|do\s+it|merge|it|them|now|yes)\b)*/;
my $ALL = qr/(?:(?:yes|ok|okay)\W+(?:to\s+)?(?:all|both)|all\W+yes|(?:yes|ok|okay)\W+(?:merge\W+)?(?:all|both))(?:\W+(?:of\s+them|two|three|four|five|six|\d+))?/;
# A plain "no" answers its own question; "wait", "hold" and "later" hold the work back whatever was asked.
my $REFUSAL = qr/(?:no|nope|nah|no\s+thanks)/;
my $NO = qr/(?:no|nope|nah|not\s+now|no\s+thanks|later|wait|hold|don\x27?t)/;
my $PICKS = qr/[#!]\d|\b(?:pr|mr|request)\s*\d|https?:|\b(?:merg\w*|just|second|third|last|one|two|others?|skip|leave|keep|drop|exclude|omit|ignore|hold|though|however)\b/;
# What may follow a "yes": another order that says it comes next, or thanks.
my $NEXT = qr/^\W*(?:then|and\s+then|also|afterwards|after\s+that|thanks|thank\s+you)\b/;

# What the owner's message answers: ['yes'], ['all'], ['both'], ['numbers', {N => 1|0}] or undef.
sub answer {
  my ($t) = @_;
  (my $whole = $t) =~ s/^\s+|\s+$//g;
  return undef if $whole =~ /["\x22`?]|\xe2\x80[\x98-\x9f]/;
  my $item = qr/\d+\s*[.):-]?\s*(?:$YES$MORE|$NO)/;
  if ($whole =~ /^(?:$item)(?:[\s,;.!]+(?:and\s+)?(?:$item))*[\s.!]*$/) {
    my (%got, %waits, $twice);
    while ($whole =~ /(\d+)\s*[.):-]?\s*($YES$MORE|$NO)(?![a-z])/g) {
      $twice = 1 if exists $got{$1};
      my ($n, $word) = ($1, $2);
      $got{$n} = $word =~ /^$NO$/ ? 0 : 1;
      $waits{$n} = 1 if !$got{$n} && $word !~ /^$REFUSAL$/;
    }
    return $twice ? undef : ['numbers', \%got, \%waits];
  }
  # "!5" names a request: a mark ends a sentence only before a space or at the end.
  my @parts = split /[!;.]+(?=\s|$)|\n+/, $whole, 2;
  my ($head, $rest) = (($parts[0] // ''), ($parts[1] // ''));
  # What follows may give more orders, never pick among the requests.
  return undef if $rest =~ $CONDITION || takes_back($rest) || $rest =~ $PICKS;
  return undef if grep { /\w/ && !/$NEXT/ } split /[!;.]+(?=\s|$)|\n+/, $rest;
  # "both" is two, so it counts only when the question named exactly two (judge).
  return ['both'] if $head =~ /^\W*(?:$YES\W+)?(?:merge\W+(?:(?:them|these)\W+)?)?both(?:\W+of\s+them)?$MORE\W*$/;
  return [ $head =~ /\bboth\b/ ? 'both' : 'all' ] if $head =~ /^\W*$ALL$MORE\W*$/;
  return ['yes'] if $head =~ /^\W*$YES$MORE\W*$/;
  return undef;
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

# --- a later message that holds back ----------------------------------------------------------------------------------

# Words that put the work off or turn it down.
my $HOLD = qr/\b(?:later|first|tomorrow|tonight|postpon\w*|delay\w*|defer\w*|close[sd]?|closing|reject\w*|redo|rework\w*|rebas\w*|wrong|broken|freeze|frozen|nein)\b|\bbad\s+idea\b|\bnot\s+happy\b|\b(?:don\x27?t|do\s+not)\s+do\b/;
# A report of trouble, or a pick by place. "this problem" alone asks for a fix, so only a problem someone has counts.
my $TROUBLE = qr/\b(?:bugs?|fail\w*|red|off|errors?)\b|\b(?:a|an|another|some|found|got|see|seeing)\s+(?:[\w-]+\s+)?problems?\b|\b(?:has|needs)\s+to\b|\b(?:first|second|third|last)\s+one\b/;
# "it" and "them", or "this" and "that" with nothing after them, mean the work that was just talked about.
my $POINTS = qr/\b(?:it|them)\b|\b(?:this|that|these|those)\s*(?:,|$)/;
my $PICK = qr/\b(?:only|just)\b/;
# A question that asks how things are, not for a change.
my $STATUS = qr/^\W*(?:(?:and|so|ok|okay|also|but|hey)\W+)*(?!(?:how|what)\s+(?:about|if)\b)(?:why|how|what|when|where|which|who|did|does|do|is|are|was|were|has|have)\b/;
# An order to merge, with what it lists: the requests it names are approved by it, not held back.
my $ORDER = qr/^\W*(?:(?:please|ok|okay|yes|sure|and|then|also)\W+)*(?:merge|ship|land)\b(?:[\s,&]*(?:(?:and|then|pr|mr|request|it|them|these|those|both|all)\b|[#!]?\d+))*/;
# What may follow the list of an order: the end of the sentence, or a further everyday order.
my $FOLLOWS = qr/^[\s,]*(?:(?:and|then|also|please|now|too|thanks|as\s+well|into\s+[\w\/.-]+)\b[\s,]*)*(?:(?:run|open|start|remove|update|continue|release|deploy|report)\b.*)?\W*$/;
# A branch or an item of a tracker: which request it belongs to is not known here.
my $WORK = qr/\b(?:feat|fix|chore|docs|refactor|test|hotfix|bugfix|release)\/[\w.\/-]+|\b[a-z]{2,10}-\d+\b/;

# What the message SAID holds back: (ALL, OWN, the request numbers it holds back). ALL: every approval before it ends.
# OWN: what follows its first sentence puts off or faults the work without naming a request, so the message approves
# nothing itself either. ANSWERED: its first sentence was read as a yes, so only what follows is looked at.
sub holds_back {
  my ($said, $answered) = @_;
  return (1, 1) if decode('UTF-8', $said) =~ /(?=\p{L})\P{Latin}/;
  (my $t = $said) =~ s/$REQUEST_URL/ #$3 /g;
  $t =~ s/^[ \t]*\d{1,2}[.)](?=\s)//mg;
  my @parts = split /((?:[?;]|!(?!\d)|(?<!\d)\.|\.(?!\d))+|\n+)/, $t;
  my (%held, $all, $own);
  for (my $i = $answered ? 2 : 0; $i < @parts; $i += 2) {
    my ($s, $end) = ($parts[$i], $parts[$i + 1] // '');
    next if $end =~ /\?/ && $s =~ $STATUS;
    $all = 1 if $s =~ $PICK || $s =~ $WORK;
    my $rest = $s;
    if ($s !~ $HOLD && $s !~ $TROUBLE && $s =~ $ORDER) {
      my $after = substr $s, $+[0];
      $rest = $after if $after =~ $FOLLOWS;
    }
    my @named = $rest =~ /(?:[#!]|(?<![\w.\/#!-]))(\d+)(?!\w|\.\d|%)/g;
    $held{$_} = 1 for @named;
    $all = 1 if !@named && ($rest =~ $HOLD || $rest =~ $TROUBLE || $rest =~ $POINTS);
    $own = 1 if $i && !@named && ($rest =~ $HOLD || $rest =~ $TROUBLE);
  }
  return ($all ? 1 : 0, $own ? 1 : 0, sort keys %held);
}

# --- the replay ------------------------------------------------------------------------------------------------------

my $branches = join '|', map { quotemeta } qw(main master dev develop production prod), split(' ', $ENV{ASKS_BRANCHES} // '');
my @events = <STDIN>;
my $latest = 1;
for my $line (reverse @events) {
  chomp $line;
  my ($kind, $at, $cwd, $ask_at, $ask_cwd, $text, $ask) = split /$FIELD/, $line, -1;
  next unless defined $text;
  s/$LINE/\n/g for $text, $ask //= '';
  my $said = plain($text);
  if ($kind ne 'm') {
    my ($all, undef, @held) = holds_back($said, 0);
    print join($FIELD, 'D', "$REQUEST$_"), "\n" for @held;
    last if $all || takes_back($said);
    next;
  }
  last unless $text =~ /\S/;
  # The owner's latest words about a merge, for a refusal to quote.
  if ($latest && $said =~ /\bmerg/) {
    (my $words = $text) =~ s/\s+/ /g;
    print join($FIELD, 'S', $words), "\n";
  }
  my $q = $ask =~ /\S/ ? questions($ask, $branches) : undef;
  # The owner typed after the question was there; a time that is missing proves nothing.
  my $after = $ask_at ne '' && $at ne '' && $ask_at le $at;
  my $answer = answer($said);
  my $numbers = $answer && $answer->[0] eq 'numbers';
  my $counted = 0;
  # What this message holds back is printed before what it approves, so that it wins. A numbered answer says which
  # question its "no" is for (judge).
  my ($all, $own, @held) = $numbers ? (0, 0) : holds_back($said, $answer ? 1 : 0);
  my %held = map { $_ => 1 } @held;
  print join($FIELD, 'D', "$REQUEST$_"), "\n" for @held;
  if ($answer && $q && $after) {
    my ($yes, $no, $note, $ends) = judge($answer, $q);
    $all ||= $ends;
    print join($FIELD, 'D', $_), "\n" for @$no, (@$no ? '*' : ());
    print join($FIELD, 'G', $ask_at, $ask_cwd, $_), "\n" for $own ? () : @$yes;
    print join($FIELD, 'N', $note), "\n" if $latest && $note;
    $counted = !$note && $numbers;
  } elsif ($answer && $latest && $said !~ /\bmerge\b/) {
    print join($FIELD, 'N', 'unnamed'), "\n";
  }
  if ($said =~ /\b(?:merge|deliver|ship|land|push|release|bring|take)/) {
    my @named = $q && $after ? @{ $q->{all} } : ();
    # A bare word covers what the question named, less what this message holds back. When nothing is left, a name no
    # request has keeps every merge beyond the question.
    if (@named && ($own || %held)) {
      @named = $own ? () : grep { !/(\d+)$/ || !$held{$1} } @named;
      @named = ("${REQUEST}0") unless @named;
    }
    (my $flat = $text) =~ s/\n/$LINE/g;
    print join($FIELD, 'C', $at, $ask_at, $cwd, $ask_cwd, "@named", $flat), "\n";
  }
  $latest = 0;
  # A message that holds back ends what came before it, for the requests it names (above) or for all.
  last if $all || (!$counted && takes_back($said));
}
