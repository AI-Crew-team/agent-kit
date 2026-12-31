#!/usr/bin/env perl
# temp-rm's reader. Prints the absolute target of every recursive `rm` a Bash command runs, one per line, or nothing at
# all unless every one of them is certain. Silence is always safe: the deny list does the refusing.
# Input, from the environment: TR_CMD (the command), TR_CWD (the folder it starts in), TMPDIR, HOME.
# Recursive: an option word before `--` that is -[letters with r or R] or a prefix of --recursive from --r on.
# Silent for the whole command: an unknown word of an rm (known: one that starts with $TMPDIR/ when the command does not
# assign TMPDIR, and one that starts with a variable the command itself set to an absolute path: `d=/tmp/x; rm -rf "$d"`,
# see remember), a glob or brace, a control character, ~name, an empty word, rm under sudo, doas or xargs, a
# relative target in a folder that is not certain, and rm named to any other program (find, ssh, python, echo, git).
# Reads the shell with tokens() from ../push-guard/shell-reader.pl, as kills.pl does. Runs nothing.
use strict;
use warnings;
use File::Spec ();
use FindBin qw($RealBin);

open(STDERR, '>', File::Spec->devnull) or die;

our $home = $ENV{HOME} // '';
require File::Spec->catfile($RealBin, File::Spec->updir, 'push-guard', 'shell-reader.pl') or die;

my %SHELLS = map { $_ => 1 } qw(bash sh zsh dash ksh);
my %KEYWORDS = map { $_ => 1 } ('if', 'then', 'else', 'elif', 'do', 'while', 'until', '!', '{', '}', 'fi', 'done',
  'esac', 'for', 'case', 'select', 'function');
