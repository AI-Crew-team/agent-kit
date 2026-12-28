#!/usr/bin/env perl
# push-guard's reader. Finds each `git push` that a Bash command runs, works out the branches it would update, and
# prints one JSON line per push that touches a long-lived branch:
#   {"verdict": "deny", "branch": B, "reason": TEXT}   always refused
#   {"verdict": "dev", "branch": B, "reason": TEXT}    the adapter's dev branch, non-forced: refused unless the owner
#                                                     typed "merge" in this session (run.sh checks that). "commits"
#                                                     lists, per commit the push adds, the ids of its Refs trailer;
#                                                     null when the hook cannot tell which commits those are.
#                                                     "alone" is true when the line holds nothing but the push and
#                                                     literal `cd`s (alone.pl)
#   {"verdict": "tag", "tag": NAME, "sha": COMMIT, "dir": FOLDER, "remote": R, "branch": "", "reason": ""}   a push that
#                                                     creates tag NAME: run.sh asks tags.sh whether the owner's word and the
#                                                     review open it. A tag push that no word opens (--tags, --follow-tags
#                                                     with an annotated tag to take along, a wildcard, forced or deleting, a
#                                                     tag this line makes, a line that holds more than the push) is a "deny".
# Prints nothing for a push that only updates short-lived branches, and for a command that runs no push.
# A line may instead pass whole, with no output, when it pushes only from repositories the owner opened
# (kit/bin/open-repos.pl): see opened_line. Every other line is judged as above, and a result of a push from an opened
# repository, or of a line started in one, carries "hint": the form that would pass.
# Input, from the environment: PG_CMD (the command), PG_CWD (its folder), PG_LIB (kit/bin/lib.sh, for project_config),
# PG_SETTINGS (the machine settings file), PG_SESSION_CWD (the session's folder, set only when a wrapper gives it apart from
# the command's folder; unset means PG_CWD is the session's folder).
# Reads the shell the way bash does (shell-reader.pl, shared with kill-guard) for what matters here: quotes, escapes, comments, heredocs, here-strings,
# redirections, ; && || | & newlines, ( ) { }, $( ) and backticks, cd and pushd, env and other prefix commands,
# bash -c and eval. A word built from a variable or a command's output is unknown, and so is a push it names.
# Nothing is run except read-only git commands (rev-parse, config, show-ref, symbolic-ref, for-each-ref, remote).
use strict;
use warnings;
use JSON::PP ();
use File::Spec ();
use FindBin qw($RealBin);

open(STDERR, '>', File::Spec->devnull) or die;
$ENV{GIT_TERMINAL_PROMPT} = 0;
$ENV{GIT_OPTIONAL_LOCKS} = 0;

my @STATIC_LONG_LIVED = qw(main master develop dev release production prod staging);
my $RELEASE_PATTERN = qr{^release/};
my %SHELLS = map { $_ => 1 } qw(bash sh zsh dash ksh);
my %KEYWORDS = map { $_ => 1 } ('if', 'then', 'else', 'elif', 'do', 'while', 'until', '!', '{', '}', 'fi', 'done', 'esac');
my %GIT_VALUE_OPTS = map { $_ => 1 } qw(-C -c --git-dir --work-tree --namespace --config-env --super-prefix);
my $DEFAULT_REMOTE = 'origin';
my $DEFAULT_PUSH_MODE = 'simple';
# The hook's own GIT_* variables that cannot move git to another repository. git config reads GIT_CONFIG_*, so the
# submodule check sees what they set. Every other one keeps the guard on.
my $HARMLESS_GIT_ENV = qr{^GIT_(?:(?:EDITOR|SEQUENCE_EDITOR|PAGER|ASKPASS|SSH|SSH_COMMAND|TERMINAL_PROMPT|OPTIONAL_LOCKS|MERGE_AUTOEDIT)$|(?:AUTHOR_|COMMITTER_|CONFIG_|TRACE))};
my $RECURSE_ARG = qr{^--recu};   # --recurse-submodules, however git lets it be cut short
my $RECURSE_OFF = '--recurse-submodules=no';
my $NO_RECURSE_ARG = qr{^--no-recurse};
my $NO_RECURSE = qr{^(?:check|no|false|off|0)$}i;
my $OPENED_HINT = " To push to a repository the owner opened, run the push as its own command: `git -C <folder> push <remote> <branch>`, with nothing else in the line but literal `cd`s and other such pushes; a push that takes submodules along stays guarded. Only the owner can open the guard for a repository, in their machine settings; never change those settings yourself.";
my $HEADS = 'refs/heads/';
my $TAGS = 'refs/tags/';
my $REFS = 'refs/';
my $SHORT_REF = qr{^(?:heads|tags)/.};   # git reads these as the ref under refs/
my $RELEASE_HEADS = "${HEADS}release/";

our $home = $ENV{HOME} // '';
my $lib = $ENV{PG_LIB} // '';
my $start_cwd = $ENV{PG_CWD} // '';
my $settings = $ENV{PG_SETTINGS} // '';
my $session_cwd = $ENV{PG_SESSION_CWD};
my $pushed_opened;   # a push that was judged runs in an opened repository
my @results;
my $rewrites;   # an earlier git command of this line changes commits, so the push's commits are not yet what they will be
my %made_tags;   # the tags an earlier git command of this line creates; "?" when a name cannot be read
my %TAG_READS = map { $_ => 1 } qw(-l --list -d --delete -v --verify --contains --no-contains --points-at --merged --no-merged);
my %TAG_VALUES = map { $_ => 1 } qw(-m --message -F --file -u --local-user);
my $TAG_HOW = 'Push one tag by its name, as its own command: `git push <remote> <tag>`.';
my $OWN_TERMINAL = 'The owner does that in their own terminal.';
my %HISTORY_SUBS = map { $_ => 1 } qw(am branch cherry-pick commit merge pull rebase reset revert update-ref);

