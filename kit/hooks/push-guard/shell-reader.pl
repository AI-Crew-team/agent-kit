#!/usr/bin/env perl
# The shell reader that push-guard and kill-guard share: it splits Bash text into tokens the way bash would for what
# matters here (quotes, $'...' and $"..." among them, escapes, comments, heredocs, here-strings, redirections, ; && || | & newlines, ( ), $( ) and
# backticks). Loaded with `require` by push-guard's pushes.pl and kill-guard's kills.pl; it prints nothing and runs nothing.
# The loader sets $home (what ~ and $HOME read as) before it calls tokens().
use strict;
use warnings;

our $home;
# Programs that run the command given after them. merge-word (lands.pl), push-guard (pushes.pl) and kill-guard (kills.pl)
# all read this one table, through wrapper_of. A program here is named in merge-word's cheap.sh too (CHEAP_WRAPPERS), and
# merge-word's test holds the two lists against each other. An entry, every field optional:
#   sub        the subcommand that makes it one (`mise exec`; `mise run` is not); options may stand before it
#   value      options that take the next word
#   operands   how many words come before the command (the time of `timeout`, the folder of `direnv exec`)
#   dashes     the command stands after a `--`; the words before it name tools or secrets
#   chdir      options naming the folder the command runs in; $1 is the folder written onto the option
#   string     options whose argument is the command as one shell string; $1 is one written onto the option
#   rest       that string takes the words after it too (`env -S`)
#   shell_flag an option that makes all the words after it one shell string (`pnpm -c`)
#   shell      the words after the options are one shell string (`watch`)
#   none       options with which nothing runs (`command -v`)
my $SHELL_STRING = qr/^-[A-Za-z]*c$/;
my $COMMAND_STRING = qr/^(?:-c|--command|--call)(?:=(.*))?$/s;
my $TIMEOUT_VALUES = qr/^(?:-[sk]|--signal|--kill-after)$/;
my $UV_VALUES = qr/^(?:--(?:extra|no-extra|group|no-group|only-group|env-file|with|with-editable|with-requirements|package|python|directory|project|from|index|default-index|index-url|extra-index-url|find-links|python-platform|cache-dir|config-file|color|python-preference|refresh-package|reinstall-package|upgrade-package|resolution|prerelease|keyring-provider|link-mode|config-setting|exclude-newer|allow-insecure-host)|-[pPifC])$/;
our %WRAPPERS = (
  env => {value => qr/^(?:-[i0v]*[uCSP]|--unset|--chdir|--split-string)$/, chdir => qr/^(?:-[i0v]*C|--chdir=?)(.*)$/s,
    string => qr/^(?:-[i0v]*S|--split-string=?)(.*)$/s, rest => 1},
  sudo => {value => qr/^(?:-[ugCDhprtUT]|--user|--group|--close-from|--chdir|--host|--prompt|--role|--type|--other-user)$/,
    chdir => qr/^(?:-D|--chdir=?)(.*)$/s},
  doas => {value => qr/^-[uCa]$/},
  nice => {value => qr/^(?:-n|--adjustment)$/},
  gnice => {value => qr/^(?:-n|--adjustment)$/},
  exec => {value => qr/^-a$/},
  xargs => {value => qr/^-[IinPLdEsa]$/},
  timeout => {value => $TIMEOUT_VALUES, operands => 1},
  gtimeout => {value => $TIMEOUT_VALUES, operands => 1},
  time => {value => qr/^-[of]$/},
  command => {none => qr/^-[vV]/},
  caffeinate => {value => qr/^-[tw]$/},
  stdbuf => {value => qr/^(?:-[ioe]|--input|--output|--error)$/},
  ionice => {value => qr/^-[cnpPu]$/},
  taskpolicy => {value => qr/^-[cdgtlp]$/},
  arch => {value => qr/^-(?:arch|e|d)$/},
  flock => {value => qr/^(?:-[wE]|--timeout|--conflict-exit-code)$/, operands => 1, string => $SHELL_STRING},
  script => {value => qr/^-t$/, operands => 1, string => $SHELL_STRING},
  watch => {value => qr/^(?:-n|--interval)$/, shell => 1},
  xcrun => {value => qr/^--?(?:sdk|toolchain)$/, none => qr/^(?:-f|--find|--show-[a-z-]+)$/},
  'with-secret' => {dashes => 1},
  mise => {sub => qr/^(?:exec|x)$/, dashes => 1, chdir => qr/^(?:-C|--cd=?)(.*)$/s, string => $COMMAND_STRING,
    value => qr/^(?:-C|--cd|-E|--env|-j|--jobs|--allow-env|--allow-net|--allow-read|--allow-write|--log-level|--output)$/},
  op => {sub => qr/^run$/, value => qr/^(?:--env-file|--account|--config|--session|--format|--encoding)$/},
  direnv => {sub => qr/^exec$/, operands => 1},
  uv => {sub => qr/^run$/, value => $UV_VALUES, chdir => qr/^--directory(?:=(.*))?$/s},
  uvx => {value => $UV_VALUES},
  npx => {value => qr/^(?:-p|--package|-w|--workspace|-c|--call)$/, string => $COMMAND_STRING},
  npm => {sub => qr/^(?:exec|x)$/, value => qr/^(?:--package|-w|--workspace|--prefix|-c|--call)$/, string => $COMMAND_STRING},
  pnpm => {sub => qr/^(?:exec|dlx)$/, value => qr/^(?:-C|--dir|-F|--filter|--package)$/,
    chdir => qr/^(?:-C|--dir=?)(.*)$/s, shell_flag => qr/^(?:-c|--shell-mode)$/},
  yarn => {sub => qr/^(?:exec|dlx)$/, value => qr/^(?:--cwd|-p|--package)$/, chdir => qr/^--cwd(?:=(.*))?$/s},
  bun => {sub => qr/^x$/},
  bunx => {value => qr/^(?:-p|--package)$/},
  poetry => {sub => qr/^run$/, value => qr/^(?:-C|--directory|-P|--project)$/, chdir => qr/^(?:-C|--directory=?)(.*)$/s},
  bundle => {sub => qr/^exec$/},
  map { $_ => {} } qw(nohup builtin noglob nocorrect coproc source . setsid chronic unbuffer corepack),
);
# What the letter escapes of $'...' stand for.
my %ANSI = (a => "\a", b => "\b", e => "\e", E => "\e", f => "\f", n => "\n", r => "\r", t => "\t", v => "\x0b",
  '\\' => '\\', "'" => "'", '"' => '"', '?' => '?');