my %ELEVATORS = map { $_ => 1 } qw(sudo doas xargs);
my %FOLDER_UNKNOWN = map { $_ => 1 } qw(pushd popd source .);
# The operators that leave the folder of a `cd` certain.
my %PLAIN_OPS = map { $_ => 1 } (';', '&&', "\n", '');
my $RECURSIVE_LONG = '--recursive';
my $RECURSIVE_LONG_LEAST = length '--r';
my $RECURSIVE_SHORT = qr/^-[A-Za-z]*[rR][A-Za-z]*$/;
my $SHELL_C = qr/^-[A-Za-z]*c[A-Za-z]*$/;
my $ASSIGNMENT = qr/^[A-Za-z_][A-Za-z0-9_]*\+?=/;
# rm as a command word inside a longer word: after a start, a separator, a quote or a folder, before a space or the end.
my $RM_TEXT = qr/(?:^|[;&|(\s\/'"`])rm(?:\s|$)/;
my $RM_WORD = qr{(?:^|/)rm$};
my $EXPANDABLE = qr/^\$(?:TMPDIR|\{TMPDIR\})\//;
my $SETS_VARIABLE = qr/^(?:TMPDIR|HOME)(?:\+?=|$)|\$\{(?:TMPDIR|HOME):?=/;
my $WRITTEN_PATH = qr/^([A-Za-z_][A-Za-z0-9_]*)=(\/.*)$/s;
my $STARTS_WITH_VARIABLE = qr/^\$(?:([A-Za-z_][A-Za-z0-9_]*)|\{([A-Za-z_][A-Za-z0-9_]*)\})(?=\/|$)/;
my %RUNS_OTHER_TEXT = map { $_ => 1 } qw(eval source .);
my $GLOB = qr/[*?\[{]/;
my $CONTROL = qr/[\x00-\x1f\x7f]/;
my $DOTS = qr{(?:^|/)\.\.?/*$};

my $folder = ($ENV{TR_CWD} // '') =~ m{^/} ? $ENV{TR_CWD} : undef;
my $cd_seen = 0;
my $structure = 0;
my $variable_set = 0;
my $variable_used = 0;
my $depth = 0;      # inside a shell of its own: bash -c, $( ), a heredoc fed to a shell
my %written;        # variable => the path the command itself wrote into it
my @targets;   # [path, relative]

# Any doubt: nothing is printed.
sub silence { exit 0 }

sub walk {
  my ($text, $elevated) = @_;
  my @cmd;
  for my $t (tokens($text), {t => 'op', v => ''}) {
    if ($t->{t} ne 'op') { push @cmd, $t; next }
    $structure = 1 unless $PLAIN_OPS{$t->{v}};
    command($elevated, @cmd) if @cmd;
    @cmd = ();
  }
}

# A shell of its own: a `cd` inside it does not move the folder outside.
sub walk_apart {
  my ($text, $elevated, $dir) = @_;
  my $was = $folder;
  $folder = undef if defined $dir;
  $depth++;
  walk($text, $elevated);
  $depth--;
  $folder = $was;
}

# Keeps the path of a plain `NAME=/path` command. Only when it is certain what NAME holds from here on: the command stands
# alone, outside any structure or shell of its own, the path is literal, and the whole text names NAME nowhere else but as
# $NAME or ${NAME (no second assignment, read, for, printf -v or unset). `eval` and `source` could set it too: see command.
sub remember {
  my (@w) = @_;
  return if $depth || $structure;
  for my $t (@w) {
    next unless !$t->{x} && $t->{v} =~ $WRITTEN_PATH;
    my ($name, $path) = ($1, $2);
    my $named = () = ($ENV{TR_CMD} // '') =~ /(?<![A-Za-z0-9_\$])(?<!\$\{)\Q$name\E(?![A-Za-z0-9_])/g;
    $written{$name} = $path if $named == 1;
  }
}

# The path an unknown word stands for, when its variable is certain; else undef.
sub expand {
  my ($word) = @_;
  my $v = $word->{v};
  my ($value, $rest);
  if ($v =~ $EXPANDABLE) {
    ($value, $rest) = ($ENV{TMPDIR} // '', '/' . substr($v, $+[0]));
    $variable_used = 1;
  } elsif (!$depth && $v =~ $STARTS_WITH_VARIABLE && defined $written{$1 // $2}) {
    ($value, $rest) = ($written{$1 // $2}, substr($v, $+[0]));
  }
  return undef if !defined $value || $value eq '' || $rest =~ /[\$`]/ || ($word->{bare} && $value =~ /\s/);
  return $value . $rest;
}

sub command {
  my ($elevated, @toks) = @_;
  my @w = grep { $_->{t} eq 'w' } @toks;
  remember(@w) unless grep { $_->{v} !~ $ASSIGNMENT } @w;
  my @subs = grep { $_->{t} eq 'sub' } @toks;
  my @bodies = map { $_->{t} eq 'hd' ? $_->{body} : $_->{v} } grep { $_->{t} eq 'hd' || $_->{t} eq 'hs' } @toks;
  walk_apart($_->{v}, $elevated) for @subs;
  $variable_set = 1 if grep { $_->{v} =~ $SETS_VARIABLE } @w;
  my ($dir);
  while (@w) {
    my $v = $w[0]{v};
    if ($v =~ $ASSIGNMENT) { shift @w; next }
    if ($KEYWORDS{$v}) { $structure = 1; shift @w; next }
    (my $base = $v) =~ s{.*/}{};
    $folder = undef if $FOLDER_UNKNOWN{$base};
    %written = () if $RUNS_OTHER_TEXT{$base};
    my $wrapper = wrapper_of(map { $_->{v} } @w) or last;
    return if $wrapper->{nothing};
    $elevated = 1 if $ELEVATORS{$base};
    $dir = $wrapper->{dir} if defined $wrapper->{dir};
    if (defined $wrapper->{string}) {
      silence() if grep { $_->{x} } @w;
      walk_apart($wrapper->{string}, $elevated, $dir);
      return;
    }
    splice @w, 0, $wrapper->{used};
  }
  unless (@w) { silence() if grep { $_ =~ $RM_TEXT } @bodies; return }
  (my $name = $w[0]{v}) =~ s{.*/}{};
  my @args = @w[1 .. $#w];
  return remove($elevated, $dir, \@subs, @args) if $name eq 'rm';
  if ($name eq 'cd') { change_folder(@args); return }
  if ($name eq 'pushd' || $name eq 'popd') { $cd_seen = 1; $folder = undef; return }
  if ($SHELLS{$name}) { shell($elevated, $dir, \@bodies, @args); return }
  if ($name eq 'eval') {
    silence() if grep { $_->{x} } @args;
    walk(join(' ', map { $_->{v} } @args), $elevated);
    return;
  }
  silence() if grep { $_->{v} =~ $RM_WORD || $_->{v} =~ $RM_TEXT } @args;
  silence() if grep { $_ =~ $RM_TEXT } @bodies;
}

sub shell {
  my ($elevated, $dir, $bodies, @args) = @_;
  my $string = 0;
  while (@args && $args[0]{v} =~ /^[-+]/) {
    my $o = shift(@args)->{v};
    if ($o =~ $SHELL_C) { $string = 1; last }
    shift @args if $o =~ /^[-+]o$/ && @args;
  }
  if ($string) {
    return unless @args;
    silence() if $args[0]{x};
    walk_apart($args[0]{v}, $elevated, $dir);
  } elsif (!@args) {
    walk_apart($_, $elevated, $dir) for @$bodies;
  } else {
    silence() if grep { $_->{v} =~ $RM_WORD || $_->{v} =~ $RM_TEXT } @args;
  }
}

sub change_folder {
  my (@args) = @_;
  $cd_seen = 1;
  my $to = @args == 1 && !$args[0]{x} ? $args[0]{v} : undef;
  if (!defined $to || $to eq '' || $to =~ /^[-~+]/ || $to =~ $GLOB || $to =~ m{(?:^|/)\.\.(?:/|$)}) { $folder = undef }
  elsif ($to =~ m{^/}) { $folder = $to }
  elsif (defined $folder) { $folder = "$folder/$to" }
}

sub remove {
  my ($elevated, $dir, $subs, @args) = @_;
  silence() if $elevated;
  my ($options, $recursive) = (1, 0);
  my @operands;
  for my $a (@args) {
    my $v = $a->{v};
    if ($options) {
      if ($v eq '--') { $options = 0; next }
      # An unknown or braced word may be an option that makes the rm recursive.
      silence() if ($a->{x} && !defined expand($a)) || ($v =~ /^-|^\{/ && $v =~ $GLOB);
      if ($v =~ /^-./) {
        $recursive = 1 if $v =~ $RECURSIVE_SHORT || (length $v >= $RECURSIVE_LONG_LEAST && index($RECURSIVE_LONG, $v) == 0);
        next;
      }
    }
    push @operands, $a;
  }
  return unless $recursive;
  silence() unless @operands;
  for my $o (@operands) {
    my $v = $o->{v};
    if ($o->{x}) {
      $v = expand($o);
      silence() if @$subs || !defined $v;
    } elsif ($v =~ /^~/) {
      silence();
    }
    silence() if $v eq '' || $v =~ $GLOB || $v =~ $DOTS;
    $variable_used = 1 if $home ne '' && index($v, $home) == 0;
    my $relative = $v !~ m{^/};
    if ($relative) {
      silence() if !defined $folder || defined $dir;
      $v = "$folder/$v";
    }
    silence() if $v =~ $CONTROL;
    push @targets, [$v, $relative];
  }
}

walk($ENV{TR_CMD} // '', 0);
silence() if $variable_set && $variable_used;
silence() if $cd_seen && $structure && grep { $_->[1] } @targets;
print "$_->[0]\n" for @targets;
