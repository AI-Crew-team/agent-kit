#!/usr/bin/env perl
# Is a Bash command the project's full check? Shared by the check-guard hook, catch-up, test-first and check-changed.
# Usage: FC_CMD=TEXT FC_DIR=FOLDER perl full-check.pl dirs        the folders the command runs programs in, one per line
#        FC_CMD=TEXT FC_DIR=FOLDER FC_ROOT=TOP FC_FULL=JSON perl full-check.pl match
#   FC_FULL is the output of `check-pipeline refused`: one {"dir","run"} per line, each a shell text that is the
#   full check and the folder of the repository it runs in. FC_ROOT is the top folder (default: FC_DIR); what the command
#   runs outside it is left out.
#   match prints the first of them that the command runs, else nothing. A text of several commands is run when the command
#   holds them all, in any order and any folder of the repository. Options added anywhere, with their values, do not hide a
#   command. A test tool counts as the same run with any options and any spelling (`python -m pytest`, `npx vitest`, a tool by
#   its path) unless it runs only some of the tests (test-run.pl). A package script that is one command takes the same
#   filters and files. make, task, just, a script by its path, a package script of several commands and a program this file
#   does not know are the check whatever follows them, and make, task and just take several targets. `make` alone is not
#   `make dev`. {files} and {dirs} stand for what check-changed puts there.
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
require File::Spec->catfile($RealBin, 'test-run.pl') or die;

