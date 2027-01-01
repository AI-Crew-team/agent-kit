#!/usr/bin/env perl
# cleanup-handback's second reader. Reads a reply (environment CH_MESSAGE) and prints "ask" when it asks the owner for a yes to
# stop or remove something the agent could stop itself. Runs nothing.
# A sentence counts when it asks for permission ("may I", "can I", "shall I", "should I", "do you want me to", "want me to",
# "OK to", "is it OK to", "do I have your permission to", "I still need your yes to", "waiting for your yes to", "say yes and
# I") and its object is one of:
#   a. stop, kill, terminate or shut down + a noun phrase whose last word is process, server, container or PID (a number may
#      follow PID): "May I go ahead and stop the two test servers?";
#   b. remove or delete + a noun phrase whose last word is container, or volume or network when the phrase says leftover or
#      Docker: "May I remove the leftover Docker volumes?";
#   c. one of those verbs + it, them, these, those or both, when the reply also says that something runs ("PID 5", "still
#      running", "I started a server"): "The two test servers are still running. OK to stop them?".
# A question about code or a feature ("Should I delete the old payment service class?", "Should the stop button also remove the
# container?") is no ask for a yes, and neither is text in a code block, a block quote, double quotes or backticks. Anything
# unclear counts as no: a false block costs the owner a duplicate reply.
use strict;
use warnings;
use File::Spec ();

open(STDERR, '>', File::Spec->devnull) or die;

my $VERDICT = 'ask';
my $ASKED = qr/(?:
    \b(?:may|can|could|shall|should)\s+i
  | \b(?:do\s+you\s+want|would\s+you\s+like|want)\s+me\s+to
  | \b(?:is\s+it|would\s+it\s+be)\s+(?:ok|okay|fine|alright|all\s+right)\s+(?:for\s+me\s+)?to
  | \b(?:ok|okay)\s+to
  | \bdo\s+i\s+have\s+your\s+(?:permission|ok|okay|approval|yes|go-?ahead)\s+to
  | \bi\s+(?:still\s+|also\s+)?(?:need|require)\s+your\s+(?:yes|ok|okay|approval|permission|go-?ahead)\s+to
  | \b(?:waiting|awaiting|asking)\s+for\s+your\s+(?:yes|ok|okay|approval|permission|go-?ahead)\s+to
  | \bsay\s+yes\s+and\s+i
  | \b(?:confirm|approve|allow|permit)\b[^.?!]{0,40}\bi\s+(?:may|can|could|should)
)/x;
my $FILLER = qr/(?:(?:also|then|now|just|please|go\s+ahead\s+and)\s+)*/;
my $STOP = qr/(?:stop|kill|terminate|shut\s+down)/;
my $REMOVE = qr/(?:remove|delete)/;
my $PRONOUN = qr/(?:it|them|these|those|both|all\s+of\s+them)/;
my $PHRASE = qr/([^,;:.?!()]*?)(?=\s*(?:[,;:.?!()]|$|\s(?:or|and|because|so|since|when|but|which|that)\b))/;
my $RUNS = qr/\bpids?\s+\d+|\bstill\s+running\b|\bi\s+started\b[^.?!]{0,80}\b(?:servers?|processes|process|containers?)\b|\b(?:servers?|processes|process|containers?)\b[^.?!]{0,80}\bi\s+started\b/;

my $text = $ENV{CH_MESSAGE} // '';
$text =~ s{^[ \t]*(?:```|~~~).*?^[ \t]*(?:```|~~~)[^\n]*$}{}msg;   # fenced code blocks
$text =~ s/^(?:[ \t]*>|(?: {4}|\t)).*$//mg;            # block quotes and indented code
$text =~ s/`[^`\n]*`//g;                               # inline code
$text =~ s/["\x{201c}][^"\x{201d}\n]*["\x{201d}]//g;   # quoted text
$text = lc $text;
$text =~ s/[*_]//g;

# the phrase an object is named by, without a relative clause that follows it ("the two containers i created").
sub object_ends {
  my ($phrase, $last) = @_;
  $phrase =~ s/\s+(?:that\s+|which\s+)?(?:i|we)\s+\w+(?:\s+\w+)?$//;
  return $phrase =~ $last;
}
my $STOP_OBJECT = qr/\b(?:processes|process|servers?|containers?|pids?(?:\s+\d+)?)$/;
my $REMOVE_OBJECT = qr/\bcontainers?$|\b(?:leftover|docker)\b.*\b(?:volumes?|networks?)$/;

sub asks {
  my ($sentence, $runs) = @_;
  return 0 unless $sentence =~ $ASKED;
  my $after = substr($sentence, $+[0]);
  $after =~ s/^\s+//;
  for my $verb ([$STOP, $STOP_OBJECT], [$REMOVE, $REMOVE_OBJECT]) {
    my ($word, $object) = @$verb;
    next unless $after =~ /^$FILLER$word\s+(?:$PRONOUN\b|$PHRASE)/;
    my $rest = $after;
    $rest =~ s/^$FILLER$word\s+//;
    return 1 if $runs && $rest =~ /^$PRONOUN\s*(?:[,;:.?!()]|$)/;
    return 1 if $rest =~ /^$PHRASE/ && object_ends($1, $object);
  }
  return 0;
}

my $runs = $text =~ $RUNS ? 1 : 0;
my $found = 0;
for my $sentence (grep { /\S/ } map { split /(?<=[.?!])\s+/ } split /\n/, $text) {
  if (asks($sentence, $runs)) { $found = 1; last }
}
print "$VERDICT\n" if $found;
