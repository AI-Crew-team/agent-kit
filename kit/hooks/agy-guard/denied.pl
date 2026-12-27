#!/usr/bin/env perl
# agy-guard's matcher. From the environment: AG_RULES (Claude deny entries, one per line), AG_CMD (a shell command, may be
# empty), AG_PATHS (the other argument values of the tool call, one per line). Prints the first entry that applies, else
# nothing. Nothing is run.
#   Bash(P)  P, where * is any text, against each command of AG_CMD: its words joined by one space, the program without its
#            folder. Commands inside $( ), bash -c, eval and a heredoc or pipe fed to a shell count too.
#   Read(P)  P against each path of AG_PATHS and each word or input redirection of a command, whatever the case. A pattern
#            anchored at the settings folder (/name) or with no folder matches by file name. A word with .. is also read
#            joined to AG_CWD and resolved. A shell word with whitespace is a path only when it starts with /, ~, . or $, or names
#            a file that exists in AG_CWD: any other is prose ("docs: explain apps/web/.env") and is not matched.
use strict;
use warnings;
use File::Spec ();
use FindBin qw($RealBin);

our $home = $ENV{HOME} // '';
require File::Spec->catfile($RealBin, File::Spec->updir, 'push-guard', 'shell-reader.pl') or die;

my $ASSIGNMENT = qr/^[A-Za-z_][A-Za-z0-9_]*\+?=/;
my %SHELLS = map { $_ => 1 } qw(bash sh zsh dash ksh);
my %SKIP = map { $_ => 1 } ('if', 'then', 'else', 'elif', 'do', 'while', 'until', '!', '{', '}',
  qw(env sudo nice exec xargs timeout time command nohup builtin noglob nocorrect coproc));

my (@bash, @read);
for my $rule (split /\n/, $ENV{AG_RULES} // '') {
  if ($rule =~ /^Bash\((.*)\)$/) {
    my $re = join '.*', map { quotemeta } split /\*/, $1, -1;
    push @bash, [qr/^$re$/s, $rule];
  } elsif ($rule =~ /^Read\((.*)\)$/) {
    my $p = $1;
    $p =~ s{^~/}{$home/} or $p =~ s{^/(?=[^/]*$)}{};
    my $re = join '', map { $_ eq '**' ? '.*' : $_ eq '*' ? '[^/]*' : quotemeta } split /(\*\*|\*)/, $p;
    push @read, [qr{(?:^|/)$re/?$}i, $rule];
  }
}

sub hit { my ($rule) = @_; print "$rule\n"; exit 0 }

# The word read against AG_CWD with . and .. resolved, when it holds a .. segment and there is a folder.
sub resolved {
  my ($p) = @_;
  my $cwd = $ENV{AG_CWD} // '';
  return () unless $p =~ m{(?:^|/)\.\.(?:/|$)} && $cwd ne '';
  my @out;
  for my $seg (split m{/}, $p =~ m{^/} ? $p : "$cwd/$p") {
    if ($seg eq '..') { pop @out } elsif ($seg ne '' && $seg ne '.') { push @out, $seg }
  }
  return '/' . join('/', @out);
}

# A word with whitespace is prose, unless it starts like a path or is one, seen from the command's folder.
sub prose {
  my ($p) = @_;
  return 0 unless $p =~ /\s/ && $p !~ m{^[/~.\$]};
  my $cwd = $ENV{AG_CWD} // '';
  return !-e ($cwd eq '' ? $p : "$cwd/$p");
}

sub check_path {
  my ($word, $is_path) = @_;
  # --file=PATH and curl's @PATH name a file too.
  for my $p ($word, $word =~ /^[^=]*=(.+)$/s ? $1 : ()) {
    (my $bare = $p) =~ s/^\@//;
    next if !$is_path && prose($bare);
    for my $form ($bare, resolved($bare)) {
      for (@read) { hit($_->[1]) if $form =~ $_->[0] }
    }
  }
}

sub check_shell {
  my ($text) = @_;
  check_path($1) while $text =~ /(?<!<)<(?![<(&])[ \t]*["']?([^\s"'<>|;&()]+)/g;
  my (@cmd, @fed);
  for my $t (tokens($text), {t => 'op', v => ''}) {
    if ($t->{t} ne 'op') { push @cmd, $t; next }
    check_command(\@fed, @cmd);
    if ($t->{v} eq '|' || $t->{v} eq '|&') { push @fed, @cmd } else { @fed = () }
    @cmd = ();
  }
}

sub fed_text { return map { $_->{t} eq 'hd' ? $_->{body} : $_->{v} } grep { $_->{t} eq 'hd' || $_->{t} eq 'hs' } @_ }

sub check_command {
  my ($fed, @toks) = @_;
  check_shell($_->{v}) for grep { $_->{t} eq 'sub' } @toks;
  my @w = map { $_->{v} } grep { $_->{t} eq 'w' } @toks;
  check_path($_) for @w;
  while (@w && ($w[0] =~ $ASSIGNMENT || $SKIP{$w[0]} || $w[0] =~ /^-/)) {
    my $skipped = shift @w;
    shift @w if $skipped =~ /^-[ug]$/;   # sudo -u NAME, env -u NAME: the next word is its value
  }
  return unless @w;
  (my $name = $w[0]) =~ s{.*/}{};
  my @args = @w[1 .. $#w];
  my $line = join ' ', $name, @args;
  for (@bash) { hit($_->[1]) if $line =~ $_->[0] }
  return check_shell(join ' ', @args) if $name eq 'eval';
  return unless $SHELLS{$name};
  for my $i (0 .. $#args - 1) { check_shell($args[$i + 1]) if $args[$i] =~ /^-[A-Za-z]*c[A-Za-z]*$/ }
  check_shell($_) for fed_text(@toks), fed_text(@$fed),
    join(' ', map { $_->{v} } grep { $_->{t} eq 'w' && $_->{v} !~ /^(?:echo|printf|-.*|%.*)$/ } @$fed);
}

check_path($_, 1) for split /\n/, $ENV{AG_PATHS} // '';
check_shell($ENV{AG_CMD} // '');
