#!/usr/bin/env perl
# command-guard's PowerShell reader. PowerShell text on stdin; prints "ok\n" and a Bash equivalent that the kit's Bash guards
# read, or "refuse\n" and the reason. Nothing is run. From the environment: HOME (posix form), AG_CWD (the folder the text
# runs in, may be empty) and AG_PS_WRITES: when set, an "ok" answer is followed by \x1e and one line per path the text writes.
#
# It fails closed: what it cannot read for certain is refused (a command name in a variable or built by an expression, a
# backtick in a name, -EncodedCommand, Invoke-Expression, splatting, an unclosed quote, an unknown construct), and so is any
# error of the reader itself. Every command it finds, at any depth ($( ), ( ), { }, strings, powershell -Command, cmd /c),
# is in the output.
use strict;
use warnings;
no warnings 'recursion';

use constant {
  MAX_DEPTH      => 40,
  WRITES_MARK    => "\x1e",
  DEV_NULL       => '/dev/null',
  EXPR_VAR       => '_',
  ANY_PROCESS    => '.',
  RUN_SUFFIX     => '/windows/run',
  KIT_BIN        => 'kit-bin/',
};

my $SQ = qr/['\x{2018}\x{2019}\x{201a}\x{201b}]/;
my $DQ = qr/["\x{201c}\x{201d}\x{201e}]/;
my $DASH = qr/[-\x{2013}\x{2014}\x{2015}]/;
my $BLANK = qr/(?:[^\S\n]|`\r?\n)/;
my $NAME = qr/[A-Za-z_\x{80}-\x{ffff}][\w\x{80}-\x{ffff}]*/;

my %ALIAS = (
  (map { $_ => 'remove-item' } qw(rm ri del rd rmdir erase)),
  (map { $_ => 'get-content' } qw(gc cat type)),
  (map { $_ => 'stop-process' } qw(kill spps)),
  (map { $_ => 'start-process' } qw(start saps)),
  (map { $_ => 'get-process' } qw(ps gps)),
  (map { $_ => 'get-childitem' } qw(gci ls dir)),
  (map { $_ => 'set-location' } qw(cd chdir sl)),
  (map { $_ => 'push-location' } qw(pushd)),
  (map { $_ => 'copy-item' } qw(cp cpi copy)),
  (map { $_ => 'move-item' } qw(mv mi move)),
  (map { $_ => 'rename-item' } qw(ren rni)),
  sajb => 'start-job', icm => 'invoke-command', iex => 'invoke-expression', iwr => 'invoke-webrequest',
  sc => 'set-content', ac => 'add-content', clc => 'clear-content', tee => 'tee-object', ni => 'new-item', si => 'set-item',
  '%' => 'foreach-object', foreach => 'foreach-object', '?' => 'where-object', where => 'where-object',
  gsudo => 'sudo', sal => 'set-alias', nal => 'new-alias', ipal => 'import-alias',
);
my %REFUSED = (
  'invoke-expression' => 'Invoke-Expression runs text the kit cannot read',
  'set-alias' => 'it renames commands', 'new-alias' => 'it renames commands', 'import-alias' => 'it renames commands',
  'add-type' => 'Add-Type compiles code the kit cannot read',
  (map { $_ => 'it can start a program the kit cannot read' } qw(invoke-wmimethod invoke-cimmethod iwmi icim)),
);
my %WRITES_FIRST = map { $_ => 1 } qw(set-content add-content out-file tee-object clear-content new-item set-item export-csv export-clixml);
my %BAD_MEMBER = map { $_ => 1 } qw(invoke invokescript invokereturnasis invokewithcontext invokemember newscriptblock
  addscript addcommand addstatement expandstring createinstance kill closemainwindow);
my $PROCESS_TYPE = qr/(?:^|\.)process(?:startinfo)?$/;
my $CODE_TYPE = qr/scriptblock|powershell|diagnostics\.process|processstartinfo|^process$|management\.automation|reflection|activator/;
my $IO_TYPE = qr/(?:^|\.)(?:file|directory|streamwriter|fileinfo|directoryinfo|filestream)$/;
my $IO_WRITE = qr/^(?:write|append|create|copy|move|replace|openwrite|open$|new$|set)/;
my %KEYWORD = map { $_ => 1 } qw(if elseif else foreach for while do until switch try catch finally function filter param
  return throw exit break continue begin process end trap dynamicparam class);

my $home = $ENV{HOME} // '';
my $cwd = $ENV{AG_CWD} // '';
utf8::decode($home);
utf8::decode($cwd);

our $src = '';
my $depth = 0;
our @out;      # the Bash lines of the block being read
my @lits;      # every string literal read in an expression, in order
my @writes;    # paths the text writes
my @seen_procs;    # one entry per Get-Process read
my %proc_var;      # variables that hold what Get-Process returned
my @pipe = ({});   # what the pipeline so far gives the next command

sub refuse { die "refuse:$_[0]\n" }
sub enter { refuse('it nests too deeply') if ++$depth > MAX_DEPTH }

# ---- low level ----
our @got;    # the captures of the last take
# at looks without moving: a zero-length match with /g would not match twice at one place.
sub at { return $src =~ /\G(?:$_[0])/ }
sub take {
  return 0 unless $src =~ /\G$_[0]/gc;
  @got = ($1, $2);
  return 1;
}
sub eof_ { return (pos($src) // 0) >= length $src }

# Blanks, continuations and comments; newlines too when asked.
sub skip {
  my ($newlines) = @_;
  while (1) {
    next if take(qr/$BLANK+/);
    if (take(qr/<#/)) { take(qr/(?s:.*?)#>/) or refuse('a block comment is not closed'); next }
    next if take(qr/#[^\n]*/);
    next if $newlines && take(qr/\n/);
    return;
  }
}

# ---- words ----
# A word is {parts => [[kind, text]], bare => the unquoted text it starts with, escaped => 0|1, block => lines, group => 1}.
sub new_word { return {parts => [], bare => '', escaped => 0} }
sub add_lit { push @{$_[0]{parts}}, ['lit', $_[1]] }

sub known_value {
  my ($name) = @_;
  my $n = lc $name;
  return $home if $n eq 'home' || $n eq 'env:userprofile' || $n eq 'env:home';
  return '' if $n eq 'env:homedrive';
  return $home if $n eq 'env:homepath';
  return "$home/AppData/Roaming" if $n eq 'env:appdata';
  return "$home/AppData/Local" if $n eq 'env:localappdata';
  return undef;
}

sub add_var {
  my ($w, $name) = @_;
  my $v = known_value($name);
  if (defined $v) { add_lit($w, $v) } else { push @{$w->{parts}}, ['var', $name] }
}

sub read_single {
  my $text = '';
  while (1) {
    if (take(qr/$SQ($SQ)/)) { $text .= $got[0]; next }
    return $text if take($SQ);
    if ($src =~ /\G([^'\x{2018}\x{2019}\x{201a}\x{201b}]+)/gc) { $text .= $1; next }
    refuse('a quote is not closed');
  }
}

my %ESCAPE = (n => "\n", t => "\t", r => "\r", 0 => "\0", a => "\a", b => "\b", f => "\f", v => "\x0b", e => "\x1b");

sub escape_char {
  refuse('a backtick ends the text') unless take(qr/(?s:(.))/);
  my $c = $got[0];
  refuse('a `u{} escape hides characters') if $c eq 'u' && at(qr/\{/);
  return $ESCAPE{$c} // $c;
}

# After a "$": a variable, a subexpression, or a plain dollar sign. Returns true when it was one of the first two.
sub read_dollar {
  my ($w) = @_;
  if (take(qr/\$\(/)) { read_group(')'); push @{$w->{parts}}, ['expr', '']; return 1 }
  if (take(qr/\$\{([^}]*)\}/)) { add_var($w, $got[0]); return 1 }
  if (take(qr/\$((?:$NAME|\d+)(?::(?!:)(?:\w|[\x{80}-\x{ffff}])+)?|[\$\?\^])/)) { add_var($w, $got[0]); return 1 }
  take(qr/\$/) or return 0;
  add_lit($w, '$');
  return 0;
}

# The inside of a double-quoted string; $here is a here-string body, where quotes stand for themselves.
sub read_expanding {
  my ($w, $here) = @_;
  while (1) {
    if (!$here) {
      if (take(qr/$DQ($DQ)/)) { add_lit($w, $got[0]); next }
      return if take($DQ);
      refuse('a quote is not closed') if eof_();
    } else {
      return if eof_();
    }
    if (take(qr/`/)) { add_lit($w, escape_char()); next }
    if (at(qr/\$/)) { read_dollar($w); next }
    if ($here ? $src =~ /\G([^`\$]+)/gc : $src =~ /\G([^`\$"\x{201c}\x{201d}\x{201e}]+)/gc) { add_lit($w, $1); next }
    refuse('a string cannot be read');
  }
}

sub read_here {
  my ($w) = @_;
  if (take(qr/\@$SQ[^\S\n]*\n/)) {
    take(qr/((?s:.*?))(?:\r?\n|(?<=\n))$SQ\@/) or refuse('a here-string is not closed');
    add_lit($w, $got[0]);
    return 1;
  }
  if (take(qr/\@$DQ[^\S\n]*\n/)) {
    take(qr/((?s:.*?))(?:\r?\n|(?<=\n))$DQ\@/) or refuse('a here-string is not closed');
    my $body = $got[0];
    my $end = pos $src;
    {
      local $src = $body;
      pos($src) = 0;
      read_expanding($w, 1);
    }
    pos($src) = $end;
    return 1;
  }
  return 0;
}

# A string, variable, group, block, array or hashtable at the position; false when there is none.
sub read_value {
  my ($w) = @_;
  return 1 if read_here($w);
  if (take($SQ)) { add_lit($w, read_single()); return 1 }
  if (take($DQ)) { push @{$w->{parts}}, ['lit', '']; read_expanding($w, 0); return 1 }
  if (take(qr/\@\(/) || take(qr/\(/)) { read_group(')'); push @{$w->{parts}}, ['expr', '']; $w->{group} = 1; return 1 }
  if (take(qr/\@\{/)) { read_hash(); push @{$w->{parts}}, ['expr', '']; return 1 }
  if (take(qr/\{/)) { $w->{block} = read_block(); push @{$w->{parts}}, ['expr', '']; return 1 }
  return 0;
}

# A word in command mode: a name or an argument.
sub read_word {
  my $w = new_word();
  my $start = pos($src) // 0;
  if (read_here($w) || at(qr/[({]|\@[({]/) && read_value($w)) {
    member_chain($w, '');
    return $w;
  }
  refuse('splatting (@name) hides arguments') if at(qr/\@$NAME/);
  while (!eof_()) {
    last if at(qr/[\s;|&(){}<>,]/) || at(qr/`\r?\n/);
    if (take(qr/`/)) { $w->{escaped} = 1; add_lit($w, escape_char()); next }
    if (at($SQ) || at($DQ)) { read_value($w); next }
    if (at(qr/\$/)) {
      my $first = pos($src) == $start;
      my $is = read_dollar($w);
      member_chain($w, '') if $is && $first;
      next;
    }
    $src =~ /\G([^\s;|&(){}<>,`'"\x{2018}-\x{201e}\$]+)/gc or $src =~ /\G(.)/gcs or last;
    $w->{bare} .= $1 if !@{$w->{parts}} || $w->{plain_start} && @{$w->{parts}} == $w->{plain_start};
    add_lit($w, $1);
    $w->{plain_start} = @{$w->{parts}} if $w->{bare} ne '' && @{$w->{parts}} == 1;
  }
  refuse('it holds text the kit cannot read') if pos($src) == $start;
  return $w;
}

# .name, ::name, [index] and method calls after a value. A method that runs code or kills is refused.
sub member_chain {
  my ($w, $type) = @_;
  while (1) {
    if (take(qr/(\?\.|\.|::)(?=$NAME)/)) {
      my $static = $got[0] eq '::';
      take(qr/($NAME)/);
      my $member = lc $got[0];
      add_lit($w, ".$got[0]");
      next unless take(qr/\(/);
      refuse(".$member() runs code or ends a process; use the command for it (Remove-Item, Stop-Process)")
        if $BAD_MEMBER{$member} || $member =~ /^delete/;
      refuse('a static method is called on a type held in a variable') if $static && $type eq '';
      refuse("[$type]::$member builds code") if $member eq 'create' && $type =~ /scriptblock|powershell/;
      refuse('it starts a process through .NET') if $member eq 'start' && $type =~ $PROCESS_TYPE;
      my $from = @lits;
      read_group(')');
      refuse('.ForEach() calls a method that runs code or ends a process')
        if $member eq 'foreach' && grep { $BAD_MEMBER{lc $_} } @lits[$from .. $#lits];
      push @writes, map { full_path($_) } @lits[$from .. $#lits] if $type =~ $IO_TYPE && $member =~ $IO_WRITE;
      $type = '';
      next;
    }
    if (take(qr/(?:\?\.|\.)(?=[\$('"])/)) {
      my $m = new_word();
      read_value($m) or read_dollar($m);
      refuse('a method name is built at run time') if at(qr/\(/);
      next;
    }
    if (take(qr/\[/)) { read_group(']'); next }
    return;
  }
}

# ---- rendering ----
sub posix_path {
  my ($t) = @_;
  return $t if $t =~ /\n/;
  $t =~ s{^~(?=[\\/]|$)}{$home};
  $t =~ s/^(?:Microsoft\.PowerShell\.Core\\)?FileSystem:://i;
  $t =~ s/^\\\\\?\\//;
  $t =~ s{^([A-Za-z]):(?=[\\/]|$)}{'/' . lc $1}e;
  $t =~ tr{\\}{/};
  $t =~ s/::\$DATA$//i;
  $t =~ s{(?<=[^./\s])\.+(?=/|$)}{}g;
  return $t;
}

sub is_literal { my ($w) = @_; return !grep { $_->[0] ne 'lit' } @{$w->{parts}} }
sub text_of { my ($w) = @_; return join '', map { $_->[0] eq 'lit' ? $_->[1] : $_->[0] eq 'var' ? "\$$_->[1]" : '' } @{$w->{parts}} }

sub quote {
  my ($t) = @_;
  return $t if $t =~ m{^[A-Za-z0-9_./:=@,+-]+$};
  $t =~ s/'/'\\''/g;
  return "'$t'";
}

sub var_name { my ($n) = @_; $n =~ s/^.*://; $n =~ s/\W//g; return $n =~ /^[A-Za-z_]/ ? $n : EXPR_VAR }

# The word as Bash; $raw keeps backslashes, for a script handed to another shell.
sub render {
  my ($w, $raw) = @_;
  if (is_literal($w)) {
    my $t = join '', map { $_->[1] } @{$w->{parts}};
    return quote($raw ? $t : posix_path($t));
  }
  my $s = '';
  for my $p (@{$w->{parts}}) {
    if ($p->[0] eq 'lit') {
      my $t = $p->[1];
      $t =~ tr{\\}{/} unless $raw;
      $t =~ s/([\\"\$`])/\\$1/g;
      $s .= $t;
    } else {
      $s .= '${' . ($p->[0] eq 'var' ? var_name($p->[1]) : EXPR_VAR) . '}';
    }
  }
  return "\"$s\"";
}

sub normalise {
  my ($p) = @_;
  my @seg;
  for (split m{/}, $p) {
    if ($_ eq '..') { pop @seg } elsif ($_ ne '' && $_ ne '.') { push @seg, $_ }
  }
  return '/' . join '/', @seg;
}

sub full_path {
  my ($p) = @_;
  $p = posix_path($p);
  return '' if $p =~ /\n/ || $p eq '';
  $p =~ s{^~(?=/|$)}{$home};
  $p = "$cwd/$p" if $p !~ m{^/} && $cwd ne '';
  return $p =~ m{^/} ? normalise($p) : $p;
}

sub add_write {
  for my $w (@_) {
    my $t = posix_path(text_of($w));
    next if $t eq '' || $t eq DEV_NULL;
    $t =~ s{^~(?=/|$)}{$home};
    push @writes, $t, full_path($t);
  }
}

# ---- statements ----
# Statements up to the closer; their Bash lines join the current block.
sub read_group {
  my ($close) = @_;
  enter();
  read_statements($close);
  $depth--;
}

sub read_block {
  local @out = ();
  read_group('}');
  return [@out];
}

sub read_hash {
  enter();
  while (1) {
    skip(1);
    next if take(qr/;/);
    last if take(qr/\}/);
    my $key = new_word();
    read_value($key) or take(qr/[\w.-]+/) or refuse('a hashtable cannot be read');
    skip(1);
    take(qr/=/) or refuse('a hashtable cannot be read');
    skip(1);
    read_chain();
  }
  $depth--;
}

sub read_statements {
  my ($close) = @_;
  while (1) {
    skip(1);
    next if take(qr/[;,]/);
    if (eof_()) {
      refuse('a bracket is not closed') if defined $close;
      return;
    }
    if (defined $close && take(qr/\Q$close\E/)) { return }
    refuse('a bracket does not match') if at(qr/[)}\]]/);
    my $before = pos $src;
    take(qr/:$NAME(?=\s)/);
    read_chain();
    refuse('it holds text the kit cannot read') if (pos($src) // 0) == ($before // 0);
  }
}

sub read_chain {
  my $line = read_pipeline();
  while (1) {
    skip(0);
    if (take(qr/(&&|\|\|)/)) {
      my $op = $got[0];
      skip(1);
      my $next = read_pipeline();
      $line = $line eq '' ? $next : $next eq '' ? $line : "$line $op $next";
      next;
    }
    if (take(qr/&/)) {
      push @out, ($line eq '' ? ':' : $line) . ' &';
      return;
    }
    last;
  }
  push @out, $line if $line ne '';
}

sub read_pipeline {
  my %ctx = %{$pipe[-1]};
  push @pipe, \%ctx;
  my @elements;
  while (1) {
    my $e = read_element(scalar @elements);
    push @elements, $e if $e;
    my $at = pos($src) // 0;
    skip(1);
    if (take(qr/\|(?!\|)/)) {
      skip(1);
      $ctx{input} = 1;
      $ctx{upstream} = [@{$ctx{upstream} // []}, @{$e->{words} // []}] if $e;
      next;
    }
    pos($src) = $at;
    last;
  }
  pop @pipe;
  my @bash;
  for my $i (0 .. $#elements) {
    my $e = $elements[$i];
    if (defined $e->{cmd}) { push @bash, $e->{cmd} if $e->{cmd} ne ''; next }
    my @w = map { render($_) } @{$e->{words}};
    next unless @w;
    push @bash, join ' ', (@elements > 1 ? 'echo' : ':'), @w;
  }
  return join ' | ', @bash;
}

# One element of a pipeline: {cmd => BASH} or {words => [...]} for an expression.
sub read_element {
  my ($index) = @_;
  skip(0);
  return undef if eof_() || at(qr/[;\n)}]/) || at(qr/\|\|/) || at(qr/&&/);
  if (take(qr/&(?!&)/) || take(qr/\.(?=[^\S\n]|[{&'"(\$])/)) {
    skip(0);
    return read_call();
  }
  if (at(qr/[\$\[("'\x{2018}-\x{201e}\@{!,+]/) || at($DASH) || at(qr/\.\d/)
      || at(qr/\d+(?:\.\d+)?(?:[kmgtp]b)?(?:(?=\.\.)|(?![\w.\\\/-]))/i)) {
    return read_expression();
  }
  if ($src =~ /\G($NAME)(?=[\s({;)}\[]|\z)/gc) {
    my $k = lc $1;
    return read_keyword($k) if $KEYWORD{$k} && !($k eq 'foreach' && $index);
    pos($src) -= length $1;
  }
  return read_command(read_word());
}

sub read_keyword {
  my ($k) = @_;
  if ($k =~ /^(?:return|throw|exit)$/) {
    skip(0);
    return read_element(0);
  }
  if ($k =~ /^(?:break|continue)$/) {
    skip(0);
    take(qr/:?$NAME/);
    return undef;
  }
  if ($k =~ /^(?:function|filter|class)$/) {
    skip(1);
    take(qr/[^\s({]+/) or refuse('a function has no name');
    take(qr/\s*:\s*[\w.]+(?:\s*,\s*[\w.]+)*/) if $k eq 'class';
  }
  while (1) {
    my $at = pos $src;
    skip(1);
    if ($k eq 'switch' && take(qr/$DASH([A-Za-z]+)/)) {
      if (index('file', lc $got[0]) == 0) { skip(0); read_word() }
      next;
    }
    if (take(qr/\(/)) {
      my $before = @seen_procs;
      my $var = $k eq 'foreach' && $src =~ /\G(?=\s*\$($NAME)\s+in\b)/ ? lc $1 : '';
      read_group(')');
      $proc_var{$var} = 1 if $var ne '' && @seen_procs > $before;
      next;
    }
    if (take(qr/\{/)) {
      if ($k eq 'switch') { read_cases() } else { push @out, @{read_block()} }
      return undef;
    }
    if (take(qr/\[/)) { read_group(']'); next }
    return undef if $k =~ /^(?:until|while)$/;
    pos($src) = $at;
    return undef;
  }
}

# The body of a switch: a label (a value or a word), then its block.
sub read_cases {
  enter();
  while (1) {
    skip(1);
    next if take(qr/;/);
    last if take(qr/\}/);
    my $label = new_word();
    read_value($label) || take(qr/[^\s{}();|&'"\$`]+/) || (at(qr/\$/) && read_dollar($label)) || refuse('a switch cannot be read');
    push @out, @{$label->{block}} if $label->{block};
    member_chain($label, '');
    skip(1);
    take(qr/\{/) or refuse('a switch cannot be read');
    push @out, @{read_block()};
  }
  $depth--;
}

sub redirect {
  if (take(qr/[1-6*]?>&[12]/)) { return '2>&1' }
  return undef unless take(qr/([1-6*]?)(>>?)/);
  my ($stream, $op) = @got;
  skip(0);
  my $w = read_word();
  my $null = !is_literal($w) && @{$w->{parts}} == 1 && $w->{parts}[0][0] eq 'var' && lc $w->{parts}[0][1] eq 'null';
  return ($stream eq '2' ? '2' : '') . $op . DEV_NULL if $null;
  add_write($w);
  return ($stream eq '2' ? '2' : '') . "$op " . render($w);
}

sub read_expression {
  my @words;
  my @redirects;
  my $type = '';
  my $value = 0;    # the last token was a value
  my $var = '';
  while (1) {
    skip(0);
    last if eof_() || at(qr/[;)}\]|]/) || at(qr/&/);
    if (at(qr/\n/)) {
      last if $value;
      skip(1);
      next;
    }
    my $r = redirect();
    if (defined $r) { push @redirects, $r; next }
    if (take(qr/(?:\?\?|[-+*\/%])?=/)) {
      skip(1);
      my $before = @seen_procs;
      read_chain();
      $proc_var{$var} = 1 if $var ne '' && @seen_procs > $before;
      $value = 1;
      next;
    }
    # An attribute such as [Parameter(Mandatory = $true)].
    if (take(qr/\[[\w.]+\(/)) {
      read_group(')');
      take(qr/\]/) or refuse('a bracket is not closed');
      skip(1);
      last if at(qr/param\s*\(/i);
      $value = 0;
      next;
    }
    if (take(qr/\[([\w.]+(?:\[[\w.,\[\] ]*\])?)\]/)) {
      $type = lc $got[0];
      refuse("[$type] can start a program") if $type =~ /^(?:system\.management\.)?(?:wmiclass|wmi|adsi)$/;
      if (at(qr/::/)) {
        refuse("[$type] can run code the kit cannot read") if $type =~ $CODE_TYPE;
        my $w = new_word();
        member_chain($w, $type);
        $value = 1;
        $type = '';
      } else {
        $value = 0;
      }
      next;
    }
    if (take(qr/$DASH(?:[A-Za-z]+)/) || take(qr/\.\.|\?\?|\+\+|--|[-+*\/%!,?:]|$DASH/)) { $value = 0; next }
    if (take(qr/\d[\w.]*/)) { $value = 1; next }
    if ($var eq '' && $src =~ /\G(?=\$((?:\w+:)?\w+))/) { $var = lc $1 }
    my $w = new_word();
    my $found = read_value($w);
    if (!$found && at(qr/\$/)) { read_dollar($w); $found = 1 }
    if ($found) {
      member_chain($w, '');
      push @out, @{$w->{block}} if $w->{block};
      # What the guards can use: text written out, or one variable.
      if (grep({ $_->[0] eq 'lit' && $_->[1] ne '' } @{$w->{parts}}) || (@{$w->{parts}} == 1 && $w->{parts}[0][0] eq 'var')) {
        push @words, $w;
        push @lits, text_of($w) if is_literal($w);
      }
      $value = 1;
      next;
    }
    if (take(qr/in(?![\w-])/)) {
      skip(1);
      read_chain();
      $value = 1;
      next;
    }
    # A method of a class: a name right after its return type.
    if ($type ne '' && take(qr/$NAME(?=\s*\()/)) { $value = 1; $type = ''; next }
    refuse('an expression holds a word the kit cannot place');
  }
  if (@redirects) {
    return {cmd => join ' ', ':', (map { render($_) } @words), @redirects};
  }
  return {words => \@words};
}

# After & or . : the name must be written out.
sub read_call {
  if (take(qr/\{/)) {
    push @out, @{read_block()};
    my ($args, $redirects) = read_args();
    return {cmd => join ' ', ':', (map { render($_) } flat($args)), @$redirects};
  }
  refuse('the command name after & is built by an expression') if at(qr/[(\@]/) && !at(qr/\@$SQ|\@$DQ/);
  return read_command(read_word());
}

# Arguments: each is a list of words (a comma makes an array).
sub read_args {
  my (@args, @redirects);
  while (1) {
    skip(0);
    last if eof_() || at(qr/[;\n)}|]/) || at(qr/&(?!>)/);
    refuse('--% hides the rest of the line') if at(qr/--%/);
    my $r = redirect();
    if (defined $r) { push @redirects, $r; next }
    refuse('it holds text the kit cannot read') if at(qr/[<\]]/) && !at(qr/\]/);
    if (take(qr/,/)) {
      refuse('a comma starts the arguments') unless @args;
      skip(1);
      push @{$args[-1]}, read_word();
      next;
    }
    push @args, [read_word()];
  }
  return (\@args, \@redirects);
}

sub flat { return map { @$_ } @{$_[0]} }

# The command's name: {name => lower case without extension, path => folder part, ext => its extension}.
sub command_name {
  my ($w) = @_;
  refuse('a command name holds a backtick') if $w->{escaped};
  refuse('a command name is built by an expression') if $w->{group} || $w->{block};
  my $text = '';
  my $opaque = -1;
  for my $p (@{$w->{parts}}) {
    if ($p->[0] eq 'lit') { $text .= $p->[1]; next }
    refuse('a command name is built by an expression') if $p->[0] eq 'expr';
    $text .= "\$$p->[1]";
    $opaque = length $text;
  }
  $text = posix_path($text);
  my ($dir, $base) = $text =~ m{^(.*/)?([^/]*)$}s;
  $dir //= '';
  refuse('a command name is held in a variable') if $opaque >= 0 && length($dir) < $opaque;
  refuse('a command name is empty, or holds a space or a wildcard')
    if $base eq '' || $base =~ /~\d/ || ($base ne '?' && $base =~ /[*?\[\]\n]/) || ($dir eq '' && $base =~ /\s/);
  my $ext = $base =~ s/\.(exe|cmd|bat|com)$//i ? lc $1 : '';
  return {name => lc $base, dir => $dir, ext => $ext};
}

sub param_of {
  my ($w) = @_;
  return undef unless $w->{bare} =~ /^$DASH([A-Za-z?][\w-]*)(:?)/;
  my ($name, $colon) = (lc $1, $2);
  my $rest;
  if ($colon) {
    my @parts = map { [@$_] } @{$w->{parts}};
    my $strip = length($name) + 2;
    while (@parts && $strip > 0) {
      my $n = length $parts[0][1];
      if ($n <= $strip) { $strip -= $n; shift @parts } else { $parts[0][1] = substr $parts[0][1], $strip; $strip = 0 }
    }
    $rest = {parts => \@parts, bare => '', escaped => 0} if @parts;
  }
  return {name => $name, value => $rest};
}

# Splits the arguments of a cmdlet into positional words, named values and switches. $takes lists the parameters that take
# a value; any prefix of one names it.
sub bind_args {
  my ($args, $takes) = @_;
  my %bound = (pos => [], named => {}, switches => []);
  my $pending;
  for my $arg (@$args) {
    my $p = @$arg ? param_of($arg->[0]) : undef;
    if ($p) {
      $pending = undef;
      my ($full) = grep { index($_, $p->{name}) == 0 } @$takes;
      if (!$full) { push @{$bound{switches}}, $p->{name}; next }
      if ($p->{value}) { push @{$bound{named}{$full}}, $p->{value}, @$arg[1 .. $#$arg] } else { $pending = $full }
      next;
    }
    if ($pending) { push @{$bound{named}{$pending}}, @$arg; $pending = undef; next }
    push @{$bound{pos}}, @$arg;
  }
  return \%bound;
}

sub switch_on { my ($b, $full) = @_; return grep { index($full, $_) == 0 } @{$b->{switches}} }

sub words_of { my ($b) = @_; return (@{$b->{pos}}, map { @{$b->{named}{$_}} } sort keys %{$b->{named}}) }

sub bash_of { return join ' ', map { render($_) } @_ }

sub literal_word { my ($t) = @_; return {parts => [['lit', $t]], bare => $t, escaped => 0} }

sub flush_blocks {
  for my $w (@_) { push @out, @{$w->{block}} if $w->{block} }
}

sub block_of {
  my ($w) = @_;
  refuse('a script block is held in a variable') unless $w->{block};
  return @{$w->{block}};
}

sub read_command {
  my ($name_word) = @_;
  my $c = command_name($name_word);
  my ($args, $redirects) = read_args();
  my $cmd = dispatch($c, $args, $redirects, 0);
  return {cmd => $cmd, words => [grep { !param_of($_) } flat($args)]};
}

# The Bash form of one command. $from_cmd: it was read in cmd.exe, where PowerShell's aliases do not apply.
sub dispatch {
  my ($c, $args, $redirects, $from_cmd) = @_;
  enter();
  my $result = translate($c, $args, $from_cmd);
  $depth--;
  return join ' ', grep { $_ ne '' } $result, @$redirects;
}

sub translate {
  my ($c, $args, $from_cmd) = @_;
  my ($name, $dir, $ext) = @$c{qw(name dir ext)};
  my $ctx = $pipe[-1];
  my $plain = $dir eq '' && $ext eq '';
  $name = $ALIAS{$name} if !$from_cmd && $plain && $ALIAS{$name};
  $name =~ s{^.*/}{};
  my @all = flat($args);

  if ($from_cmd) {
    my $done = cmd_builtin($name, \@all);
    return $done if defined $done;
  }
  refuse($REFUSED{$name}) if $REFUSED{$name};
  refuse('it redefines a command') if $name =~ /^(?:set|new|copy|rename)-item$/ && grep { text_of($_) =~ /^(?:alias|function):/i } @all;

  if ($name eq 'remove-item') {
    my $b = bind_args($args, [qw(path literalpath include exclude filter stream erroraction)]);
    my @paths = (@{$b->{pos}}, @{$b->{named}{path} // []}, @{$b->{named}{literalpath} // []});
    my $recurse = switch_on($b, 'recurse') || (grep { $_ eq 's' } @{$b->{switches}}) || $ctx->{recurse};
    flush_blocks(words_of($b));
    add_write(@paths ? @paths : @{$ctx->{upstream} // []});
    return join ' ', 'rm', ($recurse ? '-r' : ()), map { render($_) } @paths;
  }
  if ($name eq 'get-childitem') {
    $ctx->{recurse} = 1 if grep { my $p = param_of($_); $p && ($p->{name} eq 's' || index('recurse', $p->{name}) == 0) } @all;
    flush_blocks(@all);
    return join ' ', 'ls', map { render($_) } grep { !param_of($_) } @all;
  }
  if ($name eq 'get-content') {
    flush_blocks(@all);
    return join ' ', 'cat', map { render($_) } map { my $p = param_of($_); $p ? ($p->{value} // ()) : $_ } @all;
  }
  return stop_process($args) if $name eq 'stop-process';
  if ($name eq 'get-process') {
    my $b = bind_args($args, [qw(name id inputobject computername erroraction)]);
    flush_blocks(words_of($b));
    my @ids = @{$b->{named}{id} // []};
    my @names = (@{$b->{pos}}, @{$b->{named}{name} // []});
    push @seen_procs, 'get-process';
    if (@ids) { $ctx->{pids} = [@ids] } else { $ctx->{procs} = @names ? [@names] : [literal_word(ANY_PROCESS)] }
    return 'ps';
  }
  return start_process($args) if $name eq 'start-process';
  if ($name eq 'start-job' || $name eq 'start-threadjob') {
    my $b = bind_args($args, [qw(scriptblock filepath argumentlist name initializationscript throttlelimit inputobject)]);
    push @out, block_of($_) for @{$b->{named}{initializationscript} // []};
    if (my $file = $b->{named}{filepath}) { return bash_of(@$file) . ' &' }
    my @blocks = (@{$b->{named}{scriptblock} // []}, @{$b->{pos}});
    refuse('the job holds no script block') unless @blocks;
    return '( ' . join('; ', map { my @l = block_of($_); @l ? @l : ':' } $blocks[0]) =~ s/ &;/ &/gr . ' ) &';
  }
  if ($name eq 'invoke-command') {
    my $b = bind_args($args, [qw(scriptblock filepath argumentlist computername session inputobject credential)]);
    push @out, block_of($_) for @{$b->{named}{scriptblock} // []};
    my @rest = @{$b->{pos}};
    refuse('Invoke-Command gets its script block from a variable')
      if !$b->{named}{scriptblock} && !$b->{named}{filepath} && !grep { $_->{block} } @rest;
    flush_blocks(@rest);
    return $b->{named}{filepath} ? bash_of(@{$b->{named}{filepath}}) : '';
  }
  if ($name eq 'foreach-object') {
    for (@all) {
      next if $_->{block};
      my $p = param_of($_);
      refuse('ForEach-Object calls a method that runs code or ends a process')
        if !$p && $BAD_MEMBER{lc text_of($_)};
    }
    flush_blocks(@all);
    return '';
  }
  if ($name eq 'set-location' || $name eq 'push-location') {
    my $b = bind_args($args, [qw(path literalpath stackname)]);
    my ($to) = (@{$b->{named}{path} // []}, @{$b->{named}{literalpath} // []}, @{$b->{pos}});
    flush_blocks(words_of($b));
    return 'cd' unless $to;
    $cwd = full_path(text_of($to)) if is_literal($to);
    return 'cd ' . render($to);
  }
  if ($name eq 'new-object') {
    refuse('a COM object can start a program') if grep { my $p = param_of($_); $p && index('comobject', $p->{name}) == 0 } @all;
    if (grep { text_of($_) =~ $PROCESS_TYPE || text_of($_) =~ /scriptblock|management\.automation/i } @all) {
      refuse('it starts a process through .NET');
    }
    add_write(@all) if grep { text_of($_) =~ /streamwriter|filestream/i } @all;
  }
  writes_of($name, $args, $ctx);
  if ($name eq 'wmic') {
    refuse('wmic can end or start processes') if grep { text_of($_) =~ /^(?:delete|terminate|call)$/i } @all;
  }
  return task_kill(\@all) if $name eq 'taskkill';
  if ($name eq 'powershell' || $name eq 'pwsh') { return nested_powershell(\@all, $ctx) }
  if ($name eq 'cmd') { return nested_cmd(\@all, $ctx) }
  if ($name eq 'wsl') { return nested_wsl(\@all) }
  if ($name =~ /^(?:bash|sh|zsh|dash)$/) { return posix_shell($name, \@all) }
  if ($name eq 'run' && $dir =~ m{(?:^|/)windows/$}) { return kit_bin(@all) }
  check_subcommand($name, \@all);
  flush_blocks(@all);
  # The joined path is what a command around it reads, so the deny list sees it too.
  if ($name eq 'join-path') {
    my @parts = grep { !param_of($_) } @all;
    push @all, literal_word(join '/', map { text_of($_) } @parts) if @parts > 1 && !grep { !is_literal($_) } @parts;
  }

  # A script keeps its path, which the guards recognise the kit's tools by; a Windows program is named alone.
  my $word = $ext ne '' || $dir eq '' ? $name : $dir . $name;
  return join ' ', quote($word), map { render($_) } @all;
}

sub writes_of {
  my ($name, $args, $ctx) = @_;
  my @all = flat($args);
  if ($WRITES_FIRST{$name}) {
    my $b = bind_args($args, [qw(path literalpath filepath value name itemtype type encoding inputobject delimiter variable width)]);
    my @named = map { @{$b->{named}{$_} // []} } qw(path literalpath filepath);
    my @paths = @named ? @named : @{$b->{pos}} ? ($b->{pos}[0]) : @{$ctx->{upstream} // []};
    add_write(@paths);
    for my $leaf (@{$b->{named}{name} // []}) {
      add_write(map { literal_word(text_of($_) . '/' . text_of($leaf)) } @paths);
      add_write($leaf) unless @paths;
    }
    return;
  }
  if ($name =~ /^(?:copy|move|rename)-item$/) {
    my $b = bind_args($args, [qw(path literalpath destination newname filter include exclude)]);
    my @from = (@{$b->{named}{path} // []}, @{$b->{named}{literalpath} // []});
    my @rest = @{$b->{pos}};
    @from = (shift @rest) if !@from && @rest;
    my @to = (@{$b->{named}{destination} // []}, @{$b->{named}{newname} // []}, @rest);
    add_write(@to);
    add_write(@from) unless $name eq 'copy-item';
    return;
  }
  if ($name =~ /^invoke-(?:webrequest|restmethod)$/ || $name =~ /^(?:curl|wget)$/) {
    my $b = bind_args($args, [qw(outfile)]);
    add_write(@{$b->{named}{outfile} // []});
  }
}

# git and the host tools: the words that say what they do must be written out.
sub check_subcommand {
  my ($name, $words) = @_;
  return unless $name =~ /^(?:git|gh|glab|code-host)$/;
  my @w = @$words;
  my $need = $name eq 'git' || $name eq 'code-host' ? 1 : 2;
  while (@w && $need) {
    my $w = shift @w;
    if ($w->{bare} =~ /^$DASH/) {
      shift @w if text_of($w) =~ /^(?:-C|-c|-R|--repo|--git-dir|--work-tree|--namespace)$/;
      next;
    }
    refuse("what $name does is held in a variable or built by an expression") unless is_literal($w);
    # Windows finds git's own programs whatever the case.
    if ($name eq 'git') { $_->[1] = lc $_->[1] for @{$w->{parts}} }
    $need--;
  }
}

sub stop_process {
  my ($args) = @_;
  my $ctx = $pipe[-1];
  my $before = @seen_procs;
  my $b = bind_args($args, [qw(name id inputobject erroraction)]);
  flush_blocks(words_of($b));
  my @names = @{$b->{named}{name} // []};
  return join ' && ', map { 'pkill ' . render($_) } @names if @names;
  my @ids = (@{$b->{pos}}, @{$b->{named}{id} // []}, @{$b->{named}{inputobject} // []});
  # An id that came from a search by name is a kill by name.
  my $searched = grep {
    my $w = $_;
    ($w->{group} && @seen_procs) || grep { $_->[0] eq 'var' && $proc_var{lc $_->[1]} } @{$w->{parts}}
  } @ids;
  my $from_input = !@ids || grep { grep({ $_->[0] eq 'var' && $_->[1] eq '_' } @{$_->{parts}}) } @ids;
  if ($ctx->{input} && $from_input) {
    return bash_of_kill($ctx->{procs}) if $ctx->{procs};
    return 'kill ' . bash_of(@{$ctx->{pids}}) if $ctx->{pids};
    my @up = @{$ctx->{upstream} // []};
    return 'kill ' . bash_of(@up) if @up && !grep { !grep({ $_->[0] eq 'var' && !$proc_var{lc $_->[1]} } @{$_->{parts}}) } @up;
    return 'pkill ' . ANY_PROCESS;
  }
  return 'pkill ' . ANY_PROCESS if $searched;
  return 'kill ' . bash_of(@ids);
}

sub bash_of_kill { return join ' && ', map { 'pkill ' . render($_) } @{$_[0]} }

sub task_kill {
  my ($words) = @_;
  my @w = @$words;
  my @out_cmds;
  while (@w) {
    my $flag = lc text_of(shift @w);
    $flag =~ s{^//?|^-}{/};
    if ($flag eq '/im' && @w) { push @out_cmds, 'pkill ' . render(shift @w) }
    elsif ($flag eq '/pid' && @w) { push @out_cmds, 'kill ' . render(shift @w) }
    elsif ($flag eq '/fi' && @w) { shift @w; push @out_cmds, 'pkill ' . ANY_PROCESS }
    elsif ($flag !~ m{^/[ft]$}) { refuse('taskkill holds an argument the kit cannot read') }
  }
  return join ' && ', @out_cmds;
}

# Start-Process runs a program with a command line of its own.
sub start_process {
  my ($args) = @_;
  my $b = bind_args($args, [qw(filepath argumentlist args workingdirectory verb windowstyle redirectstandardinput
    redirectstandardoutput redirectstandarderror credential environment erroraction)]);
  for my $s (@{$b->{switches}}) {
    refuse('Start-Process has a parameter the kit does not know')
      unless grep { index($_, $s) == 0 } qw(wait nonewwindow passthru loaduserprofile usenewenvironment);
  }
  add_write(map { @{$b->{named}{$_} // []} } qw(redirectstandardoutput redirectstandarderror));
  my @pos = @{$b->{pos}};
  my $file = ($b->{named}{filepath} // [])->[0] // shift @pos;
  refuse('Start-Process names no program') unless $file;
  my @list = (@{$b->{named}{argumentlist} // []}, @{$b->{named}{args} // []}, @pos);
  my @argv;
  for my $w (@list) {
    refuse('the argument list is built at run time')
      if $w->{block} || grep { $_->[0] ne 'lit' } @{$w->{parts}} and !grep { $_->[0] eq 'lit' && $_->[1] ne '' } @{$w->{parts}};
    refuse('the argument list is built at run time') if $w->{group} && !text_of($w);
    push @argv, split_line($w);
  }
  my $cmd = dispatch(command_name($file), [map { [$_] } @argv], [], 0);
  return switch_on($b, 'wait') ? $cmd : "$cmd &";
}

# A string that becomes several arguments: split at blanks, double quotes group.
sub split_line {
  my ($w) = @_;
  my @words;
  my ($cur, $quoted);
  for my $p (@{$w->{parts}}) {
    refuse('the argument list is built at run time') if $p->[0] eq 'expr';
    if ($p->[0] eq 'var') { push @{($cur //= new_word())->{parts}}, $p; next }
    for my $piece (split /(\s+|")/, $p->[1]) {
      next if $piece eq '';
      if ($piece eq '"') { $quoted = !$quoted; $cur //= new_word(); next }
      if ($piece =~ /^\s+$/ && !$quoted) { push @words, $cur if $cur; undef $cur; next }
      $cur //= new_word();
      $cur->{bare} .= $piece unless @{$cur->{parts}};
      add_lit($cur, $piece);
    }
  }
  push @words, $cur if $cur;
  return @words;
}

sub joined_text {
  return join ' ', map {
    refuse('a command line for another shell is built at run time') if grep { $_->[0] eq 'expr' } @{$_->{parts}};
    text_of($_);
  } @_;
}

sub read_inner {
  my ($text) = @_;
  enter();
  local @out = ();
  my $at = pos $src;
  {
    local $src = $text;
    pos($src) = 0;
    read_statements(undef);
  }
  pos($src) = $at;
  $depth--;
  return @out;
}

sub braced { return join "\n", @_ }

sub nested_powershell {
  my ($words, $ctx) = @_;
  my @w = @$words;
  while (@w) {
    my $w = shift @w;
    my $t = text_of($w);
    if ($w->{block}) { push @out, @{$w->{block}}; return '' }
    refuse('PowerShell reads its commands from input') if $t =~ /^$DASH$/;
    if ($t =~ m{^(?:$DASH|/)([A-Za-z?]+)$}) {
      my $f = lc $1;
      if ($f eq 'ep' || (length $f > 1 && index('executionpolicy', $f) == 0)) { shift @w; next }
      refuse('-EncodedCommand hides the command') if $f eq 'ec' || index('encodedcommand', $f) == 0 || index('encodedarguments', $f) == 0;
      if (index('command', $f) == 0) {
        refuse('-Command reads the commands from input') if !@w || text_of($w[0]) eq '-';
        if ($w[0]{block}) { push @out, @{$w[0]{block}}; return '' }
        return braced(read_inner(joined_text(@w)));
      }
      if (index('file', $f) == 0) {
        refuse('-File reads the commands from input') if !@w || text_of($w[0]) eq '-';
        return join ' ', 'powershell', '-File', map { render($_) } @w;
      }
      next if grep { index($_, $f) == 0 } qw(noprofile noninteractive nologo noexit sta mta help);
      next if $f eq 'nop' || $f eq 'noni';
      if ($f eq 'wd' || grep { index($_, $f) == 0 } qw(windowstyle version workingdirectory inputformat outputformat configurationname)) {
        shift @w;
        next;
      }
      refuse('PowerShell gets a parameter the kit does not know');
    }
    unshift @w, $w;
    return join ' ', 'powershell', map { render($_) } @w if $t =~ /\.ps1$/i;
    return braced(read_inner(joined_text(@w)));
  }
  refuse('PowerShell reads its commands from input') if $ctx->{input};
  return 'powershell';
}

sub nested_cmd {
  my ($words, $ctx) = @_;
  my @w = @$words;
  while (@w) {
    my $t = text_of(shift @w);
    if ($t =~ m{^//?[ck](.*)$}is) {
      my $text = join ' ', grep { $_ ne '' } $1, joined_text(@w);
      return read_cmd_line($text);
    }
    refuse('cmd gets an argument the kit does not know') unless $t =~ m{^//?[a-z](?::\w+)?$}i;
  }
  refuse('cmd reads its commands from input') if $ctx->{input};
  return 'cmd';
}

# The text cmd.exe gets: its own quoting, operators and builtins.
sub read_cmd_line {
  my ($text) = @_;
  enter();
  $text =~ s/%(userprofile|homepath)%/$home/gi;
  $text =~ s/%homedrive%//gi;
  $text =~ s/^\s*"(.*)"\s*$/$1/s if $text =~ /^\s*"\s*(?:\S+\s.*)"\s*$/s && ($text =~ tr/"//) == 2;
  my (@lines, @words, @redirects, $cur, $redirect);
  my $op = '';
  my $word_end = sub {
    return unless defined $cur;
    if ($redirect) {
      add_write(literal_word($cur)) unless lc $cur eq 'nul';
      push @redirects, "$redirect " . (lc $cur eq 'nul' ? DEV_NULL : quote(posix_path($cur)));
      $redirect = '';
    } else {
      push @words, $cur;
    }
    undef $cur;
  };
  my $command_end = sub {
    my ($next) = @_;
    $word_end->();
    if (@words) {
      my @w = @words;
      $w[0] =~ s/^\@//;
      shift @w while @w && ($w[0] eq '' || lc $w[0] eq 'call');
      splice @w, 0, 1, $1, $2 if @w && $w[0] =~ m{^(del|erase|rmdir|rd|dir|type|cd|start|copy|move)(/.*)$}i;
      @w = map { m{^(?:/[a-z](?::\w*)?){2,}$}i ? (m{(/[^/]*)}g) : $_ } @w;
      if (@w) {
        my $background = 0;
        if (lc $w[0] eq 'start') {
          shift @w;
          $background = 1;
          shift @w if @w && $w[0] eq '';
          while (@w && $w[0] =~ m{^//?\w+$}) { $background = 0 if lc(shift(@w)) =~ /wait$/ }
          refuse('start names no program') unless @w;
        }
        refuse('cmd builds a command name at run time') if $w[0] =~ /[%!]/;
        my $name = literal_word(shift @w);
        my $cmd = dispatch(command_name($name), [map { [literal_word($_)] } @w], [], 1);
        $cmd = "$cmd &" if $background || $next eq '&';
        my $line = join ' ', grep { $_ ne '' } $cmd, @redirects;
        if ($line ne '') {
          if ($op ne '' && @lines) { $lines[-1] .= " $op $line" } else { push @lines, $line }
        }
      }
    }
    $op = $next eq '&' ? '' : $next;
    @words = ();
    @redirects = ();
  };
  pos($text) = 0;
  while (pos($text) < length $text) {
    if ($text =~ /\G"([^"]*)("?)/gc) { $cur .= $1; next }
    if ($text =~ /\G(&&|\|\||\||&|\n)/gc) { $command_end->($1 eq "\n" || $1 eq '&' ? '' : $1); next }
    if ($text =~ /\G[\^()<]/gc) { refuse('cmd syntax the kit cannot read (^, parentheses or input redirection)') }
    if ($text =~ /\G[12]?>&[12]/gc) { $word_end->(); next }
    if ($text =~ /\G(?:(?<=\s)|^)?[12]?(>>?)/gc) { $word_end->(); $redirect = $1; next }
    if ($text =~ /\G[\s,;=]+/gc) { $word_end->(); next }
    if ($text =~ /\G([^"&|\n\^()<>\s,;=]+)/gc) { $cur .= $1; next }
    $text =~ /\G(.)/gcs;
    $cur .= $1;
  }
  $command_end->('');
  $depth--;
  return join "\n", @lines;
}

sub cmd_builtin {
  my ($name, $words) = @_;
  if ($name =~ /^(?:del|erase|rmdir|rd)$/) {
    my @paths = grep { text_of($_) !~ m{^/[a-z](?::\S*)?$}i } @$words;
    my $recurse = grep { text_of($_) =~ m{^/s$}i } @$words;
    add_write(@paths);
    return join ' ', 'rm', ($recurse ? '-r' : ()), map { render($_) } @paths;
  }
  if ($name eq 'type') { return 'cat ' . bash_of(@$words) }
  if ($name eq 'cd' || $name eq 'chdir' || $name eq 'pushd') {
    my @to = grep { text_of($_) !~ m{^/d$}i } @$words;
    $cwd = full_path(text_of($to[0])) if @to;
    return 'cd ' . bash_of(@to);
  }
  if ($name =~ /^(?:copy|move|ren|rename|xcopy|robocopy|mklink)$/) {
    my @paths = grep { text_of($_) !~ m{^/[a-z]}i } @$words;
    add_write($name =~ /^(?:copy|xcopy|robocopy)$/ && @paths > 1 ? @paths[1 .. $#paths] : @paths);
    return $name . ' ' . bash_of(@$words);
  }
  refuse("cmd's $name builds commands at run time") if $name eq 'for' || $name eq 'if' || $name eq 'doskey';
  return undef;
}

sub nested_wsl {
  my ($words) = @_;
  my @w = @$words;
  while (@w) {
    my $t = text_of($w[0]);
    if ($t =~ /^(?:-e|--exec|--)$/) { shift @w; last }
    if ($t =~ /^(?:-d|--distribution|-u|--user|--cd)$/) { splice @w, 0, 2; next }
    if ($t =~ /^--(?:list|status|version|shutdown|update|help)$|^-[lv]$/) { return 'wsl ' . bash_of(@w) }
    refuse('wsl gets an argument the kit does not know') if $t =~ /^-/;
    last;
  }
  return 'wsl' unless @w;
  return 'bash -c ' . quote(joined_text(@w));
}

# The kit's own entry point from outside Bash: its script and arguments are what runs.
sub kit_bin {
  my @w = @_;
  refuse('windows/run names no script') unless @w && is_literal($w[0]);
  my $script = posix_path(text_of(shift @w));
  $script = KIT_BIN . $script unless $script =~ m{^/} || index($script, KIT_BIN) == 0;
  check_subcommand(($script =~ m{([^/]*)$})[0], \@w);
  return join ' ', quote($script), map { render($_) } @w;
}

sub posix_shell {
  my ($name, $words) = @_;
  my @w = @$words;
  if (@w && is_literal($w[0]) && substr(posix_path(text_of($w[0])), -length RUN_SUFFIX) eq RUN_SUFFIX) {
    shift @w;
    return kit_bin(@w);
  }
  my @r;
  my $script = 0;
  for my $w (@w) {
    push @r, render($w, $script);
    $script = 1 if text_of($w) =~ /^-[A-Za-z]*c[A-Za-z]*$/;
  }
  return join ' ', $name, @r;
}

# ---- main ----
binmode STDIN;
binmode STDOUT;
my $bash = eval {
  local $/;
  my $text = <STDIN> // '';
  utf8::decode($text);
  $text =~ s/^\x{feff}//;
  refuse('it holds a control character') if $text =~ /[\x00\x1e]/;
  $text =~ s/\r\n?/\n/g;
  $src = $text;
  pos($src) = 0;
  read_statements(undef);
  join "\n", @out;
};
my ($verdict, $body);
if (defined $bash) {
  ($verdict, $body) = ('ok', $bash);
  if ($ENV{AG_PS_WRITES}) {
    my %seen;
    my @w = grep { $_ ne '' && !/\n/ && !$seen{$_}++ } @writes;
    $body .= WRITES_MARK . join("\n", @w) if @w;
  }
} else {
  my $why = $@ =~ /^refuse:(.*)$/m ? $1 : 'the reader failed';
  ($verdict, $body) = ('refuse', $why);
}
my $answer = "$verdict\n$body";
utf8::encode($answer);
print $answer;
