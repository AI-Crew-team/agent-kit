#!/usr/bin/env perl
# kill-guard's reader. Finds the commands a Bash command runs and prints one word for the first one that kills by
# pattern, nothing otherwise:
#   pattern   pkill or killall
#   search    a kill whose targets come from a command substitution, or a pipe into `xargs kill`, or from a variable that
#             the same command assigned from, looped over or read from pgrep, pidof, lsof or `ps | grep|awk`
#             (`pid=$(pgrep x); kill $pid`, `pgrep x | while read p; do kill $p; done`), or that `read` or `mapfile` took
#             from a search (`read p < <(pgrep x)`, `while read p; do ...; done <<<"$(pgrep x)"`)
#   all       kill -1, kill -9 -1 (every process), kill 0 (the process group)
# Input, from the environment: KG_CMD (the command).
# Reads the shell with tokens() from ../push-guard/shell-reader.pl, the reader push-guard uses: quotes, comments,
# heredocs, here-strings, ; && || | |& & newlines, ( ) { }, $( ) and backticks, env and other prefix commands,
# bash -c and eval. Only a word in command position counts, so text that mentions the words (quotes, heredoc bodies,
# `grep pkill`, `man pkill`, `echo kill $(pgrep x)`) is silent. A target built from a variable is a recorded PID: silent,
# unless the variable has a search source in the same command (above). A substitution that only reads a file
# (`$(cat server.pid)`, `$(<server.pid)`) is a recorded PID too: silent. Any other substitution is denied.
# Runs nothing.
use strict;
use warnings;
use File::Spec ();
use FindBin qw($RealBin);

open(STDERR, '>', File::Spec->devnull) or die;

our $home = $ENV{HOME} // '';
require File::Spec->catfile($RealBin, File::Spec->updir, 'push-guard', 'shell-reader.pl') or die;

my $RULE_PATTERN = 'pattern';
my $RULE_SEARCH = 'search';
my $RULE_ALL = 'all';
my %PATTERN_KILLERS = map { $_ => 1 } qw(pkill killall);
my %SHELLS = map { $_ => 1 } qw(bash sh zsh dash ksh);
my %KEYWORDS = map { $_ => 1 } ('if', 'then', 'else', 'elif', 'do', 'while', 'until', '!', '{', '}', 'fi', 'done', 'esac');
my %PIPE_OPS = map { $_ => 1 } ('|', '|&');
my $ALL_PROCESSES = '-1';
my $PROCESS_GROUP = '0';
my $SIGNAL_OPTION = qr/^-(?:[0-9]+|[A-Za-z][A-Za-z0-9]*)$/;
my $LIST_OPTIONS = qr/^-[lL]$/;
my $VALUE_OPTIONS = qr/^(?:-s|-n)$/;
my $SUBSTITUTION = qr/(?:\$\((?!\()|`)/;
my %SEARCHERS = map { $_ => 1 } qw(pgrep pidof lsof);
# The builtins that fill variables from their input, each with the one they fill when the command names none.
my %READERS = (read => 'REPLY', mapfile => 'MAPFILE', readarray => 'MAPFILE');
# The words that end a compound command: a redirection after one feeds the `read`s inside it.
my %COMPOUND_ENDS = map { $_ => 1 } ('done', '}', 'fi', 'esac');
my %FILTERS = map { $_ => 1 } qw(grep awk egrep);
my $FILE_READ = qr/^\s*(?:cat\s+(?:-\s+)?|<\s*)(?:"[^"\$`]*"|'[^']*'|[^\s;&|<>`\$()'"]+)\s*$/;
my $VARIABLE = qr/^\$\{?([A-Za-z_][A-Za-z0-9_]*)(?:\[[^\]]*\])?\}?$/;
my $first;   # the first hit
my %searched;   # variable name => 1 once the command assigned it from a search
my $pipe_search = 0;   # the previous command of this pipeline is a search, or a filter of one
# A compound command's input is written after it, so these two meet only at the end.
my $fed_compound = 0;  # a compound command takes its input from a search
my %read_names;        # variables a `read` fills
my %killed_names;      # variables a `kill` takes its target from