# --- the shell reader: shell-reader.pl, next to this file, holds tokens() -----------------------------------------

require File::Spec->catfile($RealBin, 'shell-reader.pl') or die;
require File::Spec->catfile($RealBin, 'alone.pl') or die;
require File::Spec->catfile($RealBin, 'push-options.pl') or die;
require File::Spec->catfile($RealBin, '..', '..', 'bin', 'open-repos.pl') or die;

# Flags a push may carry after a "merge" that names an item: none changes which commits go where. --receive-pack and
# --exec run a program, --repo, --all, --mirror and --tags change what is pushed.
my %PLAIN_PUSH_FLAGS = map { $_ => 1 } qw(-u --set-upstream -q --quiet -v --verbose --porcelain --no-verify --atomic);
# Push words that surely take no value, so the word after one is read as git reads it. Not a list of the options that do
# take one: git accepts them cut short and bundled, so such a list is never complete.
my %VALUELESS_PUSH_FLAGS = (%PLAIN_PUSH_FLAGS, map { $_ => 1 } qw(-f --force --force-with-lease --force-if-includes
  --all --branches --mirror -d --delete --tags --follow-tags -n --dry-run --prune --thin --no-thin --progress
  --no-progress -4 --ipv4 -6 --ipv6 --no-recurse-submodules), $RECURSE_OFF);
my $VALUE_ATTACHED = qr{^--[^=]+=};

# True when the line is only literal `cd`s and one `git [-C PATH] [--no-pager] push` with flags from the list above.
sub plain_push {
  my ($cmd) = @_;
  my ($dir, $words) = plain_run($cmd, $start_cwd, $home) or return 0;
  my ($git, @w) = @$words;
  return 0 if $git->{var} || ($git->{v} ne 'git' && $git->{v} ne '/usr/bin/git');
  while (@w && $w[0]{v} =~ /^(?:-C|--no-pager)$/) {
    next if shift(@w)->{v} ne '-C';
    $dir = literal_dir($dir, shift @w, $home, 1);
    return 0 unless defined $dir;
  }
  return 0 unless @w && shift(@w)->{v} eq 'push';
  return !grep { $_->{var} || ($_->{v} =~ /^-/ && !$PLAIN_PUSH_FLAGS{$_->{v}}) } @w;
}

# True when the line is only literal `cd`s and one `git [-C PATH] push`, whatever its flags: what a tag push must be, so
# that what the hook read is what is pushed.
sub plain_tag_push {
  my ($cmd) = @_;
  my ($dir, $words) = plain_run($cmd, $start_cwd ne '' ? $start_cwd : undef, $home) or return 0;
  my ($git, @w) = @$words;
  return 0 if $git->{var} || ($git->{v} ne 'git' && $git->{v} ne '/usr/bin/git');
  while (@w && $w[0]{v} =~ /^(?:-C|--no-pager)$/) {
    next if shift(@w)->{v} ne '-C';
    $dir = literal_dir($dir, shift @w, $home, 1);
    return 0 unless defined $dir;
  }
  return @w && shift(@w)->{v} eq 'push' && !grep { $_->{var} } @w;
}

# Walks shell text with DIR as the folder it starts in (undef when unknown). Returns the folder it ends in.
sub walk {
  my ($text, $dir) = @_;
  my @stack;
  my @cmd;
  my $flush = sub { my @c = @cmd; @cmd = (); $dir = command(\@c, $dir) };
  for my $t (tokens($text)) {
    if ($t->{t} eq 'op') {
      $flush->();
      if ($t->{v} eq '(') { push @stack, $dir }
      elsif ($t->{v} eq ')') { $dir = pop @stack if @stack }
      next;
    }
    push @cmd, $t;
  }
  $flush->();
  return $dir;
}

sub join_dir {   # join_dir BASE PATH: PATH against BASE; undef when either is unknown
  my ($base, $p) = @_;
  return undef unless defined $p;
  return $p if File::Spec->file_name_is_absolute($p);
  return undef unless defined $base;
  return File::Spec->catdir($base, $p);
}

