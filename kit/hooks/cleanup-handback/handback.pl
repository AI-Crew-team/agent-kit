#!/usr/bin/env perl
# cleanup-handback's reader. Reads a reply (environment CH_MESSAGE) and prints "block" when a line of it hands the owner a
# command that removes a temp folder or a worktree, nothing otherwise. Such a line starts with `!` (after spaces, a list mark,
# backticks or `$`) and holds, in command position, an `rm` that aims under /tmp, /private/tmp, /var/folders or
# /private/var/folders or in a scratchpad folder (also after a `cd` to one), or a `git ... worktree remove`.
# Reads the shell with tokens() from ../push-guard/shell-reader.pl, the reader push-guard and kill-guard share, so quoted text,
# `echo rm ...` and a commit message that mentions rm stay silent. Anything it cannot read counts as no: a false block costs the
# owner a duplicate reply. Runs nothing.
use strict;
use warnings;
use File::Spec ();
use FindBin qw($RealBin);

open(STDERR, '>', File::Spec->devnull) or die;

our $home = '~';   # keep ~ as written: a home folder under a temp root must not read as one
require File::Spec->catfile($RealBin, File::Spec->updir, 'push-guard', 'shell-reader.pl') or die;

my $VERDICT = 'block';
my $TEMP_ROOT = qr{^(?:/private)?/(?:tmp|var/folders)(?:/|$)};
my $SCRATCHPAD = qr{(?:^|/)scratchpad(?:/|$)};
my $LINE_PREFIX = qr/^[\s`\$*+-]*(?:\d+[.)]\s*)?[\s`\$]*!/;
my $LINE_SUFFIX = qr/[\s`]+$/;
my %KEYWORDS = map { $_ => 1 } ('if', 'then', 'else', 'elif', 'do', 'while', 'until', '!', '{', '}', 'fi', 'done', 'esac');
my %PREFIXES = map { $_ => 1 } qw(env command exec nohup nice sudo time);
my %GIT_VALUE_OPTIONS = map { $_ => 1 } qw(-C -c --git-dir --work-tree --namespace);
my $found = 0;

sub aims_at_scratch { my ($path) = @_; return $path =~ $TEMP_ROOT || $path =~ $SCRATCHPAD }

# One simple command's words; $in_scratch is true after a `cd` to a temp or scratchpad folder in this line.
sub command {
  my ($in_scratch, @w) = @_;
  while (@w && ($w[0] =~ /^[A-Za-z_][A-Za-z0-9_]*=/ || $KEYWORDS{$w[0]} || $PREFIXES{$w[0]})) { shift @w }
  return $in_scratch unless @w;
  (my $name = shift @w) =~ s{.*/}{};
  if ($name eq 'cd') {
    my @dirs = grep { $_ !~ /^-/ } @w;
    return @dirs && aims_at_scratch($dirs[0]) ? 1 : 0;
  }
  if ($name eq 'rm') {
    my @targets = grep { $_ !~ /^-/ } @w;
    $found = 1 if grep { aims_at_scratch($_) || ($in_scratch && $_ !~ m{^(?:/|~)}) } @targets;
  } elsif ($name eq 'git') {
    while (@w && $w[0] =~ /^-/) { my $o = shift @w; shift @w if $GIT_VALUE_OPTIONS{$o} && @w }
    $found = 1 if @w >= 2 && $w[0] eq 'worktree' && $w[1] eq 'remove';
  }
  return $in_scratch;
}

sub scan_line {
  my ($text) = @_;
  my ($in_scratch, @words) = (0);
  my $flush = sub { $in_scratch = command($in_scratch, @words); @words = () };
  for my $t (tokens($text)) {
    if ($t->{t} eq 'op') { $flush->() } elsif ($t->{t} eq 'w') { push @words, $t->{v} }
  }
  $flush->();
}

for my $line (split /\n/, $ENV{CH_MESSAGE} // '') {
  next unless $line =~ s/$LINE_PREFIX//;
  $line =~ s/$LINE_SUFFIX//;
  scan_line($line);
  last if $found;
}
print "$VERDICT\n" if $found;
