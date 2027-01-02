# Which test tool does a command run, and does it run only some of the tests? Loaded by full-check.pl, which reads the command.
# A run of the same tool as the full check is the full check unless something here narrows it:
#   - a filter with a value, a test file that exists (FILE::NAME and FILE:LINE too), or an option that only lists or explains;
#   - for go: at most three packages, `...` only below the second folder of the module;
#   - for the others: at most three folders that lie inside another one (`tests/login`, not `tests`);
#   - {files} or {dirs}, for which check-changed puts what changed. It sets FC_CHANGED=1 for folders it filled in: no count.
# A glob or a brace list counts as what it stands for.
use strict;
use warnings;
use Cwd ();
use File::Glob ();
use File::Spec ();

my $NARROW_FOLDERS = 3;
my $CHANGED_WORD = qr/^\{(?:files|dirs)\}$/;
my $TEST_NAME = qr{(?:^|/)(?:test_[^/]*|[^/]*[._-](?:test|spec)\.[^/]*|[^/]*Tests?\.[a-z]+)$};
my $IN_TEST_FOLDER = qr{(?:^|/)(?:tests?|specs?|__tests__|e2e)/}i;
my $SETTINGS_FILE = qr{config|\.(?:ini|cfg|toml|json|ya?ml|lock)$}i;
# Options that take no value, so that the word after them stands for itself.
my $FLAG = qr/^(?:--|-[xvqsl]+|-[A-Za-z]\d+|-race|-short|-failfast|-json|-cover|-msan|-asan|--(?:verbose|quiet|silent|release|run|watchAll|coverage|ui|headed|debug|bail|workspace|all|locked|offline|no-[a-z-]+))$/;
my $EXPLAINS = qr/^(?:--version|--help|-h|--collect-only|--co|--list|--list-tests|--listTests|--dry-run|-{1,2}list=?.*)$/;
my $SCRIPT_FILTER = qr/^(?:-t|--testNamePattern|--testPathPatterns?|--test-name-pattern|-g|--grep|--changed|--onlyChanged|--lastCommit)(?:=(.*))?$/;
my $ALONE = qr/^(?:--changed|--onlyChanged|--lastCommit|--lib|--doc|--lf|--last-failed|--only-failures|--failed|--last-failed)$/;   # filters without a value
my %FILTER = (
  (map { $_ => $SCRIPT_FILTER } qw(vitest jest mocha playwright node)),
  go => qr/^--?(?:run|list)(?:=(.*))?$/,
  pytest => qr/^-k(?:=?(.+))?$/,
  cargo => qr/^(?:-p|--package|--test|--bin|--example|--bench|-E|--lib|--doc)(?:=(.*))?$/,
  phpunit => qr/^--(?:filter|group|testsuite)(?:=(.*))?$/,
  rspec => qr/^(?:-e|--example|-E|--example-matches)(?:=(.*))?$/,
  dotnet => qr/^--filter(?:=(.*))?$/,
  mix => qr/^--only(?:=(.*))?$/,
);
my %VERB = (go => qr/^test$/, cargo => qr/^(?:test|t)$/, playwright => qr/^test$/, mix => qr/^test$/, dotnet => qr/^test$/);
my $VITEST_VERB = qr/^(?:run|watch|dev)$/;
my %BY_NAME = map { $_ => 1 } qw(vitest jest mocha playwright);   # a loose word is a filter on the file's path
my $PYTHON = qr/^python[0-9.]*$/;
my $MODULE_FILE = 'go.mod';

