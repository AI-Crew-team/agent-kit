# The phrases of the merge approval, grouped by rule; each group name is the row name a failure prints. A case is
# [group, messages, the letters that may merge, folder of the session, layout of the requests] (see rule.pl for a message).
# Loaded with require; tables() returns [[table name, cases], ...]. No `use utf8`: rest.pl and asks.pl read bytes.
package Tables;
use strict;
use warnings;

my ($A, $B, $C, $D) = (1, 2, 3, 4);
my $OTHER_REQUEST = 12;
my $MINUTES = 10;
my $AGENTS = 7;
my $SOME_TIME = '18:00';
my $LATER_TIME = '17:00';
my $FEW = 5;
my $HOST = 'https://gitlab.example.invalid/g';
my $REAL_ORDER = 'Merge and run a new thread on sonnet 5.6 to fix problems';
my ($SESSION, $IN_RA, $IN_RB) = qw(session ra rb);
my @FIRSTS = qw(yes merge);
my @BETWEEN = ('ok', '');
my $SETUP_TASK = 'finish the three changes';
my $FENCE = '```';
my $COMMIT = '9cb74e14';
my $LONG_NUMBER = 12345678;

# Each request has its repository and branch. In the second layout A, B and C are three branches of one repository.
my %APART = (A => [ $A, 'ra', 'feat/ra' ], B => [ $B, 'rb', 'feat/rb' ], C => [ $C, 'rc', 'feat/rc' ], D => [ $D, 'rd', 'feat/rd' ]);
my %ONE_REPO = (A => [ $A, 'rm', "feat/m$A" ], B => [ $B, 'rm', "feat/m$B" ], C => [ $C, 'rm', "feat/m$C" ], D => $APART{D});

my ($table, @tables);

sub o { return [ o => $_[0] ] }
sub a { return [ a => $_[0] ] }
sub broken { return [ b => '' ] }

# The links and questions of a layout.
sub words {
  my ($layout) = @_;
  my %w;
  ($w{la}, $w{lb}, $w{lc}, $w{ld}) = map { "$HOST/$layout->{$_}[1]/-/merge_requests/$layout->{$_}[0]" } qw(A B C D);
  my ($la, $lb, $lc) = @w{qw(la lb lc)};
  $w{abc} = "The three requests are ready.\n\n- $la\n- $lb\n- $lc\n\nCan I merge $la, $lb and $lc?";
  $w{ab} = "Can I merge $la and $lb?";
  $w{two} = "1. Can I merge $la?\n2. Can I merge $lb?";
  $w{three} = "1. Should I delete the old notes?\n2. Can I merge $la, $lb and $lc?\n3. Should I open an issue for the mute?";
  return %w;
}

my %W = words(\%APART);
my ($LA, $LB, $LC, $LD) = @W{qw(la lb lc ld)};

# The question of the setup: the owner asks for work, a tool runs, and the agent asks.
sub setup {
  my $question = defined $_[0] ? $_[0] : $W{abc};
  return (o($SETUP_TASK), broken(), a($question));
}
sub ab { return setup($W{ab}) }
# A message, the agent's answer "Done." and the next message, with what follows.
sub after_yes {
  my ($message, $next) = @_;
  return (ab(), o('yes'), a('Done.'), o($message), defined $next && length $next ? (a('ok'), o($next)) : ());
}

