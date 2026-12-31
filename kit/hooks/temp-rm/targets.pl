#!/usr/bin/env perl
# temp-rm's reader: does a Bash command run a recursive `rm`, and on what? Prints nothing when it sees none. Else the first
# line is `sure`, with the absolute target of every one of them after it, one per line, or `unclear` alone when any target,
# or anything else that names an rm, is not certain.
# Input, from the environment: TR_CMD (the command), TR_CWD (the folder it starts in), TMPDIR, HOME.
# Recursive: an option word before `--`, also after a path, that starts with -[letters]r or R or is a prefix of --recursive
# from --r on. A variable or brace among the options counts when the command itself writes such an option into it.
# Unclear: an unknown word of an rm (known: one that starts with $TMPDIR/ when the command does not assign TMPDIR, and one
# that starts with a variable the command itself set to an absolute path: `d=/tmp/x; rm -rf "$d"`, see remember), a glob or
# brace, a control character, ~name, an empty word, rm under sudo, doas, su, xargs or parallel, a relative target in a folder that is not
# certain, and rm named to any other program (find, ssh, python, echo, git). That last one alone is no recursive rm: only
# text that this shell, or one it starts, runs as a command counts. So an rm whose options cannot be told is not reported.
# In a trap, a target in a variable that the command sets to no path does not count: agents write
# `trap 'rm -rf "$tmp"' EXIT` for folders from mktemp.
# Reads the shell with tokens() from ../push-guard/shell-reader.pl, as kills.pl does. Runs nothing.
use strict;
use warnings;
use File::Spec ();
use FindBin qw($RealBin);

open(STDERR, '>', File::Spec->devnull) or die;

our $home = $ENV{HOME} // '';
our %WRAPPERS;
require File::Spec->catfile($RealBin, File::Spec->updir, 'push-guard', 'shell-reader.pl') or die;

# Programs that run the command after them and that the shared table does not have.
$WRAPPERS{busybox} = $WRAPPERS{toybox} = {};
$WRAPPERS{parallel} = {value => qr/^(?:-[jPnNILa]|--jobs|--max-args|--max-procs|--arg-file|--delay|--timeout|--results|--joblog)$/, shell => 1};
$WRAPPERS{runuser} = {value => qr/^(?:-[ugG]|--user|--group|--supp-group)$/, string => qr/^(?:-c|--command)$/};
$WRAPPERS{gosu} = {operands => 1};
$WRAPPERS{su} = {value => qr/^(?:-[sgGw]|--shell|--group)$/, operands => 1, string => qr/^(?:-c|--command)(?:=(.*))?$/s};
# Short options that take no value, and those that take one: `-0I {}` is read as `-0 -I {}`.
my %BUNDLES = (
  xargs => [qr/[0rtpxo]/, qr/[InPLdEsaJRS]/],
  sudo => [qr/[nHEiSkKAbBPvN]/, qr/[ugCDhprtUT]/],
  doas => [qr/[nLs]/, qr/[uCa]/],
);
# xargs options the shared table reads otherwise: these take the next word, and -i, -l and -e never do.
my $XARGS_LONG_VALUE = qr/^--(?:max-args|max-procs|max-chars|delimiter|arg-file|process-slot-var)$/;
my $XARGS_SHORT_VALUE = qr/^-[JRS]$/;
my $XARGS_OPTIONAL = qr/^-[ile]/;
my ($ANY_VALUE, $NO_VALUE) = ('-n', '-t');
my %SHELLS = map { $_ => 1 } qw(bash sh zsh dash ksh ash mksh fish);
my %PRINTERS = map { $_ => 1 } qw(echo printf);
my %KEYWORDS = map { $_ => 1 } ('if', 'then', 'else', 'elif', 'do', 'while', 'until', '!', '{', '}', 'fi', 'done',
  'esac', 'for', 'case', 'select', 'function');