my $OCTAL = 8;
my $BYTE_MASK = 0xff;
my $CONTROL_MASK = 0x1f;
my $DELETE_BYTE = 127;   # \c? is DEL, as in bash
my $LAST_CODE_POINT = 0x10ffff;

# The text bash makes of the $'...' whose content starts at $i of $s, as bytes, and the index just past its closing quote.
# A NUL ends the text, as in bash, and the rest of the quotes is read past.
sub ansi_quoted {
  my ($s, $i) = @_;
  my ($out, $ended, $n) = ('', 0, length $s);
  while ($i < $n) {
    my $c = substr($s, $i, 1);
    last if $c eq "'";
    my ($add, $used) = ($c, 1);
    if ($c eq '\\' && $i + 1 < $n) {
      pos($s) = $i + 1;
      if ($s =~ /\G([0-7]{1,3})/gc) { $add = chr(oct($1) & $BYTE_MASK) }
      elsif ($s =~ /\Gx([0-9A-Fa-f]{1,2})/gc) { $add = chr(hex $1) }
      elsif ($s =~ /\G(?:u([0-9A-Fa-f]{1,4})|U([0-9A-Fa-f]{1,8}))/gc) {
        my $code = hex($1 // $2);
        $add = $code <= $LAST_CODE_POINT ? chr $code : '';
        utf8::encode($add);
      }
      elsif ($s =~ /\Gc(.)/gcs) { $add = chr($1 eq '?' ? $DELETE_BYTE : ord($1) & $CONTROL_MASK) }
      else { my $e = substr($s, $i + 1, 1); pos($s) = $i + 2; $add = exists $ANSI{$e} ? $ANSI{$e} : "\\$e" }
      $used = pos($s) - $i;
    }
    $ended = 1 if $add eq "\0";
    $out .= $add unless $ended;
    $i += $used;
  }
  return ($out, $i + 1);
}

our $OPS = qr/\G(<<<|<<-|<<|>>|>&|<&|>\||<>|&>>|&>|&&|\|\||;;|;&|\|&|[<>|&;()])/;

# What the words of a command say when the first one is a program that runs the command after it (%WRAPPERS), else nothing:
# {nothing => 1} when it runs no command, {string => text} when the command is one shell string, else {used => how many
# words stand before the command}; {dir => folder as written} when it names the folder to run in.
sub wrapper_of {
  my (@w) = @_;
  (my $name = $w[0] // '') =~ s{.*/}{};
  my $wrapper = $WRAPPERS{$name} or return;
  my $sub = $wrapper->{sub};
  my ($i, $dir, $dashed) = (1, undef, 0);
  while ($i < @w) {
    my $word = $w[$i];
    if ($word eq '--') { $i++; $dashed = 1; last }
    if ($word =~ /^-./) {
      return {nothing => 1} if $wrapper->{none} && $word =~ $wrapper->{none};
      if ($wrapper->{chdir} && $word =~ $wrapper->{chdir}) { $dir = defined $1 && $1 ne '' ? $1 : $w[$i + 1] }
      if ($wrapper->{string} && $word =~ $wrapper->{string}) {
        my $text = $1 // '';
        my @rest = @w[$i + 1 .. $#w];
        $text = shift(@rest) // '' if $text eq '';
        $text = join ' ', $text, @rest if $wrapper->{rest};
        return {string => $text, dir => $dir};
      }
      return {string => join(' ', @w[$i + 1 .. $#w]), dir => $dir} if $wrapper->{shell_flag} && $word =~ $wrapper->{shell_flag};
      $i += $wrapper->{value} && $word =~ $wrapper->{value} ? 2 : 1;
      next;
    }
    if (defined $sub) { return unless $word =~ $sub; $sub = undef; $i++; next }
    last unless $wrapper->{dashes};
    $i++;
  }
  return if defined $sub;
  return {nothing => 1} if $wrapper->{dashes} && !$dashed;
  $i += $wrapper->{operands} // 0;
  # `flock FILE -c CMD` and `script FILE -c CMD`: the string stands after the operand.
  return {string => $w[$i + 1] // '', dir => $dir} if $wrapper->{operands} && $wrapper->{string} && ($w[$i] // '') =~ $wrapper->{string};
  return {string => join(' ', @w[$i .. $#w]), dir => $dir} if $wrapper->{shell} && $i < @w;
  return {used => $i, dir => $dir};
}

# Index just past the ")" that closes the "(" before $i; the end of $s when there is none.
sub close_paren {
  my ($s, $i) = @_;
  my ($depth, $n) = (1, length $s);
  my @heredocs;   # a heredoc body inside is text: its quotes and parentheses count for nothing
  while ($i < $n) {
    my $c = substr($s, $i, 1);
    if ($c eq '<' && substr($s, $i - 1, 1) ne '<' && substr($s, $i) =~ /^<<(-?)[ \t]*\\?(["']?)([A-Za-z_][A-Za-z0-9_.-]*)\2/) {
      push @heredocs, [$3, $1];
      $i += length $&;
      next;
    }
    if ($c eq "\n" && @heredocs) {
      $i++;
      for my $h (@heredocs) {
        my ($delim, $strip) = @$h;
        while ($i < $n) {
          my $e = index($s, "\n", $i); $e = $n if $e < 0;
          my $line = substr($s, $i, $e - $i); $i = $e + 1;
          $line =~ s/^\t+// if $strip;
          last if $line eq $delim;
        }
      }
      @heredocs = ();
      next;
    }
    if ($c eq '\\') { $i += 2; next }
    if ($c eq '$' && substr($s, $i + 1, 1) eq "'") { (undef, $i) = ansi_quoted($s, $i + 2); next }
    if ($c eq "'") { my $j = index($s, "'", $i + 1); $i = $j < 0 ? $n : $j + 1; next }
    if ($c eq '"') { $i = close_dquote($s, $i + 1); next }
    if ($c eq '(') { $depth++ }
    elsif ($c eq ')') { $depth--; return $i + 1 if $depth == 0 }
    $i++;
  }
  return $n;
}

sub close_dquote {   # index just past the closing double quote
  my ($s, $i) = @_;
  my $n = length $s;
  while ($i < $n) {
    my $c = substr($s, $i, 1);
    if ($c eq '\\') { $i += 2; next }
    return $i + 1 if $c eq '"';
    if ($c eq '$' && substr($s, $i + 1, 1) eq '(') { $i = close_paren($s, $i + 2); next }
    $i++;
  }
  return $n;
}

sub close_backtick {
  my ($s, $i) = @_;
  my $n = length $s;
  while ($i < $n) {
    my $c = substr($s, $i, 1);
    if ($c eq '\\') { $i += 2; next }
    return $i + 1 if $c eq '`';
    $i++;
  }
  return $n;
}

# Reads a $ expansion at $i (the "$"). Returns (new index, literal text or undef for unknown, sub-command text or undef).
sub dollar {
  my ($s, $i) = @_;
  my $two = substr($s, $i + 1, 2);
  if ($two eq '((') { my $e = close_paren($s, $i + 2); $e = close_paren($s, $e) if substr($s, $e, 1) eq ')'; return ($e, undef, undef) }
  if (substr($two, 0, 1) eq '(') { my $e = close_paren($s, $i + 2); return ($e, undef, substr($s, $i + 2, $e - $i - 3)) }
  pos($_[0]) = $i + 1;
  if ($_[0] =~ /\G\{HOME\}/gc) { return ($i + length('${HOME}'), $home, undef) }
  if ($_[0] =~ /\GHOME(?![A-Za-z0-9_])/gc) { return ($i + length('$HOME'), $home, undef) }
  if ($_[0] =~ /\G(\{[^}]*\}?)/gc) { return ($i + 1 + length($1), undef, undef) }
  if ($_[0] =~ /\G([A-Za-z_][A-Za-z0-9_]*|[0-9@*#?\$!-])/gc) { return ($i + 1 + length($1), undef, undef) }
  return ($i + 1, '$', undef);
}

# The expansion that stands in $_[0] from $i to $e, as written. A name that only quoting ends, with a name character after
# it ("$a"b, $a''b, $a\b), is written ${a}, so that the two do not read as the one name ab.
sub expansion {
  my (undef, $i, $e) = @_;
  my $text = substr($_[0], $i, $e - $i);
  return $text unless $text =~ /^\$([A-Za-z_][A-Za-z0-9_]*)$/;
  my $name = $1;
  pos($_[0]) = $e;
  return $_[0] =~ /\G(?:["'\\]\n?)+[A-Za-z0-9_]/gc ? "\${$name}" : $text;
}

# The commands bash runs in the body of a heredoc whose delimiter is not quoted: $( ) and backticks, not $(( )).
sub body_subs {
  my ($s) = @_;
  my @subs;
  my ($i, $n) = (0, length $s);
  while ($i < $n) {
    my $c = substr($s, $i, 1);
    if ($c eq '\\') { $i += 2; next }
    if ($c eq '`') { my $e = close_backtick($s, $i + 1); push @subs, {t => 'sub', v => substr($s, $i + 1, $e - $i - 2)}; $i = $e; next }
    if ($c eq '$') { my ($e, undef, $sub) = dollar($s, $i); push @subs, {t => 'sub', v => $sub} if defined $sub; $i = $e; next }
    $i++;
  }
  return @subs;
}

# Splits shell text into tokens: {t => 'w', v => word, x => 1 when part of it is unknown, bare => 1 when an unquoted `$`
# stands in it, so the shell would split it}, {t => 'op', v => op},
# {t => 'sub', v => text of a $( ) or backtick command}, {t => 'hd', body => heredoc text}, {t => 'hs', v => here-string, x},
# {t => 'in', v => the file an input redirection reads}.
sub tokens {
  my ($s) = @_;
  $s =~ s/\$(?:\\\n)+(?=["'])/\$/g;   # bash joins a continued line first, so `$\<newline>'x'` is $'x'
  my (@tok, @pending);
  my ($w, $in, $x, $next, $bare) = ('', 0, 0, '', 0);
  my $quoted = 0;   # the word holds a quote or an escape: as a heredoc delimiter, it keeps the body literal
  my $n = length $s;
  my $i = 0;
  my $end_word = sub {
    return unless $in;
    my $literal = $quoted; $quoted = 0;
    if ($next eq 'redir') { }
    elsif ($next eq 'in') { push @tok, {t => 'in', v => $w} }
    elsif ($next eq 'hs') { push @tok, {t => 'hs', v => $w, x => $x} }
    elsif ($next eq 'hd' || $next eq 'hd-') { my $h = {t => 'hd', delim => $w, strip => $next eq 'hd-', literal => $literal, body => ''}; push @tok, $h; push @pending, $h }
    else { push @tok, {t => 'w', v => $w, x => $x, bare => $bare} }
    ($w, $in, $x, $next, $bare) = ('', 0, 0, '', 0);
  };
  while ($i < $n) {
    my $c = substr($s, $i, 1);
    if ($c eq ' ' || $c eq "\t") { $end_word->(); $i++; next }
    if ($c eq "\n") {
      $end_word->(); $i++;
      for my $h (@pending) {
        while ($i < $n) {
          my $e = index($s, "\n", $i); $e = $n if $e < 0;
          my $line = substr($s, $i, $e - $i); $i = $e + 1;
          (my $cmp = $line) =~ s/^\t+// if $h->{strip};
          $cmp = $line unless $h->{strip};
          last if $cmp eq $h->{delim};
          $h->{body} .= "$line\n";
        }
      }
      push @tok, map { body_subs($_->{body}) } grep { !$_->{literal} } @pending;
      @pending = ();
      push @tok, {t => 'op', v => "\n"};
      next;
    }
    if ($c eq '#' && !$in) { my $e = index($s, "\n", $i); $i = $e < 0 ? $n : $e; next }
    if ($c eq "'") { $quoted = 1; my $e = index($s, "'", $i + 1); $e = $n if $e < 0; $w .= substr($s, $i + 1, $e - $i - 1); $in = 1; $i = $e + 1; next }
    if ($c eq '"') {
      $in = 1; $quoted = 1; $i++;
      while ($i < $n) {
        my $d = substr($s, $i, 1);
        last if $d eq '"';
        if ($d eq '\\') {
          my $f = substr($s, $i + 1, 1);
          if ($f =~ /^[\\"\$`]$/) { $w .= $f } elsif ($f ne "\n") { $w .= "\\$f" }
          $i += 2; next;
        }
        if ($d eq '`') { my $e = close_backtick($s, $i + 1); push @tok, {t => 'sub', v => substr($s, $i + 1, $e - $i - 2)}; $x = 1; $i = $e; next }
        if ($d eq '$') {
          my ($e, $lit, $sub) = dollar($s, $i);
          push @tok, {t => 'sub', v => $sub} if defined $sub;
          if (defined $lit) { $w .= $lit } else { $x = 1; $w .= expansion($s, $i, $e) }
          $i = $e; next;
        }
        $w .= $d; $i++;
      }
      $i++; next;
    }
    if ($c eq '\\') { $quoted = 1; my $f = substr($s, $i + 1, 1); if ($f ne "\n") { $w .= $f; $in = 1 } $i += 2; next }
    if ($c eq '`') { my $e = close_backtick($s, $i + 1); push @tok, {t => 'sub', v => substr($s, $i + 1, $e - $i - 2)}; $x = 1; $in = 1; $i = $e; next }
    # $'...' is its decoded text, and $"..." reads as "...".
    if ($c eq '$' && substr($s, $i + 1, 1) eq "'") { my ($text, $e) = ansi_quoted($s, $i + 2); $w .= $text; $in = 1; $quoted = 1; $i = $e; next }
    if ($c eq '$' && substr($s, $i + 1, 1) eq '"') { $i++; next }
    if ($c eq '$') {
      my ($e, $lit, $sub) = dollar($s, $i);
      push @tok, {t => 'sub', v => $sub} if defined $sub;
      if (defined $lit) { $w .= $lit } else { $x = 1; $bare = 1; $w .= expansion($s, $i, $e) }
      $in = 1; $i = $e; next;
    }
    if ($c eq '~' && !$in && substr($s, $i + 1, 1) =~ m{^(/|\s|)$}) { $w .= $home; $in = 1; $i++; next }
    if (($c eq '<' || $c eq '>') && substr($s, $i + 1, 1) eq '(') {
      my $e = close_paren($s, $i + 2);
      push @tok, {t => 'sub', v => substr($s, $i + 2, $e - $i - 3)};
      $w .= substr($s, $i, $e - $i); $x = 1; $in = 1; $i = $e; next;
    }
    pos($s) = $i;
    if ($s =~ /$OPS/gc) {
      my $op = $1;
      if ($op =~ /^[<>]|^&>/) {
        if ($in && $w =~ /^\d+$/ && !$x) { ($w, $in) = ('', 0) } else { $end_word->() }
        $next = $op eq '<<<' ? 'hs' : $op eq '<<' ? 'hd' : $op eq '<<-' ? 'hd-' : $op eq '<' || $op eq '<>' ? 'in' : 'redir';
        $i += length $op; next;
      }
      $end_word->();
      push @tok, {t => 'op', v => $op};
      $i += length $op; next;
    }
    $w .= $c; $in = 1; $i++;
  }
  $end_word->();
  return @tok;
}

1;