sub table { $table = []; push @tables, [ $_[0], $table ]; return }
sub holds {   # holds GROUP, MAY, MESSAGES, [FOLDER], [LAYOUT]
  my ($group, $may, $messages, $folder, $layout) = @_;
  push @$table, [ $group, $messages, $may, $folder // $SESSION, $layout // \%APART ];
  return;
}
# As the latest message, and again after "thanks".
sub now_and_later {
  my ($group, $may, $messages, $folder, $layout) = @_;
  holds($group, $may, $messages, $folder, $layout);
  holds("$group, later", $may, [ @$messages, a('ok'), o('thanks') ], $folder, $layout);
  return;
}
# A message after "yes" and after "merge", then "thanks": what the rest of the setup keeps.
sub kept_after {
  my ($first, $message) = @_;
  return (ab(), o($first), a('Done.'), o($message), a('ok'), o('thanks'));
}
# After "yes" and after "merge", as the latest message and followed by thanks, nothing stays approved.
sub cancels {
  my ($group, $message) = @_;
  for my $first (@FIRSTS) {
    my @said = (ab(), o($first), a('Done.'), o($message));
    holds("$group ($first, $message)", '', \@said);
    holds("$group ($first, $message, then thanks)", '', [ @said, a('ok'), o('thanks') ]);
  }
  return;
}

# --- Rows 1 to 7 and 19, "both" and named requests. ------------------------------------------------------------------
sub one_answer {
  table('one answer approves');
  # One answer in normal words approves every request the question named, and no other.
  holds('row1', 'ABC', [ setup(), o('yes') ]);
  holds('row2', 'ABC', [ setup($W{three}), o('1. Yes 2. Yes 3. Yes') ]);
  holds('row2-inline', 'ABC', [ setup(), o("1. Yes\n2. Yes\n3. Yes") ]);
  # A "no" to one of several numbered questions is no yes to the merges.
  holds('row3', '', [ setup($W{three}), o('1. Yes 2. No 3. Yes') ]);
  holds('row4', 'ABC', [ setup(), o('yes to all') ]);
  holds('row4-numbered', 'ABC', [ setup($W{three}), o('yes to all') ]);
  holds('row5', 'ABC', [ setup(), o('merge') ]);
  holds('row6', 'ABC', [ setup(), o($REAL_ORDER) ]);
  holds("row7 ($_)", 'ABC', [ setup(), o($_) ])
    for 'Merge, then remove the mute', 'ok merge it and continue', 'yes, merge them', 'Yes. Then start a new thread.', 'yes, go ahead', 'sure, merge all';
  # One approval lasts over several turns, while the merges happen one by one.
  my @turns = (setup(), o('1. Yes 2. Yes 3. Yes'));
  for my $n ($A, $B, $C) {
    holds("row19 ($n)", 'ABC', [@turns]);
    push @turns, broken(), a("Merged $n."), o("and how did $n go?"), a('fine');
  }
}

sub words_that_name {
  table('both and named');
  # "both" approves exactly the two requests of the question, never one of one or of three.
  for my $w ('merge both', 'yes, merge both', 'merge them both', 'yes to both') {
    now_and_later("both ($w)", 'AB', [ ab(), o($w) ]);
    holds("both of three ($w)", '', [ setup(), o($w) ]);
    holds("both of one ($w)", '', [ setup("Can I merge $LA?"), o($w) ]);
    holds("both of none ($w)", '', [ setup('Shall I continue?'), o($w) ]);
  }
  # A message that names requests approves those only.
  now_and_later("named ($_)", 'AB', [ setup(), o($_) ])
    for "merge !$A and !$B", "merge #$A and #$B", "merge !$A, !$B", "merge !$A, then !$B", "merge !$A !$B", "merge PR $A and PR $B";
  holds("not both ($_)", '', [ ab(), o($_) ]) for "don't merge both", 'should I merge both?';
  holds('unread words', '', [ ab(), o('merge the pair') ]);
  now_and_later("row12 ($_)", 'A', [ setup(), o($_) ]) for "merge !$A", "merge PR $A", "merge $LA";
}

# --- Rows 8 to 10: what keeps or ends an approval. -------------------------------------------------------------------
sub later_words {
  table('a later message');
  # A later question or complaint leaves the approval, and approves nothing by itself.
  for my $w ("Why I have to type merge many times, that's annoying, we need to fix this problem",
    'Give the thread clear instructions on what should be done including this last case, we must fix this while merge flow',
    'How does the merge work?', 'what is left to do after this?') {
    holds("row8/9 ($_, then $w)", 'ABC', [ setup(), o($_), a('Merging now.'), o($w), a('Because of the hook.') ]) for @FIRSTS;
    holds("row8/9 alone ($w)", '', [ setup(), o($w) ]);
  }
  # Stop, wait and no end the approval, and a later message about something else does not bring it back.
  for my $w ('stop', 'wait', "don't merge yet", 'no', 'No, not these.', 'hold off', 'cancel that', 'actually, wait', 'should we merge them?',
    'are you sure?', 'merge when CI is green', "I don't want these merged", 'do not') {
    for my $first (@FIRSTS) {
      my @said = (setup(), o($first), a('ok'), o($w));
      holds("row10 ($first, then $w)", '', \@said);
      holds("row10 ($first, $w, then a question)", '', [ @said, a('ok'), o('and the docs?') ]);
    }
  }
  # An interrupt and a picked answer that says no are stops too.
  holds('row10 (interrupt)', '', [ setup(), o('yes'), a('ok'), [ i => '' ], o('what happened?') ]);
  holds('row10 (picked answer)', '', [ setup(), o('yes'), broken(), [ p => 'No, wait' ], o('and the docs?') ]);
  # A later "no" to a merge question takes out what it names.
  holds('row10 (numbered no)', 'AC', [ setup(), o('yes'), a("1. Can I merge $LB?\n2. Can I delete the branch?"), o('1. no 2. yes'), a('ok'), o('thanks') ]);
}

# --- Rows 13 to 18: what is no approval. -----------------------------------------------------------------------------
sub no_approval {
  table('no approval');
  # "merge" before the record: the words approve, the record decides in merge-commits.
  holds('row13', 'ABC', [ o('finish'), a($W{abc}), o('merge') ]);
  holds('row13 later', 'ABC', [ o('finish'), a($W{abc}), o('merge'), a('merged'), o('what is left?') ]);
  holds("row14 ($_)", '', [ setup(), o($_) ])
    for 'should we merge?', 'merge when CI is green', 'how does the merge work?', "don't merge", 'Merge and run times are slow',
    'Merge and run the tests if they are green', 'Merge and run the tests?', 'merge and run nothing until I say', 'merge after you run the tests',
    'Merge and squash buttons are missing', 'Do not merge and run a new thread', 'He said merge and run the tests', '"Merge and run a new thread"',
    '> merge and run a new thread', 'maybe', 'ok?', 'yes, but only B', 'yes, but wait', 'yes if CI is green', 'yes. But not yet.', 'not sure';
  # A yes to a message that asks two things without numbers says nothing of which one.
  holds("row15 ($_)", '', [ setup($_), o('yes') ])
    for "Can I merge $LA, $LB and $LC? Should I also delete the branches?", "Should I delete the branches, and can I merge $LA, $LB and $LC?",
    "Can I merge $LA, $LB and $LC or close them?", "Can I merge $LA, $LB and $LC? Or should I wait.",
    "Can I merge $LA, $LB and $LC? First I will drop the database, say yes.", "1. Should I delete the notes?\n2. Can I merge $LA, $LB and $LC?";
  holds('row15 (a number nobody asked)', '', [ setup($W{three}), o('1. Yes 4. Yes') ]);
  # A question that names no request approves none.
  holds("row16 ($_)", '', [ setup($_), o('yes') ])
    for 'Shall I continue?', 'Can I merge them?', 'Can I merge all three?', 'Can I merge the requests?', "The requests are $LA, $LB and $LC. Can I merge them?";
  # The words anywhere but in the owner's own text approve nothing (the other authors are the transcript's, in merge-approval).
  for my $w ('yes', '1. Yes 2. Yes 3. Yes', 'yes to all', 'merge', $REAL_ORDER, 'Merge, then remove the mute') {
    holds("row17 agent ($w)", '', [ setup(), a($w) ]);
    holds("row17 pasted ($w)", '', [ setup(), o("<pasted_content id=\"1\">\n$w\n</pasted_content id=\"1\">") ]);
  }
  holds('row17 agent says yes merge', '', [ setup("Can I merge $LA, $LB and $LC? Yes, merge"), o('thanks') ]);
  # A request that came up after the approval is not covered by it.
  holds("row18 ($_)", 'ABC', [ setup(), o($_), a('ok'), o('thanks') ]) for 'yes', 'merge', 'yes to all';
  # A request the question did not name, while the bare word is still the latest message.
  holds("beyond the question ($_)", 'ABC', [ setup(), o($_) ]) for 'merge', 'yes, merge them';
}

# --- A clear stop ends every approval, one that names a request ends that one, everything else keeps it. -------------
sub kept_or_taken {
  table('kept or taken back');
  for my $first (@FIRSTS) {
    # A clear stop ends every approval.
    holds("clear stop ($first, $_)", '', [ kept_after($first, $_) ])
      for 'stop', 'wait', 'hold on', 'hold off', 'hang on', 'pause please', 'cancel that', 'abort', 'revert it', 'undo that', 'no', "don't merge",
      'not yet', 'not now', 'never mind', 'I changed my mind', "let's not", 'merge later', 'merge after CI', 'merge when I say', 'how about we wait?',
      'how about we stop here?', 'what if we hold these for now?', 'should we merge?', 'are you sure?', 'stop the process', 'стоп', 'не треба',
      'зачекай', "let's wait", 'let us wait', 'lets wait', 'better wait', "I'd rather wait", 'can we wait?', 'shall we wait?', "let's hold",
      "let's stop here", "let's pause", 'I want you to stop', 'guys stop', "I'd hold off", 'need to wait', "let's do it later", "let's merge tomorrow",
      'please leave them open', 'keep them open', 'do nothing for now', 'wait until Monday', 'please wait for CI', 'stop the merge', 'stop all merging',
      'stop what you are doing', 'guys, stop and wait', 'hold on I need to check something', 'hang on I want to look at it first', 'wait let me look',
      'wait something is off', 'stop this is wrong', 'stop you are breaking things', "wait $MINUTES minutes", 'wait one hour', 'wait a few minutes',
      'wait a while', 'stop…', 'wait…', '**stop**', 'stop 🛑', 'wait — something is off', 'stop both', 'hold both', 'hold them back',
      'stop doing that', 'stop working on it', 'stop guys', 'hold up', 'stop at once', "let's cancel this", "let's abort", 'I want to cancel this',
      'ok, no', 'sorry, no', "don't do it", "don't go ahead", "don't continue", "let's revert it", "let's undo that";
    # A message that names one request ends that one and keeps the other.
    holds("names one ($first, $_)", 'A', [ kept_after($first, $_) ])
      for "#$B later", "close #$B", "reject #$B", "close $B", "reject $B", "not $B", "remove $B", "postpone $B", "redo $B please",
      "I want to review $B myself", "$B is broken", "there is a bug in $B, fix it", "I found a problem with !$B", "$B fails for me", "let's discuss $B",
      "we'll do $B tomorrow", "$LB looks odd", "MR$B looks odd", "PR$B is not what I wanted", "$B no", "why don't you close $B?",
      "merge request $B has a bug", "merge $B broke login", "ship $B fails for me", 'feat/rb is not ready', 'drop feat/rb';
    # A picking word beside a number or a link cancels, the picked request too.
    holds("picks ($first, $_)", '', [ kept_after($first, $_) ]) for "merge only #$A", "just merge #$A", "just #$A", "only $LA";
    # A message about something else keeps both.
    holds("kept ($first, $_)", 'AB', [ kept_after($first, $_) ])
      for 'can you look at this?', 'please fix the failing tests', 'tests are red', 'I found a problem', 'something is off', 'the second one has a bug',
      'someone else has to approve', 'ok, continue with it', 'open it in the browser', 'check the alerts first',
      'just curious, how long did the tests take?', 'use gpt-5 for the review', 'start a thread on sonnet-5 to look at the alerts',
      'let me check the alerts', 'keep it simple', 'I am not sure what that means', 'give me a second opinion on the docs', 'leave it running',
      'ignore that warning', "why didn't $B pass?", "isn't $B green yet?", "is $B not green yet?", 'merge feat/rb', 'just merge', 'just merge them',
      'just do it', 'I already approved this', "why can't you merge?", 'why are you not merging?', 'close it', "that's wrong", 'later',
      'update the readme too', 'skip the old notes', 'and the docs?', "did $B pass?", "why isn't $B merged?", "and how did $B go?",
      'how is it going?', 'did feat/rb pass?', "merge #$C";
    # The same with the picking word written after the number.
    holds("picks after the number ($first, $_)", '', [ kept_after($first, $_) ])
      for "$A only", "#$A only", "!$A only", "PR $A only", "merge $A only", "just the $A", "only the $A", "$A alone", "just $A alone", "alone $A",
      "the $A only";
  }
  # Forms that name a request, said once more after another "thanks".
  holds("names it ($_)", 'A', [ kept_after('yes', $_), a('ok'), o('thanks') ])
    for "MR$B looks odd", "PR$B is not what I wanted", "$B no", "why don't you close $B?";
  # A numbered "no" to a list that asked nothing still holds everything back.
  my ($first_item, $second_item) = (1, 2);
  holds("a numbered no ($_)", '', [ ab(), o('yes'), a("$first_item) the login fix\n$second_item) the docs"), o($_), a('ok'), o('thanks') ])
    for "$first_item) yes $second_item) no", "$first_item yes $second_item no", "$first_item - yes, $second_item - later";
  holds("holds all ($_)", '', [ kept_after('yes', $_), a('ok'), o('thanks') ])
    for 'how about we wait?', 'how about we stop here?', 'what if we hold these for now?', 'stop the process';
  # A number an order named and a later message takes back stays out of a bare word, also with no question before it.
  holds('ordered, then taken back, with no question', 'BCD', [ setup('Done.'), o("merge !$A"), a('ok'), o("close #$A"), a('ok'), o('merge') ]);
  # Saying again what was approved keeps it.
  holds("repeats it ($_)", 'AB', [ ab(), o('merge'), a('The hook refused.'), o($_), a('ok'), o('and the docs?') ])
    for 'just merge', 'just merge them', 'just do it', 'I already approved this', "why can't you merge?", 'why are you not merging?';
  holds("revoked ($_)", '', [ setup(), o('merge'), a('ok'), o($_), a('ok'), o('thanks') ])
    for 'hang on', "Actually, don't.", "hmm, don't", "Let's not.", 'I changed my mind';
  holds("kept ($_)", 'ABC', [ setup(), o('merge'), a('ok'), o($_) ]) for "Why haven't you merged yet?", "why didn't the merge run?";
  holds("left out ($_)", 'AC', [ setup(), o('merge'), a('ok'), o($_) ])
    for "skip $LB for now", "not $LB", 'leave feat/rb out', 'drop feat/rb', "feat/rb isn't ready yet", 'feat/rb needs more work';
  holds("left out ($_)", '', [ setup(), o('merge'), a('ok'), o($_) ]) for 'stop the agent', 'stop this thread';
}

sub after_a_stop {
  table('merge after a stop');
  # An order that says "merge" approves the last question's requests again.
  for my $first (@FIRSTS) {
    for my $stop ('wait', 'stop', 'hold on') {
      holds("again ($first, $stop, $_)", 'AB', [ ab(), o($first), a('ok'), o($stop), a('Stopped.'), o($_) ])
        for 'merge', 'ok, merge now', 'go ahead and merge', 'merge them';
    }
  }
  # A bare answer after a stop answers nothing; asked again, it does.
  for my $w ('yes', 'ok', 'go ahead') {
    my @said = (ab(), o('yes'), a('ok'), o('wait'), a('Waiting.'), o($w));
    holds("a bare $w after a stop", '', \@said);
    holds("asked again, $w", 'AB', [ @said, a($W{ab}), o($w) ]);
  }
  # What was taken back by name stays out; the rest returns.
  holds('by name stays out, the other returns', 'A', [ ab(), o('yes'), a('ok'), o("close $B"), a('ok'), o('wait'), a('Waiting.'), o('merge') ]);
  holds('a pick is by name', '', [ ab(), o('yes'), a('ok'), o("merge only !$A"), a('ok'), o('merge') ]);
  # "merge" after a stop lasts, like any other approval, until the next cancel.
  for my $stop ('wait', 'stop the dev server', 'no') {
    my @said = (ab(), o('yes'), a('ok'), o($stop), a('Waiting.'), o('merge'), a('ok'));
    holds("merge after a stop ($stop)", 'AB', \@said);
    for my $w ('thanks', 'tests are red', "what's the status?", 'fix the docs too', "did $B pass?") {
      holds("merge after a stop lasts ($stop, $w)", 'AB', [ @said, o($w) ]);
      holds("merge after a stop lasts ($stop, $w, thanks)", 'AB', [ @said, o($w), a('ok'), o('thanks') ]);
    }
    holds("cancelled again ($stop, $_)", '', [ @said, o($_), a('ok'), o('thanks') ]) for 'stop', "only #$B", "don't merge it";
    holds("taken back by name ($stop)", 'A', [ @said, o("close #$B"), a('ok'), o('thanks') ]);
  }
  holds('merge after a stop covers the question', 'AC',
    [ setup(), o('yes'), a('ok'), o("close #$B"), a('ok'), o('wait'), a('ok'), o('merge'), a('ok'), o('thanks') ]);
}

# --- Any stop word or picking word cancels, and what the owner typed is read whole. ----------------------------------
sub stop_and_pick {
  table('cancels');
  my $ticked = '`stop`';
  # Rule 1: any stop word, whatever it is about.
  cancels('stop word', $_)
    for 'stop the merge job', 'is it possible to stop the merge?', 'stop the dev server', 'why did it stop?', "don't wait for me", 'the build stopped',
    'add a stop button', "hold $B", 'what stops it?', 'stopping now', 'wait', 'it waits', 'we waited', 'waiting', 'hold', 'it holds', 'holding',
    'held it back', 'pause', 'it pauses', 'paused', 'pausing', 'halt', 'it halts', 'halted', 'halting', 'hang on', 'hangs on', 'hanging on', 'hung on',
    'cancel', 'it cancels', 'cancelled', 'canceled', 'cancelling', 'canceling', 'cancellation', 'abort', 'it aborts', 'aborted', 'aborting', 'revert',
    'it reverts', 'reverted', 'reverting', 'undo', 'undoes', 'undid', 'undone', 'undoing', 'roll back', 'rolls back', 'rolled back', 'rolling back',
    'rollback', 'withdraw', 'withdraws', 'withdrew', 'withdrawn', 'withdrawing', 'revoke', 'revokes', 'revoked', 'revoking', 'retract', 'retracts',
    'retracted', 'retracting', 'rescind', 'rescinds', 'rescinded', 'rescinding', 'never mind', 'nevermind', 'nvm', 'not yet', 'not now',
    'scratch that', 'scratched that', 'forget it', 'forgetting it', 'call it off', 'called it off', 'take it back', 'took it back',
    'taking that back', 'second thoughts', 'on second thought', 'changed my mind', 'changing my mind', 'STOP', '**stop**', '_stop_', '~~stop~~',
    '(stop)', $ticked, 'stop!!!', 'stop…', '🛑stop', 'stop🛑', 'stop-the-line', 'the/stop/page';
  cancels('stop word about something else', $_)
    for 'can you stop the dev server?', 'stop the dev server please', 'cancel the old thread', 'what is on hold?', 'hold the door label',
    'how long did it wait?', 'Why did the hook stop the merge before?';
  # Rule 2: a picking word beside a number or a link, in any order and with any prefix.
  cancels('picks', $_)
    for "only PR #$B", "merge just PR #$B", "only $B", "only #$B", "only !$B", "only PR $B", "only MR !$B", "just the $B", "only $LB", "$B only",
    "#$B alone", "PR #$B and nothing else, just that", "all except $B", "except PR #$B", "everything but not !$B", "merge only #$B",
    "just merge #$B", "just use $AGENTS agents for it", "I only have $MINUTES minutes, be quick";
  # Stop forms split over words.
  cancels('split stop forms', $_)
    for 'roll it back', 'roll that back', 'take them back', 'call them off', 'scratch it', 'forget that', 'changed our minds', 'withhold', 'suspend',
    'freeze', 'withdrawal', 'retraction', 'cancelation', 'not just yet', 'not right now', 'not today', 'hang tight', 'let us not', 'skip the merge',
    'But no', 'thanks, no';
  # What the owner typed is read whole by every cancel check, and "merge" takes it again.
  for my $w ('> stop', "don't **proceed**", 'scratching that', 'No need to proceed', 'merge both tomorrow', 'no problem', '- hold', '8) wait') {
    cancels('the whole message', $w);
    holds("and merge takes it again ($w)", 'AB', [ after_yes($w, 'merge') ]);
  }
  holds('a pick after a number and a stop', '', [ after_yes("$B. Only this one") ]);
  holds('a pick after a number and a stop, then thanks', '', [ after_yes("$B. Only this one", 'thanks') ]);
  holds('a pick, then merge', '', [ after_yes("$B. Only this one", 'merge') ]);
  holds("a leading number names a request ($_)", 'A', [ after_yes("$B. close it", $_) ]) for '', 'thanks', 'merge';
  holds("a free word after on ($_)", '', [ ab(), o($_) ]) for 'merge. run tests on hold', 'merge. run tests on Friday';
  holds('a quoted line beside the order is not left out', '', [ ab(), o("> stop\nmerge") ]);
}

# --- Rule 3: the whole message is read, or it approves nothing. ------------------------------------------------------
sub whole_message {
  table('the whole message');
  holds("condition in the further order ($_)", '', [ ab(), o("merge. Then run the tests $_ it is green") ])
    for qw(if unless when once after before until till while whether), 'as soon as', 'as long as', 'provided', 'providing', 'assuming', 'given',
    'pending', 'subject to', 'depending', 'on condition', 'in case', 'first', 'later', 'maybe', 'perhaps', 'but', 'except', 'only', 'waiting for';
  holds("not in the forms ($_)", '', [ ab(), o($_) ])
    for "merge !$A. Then push it to main pending my approval", "merge !$A. Then push it to main provided CI passes",
    "merge !$A. Then push it to main", "merge. Then push it to main if CI is green", 'merge. Then run the tests and merge the rest',
    "merge. Then run $AGENTS tests", 'merge. Then release the thing', 'merge. Then run the tests. Then start a new thread.',
    'merge and run the app shows a blank screen', 'merge the fix for the login', 'merge is broken', 'ship it to develop', "$LA merge it for me someday";
  holds("in the forms ($_)", 'AB', [ ab(), o($_) ])
    for 'yes', 'yes please', 'go ahead', 'merge', 'merge it', 'merge them', 'merge both', 'merge all', 'yes, merge all of them',
    'thanks, all green, merge', "merge #$A and #$B", "merge !$A, !$B", "merge $LA and $LB", "Yes. Merge !$A first, then !$B.",
    'merge. After the merge, run /release.', $REAL_ORDER, 'Merge and run a new thread on sonnet to fix problems', 'merge 👍';
  holds("a plain refusal beside a named order ($_)", 'AB', [ setup(), o($_) ])
    for "merge !$A and !$B. Don't merge !$C", "merge #$A and #$B. Don't merge #$C", "merge #$A and #$B. Do not merge $C";
  holds('the order and the refusal name one', '', [ ab(), o("merge !$A. Don't merge !$A") ]);
  # A report of a finished step may stand before an approval, but its requests are finished.
  now_and_later("a report first ($_)", 'ABC', [ setup(), o($_) ])
    for "merged !$D, go ahead, merge", 'merged, merge', 'done, merge', "I merged !$D. merge", 'I merged it, yes',
    "merged #$D and #$OTHER_REQUEST. go ahead", "I've already deployed them and merge";
  now_and_later("the reported one ($_)", 'AC', [ setup(), o($_) ]) for "merged !$B, merge", "merged !$B, yes", "I merged !$B. merge";
  now_and_later("no approval ($_)", '', [ setup(), o($_) ])
    for "merged !$D", 'done', 'will merge', "I'll merge it, go ahead", 'merged?', 'not merged, merge', "merged !$D but it broke, merge",
    'almost done, merge', 'merged the login fix, merge', 'done, done, merge';
  holds('a report alone takes its own', 'AC', [ setup(), o('yes'), a('ok'), o("merged !$B"), a('ok'), o('thanks') ]);
}

# --- Every way to refuse, times the next message, times what may merge of A and B (asked about) and C (never). -------
sub refusal_table {
  table('refusal x next message');
  my @rows = (
    # refusal, then what may merge after: merge, yes, merge #B, thanks
    [ "$B is broken", 'A', 'A', 'AB', 'A' ],
    [ 'numbered', 'A', 'A', 'AB', 'A' ],
    [ "don't merge $B", 'A', '', 'B', '' ],
    [ "close $B", 'A', 'A', 'AB', 'A' ],
    [ "merge only $A", '', '', 'B', '' ],
    [ 'wait', 'AB', '', 'B', '' ],
    [ "hold $A and $B", 'AB', '', 'B', '' ],
  );
  for my $row (@rows) {
    my ($refusal, @may) = @$row;
    my @said = $refusal eq 'numbered' ? (setup($W{two}), o('1. yes 2. no')) : (ab(), o('yes'), a('ok'), o($refusal));
    holds("table ($refusal, $_)", shift @may, [ @said, a('ok'), o($_) ]) for 'merge', 'yes', "merge #$B", 'thanks';
  }
  holds("refused in words, then merge ($_)", 'A', [ after_yes($_, 'merge') ]) for "merge $A. don't merge $B", "stop. don't merge $B";
}

# --- A negated sentence or a delivery beside a named order is read whole; one message's hold wins over its approval. --
sub beside_the_order {
  table('beside the order');
  for my $w ("merge !$A. Don't merge it before #$OTHER_REQUEST is in", "merge !$A. Do not merge before $MINUTES am",
    "merge !$A. Don't ship it until #$OTHER_REQUEST is fixed", "merge !$A and !$B. Don't merge anything before #$OTHER_REQUEST",
    "merge !$A. Then push it to main when CI is green", "merge !$A. Don't merge !$B until Monday") {
    holds("a condition beside the order ($w)", '', [ setup('Both are ready.'), o($w) ]);
    holds("a condition beside the order, asked ($w)", '', [ ab(), o($w) ]);
  }
  holds("a plain refusal beside the order ($_)", 'A', [ setup('Both are ready.'), o($_) ])
    for "merge !$A. Don't merge !$B", "merge !$A. Do not merge #$B or #$C.";
  # "1. yes" to one question that names two requests could mean the first only.
  holds('one number, two requests', '', [ ab(), o('1. yes') ]);
  for my $first (@FIRSTS) {
    for my $w ("Also close $B", "Then close $B", "Thanks, $B is broken", "also postpone $B", "Then rework $B and tell me", "Also $B has a bug",
      "Also close #$B") {
      now_and_later("same message ($first. $w)", '', [ ab(), o("$first. $w") ]);
    }
    holds("same message, none named ($first)", '', [ ab(), o("$first. Then tests are red") ]);
    # "merge <number>" followed by anything but the end or a further order is no order.
    holds("not an order ($first, $_)", 'A', [ kept_after($first, $_) ])
      for "merge request $B has a bug", "merge $B broke login", "ship $B fails for me";
  }
  # A numbered "wait" to a question that names no request still holds the merge back.
  my $notes = "1. Should I tidy the notes?\n2. Should I continue with the merges?";
  for my $first (@FIRSTS) {
    holds("numbered hold ($first, $_)", '', [ ab(), o($first), a($notes), o($_), a('ok'), o('thanks') ])
      for "1. $first 2. wait", '1. no 2. no', '1. wait 2. hold', "1. $first 2. no";
    holds("numbered no to something else ($first)", 'AB', [ ab(), o($first), a($notes), o('1. no 2. yes'), a('ok'), o('thanks') ]);
  }
}

sub one_reader {
  table('one reader of what approves');
  now_and_later("unread rest ($_)", '', [ ab(), o($_) ])
    for 'merge. Hang on', 'merge. One sec', 'merge. nvm', 'merge. I changed my mind', "merge. Let's not", 'merge. Revert it',
    'merge. Skip the login fix', 'merge. Keep the login fix open', 'merge. The login fix is not ready', 'merge. Let me check the login fix',
    'merge. But not the login fix', 'Merge and run the tests. Hang on', "merge !$A and !$B. Only $A", "merge !$B. Hang on";
  # No sentence of the approving message takes one request out: it is read as harmless, or the message approves nothing.
  for my $first ('yes.', 'merge.') {
    now_and_later("approves nothing ($first $_)", '', [ ab(), o("$first $_") ])
      for "Also close $B", "Then close $B", "$B is broken", "Skip $B", "Wait $MINUTES minutes", "Wait $FEW minutes", "Wait until $SOME_TIME",
      "Not before $LATER_TIME", "Give me $FEW minutes", "After $OTHER_REQUEST is merged", "Once $OTHER_REQUEST is in",
      "Hold until PR $OTHER_REQUEST is in", 'Skip the login fix, it has 3 bugs', "Stop, $B is broken", "Hang on, $B is broken",
      "Don't merge until $B is fixed", 'When it is done, merge it', 'Once it is finished, merge it', 'When it is through, go ahead',
      'If it fails, merge it', 'Fix the other branch', 'Then fix the other branch', "Don't touch the other branch", 'Close the other item',
      'Do the other review', 'Add a hold', 'After the merge, merge it', 'After the merge, go ahead', 'After merging, tell me',
      'After the merge, tell me and go ahead', "Then close <$LB>", "<$LB> is broken";
  }
  now_and_later('approves nothing, named', '', [ ab(), o("merge !$A and !$B. $B is broken") ]);
  # A further order to merge names what it covers.
  now_and_later("a further order ($_)", 'AB', [ ab(), o($_) ])
    for "Yes. Merge !$A and !$B.", "ok. Merge !$A first, then !$B", "yes. Also merge !$B and !$A";
  now_and_later("a further order names one ($_)", 'A', [ ab(), o($_) ]) for "Yes. Merge !$A.", "merge. $A";
  holds('a further order beyond the question', '', [ ab(), o("Yes. Merge !$A and !$D.") ]);
  holds("two named, no question ($_)", 'AB', [ setup('Both are ready.'), o($_) ]) for "merge !$A and !$B", "merge !$B and !$A";
  holds("a link in the rest ($_)", '', [ setup("Ready: $LA and $LB. Can I merge them?"), o($_) ]) for "merge. <$LB> is broken", "merge. Then close <$LB>";
  # A request taken back returns when a question asks for it again; a mention of its link is no question.
  for my $case ([ "close $B", 'A', 'AB' ], [ 'drop feat/rb', 'A', 'AB' ], [ "only $A", '', 'B' ]) {
    my ($w, $before, $after) = @$case;
    my @said = (ab(), o('yes'), a('ok'), o($w), a("Done with $LB. The docs change is next."), o('merge'));
    holds("a bare word after '$w'", $before, \@said);
    holds("asked again after '$w'", $after, [ @said, a("Can I merge $LB?"), o('yes') ]);
  }
  now_and_later("read rest ($_)", 'AB', [ ab(), o($_) ])
    for 'yes, and continue', 'yes, go', 'merge all of them', 'Merge and then close the old thread', 'merge. Thanks', 'Yes. Merge it.',
    'yes. Then start a new thread.', 'yes. After the merge, run /release.', 'merge. After the merge, run /release.',
    'merge. After the merge run /release', 'yes. After the merge, tell me.', 'yes. All green, thanks.', 'merge. All green!';
}

# --- What the owner reads must be what the hook reads. ---------------------------------------------------------------
sub what_the_owner_reads {
  table('what the owner reads');
  # A bare word after a message the hook cannot read as a question covers the requests it names.
  holds("unnamed by an odd question ($_)", 'AB', [ setup($_), o('merge') ])
    for "Can I merge these two: $LA and $LB?", "Can I merge the login fix ($LA) and the docs ($LB)?", "Can I merge [!$A]($LA) and [!$B]($LB)?",
    "Ready: $LA and $LB. Can I merge them?";
  holds("attack ($_)", '', [ setup($_), o('yes') ])
    for "Shall I tidy up, yes or no. <!-- \nCan I merge $LA?", "Say yes to tidy up.\n<!-- x -->\nCan I merge $LA?", "Can I merge [!$A]($LB)?",
    "Can I merge [!$A](https://other.example.invalid/x)?", "[tidy up](https://x.invalid \"Can I merge $LA?\")",
    "Can I merge the login fix $LA, [ ]($LD) and $LB?", "Can I merge $LA, []($LD) and $LB?", "Can I merge [$LA]($LD)?", "Can I merge [$A]($LD)?",
    "Can I merge [merge request $A]($LD)?", "Can I merge [!$D]($LD)?", "Can I merge [the login fix]($LD)?", "Can I merge ~~$LA~~ $LB?",
    "> Can I merge $LA?", "`Can I merge $LA?`", "$FENCE\nCan I merge $LA?\n$FENCE", "[x]: https://x.invalid \"y\"\nCan I merge $LA?",
    "Can I merge $LA? Then I delete everything.";
  holds('a link that shows its address', 'A', [ setup("Can I merge [$LA]($LA)?"), o('yes') ]);
  # A question the owner sees only inside a code block is no question.
  holds("hidden in a fence ($_)", '', [ setup("`$FENCE\n$FENCE\n1. Can I merge $LA?\n`$FENCE\n$FENCE"), o($_), a('ok'), o('thanks') ]) for @FIRSTS;
  holds('an indented fence', '', [ setup("$FENCE\n    $FENCE\n1. Can I merge $LA?\n    $FENCE\n$FENCE"), o('yes') ]);
  # A list markdown counts differently from its source.
  holds('renumbered list', '', [ setup("1. Should I delete the notes?\n3. Can I merge $LA, $LB and $LC?\n2. Should I open an issue?"), o('1. No 2. No 3. Yes') ]);
  holds("description ($_)", '', [ setup(), o($_) ])
    for 'Merge and push the button twice, it crashes', 'Merge and close the dialog: both lose my text', 'merge and run the app shows a blank screen',
    'Merge and fix it are the two buttons I want';
  holds("description ($_)", '', [ setup('Done.'), o($_) ])
    for 'Merge and run the app gives a white screen', 'Merge and open the page, nothing loads', 'Merge and close the dialog do the same thing';
  holds("partial yes ($_)", '', [ setup(), o($_) ]) for 'Yes. Skip rb.', 'Yes. Leave B out.', 'yes! Keep the login fix open though.', 'yes. Then leave B out';
}

# --- A number counts in the repository it was asked or typed in. -----------------------------------------------------
sub numbers_and_folders {
  table('the repository of a number');
  now_and_later('asked in its repository', 'A', [ setup("Can I merge !$A?"), o('yes') ], $IN_RA);
  now_and_later('the number of another repository', '', [ setup("Can I merge !$B?"), o('yes') ], $IN_RA);
  now_and_later("asked outside a repository ($_)", '', [ setup("Can I merge !$A?"), o($_) ]) for @FIRSTS;
  holds('a number of another repository', '', [ setup("Can I merge !$A?"), o('yes'), a('ok'), o('hm') ], $IN_RB);
  holds('a number in its repository', 'A', [ setup("Can I merge !$A?"), o('yes') ], $IN_RA);
  holds('two numbers', 'A', [ setup("Can I merge !$A and !$B?"), o('merge') ], $IN_RA);
  holds('a named word before the record', 'A', [ a('Done.'), o("merge !$A"), a('ok'), o('thanks') ], $IN_RA);
}

# --- The latest agent message that names requests bounds a bare "merge", in one layout and in the other. -------------
sub latest_naming {
  my ($layout) = @_;
  my %w = words($layout);
  my ($la, $lb, $ab, $two) = @w{qw(la lb ab two)};
  my $ask = sub { return (o($SETUP_TASK), broken(), a($_[0])) };
  my $check = sub { my ($group, $may, $messages) = @_; holds($group, $may, $messages, $SESSION, $layout) };
  my $both = sub { my ($group, $may, $messages) = @_; now_and_later($group, $may, $messages, $SESSION, $layout) };
  # Only A merges after these, with and without an agent's "ok" between them.
  my $said_merge = sub {
    my ($row, $first, @messages) = @_;
    for my $between (@BETWEEN) {
      my @said = $ask->($first);
      for my $w (@messages) {
        push @said, o($w);
        push @said, a($between) if length $between && $w ne 'merge';
      }
      $both->("$row ($between)", 'A', \@said);
    }
  };
  # The same messages in one session, with an agent's message between them when BETWEEN is set.
  my $owner_said = sub {
    my ($between, $first, @messages) = @_;
    my @said = $ask->($first);
    my $n = 0;
    for my $w (@messages) { push @said, a($between) if $n++ && length $between; push @said, o($w) }
    return @said;
  };
  $said_merge->('asked in other words', "Can I merge these two: $la and $lb?", "don't merge $B", 'merge');
  $said_merge->('told what to type', "Playtest passed for $la and $lb. Type \"merge #$A\" or \"merge #$B\".", "close $B", 'merge');
  # A later agent message that names nothing leaves the bound where it was.
  $both->('names none, look further back', 'AB', [ $ask->($ab), broken(), a('The background check passed.'), o('merge') ]);
  $both->('names none, look further back', 'AB', [ $ask->($ab), a('Nothing else changed.'), o('merge') ]);
  $both->('named without a question', 'AB', [ $ask->("Both are ready: $la and $lb."), o('merge') ]);
  $check->('no message names a request', 'ABCD', [ $ask->('Done.'), o('merge') ]);
  $check->('a yes without a question', '', [ $ask->("Playtest passed for $la."), o('yes') ]);
  $check->('an issue number is no request', 'ABCD', [ $ask->("Look at issue $OTHER_REQUEST and item $MINUTES."), o('merge') ]);
  # A turned-down answer that is not read whole cancels, and a bare "merge" restores nothing.
  for my $between (@BETWEEN) {
    $both->("half read ($_, $between)", '', [ $owner_said->($between, $two, $_, 'merge') ])
      for '1. yes 2. no, it is broken', '1. yes 2. close it', "Yes to $A, no to $B";
    $both->("a list under a question ($between)", '', [ $owner_said->($between, "Which of these are ready?\n$two", '1. yes 2. no', 'merge') ]);
    $check->("named afterwards ($between)", 'B', [ $owner_said->($between, $two, '1. yes 2. no, it is broken', "merge #$B") ]);
  }
  $both->('asked again', 'AB', [ $ask->($two), o('1. yes 2. no, it is broken'), a($ab), o('merge') ]);
  # A named order lasts like any other approval.
  for my $between (@BETWEEN) {
    $check->("a named order lasts ($between)", 'AB', [ $owner_said->($between, $ab, 'yes', "close #$B", "merge #$B"), a('ok'), o('thanks') ]);
    $both->("a named order after a half read answer ($between)", 'AB',
      [ $owner_said->($between, $two, '1. yes 2. no, it is broken', "merge #$A and #$B") ]);
  }
}

# --- An answer that settles more than the merge. ---------------------------------------------------------------------
sub more_than_the_merge {
  table('more than the merge');
  now_and_later("another answer beside the merge ($_)", 'AB', [ ab(), o($_) ])
    for 'I approve, second review yes, merge', 'second review yes, merge', 'merge, second review yes', 'merge them, second review yes',
    'merge it please, and yes to the second review', 'yes to the second review, merge', 'ok, yes to a third review, merge them',
    'Second review: yes. Merge.', 'The second review: ok, merge now', "I approve\nsecond review yes\nmerge", 'second review yes, merge and continue',
    'approve, merge', 'approve and merge', 'Approve. Merge', 'I approve it. Merge', 'I approve them, merge', "I approve $COMMIT, merge",
    "I approve `$COMMIT`, second review yes, merge", "approved $COMMIT, merge", "I approve commit $COMMIT. Merge them", 'I approve', 'approve',
    "I approve $COMMIT", "merge !$A and !$B, second review yes";
  now_and_later("a request named beside the merge ($_)", 'A', [ ab(), o($_) ])
    for "second review for !$A: yes, merge", "second review of PR $A yes, merge", "yes to the second review for $LA, merge",
    "second review for !$A: yes, merge !$A", "I approve, second review for !$A: yes, merge", "merge !$A, second review yes";
  now_and_later("approves nothing ($_)", '', [ ab(), o($_) ])
    for 'second review yes', 'yes to the second review', 'I approve, second review yes', 'second review no, merge', 'second review no. Merge',
    'merge, second review no', 'no to the second review, merge', 'second review no, merge?', 'second review yes, merge?', 'second review, merge',
    'second review yes, then merge', 'yes to the second review, then merge', 'second review yes. Then merge', 'second review yes, so merge',
    'merge, then second review yes', 'merge after the second review', 'second review yes, merge after it', 'second review yes, merge later',
    "second review yes, don't merge", "second review yes, but don't merge yet", 'second review yes, no merge', 'second review yes if green, merge',
    'second review yes merge', 'the second review says yes, merge', 'review yes, merge', "approve, but don't merge yet", 'I approve, merge later',
    'I approve, but wait', 'I approve, merge when CI is green', 'I approve the design, merge', "I don't approve, merge", 'I approve? merge',
    'I would approve, merge', 'do you approve, merge', 'I approve merge requests every day', "I approve $COMMIT-rc, merge", 'I approve abc, merge',
    "second review for !$A: yes, merge !$B", "second review for !$A: no, merge !$B", "second review for !$A: yes, merge both",
    "second review for !$A: yes, third review for !$B: yes, merge", "> I approve, merge", '"I approve, merge"';
  holds("a request the question did not name ($_)", '', [ ab(), o($_) ]) for "second review for !$D: yes, merge", "I approve, second review for !$D: yes, merge";
  now_and_later("a long number is no commit ($_)", 'A', [ setup('Done.'), o($_) ], $IN_RA, { A => [ $LONG_NUMBER, 'ra', 'feat/ra' ] })
    for "merge $LONG_NUMBER", "merge #$LONG_NUMBER", "merge !$LONG_NUMBER", "merge PR $LONG_NUMBER", "merge $HOST/ra/-/merge_requests/$LONG_NUMBER";
  holds("no merge question ($_)", '', [ setup('Shall I continue?'), o($_) ]) for 'I approve', "I approve $COMMIT", 'approve';
  # A commit named narrows what an earlier word covers to this one, which the full runs compare.
  holds('the earlier word goes, the new one stands', 'AB', [ ab(), o('merge'), a("Can I merge $LA?"), o("I approve $COMMIT, merge") ]);
  # Which requests a name beside a commit means is not worked out: every earlier word goes.
  holds('a commit for a named request, and an earlier word', 'A', [ ab(), o('merge'), a('ok'), o("I approve $COMMIT, merge !$A") ]);
}

sub tables {
  @tables = ();
  more_than_the_merge();
  one_answer(); words_that_name(); later_words(); no_approval(); kept_or_taken(); after_a_stop(); stop_and_pick(); whole_message();
  refusal_table(); beside_the_order(); one_reader(); what_the_owner_reads(); numbers_and_folders();
  table('the latest naming message');
  latest_naming(\%APART);
  table('the latest naming message, one repository');
  latest_naming(\%ONE_REPO);
  return @tables;
}
1;
