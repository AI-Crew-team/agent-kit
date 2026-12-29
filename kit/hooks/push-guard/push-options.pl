#!/usr/bin/env perl
# The reader of `git push` options that push-guard (pushes.pl) and merge-word (lands.pl) share, so that both see the same
# words as options, values and refspecs. It follows git's parse-options: `--opt=value` or the next word for an option that
# needs a value, a value attached to a short letter (`-ofoo`, `-fofoo`, `-uo foo`), `--no-` forms, a long option cut short
# while only one option starts that way, and `--` at the end of the options. The last of an option and its `--no-` form
# wins. An option git does not have, or a prefix of several, is reported: git refuses it, and the guards cannot tell what
# the words after it are. Loaded with `require`; it prints and runs nothing.
use strict;
use warnings;

# How each long option takes a value. OPTIONAL: only attached with `=`.
my ($NONE, $REQUIRED, $OPTIONAL) = (0, 1, 2);
my %LONG = (
  (map { $_ => $NONE } qw(verbose quiet all branches mirror delete tags dry-run porcelain force force-if-includes thin
    set-upstream progress prune verify follow-tags atomic ipv4 ipv6)),
  (map { $_ => $REQUIRED } qw(repo recurse-submodules receive-pack exec push-option)),
  (map { $_ => $OPTIONAL } qw(force-with-lease signed)),
);
my %NOT_NEGATABLE = map { $_ => 1 } qw(ipv4 ipv6);
my %SHORT = (v => 'verbose', q => 'quiet', d => 'delete', n => 'dry-run', f => 'force', u => 'set-upstream', 4 => 'ipv4',
  6 => 'ipv6', o => 'push-option');
my $NEGATION = 'no-';
# What a user may write as a long option: its name, or the name's negation, each with the option it stands for.
my %SPELLED = ((map { $_ => [$_, 0] } keys %LONG),
  (map { ($NEGATION . $_) => [$_, 1] } grep { !$NOT_NEGATABLE{$_} } keys %LONG));

# The option NAME stands for, as [option, negated]: itself, or the only one it starts; undef for none or several.
sub push_long_option {
  my ($name) = @_;
  return $SPELLED{$name} if $SPELLED{$name};
  my @starts = grep { index($_, $name) == 0 } keys %SPELLED;
  return @starts == 1 ? $SPELLED{$starts[0]} : undef;
}

# The words after `push`, each {v => text, x => part of it is unknown}, as {on => {option => 1 or 0}, push_options =>
# [the values of -o], repo => the word --repo names or undef, positional => [words], unknown => the option that cannot be
# read, or undef}.
sub read_push_args {
  my (@words) = @_;
  my %read = (on => {}, push_options => [], repo => undef, positional => [], unknown => undef);
  my $set = sub {
    my ($option, $negated, $value) = @_;
    $read{on}{$option} = $negated ? 0 : 1;
    if ($option eq 'repo') { $read{repo} = $negated ? undef : $value }
    elsif ($option eq 'push-option') { if ($negated) { @{$read{push_options}} = () } elsif ($value) { push @{$read{push_options}}, $value->{v} } }
  };
  while (@words) {
    my $word = shift @words;
    my $text = $word->{v};
    if ($text eq '--') { push @{$read{positional}}, @words; last }
    if ($text !~ /^-./s) { push @{$read{positional}}, $word; next }
    if ($text =~ /^--([^=]*)(=(.*))?$/s) {
      my ($name, $attached, $value) = ($1, $2, $3);
      my $found = push_long_option($name);
      if (!$found) { $read{unknown} //= "--$name"; next }
      my ($option, $negated) = @$found;
      my $given = defined $attached ? {v => $value, x => $word->{x}} : undef;
      $given //= shift @words if !$negated && $LONG{$option} == $REQUIRED;
      $set->($option, $negated, $given);
      next;
    }
    my @letters = split //, substr($text, 1);
    for my $i (0 .. $#letters) {
      my $option = $SHORT{$letters[$i]};
      if (!$option) { $read{unknown} //= "-$letters[$i]"; last }
      if ($LONG{$option} != $REQUIRED) { $set->($option, 0); next }
      my $rest = join '', @letters[$i + 1 .. $#letters];
      $set->($option, 0, $rest ne '' ? {v => $rest, x => $word->{x}} : shift @words);
      last;
    }
  }
  return \%read;
}

1;
