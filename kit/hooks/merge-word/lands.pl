#!/usr/bin/env perl
# merge-word's reader of a Bash command. Input, from the environment: MW_CMD (the command), MW_CWD (its folder), MW_LAND
# (the adapter's land string, may be empty), MW_TARGETS (the long-lived branch names), MW_MODE, MW_MERGE and MW_DRIVER (request mode: the adapter's
# code_host.merge and code_host.driver, may be empty), MW_DRY_PASSES (set by agy-guard: an `auto-land --now` that only reads
# is no land command). Nothing is run.
#   detect  finds a land command anywhere: in this shell, or in a string or a heredoc a shell is given (bash -c, sh -c,
#           eval, env -S, $( ), backticks). Text that only mentions one is not. Prints `yes`, the adapter of the folder it
#           runs in (may be empty) and the land string it matched (may be empty), split by \x1f; nothing when there is none.
#   alone   for a "merge" that names an item: when the line is only literal `cd`s and one land command (../push-guard/
#           alone.pl), print kind (land or auto), the folder it runs in, the change request of auto-land --now, then the ids
#           the command names, split by \x1f. Else exit 1.
#   request exit 0 when the command merges a pull or merge request on the host, found the same way: `gh pr merge`,
#           `glab mr merge` (or accept), `glab mr create` or `update` with --auto-merge, a `git push` with GitLab's merge push
#           option, a write call of curl, wget, http or xh to a merge address or with a merging GraphQL mutation, a merging
#           `gh api` or `glab api` call, `code-host merge` or a driver's (`code-host-*`), the project's own code_host.merge (or `<code_host.driver> merge`), and an `auto-land` run that can merge (every form
#           but --dry-run, --applies, --list, --add, --remove, the timer job's commands and --help). agy-guard asks this.
#   merges  the same commands, but prints one line for each, kind, request, folder, the repository it names (empty: the
#           folder's own) and the folder that command itself runs in, split by \x1f. Kinds: host (gh, glab, git or an API call), front (the kit's `code-host merge`), driver (`code-host-* merge`),
#           own (the project's code_host.merge), auto (`auto-land --now CR`: without --now the run keeps its quiet hour and
#           is the timer's, so it counts as no merge). The request is its number, link or branch as the command gives it,
#           empty for the branch of the folder (`gh pr merge`), or ? when the reader cannot tell (a variable, a $( ), an
#           --input file it cannot read, xargs). The folder is where the command runs, or ? when the line is more than literal
#           `cd`s and that one command. merge-word asks this.
#           merges adds a sixth field, what pins the merge to one commit: `sha:<full sha>[,<sha>]`, `record:<path>` (code-host
#           merge --record), `tool` (auto-land --now: the tool holds it) or `none:<what>` (nothing pins it). The folder of an
#           `auto-land --project` is that project's, or `!` when the value names no work tree's top folder.
#   landings  every land command of the line, counted or not, one a line: kind (tool: the kit's `catch-up`; project: land.sh,
#           the land string), the folder it runs in (? when that cannot be told), catch-up's target, and 1 when an earlier
#           command of the line can change what is checked out, split by \x1f. merge-word asks it for the commit that lands.
# detect and merges also read MW_ADAPTER (the cwd's adapter) and MW_LIB (bin/lib.sh): a command is then held against the
# project of the folder it would run in (a literal `cd`, `pushd`, `env -C`, a subshell, `auto-land --project`) and the cwd's.
# A land command counts in a folder of a kit project, from a cwd in one, and where the folder cannot be told (a variable,
# `cd -`, a substitution, a folder that is not there, a `cd` that may be skipped, GIT_DIR). Without MW_LIB (agy-guard) only
# the cwd's project counts, as MW_LAND, MW_MERGE and MW_DRIVER give it.
# A land command: the adapter's land string, a script named land.sh, `catch-up` without --no-land, or `auto-land --now`.
# The kit's own `catch-up` counts in any folder, in a kit project or not; `auto-land --now` outside one is a request merge.
# A shell that reads such a file from its input (`bash < x`, `cat x | sh`, `bash <(cat x)`, `bash -c "$(cat x)"`) runs it
# too, and so does a literal `system`/`exec` string in perl, ruby or python code. A script's own text is never read.
# A program that runs the command after it (shell-reader.pl, %WRAPPERS) is read through. A variable set earlier in the
# command is filled in and split as bash splits it, and so is `$(cat <<'X' ... X)`. One set where it may be skipped (after
# && or ||, in if, a loop, case, braces or a function) or in another shell (a pipeline, a background command) is unknown
# once that chain ends. A program name that stays unknown
# counts only when the rest of the command shows a merge or a landing. `bash -n` runs nothing, and a land script given
# only --help prints its help. MW_CWD empty means the hook's folder is gone: then no folder can be told, and a `land`
# target of make, just, task, npm, pnpm, yarn or mise, or a script with `land` in its name, is a landing too.
use strict;
use warnings;
use File::Spec ();
use FindBin qw($RealBin);

our $home = $ENV{HOME} // '';
for my $lib (qw(shell-reader.pl alone.pl push-options.pl)) {
  require File::Spec->catfile($RealBin, File::Spec->updir, 'push-guard', $lib) or die;
}

