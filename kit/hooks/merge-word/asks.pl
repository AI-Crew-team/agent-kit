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

# A word that stops or cancels, in all its forms. It ends every approval wherever it stands: no object, position or
# question makes an exception.
my $STOP = qr/\b(?:stop(?:s|ped|ping)?|wait(?:s|ed|ing)?|hold(?:s|ing)?|held|paus(?:e|es|ed|ing)|halt(?:s|ed|ing)?|(?:hang(?:s|ing)?|hung) on|cancel(?:s|l?ed|l?ing|lation)?|abort(?:s|ed|ing)?|revert(?:s|ed|ing)?|und(?:o|oes|one|oing|id)|roll(?:s|ed|ing)? ?back|withdr(?:aw|aws|awn|awing|ew)|revok(?:e|es|ed|ing)|retract(?:s|ed|ing)?|rescind(?:s|ed|ing)?|never ?mind|nvm|not yet|not now|not so fast|scratch(?:es|ed)? that|(?:forget|forgets|forgot|forgetting) it|call(?:s|ed|ing)? it off|(?:take|takes|took|taken|taking) (?:it|that) back|second thoughts?|chang(?:e|es|ed|ing) (?:my|our) mind|let\x27?s not)\b/;
# Other ways to say "not now".
my $PUT_OFF = qr/\b(?:(?:leave|keep) (?:it|them|these) open|do nothing|(?:merge(?: (?:it|them|this|these))?|do (?:it|them)) (?:later|tomorrow|tonight))\b/;

sub takes_back {
  my ($t) = @_;
  return 1 if $t =~ /request interrupted by user/;
  # Punctuation, Markdown and emoji around a word change nothing.
  (my $words = $t) =~ s/[^a-z0-9\x27]+/ /g;
  return 1 if $words =~ $STOP || $words =~ $PUT_OFF;
  my @parts = split /((?:[!?;]|(?<!\d)\.|\.(?!\d))+|\n+)/, $t;
  for (my $i = 0; $i < @parts; $i += 2) {
    my ($s, $end) = ($parts[$i], $parts[$i + 1] // '');
    next if $s =~ $REPEAT;
    my $question = $end =~ /\?/;
    # "Why haven't you merged?" asks for the merge.
    next if $question && $s =~ /^\W*(?:why|how come)\s+(?:(?:have|has|did|is|was|are|were|ca|wo)n\x27t\b|(?:is|was|are|were)\s+(?:it|this|that|they|you)\s+(?:still\s+)?not\b)/;
    return 1 if $s =~ /^\W*(?:(?:actually|oh|well|hmm|um|please|ok|okay|sorry)\W+)*(?:no|nope|nah)\b(?!\s+(?:need|idea|worries|problem))/;
    return 1 if $s =~ /^\W*(?:(?:actually|oh|well|hmm|um|please|ok|okay)\W+)*(?:don\x27?t|do not)\W*$/;
    return 1 if $s =~ /\b(?:don\x27?t|do not)\s+(?:do\s+(?:it|that|this|them)|go\s+ahead|continue|proceed)\b/;
    return 1 if $s =~ /\bare\s+you\s+sure\b/;
    return 1 if $question && $s =~ /\bshould\s+(?:we|i|you)\b/ && $s =~ /\b(?:merg|ship|land)/;
    next if $question && $s !~ /^\W*(?:how|what)\s+(?:about|if)\b/ && $s =~ /^\W*(?:why|how|what|where|which|who|did|does|is|are|was|were|has|have)\b/ && $s !~ /n\x27t\b|\bnot\b/;
    return 1 if $s =~ /n\x27t\b|\b(?:not|never|dont|without|no)\b/ && $s =~ /\b(?:merg\w*|ship\w*|land(?:ing|ed|s)?|deliver\w*)\b/;
    return 1 if !$question && $s =~ /^\W*(?:(?:please|ok|okay|yes|and|but|so|then|only)\W+)*(?:merge|ship|land)\b/ && $s =~ /\b(?:when|if|after|once|until|unless|before|later)\b/;
  }
  return 0;
}

my $AGREE = qr/(?:yes|yeah|yep|yup|ok|okay|sure|approved|lgtm|go\s+ahead|go\s+for\s+it|do\s+it|please\s+do|merge)/;
# A plain "no" answers its own question; "wait", "hold" and "later" hold the work back whatever was asked.
my $REFUSAL = qr/(?:no|nope|nah|no\s+thanks)/;
my $NO = qr/(?:no|nope|nah|not\s+now|no\s+thanks|later|wait|hold|don\x27?t)/;

# What the owner's message answers: (['yes'], ['all'], ['both'] or ['numbers', {N => 1|0}, {N => 1}], what rest.pl read,
# its links by their number there) or ().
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
    return $twice ? () : (['numbers', \%got, \%waits]);
  }
  my @links;
  $whole =~ s{$REQUEST_URL}{push @links, $LINKED . lc("$1/$2") . "#$3"; " #LINK$#links-$3 "}ge;
  my $m = read_message($whole) or return ();
  return () unless $m->{yes} || $m->{merge} || $m->{all} || $m->{both};
  return ([ $m->{both} ? 'both' : $m->{all} ? 'all' : 'yes' ], $m, \@links);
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

