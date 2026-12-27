#!/usr/bin/perl
# scan.pl: reads one shell command on stdin; prints "bg" when it puts a job in the shell's
# background and does not wait for it in the same command, else nothing.
# A background job is a lone `&` operator outside quotes, heredoc bodies, comments, ${...} and
# arithmetic. `&&`, `|&`, `>&`, `<&`, `&>` and `\&` are not. A job is waited for when a `wait`
# command follows the last background `&` and no `disown` does.
use strict;
use warnings;

local $/;
my $s = <STDIN> // '';
exit 0 unless index($s, '&') >= 0;

my $n = length $s;
my ($i, $last_bg, $out) = (0, -1, '');   # $out: the unquoted text, to look for wait and disown
my @heredocs;                            # pending [delimiter, strip_tabs]

sub at_word_start { my $p = shift; return $p == 0 || substr($s, $p - 1, 1) =~ /[\s;&|()]/; }

# skip_balanced(open, close, from): index after the matching close.
sub skip_balanced {
  my ($o, $c, $p) = @_;
  my $d = 0;
  for (; $p < $n; $p++) {
    my $ch = substr($s, $p, 1);
    if ($ch eq '\\') { $p++; next; }
    $d++ if $ch eq $o;
    if ($ch eq $c) { $d--; return $p + 1 if $d == 0; }
  }
  return $n;
}

while ($i < $n) {
  my $ch = substr($s, $i, 1);
  my $nx = $i + 1 < $n ? substr($s, $i + 1, 1) : '';

  if ($ch eq '\\') { $i += 2; next; }
  if ($ch eq "'") { my $e = index($s, "'", $i + 1); $i = $e < 0 ? $n : $e + 1; next; }
  if ($ch eq '$' && $nx eq "'") {
    my $p = $i + 2;
    while ($p < $n && substr($s, $p, 1) ne "'") { $p += substr($s, $p, 1) eq '\\' ? 2 : 1; }
    $i = $p + 1; next;
  }
  if ($ch eq '"') {
    my $p = $i + 1;
    while ($p < $n && substr($s, $p, 1) ne '"') { $p += substr($s, $p, 1) eq '\\' ? 2 : 1; }
    $i = $p + 1; next;
  }
  if ($ch eq '$' && $nx eq '{') { $i = skip_balanced('{', '}', $i + 1); next; }
  if ($ch eq '$' && substr($s, $i, 3) eq '$((') { $i = skip_balanced('(', ')', $i + 1); next; }
  if ($ch eq '(' && $nx eq '(' && at_word_start($i)) { $i = skip_balanced('(', ')', $i); next; }
  if ($ch eq '#' && at_word_start($i)) { my $e = index($s, "\n", $i); $i = $e < 0 ? $n : $e; next; }
  if ($ch eq '<' && substr($s, $i, 2) eq '<<' && substr($s, $i, 3) ne '<<<') {
    my $rest = substr($s, $i + 2);
    if ($rest =~ /^(-?)[ \t]*(?:'([^'\n]*)'|"([^"\n]*)"|\\?([A-Za-z0-9_]+))/) {
      push @heredocs, [($2 // $3 // $4), $1 eq '-'];
      $i += 2 + length $&; next;
    }
  }
  if ($ch eq "\n" && @heredocs) {
    my $p = $i + 1;
    for my $h (@heredocs) {
      my ($delim, $tabs) = @$h;
      while ($p < $n) {
        my $e = index($s, "\n", $p); $e = $n if $e < 0;
        my $line = substr($s, $p, $e - $p);
        $line =~ s/^\t+// if $tabs;
        $p = $e + 1;
        last if $line eq $delim;
      }
    }
    @heredocs = ();
    $out .= "\n"; $i = $p; next;
  }
  if ($ch eq '&') {
    if ($nx eq '&') { $out .= '&&'; $i += 2; next; }
    my $pv = $i > 0 ? substr($s, $i - 1, 1) : '';
    if ($nx eq '>' || $pv eq '>' || $pv eq '<' || $pv eq '|') { $out .= '&'; $i++; next; }
    $last_bg = length $out;
    $out .= ';';   # a background & ends a command, like ;
    $i++; next;
  }
  $out .= $ch; $i++;
}

exit 0 if $last_bg < 0;
my $after = substr($out, $last_bg);
my $cmd = qr/(?:^|[;&|(\n]|\bdo|\bthen)\s*/;
exit 0 if $after =~ /${cmd}wait\b/ && $out !~ /${cmd}disown\b/;
print "bg\n";
