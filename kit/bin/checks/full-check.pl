#!/usr/bin/env perl
# Is a Bash command the project's full check? Shared by the check-guard hook, catch-up, test-first and check-changed.
# Usage: FC_CMD=TEXT FC_DIR=FOLDER perl full-check.pl dirs        the folders the command runs programs in, one per line
#        FC_CMD=TEXT FC_DIR=FOLDER FC_ROOT=TOP FC_FULL=JSON perl full-check.pl match
#   FC_FULL is the output of `check-pipeline refused`: one {"dir","run"} per line, each a shell text that is the
#   full check and the folder of the repository it runs in. FC_ROOT is the top folder (default: FC_DIR); what the command
#   runs outside it is left out.
#   match prints the first of them that the command runs, else nothing. A text of several commands is run when the command
#   holds them all, in any order and any folder of the repository. Options added anywhere, with their values, do not hide a
#   command. An option of the text itself must be there, except for a runner (make, a package script, go, pytest and such),
#   where it only changes how the same thing runs. A command is a narrow run, and not that one, when one of these
#   follows: a test filter with a value (`-t` and the like for a package script, `-run` for go, `-k` for Python, a name for
#   cargo), a test file that exists (`a.spec.ts`, `test_a.py`, or a source file in a test folder), FILE::NAME, a folder
#   below another one seen from where it runs (`tests/login`, not `tests`), or {files} or {dirs}, for which check-changed puts what changed. More than three such
#   folders are no narrow run. Where the full check is `go test ./...`, so is `go test` with more than three packages, or with
#   `...` at the top or one folder below it (`./tests/...`, not `./tests/login/...`). FC_CHANGED=1 leaves the count out, for
#   folders that check-changed filled in. None of them narrows make,
#   task, just, a script by its path, a program this file does not know (but for {files} and {dirs}), or a package script that is itself several commands. `make` alone is not `make dev`.
#   Commands are read as bash reads them (../../hooks/push-guard/shell-reader.pl): only a word in command position counts,
#   so a mention in quotes, a heredoc or an argument is none. `pnpm run check`, `npm run check` and `pnpm -C web check`
#   are one command, and so are `bash scripts/x.sh` and `./scripts/x.sh`. A folder that only the running shell knows
#   (`cd "$DIR"`) is read as the folder before it.
# Limits: a script file that runs the check inside is not read. Name such a command under `check_pipeline.local`.
# Runs nothing.
use strict;
use warnings;
use Cwd ();
use File::Spec ();
use FindBin qw($RealBin);
use JSON::PP ();

our $home = $ENV{HOME} // '';
require File::Spec->catfile($RealBin, (File::Spec->updir) x 2, 'hooks', 'push-guard', 'shell-reader.pl') or die;