# What a later message holds back: (ALL, TEXT, the names of the requests). ALL: every approval before it ends ("pick": by
# a word that picks). TEXT: what of it may name the branch or item of a request, which only grants.sh can tell.
sub holds_back {
  my ($said) = @_;
  return (1, '') if decode('UTF-8', $said) =~ /(?=\p{L})\P{Latin}/;
  my @links;
  (my $t = $said) =~ s{$REQUEST_URL}{push @links, $LINKED . lc("$1/$2") . "#$3"; " \x01$#links "}ge;
  $t =~ s/^[ \t]*\d{1,2}[.)](?=\s)//mg;
  $t =~ s/\b(?:pr|mr)(?=\d)/#/g;
  my $pick = $t =~ $PICKS && $t =~ /[#!]\s*\d|\x01|(?<![\w.\/-])\d+(?!\w|\.\d|%)/;
  my @parts = split /((?:[?;]|!(?!\d)|(?<!\d)\.|\.(?!\d))+|\n+)/, $t;
  my (%held, @texts);
  for (my $i = 0; $i < @parts; $i += 2) {
    my ($s, $end) = ($parts[$i], $parts[$i + 1] // '');
    next if $end =~ /\?/ && $s =~ $STATUS && !($s =~ $ASKS_FOR && $s !~ /\bmerg/);
    next if $s =~ $REPEAT || $s =~ $ORDERED;
    $held{"$REQUEST$_"} = 1 for $s =~ /(?:[#!]|(?<![\w.\/#!\x01-]))(\d+)(?!\w|\.\d|%)/g;
    $held{ $links[$_] } = 1 for $s =~ /\x01(\d+)/g;
    push @texts, $s;
  }
  return ($pick ? 'pick' : 0, join(' ; ', @texts), sort keys %held);
}

# Whether the item ID of the approving message, its links LINKS, is the request NAME.
sub same_request {
  my ($id, $links, $name) = @_;
  return $links->[$1] eq $name if $id =~ /^LINK(\d+)-/;
  $id =~ s/^REQUESTNO-//;
  return $name =~ /(?<!\d)\Q$id\E$/;
}

# --- the replay ------------------------------------------------------------------------------------------------------

# The messages are read oldest first. @blocks holds the lines of each one that still counts, and is printed newest first.
my $branches = join '|', map { quotemeta } qw(main master dev develop production prod), split(' ', $ENV{ASKS_BRANCHES} // '');
my @events = <STDIN>;
# %asked: every request asked about or named so far. $question: the last one, [ask_at, ask_cwd, names]; since it, %gone
# holds what was taken back by name, $since the text that may name a branch, $stopped that a general stop came.
my (@blocks, %asked, $question, %gone, $stopped, $picked);
my $since = '';
for my $index (0 .. $#events) {
  chomp(my $line = $events[$index]);
  my ($kind, $at, $cwd, $ask_at, $ask_cwd, $text, $ask) = split /$FIELD/, $line, -1;
  next unless defined $text;
  s/$LINE/\n/g for $text, $ask //= '';
  my $latest = $index == $#events;
  my $said = plain($text);
  # An author that cannot be told: nothing before it counts.
  if ($kind eq 'm' && $text !~ /\S/) { @blocks = (); $question = undef; next }
  my ($q, $after, $answer, $read, $links, $yes, $no, $note, $ends, $counted, $own);
  if ($kind eq 'm') {
    $q = $ask =~ /\S/ ? questions($ask, $branches) : undef;
    # The owner typed after the question was there; a time that is missing proves nothing.
    $after = $ask_at ne '' && $at ne '' && $ask_at le $at;
    if ($q && $after && @{ $q->{all} }) {
      $question = [ $ask_at, $ask_cwd, @{ $q->{all} } ];
      $asked{$_} = 1 for @{ $q->{all} };
      (%gone, $stopped, $picked) = ();
      $since = '';
    }
    ($answer, $read, $links) = answer($said);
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
      $yes = [ grep { my $name = $_; !grep { same_request($_, $links, $name) } @{ $read->{no} } } @$yes ];
    }
    # A yes to a question that was not read as an approval.
    $own = 1 if !$answer && $q && $after && $said =~ /^\W*$AGREE\b/;
  }
  my ($all, $named, @held) = holds_back($said);
  # A message that was read names requests to approve them; only a word that picks still counts.
  ($all, $named, @held) = ($all eq 'pick' ? 'pick' : 0, '') if $read;
  if ($kind eq 'm' && $answer && $answer->[0] eq 'numbers' && !$counted) {
    # "1) yes 2) no" that answers no question the hook can read: a list with a refusal holds everything back.
    my @n = sort { $a <=> $b } keys %{ $answer->[1] };
    $all = 1 if @n > 1 && !(grep { $n[$_] != $_ + 1 } 0 .. $#n) && grep { !$answer->[1]{$_} } @n;
  }
  @held = () if $counted;
  my $stops = $all || $ends || (!$counted && takes_back($said));
  if ($stops) {
    @blocks = ([ map { join($FIELD, 'K', $_) } sort keys %asked ]);
    if ($all eq 'pick') { $picked = 1 } else { $stopped = 1 }
  }
  my @block;
  if ($kind eq 'm') {
    # The owner's latest words about a merge, or a yes that was not read, for a refusal to quote.
    if ($latest && ($own || $said =~ /\bmerg/)) {
      (my $words = $text) =~ s/\s+/ /g;
      push @block, join($FIELD, 'S', $words);
    }
  }
  # What this message holds back is printed before what it approves, so that it wins.
  push @held, @$no if $no;
  push @block, map { join($FIELD, 'D', $_) } @held;
  $gone{$_} = 1 for map { /(\d+)$/ } @held;
  if ($kind eq 'm') {
    if (defined $note) {
      push @block, join($FIELD, 'D', '*') if @$no;
      push @block, map { join($FIELD, 'G', $ask_at, $ask_cwd, $_) } $own ? () : @$yes;
      push @block, join($FIELD, 'N', $note) if $latest && $note;
    } elsif ($answer && $latest && $said !~ /\bmerge\b/) {
      push @block, join($FIELD, 'N', 'unnamed');
    }
    # A message that links requests without a question the hook reads still says which ones a bare word speaks of.
    if ($latest && !($q && @{ $q->{all} })) {
      my @linked;
      push @linked, $LINKED . lc("$1/$2") . "#$3" while $ask =~ /$REQUEST_URL/g;
      push @block, join($FIELD, 'B', "@linked") if @linked;
    }
    (my $flat = $text) =~ s/\n/$LINE/g;
    if ($said =~ /\b(?:merge|ship|land)/) {
      my @names = $q && $after ? @{ $q->{all} } : ();
      # A name no request has keeps every merge beyond the question.
      @names = ("${REQUEST}0") if @names && $own;
      push @block, join($FIELD, 'C', $at, $ask_at, $cwd, $ask_cwd, "@names", $flat);
    }
    # After a general stop, the owner's "merge" approves the last question's requests again, at what was recorded then.
    if ($stopped && !$picked && $question && !$stops && !($q && @{ $q->{all} }) && $read && $read->{merge}) {
      my ($when, $where, @names) = @$question;
      push @block, join($FIELD, 'T', $since) if $since =~ /\S/;
      push @block, map { join($FIELD, 'R', $when, $where, $_, $flat) } grep { !(/(\d+)$/ && $gone{$1}) } @names;
    }
    $asked{"$REQUEST$_"} = 1 for $said =~ /\bmerge\b/ ? $said =~ /[#!](\d+)/g : ();
  }
  if ($named =~ /\S/) {
    push @block, join($FIELD, 'T', $named);
    $since .= "$named ; ";
  }
  push @blocks, \@block;
}
print "$_\n" for map { @$_ } reverse @blocks;
