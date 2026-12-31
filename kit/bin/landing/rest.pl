# The one reader of what stands beside the words that approve a merge, in the message that approves. lib.sh asks it for a
# typed "merge" (owner_order_items) and merge-word's asks.pl for an answer to the agent's question, so both read the same.
#
# rest_of(SENTENCE) says what one sentence, other than the approving one, is:
#   ('read')            a short everyday order or thanks: the approval stands.
#   ('order', refs...)  an order to merge the requests it names: they have to be among those approved, and only they are.
#   ('unread')          anything else: the whole message approves nothing.
# The list is short and closed: no condition, no time, no number outside an order, and no way to take a request out.
use strict;
use warnings;

my $REST_NOUN = qr/(?:(?:a|an|the|this|that|another|all|my|our)\s+)?(?:(?:new|old|next)\s+)*(?:threads?|sessions?|agents?|tests?|checks?|suites?|releases?|builds?|deploys?|tasks?|cards?|issues?|items?|reviews?|mutes?|branch(?:es)?|worktrees?|labels?|docs|changelog|readme)\b/i;
my $REST_PURPOSE = qr/(?:\s+on\s+[a-z]+)?(?:\s+to\s+(?:fix|solve|check|do|handle)\s+(?:(?:the|these|those|this)\s+)?(?:problems?|issues?|bugs?|it|them|that|this)\b)?/i;
# The everyday orders. "close it" is none: it may turn the request itself down.
my $REST_ORDER = qr/(?:continue(?:\s+with\s+(?:the\s+)?(?:next|rest)(?:\s+one)?)?(?:\s+with\s+it)?|carry\s+on|run\s+\/[a-z][a-z-]*|(?:release|deploy|push|ship|report|tell\s+me)(?:\s+(?:it|them|this))?|(?:run|open|start|create|make|launch|spawn|do|send|write|update|check|finish|move|add|fix)\s+(?:(?:it|them)\b|$REST_NOUN$REST_PURPOSE)|(?:close|delete|remove|clean\s+up)\s+$REST_NOUN$REST_PURPOSE)/i;
my $REST_SMALL = qr/(?:thanks|thank\s+you|great|good|perfect|nice|looks?\s+good|lgtm|approved?|sure|ok|okay|yes|please|pls|now|go(?:\s+ahead)?|do\s+it|merge\s+it|too|as\s+well|all\s+green)\b/i;
my $REST_PIECE = qr/(?:$REST_ORDER|$REST_SMALL)/i;
my $REST_LEAD = qr/(?:(?:and|then|also|so)\b[\s,]*)*/i;
# "After the merge, <order>" is the one time that may be named, and only an everyday order follows it.
my $REST_AFTER = qr/after\s+the\s+merge\b\s*,?\s*/i;
my $REST_POLITE = qr/(?:thanks|thank\s+you|please|pls|now)\b/i;
my $REST_JOIN = qr/(?:\s*,\s*|\s+)(?:(?:and|then|also)\s+)*/i;

# A request as written after marking ("#REQUESTNO-9", "#9", "!9", "PR9") or bare.
my $REST_REF = qr/(?:\#|!|\b(?:pr|mr)\s*[#!]?)?\s*(?:(?:REQUESTNO|LINK\d+)-)?\d+(?![\w-]|\.\d|%)(?:\s+first\b)?/i;
my $REST_LIST = qr/^(?:(?:and|then|also|ok|okay|yes|please|pls|now)\b[\s,]*)*(?:merge\s+)?(?:only\s+)?$REST_REF(?:(?:\s*(?:,|&)\s*|\s+)(?:(?:and|then)\b[\s,]*)*$REST_REF)*(?:[\s,]+(?:now|please|pls)\b)*$/i;

sub rest_of {
  my ($s) = @_;
  (my $t = $s) =~ s/^[\s,:-]+|[\s,:-]+$//g;
  return ('read') unless $t =~ /\w/;
  return ('read') if $t =~ /^$REST_LEAD(?:$REST_PIECE(?:$REST_JOIN$REST_PIECE)*)?$/i;
  return ('read') if $t =~ /^$REST_LEAD$REST_AFTER$REST_ORDER(?:$REST_JOIN(?:$REST_ORDER|$REST_POLITE))*$/i;
  return ('order', $t =~ /((?:(?:REQUESTNO|LINK\d+)-)?\d+)/gi) if $t =~ $REST_LIST;
  return ('unread');
}

1;