my $MODE_DIRS = 'dirs';
my $MAX_DEPTH = 8;
my %SHELLS = map { $_ => 1 } qw(bash sh zsh dash ksh);
my %KEYWORDS = map { $_ => 1 } ('if', 'then', 'else', 'elif', 'do', 'while', 'until', '!', '{', '}', 'fi', 'done', 'esac');
my %NOTHING = map { $_ => 1 } qw(cd pushd popd true : set export echo printf ls test [);
my %PACKAGE_TOOLS = map { $_ => 1 } qw(pnpm npm yarn bun);
my $PACKAGE_TOOL = 'package-script';
my %RUN_WORDS = map { $_ => 1 } qw(run run-script);
my $PACKAGE_VALUES = qr/^(?:-C|--dir|--cwd|--prefix|-F|--filter|-w|--workspace)$/;
my $SCRIPT_FILTER = qr/^(?:-t|--testNamePattern|--test-name-pattern|-g|--grep)(?:=(.*))?$/;
my %FILTERS = ((map { $_ => $SCRIPT_FILTER } $PACKAGE_TOOL, qw(npx bunx node vitest jest mocha playwright)), go => qr/^--?run(?:=(.*))?$/);
my $PYTHON = qr/^(?:python[0-9.]*|pytest|py\.test|uv|poetry|tox|nox)$/;
my %RUNNERS = map { $_ => 1 } $PACKAGE_TOOL, qw(make gmake task go-task just rake go cargo pytest py.test tox nox vitest jest mocha playwright npx bunx);
my %TEST_TOOLS = map { $_ => 1 } qw(node deno phpunit rspec mix dotnet swift ava tap bats);
my $GO_ALL = qr{^(?:all|(?:\./)?\.\.\.)$};
my $GO_WIDE = qr{^(?:\./)?(?:[^/.][^/]*/)?\.\.\.$|^all$|(?:^|/)\.\./.*\.\.\.$|^[^.][^/]*\.[^/]*/.*\.\.\.$};
my $NARROW_FOLDERS = 3;
my $PYTHON_FILTER = qr/^-k(?:=?(.+))?$/;
my %WHOLE = map { $_ => 1 } qw(make gmake task go-task just rake);   # a name runs the same thing whatever follows it
my $CARGO = 'cargo';
my $TEST_NAME = qr{(?:^|/)(?:test_[^/]*|[^/]*[._-](?:test|spec)\.[^/]*)$}i;
my $IN_TEST_FOLDER = qr{(?:^|/)(?:tests?|specs?|__tests__|e2e)/}i;
my $SETTINGS_FILE = qr{config|\.(?:ini|cfg|toml|json|ya?ml|lock)$}i;
# Options that take no value, so that the word after them stands for itself.
my $FLAG = qr/^(?:--|-[xvqsl]+|-[A-Za-z]\d+|-race|-short|-failfast|-json|-cover|-msan|-asan|--(?:verbose|quiet|silent|release|run|no-color|watchAll|coverage))$/;
my %FOLDER_OPTION = ((map { $_ => qr/^(?:-C|--dir|--cwd|--prefix)(?:=(.*))?$/ } qw(pnpm npm yarn bun)), (map { $_ => qr/^(?:-C|--directory)(?:=(.*))?$/ } qw(make gmake)),
  (map { $_ => qr/^(?:-d|--dir)(?:=(.*))?$/ } qw(task go-task)), just => qr/^(?:-d|--working-directory)(?:=(.*))?$/, go => qr/^-C(?:=(.*))?$/);
my $CHANGED_WORD = qr/^\{(?:files|dirs)\}$/;
my $SEVERAL = qr/[;&|\n]/;
my $PACKAGE_FILE = 'package.json';
my $SHELL_COMMAND = qr/^-[A-Za-z]*c[A-Za-z]*$/;
my $SHELL_VALUE = qr/^(?:[-+][A-Za-z]*[oO]|--rcfile|--init-file)$/;
my $TOP_FOLDER = qr/^\$\(git rev-parse --show-toplevel\)(?=\/|$)/;
my $HERE = qr/^\$(?:PWD|\{PWD\}|\(pwd\))(?=\/|$)/;
my $ASSIGNMENT = qr/^[A-Za-z_][A-Za-z0-9_]*\+?=/;

my $top_folder = $ENV{FC_ROOT};

# The folder PATH names, seen from DIR; symbolic links are followed when it exists.
sub folder {
  my ($path, $dir) = @_;
  my $full = File::Spec->rel2abs($path, $dir);
  return Cwd::realpath($full) // File::Spec->canonpath($full);
}

# Every simple command of TEXT run from DIR: [folder, word...].
sub commands {
  my ($text, $dir, $depth) = @_;
  return if $depth > $MAX_DEPTH;
  my (@found, @cmd, @outer);
  my $end = sub {
    my @t = @cmd; @cmd = ();
    push @found, commands($_->{v}, $dir, $depth + 1) for grep { $_->{t} eq 'sub' } @t;
    my @bodies = map { $_->{t} eq 'hd' ? $_->{body} : $_->{v} } grep { $_->{t} eq 'hd' || $_->{t} eq 'hs' } @t;
    my %unknown;
    my @w = map {
      my $v = $_->{v};
      if ($_->{x}) {
        my $known = $v =~ s{$HERE}{$dir} || (defined $top_folder && $v =~ s{$TOP_FOLDER}{$top_folder});
        $unknown{$v} = 1 unless $known && $v !~ /[\$`]/;
      }
      $v;
    } grep { $_->{t} eq 'w' } @t;
    my $at = $dir;
    while (@w) {
      if ($w[0] =~ $ASSIGNMENT || $KEYWORDS{$w[0]}) { shift @w; next }
      my $wrapper = wrapper_of(@w) or last;
      return if $wrapper->{nothing};
      $at = folder($wrapper->{dir}, $at) if defined $wrapper->{dir} && length $wrapper->{dir};
      if (defined $wrapper->{string}) { push @found, commands($wrapper->{string}, $at, $depth + 1); return }
      last unless $wrapper->{used};
      splice @w, 0, $wrapper->{used};
    }
    return unless @w;
    (my $name = $w[0]) =~ s{.*/}{};
    if ($name eq 'cd' || $name eq 'pushd') {
      my ($to) = grep { !/^-/ } @w[1 .. $#w];
      $dir = folder($to, $dir) if defined $to && !$unknown{$to};
      return;
    }
    if ($name eq 'eval') { push @found, commands(join(' ', @w[1 .. $#w]), $at, $depth + 1); return }
    if ($SHELLS{$name}) {
      my @args = @w[1 .. $#w];
      my $string = 0;
      while (@args && $args[0] =~ /^[-+]/) {
        my $option = shift @args;
        last if $option eq '--';
        $string = 1 if $option =~ $SHELL_COMMAND;
        shift @args if $option =~ $SHELL_VALUE;
      }
      if ($string) { push @found, commands($args[0], $at, $depth + 1) if @args; return }
      if (!@args) { push @found, commands($_, $at, $depth + 1) for @bodies; return }
      @w = @args;
      $w[0] = "./$w[0]" unless $w[0] =~ m{/};
    }
    if (my $option = $FOLDER_OPTION{$name}) {
      for my $i (1 .. $#w) {
        my $to = $w[$i] =~ $option ? $1 // $w[$i + 1] : $w[$i] =~ /^-C(.+)$/ ? $1 : next;
        $at = folder($to, $at) if defined $to && !$unknown{$to};
        last;
      }
    }
    push @found, [$at, @w];
  };
  for my $t (tokens($text)) {
    if ($t->{t} ne 'op') { push @cmd, $t; next }
    $end->();
    push @outer, $dir if $t->{v} eq '(';
    $dir = pop @outer if $t->{v} eq ')' && @outer;
  }
  $end->();
  return @found;
}

# The words of a command in one spelling, so that two ways to write it compare equal.
sub plain {
  my ($dir, $root, @w) = @_;
  (my $name = $w[0]) =~ s{.*/}{};
  if ($PACKAGE_TOOLS{$name}) {
    shift @w;
    while (@w && $w[0] =~ /^-/) { my $option = shift @w; shift @w if $option =~ $PACKAGE_VALUES && @w }
    shift @w if @w && $RUN_WORDS{$w[0]};
    return ($PACKAGE_TOOL, @w);
  }
  if ($w[0] =~ m{/}) { $w[0] = $w[0] =~ /\$/ ? $w[0] : './' . File::Spec->abs2rel(folder($w[0], $dir), $root) }
  return @w;
}

# Is HAVE the program WANT? A path that starts with something only the shell knows is compared by its end.
sub same_program {
  my ($have, $want) = @_;
  return 1 if $have eq $want;
  return 1 if $want !~ m{/} && $have =~ m{/\Q$want\E$};   # the same tool by its path
  return 0 unless $have =~ m{\$} && $have =~ m{[^/]*\$.*?[)\w\}]/([\w./-]+)$};
  my $end = $1;
  return $want =~ m{(?:^|/)\Q$end\E$};
}

# Is NAME, a script of the package.json that DIR sees, more than one command? What follows it then narrows the last one only.
sub several {
  my ($name, $dir, $root) = @_;
  while (1) {
    my $file = File::Spec->catfile($dir, $PACKAGE_FILE);
    if (open my $in, '<', $file) {
      my $package = eval { JSON::PP->new->utf8->decode(join '', <$in>) };
      my $script = ref $package eq 'HASH' && ref $package->{scripts} eq 'HASH' ? $package->{scripts}{$name} : undef;
      return defined $script && $script =~ $SEVERAL;
    }
    return 0 if $dir eq $root || $dir eq File::Spec->rootdir;
    $dir = File::Spec->catdir($dir, File::Spec->updir); $dir = Cwd::realpath($dir) // return 0;
  }
}

# Do these packages of `go test` come near to all of them?
sub wide_go {
  my (@packages) = @_;
  return 1 if grep { $_ =~ $GO_WIDE } @packages;
  return !$ENV{FC_CHANGED} && @packages > $NARROW_FOLDERS;
}

# Does a command (its folder, then its words) run the one command WANT?
sub runs {
  my ($have, $want, $root) = @_;
  my ($dir, @w) = @$have;
  my ($program, @h) = plain($dir, $root, @w);
  my ($first, @rest) = @$want;
  return 0 unless same_program($program, $first);
  $program = $first;
  my @packages = grep { !/^-/ } @rest;
  if ($program eq 'go' && @packages == 2 && $packages[0] eq 'test' && $packages[1] =~ $GO_ALL) {
    my ($value, @named) = (0);
    for my $i (0 .. $#h) {
      return 0 if $h[$i] =~ $FILTERS{go} && ($1 // $h[$i + 1] // '') =~ /\w/;
      push @named, $h[$i] unless $value || $h[$i] =~ /^-/;
      $value = $h[$i] =~ /^-/ && $h[$i] !~ /=/ && $h[$i] !~ $FLAG;
    }
    return 0 unless @named && shift(@named) eq 'test';
    return wide_go(@named);
  }
  my %given = map { $_ => 1 } @h;
  if ($RUNNERS{$program}) { @rest = @rest[grep { !($_ && $rest[$_] =~ /^\d+$/ && $rest[$_ - 1] =~ /^-/) } 0 .. $#rest] }
  else { for my $option (grep { /^-/ } @rest) { return 0 unless $given{$option} } }
  @rest = grep { !/^-/ } @rest;
  my ($bare, $name) = (!@rest, $rest[0]);
  my ($after_option, @extra) = (0);
  for my $i (0 .. $#h) {
    my $word = $h[$i];
    if (@rest && $word eq $rest[0]) { shift @rest; $after_option = 0; next }
    my $option = $word =~ /^-/;
    return 0 if @rest && !$option && !$after_option && !$WHOLE{$program};   # make takes several targets
    push @extra, [$i, $after_option];
    $after_option = $option && $word !~ /=/ && $word !~ $FLAG;
  }
  return 0 if @rest;
  if ($WHOLE{$program}) { return !($bare && grep { my ($i, $value) = @$_; !$value && $h[$i] !~ /^-|=/ } @extra) }
  return !($program !~ m{/} && grep { $_ =~ $CHANGED_WORD } @h) unless $RUNNERS{$program} || $TEST_TOOLS{$program} || $program =~ $PYTHON;
  return 1 if ($program eq $PACKAGE_TOOL && defined $name && several($name, $dir, $root));
  my $filter = $FILTERS{$program} // ($program =~ $PYTHON ? $PYTHON_FILTER : undef);
  my $folders = 0;
  for my $extra (@extra) {
    my ($i, $value) = @$extra;
    my $word = $h[$i];
    return 0 if $word =~ $CHANGED_WORD;
    return 0 if defined $filter && $word =~ $filter && ($1 // $h[$i + 1] // '') =~ /\w/;
    return 0 if $program eq $CARGO && !$value && $word =~ /^\w/;
    next if $word =~ /^-/;
    my $named = (my $path = $word) =~ s/::\w.*//s;
    my $full = folder($path, $dir);
    my $from = File::Spec->abs2rel($full, $dir);
    return 0 if -f $full && ($named || $path =~ $TEST_NAME || ($from =~ $IN_TEST_FOLDER && $from !~ $SETTINGS_FILE));
    $folders++ if !$value && -d $full && $from =~ m{/} && $from !~ m{^\.\.(?:/|$)};
  }
  return !($folders && ($ENV{FC_CHANGED} || $folders <= $NARROW_FOLDERS));
}

my ($cmd, $dir) = ($ENV{FC_CMD} // '', $ENV{FC_DIR} // Cwd::getcwd());
my @have = commands($cmd, folder($dir, $dir), 0);
if (($ARGV[0] // '') eq $MODE_DIRS) {
  my %seen;
  print "$_\n" for grep { !$seen{$_}++ } map { $_->[0] } @have;
  exit 0;
}
my $root = $ENV{FC_ROOT} // $dir;
$root = folder($root, $root);
@have = grep { $_->[0] eq $root || index($_->[0], "$root/") == 0 } @have;
my $json = JSON::PP->new->allow_nonref->utf8;
for my $line (split /\n/, $ENV{FC_FULL} // '') {
  my $full = $json->decode($line);
  my @want = map { my ($at, @w) = @$_; [plain($at, $root, @w)] } grep { !$NOTHING{$_->[1]} } commands($full->{run}, folder($full->{dir} eq '' ? '.' : $full->{dir}, $root), 0);
  next unless @want;
  my $missing = grep { my $want = $_; !grep { runs($_, $want, $root) } @have } @want;
  next if $missing;
  (my $shown = $full->{run}) =~ s/\s+/ /g;
  utf8::encode($shown);
  print "$shown\n";
  last;
}
