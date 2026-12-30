# The one reader of what stands beside the words that approve a merge, in the message that approves. lib.sh asks it for a
# typed "merge" (owner_order_items) and merge-word's asks.pl for an answer to the agent's question, so both read the same.
#
# rest_of(SENTENCE) says what one sentence, other than the approving one, does:
#   ('read')              a further everyday order or thanks: the approval stands.
#   ('held', numbers...)  it names requests and is no order to merge them: those are taken out.
#   ('unread')            anything else: the message approves nothing.
# The grammar is closed: what is not listed here is unread, so no list of ways to hold a merge back has to be kept.
use strict;
use warnings;

my $REST_APOS = "(?:\x27|\xe2\x80\x99)";
my $REST_NOUN = qr/(?:(?:a|an|the|this|that|another|all|my|our)\s+)?(?:(?:new|old|next|other|remaining)\s+)*(?:threads?|sessions?|agents?|tests?|checks?|suites?|releases?|builds?|deploys?|tasks?|cards?|issues?|items?|reviews?|mutes?|branch(?:es)?|worktrees?|labels?|holds?|docs|changelog|readme)\b/i;
my $REST_PURPOSE = qr/(?:\s+on\s+[a-z]+(?:\s+\d+(?:\.\d+)*)?)?(?:\s+to\s+(?:fix|solve|check|do|handle)\s+(?:(?:the|these|those|this)\s+)?(?:problems?|issues?|bugs?|it|them|that|this)\b)?/i;
# The everyday orders. "close it" is none: it may turn the request itself down.
my $REST_ORDER = qr/(?:continue(?:\s+with\s+(?:the\s+)?(?:next|rest)(?:\s+one)?)?(?:\s+with\s+it)?|carry\s+on|(?:release|deploy|push|ship|report|tell\s+me)(?:\s+(?:it|them|this))?|run\s+\/[\w-]+|(?:run|open|start|create|make|launch|spawn|do|send|write|update|close|delete|remove|clean\s+up|check|finish|move|add)\s+(?:(?:it|them)\b(?<!close\sit)(?<!close\sthem)(?<!delete\sit)(?<!delete\sthem)(?<!remove\sit)(?<!remove\sthem)|$REST_NOUN$REST_PURPOSE)|fix\s+(?:(?:it|them)\b|$REST_NOUN$REST_PURPOSE))/i;
my $REST_SMALL = qr/(?:thanks|all\s+green|thank\s+you|great|good|perfect|nice|all\s+good|looks?\s+good|lgtm|approved?|sure|ok|okay|yes|please|pls|now|go(?:\s+ahead)?|do\s+it|merge\s+it|too|as\s+well)\b/i;
# Sentences about the merge itself that hold nothing back.
my $REST_CALM = qr/(?:there\s+(?:are|is)\s+no\s+(?:merge\s+)?conflicts?|(?:don$REST_APOS?t|do\s+not)\s+(?:touch|delete)\s+(?:the\s+)?other\s+branch(?:es)?|(?:the\s+)?typo\s+(?:doesn$REST_APOS?t|does\s+not)\s+matter)\b/i;
# Good news about the checks.
my $REST_NEWS = qr/(?:the\s+)?(?:tests?|checks?|ci|pipeline)\s+(?:(?:don$REST_APOS?t|do\s+not|doesn$REST_APOS?t)\s+fail\s+any\s*more|(?:are|is)\s+green|pass(?:es|ed)?)\b/i;
my $REST_PIECE = qr/(?:$REST_ORDER|$REST_SMALL|$REST_CALM|$REST_NEWS)/i;
# "After the merge, ...", "If the merge fails, ...": what to do next.
my $REST_DONE = qr/(?:done|finished|completed?|through|landed|merged|in)/i;
my $REST_WHEN = qr/(?:after|once|when)\s+(?:(?:the\s+)?merge(?:\s+(?:is|has\s+been|has)\s+$REST_DONE)?|that|(?:it|that)(?:\s+(?:is|has\s+been|has)|${REST_APOS}s)\s+$REST_DONE|you(?:\s+(?:have|are)|${REST_APOS}(?:ve|re))?\s+(?:$REST_DONE|merged)(?:\s+(?:it|that))?)/i;
my $REST_FAILS = qr/if\s+(?:the\s+merge|merging|it|that)\s+(?:fails|failed|breaks|errors(?:\s+out)?|goes\s+wrong)/i;
my $REST_LEAD = qr/(?:(?:and|then|also|afterwards|after\s+that|so)\b[\s,]*)*(?:(?:$REST_WHEN|$REST_FAILS)\s*,\s*)?/i;
my $REST_JOIN = qr/(?:\s*,\s*|\s+)(?:(?:and|then|also)\s+)*/i;

# A request number as written after marking ("#REQUESTNO-9", "#9", "!9", "PR9") or bare; no part of a version or a name.
my $REST_NUMBER = qr/(?:\#(?:REQUESTNO-|LINK\d+-)?|!|\b(?:pr|mr)\s*[#!]?|(?<![\w.\/#!-]))(\d+)(?!\w|\.\d|%)/i;

sub rest_of {
  my ($s) = @_;
  (my $t = $s) =~ s/^[\s,:-]+|[\s,:-]+$//g;
  return ('read') unless $t =~ /\w/;
  return ('read') if $t =~ /^$REST_LEAD(?:$REST_PIECE(?:$REST_JOIN$REST_PIECE)*)?$/i;
  my @named = $t =~ /$REST_NUMBER/g;
  # "only 9" takes out the others, which is not the same as taking out 9.
  return ('held', @named) if @named && $t !~ /\b(?:only|just|except|but)\b/i;
  return ('unread');
}

1;
