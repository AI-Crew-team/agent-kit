#!/usr/bin/env perl
# spec-guard's reader. Prints one line per commit and per request a Bash command opens, its fields split by \x1f:
#   SCOPE FOLDER BRANCH [+PATH|-PATH...]
# SCOPE is what feature-docs check takes: index (what is staged), tracked (`commit -a`), all (`add -A`, or a path this
# reader cannot read), paths (only the named ones: a commit of paths, or after the line emptied the index) or request
# (`gh pr create`, `glab mr create`). FOLDER is where the command runs. BRANCH is the one the line switches to before,
# or the request's head; empty for the current one; a leading `?` means it counts only when such a branch exists
# (`git checkout NAME` may name a file). +PATH is added by the line before the commit, or named by the commit; -PATH is
# removed or moved; ^PATH is unstaged. Folders and paths are absolute.
# Input, from the environment: SG_CMD (the command), SG_CWD (its folder).
# Reads the shell with tokens() from ../push-guard/shell-reader.pl. Runs nothing. Misses: a git alias, a script that
# commits, a commit made by `merge`, `rebase` or `cherry-pick`, and a file that the same line creates and then adds by
# its folder or `add -A` (the check of the request sees it).
use strict;
use warnings;
use File::Spec ();
use FindBin qw($RealBin);

open(STDERR, '>', File::Spec->devnull) or die;

our $home = $ENV{HOME} // '';
require File::Spec->catfile($RealBin, File::Spec->updir, 'push-guard', 'shell-reader.pl') or die;

my %SHELLS = map { $_ => 1 } qw(bash sh zsh dash ksh);
my %KEYWORDS = map { $_ => 1 } ('if', 'then', 'else', 'elif', 'do', 'while', 'until', '!', '{', '}', 'fi', 'done', 'esac');
my %GIT_VALUE_OPTS = map { $_ => 1 } qw(-c --git-dir --work-tree --namespace --config-env --super-prefix);
my %COMMIT_VALUE_LONG = map { $_ => 1 } qw(--message --file --author --date --fixup --squash --trailer --template --reuse-message --reedit-message --cleanup);
my $COMMIT_VALUE_SHORT = qr/[mFCct]/;
my $COMMIT_ATTACHED_SHORT = qr/[Su]/;
my %REQUEST_TOOLS = (gh => {noun => 'pr', head => qr/^(?:--head|-H)(?:=(.*))?$/s},
  glab => {noun => 'mr', head => qr/^(?:--source-branch|-s)(?:=(.*))?$/s});