my $LAND_SCRIPT = 'land.sh';
my $CATCH_UP = 'catch-up';
my $NO_LAND = '--no-land';
my $AUTO_LAND = 'auto-land';
my %LAND_SCRIPTS = map { $_ => 1 } ($LAND_SCRIPT, $CATCH_UP, $AUTO_LAND);
my $NOW = '--now';
my $ITEM = '--item';
my $UNKNOWN = '?';
my $KIND_AUTO = 'auto';
my $KIND_LAND = 'land';
my $ID = qr/(?:[A-Z][A-Z0-9]*-)?\d+(?:\.\d+)*/;
my $ASSIGNMENT = qr/^[A-Za-z_][A-Za-z0-9_]*\+?=/;
my %SHELLS = map { $_ => 1 } qw(bash sh zsh dash ksh);
my %KEYWORDS = map { $_ => 1 } ('if', 'then', 'else', 'elif', 'do', 'while', 'until', '!', '{', '}', 'fi', 'done', 'esac');
# Programs that pass a file's content on to what reads their output.
my %FILE_READERS = map { $_ => 1 } qw(cat head tail sed awk grep envsubst tr);
my %STDIN_PATHS = map { $_ => 1 } ('-', '/dev/stdin', '/dev/fd/0', '/proc/self/fd/0');
my $PROCESS_SUB = qr/^<\((.*)\)$/s;
my $WHOLE_FILE_SUB = qr/^\s*(?:\$\(|`)\s*(?:<\s*|cat\s+)([^\s()`;|&<>]+)\s*(?:\)|`)\s*$/;
# The option that gives an interpreter its code, and a `system` or `exec` call of one literal string at a statement start.
my %CODE_FLAGS = (perl => qr/^-[A-Za-z]*[eE]$/, ruby => qr/^-e$/, python => qr/^-c$/, python3 => qr/^-c$/);
my $SHELL_CALL = qr/(?:^|[;{}\n])\s*(?:os\.)?(?:system|exec)\s*\(?\s*(["'])((?:(?!\1)[^\\])*)\1/;
# The flags a land command may carry after a named item, each with whether it takes the next word. None changes which
# folder or branch lands: --item is held against the owner's word, the rest choose how, not what. --check is left out
# (it runs a command before the landing), as is auto-land's --project (another folder).
my %FLAGS = (
  $LAND_SCRIPT => {$ITEM => 1, '--push' => 0},
  $CATCH_UP => {$ITEM => 1, '--land' => 1, '--message-file' => 1, '--no-check' => 0, '--keep-worktree' => 0},
  $AUTO_LAND => {$NOW => 1, '--dry-run' => 0},
);

# One start for the four questions merge-word asks about a command (mode `all`). Before any mode constant is set, a child per
# mode is forked and runs the code below as that mode. The parent writes the four answers, NUL after each, in @ALL_MODES'
# order, and only when every child succeeded, so a reader that gets fewer has a failure.
my $ALL_MODE = 'all';
my @ALL_MODES = qw(tags detect merges landings);
if (($ENV{MW_MODE} // '') eq $ALL_MODE) {
  my (@children, $mine);
  for my $mode (@ALL_MODES) {
    defined(my $pid = open(my $from, '-|')) or die "cannot fork\n";
    if (!$pid) { $mine = $mode; last }
    push @children, $from;
  }
  if (!defined $mine) {
    my @answers;
    for my $from (@children) {
      local $/;
      my $answer = <$from> // '';
      close $from or die "a mode failed\n";
      # What a command substitution drops, as when each mode was captured by one.
      $answer =~ tr/\0//d;
      $answer =~ s/\n+\z//;
      push @answers, $answer;
    }
    print "$_\0" for @answers;
    exit 0;
  }
  $ENV{MW_MODE} = $mine;
}

my $COLLECT = ($ENV{MW_MODE} // '') eq 'merges';
my $LANDINGS = ($ENV{MW_MODE} // '') eq 'landings';
my @LANDS;           # landings mode: [kind, folder, catch-up's target, rewritten]
my $REWRITTEN = 0;   # an earlier command of the line can change what is checked out, or where a branch points
my %REWRITERS = map { $_ => 1 } qw(am apply branch checkout cherry-pick commit merge pull rebase reset revert stash switch
  symbolic-ref update-ref worktree);
my $CHECKOUT = 'checkout';
my $TOOL_LAND = 'tool';
my $PROJECT_LAND = 'project';
my %CATCH_UP_VALUES = map { $_ => 1 } qw(--item --land --message-file --check);
my $BAD_PROJECT = '!';
my $FULL_SHA = qr/(?:[0-9a-f]{64}|[0-9a-f]{40})/;
my $PIN_SHA = 'sha:';
my $PIN_RECORD = 'record:';
my $PIN_TOOL = 'tool';
my $PIN_NONE = 'none:';
# A commit pinned in a GraphQL query or a JSON body: `expectedHeadOid: "<sha>"`, its quotes escaped or not.
my $QUERY_PIN = qr/(?:expectedHeadOid|\bsha)\\*["']?\s*:\s*\\*["']($FULL_SHA)\\*["']/;
my $QUERY_VARIABLE = qr/(?:expectedHeadOid|\bsha)\s*:\s*\$(\w+)/;
# What may stand between a mutation's name and its arguments: blanks, commas, comments, and their escapes in a JSON body.
my $QUERY_GAP = qr/(?:[\s,]|\\[nrt]|#[^\n]*\n)*/;
# A string (plain or escaped, as in a JSON body), which is skipped, or a bracket.
my $QUERY_STEP = qr/\\"(?:[^\\"]|\\[^"])*\\"|"(?:[^"\\]|\\.)*"|([()])/;
my $TAGGING = ($ENV{MW_MODE} // '') eq 'tags';
my $REQUEST = $COLLECT || $TAGGING || ($ENV{MW_MODE} // '') eq 'request';
my $DETECT = ($ENV{MW_MODE} // '') eq 'detect';
my $HIT_MARK = 'yes';
# Folders: $DIR is where the command being read runs, undef when that cannot be told.
my $LIB = $ENV{MW_LIB} // '';
my $FOLDERS = $LIB ne '';
# The hook's own folder was gone, or the payload named none.
my $GONE = $FOLDERS && !length($ENV{MW_CWD} // '');
our $DIR = length($ENV{MW_CWD} // '') ? $ENV{MW_CWD} : $GONE ? undef : '.';
our $MOVED;          # set by a command that moves this shell: [the new folder]
our $AFTER_OR = 0;   # the command being read runs only when the one before it failed
our $AFTER_AND = 0;  # the command being read runs only when the one before it succeeded
our $UNSURE = 0;     # what the command being read sets may not be set afterwards: a compound command, a pipeline, `&`
our @PENDING;        # variables set in this && chain, each [name, 1 when the link may be skipped]
my @DIRSTACK;        # pushd's
my @HIT;             # detect mode: the first land command that counts, [adapter, land string]
my %CWD_PROJECT = (adapter => $ENV{MW_ADAPTER} // '', land => $ENV{MW_LAND} // '', merge => $ENV{MW_MERGE} // '',
  driver => $ENV{MW_DRIVER} // '');
my %PROJECT_OF;      # folder to project
my @VISITED;         # the kit projects of the folders looked at
my $PROJECT_SCRIPT = 'cd -- "$1" && source "$2" && project_config';
my $PROJECT_ARG0 = 'merge-word';
my %MOVERS = map { $_ => 1 } qw(cd pushd popd);
my %SAME_SHELL = map { $_ => 1 } qw(builtin command time nocorrect noglob);   # wrappers a cd still works behind
my %CONDITIONAL = map { $_ => 1 } qw(then else elif do);
# The words that open and close a compound command, and the openers whose next word is no command.
my %OPENERS = map { $_ => 1 } ('if', 'while', 'until', 'for', 'select', 'case', '{');
my %CLOSERS = map { $_ => 1 } ('fi', 'done', 'esac', '}');
my %NAMING_OPENERS = map { $_ => 1 } qw(for select case);
# The operators after which a && chain is over.
my %CHAIN_ENDS = map { $_ => 1 } (';', "\n", '&', '||', ';;', ';&', ')');
my $BACKGROUND = '&';
# Assignments after which the folder says nothing about the project.
my $REPOINTS = qr/^(?:GIT_DIR|GIT_WORK_TREE|GIT_COMMON_DIR|AGENT_KIT_PROJECT)=/;
my $PROJECT_FLAG = '--project';
my @FOUND;          # merges mode: the merges seen, each [kind, request]
my @TAGGED;         # tags mode: the host commands that publish a tag, each [what, tag, repository, folder, how]
our %VARS;          # variables set earlier in the text to a value the reader knows; a subshell's stay in it
my %ALIASES;        # aliases of the text, each name to its words
our %UNFILLED;      # the words of the command being read that hold a variable or a $( ) the reader cannot fill in
our @STDIN_FROM;    # the tokens the command being read takes its input from: its pipeline, then its own
our $UNREADABLE_ARGS = 0;   # the command being read has an argument the reader cannot see (a $( ), xargs)
our $XARGS_ARGS = 0;        # xargs adds arguments to the command being read
my $KIND_HOST = 'host';
my $KIND_FRONT = 'front';
my $KIND_DRIVER = 'driver';
my $KIND_OWN = 'own';
my $FRONT_DOOR = 'code-host';
my $XARGS = 'xargs';
my $ALIAS = 'alias';
my $DRIVER_PREFIX = 'code-host-';
my $GRAPHQL = 'graphql';
my $UNIT_SEP = "\x1f";
my %ASSIGNERS = map { $_ => 1 } qw(export declare local readonly typeset);
# `read`'s options that take the next word.
my $READ_VALUES = qr/^-[A-Za-z]*[adinNptu]$/;
# A program name that is still a variable or a command's output, and the variables that name a shell.
my $UNKNOWN_PROGRAM = qr/[\$`()]/;
my $SHELL_VARIABLE = qr/^\$\{?(?:SHELL|BASH)\}?$/;
my $ASSUMED_SHELL = 'bash';
# What shows, after a program whose name the reader cannot fill in, that the command lands or merges.
my @MERGING_PROGRAMS = qw(gh glab git);
my $LANDING_FLAG = qr/^(?:--item|--land|--keep-worktree)(?:=|$)/;
my $FRONT_MERGE_ARG = qr/^(?:[#!]?\d+$|--(?:method|expected-head|record|outside-workflow)(?:=|$))/;
# With no folder to run in: what reads as a landing, though the project's own command cannot be read.
my %RUNNERS = map { $_ => 1 } qw(make just task npm pnpm yarn mise);
my $LAND_TARGET = qr/^land(?:[:_-].*)?$/;
my $LAND_NAME = qr/(?:^|[-_.:])land(?:[-_.:]|$)/;
# A program file given only this prints its help and does nothing.
my $HELP_FLAG = qr/^(?:--help|-h)$/;
# code-host merge's options that take a value.
my %FRONT_VALUES = map { $_ => 1 } qw(--method --message --record --expected-head --subject --body --project -R --repo);
my $FRONT_TAKES_VALUE = do { my $any = join '|', map { quotemeta } keys %FRONT_VALUES; qr/^(?:$any)$/ };
my $CODE_HOST = qr/^code-host(?:-[A-Za-z0-9_-]+)?(?:\.sh)?$/;
my $MERGE_VERB = 'merge';
my %BUILTIN_DRIVERS = map { $_ => 1 } qw(github gitlab git);
# auto-land's options that make a run merge nothing, and those that take the next word.
my %AUTO_NOT_MERGING = map { $_ => 1 } qw(--dry-run --applies --list --add --remove --install-job --remove-job --job-status -h --help);
my %AUTO_VALUES = map { $_ => 1 } qw(--project --now --add --remove --interval);
my %REQUEST_MERGE = (gh => {group => 'pr', verbs => {merge => 1}}, glab => {group => 'mr', verbs => {merge => 1, accept => 1}});
my %NOT_MERGING = map { $_ => 1 } qw(--help -h --disable-auto);
# The options of each merge command that take the next word (gh 2.106, glab 1.130): a `--help` there is their value. A
# short one may end a bundle (`-sb`). glab's letters differ between `merge` and the commands that set a request.
my %TAKES_VALUE = (
  gh => qr/^(?:-[A-Za-z]*[AbFtR]|--(?:author-email|body|body-file|match-head-commit|subject|repo))$/,
  glab => qr/^(?:-[A-Za-z]*[mR]|--(?:message|sha|squash-message|repo))$/,
  glab_set => qr/^(?:-[A-Za-z]*[abdHilmstuR]|--(?:assignee|attach|description|description-file|head|label|milestone|related-issue|repo|reviewer|source-branch|state|target-branch|template|title|unlabel))$/,
);
# `glab mr create`, `new` and `update` merge too, with a flag; and their options that take the next word.
my %GLAB_SETTERS = map { $_ => 1 } qw(create new update);
my %GLAB_SETTER_VALUES = map { $_ => 1 } qw(-d --description -l --label -u --unlabel -a --assignee --reviewer -m --milestone
  -s --source-branch --target-branch -i --related-issue);
my $GLAB_UPDATE = 'update';
my $REPO_FLAG = qr/^(?:-[A-Za-z]*R|--repo)$/;
my $REPO_ATTACHED = qr/^(?:-[A-Za-z]*R=?|--repo=)(.+)$/s;
my $REPO_VARIABLE = qr/\b(?:GH_REPO|GH_HOST|GITLAB_REPO|GITLAB_HOST|GL_HOST)=/;
my $API_REPO = qr{(?:^|/)repos/([^/{}]+/[^/{}]+)/(?:pulls|merges)};
my $API_PROJECT = qr{(?:^|/)projects/([^/]+)/merge_requests/};
my $SOURCE_BRANCH = qr/^(?:-s|--source-branch)(?:=(.*))?$/s;
my $AUTO_MERGE_FLAG = qr/^--(?:auto-merge|when-pipeline-succeeds)(?:=(?!false$).*)?$/s;
# GitLab's push options that merge the request once its pipeline passes; the older name is still read. `mr` is its alias.
my $MERGE_PUSH_OPTION = qr/^(?:merge_request|mr)\.(?:merge_when_pipeline_succeeds|auto_merge)(?:=.*)?$/s;
my %GIT_VALUES = map { $_ => 1 } qw(-C -c --git-dir --work-tree --namespace --config-env --super-prefix);
my $GIT_ELSEWHERE = qr/^(?:-C|--git-dir|--work-tree)/;
# The HTTP programs, how each is told its method and its body, and GraphQL's address.
my %HTTP_TOOLS = map { $_ => 1 } qw(curl wget http https xh xhs);
my $READ_METHOD = qr/^(?:GET|HEAD|OPTIONS)$/i;
my $METHOD_WORD = qr/^(?:GET|HEAD|OPTIONS|PUT|POST|PATCH|DELETE)$/i;
my $CURL_SHORT = qr/[sSkLfvi#]*/;
my $ITEM_WITH_DATA = qr/^[^:=\@\s]+(?::=\@?|=\@?(?!=)|\@)/;
my $NEXT_REQUEST = qr/^(?:--next|-${CURL_SHORT}:)$/;
# curl's options whose next word is a value, so a `--next` there starts nothing.
my $CURL_VALUE = qr/^(?:-${CURL_SHORT}[HdFoAebumwXTK]|--(?:data(?:-[a-z]+)?|json|form(?:-string)?|header|output|request|user(?:-agent)?))$/;
my $GRAPHQL_URL = qr{(?:api\.github\.com/graphql|/api/graphql)}i;
# Options of `gh` and `glab` that take the next word, so that word is no subcommand or endpoint.
my %HOST_VALUES = map { $_ => 1 } qw(-R --repo --hostname -X --method -f -F --field --raw-field -H --header -q --jq
  -t --template --input --cache -p --preview --output --form -b --body --body-file --subject --match-head-commit -A --author-email
  --sha -m --message --squash-message);
my $FIELD_FLAG = qr/^(?:-[fF]|--field|--raw-field|--form|--input)/;
my $ANSWER_FLAG = qr/^(?:--(?:jq|template|header)|-[qtH])$/;
my $ANSWER_JOINED = qr/^(?:--(?:jq|template|header)=|-[qtH].)/s;
my $MERGE_PATH = qr{(?:^|/)(?:(?:pulls|merge_requests)/[^/?]+/merge|repos/[^/]+/[^/]+/merges)/?(?:\?.*)?$};
my $MERGE_MUTATION = qr/\b(?:mergePullRequest|enablePullRequestAutoMerge|enqueuePullRequest|mergeBranch|mergeRequestAccept)\b/;

my $land = $ENV{MW_LAND} // '';   # alone mode: the land string of the project the land command runs in

sub base_name { my ($p) = @_; $p =~ s{.*/}{}; return $p }

# The words of a command string, without leading assignments and a leading shell (`bash x.sh merge` is `x.sh merge`).
sub bare_words {
  my ($string) = @_;
  my @w = map { $_->{v} } grep { $_->{t} eq 'w' } tokens($string);
  shift @w while @w && $w[0] =~ $ASSIGNMENT;
  shift @w if @w > 1 && $SHELLS{base_name($w[0])};
  return @w;
}

# The words of an adapter command as a command's own words are read: without the wrappers in front of them too.
sub command_words {
  my ($string) = @_;
  my @w = bare_words($string);
  while (@w) {
    if ($w[0] =~ $ASSIGNMENT) { shift @w; next }
    my $wrapper = wrapper_of(@w) or last;
    return () if $wrapper->{nothing};
    return command_words($wrapper->{string}) if defined $wrapper->{string};
    splice @w, 0, $wrapper->{used};
  }
  shift @w if @w > 1 && $SHELLS{base_name($w[0])};
  return @w;
}

# The kit project of folder DIR, as {adapter, land, merge, driver}; all empty outside one.
sub project_of {
  my ($dir) = @_;
  return $PROJECT_OF{$dir} if $PROJECT_OF{$dir};
  open(my $out, '-|', 'bash', '-c', $PROJECT_SCRIPT, $PROJECT_ARG0, $dir, $LIB) or die "no project reader\n";
  my $adapter = do { local $/; <$out> } // '';
  close $out or die "the project reader failed\n";
  chomp $adapter;
  my %project = (adapter => $adapter, land => '', merge => '', driver => '');
  if ($adapter ne '') {
    require JSON::PP;
    open(my $fh, '<', $adapter) or die "no adapter\n";
    local $/;
    my $data = eval { JSON::PP->new->decode(scalar <$fh>) };   # a file that is no JSON names nothing
    if (ref $data eq 'HASH') {
      my $host = ref $data->{code_host} eq 'HASH' ? $data->{code_host} : {};
      my %from = (land => $data->{land}, merge => $host->{merge}, driver => $host->{driver});
      for (keys %from) { $project{$_} = $from{$_} if defined $from{$_} && !ref $from{$_} }
    }
    push @VISITED, \%project;
  }
  return $PROJECT_OF{$dir} = \%project;
}

# The nearest folder at or above DIR that holds .git, which decides the project; undef outside any repository.
sub work_tree {
  require Cwd;
  my $dir = Cwd::realpath($_[0]) // return undef;
  $dir =~ s{/$}{};
  until (-e "$dir/.git") { $dir =~ s{/[^/]*$}{} or return undef }
  return $dir eq '' ? '/' : $dir;
}

# Reads the projects of the folders the command writes out, once: where the folder cannot be told, it may be one of them
# (`d=/x; cd "$d" && ...`). All of them, one for each repository: a command that names very many runs into the deadline,
# which refuses it.
my $NAMED_READ;
sub read_named_projects {
  return if $NAMED_READ++;
  (my $text = $ENV{MW_CMD} // '') =~ s/\\\n//g;
  (my $spaced = $text) =~ s/\\ /\x02/g;
  my %seen;
  # Split at blanks and operators, and each quoted stretch whole, for a path with spaces.
  for my $word (split(/["']/, $text), map { s/\x02/ /gr } split(/[\s;&|()<>=`"']+/, $spaced)) {
    my $path = $word =~ s{^(?:~|\$HOME|\$\{HOME\})(?=/|$)}{$home}r;
    next if $path eq '' || $path =~ /^-/ || ($GONE && $path !~ m{^/});
    $path = File::Spec->rel2abs($path, $ENV{MW_CWD} // '.');
    next unless -d $path && -x _;
    my $top = work_tree($path) // next;
    project_of($top) unless $seen{$top}++;
  }
}

# The projects whose own strings the command being read is held against.
sub projects {
  return (\%CWD_PROJECT) unless $FOLDERS;
  return (\%CWD_PROJECT, project_of($DIR)) if defined $DIR;
  read_named_projects();
  return (\%CWD_PROJECT, @VISITED);
}

# True when a land command here is held: see the head of this file.
sub counts {
  return 1 unless $FOLDERS && defined $DIR;
  return $CWD_PROJECT{adapter} ne '' || project_of($DIR)->{adapter} ne '';
}

# Notes a land command that matched land string TEXT (may be empty) of ADAPTER; true when it counts. ANYWHERE: it is the
# kit's own `catch-up`, held in any folder (`auto-land --now` is held there too, as a merge of a request).
sub hit {
  my ($text, $adapter, $anywhere) = @_;
  return 0 unless $anywhere || counts();
  if ($LANDINGS) {
    push @LANDS, [$PROJECT_LAND, $DIR // $UNKNOWN, '', $REWRITTEN];
    return 0;
  }
  $adapter //= $FOLDERS && defined $DIR ? project_of($DIR)->{adapter} : '';
  @HIT = ($adapter, $text) unless @HIT;
  return 1;
}

# The folder path P names from the folder of the command being read, when it is written out and is a folder now; else undef.
sub folder {
  my ($p) = @_;
  return undef if !defined $p || $p eq '' || $p =~ /^[~+-]/ || $p =~ /[\$`*?{\[]/;
  my $absolute = $p =~ m{^/};
  return undef unless $absolute || defined $DIR;
  return undef if !$absolute && $ENV{CDPATH} && $p !~ m{^\.\.?(?:/|$)};
  my $to = File::Spec->rel2abs($p, $DIR);
  return -d $to ? $to : undef;
}

# The folder this shell is in after `cd`, `pushd` or `popd` with ARGS.
sub move {
  my ($verb, @args) = @_;
  return pop @DIRSTACK if $verb eq 'popd';
  push @DIRSTACK, $DIR if $verb eq 'pushd';
  shift @args while @args && $args[0] =~ /^-[LPe@]+$/;
  shift @args if @args && $args[0] eq '--';
  return $verb eq 'cd' && $home ne '' ? $home : undef unless @args;
  return folder($args[0]);
}

# Each project's own commands that merge: code_host.merge, and `merge` on a driver of its own.
sub own_merges {
  my @commands;
  for my $project (projects()) {
    my @merge = command_words($project->{merge});
    push @commands, \@merge if @merge;
    my @driver = command_words($project->{driver});
    push @commands, [@driver, $MERGE_VERB] if @driver && !$BUILTIN_DRIVERS{$project->{driver}};
  }
  return @commands;
}

# True when the words of a command start with those of an adapter command. The program may be written with another path to
# the same place: `./scripts/x.sh` or `/repo/scripts/x.sh` for `scripts/x.sh`, `/opt/homebrew/bin/task` for `task`.
sub starts_with {
  my ($words, $want) = @_;
  return 0 unless @$words >= @$want;
  my ($got, $first) = map { my $p = $_; $p =~ s{^(?:\./)+}{}; $p } $words->[0], $want->[0];
  return 0 unless $got eq $first || substr($got, -length("/$first")) eq "/$first";
  for my $i (1 .. $#$want) { return 0 unless $words->[$i] eq $want->[$i] }
  return 1;
}

# True when `auto-land` with these arguments can merge a request.
sub auto_land_merges {
  my (@args) = @_;
  while (@args) {
    my $a = shift @args;
    return 0 if $AUTO_NOT_MERGING{$a};
    shift @args if $AUTO_VALUES{$a};
  }
  return 1;
}

# True when the words are one of the kit's land scripts asked only for its help: that lands nothing, also where the project's
# land string is the script itself.
sub asks_script_help {
  my (@w) = @_;
  shift @w if @w > 1 && $SHELLS{base_name($w[0])};
  return @w == 2 && $LAND_SCRIPTS{base_name($w[0])} && $w[1] =~ $HELP_FLAG;
}

# True when the words start with a project's land string and that counts.
sub is_land_string {
  my (@w) = @_;
  return 0 if asks_script_help(@w);
  PROJECT: for my $project (projects()) {
    my @want = map { $_->{v} } grep { $_->{t} eq 'w' } tokens($project->{land});
    shift @want while @want && $want[0] =~ $ASSIGNMENT;
    next unless @want && @w >= @want;
    for my $i (0 .. $#want) { next PROJECT unless $w[$i] eq $want[$i] }
    return 1 if hit($project->{land}, $FOLDERS && !defined $DIR ? $project->{adapter} : undef);
  }
  return 0;
}

sub is_land_script {
  my ($script, @args) = @_;
  my $base = base_name($script);
  return 0 if @args == 1 && $args[0] =~ $HELP_FLAG;
  return 1 if $base eq $LAND_SCRIPT;
  return !grep { $_ eq $NO_LAND } @args if $base eq $CATCH_UP;
  return (grep { $_ eq $NOW } @args) && (!$ENV{MW_DRY_PASSES} || auto_land_merges(@args)) if $base eq $AUTO_LAND;
  return 0;
}

# True when the words run a land script and that counts. `auto-land --project` names the folder it lands in.
sub lands_script {
  my ($script, @args) = @_;
  return 0 unless is_land_script($script, @args);
  my $anywhere = base_name($script) eq $CATCH_UP;
  local $DIR = $DIR;
  if (base_name($script) eq $AUTO_LAND) {
    for my $i (0 .. $#args) {
      if ($args[$i] eq $PROJECT_FLAG) { $DIR = folder($args[$i + 1]) }
      elsif ($args[$i] =~ /^\Q$PROJECT_FLAG\E=(.*)$/s) { $DIR = folder($1) }
    }
  }
  if ($LANDINGS) {
    # auto-land is read with the merges; catch-up holds its own commit, so the hook adds only what it can read.
    push @LANDS, [$TOOL_LAND, $DIR // $UNKNOWN, first_operand(\%CATCH_UP_VALUES, @args), $REWRITTEN] if $anywhere;
    return 0 if $anywhere || base_name($script) eq $AUTO_LAND;
  }
  return hit('', undef, $anywhere);
}

# The first word of ARGS that is no option, skipping the options of VALUES that take the next word.
sub first_operand {
  my ($values, @args) = @_;
  while (@args) {
    my $a = shift @args;
    if ($a =~ /^-/) { shift @args if $values->{$a}; next }
    return $a;
  }
  return '';
}

# The text of file NAME read from the command's folder, or undef when there is none.
sub file_text {
  my ($name) = @_;
  return undef if $name eq '' || $name eq '-';
  my $written = $name =~ s{^~/}{$home/}r;
  return undef unless defined $DIR || $written =~ m{^/};
  my $path = File::Spec->rel2abs($written, $DIR);
  open(my $fh, '<', $path) or return undef;
  local $/;
  return scalar <$fh>;
}

# The text the command reads from its standard input when this command line holds it as it stands: its heredocs and
# here-strings, or those that a bare `cat` pipes into it. Undef when it comes from somewhere else, `echo` and `printf` too,
# whose escapes and formats change what arrives.
sub stdin_text {
  my ($fed, @toks) = @STDIN_FROM;
  return undef unless $fed;
  return undef if grep { $_->{t} eq 'in' } @toks;
  my @docs = grep { $_->{t} eq 'hd' || $_->{t} eq 'hs' } @toks;
  if (!@docs) {
    my @from = grep { $_->{t} eq 'w' } @$fed;
    return undef unless @from == 1 && $from[0]{v} eq 'cat';
    return undef if grep { $_->{t} eq 'in' || $_->{t} eq 'sub' } @$fed;
    @docs = grep { $_->{t} eq 'hd' || $_->{t} eq 'hs' } @$fed;
  }
  return undef unless @docs;
  my @read = map { $_->{t} ne 'hd' ? [filled($_, {})] : $_->{literal} ? [$_->{body}, 0] : [expanded($_->{body})] } @docs;
  return undef if grep { $_->[1] } @read;
  return join "\n", map { $_->[0] } @read;
}

# The body of a heredoc whose delimiter is not quoted, as bash passes it on: (the text with the variables of this line
# filled in, 1 when part of it is not in the command).
sub expanded {
  my ($body) = @_;
  my $unknown = 0;
  (my $text = $body) =~ s{\\([\$`\\])|(\$(?:\{(\w+)\}|(\w+)))|(\$[\{(\@*#?!\$-]|`)}{
    my ($escaped, $all, $name, $other) = ($1, $2, $3 // $4, $5);
    defined $escaped ? $escaped : defined $name && exists $VARS{$name} ? $VARS{$name} : do { $unknown = 1; $all // $other }
  }ge;
  return ($text, $unknown);
}

# True when a pipe, a redirection or a heredoc gives the command its standard input.
sub has_input {
  my ($fed, @toks) = @_;
  return $fed && (@$fed || grep { $_->{t} =~ /^(?:in|hd|hs)$/ } @toks);
}

# The text of a request body read from NAME: a file, or standard input. Undef when the reader cannot see it.
sub body_text { my ($name) = @_; return $STDIN_PATHS{$name} ? stdin_text() : file_text($name) }

# ARGS without what only picks from the answer or goes in a header: those hold no query.
sub sent_words {
  my (@args) = @_;
  my @sent;
  while (@args) {
    my $a = shift @args;
    if ($a =~ $ANSWER_FLAG) { shift @args }
    elsif ($a !~ $ANSWER_JOINED) { push @sent, $a }
  }
  return @sent;
}

# True when a `gh api graphql` or `glab api graphql` call with ARGS runs a merging mutation, or carries a query the reader
# cannot see: a variable or a $( ) it cannot fill in, a file it cannot read, input that is not written here.
sub graphql_merges {
  my (@args) = @_;
  return 1 if grep { $_ =~ $MERGE_MUTATION } sent_words(@args);
  for (my $i = 0; $i < @args; $i++) {
    my ($flag, $value) = $args[$i] =~ /^(--[a-z-]+)=(.*)$/s || $args[$i] =~ /^(-[fF])(.+)$/s ? ($1, $2) : ($args[$i], undef);
    next unless $flag =~ $FIELD_FLAG;
    $value = $args[++$i] // '' unless defined $value;
    my $text;
    if ($flag eq '--input') { $text = body_text($value) // return 1 }
    elsif ($value =~ /^query=\@(.*)$/s) { $text = body_text($1) // return 1 }
    elsif ($value =~ /^query=(?:\$|`)/ && $UNFILLED{$args[$i]}) { return 1 }
    return 1 if defined $text && $text =~ $MERGE_MUTATION;
  }
  return 0;
}

# The values ARGS give option FLAG (`--flag value` or `--flag=value`).
sub option_values {
  my ($flag, @args) = @_;
  my @values;
  for (my $i = 0; $i < @args; $i++) {
    if ($args[$i] eq $flag) { push @values, $args[++$i] // '' }
    elsif ($args[$i] =~ /^\Q$flag\E=(.*)$/s) { push @values, $1 }
  }
  return @values;
}

# The pin SHAS make: every one a full commit id, else nothing pins; WHAT says what kind of merge it is.
sub pin_shas {
  my ($what, @shas) = @_;
  return $PIN_NONE . $what unless @shas && !grep { $_ !~ /^$FULL_SHA$/ } @shas;
  return $PIN_SHA . join(',', @shas);
}

# A file the command line also writes, or names twice, says nothing about what it holds when the command runs.
sub named_once {
  my ($name) = @_;
  my $base = base_name($name);
  return 1 if $STDIN_PATHS{$name};
  my @seen = (($ENV{MW_CMD} // '') =~ /\Q$base\E/g);
  return @seen <= 1;
}

# The argument list of each merging mutation TEXT calls: the text between its brackets. Brackets inside a string do not
# count; a name after `mutation` is the operation's own.
sub mutation_calls {
  my ($text) = @_;
  my @starts;
  push @starts, $+[0] while $text =~ /(?<!\bmutation )$MERGE_MUTATION$QUERY_GAP\(/g;
  my @calls;
  for my $start (@starts) {
    my ($depth, $end) = (1, length $text);
    pos($text) = $start;
    while ($text =~ /$QUERY_STEP/g) {
      my $step = $1 // next;
      $depth += $step eq '(' ? 1 : -1;
      if (!$depth) { $end = $-[0]; last }
    }
    push @calls, substr($text, $start, $end - $start);
  }
  return @calls;
}

# The pin of GraphQL texts TEXTS: each merging mutation needs its own commit among its own arguments; VARIABLES holds
# `name=value` fields.
sub query_pin {
  my ($variables, @texts) = @_;
  my (@shas, $calls, $bare);
  for my $text (@texts) {
    for my $call (mutation_calls($text)) {
      $calls++;
      my @own = $call =~ /$QUERY_PIN/g;
      my @names = $call =~ /$QUERY_VARIABLE/g;
      for my $name (@names) {
        my @given = (map({ /^\Q$name\E=(.*)$/s ? $1 : () } @$variables), $text =~ /\\*"\Q$name\E\\*"\s*:\s*\\*"($FULL_SHA)\\*"/g);
        push @own, @given ? $given[-1] : $UNKNOWN;
      }
      $bare = 1 unless @own;
      push @shas, @own;
    }
  }
  return $calls && !$bare ? pin_shas('graphql', @shas) : $PIN_NONE . 'graphql';
}

# The pin of a `gh api` or `glab api` call.
sub api_pin {
  my ($endpoint, @args) = @_;
  my (@fields, @files, $input);
  for (my $i = 0; $i < @args; $i++) {
    my ($flag, $value) = $args[$i] =~ /^(--[a-z-]+)=(.*)$/s || $args[$i] =~ /^(-[fF])(.+)$/s ? ($1, $2) : ($args[$i], undef);
    next unless $flag =~ $FIELD_FLAG;
    $value = $args[++$i] // '' unless defined $value;
    if ($flag eq '--input') { $input = $value }
    else { push @fields, $value }
  }
  if ($endpoint eq $GRAPHQL) {
    my @texts = grep { $_ =~ $MERGE_MUTATION } sent_words(@args);
    for my $field (@fields) { push @files, $1 if $field =~ /^query=\@(.*)$/s }
    push @files, $input if defined $input;
    for my $name (@files) {
      my $text = named_once($name) ? body_text($name) : undef;
      return $PIN_NONE . 'graphql' unless defined $text;
      push @texts, $text;
    }
    return query_pin(\@fields, @texts);
  }
  return $PIN_NONE . 'api' if defined $input;
  my @shas = map { /^sha=(.*)$/s ? $1 : () } @fields;
  push @shas, $endpoint =~ /[?&]sha=([^&]*)/g;
  push @shas, map { /^head=($FULL_SHA)$/ ? $1 : () } @fields if $endpoint =~ m{/merges/?$};
  return pin_shas('api', @shas);
}

# The pin of one request of an HTTP program that merges.
sub http_pin {
  my ($tool, @args) = @_;
  my ($merge) = grep { $_ =~ $MERGE_PATH } @args;
  my ($text, $unseen, @values) = http_body($tool, @args);
  return $PIN_NONE . 'http' if $unseen;
  for my $i (0 .. $#args) { return $PIN_NONE . 'http' if $args[$i] =~ /\@(.+)$/s && !named_once($1) }
  return query_pin([], $text) unless defined $merge;
  my @shas = $merge =~ /[?&]sha=([^&]*)/g;
  for my $value (@values) {
    if ($value =~ /^\s*\{/) {
      require JSON::PP;
      my $data = eval { JSON::PP->new->decode($value) };
      return $PIN_NONE . 'http' unless ref $data eq 'HASH';
      push @shas, $data->{sha} if defined $data->{sha} && !ref $data->{sha};
      push @shas, $data->{head} if $merge =~ m{/merges} && defined $data->{head} && !ref $data->{head};
    } else {
      push @shas, $1 if $value =~ /(?:^|&)sha(?:=|:=)"?([^&"]*)"?(?:&|$)/;
      push @shas, $1 if $merge =~ m{/merges} && $value =~ /(?:^|&)head=($FULL_SHA)(?:&|$)/;
    }
  }
  return pin_shas('http', @shas);
}

# What pins the merge of command SCRIPT ARGS of KIND to one commit (see the head of this file).
sub pin_of {
  my ($kind, $script, @args) = @_;
  return $PIN_TOOL if $kind eq $KIND_AUTO;
  my $tool = base_name($script);
  return $PIN_NONE . 'xargs' if $XARGS_ARGS;
  if ($kind eq $KIND_FRONT || $kind eq $KIND_DRIVER || $kind eq $KIND_OWN) {
    my @records = $kind eq $KIND_FRONT ? option_values('--record', @args) : ();
    if (@records) {
      my $name = $records[-1];
      return $PIN_NONE . 'record' unless named_once($name) && (defined $DIR || $name =~ m{^/});
      return $PIN_RECORD . File::Spec->rel2abs($name, $DIR);
    }
    return pin_shas($kind, option_values('--expected-head', @args));
  }
  return $PIN_NONE . 'push' if $tool eq 'git';
  if ($HTTP_TOOLS{$tool}) {
    my @requests = ([]);
    for my $i (0 .. $#args) {
      if ($tool eq 'curl' && $args[$i] =~ $NEXT_REQUEST && !($i && $args[$i - 1] =~ $CURL_VALUE)) { push @requests, [] }
      else { push @{$requests[-1]}, $args[$i] }
    }
    my @shas;
    for my $request (@requests) {
      next unless request_merge($tool, @$request);
      my $pin = http_pin($tool, @$request);
      return $pin unless $pin =~ s/^\Q$PIN_SHA\E//;
      push @shas, split /,/, $pin;
    }
    return pin_shas('http', @shas);
  }
  my @pos;
  for (my $i = 0; $i < @args; $i++) {
    if ($HOST_VALUES{$args[$i]}) { $i++ }
    elsif ($args[$i] !~ /^-/) { push @pos, $args[$i] }
  }
  return api_pin($pos[1] // '', @args) if ($pos[0] // '') eq 'api';
  if ($tool eq 'gh') {
    return $PIN_NONE . 'gh-auto' if grep { /^--auto(?:=(?!false$).*)?$/s } @args;
    return pin_shas('gh', option_values('--match-head-commit', @args));
  }
  return $PIN_NONE . 'glab-auto' if $GLAB_SETTERS{$pos[1] // ''};
  return pin_shas('glab', option_values('--sha', @args));
}

# The request a merging `gh` or `glab` API path names: its number, else ?.
sub path_request { my ($path) = @_; return $path =~ m{(?:pulls|merge_requests)/(\d+)/merge} ? $1 : $UNKNOWN }

# The merge a `git push` asks GitLab for with a push option, as (kind, the branch it pushes), or nothing.
sub push_merge {
  my (@args) = @_;
  my $asks = 0;
  while (@args && $args[0] =~ /^-/) {
    my $option = shift @args;
    next unless $GIT_VALUES{$option};
    my $value = shift(@args) // '';
    $asks = 1 if $option eq '-c' && $value =~ /^push\.pushoption=(.*)$/is && $1 =~ $MERGE_PUSH_OPTION;
  }
  return unless @args && shift(@args) eq 'push';
  my $read = read_push_args(map { {v => $_} } @args);
  return if $read->{on}{'dry-run'} && !defined $read->{unknown};
  $asks ||= grep { $_ =~ $MERGE_PUSH_OPTION } @{$read->{push_options}};
  # Past an option git does not have, a merge option may stand anywhere: attached to it, or as a word of its own.
  $asks ||= grep { (my $value = $_) =~ s/^(?:--[^=]*=|-[A-Za-z0-9]*?o)//; $value =~ $MERGE_PUSH_OPTION } @args if defined $read->{unknown};
  return unless $asks;
  my @pos = map { $_->{v} } @{$read->{positional}};
  my $ref = $pos[1] // '';
  $ref =~ s/^\+//;
  $ref =~ s/^.*://;
  $ref =~ s{^refs/heads/}{};
  return ($KIND_HOST, $ref eq 'HEAD' || $ref eq '@' ? '' : $ref);
}

# The method a call of HTTP program TOOL with ARGS makes.
sub http_method {
  my ($tool, @args) = @_;
  if ($tool eq 'curl') {
    my ($named, $get, $implied);
    for my $i (0 .. $#args) {
      my $a = $args[$i];
      if ($a =~ /^--request(?:=(.*))?$/s || $a =~ /^-${CURL_SHORT}X(.*)$/s) { $named = defined $1 && $1 ne '' ? $1 : $args[$i + 1] // '' }
      elsif ($a eq '--get' || $a eq '--head' || $a =~ /^-${CURL_SHORT}[GI]/) { $get = 1 }
      elsif ($a =~ /^--(?:data|form|json)/ || $a =~ /^-${CURL_SHORT}[dF]/) { $implied //= 'POST' }
      elsif ($a =~ /^--upload-file(?:=|$)/ || $a =~ /^-${CURL_SHORT}T/) { $implied = 'PUT' }
    }
    return $named // ($get ? 'GET' : $implied // 'GET');
  }
  if ($tool eq 'wget') {
    for my $i (0 .. $#args) { return $1 // $args[$i + 1] // '' if $args[$i] =~ /^--method(?:=(.*))?$/s }
    return (grep { /^--(?:post|body)-(?:data|file)(?:=|$)/ } @args) ? 'POST' : 'GET';
  }
  # httpie and xh: the method is a word of its own, else data items make it a POST.
  my @words = grep { !/^-/ } @args;
  my ($named) = grep { $_ =~ $METHOD_WORD } @words;
  return $named // ((grep { $_ =~ $ITEM_WITH_DATA } @words) ? 'POST' : 'GET');
}

# The body a call of HTTP program TOOL with ARGS sends, as far as this line shows it: (the text, 1 when part of it cannot
# be seen).
sub http_body {
  my ($tool, @args) = @_;
  my (@values, $unseen);
  my $from = sub { my ($name) = @_; my $text = body_text($name); if (defined $text) { push @values, $text } else { $unseen = 1 } };
  for (my $i = 0; $i < @args; $i++) {
    my $a = $args[$i];
    my ($value, $raw, $file);
    if ($tool eq 'curl') {
      if ($a =~ /^--(data(?:-ascii|-binary|-raw|-urlencode)?|json|form(?:-string)?|upload-file)(?:=(.*))?$/s) {
        ($raw, $file, $value) = ($1 eq 'data-raw' || $1 eq 'form-string', $1 eq 'upload-file', $2 // $args[++$i] // '');
      } elsif ($a =~ /^-${CURL_SHORT}([dFT])(.*)$/s) {
        ($file, $value) = ($1 eq 'T', $2 ne '' ? $2 : $args[++$i] // '');
      } else { next }
    } elsif ($tool eq 'wget') {
      next unless $a =~ /^--(?:post|body)-(data|file)(?:=(.*))?$/s;
      ($file, $raw, $value) = ($1 eq 'file', 1, $2 // $args[++$i] // '');
    } else {
      next if $a =~ /^-/ || $a !~ $ITEM_WITH_DATA && $a !~ /^\@/;
      $value = $a;
    }
    $unseen = 1 if $UNFILLED{$args[$i]};
    if ($file) { $from->($value) }
    elsif (!$raw && $value =~ /^(?:[^=\@]*=)?\@(.*)$/s) { $from->($1) }
    else { push @values, $value }
  }
  # httpie and xh read a body from standard input when something gives them one.
  $from->('-') if $tool ne 'curl' && $tool ne 'wget' && has_input(@STDIN_FROM);
  return (join("\n", @values), $unseen, @values);
}

# The merge a call of HTTP program TOOL with ARGS makes, as (kind, request), or nothing. A read of the same address passes.
# curl's `--next` starts another request with a method and a body of its own, so each part is judged alone.
sub http_merge {
  my ($tool, @args) = @_;
  my @requests = ([]);
  for my $i (0 .. $#args) {
    if ($tool eq 'curl' && $args[$i] =~ $NEXT_REQUEST && !($i && $args[$i - 1] =~ $CURL_VALUE)) { push @requests, [] }
    else { push @{$requests[-1]}, $args[$i] }
  }
  for my $request (@requests) {
    my @merge = request_merge($tool, @$request);
    return @merge if @merge;
  }
  return;
}

# The same for one request.
sub request_merge {
  my ($tool, @args) = @_;
  my ($merge) = grep { $_ =~ $MERGE_PATH } @args;
  return ($KIND_HOST, path_request($merge)) if defined $merge && http_method($tool, @args) !~ $READ_METHOD;
  return unless grep { $_ =~ $GRAPHQL_URL || ($UNFILLED{$_} && /graphql/i) } @args;
  my ($text, $unseen) = http_body($tool, @args);
  return $unseen || $text =~ $MERGE_MUTATION ? ($KIND_HOST, $UNKNOWN) : ();
}

# True when ARGS hold `--help` or another option that merges nothing, as an option of its own; TAKES_VALUE matches the
# options whose next word is their value.
sub asks_help {
  my ($takes_value, @args) = @_;
  while (@args) {
    my $a = shift @args;
    return 0 if $a eq '--';
    return 1 if $NOT_MERGING{$a};
    shift @args if $a =~ $takes_value;
  }
  return 0;
}

# The merge the words of one command make, as (kind, request), or nothing.
sub merge_info {
  my ($script, @args) = @_;
  return unless defined $script;
  my $unread = $UNREADABLE_ARGS ? $UNKNOWN : undef;
  for my $own (own_merges()) {
    next unless starts_with([$script, @args], $own);
    my @rest = ($script, @args)[scalar(@$own) .. $#args + 1];
    # The options of the front door take their value here too: a commit after --expected-head is no request.
    return ($KIND_OWN, $unread // first_operand(\%FRONT_VALUES, @rest));
  }
  my $tool = base_name($script);
  if ($tool eq $AUTO_LAND) {
    return unless auto_land_merges(@args);
    return ($KIND_AUTO, '') unless $COLLECT;
    my ($now) = grep { $args[$_] eq $NOW } 0 .. $#args;
    return unless defined $now;
    return ($KIND_AUTO, $unread // $args[$now + 1] // '');
  }
  if ($tool =~ $CODE_HOST) {
    return unless @args && $args[0] eq $MERGE_VERB && !asks_help($FRONT_TAKES_VALUE, @args[1 .. $#args]);
    my $kind = $tool =~ /^\Q$FRONT_DOOR\E$/ ? $KIND_FRONT : $tool =~ /^\Q$DRIVER_PREFIX\E/ ? $KIND_DRIVER : $KIND_OWN;
    return ($kind, $unread // first_operand(\%FRONT_VALUES, @args[1 .. $#args]));
  }
  if ($tool eq 'git') { my @push = push_merge(@args) or return; return ($push[0], $unread // $push[1]) }
  return http_merge($tool, @args) if $HTTP_TOOLS{$tool};
  my $spec = $REQUEST_MERGE{$tool} or return;
  my (@pos, $method, $fields, $source);
  for (my $i = 0; $i < @args; $i++) {
    my $a = $args[$i];
    my $setter = $tool eq 'glab' && @pos >= 2 && $GLAB_SETTERS{$pos[1]};
    $fields = 1 if $a =~ $FIELD_FLAG;
    if ($setter && $a =~ $SOURCE_BRANCH) { $source = $1 // $args[++$i] // '' }
    elsif ($a =~ /^(?:-X|--method=)(.+)$/s) { $method = $1 }
    elsif ($HOST_VALUES{$a} || ($setter && $GLAB_SETTER_VALUES{$a})) { my $v = $args[++$i] // ''; $method = $v if $a eq '-X' || $a eq '--method' }
    elsif ($a !~ /^-/) { push @pos, $a }
  }
  return unless @pos >= 2;
  if ($pos[0] eq 'api') {
    if ($pos[1] eq $GRAPHQL) { return graphql_merges(@args) ? ($KIND_HOST, $UNKNOWN) : () }
    return unless $pos[1] =~ $MERGE_PATH && uc($method // ($fields ? 'POST' : 'GET')) ne 'GET';
    return ($KIND_HOST, path_request($pos[1]));
  }
  my $setter = $tool eq 'glab' && $GLAB_SETTERS{$pos[1]};
  return unless $pos[0] eq $spec->{group} && !asks_help($TAKES_VALUE{$setter ? 'glab_set' : $tool}, @args);
  if ($setter) {
    return unless grep { $_ =~ $AUTO_MERGE_FLAG } @args;
    return ($KIND_HOST, $unread // ($pos[1] eq $GLAB_UPDATE ? $pos[2] : $source) // '');
  }
  return unless $spec->{verbs}{$pos[1]};
  return ($KIND_HOST, $unread // $pos[2] // '');
}

# The repository a `gh`, `glab` or API merge names besides its request (OWNER/REPO, or a URL as written): empty for the
# folder's own, ? for one that cannot be read. A link to the request names its repository itself, which merge-word reads.
sub named_repo {
  my ($script, @args) = @_;
  return $UNKNOWN if ($ENV{MW_CMD} // '') =~ $REPO_VARIABLE;
  if ($REQUEST_MERGE{base_name($script)} || base_name($script) eq $FRONT_DOOR) {
    for my $i (0 .. $#args) {
      return $1 if $args[$i] =~ $REPO_ATTACHED;
      return $args[$i + 1] // $UNKNOWN if $args[$i] =~ $REPO_FLAG;
    }
  }
  for (@args) {
    return $1 if $_ =~ $API_REPO;
    if ($_ =~ $API_PROJECT) { (my $project = $1) =~ s{%2F}{/}gi; return $project =~ m{/} ? $project : $UNKNOWN }
  }
  return '';
}

# A host command that publishes a tag: a release made or edited with gh or glab, or a write of a release or tag through
# the host's API. A release of a tag that is already on the host publishes none: `gh release create --verify-tag`, or
# `gh release edit --tag TAG --verify-tag` (gh checks an edit's tag only when --tag names it).
my %HOSTS = map { $_ => 1 } qw(gh glab);
my $RELEASE_GROUP = 'release';
my %RELEASE_WRITES = map { $_ => 1 } qw(create new edit);
my $RELEASE_EDIT = 'edit';
# The options that take the next word, each tool's own: the same letter is read differently by gh and glab.
my %RELEASE_VALUES = (
  gh   => {map { $_ => 1 } qw(-n --notes -F --notes-file -t --title -R --repo --discussion-category --notes-start-tag)},
  glab => {map { $_ => 1 } qw(-n --name -N --notes -F --notes-file -m --milestone -a --assets-links -D --released-at -R --repo
    -T --tag-message --package-name --experimental-notes-text-or-file)});
my $VERIFY_FLAG = qr/^--verify-tag(?:=(.*))?$/s;
my %TRUE_VALUES = map { $_ => 1 } qw(1 t T true TRUE True);
my $HELP_SWITCH = qr/^--help(?:=(.*))?$/s;
my $ELSEWHERE_FLAG = qr/^(?:--target|--ref|-r)(?:=|$)/;
# glab's -r joined to other letters or to its value: (the letters before it, the value).
my $JOINED_REF = qr/^-([A-Za-z]*?)r(.*)$/s;
# What the shell may still expand a word by.
my $EXPANSION = qr/[\$`*?{\[]/;
my $RETAG_FLAG = '--tag';
my $TAG_RELEASE = 'release';
my $TAG_API = 'api';
my $TAG_GLAB = 'glab';   # a release by glab, which has no --verify-tag
my $TAG_ELSEWHERE = 'elsewhere';
my $TAG_VERIFIED = 'verified';
my $TAG_EDIT = 'edit';   # a gh edit that --tag with --verify-tag would let through
my $TAG_UNVERIFIED = 'unverified';   # gh would make a missing tag on the host's default branch
my $GH = 'gh';
my $API_TAG_PATH = qr{(?:^|/)(?:repos/[^/]+/[^/]+/(?:releases|git/refs|git/tags)|projects/[^/]+/(?:releases|repository/tags))(?=[/?]|$)};
my $BRANCH_REF = qr{refs/heads\b};
my $TAG_REF = qr{refs/tags\b};
my $REFS_PATH = qr{/git/refs(?=[/?]|$)};
my $REF_MUTATION = qr/\b(?:createRef|updateRefs?|deleteRef|createRelease|updateRelease)\b/;

sub tagged { push @TAGGED, [$_[0], $_[1], $_[2] // '', $DIR // $UNKNOWN, $_[3] // ''] }

# True when option A of a release command takes the next word. In joined short options (`-dn`) the first one that takes a
# value ends the word: what follows it there is its value.
sub takes_next {
  my ($tool, $a) = @_;
  return 1 if $RELEASE_VALUES{$tool}{$a};
  return 0 unless $a =~ /^-([A-Za-z]+)$/;
  my @letters = split //, $1;
  while (defined(my $letter = shift @letters)) { return !@letters if $RELEASE_VALUES{$tool}{"-$letter"} }
  return 0;
}

# True when the command writes WORD only in quotes, so the shell expands no pattern or brace in it.
sub written_quoted {
  my ($word) = @_;
  my $cmd = $ENV{MW_CMD};
  return 0 unless index($cmd, "'$word'") >= 0 || index($cmd, qq("$word")) >= 0;
  return $cmd !~ /(?<![^\s;&|()<>])\Q$word\E(?![^\s;&|()<>])/;
}

# True when WORD may become an option once the shell has expanded it, so it can undo a --verify-tag before it. A backtick
# leaves its word empty.
sub may_bring_options {
  my ($word) = @_;
  return $UNREADABLE_ARGS if $word eq '';
  return 0 unless $word =~ /^$EXPANSION/ || ($word =~ /^-/ && $word =~ $EXPANSION);
  return $word =~ /[\$`]/ || !written_quoted($word);
}

# True when glab reads option A as --ref with more joined to it.
sub joins_ref {
  my ($tool, $a) = @_;
  return () unless $tool eq $TAG_GLAB && $a =~ $JOINED_REF;
  my ($before, $value) = ($1, $2);
  return () if grep { $RELEASE_VALUES{$tool}{"-$_"} } split //, $before;
  return (1, $value eq '');
}

# The release command of `gh` or `glab` with words POS (the positional ones) and ARGS.
sub release_tag {
  my ($tool, @args) = @_;
  my (@pos, $verify, $elsewhere, $retag, $help);
  for (my $i = 0; $i < @args; $i++) {
    my $a = $args[$i];
    if ($a eq '--') { push @pos, @args[$i + 1 .. $#args]; last }
    $verify = 0 if may_bring_options($a);
    if ($a =~ $HELP_SWITCH) { $help = !defined $1 || $TRUE_VALUES{$1} }
    elsif ($a =~ $VERIFY_FLAG) { $verify = $tool eq $GH && (!defined $1 || $TRUE_VALUES{$1}) }
    elsif ($a =~ $ELSEWHERE_FLAG) { $elsewhere = 1; $i++ unless $a =~ /=/ }
    elsif (my ($joined, $next) = joins_ref($tool, $a)) { $elsewhere = 1; $i++ if $next }
    elsif ($a =~ /^\Q$RETAG_FLAG\E(?:=(.*))?$/s) { $retag = $1 // $args[++$i] // '' }
    elsif (takes_next($tool, $a)) { $i++ }
    elsif ($a !~ /^-/) { push @pos, $a }
  }
  return () if $help;
  return () unless @pos >= 2 && $pos[0] eq $RELEASE_GROUP && $RELEASE_WRITES{$pos[1]};
  my $edit = $pos[1] eq $RELEASE_EDIT;
  # An empty --tag is none to gh, but a backtick's output leaves its word empty too.
  $retag = $UNREADABLE_ARGS ? $UNKNOWN : undef if defined $retag && $retag eq '';
  my $tag = $edit && defined $retag ? $retag : $pos[2] // '';
  $verify &&= !$edit || (defined $retag && $retag ne $UNKNOWN && $retag !~ $EXPANSION);
  # An edit of a release's text makes no tag; a new release, or a release moved to another tag, can.
  my $makes = $tool eq $GH && (!$edit || defined $retag);
  my $edits = $tool eq $GH && !$makes;
  return ($tag, $verify ? $TAG_VERIFIED : $elsewhere ? $TAG_ELSEWHERE : $makes ? $TAG_UNVERIFIED : $edits ? $TAG_EDIT : '');
}

sub tag_info {
  my ($script, @args) = @_;
  return unless defined $script;
  my $tool = base_name($script);
  my $writes = sub { my ($path, $text) = @_; return !($path =~ $REFS_PATH && ($path =~ $BRANCH_REF || ($text =~ $BRANCH_REF && $text !~ $TAG_REF))) };
  if ($HTTP_TOOLS{$tool}) {
    my ($path) = grep { $_ =~ $API_TAG_PATH } @args;
    return unless defined $path && http_method($tool, @args) !~ $READ_METHOD;
    my ($text) = http_body($tool, @args);
    tagged($TAG_API, '') if $writes->($path, $text);
    return;
  }
  return unless $HOSTS{$tool};
  my (@pos, $method, $fields);
  for (my $i = 0; $i < @args; $i++) {
    my $a = $args[$i];
    $fields = 1 if $a =~ $FIELD_FLAG;
    if ($a =~ /^(?:-X|--method=)(.+)$/s) { $method = $1 }
    elsif ($HOST_VALUES{$a}) { my $v = $args[++$i] // ''; $method = $v if $a eq '-X' || $a eq '--method' }
    elsif ($a !~ /^-/) { push @pos, $a }
  }
  if (@pos >= 2 && $pos[0] eq 'api') {
    my $sent = join("\n", sent_words(@args));
    if ($pos[1] eq $GRAPHQL) {
      tagged($TAG_API, '') if $sent =~ $REF_MUTATION && !($sent =~ $BRANCH_REF && $sent !~ $TAG_REF);
      return;
    }
    tagged($TAG_API, '') if $pos[1] =~ $API_TAG_PATH && uc($method // ($fields ? 'POST' : 'GET')) !~ $READ_METHOD && $writes->($pos[1], $sent);
    return;
  }
  my ($tag, $how) = release_tag($tool, @args);
  return unless defined $tag;
  $tag = $UNKNOWN if $tag eq '' || $tag =~ $EXPANSION || $UNREADABLE_ARGS;
  tagged($tool eq $GH ? $TAG_RELEASE : $TAG_GLAB, $tag, named_repo(@_), $how);
}

# True when the words of one command merge a pull or merge request. In merges mode it only records the merge.
sub merges_request {
  if ($TAGGING) { tag_info(@_); return 0 }
  my @info = merge_info(@_) or return 0;
  $info[1] = $UNKNOWN if $info[1] =~ /[\$`*?{\[]/;   # a word the shell would still expand
  return 1 unless $COLLECT;
  my ($script, @args) = @_;
  my $runs_in = $DIR // $UNKNOWN;
  if ($info[0] eq $KIND_AUTO) {
    my @projects = option_values($PROJECT_FLAG, @args);
    if (@projects) {
      my $named = $projects[-1];
      my $to = folder($named);
      require Cwd;
      $runs_in = $named =~ /[\$`]/ ? $UNKNOWN : defined $to && (work_tree($to) // '') eq (Cwd::realpath($to) // $to) ? $to : $BAD_PROJECT;
    }
  }
  push @FOUND, [@info, named_repo(@_), $runs_in, pin_of($info[0], @_)];
  return 0;
}

# True when the shell runs file FILE with arguments ARGS as a land command; in request mode, as a merge.
sub script_lands {
  my ($file, @args) = @_;
  return input_lands([tokens($1)], [], @args) if $file =~ $PROCESS_SUB;
  return merges_request($file, @args) if $REQUEST;
  return 1 if lands_script($file, @args);
  return 0 if asks_script_help($file, @args);
  for my $project (projects()) {
    my @adapter = command_words($project->{land});
    return 1 if @adapter && starts_with([$file, @args], \@adapter) && hit($project->{land});
  }
  return 0;
}

# The files the commands of TOKS pass on: every input redirection, and the operands of a file reader.
sub passed_files {
  my (@toks) = @_;
  my @files = map { $_->{v} } grep { $_->{t} eq 'in' } @toks;
  my $reading = 0;
  for my $t (@toks) {
    if ($t->{t} eq 'op') { $reading = 0 }
    elsif ($t->{t} ne 'w') { next }
    elsif ($FILE_READERS{base_name($t->{v})}) { $reading = 1 }
    elsif ($reading && $t->{v} !~ /^-/) { push @files, $t->{v} }
  }
  return @files;
}

# True when a shell that reads its commands from the output of the tokens FED, or from the files FILES, lands. ARGS are
# the arguments the script gets.
sub input_lands {
  my ($fed, $files, @args) = @_;
  return 1 if grep { script_lands($_, @args) } @$files, passed_files(@$fed);
  my @bodies = (fed_text(@$fed), join(' ', map { $_->{v} } grep { $_->{t} eq 'w' && $_->{v} !~ /^(?:echo|printf|-.*|%.*)$/ } @$fed));
  return scalar grep { runs_apart($_) } @bodies;
}

# True when the string a shell is given (-c, eval) runs a land command, or is the whole content of a file that is one.
sub string_lands {
  my ($text) = @_;
  return script_lands($1) if $text =~ $WHOLE_FILE_SUB;
  return runs_land($text);
}

# True when shell text TEXT runs a land command; in request mode, when it merges a request. A `cd` in it moves $DIR.
sub runs_land {
  my ($text) = @_;
  my @cmd;
  my @fed;     # the earlier commands of this pipeline, whose text a shell at its end reads
  my @outer;   # the folders around the open subshells
  my ($piped, $or, $and) = (0, 0, 0);
  my $depth = 0;   # the compound commands open around the one being read
  for my $t (tokens($text), {t => 'op', v => ''}) {
    if ($t->{t} ne 'op') { push @cmd, $t; next }
    my $op = $t->{v};
    my $pipe = $op eq '|' || $op eq '|&';
    if (@cmd) {
      my $before = $DIR;
      $depth = compound_depth($depth, map { $_->{v} } grep { $_->{t} eq 'w' } @cmd);
      {
        local $MOVED;
        {
          local $DIR = $DIR;
          local $AFTER_OR = $or;
          local $AFTER_AND = $AFTER_AND || $and;
          local $UNSURE = $UNSURE || $depth || $piped || $pipe || $op eq $BACKGROUND;
          return 1 if command_lands(\@fed, @cmd);
        }
        $DIR = $MOVED->[0] if $MOVED;
      }
      # A command of a pipeline, or a background one, runs in a subshell: its `cd` is gone after it.
      $DIR = $before if $piped || $pipe || $op eq '&';
    }
    if ($op eq '(') { push @outer, [$DIR, {%VARS}] }
    elsif ($op eq ')' && @outer) { my $was = pop @outer; $DIR = $was->[0]; %VARS = %{$was->[1]} }
    # A newline may stand between an operator and its command.
    if (@cmd || $op ne "\n") {
      ($piped, $or, $and) = ($pipe, $op eq '||', $op eq '&&');
      end_chain($op eq $BACKGROUND) if $CHAIN_ENDS{$op};
    }
    if ($pipe) { push @fed, @cmd, $t } else { @fed = () }
    @cmd = ();
  }
  return 0;
}

# How many compound commands are open after the words WORDS of one command, DEPTH being those open before it.
sub compound_depth {
  my ($depth, @words) = @_;
  while (@words) {
    my $word = shift @words;
    if ($word eq 'function') { shift @words }
    elsif ($OPENERS{$word}) { $depth++; last if $NAMING_OPENERS{$word} }
    elsif ($CLOSERS{$word}) { $depth-- if $depth }
    elsif (!$KEYWORDS{$word}) { last }
  }
  return $depth;
}

# Ends a && chain: a variable set in a link that may have been skipped is unknown now, and after `&` every one of it.
sub end_chain {
  my ($background) = @_;
  delete @VARS{map { $_->[0] } grep { $background || $_->[1] } @PENDING};
  @PENDING = ();
}

# Keeps VALUE as that of variable NAME, or forgets NAME where the reader cannot tell that it is set.
sub set_variable {
  my ($name, $value, $skippable) = @_;
  if (!defined $value || $skippable || $UNSURE) { delete $VARS{$name}; return }
  $VARS{$name} = $value;
  push @PENDING, [$name, $AFTER_AND];
}

# The same for text that another shell runs: its `cd`s and variables stay in it.
sub runs_apart {
  local $DIR = $DIR;
  local %VARS = %VARS;
  local ($AFTER_AND, $UNSURE, @PENDING) = (0, 0);
  return runs_land(@_);
}

# The heredoc and here-string texts among TOKS.
sub fed_text { return map { $_->{t} eq 'hd' ? $_->{body} : $_->{v} } grep { $_->{t} eq 'hd' || $_->{t} eq 'hs' } @_ }

# What `$(cat <<'X' ... X)` gives, SUB being the text inside `$( )`: the heredoc, when bash takes it as written; else undef.
sub heredoc_text {
  my ($sub) = @_;
  my @tok = tokens($sub);
  my @words = grep { $_->{t} eq 'w' } @tok;
  my @docs = grep { $_->{t} eq 'hd' } @tok;
  return undef unless @words == 1 && $words[0]{v} eq 'cat' && @docs == 1 && !grep { $_->{t} =~ /^(?:sub|hs|in)$/ } @tok;
  return undef unless $docs[0]{literal} || $docs[0]{body} !~ /[\$`]/;
  (my $body = $docs[0]{body}) =~ s/\n+\z//;
  return $body;
}

# The text of word token T with the variables of this command line and its heredocs (DOCS, each `$( )` to its text) filled
# in, and 1 when part of it is still unknown.
sub filled {
  my ($t, $docs) = @_;
  my $text = $t->{v};
  return ($text, 0) unless $t->{x};
  my $unknown = 0;
  my $written = join('', map { quotemeta($_) . '|' } sort { length $b <=> length $a } keys %$docs);
  $text =~ s{($written\$\{(\w+)\}|\$(\w+)|[\$`])}{
    my ($all, $name) = ($1, $2 // $3);
    exists $docs->{$all} ? $docs->{$all} : defined $name && exists $VARS{$name} ? $VARS{$name} : do { $unknown = 1; $all }
  }ge;
  return ($text, $unknown);
}

# Keeps what a command tells about the variables after it: an assignment on its own, `for`, `read` and `unset`.
sub note_variables {
  my ($docs, @toks) = @_;
  my @words = grep { $_->{t} eq 'w' } @toks;
  # An assignment that may be skipped (`||`, then, else, do) leaves the value unknown.
  my $skippable = $AFTER_OR || (@words && $CONDITIONAL{$words[0]{v}});
  shift @words while @words && $KEYWORDS{$words[0]{v}};
  return unless @words;
  my @set = @words;
  if ($ASSIGNERS{$set[0]{v}}) { @set = grep { $_->{v} =~ $ASSIGNMENT } @set }
  if (@set && !grep { $_->{v} !~ $ASSIGNMENT } @set) {
    for my $t (@set) {
      my ($text, $unknown) = filled($t, $docs);
      $text =~ /^([A-Za-z_][A-Za-z0-9_]*)(\+?)=(.*)$/s or next;
      my ($name, $add, $value) = ($1, $2, $3);
      $value =~ s{^~(?=/|$)}{$home};
      $value = undef if $unknown || ($add && !exists $VARS{$name});
      set_variable($name, defined $value && $add ? $VARS{$name} . $value : $value, $skippable);
    }
    return;
  }
  my @w = map { $_->{v} } @words;
  shift @w while @w && $w[0] =~ $ASSIGNMENT;
  return unless @w;
  my $verb = shift @w;
  if ($verb eq 'for' && @w) { delete $VARS{$w[0]} }
  elsif ($verb eq 'unset') { delete @VARS{@w} }
  elsif ($verb eq 'printf' && @w && $w[0] =~ /^-v(.*)$/s) { delete $VARS{$1 ne '' ? $1 : $w[1] // ''} }
  elsif ($verb eq 'read') {
    my @names;
    while (@w) {
      my $word = shift @w;
      if ($word =~ /^-/) { shift @w if $word =~ $READ_VALUES }
      else { push @names, $word }
    }
    delete @VARS{@names};
    my @read = grep { $_->{t} eq 'hd' } @toks;
    set_variable($names[0], $read[0]{body} =~ s/\n+\z//r, $skippable)
      if @names && @read == 1 && ($read[0]{literal} || $read[0]{body} !~ /[\$`]/);
  }
}

# The words of one command as the shell would run them: the variables of this text filled in and split as bash splits an
# unquoted one, and its alias replaced by what it stands for. A command that sets a variable or an alias is noted for the
# commands after it. %UNFILLED gets the words that still hold something unknown.
sub known_words {
  my (@toks) = @_;
  my %docs;
  for (grep { $_->{t} eq 'sub' } @toks) { my $text = heredoc_text($_->{v}); $docs{"\$($_->{v})"} = $text if defined $text }
  note_variables(\%docs, @toks);
  my @w;
  for my $t (grep { $_->{t} eq 'w' } @toks) {
    my ($text, $unknown) = filled($t, \%docs);
    # Bash splits no assignment.
    my @parts = $t->{bare} && $text ne $t->{v} && $t->{v} !~ $ASSIGNMENT ? split(' ', $text) : ($text);
    push @w, @parts;
    if ($unknown) { $UNFILLED{$_} = 1 for @parts }
  }
  if (@w && $w[0] eq $ALIAS) {
    for (@w[1 .. $#w]) { $ALIASES{$1} = [bare_words($2)] if /^([A-Za-z0-9_.!%@,-]+)=(.*)$/s }
  }
  my $i = 0;
  $i++ while $i < @w && ($w[$i] =~ $ASSIGNMENT || $KEYWORDS{$w[$i]});
  splice @w, $i, 1, @{$ALIASES{$w[$i]}} if $i < @w && $ALIASES{$w[$i]};
  return @w;
}

# True when a command of program NAME with ARGS can change what is checked out, or where a branch points.
sub rewrites {
  my ($name, @args) = @_;
  if ($name eq 'git') {
    while (@args && $args[0] =~ /^-/) { shift @args if $GIT_VALUES{shift @args} }
    return $REWRITERS{$args[0] // ''} ? 1 : 0;
  }
  return $REQUEST_MERGE{$name} && grep({ $_ eq $CHECKOUT } @args) ? 1 : 0;
}

# True when a command whose program cannot be told shows a merge or a landing in the rest of it.
sub unknown_program {
  my (@args) = @_;
  # `$X -c 'gh pr merge 1'`
  return 1 if @args > 1 && $args[0] =~ /^-[A-Za-z]*c$/ && string_lands($args[1]);
  my $now = grep { $_ eq $NOW } @args;
  my $project = grep { $_ eq $PROJECT_FLAG || /^\Q$PROJECT_FLAG\E=/ } @args;
  if (!$REQUEST) {
    return 0 unless ($now && $project) || ((grep { $_ =~ $LANDING_FLAG } @args) && !grep { $_ eq $NO_LAND } @args);
    return hit('');
  }
  my $front = @args && $args[0] eq $MERGE_VERB && grep { $_ =~ $FRONT_MERGE_ARG } @args[1 .. $#args];
  return 0 unless $front || ($now && $project) || grep { my @info = merge_info($_, @args); @info } @MERGING_PROGRAMS;
  return 0 if $TAGGING;
  return 1 unless $COLLECT;
  my @commits = (option_values('--match-head-commit', @args), option_values('--sha', @args));
  my $pin = $front ? pin_of($KIND_FRONT, $FRONT_DOOR, @args) : @commits ? pin_shas('gh', @commits)
    : (grep { $_ eq 'api' } @args) ? api_pin((grep { $_ =~ $MERGE_PATH } @args)[0] // $GRAPHQL, @args) : $PIN_NONE . 'gh';
  push @FOUND, [$KIND_HOST, $UNKNOWN, $UNKNOWN, $DIR // $UNKNOWN, $pin];
  return 0;
}

# True when, with no folder to run in, a command reads as a landing: the project's own land command cannot be read.
sub names_land {
  my ($script, @args) = @_;
  my $base = base_name($script);
  return $RUNNERS{$base} ? scalar(grep { $_ =~ $LAND_TARGET } @args) : $base =~ $LAND_NAME;
}

sub command_lands {
  my ($fed, @toks) = @_;
  for (grep { $_->{t} eq 'sub' } @toks) { return 1 if runs_apart($_->{v}) }
  my @bodies = fed_text(@toks);
  local %UNFILLED;
  local @STDIN_FROM = ($fed, @toks);
  my @w = known_words(@toks);
  local $UNREADABLE_ARGS = (grep { $_->{t} eq 'sub' } @toks) || (grep { base_name($_) eq $XARGS } @w) ? 1 : 0;
  local $XARGS_ARGS = (grep { base_name($_) eq $XARGS } @w) ? 1 : 0;
  $DIR = undef if grep { $_ =~ $REPOINTS } @w;
  my $skippable = $AFTER_OR || (@w && $CONDITIONAL{$w[0]});
  $MOVED = [undef] if @w && $ASSIGNERS{$w[0]} && grep { $_ =~ $REPOINTS } @w;
  my $wrapped = 0;
  while (@w) {
    if ($w[0] =~ $ASSIGNMENT || $KEYWORDS{$w[0]}) { shift @w; next }
    if ($w[0] eq 'function') { splice @w, 0, 2; next }
    return 1 if !$REQUEST && is_land_string(@w);
    my $wrapper = wrapper_of(@w) or last;
    $wrapped = 1 unless $SAME_SHELL{base_name($w[0])};
    return 0 if $wrapper->{nothing};
    $DIR = folder($wrapper->{dir}) if defined $wrapper->{dir};
    return runs_apart($wrapper->{string}) if defined $wrapper->{string};
    splice @w, 0, $wrapper->{used};
  }
  my @in = map { $_->{v} } grep { $_->{t} eq 'in' } @toks;
  return 0 unless @w;
  my ($script, @args) = @w;
  my $name = $script =~ $SHELL_VARIABLE ? $ASSUMED_SHELL : base_name($script);
  if (!$wrapped && $MOVERS{$script}) {
    my $to = move($script, @args);
    if ($skippable) {
      # Where it goes is unsure, but that project's own strings are still looked for.
      project_of($to) if $FOLDERS && defined $to;
      $to = undef;
    }
    $MOVED = [$to];
    return 0;
  }
  if ($name eq 'eval') {
    my $landed = string_lands(join ' ', @args);
    $MOVED = [$DIR] unless $wrapped;
    return $landed;
  }
  return 1 if $script =~ $PROCESS_SUB && script_lands($script, @args);
  # `source /dev/stdin` reads commands as a shell does.
  return input_lands([@$fed, grep { $_->{t} ne 'w' } @toks], \@in, @args) if $STDIN_PATHS{$script};
  if (my $flag = $CODE_FLAGS{$name}) {
    for my $i (0 .. $#args - 1) {
      next unless $args[$i] =~ $flag;
      my $code = $args[$i + 1];
      while ($code =~ /$SHELL_CALL/g) { my $line = $2; return 1 if runs_apart($line) }
    }
  }
  if ($SHELLS{$name}) {
    local %VARS = %VARS;
    my ($string, $stdin, $noexec);
    while (@args && $args[0] =~ /^[-+]./) {
      my $o = shift @args;
      # `bash -n` reads its commands and runs none.
      if ($o =~ /^([-+])[A-Za-z]*n[A-Za-z]*$/) { $noexec = $1 eq '-' }
      $noexec = $1 eq '-' if $o =~ /^([-+])[A-Za-z]*o$/ && @args && $args[0] eq 'noexec';
      $string = 1 if $o =~ /^-[A-Za-z]*c[A-Za-z]*$/;
      $stdin = 1 if $o =~ /^-[A-Za-z]*s[A-Za-z]*$/;
      shift @args if $o =~ /^[-+][A-Za-z]*[oO]$/ && @args;
      last if $o eq '--' && $stdin;   # what follows are the fed script's own arguments, --now among them
    }
    return 0 if $noexec;
    return @args ? string_lands($args[0]) : 0 if $string;
    if (@args && !$stdin) {
      return script_lands(@args) unless $STDIN_PATHS{$args[0]};
      shift @args;
    }
    # The shell reads its commands from its input: a heredoc, a file, or what the commands before it pipe into it.
    return 1 if grep { runs_apart($_) } @bodies;
    return input_lands($fed, \@in, @args);
  }
  $REWRITTEN = 1 if rewrites($name, @args);
  # A backtick leaves its word empty.
  return unknown_program(@args) if $script eq '' || $name =~ $UNKNOWN_PROGRAM;
  return merges_request($script, @args) if $REQUEST;
  return lands_script($script, @args) || ($GONE && !defined $DIR && names_land($script, @args) && hit(''));
}

# The folder the command line runs its one command in, when the line is only literal `cd`s and that command and the command
# is a host's own tool (gh, glab, or git that stays in its folder), as the first word shows; else ?.
sub request_folder {
  my ($at, $words) = plain_run($ENV{MW_CMD} // '', hook_folder(), $home, '') or return $UNKNOWN;
  my @w = map { $_->{v} } @$words;
  shift @w if @w && $w[0] eq 'command';
  return $UNKNOWN unless @w && defined $at;
  my $tool = base_name($w[0]);
  return $at if $REQUEST_MERGE{$tool} || ($tool eq 'git' && !grep { $_ =~ $GIT_ELSEWHERE } @w);
  return $UNKNOWN;
}

sub hook_folder { return length($ENV{MW_CWD} // '') ? $ENV{MW_CWD} : undef }

# The line `alone` prints, or nothing.
sub alone {
  my ($at, $words) = plain_run($ENV{MW_CMD} // '', hook_folder(), $home, $land) or return;
  $at //= $UNKNOWN;
  my @w = @$words;
  my ($tool, @flags);
  if ($w[0]{opaque}) { $tool = $LAND_SCRIPT; shift @w }
  else {
    shift @w if !$w[0]{var} && $SHELLS{$w[0]{v}};
    return unless @w && $w[0]{v} !~ /^-/;
    $tool = base_name(shift(@w)->{v});
  }
  my $flags = $FLAGS{$tool} or return;
  return if grep { $_->{var} } @w;
  my @args = map { $_->{v} } @w;
  my $opaque = $words->[0]{opaque};
  my %targets = map { $_ => 1 } split ' ', $ENV{MW_TARGETS} // '';
  my ($cr, $targets, @ids) = ('', 0);
  while (@args) {
    my $a = shift @args;
    my $value;
    if ($a =~ /^\Q$ITEM\E=(.*)$/s && $flags->{$ITEM}) { ($a, $value) = ($ITEM, $1) }
    elsif (defined $flags->{$a}) { $value = shift @args if $flags->{$a} }
    elsif ($a =~ /^-/) { return }
    elsif ($opaque && $a =~ /^#?$ID$/) { push @ids, $a =~ s/^#//r; next }
    elsif ($tool eq $CATCH_UP && !$targets++) {
      # The target: a long-lived branch, or a branch whose item the owner named.
      push @ids, $a =~ m{^[a-z]+/($ID)(?=-)} ? $1 : $UNKNOWN unless $targets{$a};
      next;
    }
    else { return }
    if ($a eq $ITEM) {
      $value = ($value // '') =~ s/^#//r;
      push @ids, $value =~ /^[A-Za-z0-9._-]+$/ ? $value : $UNKNOWN;
    }
    elsif ($a eq $NOW) { $cr = ($value // '') =~ m{^[#!]?[A-Za-z0-9._:/-]+$} ? $value : $UNKNOWN }
  }
  return if $tool eq $AUTO_LAND && $cr eq '';
  return join("\x1f", $tool eq $AUTO_LAND ? $KIND_AUTO : $KIND_LAND, $at, $cr, @ids);
}

if ($TAGGING) {
  runs_land($ENV{MW_CMD} // '');
  my %seen;
  print join($UNIT_SEP, @$_), "\n" for grep { !$seen{join $UNIT_SEP, @$_}++ } @TAGGED;
  exit 0;
}
if ($COLLECT) {
  runs_land($ENV{MW_CMD} // '');
  exit 0 unless @FOUND;
  my ($at) = request_folder();
  my %seen;
  for (grep { !$seen{join $UNIT_SEP, @$_}++ } @FOUND) {
    my ($kind, $ref, $repo, $runs_in, $pin) = @$_;
    print join($UNIT_SEP, $kind, $ref, $at, $repo, $runs_in, $pin), "\n";
  }
  exit 0;
}
if ($LANDINGS) {
  runs_land($ENV{MW_CMD} // '');
  my %seen;
  print "$_\n" for grep { !$seen{$_}++ } map { join $UNIT_SEP, @$_ } @LANDS;
  exit 0;
}
if (($ENV{MW_MODE} // '') eq 'alone') {
  my $line = alone();
  exit 1 unless defined $line;
  print "$line\n";
  exit 0;
}
if ($DETECT) {
  runs_land($ENV{MW_CMD} // '');
  print join($UNIT_SEP, $HIT_MARK, @HIT), "\n" if @HIT;
  exit 0;
}
exit(runs_land($ENV{MW_CMD} // '') ? 0 : 1);