my %ELEVATORS = map { $_ => 1 } qw(sudo doas su runuser gosu xargs parallel);
my %FOLDER_UNKNOWN = map { $_ => 1 } qw(pushd popd source .);
# The operators that leave the folder of a `cd` certain.
my %PLAIN_OPS = map { $_ => 1 } (';', '&&', "\n", '');
my $RECURSIVE_LONG = '--recursive';
my $RECURSIVE_LONG_LEAST = length '--r';
my $RECURSIVE_SHORT = qr/^-[A-Za-z]*[rR]/;
my $RECURSIVE_BRACE = qr/^-[A-Za-z]*\{[^}]*[rR]|^\{(?:[^}]*,)?-[A-Za-z]*[rR]/;
my $SHELL_VALUE = qr/^[-+][A-Za-z]*[oO][A-Za-z]*$|^--(?:rcfile|init-file)$/;
my $SHELL_STDIN = qr/^-(?:[A-Za-z]*s[A-Za-z]*)?$/;
my $STDIN_FILE = '/dev/stdin';
my $ONLY_SUBSTITUTION = qr/^\$\(.*\)$/s;
my $LOOKUP = qr/^(?:\$\(|`)\s*(?:which|command\s+-v|type\s+-P)\s+([^\s;&|)`]+)\s*[)`]$/;   # $(which rm)
my $MAY_BE_EMPTY = qr/^\$(?:[A-Za-z_][A-Za-z0-9_]*$|\{[^}]*\}$|\(.*\)$)/s;
my $RUNS_ARGUMENTS = qr/(?:^|[;&|{(!\n]|\b(?:if|then|else|do|while|until|exec|time|command|sudo|nohup|eval|timeout\s+\S+))\s*"?\$\{?[\@*]/;   # "$@" as a command
my $SHIFTS = qr/\bshift\b/;
my $EVALS_ARGUMENTS = qr/\b(?:eval|(?:ba|z|da)?sh\s+-[A-Za-z]*c)\s+"?\$\{?[\@*1]/;
my $ALL_ELEMENTS = qr/\[\@\]\}$/;
my $PRINTED = qr/\becho\s+["']?([A-Za-z0-9_.\/-]+)/;
my $SU_STRING = qr/^(?:-[A-Za-z]*c|--command)$/;
my $VARIABLE = qr/\$(?:\{([A-Za-z_][A-Za-z0-9_]*)(?:\[[@*]\])?(:?[?-][^{}]*)?\}|([A-Za-z_][A-Za-z0-9_]*))/;
my $CURRENT_FOLDER = qr/^\$(?:PWD(?![A-Za-z0-9_])|\{PWD[}:]|\((?!.*\bmktemp\b)\s*(?:pwd\b|cd\s+"?\$\(\s*dirname\b|git\s+rev-parse\s+--show-toplevel))/s;
my $TEMP_ROOT = qr/^\$(?:TMPDIR(?![A-Za-z0-9_])|\{TMPDIR[}:-])/;
my %DECLARES = map { $_ => 1 } qw(export local declare typeset readonly);
my %values;   # variable => what the command writes into it, a list of lists of elements
# How often text that a variable holds is read, so that a variable that names itself ends.
my $MOST_EXPANSIONS = 500;
my ($SURE, $UNCLEAR) = ('sure', 'unclear');
my $SHELL_C = qr/^-[A-Za-z]*c[A-Za-z]*$/;
my $ASSIGNMENT = qr/^[A-Za-z_][A-Za-z0-9_]*\+?=/;
# rm as a command word inside a longer word: after a start, a separator, a quote or a folder, before a space or the end.
my $RM_TEXT = qr/(?:^|[;&|(\s\/'"`])rm(?:\s|$)/;
my $RM_WORD = qr{(?:^|/)rm$};
my $RM_NAME = qr/^g?rm$/i;   # grm is GNU's rm on a Mac, whose file system also finds RM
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
my $recursive = 0;  # a recursive rm runs
my $unclear = 0;
my $expansions = 0;
our $in_trap = 0;
our $trap_filled = 0;       # the trap's text stands in double quotes, so its variables are filled in before
our $variables_depth = 0;   # the $depth that sees the variables of the command: 0, and inside a trap set there
our @fed;           # the tokens of the commands that pipe into the one being read