my $MODE_DIRS = 'dirs';
my $MAX_DEPTH = 8;
my %SHELLS = map { $_ => 1 } qw(bash sh zsh dash ksh);
my %KEYWORDS = map { $_ => 1 } ('if', 'then', 'else', 'elif', 'do', 'while', 'until', '!', '{', '}', 'fi', 'done', 'esac');
my %NOTHING = map { $_ => 1 } qw(cd pushd popd true : set export echo printf ls test [);
my %PACKAGE_TOOLS = map { $_ => 1 } qw(pnpm npm yarn bun);
my $PACKAGE_TOOL = 'package-script';
my %RUN_WORDS = map { $_ => 1 } qw(run run-script);
my $PACKAGE_VALUES = qr/^(?:-C|--dir|--cwd|--prefix|-F|--filter|-w|--workspace)$/;
my $WORKSPACE = qr/^(?:-F|--filter|-w|--workspace)(?:=(.*))?$/;
my %SCRIPT_TOOLS = map { $_ => 1 } qw(vitest jest mocha playwright);
my $EXEC_WORD = qr/^(?:exec|dlx|x)$/;
my %WHOLE = map { $_ => 1 } qw(make gmake task go-task just rake);   # a name runs the same thing whatever follows it
my $EXPLAINS = qr/^(?:--version|--help|-h|-n|--dry-run|--just-print|--dry|--list|--list-all|--summary)$/;
my %RUNNERS = map { $_ => 1 } $PACKAGE_TOOL, keys %WHOLE, qw(tox nox go cargo);   # their options only change how the same thing runs
my $FLAG = qr/^(?:--|-[xvqsl]+|-[A-Za-z]\d+|--(?:verbose|quiet|silent|run))$/;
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
    my $listed = @w && $w[0] =~ m{(?:^|/)xargs$} && $text =~ /\bgo list\b([^|;&]*)/ ? "\$(go list$1)" : undef;   # go list ... | xargs go test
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
    push @w, $listed if defined $listed && $name eq 'go';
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
    my $options = sub { while (@w && $w[0] =~ /^-/) { my $option = shift @w; shift @w if $option =~ $PACKAGE_VALUES && @w } };
    $options->();
    if (@w && $w[0] =~ $EXEC_WORD) { shift @w; $options->(); return @w ? plain($dir, $root, @w) : ($PACKAGE_TOOL) }
    shift @w if @w && $RUN_WORDS{$w[0]};
    $options->();
    return @w if @w && $SCRIPT_TOOLS{$w[0]};
    return ($PACKAGE_TOOL, @w);
  }
  if (my $option = $FOLDER_OPTION{$name}) {   # its folder is known already
    my @kept;
    while (@w) { my $word = shift @w; if ($word =~ $option) { shift @w unless defined $1; next } push @kept, $word unless $word =~ /^-C./ }
    @w = @kept;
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

# The text of NAME, a script of the package.json that DIR sees, or of the package WORKSPACE.
sub script_of {
  my ($name, $dir, $root, $workspace) = @_;
  my @files;
  if (defined $workspace) { (my $folder = $workspace) =~ s{^\./|[^\w./-]|/$}{}g; $folder =~ s{.*/}{}; @files = glob "'$root'/{$folder,*/$folder}/$PACKAGE_FILE" if length $folder }
  else { for (my $at = $dir; index("$at/", "$root/") == 0; $at =~ s{/[^/]*$}{}) { push @files, File::Spec->catfile($at, $PACKAGE_FILE) } }
  for my $file (@files) {
    open my $in, '<', $file or next;
    my $package = eval { JSON::PP->new->utf8->decode(join '', <$in>) };
    return ref $package eq 'HASH' && ref $package->{scripts} eq 'HASH' ? $package->{scripts}{$name} : undef;
  }
  return;
}

# Does a command (its folder, then its words) run the one command WANT?
sub runs {
  my ($have, $want, $root) = @_;
  my ($dir, @w) = @$have;
  my ($program, @h) = plain($dir, $root, @w);
  return 0 unless defined $program;
  my ($at, $first, @rest) = @$want;
  if (my ($tool, @asked) = test_tool($first, @rest)) {
    my ($same, @given) = test_tool($program, @h);
    return 0 unless defined $same && $same eq $tool;
    return 1 unless test_narrow($tool, $dir, $root, 0, @given);
    # The check itself names some tests: only the same words in the same folder are the check, and a filter is one of them.
    return 0 unless $dir eq $at;
    my $words = sub { my @all = @_; join ' ', map { $all[$_] } grep { $all[$_] !~ /^-/ || test_filter($tool, @all[$_, $_ + 1]) } 0 .. $#all };
    return length $words->(@asked) && $words->(@given) eq $words->(@asked) ? 1 : 0;
  }
  return 0 unless same_program($program, $first);
  $program = $first;
  my %given = map { $_ => 1 } @h;
  if ($RUNNERS{$program}) { @rest = @rest[grep { !($_ && $rest[$_] =~ /^\d+$/ && $rest[$_ - 1] =~ /^-/) } 0 .. $#rest] }
  else { for my $option (grep { /^-/ } @rest) { return 0 unless $given{$option} } }
  @rest = grep { !/^-/ } @rest;
  my ($bare, $name) = (!@rest, $rest[0]);
  my ($value, @loose, @extra) = (0);
  for my $word (@h) {
    if (@rest && $word eq $rest[0]) { shift @rest; $value = 0; next }
    my $option = $word =~ /^-/;
    return 0 if @rest && !$option && !$value && !$WHOLE{$program};   # make takes several targets
    push @extra, $word;
    push @loose, $word unless $value || $option;
    $value = $option && $word !~ /=/ && $word !~ $FLAG;
  }
  return 0 if @rest;
  if ($WHOLE{$program}) { return !(grep { $_ =~ $EXPLAINS } @h) && !($bare && grep { !/=/ } @loose) }
  return !($program !~ m{/} && grep { /^\{(?:files|dirs)\}$/ } @h) unless $program eq $PACKAGE_TOOL && defined $name;
  # A package script: what follows narrows it when it is one command.
  my $workspace;
  for my $i (1 .. $#w) { if ($w[$i] =~ $WORKSPACE) { $workspace = $1 // $w[$i + 1]; last } last if $w[$i] eq '--' }
  for (my $i = 0; $i < @extra; $i++) { if ($extra[$i] =~ $WORKSPACE) { splice @extra, $i, defined $1 ? 1 : 2; last } }
  my $script = script_of($name, $dir, $root, $workspace);
  return 1 if defined $script && $script =~ $SEVERAL;
  my $tool = defined $script && $script =~ /\b(jest|mocha|playwright|vitest)\b/ ? $1 : 'node';
  return !test_narrow($tool, $dir, $root, defined $workspace, @extra);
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
  my @want = map { my ($at, @w) = @$_; [$at, plain($at, $root, @w)] } grep { !$NOTHING{$_->[1]} } commands($full->{run}, folder($full->{dir} eq '' ? '.' : $full->{dir}, $root), 0);
  next unless @want;
  my $missing = grep { my $want = $_; !grep { runs($_, $want, $root) } @have } @want;
  next if $missing;
  (my $shown = $full->{run}) =~ s/\s+/ /g;
  utf8::encode($shown);
  print "$shown\n";
  last;
}