sub hit { $first //= $_[0] }

# The command word of each simple command of TEXT (prefixes and assignments left, filter names kept).
sub command_names {
  my ($text) = @_;
  my (@names, @cmd);
  my $end = sub {
    my @w = map { $_->{v} } grep { $_->{t} eq 'w' } @cmd;
    @cmd = ();
    while (@w) {
      if ($w[0] =~ /^[A-Za-z_][A-Za-z0-9_]*=/) { shift @w; next }
      my $wrapper = wrapper_of(@w) or last;
      last if $wrapper->{nothing};
      if (defined $wrapper->{string}) { push @names, command_names($wrapper->{string}); return }
      splice @w, 0, $wrapper->{used};
    }
    push @names, do { (my $n = $w[0]) =~ s{.*/}{}; $n } if @w;
  };
  for my $t (tokens($text)) { if ($t->{t} eq 'op') { $end->() } else { push @cmd, $t } }
  $end->();
  return @names;
}

# Does TEXT (a command substitution's body) search for processes by name?
sub is_search {
  my @n = command_names($_[0]);
  return 1 if grep { $SEARCHERS{$_} } @n;
  return 1 if grep { $_ eq 'ps' } @n and grep { $FILTERS{$_} } @n;
  return 0;
}

# True when the command of TOKS reads what a search found: a substitution, or a here-string of a searched variable.
sub search_input {
  my ($toks) = @_;
  return 1 if grep { $_->{t} eq 'sub' && is_search($_->{v}) } @$toks;
  return scalar grep { $_->{t} eq 'hs' && grep { $searched{$_} } $_->{v} =~ /\$\{?([A-Za-z_][A-Za-z0-9_]*)/g } @$toks;
}

# Walks shell text. Each simple command knows whether a pipe fed it.
sub walk {
  my ($text) = @_;
  my @cmd;
  my $piped = 0;
  my $flush = sub { my @c = @cmd; @cmd = (); command(\@c, $piped) if @c };
  for my $t (tokens($text)) {
    if ($t->{t} eq 'op') {
      $flush->();
      $piped = $PIPE_OPS{$t->{v}} ? 1 : 0;
      $pipe_search = 0 unless $piped;
      next;
    }
    push @cmd, $t;
  }
  $flush->();
}

# One simple command: TOKS, and whether a pipe feeds its input.
sub command {
  my ($toks, $piped) = @_;
  my @w = grep { $_->{t} eq 'w' } @$toks;
  my @subs = grep { $_->{t} eq 'sub' } @$toks;
  my $sub_search = grep { is_search($_->{v}) } @subs;
  $fed_compound = 1 if (!@w || $COMPOUND_ENDS{$w[0]{v}}) && search_input($toks);
  my @bodies = map { $_->{t} eq 'hd' ? $_->{body} : $_->{v} } grep { $_->{t} eq 'hd' || $_->{t} eq 'hs' } @$toks;
  walk($_->{v}) for grep { $_->{t} eq 'sub' } @$toks;
  my $xargs = 0;
  while (@w) {
    my $v = $w[0]{v};
    if ($v =~ /^([A-Za-z_][A-Za-z0-9_]*)\+?=/) {
      my $var = $1;
      if ($sub_search && $v =~ /=.*(?:\$\(|`)/ || $sub_search && $v =~ /=$/) { $searched{$var} = 1 } else { delete $searched{$var} }
      shift @w; next
    }
    if ($KEYWORDS{$v}) { shift @w; next }
    (my $base = $v) =~ s{.*/}{};
    my $wrapper = wrapper_of(map { $_->{v} } @w) or last;
    return if $wrapper->{nothing};
    $xargs = 1 if $base eq 'xargs';
    if (defined $wrapper->{string}) { walk($wrapper->{string}); return }
    splice @w, 0, $wrapper->{used};
  }
  return unless @w;
  (my $name = $w[0]{v}) =~ s{.*/}{};
  my @args = @w[1 .. $#w];
  my $feeds = $piped && $pipe_search;
  my $source = $SEARCHERS{$name} || $name eq 'ps' || ($piped && $pipe_search && $FILTERS{$name});
  $pipe_search = $source ? 1 : 0 if $piped || $source;
  if ($name eq 'for' && @args >= 2 && $args[1]{v} eq 'in') { $searched{$args[0]{v}} = 1 if $sub_search; return }
  if ($READERS{$name}) {
    my @names = grep { !/^-/ } map { $_->{v} } @args;
    @names = ($READERS{$name}) unless @names;
    $read_names{$_} = 1 for @names;
    if ($feeds || search_input($toks)) { $searched{$_} = 1 for @names }
    return;
  }
  if ($PATTERN_KILLERS{$name}) { hit($RULE_PATTERN); return }
  if ($name eq 'kill') { kill_command(\@args, $xargs && $piped, \@subs); return }
  if ($SHELLS{$name}) {
    my $c = 0;
    while (@args && $args[0]{v} =~ /^[-+]/) {
      my $o = shift(@args)->{v};
      if ($o =~ /^-[A-Za-z]*c[A-Za-z]*$/) { $c = 1; last }
      shift @args if $o =~ /^[-+]o$/ && @args;
    }
    if ($c) { walk($args[0]{v}) if @args }
    elsif (!@args) { walk($_) for @bodies }
    return;
  }
  walk(join(' ', map { $_->{v} } @args)) if $name eq 'eval';
}

# kill's arguments (the words after `kill`); $fed is true when a pipe feeds `xargs kill`.
sub kill_command {
  my ($args, $fed, $subs) = @_;
  my $reads_files = !grep { $_->{v} !~ $FILE_READ } @$subs;
  my @a = @$args;
  return if @a && $a[0]{v} =~ $LIST_OPTIONS;
  my $only_option = @a == 1 && $a[0]{v} eq $ALL_PROCESSES;
  # The signal: -TERM, -9, -s TERM, -n 9; then -- ends the options.
  my $signal = 0;
  while (@a) {
    my $o = $a[0]{v};
    if ($o eq '--') { shift @a; last }
    if ($o =~ $VALUE_OPTIONS) { shift @a; shift @a if @a; $signal = 1; next }
    if (!$signal && $o =~ $SIGNAL_OPTION) { shift @a; $signal = 1; next }
    last;
  }
  my @targets = @a;
  if ($only_option) { hit($RULE_ALL); return }
  for my $t (@targets) {
    if (!$t->{x} && ($t->{v} eq $ALL_PROCESSES || $t->{v} eq $PROCESS_GROUP)) { hit($RULE_ALL); return }
  }
  for my $t (@targets) {
    if ($t->{x} && ($t->{v} eq '' || $t->{v} =~ $SUBSTITUTION)) { next if $reads_files && @$subs; hit($RULE_SEARCH); return }
    if ($t->{x} && $t->{v} =~ $VARIABLE) {
      $killed_names{$1} = 1;
      if ($searched{$1}) { hit($RULE_SEARCH); return }
    }
  }
  hit($RULE_SEARCH) if $fed;
}

my $cmd = $ENV{KG_CMD} // '';
walk($cmd);
hit($RULE_SEARCH) if $fed_compound && grep { $read_names{$_} } keys %killed_names;
print "$first\n" if defined $first;
