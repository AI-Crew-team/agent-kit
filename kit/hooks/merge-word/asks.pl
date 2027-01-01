#!/usr/bin/env perl
# merge-word's grammar for what stays approved: the agent's question, the owner's answer and what takes an approval back.
# grants.sh runs it. It only reads text.
#
# Standard input: one line per event of the transcript, oldest first, fields split by \x1f, newlines inside a field as \x1e (index: the record of an owner message):
#   kind  at  cwd  ask_at  ask_cwd  text  ask  index
# kind "m" is an owner message (text empty: its author cannot be told), "a" an answer the owner picked in AskUserQuestion,
# "i" an interrupt, "t" a text of the agent. ask is the agent's message directly before an owner message, or empty.
#
# Standard output, first Q, then newest first down to the latest message that takes approvals back:
#   Q  cwd  asked  names  refused  text  for a bare "merge": asked when an agent message named a request, the latest such
#                                  one's names less the refused, the numbers refused since, and the text since, as for T
#   G  ask_at  ask_cwd  name       the owner answered yes: the question asked to merge name, at the commit recorded by ask_at
#   C  at  ask_at  cwd  ask_cwd  names  index  text     a message that may itself be the word; names are what the question named
#   D  name|*                      the owner held name back (* : said no to a question, so no approval by item id holds either)
#   T  text                        a later message, to match against the branch or item recorded for an approved request
#   N  unclear|unnamed             the latest message answers yes, and no approval can be read from it
# A name is REQUESTNO-<number> or link:<host/owner/repo>#<number>, the forms named_requests prints.
#
# The rules, all of which fail towards asking again:
#   - A clear stop in a later message ends every approval (takes_back). One that names a request and is neither a plain
#     status question nor an order to merge it ends that request's (holds_back). Every other message keeps them. One in
#     another script ends all, since a stop cannot be read there.
#   - A bare "merge" covers the requests named in the latest agent message that names any (a question's own, when it is
#     one), less every one refused since, at the commits of its time. A refused one comes back only when a question asks
#     for it again or the owner names it in an order.
#   - The message that approves is read strictly: what stands beside the approving words has to be read (rest.pl).
#   - HTML, link titles, reference definitions and a link whose text names another request make the whole message count
#     for nothing: the owner would read something else than the hook.
use strict;
use warnings;
use Encode qw(decode);
use File::Basename qw(dirname);
require(dirname(__FILE__) . '/rest.pl');

my ($FIELD, $LINE, $MARK) = ("\x1f", "\x1e", "\x01");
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

