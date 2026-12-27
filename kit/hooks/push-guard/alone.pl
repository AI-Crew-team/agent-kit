#!/usr/bin/env perl
# Is this command line nothing but literal `cd`s and one command? push-guard (pushes.pl) and merge-word (lands.pl) ask it
# after an owner's "merge" that names an item: the hook reads the folder and the branch before the line runs, so it
# may allow only a line that cannot change them. A list of commands that change them can never be complete (git aliases,
# gh, eval, any script), so this is the list of what is allowed; everything else is refused.
# push-guard also reads a line with it (plain_commands, literal_dir) before it lets pushes through to a repository the
# owner opened.
#
#   cd PATH          a literal path: /..., ~/... or ./..., with no `..`, that is a folder now. A bare name could go
#                    through CDPATH, and `..` reads differently to the shell and to git across a symlink.
#   && ; newline     run in order in this shell. No || (skips the cd), & | ( ) { } (another shell, or concurrent).
#   2>&1, >/dev/null move output only. Any other redirection can write a file, .git/HEAD included.
#   # comment        is not run.
#   words            bare, '...' or "..." without $ ` or \, so nothing expands, globs or runs: no $( ), variables,
#                    braces or globs. $HOME and $CLAUDE_CONFIG_DIR may start the command's path: the line cannot set them,
#                    because an assignment is no allowed command.
# No env, time, command, VAR=x or other wrapper: each is a command that is not on the list.
# It runs nothing. Loaded with `require`.
use strict;
use warnings;
use File::Spec ();

my $BARE = qr{[A-Za-z0-9_./:=,@%+~#!-]};
my $OWN_VAR = qr{\$(?:HOME|CLAUDE_CONFIG_DIR|\{HOME\}|\{CLAUDE_CONFIG_DIR\})(?=/)};
my $QUIET = qr{(?:2>&1|[12]?>[ \t]*/dev/null)(?=[ \t\n;]|&&|\z)};
my $END = qr{(?:&&|;|\n)};

# The commands of line CMD, each a list of words {v => text, var => starts with a variable, tilde => starts with ~/};
# undef when the line holds anything else. A command that starts with the text OPAQUE has it as its first word
# {v => OPAQUE, opaque => 1}: the project's land string, which the owner wrote.
sub plain_commands {
  my ($s, $opaque) = @_;
  my (@all, @cmd, %w);
  my $end_word = sub { push @cmd, {%w} if %w; %w = () };
  my $end_cmd = sub { $end_word->(); push @all, [@cmd] if @cmd; @cmd = () };
  pos($s) = 0;
  while (pos($s) < length $s) {
    if (!%w) {
      if (!@cmd && defined $opaque && $opaque ne '' && $s =~ /\G\Q$opaque\E(?=[ \t\n;]|&&|\z)/gc) { push @cmd, {v => $opaque, opaque => 1}; next }
      next if $s =~ /\G$QUIET/gc || $s =~ /\G#[^\n]*/gc;
      return undef if $s =~ /\G=/gc;
      if ($s =~ /\G($OWN_VAR)/gc) { %w = (v => $1, var => 1); next }
      if ($s =~ /\G"($OWN_VAR[^"\$`\\\n]*)"/gc) { %w = (v => $1, var => 1); next }
      if ($s =~ m{\G~(?=/)}gc) { %w = (v => '~', tilde => 1); next }
    }
    if ($s =~ /\G[ \t]+/gc) { $end_word->() }
    elsif ($s =~ /\G$END/gc) { $end_cmd->() }
    elsif ($s =~ /\G($BARE+)/gc || $s =~ /\G'([^'\n]*)'/gc || $s =~ /\G"([^"\$`\\\n]*)"/gc) { $w{v} .= $1 }
    else { return undef }
  }
  $end_cmd->();
  return \@all;
}

# The folder word W names from folder BASE, when it is written out and is a folder now; else undef. NAME_OK: a path with
# no leading / ~/ or ./ is fine (git -C does not read CDPATH).
sub literal_dir {
  my ($base, $w, $home, $name_ok) = @_;
  return undef if !$w || $w->{var} || $w->{opaque};
  my $p = $w->{v};
  $p =~ s/^~/$home/ if $w->{tilde};
  return undef if $p =~ m{(?:^|/)\.\.(?:/|$)} || (!$name_ok && $p !~ m{^\.?/}) || $p eq '' || $p =~ /^-/;
  return undef unless defined $base || File::Spec->file_name_is_absolute($p);
  my $to = File::Spec->rel2abs($p, $base);
  return -d $to && -x $to ? $to : undef;
}

# The folder and the words of the one command of line CMD, run from CWD, whose other commands are all literal `cd`s;
# nothing when the line is anything else.
sub plain_run {
  my ($cmd, $cwd, $home, $opaque) = @_;
  my $all = plain_commands($cmd, $opaque) or return;
  my ($dir, $at, $words) = ($cwd);
  for my $c (@$all) {
    my ($head, @rest) = @$c;
    if (!$head->{var} && !$head->{opaque} && $head->{v} eq 'cd') {
      return unless @rest == 1;
      $dir = literal_dir($dir, $rest[0], $home);
      return unless defined $dir;
      next;
    }
    return if $words;
    ($at, $words) = ($dir, $c);
  }
  return unless $words;
  return ($at, $words);
}

1;