sub unclear { $unclear = 1; return }

# Notes what the command writes into its variables, wherever it does: only words that the shell reads as an assignment
# count, so `--dir=web`, a URL, a script in another language and a heredoc written to a file do not.
sub note_values {
  my ($text) = @_;
  my (@cmd, $array);
  for my $t (tokens($text), {t => 'op', v => ''}) {
    if ($array) {
      if ($t->{t} eq 'w') { push @{$array->[-1]}, $t->{v}; next }
      if ($t->{t} eq 'op' && $t->{v} ne "\n") { $array = undef; next }
    }
    if ($t->{t} ne 'op') { push @cmd, $t; next }
    my @w = grep { $_->{t} eq 'w' } @cmd;
    if ($t->{v} eq '(' && @w && $w[-1]{v} =~ /^([A-Za-z_][A-Za-z0-9_]*)\+?=$/) {
      push @{$array = $values{$1} //= []}, [];
      next;
    }
    note_command(@cmd) if @cmd;
    @cmd = ();
  }
}

sub note_command {
  my (@toks) = @_;
  note_values($_->{v}) for grep { $_->{t} eq 'sub' } @toks;
  my @w = map { $_->{v} } grep { $_->{t} eq 'w' } @toks;
  while (@w && ($w[0] =~ $ASSIGNMENT || $KEYWORDS{$w[0]} || $DECLARES{$w[0]} || $w[0] =~ /^-/)) {
    my $word = shift @w;
    push @{$values{$1}}, [$2] if $word =~ /^([A-Za-z_][A-Za-z0-9_]*)\+?=(.*)$/s;
  }
  return unless @w;
  (my $name = $w[0]) =~ s{.*/}{};
  return unless $SHELLS{$name} || $name eq 'eval' || $name eq 'trap';
  note_values($_) for grep { /=/ } @w[1 .. $#w], map { $_->{t} eq 'hd' ? $_->{body} : $_->{v} } grep { $_->{t} =~ /^h[ds]$/ } @toks;
}

# The texts TEXT can stand for with the values the command itself writes into its variables, and with the default of
# ${NAME:-default}; none when it writes none. EACH: one text for every element of an array, else its elements in one text.
sub written_texts {
  my ($text, $each) = @_;
  my @texts;
  while ($text =~ /$VARIABLE/g) {
    my ($name, $default, $from, $length) = ($1 // $3, $2, $-[0], $+[0] - $-[0]);
    my @written = map { $each ? @$_ : join(' ', @$_) } @{$values{$name} // []};
    unshift @written, $1 if defined $default && $default =~ /^:?-(.*)$/s;
    for my $value (@written) {
      return @texts if ++$expansions > $MOST_EXPANSIONS;
      push @texts, substr($text, 0, $from) . $value . substr($text, $from + $length);
    }
  }
  return @texts;
}

# Does TEXT start with a path the command names: a literal, the current folder, or a variable that holds one?
sub names_path {
  my ($text) = @_;
  return 0 if $text eq '' || $text =~ $TEMP_ROOT;
  return 1 if $text !~ /^[\$`]/ || $text =~ $CURRENT_FOLDER;
  return 0 if $text !~ /^$VARIABLE/;
  return 1 if grep { names_path($_) } written_texts($text, 1);
  return 0;
}

# Reads TEXT as a shell of its own would; when it holds unknown parts, also with what the command writes into them.
sub run_string {
  my ($text, $unknown, $elevated, $dir) = @_;
  unclear() if $unknown;
  for my $run ($text, $unknown ? written_texts($text) : ()) {
    walk_apart($run, $elevated, $dir);
    next unless $unknown && $run =~ $ONLY_SUBSTITUTION;
    # bash -c "$(cat <<'END' ... END)" runs the heredoc.
    walk_apart($_, $elevated, $dir) for map { $_->{body} } grep { $_->{t} eq 'hd' } map { tokens($_->{v}) } grep { $_->{t} eq 'sub' } tokens($run);
  }
}

# TEXT without what stands inside $( ) and backticks: those words are no words of the command around them.
sub without_substitutions {
  my ($text) = @_;
  while ((my $at = index($text, '$(')) >= 0) { substr($text, $at, close_paren($text, $at + length '$(') - $at) = '' }
  $text =~ s/`[^`]*`?//g;
  return $text;
}

# Can this unknown word, among the options of an rm, make it recursive? The shell splits only what is not quoted, and arrays.
sub may_be_recursive {
  my ($word) = @_;
  my $v = without_substitutions($word->{v});
  my @texts = map { without_substitutions($_) } written_texts($v, 1);
  @texts = map { split ' ' } @texts if $word->{bare};
  return scalar grep { is_recursive($_) } $v, @texts;
}

sub is_recursive {
  my ($v) = @_;
  return $v =~ $RECURSIVE_SHORT || $v =~ $RECURSIVE_BRACE
    || (length $v >= $RECURSIVE_LONG_LEAST && index($RECURSIVE_LONG, $v) == 0);
}

# The words of a wrapper with its options written the way wrapper_of reads them.
sub spelled_out {
  my ($base, @w) = @_;
  splice @w, 1, 1 if $base eq 'env' && @w > 1 && $w[1]{v} eq '-';
  if ($base eq 'su' || $base eq 'runuser') {
    @w = map { $_->{v} =~ /^--command=(.*)$/s ? ({%$_, v => '-c'}, {%$_, v => $1}) : $_ } @w;
    for my $i (1 .. $#w - 1) { return ($w[0], {%{$w[$i]}, v => '-c'}, $w[$i + 1]) if $w[$i]{v} =~ $SU_STRING }
  }
  my $bundle = $BUNDLES{$base} or return @w;
  my ($plain, $valued) = @$bundle;
  my @out = shift @w;
  while (@w && $w[0]{v} =~ /^-./ && $w[0]{v} ne '--') {
    my $o = shift @w;
    my $v = $o->{v};
    if ($v =~ /^-$plain+($valued.*)$/s) { $v = "-$1" }
    if ($base eq 'xargs') {
      $v = $ANY_VALUE if $v =~ $XARGS_LONG_VALUE || $v =~ $XARGS_SHORT_VALUE;
      $v = $NO_VALUE if $v =~ $XARGS_OPTIONAL;
    }
    push @out, {%$o, v => $v};
    push @out, shift @w if @w && $v =~ /^-$valued$/;
  }
  return (@out, @w);
}

sub walk {
  my ($text, $elevated) = @_;
  my (@cmd, @piped);
  for my $t (tokens($text), {t => 'op', v => ''}) {
    # Inside [[ ]] these are part of a pattern.
    if ($t->{t} ne 'op' || ($t->{v} =~ /^[()|]$/ && in_test(@cmd))) { push @cmd, $t if $t->{t} ne 'op'; next }
    $structure = 1 unless $PLAIN_OPS{$t->{v}};
    {
      local @fed = @piped;
      command($elevated, @cmd) if @cmd;
    }
    @piped = $t->{v} eq '|' || $t->{v} eq '|&' ? (@piped, @cmd) : ();
    @cmd = ();
  }
}

sub in_test {
  my @words = grep { !$KEYWORDS{$_} } map { $_->{v} } grep { $_->{t} eq 'w' } @_;
  return @words && $words[0] eq '[[' && !grep { $_ eq ']]' } @words;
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
  } elsif ($depth == $variables_depth && $v =~ $STARTS_WITH_VARIABLE && defined $written{$1 // $2}) {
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
    if ($KEYWORDS{$v}) { $structure = 1; shift @w; shift @w if $v eq 'function'; next }
    (my $base = $v) =~ s{.*/}{};
    $folder = undef if $FOLDER_UNKNOWN{$base};
    %written = () if $RUNS_OTHER_TEXT{$base};
    @w = spelled_out($base, @w);
    my $wrapper = wrapper_of(map { $_->{v} } @w) or last;
    return if $wrapper->{nothing};
    $elevated = 1 if $ELEVATORS{$base};
    $dir = $wrapper->{dir} if defined $wrapper->{dir};
    if (defined $wrapper->{string}) {
      run_string($wrapper->{string}, scalar(grep { $_->{x} } @w), $elevated, $dir);
      return;
    }
    splice @w, 0, $wrapper->{used};
  }
  unless (@w) { unclear() if grep { $_ =~ $RM_TEXT } @bodies; return }
  (my $name = $w[0]{v}) =~ s{.*/}{};
  my @args = @w[1 .. $#w];
  my $rest = join ' ', map { $_->{x} ? $_->{v} : quoted($_->{v}) } @args;
  if ($w[0]{x}) {
    # `$CMD` or `$RM -rf x`: the rest of the words stand after what the variable holds. When nothing tells what that is, it
    # may be empty (`$SUDO rm -rf x`), and then the rest is the command.
    unclear();
    # The reader leaves the text of backticks out of the word.
    my $first = $w[0]{v} eq '' && @subs ? "\$($subs[0]{v})" : $w[0]{v};
    my @programs = $first =~ $LOOKUP ? ($1) : written_texts($first);
    @programs = ('') if !@programs && ($w[0]{bare} || $w[0]{v} eq '' || $first =~ $ALL_ELEMENTS) && $first =~ $MAY_BE_EMPTY;
    # $([ -f yarn.lock ] && echo yarn || echo npm) names its programs.
    if ($first =~ $ONLY_SUBSTITUTION && (my @printed = $first =~ /$PRINTED/g)) { @programs = @printed }
    for my $program (@programs) { walk_apart("$program $rest", $elevated, $dir) if ++$expansions <= $MOST_EXPANSIONS }
    return;
  }
  return remove($elevated, $dir, \@subs, @args) if $name =~ $RM_NAME;
  if ($name eq 'trap') { trapped($elevated, @args); return }
  if ($name eq 'cd') { change_folder(@args); return }
  if ($name eq 'pushd' || $name eq 'popd') { $cd_seen = 1; $folder = undef; return }
  if ($SHELLS{$name}) { shell($elevated, $dir, \@bodies, @args); return }
  if ($name eq 'eval') {
    my $text = join ' ', map { $_->{v} } @args;
    if (grep { $_->{x} } @args) { run_string($text, 1, $elevated) } else { walk($text, $elevated) }
    return;
  }
  unclear() if grep { $_->{v} =~ $RM_WORD || $_->{v} =~ $RM_TEXT } @args;
  unclear() if grep { $_ =~ $RM_TEXT } @bodies;
  # A function of this command that runs its arguments: run() { "$@"; }; run rm -rf x
  my $all = $ENV{TR_CMD} // '';
  if (@args && ($all =~ $RUNS_ARGUMENTS || $all =~ $EVALS_ARGUMENTS) && $all =~ /(?<![A-Za-z0-9_-])(?:\Q$name\E\s*\(\s*\)|function\s+\Q$name\E(?![A-Za-z0-9_-]))/ && ++$expansions <= $MOST_EXPANSIONS) {
    unclear();
    walk_apart($rest, $elevated, $dir);
    walk_apart(join(' ', map { $_->{v} } @args), $elevated, $dir) if $all =~ $EVALS_ARGUMENTS;
    # retry() { shift; "$@"; }
    walk_apart(join(' ', map { $_->{x} ? $_->{v} : quoted($_->{v}) } @args[1 .. $#args]), $elevated, $dir) if @args > 1 && $all =~ $SHIFTS;
  }
}

sub quoted { my ($text) = @_; $text =~ s/'/'\\''/g; return "'$text'" }

# trap 'TEXT' SIGNAL...: TEXT runs later, in this shell, so it sees the variables the command sets.
sub trapped {
  my ($elevated, @args) = @_;
  shift @args if @args && $args[0]{v} eq '--';
  return unless @args;
  local $in_trap = 1;
  local $trap_filled = $args[0]{x};
  local $variables_depth = $depth == $variables_depth ? $depth + 1 : $variables_depth;
  run_string($args[0]{v}, $args[0]{x}, $elevated);
}

# A target of an rm in a trap that the command gives no path to, such as a folder from mktemp.
sub unknown_in_trap {
  my ($word) = @_;
  return 0 unless $in_trap && ($word->{x} || ($trap_filled && $word->{v} =~ /[\$`]/));
  return 0 if defined expand($word);
  return !names_path($word->{v});
}

# What a pipe hands to a shell: heredocs, here-strings and the words of an echo or printf.
sub fed_texts {
  my (@toks) = @_;
  my @texts = map { $_->{t} eq 'hd' ? $_->{body} : $_->{v} } grep { $_->{t} eq 'hd' || $_->{t} eq 'hs' } @toks;
  my @words = map { $_->{v} } grep { $_->{t} eq 'w' } @toks;
  if (grep { $PRINTERS{$_} } @words) {
    my $text = join ' ', grep { !$PRINTERS{$_} && !/^-[neE]+$/ } @words;
    $text =~ s/\\n/\n/g;
    push @texts, $text;
  }
  return @texts;
}

sub shell {
  my ($elevated, $dir, $bodies, @args) = @_;
  my ($string, $stdin) = (0, 0);
  while (@args && $args[0]{v} =~ /^[-+]/) {
    my $o = shift(@args)->{v};
    last if $o eq '--';
    $string = 1 if $o =~ $SHELL_C;
    $stdin = 1 if $o =~ $SHELL_STDIN;
    shift @args if $o =~ $SHELL_VALUE && @args;
  }
  if ($string) {
    return unless @args;
    run_string($args[0]{v}, $args[0]{x}, $elevated, $dir);
  } elsif ($stdin || !@args || $args[0]{v} eq $STDIN_FILE) {
    walk_apart($_, $elevated, $dir) for @$bodies;
    my @texts = fed_texts(@fed) or return;
    unclear();
    walk_apart($_, $elevated, $dir) for @texts;
  } else {
    unclear() if grep { $_->{v} =~ $RM_WORD || $_->{v} =~ $RM_TEXT } @args;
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
  my ($options, $here) = (1, 0);
  my @operands;
  for my $a (@args) {
    my $v = $a->{v};
    if ($options) {
      if ($v eq '--') { $options = 0; next }
      if ($a->{x}) {
        $here = 1 if may_be_recursive($a);
        unclear() unless defined expand($a);
      } elsif ($v =~ /^-.|^\{/) {
        $here = 1 if is_recursive($v);
        unclear() if $v =~ $GLOB;
        next if $v =~ /^-/;
      }
    }
    push @operands, $a;
  }
  return unless $here;
  my $before = @operands;
  @operands = grep { !unknown_in_trap($_) } @operands;
  return if $before && !@operands;
  $recursive = 1;
  return unclear() if $elevated || !@operands;
  for my $o (@operands) {
    my $v = $o->{v};
    if ($o->{x}) {
      $v = expand($o);
      return unclear() if @$subs || !defined $v;
    } elsif ($v =~ /^~/) {
      return unclear();
    }
    return unclear() if $v eq '' || $v =~ $GLOB || $v =~ $DOTS;
    $variable_used = 1 if $home ne '' && index($v, $home) == 0;
    my $relative = $v !~ m{^/};
    if ($relative) {
      return unclear() if !defined $folder || defined $dir;
      $v = "$folder/$v";
    }
    return unclear() if $v =~ $CONTROL;
    push @targets, [$v, $relative];
  }
}

note_values($ENV{TR_CMD} // '');
walk($ENV{TR_CMD} // '', 0);
exit 0 unless $recursive;
unclear() if $variable_set && $variable_used;
unclear() if $cd_seen && $structure && grep { $_->[1] } @targets;
print $unclear ? "$UNCLEAR\n" : join('', "$SURE\n", map { "$_->[0]\n" } @targets);