# One simple command. Returns the folder for the commands after it.
sub command {
  my ($toks, $dir) = @_;
  my @w = grep { $_->{t} eq 'w' } @$toks;
  my @bodies = map { $_->{t} eq 'hd' ? $_->{body} : $_->{v} } grep { $_->{t} eq 'hd' || $_->{t} eq 'hs' } @$toks;
  walk($_->{v}, $dir) for grep { $_->{t} eq 'sub' } @$toks;
  my $xargs = 0;
  my ($outer, $moved) = ($dir, 0);   # env -C runs one command elsewhere
  while (@w) {
    my $v = $w[0]{v};
    if ($v =~ /^[A-Za-z_][A-Za-z0-9_]*\+?=/) { shift @w; next }
    if ($KEYWORDS{$v}) { shift @w; next }
    if ($v eq 'for' || $v eq 'case' || $v eq 'select' || $v eq 'function') { return $dir }
    (my $base = $v) =~ s{.*/}{};
    my $wrapper = wrapper_of(map { $_->{v} } @w) or last;
    return $dir if $wrapper->{nothing};
    $xargs = 1 if $base eq 'xargs';
    if (defined $wrapper->{dir}) {
      $dir = $wrapper->{dir} =~ /[\$`]/ ? undef : join_dir($dir, $wrapper->{dir});
      $moved = 1;
    }
    if (defined $wrapper->{string}) { walk($wrapper->{string}, $dir); return $outer }
    splice @w, 0, $wrapper->{used};
  }
  return $dir unless @w;
  (my $name = $w[0]{v}) =~ s{.*/}{};
  my @args = @w[1 .. $#w];
  if ($name eq 'cd' || $name eq 'pushd') {
    shift @args while @args && $args[0]{v} =~ /^-[LPe@]+$/;
    return $home if !@args;
    return undef if $args[0]{x} || $args[0]{v} eq '-';
    return join_dir($dir, $args[0]{v});
  }
  return undef if $name eq 'popd';
  if ($SHELLS{$name}) {
    my $c = 0;
    while (@args && $args[0]{v} =~ /^[-+]/) {
      my $o = shift(@args)->{v};
      if ($o =~ /^-[A-Za-z]*c[A-Za-z]*$/) { $c = 1; last }
      shift @args if $o =~ /^[-+]o$/ && @args;
    }
    if ($c) { walk($args[0]{v}, $dir) if @args }
    elsif (!@args) { walk($_, $dir) for @bodies }
    return $dir;
  }
  if ($name eq 'eval') { my $after = walk(join(' ', map { $_->{v} } @args), $dir); return $moved ? $outer : $after }
  if ($name eq 'git') { git_command(\@args, $dir, $xargs) }
  return $moved ? $outer : $dir;
}

# --- git ------------------------------------------------------------------------------------------------------------

sub git_command {
  my ($args, $dir, $xargs) = @_;
  my @a = @$args;
  my (@cfg, @opts);
  my $gd = $dir;
  while (@a) {
    my $o = $a[0]{v};
    last unless $o =~ /^-/;
    shift @a;
    if ($GIT_VALUE_OPTS{$o}) {
      my $val = shift @a;
      last unless $val;
      if ($o eq '-C') { $gd = $val->{x} ? undef : ($val->{v} eq '' ? $gd : join_dir($gd, $val->{v})) }
      elsif ($o eq '-c') { push @cfg, $val->{v} }
      else { push @opts, "$o=$val->{v}" }
    } elsif ($o =~ /^--(git-dir|work-tree|namespace)=/) { push @opts, $o }
  }
  return unless @a && !$a[0]{x};
  my $sub = shift(@a)->{v};
  my $ctx = {dir => $gd, cfg => \@cfg, opts => \@opts};
  if ($sub eq 'switch' || $sub eq 'checkout') { branch_change($ctx, $sub, \@a) }
  elsif ($sub eq 'worktree') { worktree_add($ctx, \@a) }
  elsif ($sub eq 'tag') { tag_made(\@a) }
  elsif ($sub eq 'push') { $pushed_opened ||= opened($ctx); push_command(\@a, $gd, \@cfg, \@opts, $xargs) }
  $rewrites = 1 if $HISTORY_SUBS{$sub};
  return;
}

# The tag `git tag` with ARGS creates, noted for a push later in the line.
sub tag_made {
  my ($args) = @_;
  my @a = @$args;
  my @names;
  while (@a) {
    my $t = shift @a;
    my $v = $t->{v};
    return if $TAG_READS{$v};
    if ($TAG_VALUES{$v}) { shift @a; next }
    push @names, $t unless $v =~ /^-/;
  }
  return unless @names;
  $made_tags{$names[0]{x} ? '?' : $names[0]{v}} = 1;
}

sub tag_deny {
  my ($why) = @_;
  push @results, {verdict => 'deny', branch => '', reason => "push-guard: $why"};
}

# The annotated tags `--follow-tags` would take along with the commits SRCS: every one they reach. What the remote already
# has cannot be told without asking it.
sub follows {
  my ($ctx, @srcs) = @_;
  for my $src (@srcs) {
    return 1 if grep { $_ eq 'tag' } git_out($ctx, 'for-each-ref', '--format=%(objecttype)', "--merged=$src", $TAGS);
  }
  return 0;
}

# True when NAME is no commit here and no branch of REMOTE.
sub names_nothing {
  my ($ctx, $remote, $name) = @_;
  return !git_ok($ctx, 'rev-parse', '--verify', '--quiet', "$name^{commit}") && !git_ok($ctx, 'show-ref', '--verify', '--quiet', "refs/remotes/$remote/$name");
}

# --- branch changes earlier in the same command ------------------------------------------------------------------------
# A switch, checkout or worktree add before the push changes the branch the push reads. The new branch is kept per
# repository (its top folder; a worktree that does not exist yet, by its path): {name => B} or {name => undef, why => W}
# when the hook cannot read it. Kept for the whole command, subshells included: a switch changes the repository, not the
# shell, so it holds after the subshell ends.
my %branch_of;

sub repo_key {   # the key for folder DIR: its top folder when git knows it, else the path itself
  my ($ctx, $dir) = @_;
  return undef unless defined $dir;
  if (-d $dir) {
    my ($top) = git_out({%$ctx, dir => $dir}, 'rev-parse', '--show-toplevel');
    return $top if defined $top && $top ne '';
  }
  return File::Spec->canonpath($dir);
}

sub set_branch {   # set_branch CTX NAME-OR-UNDEF WHY [REPO]
  my ($ctx, $name, $why, $repo) = @_;
  my $key = repo_key($ctx, $ctx->{dir});
  return unless defined $key;
  $branch_of{$key} = {name => $name, why => $why, repo => $repo};
}

sub branch_change {
  my ($ctx, $sub, $args) = @_;
  my @a = @$args;
  my ($create, @pos, $detach, $paths);
  while (@a) {
    my $t = shift @a;
    my $v = $t->{v};
    if ($v eq '--') { $paths = 1; last }
    if ($v =~ /^(?:-[bBc]|-C|--create|--force-create|--orphan)$/ && !($sub eq 'checkout' && $v eq '-C')) {
      my $n = shift @a;
      return set_branch($ctx, undef, 'a variable names the new branch') if !$n || $n->{x};
      $create = $n->{v}; next;
    }
    if ($v =~ /^--(?:create|force-create|orphan)=(.+)$/) { return set_branch($ctx, undef, 'a variable names the new branch') if $t->{x}; $create = $1; next }
    if ($v eq '--detach' || ($v eq '-d' && $sub eq 'switch')) { $detach = 1; next }
    if ($v eq '-') { return set_branch($ctx, undef, '`-` switches to a branch the hook cannot read') }
    if ($v =~ /^-/) { next }
    push @pos, $t;
  }
  return if $paths && !defined $create && !$detach;   # checkout [REF] -- PATH changes files, not the branch
  return set_branch($ctx, $create, undef) if defined $create;
  return set_branch($ctx, undef, 'the command before the push detaches HEAD') if $detach;
  return unless @pos;
  my $t = $pos[0];
  return set_branch($ctx, undef, 'a variable names the branch it switches to') if $t->{x};
  my $n = $t->{v};
  if ($sub eq 'checkout' && @pos == 1 && defined $ctx->{dir} && -e File::Spec->catfile($ctx->{dir}, $n)
    && !git_ok($ctx, 'show-ref', '--verify', '--quiet', "$HEADS$n")) { return }   # checkout FILE
  return set_branch($ctx, undef, 'checkout of a tag or commit detaches HEAD')
    if $sub eq 'checkout' && !git_ok($ctx, 'show-ref', '--verify', '--quiet', "$HEADS$n")
      && !git_out($ctx, 'for-each-ref', '--count=1', "refs/remotes/*/$n") && git_ok($ctx, 'rev-parse', '--verify', '--quiet', "$n^{commit}");
  return set_branch($ctx, $n, undef);
}

sub worktree_add {   # git worktree add [-b|-B NAME] [--detach] DIR [COMMIT-ISH]
  my ($ctx, $args) = @_;
  my @a = @$args;
  return unless @a && $a[0]{v} eq 'add';
  shift @a;
  my ($create, $detach, @pos);
  while (@a) {
    my $t = shift @a;
    my $v = $t->{v};
    if ($v eq '-b' || $v eq '-B') { my $n = shift @a; $create = $n ? ($n->{x} ? '' : $n->{v}) : ''; next }
    if ($v eq '--detach') { $detach = 1; next }
    if ($v eq '--reason' || $v eq '--orphan') { shift @a; next }
    next if $v =~ /^-/;
    push @pos, $t;
  }
  return unless @pos;
  return if $pos[0]{x};
  my $path = join_dir($ctx->{dir}, $pos[0]{v});
  return unless defined $path;
  my $wt = {%$ctx, dir => $path};
  my $repo = $ctx->{dir};
  if (defined $create) { return set_branch($wt, $create eq '' ? undef : $create, 'a variable names the new branch', $repo) }
  return set_branch($wt, undef, 'the new worktree has a detached HEAD', $repo) if $detach;
  if (@pos > 1) {
    return set_branch($wt, undef, 'a variable names the worktree branch', $repo) if $pos[1]{x};
    my $n = $pos[1]{v};
    return set_branch($wt, $n, undef, $repo) if git_ok($ctx, 'show-ref', '--verify', '--quiet', "$HEADS$n");
    return set_branch($wt, undef, 'the new worktree has a detached HEAD', $repo);
  }
  (my $base = $path) =~ s{.*/}{};
  return set_branch($wt, $base, undef, $repo);
}

my %git_ctx;
sub git_out {   # git_out CTX ARGS...: stdout lines, () on failure
  my ($ctx, @args) = @_;
  return () unless defined $ctx->{dir};
  my @cmd = ('git', '-C', $ctx->{dir}, (map { ('-c', $_) } @{$ctx->{cfg}}), @{$ctx->{opts}}, @args);
  open(my $fh, '-|', @cmd) or return ();
  my @out = <$fh>;
  close $fh or return ();
  chomp @out;
  return @out;
}
sub git_ok { my ($ctx, @args) = @_; return 0 unless defined $ctx->{dir}; my @r = git_out($ctx, @args); return $? == 0 }
sub git_config { my ($ctx, $key) = @_; my @v = git_out($ctx, 'config', '--get', $key); return $v[-1] }

# The long-lived branch names for a push from CTX to REMOTE: the fixed ones, the adapter's, the remote's default.
sub long_lived {
  my ($ctx, $remote) = @_;
  my %ll = map { $_ => 1 } @STATIC_LONG_LIVED;
  my @remotes = git_out($ctx, 'remote');
  @remotes = ($DEFAULT_REMOTE) unless @remotes;
  my $adapter = $ctx->{adapter};
  if ($adapter) {
    for my $env (values %{ref($adapter->{environments}) eq 'HASH' ? $adapter->{environments} : {}}) {
      $ll{$env->{branch}} = 1 if ref($env) eq 'HASH' && defined $env->{branch} && !ref($env->{branch}) && $env->{branch} ne '';
    }
    my $base = $adapter->{base};
    if (defined $base && !ref($base) && $base ne '') {
      $base =~ s{^refs/heads/}{} or $base =~ s{^refs/remotes/[^/]+/}{} or do { for my $r (@remotes) { last if $base =~ s{^\Q$r\E/}{} } };
      $ll{$base} = 1;
    }
  }
  if (defined $remote) {
    my ($head) = git_out($ctx, 'symbolic-ref', '-q', "refs/remotes/$remote/HEAD");
    $ll{$1} = 1 if defined $head && $head =~ m{^refs/remotes/\Q$remote\E/(.+)$};
  }
  return \%ll;
}
sub is_long_lived { my ($ll, $b) = @_; return $ll->{$b} || $b =~ $RELEASE_PATTERN }

sub adapter_for {   # the parsed agent-kit.json for folder DIR, or undef
  my ($dir) = @_;
  return undef unless $lib && -f $lib;
  my $d = defined $dir && -d $dir ? $dir : File::Spec->rootdir;
  open(my $fh, '-|', 'bash', '-c', 'cd "$1" && source "$2" >/dev/null 2>&1 && project_config', 'push-guard', $d, $lib) or return undef;
  my $path = <$fh>;
  close $fh;
  return undef unless defined $path;
  chomp $path;
  open(my $af, '<', $path) or return undef;
  local $/;
  my $j = eval { JSON::PP->new->decode(<$af>) };
  return ref($j) eq 'HASH' ? $j : undef;
}

# The ids each commit's Refs trailer lists, for the commits SRCS add to BRANCH on REMOTE; undef when unknown.
sub pushed_refs {
  my ($ctx, $remote, $branch, @srcs) = @_;
  return undef if $rewrites || !@srcs;
  my $tracking = "refs/remotes/$remote/$branch";
  return undef unless git_ok($ctx, 'show-ref', '--verify', '--quiet', $tracking);
  my @lines = git_out($ctx, 'log', '--format=@%(trailers:key=Refs,valueonly=true,separator=%x2C)', @srcs, "^$tracking", '--');
  return undef if $?;
  return [map { [map { (my $id = $_) =~ s/^#//; $id } grep { $_ ne '' } split /[,\s]+/, substr($_, 1)] } grep { /^@/ } @lines];
}

# The local branches a matching push updates on REMOTE. Where that cannot be told (a URL, or a remote with no tracking
# branch here), every local branch may be one.
sub matching_heads {
  my ($ctx, $remote) = @_;
  my @local = git_out($ctx, 'for-each-ref', '--format=%(refname)', $HEADS);
  my $tracking = "refs/remotes/$remote/";
  my %there = map { substr($_, length $tracking) => 1 } git_out($ctx, 'for-each-ref', '--format=%(refname)', $tracking);
  return @local unless %there && grep { $_ eq $remote } git_out($ctx, 'remote');
  return grep { $there{substr($_, length $HEADS)} } @local;
}

# NAME as git resolves it: `tags/v9` is refs/tags/v9 and `heads/main` is refs/heads/main, unless a branch here or on REMOTE
# has that whole name.
sub qualified {
  my ($ctx, $remote, $name) = @_;
  return $name unless defined $name && $name =~ $SHORT_REF;
  return $name if git_ok($ctx, 'show-ref', '--verify', '--quiet', "$HEADS$name")
    || git_ok($ctx, 'show-ref', '--verify', '--quiet', "${REFS}remotes/$remote/$name");
  return "$REFS$name";
}

# True when the wildcard ref PATTERN can match a ref that starts with PREFIX.
sub reaches {
  my ($pattern, $prefix) = @_;
  (my $before = $pattern) =~ s/\*.*//s;
  return index($before, $prefix) == 0 || index($prefix, $before) == 0;
}

sub unknown {
  my ($why) = @_;
  push @results, {verdict => 'deny', branch => '', reason => "push-guard: cannot tell which branch this push updates: $why. Run it again as an explicit `git push <remote> <branch>`, with the short-lived branch name written out, and open a pull request from that branch. Agents never push to a long-lived branch."};
}

# --- repositories the owner opened -----------------------------------------------------------------------------------

my ($open_list, %open_for);
sub open_list { return @{$open_list //= (read_open_list($settings))[1] // []} }

# True when CTX's folder belongs to a repository on the owner's list, and no commit there or in the session's repository
# can change the settings file that says so.
sub opened {
  my ($ctx) = @_;
  return 0 if !defined $ctx->{dir} || !open_list() || grep { /^GIT_/ && !/$HARMLESS_GIT_ENV/ } keys %ENV;
  return $open_for{join "\0", $ctx->{dir}, @{$ctx->{opts}}} //= do {
    my $common = repo_common($ctx->{dir}, @{$ctx->{opts}});
    my $file = defined $common ? real_path($settings) : undef;
    # A session folder that cannot be read leaves its repository unknown, so nothing opens.
    my $session = $session_cwd // $start_cwd;
    my $unknown = !($session =~ m{^/} && -d $session);
    defined $file && (grep { my ($repo) = entry_repo($_, $home); defined $repo && $repo eq $common } open_list())
      && !$unknown && !repo_holds($file, $ctx->{dir}, $common)
      && !(grep { my $repo = repo_common($_); defined $repo && repo_holds($file, $_, $repo) } grep { defined } $start_cwd, $session_cwd) ? 1 : 0;
  };
}

# True when the push also pushes submodules, which are other repositories. A flag that says no decides (opened_line lets
# no other --recurse-submodules argument get here), else the config of the folder. The flag counts only where it cannot be
# the value of the option before it, as in `-o --no-recurse-submodules`.
sub pushes_submodules {
  my ($ctx, @args) = @_;
  my $before;   # undef: the word before is `push`
  for my $v (map { $_->{v} } @args) {
    last if $v eq '--';
    return 0 if ($v eq $RECURSE_OFF || $v =~ $NO_RECURSE_ARG)
      && (!defined $before || $before !~ /^-/ || $VALUELESS_PUSH_FLAGS{$before} || $before =~ $VALUE_ATTACHED);
    $before = $v;
  }
  return scalar grep { defined && !/$NO_RECURSE/ } map { scalar git_config($ctx, $_) } qw(push.recurseSubmodules submodule.recurse);
}

# True when line CMD holds nothing but literal `cd`s and `git [-C PATH] push ...` (alone.pl's plain_commands), at least one
# push, and every push runs in an opened repository. This is a list of what may stand in the line: a list of what makes a
# line uncertain can never be complete.
sub opened_line {
  my ($cmd) = @_;
  return 0 unless open_list();
  my $all = plain_commands($cmd) or return 0;
  my $dir = $start_cwd ne '' ? $start_cwd : undef;
  # The folder PATH names, or undef. A ~ the shell leaves as it is would name another folder than git or cd read here.
  my $folder = sub {
    my ($path, $name_ok) = @_;
    return undef if !$path || ($path->{v} =~ /^~/ && !$path->{tilde});
    return literal_dir($dir, $path, $home, $name_ok);
  };
  my $pushes = 0;
  for my $c (@$all) {
    my ($head, @rest) = @$c;
    return 0 if $head->{var};
    if ($head->{v} eq 'cd') {
      return 0 unless @rest == 1 && defined($dir = $folder->($rest[0]));
      next;
    }
    return 0 unless $head->{v} eq 'git';
    my $at = $dir;
    if (@rest && $rest[0]{v} eq '-C') {
      (undef, my $path) = splice @rest, 0, 2;
      $at = $folder->($path, 1);
    }
    return 0 unless @rest && shift(@rest)->{v} eq 'push';
    return 0 if grep { $_->{v} =~ $RECURSE_ARG && $_->{v} ne $RECURSE_OFF } @rest;
    my $ctx = {dir => $at, cfg => [], opts => []};
    return 0 unless opened($ctx) && !pushes_submodules($ctx, @rest);
    $pushes++;
  }
  return $pushes > 0;
}

sub push_command {
  my ($args, $gd, $cfg, $opts, $xargs) = @_;
  my $read = read_push_args(@$args);
  my $on = $read->{on};
  return unknown("git has no single option `$read->{unknown}`, so the words after it cannot be read") if defined $read->{unknown};
  my $force = $on->{force} || $on->{'force-with-lease'} || 0;
  my $delete = $on->{delete} || 0;
  my $all = $on->{all} || $on->{branches} || 0;
  my ($mirror, $tags, $prune, $repo) = ($on->{mirror}, $on->{tags}, $on->{prune}, $read->{repo});
  my @pos = @{$read->{positional}};
  return if $on->{'dry-run'};
  my $remote_t = $repo || shift @pos;
  return unknown('xargs adds its arguments from its input') if $xargs;
  return unknown('a variable or a command\'s output names the remote or the branch') if grep { $_->{x} } grep { defined } ($remote_t, @pos);
  my $ctx = {dir => $gd, cfg => $cfg, opts => $opts};
  my $over = %branch_of ? $branch_of{repo_key($ctx, $gd) // ''} : undef;
  $ctx->{dir} = undef unless defined $gd && -d $gd && git_ok($ctx, 'rev-parse', '--git-dir');
  $ctx->{dir} = $over->{repo} if !defined $ctx->{dir} && $over && defined $over->{repo} && -d $over->{repo};
  if ($tags && (!defined $ctx->{dir} || %made_tags || git_out($ctx, 'for-each-ref', '--count=1', $TAGS))) {
    return tag_deny("`git push --tags` publishes every tag this repository holds, so nothing says which one the owner approved. $TAG_HOW");
  }
  $ctx->{adapter} = adapter_for(defined $ctx->{dir} ? $ctx->{dir} : defined $gd ? $gd : $start_cwd);
  my ($cur, $cur_why);
  if ($over) { $cur = $over->{name}; $cur_why = $over->{why} }
  elsif (defined $ctx->{dir}) { ($cur) = git_out($ctx, 'symbolic-ref', '-q', '--short', 'HEAD') }
  my $remote = defined $remote_t ? $remote_t->{v} : undef;
  if (!defined $remote && defined $ctx->{dir}) {
    $remote = (defined $cur ? (git_config($ctx, "branch.$cur.pushRemote") // git_config($ctx, 'remote.pushDefault') // git_config($ctx, "branch.$cur.remote")) : undef)
      // git_config($ctx, 'remote.pushDefault') // $DEFAULT_REMOTE;
  }
  $remote //= $DEFAULT_REMOTE;
  my $ll = long_lived($ctx, $remote);
  my $guard = sub {
    my @known = sort grep { is_long_lived($ll, $_) } keys %$ll;
    return join(', ', @known);
  };
  $mirror ||= defined $ctx->{dir} && defined $remote && lc(git_config($ctx, "remote.$remote.mirror") // '') eq 'true';
  if ($mirror || $prune) {
    my $flag = $mirror ? '--mirror' : '--prune';
    push @results, {verdict => 'deny', branch => ($ll->{main} ? 'main' : (sort keys %$ll)[0]),
      reason => "push-guard: `git push $flag` (a mirror of this repository) can update or delete every branch on $remote, the long-lived ones included (" . $guard->() . "). Agents never push to a long-lived branch. Push one short-lived branch by name (`git push -u $remote <type>/<id>-<slug>`) and open a pull request instead."};
    return;
  }
  my @targets;   # [ref, deleted, forced, source ref]
  my @specs = map { $_->{v} } @pos;
  if ($all) {
    return unknown('no git repository here, so `--all` has no branch list') unless defined $ctx->{dir};
    push @targets, map { [$_, 0, $force, $_] } git_out($ctx, 'for-each-ref', '--format=%(refname)', $HEADS);
  }
  if (!@specs && !$all) {
    return if $delete;
    return unknown('there is no git repository here') unless defined $ctx->{dir};
    my @cfg_specs = git_out($ctx, 'config', '--get-all', "remote.$remote.push");
    if (@cfg_specs) { @specs = @cfg_specs }
    else {
      return unknown($cur_why // 'HEAD is detached, so no current branch names the target') unless defined $cur;
      my $mode = git_config($ctx, 'push.default') // $DEFAULT_PUSH_MODE;
      my $up = git_config($ctx, "branch.$cur.merge");
      $up =~ s{^\Q$HEADS\E}{} if defined $up;
      my $up_remote = git_config($ctx, "branch.$cur.remote") // '';
      if ($mode eq 'nothing') { return }
      elsif ($mode eq 'current') { push @targets, ["$HEADS$cur", 0, $force, "$HEADS$cur"] }
      elsif ($mode eq 'upstream' || $mode eq 'tracking') { return unless defined $up; push @targets, ["$HEADS$up", 0, $force, "$HEADS$cur"] }
      elsif ($mode eq 'matching') {
        for my $ref (git_out($ctx, 'for-each-ref', '--format=%(refname:short)', $HEADS)) {
          push @targets, ["$HEADS$ref", 0, $force, "$HEADS$ref"] if git_ok($ctx, 'show-ref', '--verify', '--quiet', "refs/remotes/$remote/$ref");
        }
      } else {
        push @targets, ["$HEADS$cur", 0, $force, "$HEADS$cur"];
        push @targets, ["$HEADS$up", 0, $force, "$HEADS$cur"] if defined $up && $up_remote eq $remote;
      }
    }
  }
  my $is_tag = sub { my ($n) = @_; return git_ok($ctx, 'show-ref', '--verify', '--quiet', "$TAGS$n") && !git_ok($ctx, 'show-ref', '--verify', '--quiet', "$HEADS$n") };
  while (@specs) {
    my $spec = shift @specs;
    my $forced = $force || $spec =~ s/^\+//;
    if ($spec eq 'tag' && @specs) {
      my $name = shift @specs;
      push @targets, ["$TAGS$name", $delete, $forced || $delete, "$TAGS$name"];
      next;
    }
    # `:` alone is git's matching push: every local branch the remote has too.
    if ($spec eq ':' && !$delete) {
      return unknown('there is no git repository here, so `:` has no branch list') unless defined $ctx->{dir};
      push @targets, map { [$_, 0, $forced, $_] } matching_heads($ctx, $remote);
      next;
    }
    my ($src, $dst, $del) = ($spec, undef, $delete);
    if (!$delete && $spec =~ /^([^:]*):(.*)$/) { ($src, $dst) = ($1, $2); if ($src eq '') { $del = 1; $src = $dst } $dst = undef if $dst eq '' }
    ($src, $dst) = map { qualified($ctx, $remote, $_) } $src, $dst;
    if ($del) {
      push @targets, [$src =~ m{^refs/} ? $src : ($is_tag->($src) ? "$TAGS$src" : "$HEADS$src"), 1, 1];
      next;
    }
    my $src_ref;
    if ($src eq 'HEAD' || $src eq '@') {
      if (!defined $cur && !defined $dst) { return unknown($cur_why // 'HEAD is detached, so `HEAD` names no branch') }
      $src_ref = defined $cur ? "$HEADS$cur" : 'HEAD';
    }
    elsif ($src =~ m{^refs/}) { $src_ref = $src }
    elsif ($is_tag->($src) || $made_tags{$src}) { $src_ref = "$TAGS$src" }
    else {
      # A push on its own of a name that is nothing here may be meant as a tag that is still to be made. A name with a
      # slash is a branch by the kit's naming, and git refuses a push of nothing by itself.
      if (!defined $dst && index($src, '/') < 0 && !is_long_lived($ll, $src) && defined $ctx->{dir} && names_nothing($ctx, $remote, $src) && plain_tag_push($ENV{PG_CMD} // '')) {
        return tag_deny("there is no branch or tag called $src here, so the hook cannot tell what this push would publish. Make it in its own call first, then push it.");
      }
      $src_ref = "$HEADS$src";
    }
    if (!defined $dst) { push @targets, [$src_ref, 0, $forced, $src_ref]; next }
    # What a new tag points at is the source as written: a commit id is not a branch name.
    if ($dst =~ m{^\Q$TAGS\E}) { push @targets, [$dst, 0, $forced, $src_ref =~ m{^\Q$TAGS\E} ? $src_ref : $src]; next }
    if ($dst =~ m{^refs/}) { push @targets, [$dst, 0, $forced, $src_ref]; next }
    push @targets, [($src_ref =~ m{^\Q$TAGS\E} ? $TAGS : $HEADS) . $dst, 0, $forced, $src_ref];
  }
  my $dev = $ctx->{adapter} && ref($ctx->{adapter}{environments}) eq 'HASH' && ref($ctx->{adapter}{environments}{dev}) eq 'HASH'
    ? $ctx->{adapter}{environments}{dev}{branch} : undef;
  my ($deny, $dev_hit, @dev_srcs);
  my $follow = $on->{'follow-tags'} // (defined $ctx->{dir} && lc(git_config($ctx, 'push.followTags') // '') eq 'true');
  if ($follow && defined $ctx->{dir} && follows($ctx, grep { defined } map { $_->[1] ? undef : $_->[3] } @targets)) {
    return tag_deny("this push takes annotated tags along (--follow-tags, or push.followTags in git's config), which publishes a tag nobody approved by name. Run it with `--no-follow-tags`, and push a tag by its name after the owner's word.");
  }
  my @tags;
  for my $t (@targets) {
    my ($ref, $del, $forced, $from) = @$t;
    my $wild = $ref =~ /\*/;
    # A wildcard that can reach a tag publishes tags nobody named: `refs/*`, `refs/t*`, `refs/tags/*`.
    if ($wild && reaches($ref, $TAGS)) { return tag_deny("`$ref` publishes or removes every tag it matches. $TAG_HOW") }
    if ($ref =~ m{^\Q$TAGS\E(.*)$}s) { push @tags, [$1, $del, $forced, $from]; next }
    my $hit;
    if ($wild) {
      (my $re = quotemeta $ref) =~ s/\\\*/.*/g;
      next unless reaches($ref, $RELEASE_HEADS) || grep { "$HEADS$_" =~ /^$re$/ } keys %$ll;
      ($hit = $ref) =~ s{^\Q$HEADS\E}{};
    } else {
      next unless $ref =~ m{^\Q$HEADS\E(.+)$} && is_long_lived($ll, $1);
      $hit = $1;
    }
    if (!$del && !$forced && defined $dev && !ref($dev) && $hit eq $dev) { $dev_hit //= $hit; push @dev_srcs, $from if defined $from; next }
    my $what = $del ? 'delete' : 'update';
    my $how = $forced && !$del ? ', with a forced push' : '';
    $deny //= {verdict => 'deny', branch => $hit,
      reason => "push-guard: this push would $what $hit on $remote$how. $hit is a long-lived branch, and agents never push to one. Push your work to a short-lived branch (`git push -u $remote <type>/<id>-<slug>`) and open a pull request (a merge request on GitLab) into $hit; merging it stays the owner's call."};
  }
  if ($deny) { push @results, $deny; return }
  for my $t (@tags) {
    my ($name, $del, $forced, $from) = @$t;
    if ($del || $forced) { return tag_deny("this push would " . ($del ? 'delete' : 'move') . " tag $name on $remote. $OWN_TERMINAL") }
    if ($made_tags{$name} || $made_tags{'?'}) { return tag_deny("tag $name is made by this same command line, so the hook cannot read where it will point. Make the tag in its own call first, then push it.") }
    my ($sha) = git_out($ctx, 'rev-parse', '--verify', '--quiet', "$from^{commit}");
    return tag_deny("the hook cannot tell which commit tag $name would point at. $TAG_HOW") unless defined $sha;
    push @results, {verdict => 'tag', tag => $name, sha => $sha, dir => $ctx->{dir}, remote => $remote, branch => '', reason => ''};
  }
  if (defined $dev_hit) {
    my $prod = ref($ctx->{adapter}{environments}{prod}) eq 'HASH' ? $ctx->{adapter}{environments}{prod}{branch} : undef;
    push @results, {verdict => 'dev', branch => $dev_hit, commits => pushed_refs($ctx, $remote, $dev_hit, @dev_srcs), names => join(' ', grep { defined && !ref && /^\S+$/ } ($dev, $prod)),
      reason => "push-guard: this push would update $dev_hit on $remote, the dev branch. It is pushed only after the owner types \"merge\" in this session (/playtest step 8) or asks to deliver the change to it or to production, and no message the owner typed here does. Push a short-lived branch and open a pull request into $dev_hit instead, or wait for the owner's \"merge\"."};
  }
  return;
}

exit 0 if opened_line($ENV{PG_CMD} // '');
walk($ENV{PG_CMD} // '', $start_cwd ne '' ? $start_cwd : undef);
my $alone = plain_push($ENV{PG_CMD} // '') ? JSON::PP::true() : JSON::PP::false();
$_->{alone} = $alone for grep { $_->{verdict} eq 'dev' } @results;
if ((grep { $_->{verdict} eq 'tag' } @results) && !plain_tag_push($ENV{PG_CMD} // '')) {
  @results = grep { $_->{verdict} ne 'tag' } @results;
  tag_deny('this line publishes a tag and holds more than the push, so what the hook read may not be what is pushed. Run `git push <remote> <tag>` as its own command, with at most a `cd <absolute path> &&` before it.');
}
if (@results && ($pushed_opened || opened({dir => $start_cwd ne '' ? $start_cwd : undef, opts => []}))) {
  $_->{hint} = $OPENED_HINT for @results;
}
my $json = JSON::PP->new->canonical;
print $json->encode($_), "\n" for @results;
exit 0;