sub last_sentence { return (split /(?<=[.!?])\s+/, $_[0])[-1] // '' }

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

# What the owner typed, in lower case and without pasted content and code blocks: for the answer, and as the one form every
# cancel check reads, with a request link as \x01<index> and Markdown, punctuation and emoji as spaces. Also those links.
sub forms {
  my ($t) = @_;
  $t =~ s/<pasted_content\b[^>]*>.*?<\/pasted_content[^>]*>/ /gs;
  $t =~ s/```.*?```/ /gs;
  $t =~ s/\xe2\x80\x99/\x27/g;
  my $typed = $t = lc $t;
  my @links;
  $t =~ s{$REQUEST_URL}{push @links, $LINKED . lc("$1/$2") . "#$3"; " \x01$#links "}ge;
  $t =~ s/[^a-z0-9\x27.?!;#%\/\n\x01_-]+/ /g;
  $t =~ s/(?<![a-z0-9])[\x27_-]+|[\x27_-]+(?![a-z0-9])/ /g;
  $t =~ s/\b(?:pr|mr)(?=\d)/#/g;
  return ($typed, $t, \@links);
}

# A word that stops or cancels, in all its forms. It ends every approval wherever it stands: no object, position or
# question makes an exception.
my $STOP = qr/\b(?:stop(?:s|ped|ping)?|wait(?:s|ed|ing)?|hold(?:s|ing)?|held|paus(?:e|es|ed|ing)|withh(?:olds?|olding|eld)|suspend(?:s|ed|ing)?|freez(?:es?|ing)|froze|frozen|withdrawals?|retractions?|halt(?:s|ed|ing)?|(?:hang(?:s|ing)?|hung) on|cancel(?:s|l?ed|l?ing|l?ation)?|abort(?:s|ed|ing)?|revert(?:s|ed|ing)?|und(?:o|oes|one|oing|id)|roll(?:s|ed|ing)?(?: (?:it|that|this|them))? ?back|withdr(?:aw|aws|awn|awing|ew)|revok(?:e|es|ed|ing)|retract(?:s|ed|ing)?|rescind(?:s|ed|ing)?|never ?mind|nvm|not yet|not now|not so fast|scratch(?:es|ed|ing)? (?:it|that|this|them)|(?:forget|forgets|forgot|forgetting) (?:it|that|this|them)|call(?:s|ed|ing)? (?:it|that|this|them) off|(?:take|takes|took|taken|taking) (?:it|that|this|them) back|second thoughts?|chang(?:e|es|ed|ing) (?:my|our) minds?|let\x27?s not|not just yet|not right now|not today|hang tight|let us not|skip the merge)\b/;
# Other ways to say "not now". $WHEN, a condition or a time, puts the merge off in a sentence that speaks of it.
my $PUT_OFF = qr/\b(?:(?:leave|keep) (?:it|them|these) open|do nothing|do (?:it|them) (?:later|tomorrow|tonight))\b/;
my $WHEN = qr/\b(?:if|unless|when|once|after|before|until|till|a while|whether|as soon as|as long as|provided|providing|assuming|given|pending|subject to|depending|on condition|in case|first|later|maybe|perhaps|but|except|only|waiting for|tomorrow|tonight)\b/;
my $MERGING = qr/\b(?:merg\w*|ship\w*|land(?:ing|ed|s)?)\b/;

sub takes_back {
  my ($t) = @_;
  return 1 if $t =~ /request interrupted by user/;
  (my $words = $t) =~ s/[^a-z0-9\x27]+/ /g;
  return 1 if $words =~ $STOP || $words =~ $PUT_OFF;
  my @parts = split /((?:[!?;]|(?<!\d)\.|\.(?!\d))+|\n+)/, $t;
  for (my $i = 0; $i < @parts; $i += 2) {
    my ($s, $end) = ($parts[$i], $parts[$i + 1] // '');
    my $question = $end =~ /\?/;
    # "Why haven't you merged?" asks for the merge.
    next if $question && $s =~ /^\W*(?:why|how come)\s+(?:(?:have|has|did|is|was|are|were|ca|wo)n\x27t\b|(?:is|was|are|were)\s+(?:it|this|that|they|you)\s+(?:still\s+)?not\b)/;
    return 1 if $s =~ /^\W*(?:(?:actually|oh|well|hmm|um|please|ok|okay|sorry|but|thanks)\W+)*(?:no|nope|nah)\b/;
    return 1 if $s =~ /^\W*(?:(?:actually|oh|well|hmm|um|please|ok|okay)\W+)*(?:don\x27?t|do not)\W*$/;
    return 1 if $s =~ /\b(?:don\x27?t|do not)\s+(?:do\s+(?:it|that|this|them)|go\s+ahead|continue|proceed)\b/;
    return 1 if $s =~ /\bare\s+you\s+sure\b/;
    return 1 if $question && $s =~ /\bshould\s+(?:we|i|you)\b/ && $s =~ $MERGING;
    return 1 if $s =~ $MERGING && $s =~ $WHEN;
    next if $question && $s !~ /^\W*(?:how|what)\s+(?:about|if)\b/ && $s =~ /^\W*(?:why|how|what|where|which|who|did|does|is|are|was|were|has|have)\b/ && $s !~ /n\x27t\b|\bnot\b/;
    return 1 if $s =~ /n\x27t\b|\b(?:not|never|dont|without|no)\b/ && $s =~ /\b(?:merg\w*|ship\w*|land(?:ing|ed|s)?|deliver\w*)\b/;
  }
  return 0;
}

my $AGREE = qr/(?:yes|yeah|yep|yup|ok|okay|sure|approved|lgtm|go\s+ahead|go\s+for\s+it|do\s+it|please\s+do|merge)/;
# A plain "no" answers its own question; "wait", "hold" and "later" hold the work back whatever was asked.
my $REFUSAL = qr/(?:no|nope|nah|no\s+thanks)/;
my $NO = qr/(?:no|nope|nah|not\s+now|no\s+thanks|later|wait|hold|don\x27?t)/;

# What the owner's message answers: (['yes'], ['all'], ['both'] or ['numbers', {N => 1|0}, {N => 1}], what rest.pl read,
# its links by their number there, whether the whole message was read).
sub answer {
  my ($t) = @_;
  (my $whole = $t) =~ s/^\s+|\s+$//g;
  my $item = qr/\d+\s*[.):-]?\s*(?:$AGREE(?:\W+(?:please|thanks|it|them|merge)\b)*|$NO)/;
  if ($whole =~ /^(?:$item)(?:[\s,;.!]+(?:and\s+)?(?:$item))*[\s.!]*$/) {
    my (%got, %waits, $twice);
    while ($whole =~ /(\d+)\s*[.):-]?\s*($AGREE|$NO)(?![a-z])/g) {
      $twice = 1 if exists $got{$1};
      my ($n, $word) = ($1, $2);
      $got{$n} = $word =~ /^$NO$/ ? 0 : 1;
      $waits{$n} = 1 if !$got{$n} && $word !~ /^$REFUSAL$/;
    }
    return $twice ? () : (['numbers', \%got, \%waits], undef, undef, 1);
  }
  my @links;
  $whole =~ s{$REQUEST_URL}{push @links, $LINKED . lc("$1/$2") . "#$3"; " #LINK$#links-$3 "}ge;
  my $m = read_message($whole) or return ();
  return (undef, undef, undef, 1) unless $m->{yes} || $m->{merge} || $m->{all} || $m->{both};
  return ([ $m->{both} ? 'both' : $m->{all} ? 'all' : 'yes' ], $m, \@links, 1);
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
# An order to merge and nothing else: what it lists is approved by it, not held back.
my $LISTED = qr/(?:[#!]?\d+|\x01\d+|[\w.-]+\/[\w.\/-]*\w)/;
my $ORDERED = qr/^\W*(?:(?:please|ok|okay|yes|sure|and|then|also)\W+)*merge\s+$LISTED(?:\s*(?:,|and\b)\s*$LISTED)*\W*$/;
# A word that picks. Beside a request it ends every approval: which one was picked is not read.
my $PICKS = qr/\b(?:only|just|except|alone|but\s+not)\b/;

# What a later message holds back: (ALL, TEXT, the names refused, the names held). ALL: every approval before it ends ("pick":
# by a word that picks). TEXT: what may name a branch or item. A name under a stop word, no negation, is held, not refused.
sub holds_back {
  my ($said, $links, $typed) = @_;
  return (1, '', []) if decode('UTF-8', $typed) =~ /(?=\p{L})\P{Latin}/;
  my $pick = $said =~ $PICKS && $said =~ /[#!]\s*\d|\x01|(?<![\w.\/-])\d+(?!\w|\.\d|%)/;
  my @parts = split /((?:[?;]|!(?!\d)|(?<!\d)\.|\.(?!\d))+|\n+)/, $said;
  my (%held, %refused, @texts);
  for (my $i = 0; $i < @parts; $i += 2) {
    my ($s, $end) = ($parts[$i], $parts[$i + 1] // '');
    next if $end =~ /\?/ && $s =~ $STATUS && !($s =~ $ASKS_FOR && $s !~ /\bmerg/);
    next if $s =~ $ORDERED;
    my @names = map { "$REQUEST$_" } $s =~ /(?:[#!]|(?<![\w.\/#!\x01-]))(\d+)(?!\w|\.\d|%)/g;
    push @names, map { $links->[$_] } $s =~ /\x01(\d+)/g;
    $held{$_} = 1 for @names;
    (my $words = $s) =~ s/[^a-z0-9\x27]+/ /g;
    unless ($words =~ $STOP && $s !~ /n\x27t\b|\b(?:not|never|dont|no)\b/) { $refused{$_} = 1 for @names }
    push @texts, $s;
  }
  return ($pick ? 'pick' : 0, join(' ; ', @texts), [ sort keys %refused ], sort keys %held);
}

sub number { return $_[0] =~ /(\d+)$/ ? $1 : () }

# Whether the item ID of the approving message, its links LINKS, is the request NAME.
sub same_request {
  my ($id, $links, $name) = @_;
  return $links->[$1] eq $name if $id =~ /^LINK(\d+)-/;
  $id =~ s/^REQUESTNO-//;
  return $name =~ /(?<!\d)\Q$id\E$/;
}

# A word that turns something down, for an answer that is not fully read.
my $TURNS_DOWN = qr/\b(?:no|nope|nah|not|nor|never|dont|close|reject|skip|drop|hold|wait|later)\b|n\x27t\b/;

# The requests an agent's message names, as [at, cwd, names], or nothing when it names none. A recognised question names
# its own. A link says its request; a bare number of a message the owner may read another way than the hook covers none.
sub naming {
  my ($raw, $at, $cwd, $branches) = @_;
  my $q = questions($raw, $branches);
  return [ $at, $cwd, @{ $q->{all} } ] if $q && @{ $q->{all} };
  my $whole = unfenced($raw);
  my $t = $whole // $raw;
  my (@names, %linked);
  while ($t =~ s/$REQUEST_URL/ /) { $linked{$3} = 1; push @names, $LINKED . lc("$1/$2") . "#$3" }
  push @names, map { "$REQUEST$_" } grep { !$linked{$_} }
    $t =~ /(?<![\w\/&.-])(?<!issue )(?<!item )(?<!task )(?<!card )(?<!ticket )(?:[#!]|\b(?:pr|mr|pull request|merge request|request)\s*[#!]?)(\d+)(?![\w%]|\.\d)/giaa;
  return () unless @names;
  # With a code block left open nobody can tell what the owner sees as text: it covers nothing.
  return [ $at, $cwd ] unless defined $whole;
  return [ $at, $cwd, readable($raw) ? @names : grep { /^$LINKED/ } @names ];
}

# --- the replay ------------------------------------------------------------------------------------------------------

# The messages are read oldest first. @blocks holds the lines of each one that still counts, and is printed newest first.
my $branches = join '|', map { quotemeta } qw(main master dev develop production prod), split(' ', $ENV{ASKS_BRANCHES} // '');
my @events = <STDIN>;
# $scope: what the latest naming message named (naming); %gone the refused numbers, and $since the text since the last
# question that may name a branch. %ordered: the numbers an order to merge has named, refused without a scope too.
my (@blocks, $scope, %gone, %ordered);
my $since = '';
# What the agent said after the owner's last message changes nothing of it.
pop @events while @events && $events[-1] =~ /^t$FIELD/;
for my $index (0 .. $#events) {
  chomp(my $line = $events[$index]);
  my ($kind, $at, $cwd, $ask_at, $ask_cwd, $text, $ask, $record) = split /$FIELD/, $line, -1;
  next unless defined $text;
  s/$LINE/\n/g for $text, $ask //= '';
  if ($kind eq 't') {
    my $named_now = naming($text, $at, $cwd, $branches) or next;
    # What the owner typed before any request was named takes nothing back.
    $since = '' unless $scope;
    $scope = $named_now;
    next;
  }
  my $latest = $index == $#events;
  my ($typed, $said, $said_links) = forms($text);
  # An author that cannot be told: nothing before it counts, and it refuses what was asked.
  if ($kind eq 'm' && $text !~ /\S/) {
    @blocks = ();
    $gone{$_} = 1 for $scope ? map { number($_) } @{$scope}[ 2 .. $#$scope ] : ();
    next;
  }
  my ($q, $after, $answer, $read, $links, $yes, $no, $note, $ends, $counted, $own, $whole);
  if ($kind eq 'm') {
    $q = $ask =~ /\S/ ? questions($ask, $branches) : undef;
    # The owner typed after the question was there; a time that is missing proves nothing.
    $after = $ask_at ne '' && $at ne '' && $ask_at le $at;
    if ($q && $after && @{ $q->{all} }) {
      $scope = [ $ask_at, $ask_cwd, @{ $q->{all} } ];
      delete $gone{$_} for map { number($_) } @{ $q->{all} };
      $since = '';
    }
    ($answer, $read, $links, $whole) = answer($typed);
    ($yes, $no, $note, $ends) = judge($answer, $q) if $answer && $q && $after;
    # A numbered answer says which question its "no" is for, when it was read against one.
    $counted = $answer && $answer->[0] eq 'numbers' && defined $note && !$note;
    # Further orders to merge narrow a yes to what they name; what the yes did not cover makes it count for nothing.
    if ($read && $yes && @$yes) {
      my @named = (@{ $read->{ids} }, @{ $read->{loose} });
      if (@named) {
        $own = 1 if $read->{yes} && grep { my $id = $_; !grep { same_request($id, $links, $_) } @$yes } @named;
        $yes = [ grep { my $name = $_; grep { same_request($_, $links, $name) } @named } @$yes ];
      }
      $own = 1 if @{ $read->{no} } && !@named;
      $yes = [ grep { my $name = $_; !grep { same_request($_, $links, $name) } @{ $read->{no} }, @{ $read->{done} } } @$yes ];
    }
    # A yes to a question that was not read as an approval.
    $own = 1 if !$answer && $q && $after && $said =~ /^\W*$AGREE\b/;
  }
  my ($all, $named, $refused, @held) = holds_back($said, $said_links, $typed);
  # A message that was read names requests to approve them; only a word that picks still counts.
  ($all, $named, $refused, @held) = ($all eq 'pick' ? 'pick' : 0, '', []) if $read;
  # An answer to a merge question that turns something down and is not fully read works like a pick.
  my $half = $q && $after && @{ $q->{all} } && ($answer ? $note : !$whole);
  if ($kind eq 'm' && $answer && $answer->[0] eq 'numbers' && !$counted) {
    # "1) yes 2) no" that answers no question the hook can read: a list with a refusal holds everything back.
    my @n = sort { $a <=> $b } keys %{ $answer->[1] };
    $half ||= @n > 1 && !(grep { $n[$_] != $_ + 1 } 0 .. $#n) && grep { !$answer->[1]{$_} } @n;
  }
  $all = 'pick' if $half && grep { $_ =~ $TURNS_DOWN && !/\?\s*$/ } split /(?<=[.!?;])|\n+/, $said;
  @held = @$refused = () if $counted;
  @blocks = () if $all || $ends || (!$counted && takes_back($said));
  # The one record of what is refused; an order that names a request takes it out again.
  my @ordered = $read && $read->{merge} ? map { number($_) } @{ $read->{ids} }, @{ $read->{loose} } : ();
  delete $gone{$_} for @ordered;
  my @asked = $scope ? @{$scope}[ 2 .. $#$scope ] : ();
  push @$refused, $all eq 'pick' ? @asked : ();
  $gone{$_} = 1 for grep { $scope || $ordered{$_} } map { number($_) } @$refused;
  $gone{$_} = 1 for map { number($_) } @{ $no // [] }, $read ? (@{ $read->{no} }, @{ $read->{done} }) : ();
  $ordered{$_} = 1 for @ordered, $said =~ /\bmerge\b/ ? $said =~ /[#!](\d+)/g : ();
  my @cover = grep { !grep { $gone{$_} } number($_) } @asked;
  my @block;
  # What this message holds back is printed before what it approves, so that it wins.
  push @held, @$no if $no;
  push @block, map { join($FIELD, 'D', $_) } @held;
  if ($kind eq 'm') {
    if (defined $note) {
      push @block, join($FIELD, 'D', '*') if @$no;
      push @block, map { join($FIELD, 'G', $ask_at, $ask_cwd, $_) } $own ? () : @$yes;
      push @block, join($FIELD, 'N', $note) if $latest && $note;
    } elsif ($answer && $latest && $said !~ /\bmerge\b/) {
      push @block, join($FIELD, 'N', 'unnamed');
    }
    (my $flat = $text) =~ s/\n/$LINE/g;
    # The owner's latest words about a merge, or a yes that was not read, for a refusal to quote.
    push @block, join($FIELD, 'S', join(' ', split /\s+/, $text)) if $latest && ($own || $said =~ /\bmerg/);
    if ($said =~ /\b(?:merge|ship|land)/) {
      # What the latest naming message asked about counts at its time: a commit made after it needs a new word. An order
      # that names another request counts at its own.
      my $old = $scope && !grep { my $n = $_; !grep { number($_) eq $n } @asked } @ordered;
      my @names = @cover;
      # A name no request has keeps every merge beyond the question.
      @names = ("${REQUEST}0") if $q && $after && @{ $q->{all} } && $own;
      push @block, join($FIELD, 'C', $old ? $scope->[0] : $at, $old ? $scope->[0] : $ask_at, $cwd, $scope ? $scope->[1] : $ask_cwd, "@names", $record, $flat);
    }
  }
  if ($named =~ /\S/) {
    push @block, join($FIELD, 'T', $named);
    $since .= "$named ; ";
  }
  push @blocks, \@block;
}
my @cover = $scope ? grep { !grep { $gone{$_} } number($_) } @{$scope}[ 2 .. $#$scope ] : ();
print join($FIELD, 'Q', $scope ? $scope->[1] : '', $scope ? 1 : '', "@cover", join(' ', sort keys %gone), $scope ? $since : ''), "\n";
print "$_\n" for map { @$_ } reverse @blocks;