# test_tool(WORD...): the tool and its words without the verb, or nothing when the command runs no tests.
sub test_tool {
  my ($program, @w) = @_;
  (my $tool = $program) =~ s{.*/}{};
  if ($tool =~ $PYTHON) {
    my ($at) = grep { $w[$_] eq '-m' } 0 .. $#w;
    return unless defined $at && ($w[$at + 1] // '') =~ /^(?:pytest|py\.test)$/;
    return ('pytest', @w[$at + 2 .. $#w]);
  }
  $tool = 'pytest' if $tool eq 'py.test';
  if ($tool eq 'node') {
    return unless grep { $_ eq '--test' } @w;
    return ('node', grep { $_ ne '--test' } @w);
  }
  return unless $FILTER{$tool};
  if (my $verb = $VERB{$tool}) {
    my ($at) = grep { $w[$_] !~ /^[-+]/ } 0 .. $#w;
    if ($tool eq 'cargo' && defined $at && $w[$at] eq 'nextest' && ($w[$at + 1] // '') eq 'run') { splice @w, $at, 1 }
    elsif (!defined $at || $w[$at] !~ $verb) { return }
    splice @w, $at, 1;
  }
  @w = @w[1 .. $#w] if $tool eq 'vitest' && @w && $w[0] =~ $VITEST_VERB;
  return ($tool, @w);
}

sub under { my ($path, $top) = @_; return $path eq $top || index($path, "$top/") == 0 }

# The folder of the Go module that DIR is in, and the module's name.
sub module_of {
  my ($dir, $root) = @_;
  for (my $at = $dir; under($at, $root); $at =~ s{/[^/]*$}{}) {
    open my $in, '<', File::Spec->catfile($at, $MODULE_FILE) or next;
    while (my $line = <$in>) { return ($at, $1) if $line =~ /^module\s+"?([^\s"]+)/ }
    return ($at, '');
  }
  return ($root, '');
}

sub braces {   # braces WORD: the words that bash makes of a,b lists
  my ($word) = @_;
  return ($word) if $word =~ $CHANGED_WORD || $word !~ /^(.*?)\{([^{}]*,[^{}]*)\}(.*)$/s;
  my ($before, $list, $after) = ($1, $2, $3);
  return map { braces("$before$_$after") } split /,/, $list, -1;
}

sub narrow_go {
  my ($dir, $root, @named) = @_;
  my ($top, $module) = module_of($dir, $root);
  my $count = 0;
  for my $word (map { braces($_) } @named) {
    if ($word =~ /\bgo list\b(.*)/s) {   # $(go list PATTERN)
      for my $listed (grep { /\.\.\./ } split /[\s)|"']+/, $1) { return 0 unless narrow_go($dir, $root, $listed) }
      next;
    }
    return 0 if $word eq 'all';
    my $tree = $word =~ s{(^|/)\.\.\.$}{$1};
    return 0 if $word =~ /\.\.\./;
    if ($module ne '' && under($word =~ s{/$}{}r, $module)) { $word = './' . substr("$word/", length($module) + 1); $word = File::Spec->catfile($top, $word) }
    elsif ($word !~ m{^(?:\.{1,2}(?:/|$)|/|$)}) { return 0 if $tree; $count++; next }
    my $full = File::Spec->rel2abs($word eq '' ? '.' : $word, $dir);
    if ($full =~ /[*?\[]/) { return 0 if $tree; my @found = grep { -d } File::Glob::bsd_glob($full); return 0 unless @found; $count += @found; next }
    $full = Cwd::realpath($full) // File::Spec->canonpath($full);
    return 0 if $tree && File::Spec->abs2rel($full, $top) !~ m{[^/.][^/]*/};
    $count++;
  }
  return $ENV{FC_CHANGED} || $count <= $NARROW_FOLDERS;
}

# test_filter(TOOL, WORD, NEXT): does this word leave tests out by itself, or with the word after it as its value?
sub test_filter {
  my ($tool, $word, $next) = @_;
  return 1 if $word =~ $CHANGED_WORD || $word =~ $EXPLAINS || $word =~ $ALONE;
  return $word =~ $FILTER{$tool} && ($1 // $next // '') =~ /\w/;
}

# test_narrow(TOOL, DIR, ROOT, SEEN, WORD...): does this run only some of the tests? SEEN: a package manager picks the folder
# (`--filter web`), so a file of that name counts without a look.
sub test_narrow {
  my ($tool, $dir, $root, $seen, @w) = @_;
  my ($value, $folders, $wide, @named) = (0, 0, 0);
  for my $i (0 .. $#w) {
    my $word = $w[$i];
    return 1 if test_filter($tool, $word, $w[$i + 1]);
    last if $word eq '-args';
    if ($word =~ /^-/) { $value = $word !~ /=/ && $word !~ $FLAG; next }
    push @named, [$word, $value];
    $value = 0;
  }
  return narrow_go($dir, $root, map { $_->[0] } grep { !$_->[1] } @named) if $tool eq 'go';
  return !!grep { !$_->[1] && $_->[0] =~ /\w/ } @named if $tool eq 'cargo';
  for my $named (@named) {
    my ($raw, $is_value) = @$named;
    for my $word (braces($raw)) {
      my $part = $word =~ s/::\w.*//s || $word =~ s/(?::\d+)+$//;
      if ($word =~ /[*?\[]/) {   # a glob is as wide as the folder it looks in
        next if $is_value;
        return 1 if $part && -f File::Spec->rel2abs($word, $dir);
        (my $base = $word) =~ s{[^/]*[*?\[].*}{}s;
        $base =~ s{/$}{};
        if ($word !~ /\*\*/ && $base =~ m{[^/.][^/]*/+[^/.]}) { $folders++ } else { $wide = 1 }
        next;
      }
      my $full = Cwd::realpath(File::Spec->rel2abs($word, $dir)) // File::Spec->canonpath(File::Spec->rel2abs($word, $dir));
      my $from = File::Spec->abs2rel($full, $dir);
      my $a_test = $word =~ $TEST_NAME || ($from =~ $IN_TEST_FOLDER && $from =~ /\.\w+$/ && $from !~ $SETTINGS_FILE);
      return 1 if ($seen && $a_test && !$is_value) || (-f $full && ($part || $a_test));
      next if $is_value;
      if (-d $full) { if ($from =~ m{/} && $from !~ m{^\.\.(?:/|$)}) { $folders++ } else { $wide = 1 } }
      elsif (!-e $full && $BY_NAME{$tool} && $word =~ /\w/ && $word !~ $SETTINGS_FILE && $word !~ /[\$`]/) { return 1 }
    }
  }
  return !$wide && $folders && ($ENV{FC_CHANGED} || $folders <= $NARROW_FOLDERS);
}

1;
