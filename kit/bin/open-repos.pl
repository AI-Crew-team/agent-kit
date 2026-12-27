#!/usr/bin/env perl
# Which repositories the owner opened for pushes: the list push_guard_off_in of the machine settings file. Loaded with
# `require` by push-guard's pushes.pl; `perl open-repos.pl SETTINGS-FILE` (kit/bin/doctor) prints one line per entry,
# "opens|no US ENTRY US WHY", or "error US WHY" for a file or value that cannot be used; US is the unit separator \x1f (a
# tab would fold an empty field). An empty entry is printed as "". Reads only.
# An entry is the top folder of a git working tree, absolute or ~/..., and stands for that whole repository (its main
# folder and every linked worktree), known by the real path of its git common dir. Git is run without the variables that
# point it at another repository.
use strict;
use warnings;
use Cwd ();
use File::Basename ();
use File::Spec ();
use JSON::PP ();

my $OPEN_KEY = 'push_guard_off_in';
my $FIELD_SEP = "\x1f";
my @GIT_PLACE_VARS = qw(GIT_DIR GIT_COMMON_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_NAMESPACE
  GIT_CEILING_DIRECTORIES GIT_DISCOVERY_ACROSS_FILESYSTEM);

sub plain_git {   # plain_git DIR ARGS...: stdout lines, () on failure
  my ($dir, @args) = @_;
  local %ENV = %ENV;
  delete @ENV{@GIT_PLACE_VARS};
  # A folder that is no repository is an answer here, so git's complaint stays out of doctor's output.
  open(my $err, '>&', \*STDERR) or return ();
  open(STDERR, '>', File::Spec->devnull) or return ();
  my $started = open(my $fh, '-|', 'git', '-C', $dir, @args);
  open(STDERR, '>&', $err) or die;
  return () unless $started;
  my @out = <$fh>;
  close $fh or return ();
  chomp @out;
  return @out;
}

sub real_path {   # the real path of PATH, or undef when it does not exist
  my ($path) = @_;
  my $real = eval { Cwd::realpath($path) };
  return defined $real && -e $real ? $real : undef;
}

# The real common dir of the repository git finds from DIR (OPTS: the push's own --git-dir and the like), or undef.
sub repo_common {
  my ($dir, @opts) = @_;
  return undef unless defined $dir && -d $dir;
  my ($common) = plain_git($dir, @opts, 'rev-parse', '--git-common-dir');
  return defined $common && $common ne '' ? real_path(File::Spec->rel2abs($common, $dir)) : undef;
}

# True when the file FILE (a real path) lies in the repository COMMON that folder DIR belongs to, in any worktree of it.
# A commit there could change such a file. True as well when the worktrees cannot be listed.
sub repo_holds {
  my ($file, $dir, $common) = @_;
  my @list = plain_git($common, 'worktree', 'list', '--porcelain') or return 1;
  my @tops = ($common, (map { /^worktree (.*)$/ ? $1 : () } @list), plain_git($dir, 'rev-parse', '--show-toplevel'));
  return scalar grep { index($file, "$_/") == 0 } grep { defined } map { real_path($_) } @tops;
}

sub read_open_list {   # read_open_list FILE: ('', \@ENTRIES), or (WHY, undef)
  my ($file) = @_;
  return ('', []) unless defined $file && $file ne '' && -e $file;
  my $json;
  if (-f $file && open(my $fh, '<', $file)) {
    local $/;
    $json = eval { JSON::PP->new->utf8->decode(<$fh> // '') };
  }
  return ('cannot be read as a JSON object', undef) unless ref($json) eq 'HASH';
  return ('', []) unless exists $json->{$OPEN_KEY};
  return ("$OPEN_KEY is not a list", undef) unless ref($json->{$OPEN_KEY}) eq 'ARRAY';
  return ('', $json->{$OPEN_KEY});
}

sub same_file { my @a = stat($_[0]) or return 0; my @b = stat($_[1]) or return 0; return $a[0] == $b[0] && $a[1] == $b[1] }

sub holds_home {   # true when FOLDER is the home folder or one above it (by inode, so no spelling gets past)
  my ($folder, $at) = @_;
  while (1) {
    return 1 if same_file($folder, $at);
    my $up = File::Basename::dirname($at);
    return 0 if $up eq $at;
    $at = $up;
  }
}

my %entry_repo;
sub entry_repo {   # entry_repo ENTRY HOME: (COMMON-DIR, '') when it opens that repository, else (undef, WHY)
  my ($entry, $home) = @_;
  return resolve_entry($entry, $home) if !defined $entry || ref($entry);
  # Once a run: a long list is asked about for every folder a push runs in, and each entry starts git.
  return @{$entry_repo{join "\0", $entry, $home // ''} //= [resolve_entry($entry, $home)]};
}

sub resolve_entry {
  my ($entry, $home) = @_;
  return (undef, 'not a string') if !defined $entry || ref($entry);
  my $path = $entry;
  utf8::encode($path);
  return (undef, 'not an absolute path or one that starts with ~/') unless $path =~ m{^(?:/|~/)};
  my $user = defined $home && $home ne '' ? real_path($home) : undef;
  return (undef, 'HOME is not set to a folder') unless defined $user;
  $path =~ s{^~(?=/)}{$home};
  my $real = real_path($path);
  return (undef, 'no such folder') unless defined $real && -d $real;
  return (undef, 'the home folder or a folder above it') if holds_home($real, $user);
  my ($top) = plain_git($real, 'rev-parse', '--show-toplevel');
  return (undef, 'not the top folder of a git working tree') unless defined $top && same_file($top, $real);
  my $common = repo_common($real);
  return defined $common ? ($common, '') : (undef, 'git cannot name its repository');
}

if (!caller) {
  my ($error, $entries) = read_open_list($ARGV[0]);
  if ($error) { print join($FIELD_SEP, 'error', $error), "\n"; exit 0 }
  my $shown = JSON::PP->new->utf8->canonical->allow_nonref;
  for my $entry (@$entries) {
    my ($common, $why) = entry_repo($entry, $ENV{HOME});
    my $text = defined $entry && !ref($entry) && $entry ne '' ? "$entry" : $shown->encode($entry);
    utf8::encode($text) if utf8::is_utf8($text);
    $text =~ s/[\x00-\x1f]/?/g;
    print join($FIELD_SEP, defined $common ? 'opens' : 'no', $text, $why), "\n";
  }
}

1;
