#!/usr/bin/env perl
# Is a Bash command the project's full check? Shared by the check-guard hook, catch-up, test-first and check-changed.
# Usage: FC_CMD=TEXT FC_DIR=FOLDER perl full-check.pl dirs        the folders the command runs programs in, one per line
#        FC_CMD=TEXT FC_DIR=FOLDER FC_IN=ONE FC_FULL=JSON perl full-check.pl match
#   FC_FULL is the output of `check-pipeline refused`: one {"dir","run"} per line, each a shell text that is the
#   full check and the folder of the repository it runs in. FC_ROOT is the top folder (default: FC_DIR).
#   match prints the first of them that the command runs, else nothing. A text of several commands is run when the command
#   holds them all, in any order; a longer command line counts too, so options added to the check do not hide it. A text
#   of one command is a narrow run, and no match, when a file that exists or a test filter (-run, -t, --grep, -k) follows.
#   Commands are read as bash reads them (../../hooks/push-guard/shell-reader.pl): only a word in command position counts,
#   so a mention in quotes, a heredoc or an argument is none. `pnpm run check`, `npm run check` and `pnpm -C web check`
#   are one command, and so are `bash scripts/x.sh` and `./scripts/x.sh`. FC_IN looks only at what runs in that folder.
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
my $FILTERS = qr/^(?:-{1,2}run|-t|--testNamePattern|-g|--grep|-k)(?:=.*)?$/;
my $SHELL_COMMAND = qr/^-[A-Za-z]*c[A-Za-z]*$/;
my $ASSIGNMENT = qr/^[A-Za-z_][A-Za-z0-9_]*\+?=/;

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
    my @w = map { $_->{v} } grep { $_->{t} eq 'w' } @t;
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
      $dir = folder($to, $dir) if defined $to;
      return;
    }
    if ($name eq 'eval') { push @found, commands(join(' ', @w[1 .. $#w]), $at, $depth + 1); return }
    if ($SHELLS{$name}) {
      my @args = @w[1 .. $#w];
      while (@args && $args[0] =~ /^[-+]/) {
        my $option = shift @args;
        if ($option =~ $SHELL_COMMAND) { push @found, commands($args[0], $at, $depth + 1) if @args; return }
      }
      if (!@args) { push @found, commands($_, $at, $depth + 1) for @bodies; return }
      @w = @args;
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
  if ($w[0] =~ m{/}) { $w[0] = File::Spec->abs2rel(folder($w[0], $dir), $root) }
  return @w;
}

# Does a command (its folder, then its words) run the one command WANT? ALONE: WANT is the whole check.
sub runs {
  my ($have, $want, $root, $alone) = @_;
  my ($dir, @w) = @$have;
  my @h = plain($dir, $root, @w);
  return 0 if @h < @$want;
  for my $i (0 .. $#$want) {
    next if $h[$i] eq $want->[$i];
    return 0;
  }
  return 1 unless $alone;
  for my $extra (@h[@$want .. $#h]) { return 0 if $extra =~ $FILTERS || -f File::Spec->rel2abs($extra, $dir) }
  return 1;
}

my ($cmd, $dir) = ($ENV{FC_CMD} // '', $ENV{FC_DIR} // Cwd::getcwd());
my @have = commands($cmd, folder($dir, $dir), 0);
if (($ARGV[0] // '') eq $MODE_DIRS) {
  my %seen;
  print "$_\n" for grep { !$seen{$_}++ } map { $_->[0] } @have;
  exit 0;
}
my $in = $ENV{FC_IN};
@have = grep { $_->[0] eq $in } @have if defined $in;
my $root = $ENV{FC_ROOT} // $dir;
$root = folder($root, $root);
my $json = JSON::PP->new->allow_nonref->utf8;
for my $line (split /\n/, $ENV{FC_FULL} // '') {
  my $full = $json->decode($line);
  my @want = map { my ($at, @w) = @$_; [plain($at, $root, @w)] } grep { !$NOTHING{$_->[1]} } commands($full->{run}, folder($full->{dir} eq '' ? '.' : $full->{dir}, $root), 0);
  next unless @want;
  my $missing = grep { my $want = $_; !grep { runs($_, $want, $root, @want == 1) } @have } @want;
  next if $missing;
  (my $shown = $full->{run}) =~ s/\s+/ /g;
  utf8::encode($shown);
  print "$shown\n";
  last;
}