my $REPO_OPTION = qr/^(?:-R|--repo)$/;
my $BRANCH_OPTION = qr/^(?:-[A-Za-z]*[bBcC]|--create|--force-create|--orphan)$/;
my $BRANCH_OPTION_VALUE = qr/^--(?:create|force-create|orphan)=(.+)$/s;
my $BRACES = qr/\{/;
my $FIELD = "\x1f";

my %added;       # the paths this line adds (+), removes (-) or unstages (^) before a commit
my $switched;    # [folder, branch] of the line's last switch
my $add_all = 0;
my $add_tracked = 0;
my $emptied = 0; # the line unstages everything first

sub emit { print join($FIELD, @_), "\n" }

# A path as typed, against the folder the command runs in.
sub at {
  my ($dir, $path) = @_;
  return File::Spec->file_name_is_absolute($path) || $dir eq '' ? $path : File::Spec->catfile($dir, $path);
}

# The branch the line switched the repository of folder DIR to: a switch made in DIR, above it or below it.
sub branch_for {
  my ($dir) = @_;
  return '' unless $switched;
  my ($from, $name) = @$switched;
  return index("$dir/", "$from/") == 0 || index("$from/", "$dir/") == 0 ? $name : '';
}

sub walk {
  my ($text, $dir) = @_;
  my (@cmd, @stack);
  my $flush = sub { my @c = @cmd; @cmd = (); $dir = command(\@c, $dir) if @c };
  for my $t (tokens($text)) {
    if ($t->{t} eq 'op') {
      $flush->();
      if ($t->{v} eq '(') { push @stack, $dir }
      elsif ($t->{v} eq ')' && @stack) { $dir = pop @stack }
      next;
    }
    push @cmd, $t;
  }
  $flush->();
}

# One simple command. Returns the folder for the commands after it.
sub command {
  my ($toks, $dir) = @_;
  my @w = grep { $_->{t} eq 'w' } @$toks;
  walk($_->{v}, $dir) for grep { $_->{t} eq 'sub' } @$toks;
  my $run = $dir;
  while (@w) {
    my $v = $w[0]{v};
    if ($v =~ /^[A-Za-z_][A-Za-z0-9_]*\+?=/ || $KEYWORDS{$v}) { shift @w; next }
    my $wrapper = wrapper_of(map { $_->{v} } @w) or last;
    return $dir if $wrapper->{nothing};
    $run = at($run, $wrapper->{dir}) if defined $wrapper->{dir};
    if (defined $wrapper->{string}) { walk($wrapper->{string}, $run); return $dir }
    splice @w, 0, $wrapper->{used};
  }
  return $dir unless @w;
  (my $name = $w[0]{v}) =~ s{.*/}{};
  my @args = @w[1 .. $#w];
  if ($name eq 'cd' || $name eq 'pushd') {
    return @args && !$args[-1]{x} ? at($dir, $args[-1]{v}) : $dir;
  }
  if ($name eq 'git') { git_command(\@args, $run) }
  elsif ($REQUEST_TOOLS{$name}) { request_command($REQUEST_TOOLS{$name}, \@args, $run) }
  elsif ($SHELLS{$name}) {
    while (@args && $args[0]{v} =~ /^[-+]/) {
      if (shift(@args)->{v} =~ /^-[A-Za-z]*c[A-Za-z]*$/) { walk($args[0]{v}, $run) if @args; last }
    }
  }
  elsif ($name eq 'eval') { walk(join(' ', map { $_->{v} } @args), $run) }
  return $dir;
}

sub git_command {
  my ($args, $dir) = @_;
  my @a = @$args;
  while (@a && $a[0]{v} =~ /^-/) {
    my $o = shift(@a)->{v};
    if ($o eq '-C') { my $to = shift @a; $dir = at($dir, $to->{v}) if $to && !$to->{x}; next }
    shift @a if $GIT_VALUE_OPTS{$o};
  }
  return unless @a;
  my $sub = shift(@a)->{v};
  if ($sub eq 'add' || $sub eq 'stage') { paths_added(\@a, $dir, '+') }
  elsif ($sub eq 'reset' || $sub eq 'restore') { unstaged($sub, \@a, $dir) }
  elsif ($sub eq 'rm' || $sub eq 'mv') { paths_added(\@a, $dir, '-') }
  elsif ($sub eq 'switch' || $sub eq 'checkout') { branch_change($sub, \@a, $dir) }
  elsif ($sub eq 'commit') { commit_command(\@a, $dir) }
}

sub paths_added {
  my ($args, $dir, $sign) = @_;
  my ($paths, $only, $all) = (0, 0, 0);
  for my $w (@$args) {
    my $v = $w->{v};
    if (!$only && $v eq '--') { $only = 1; next }
    if (!$only && $v =~ /^-/) {
      return if $v eq '--dry-run' || $v =~ /^-[A-Za-z]*n/;
      if ($v eq '--all' || $v =~ /^-[A-Za-z]*A/) { $all = 1 }
      elsif ($v eq '--update' || $v =~ /^-[A-Za-z]*[up]/ || $v eq '--patch') { $add_tracked = 1 }
      next;
    }
    $paths++;
    if ($w->{x} || $v =~ $BRACES) { $add_all = 1 } else { $added{$sign . at($dir, $v)} = 1 }
  }
  $add_all = 1 if $all && !$paths;
}

sub branch_change {
  my ($sub, $args, $dir) = @_;
  my @plain;
  for (my $i = 0; $i < @$args; $i++) {
    my $v = $args->[$i]{v};
    if ($v =~ $BRANCH_OPTION_VALUE) { $switched = [$dir, $1]; return }
    if ($v =~ $BRANCH_OPTION && !($sub eq 'checkout' && $v =~ /[cC]$/)) {
      $switched = [$dir, $args->[$i + 1]{v}] if $i < $#$args;
      return;
    }
    return if $v eq '--' || $v eq '--detach';
    push @plain, $v unless $v =~ /^-/;
  }
  $switched = [$dir, ($sub eq 'switch' ? '' : '?') . $plain[0]] if @plain == 1;
}

# `git reset` and `git restore --staged`: what they take out of the index is not committed.
sub unstaged {
  my ($sub, $args, $dir) = @_;
  my ($only, $staged, @paths) = (0, $sub eq 'reset');
  for my $w (@$args) {
    my $v = $w->{v};
    if (!$only && $v eq '--') { $only = 1; next }
    if (!$only && $v =~ /^-/) {
      return if $v eq '--soft';
      $staged = 1 if $v eq '--staged' || $v =~ /^-[A-Za-z]*S/;
      next;
    }
    # Before `--`, a word of `reset` that names no file is a commit.
    push @paths, at($dir, $v) if $only || $sub eq 'restore' || -e at($dir, $v);
  }
  return unless $staged;
  if (@paths) { for my $p (@paths) { delete $added{"+$p"}; $added{"^$p"} = 1 } }
  elsif ($sub eq 'reset') { $emptied = 1 }
}

sub commit_command {
  my ($args, $dir) = @_;
  my ($tracked, $all, $only, $include, %named) = (0, 0, 0, 0);
  for (my $i = 0; $i < @$args; $i++) {
    my $w = $args->[$i];
    my $v = $w->{v};
    if (!$only && $v eq '--') { $only = 1; next }
    if (!$only && $v =~ /^--/) {
      return if $v eq '--dry-run';
      if ($v eq '--all') { $tracked = 1 }
      elsif ($v eq '--include') { $include = 1 }
      elsif ($v =~ /^--pathspec-from-file/) { $all = 1 }
      elsif ($COMMIT_VALUE_LONG{$v}) { $i++ }
      next;
    }
    if (!$only && $v =~ /^-./) {
      for (my $j = 1; $j < length $v; $j++) {
        my $c = substr($v, $j, 1);
        $tracked = 1 if $c eq 'a';
        $include = 1 if $c eq 'i';
        if ($c =~ $COMMIT_VALUE_SHORT) { $i++ if $j == length($v) - 1; last }
        last if $c =~ $COMMIT_ATTACHED_SHORT;
      }
      next;
    }
    if ($w->{x} || $v =~ $BRACES) { $all = 1 } else { $named{'+' . at($dir, $v)} = 1 }
  }
  # A commit of paths takes those alone.
  if (%named && !$include && !$all) { emit('paths', $dir, branch_for($dir), sort keys %named); return }
  my $scope = $all || $add_all ? 'all' : $tracked || $add_tracked ? 'tracked' : $emptied ? 'paths' : 'index';
  emit($scope, $dir, branch_for($dir), sort keys %{ {%added, %named} });
}

sub request_command {
  my ($tool, $args, $dir) = @_;
  my @a = map { $_->{v} } @$args;
  my @plain;
  for (my $i = 0; $i < @a && @plain < 2; $i++) {
    if ($a[$i] =~ $REPO_OPTION) { $i++; next }
    push @plain, $a[$i] unless $a[$i] =~ /^-/;
  }
  return unless @plain == 2 && $plain[0] eq $tool->{noun} && ($plain[1] eq 'create' || $plain[1] eq 'new');
  my $head = '';
  for my $i (0 .. $#a) {
    next unless $a[$i] =~ $tool->{head};
    $head = defined $1 && $1 ne '' ? $1 : $a[$i + 1] // '';
  }
  $head =~ s/^[^:]*://;   # `owner:branch`
  emit('request', $dir, $head ne '' ? $head : branch_for($dir));
}

walk($ENV{SG_CMD} // '', $ENV{SG_CWD} // '');
