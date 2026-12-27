#!/usr/bin/env perl
# toml-entries.pl: reads a TOML file, and adds or removes the few entries the kit owns in one, leaving every other byte as
# it was. Grok keeps its permission rules and shell variables in config.toml and Codex the trust in its hooks there, so
# install and doctor need this. Core Perl only. It never prints a line of the file: such a file may hold keys.
#
#   toml-entries.pl get FILE KEY...    the value at that path, a string without its quotes; exit 1 when there is none
#   toml-entries.pl list FILE KEY...   the strings of the array at that path, one per line; exit 1 when there is none
#   toml-entries.pl edit FILE OUT      writes to OUT the text of FILE with the wanted entries, and prints what it did
#
# edit reads: TOML_ARRAY and TOML_KEY (dotted paths: the array the kit adds strings to, and the string value it sets),
# TOML_ITEMS (the wanted strings, one per line), TOML_VALUE (the wanted value, empty for none), and what an earlier run
# recorded, one per line: TOML_HAD_ITEMS, TOML_HAD_VALUE, TOML_HAD_CREATED (what it had to make). It prints one
# `TAG<TAB>TEXT` line each: own-item, own-value, created (what is the kit's after this run), add-item, add-value,
# drop-item, drop-value (what changed), conflict (the file cannot take the entry). FILE may be absent. Exit 2 when FILE is
# not TOML it can read.
use strict;
use warnings;

my $EXIT_ABSENT = 1;
my $EXIT_UNREADABLE = 2;
my $SEP = "\x1f";
my $ARRAY_MARK = 'array';
my $VALUE_MARK = 'value';
my $TABLE_MARK = 'table:';
my $NEWLINE_MARK = 'newline:';   # and the length of the file that had no line break at its end
my $NEW_INDENT = '  ';
my $BLANKS = qr/[ \t]*/;
my $END_OF_LINE = qr/[ \t]*(?:#[^\n]*)?(?:\r?\n|\z)/;
my %ESCAPES = (b => "\b", t => "\t", n => "\n", f => "\f", r => "\r", '"' => '"', '\\' => '\\');

my $T = '';

sub unreadable {
  my $line = 1 + (substr($T, 0, pos($T) // 0) =~ tr/\n//);
  print STDERR "line $line\n";
  exit $EXIT_UNREADABLE;
}

sub unescape {
  my ($s) = @_;
  $s =~ s{\\(?:u([0-9A-Fa-f]{4})|U([0-9A-Fa-f]{8})|([btnfr"\\])|\r?\n\s*)}
         {defined $1 ? chr hex $1 : defined $2 ? chr hex $2 : defined $3 ? $ESCAPES{$3} : ''}ge;
  return $s;
}

sub skip_all { $T =~ /\G(?:[ \t\r\n]+|#[^\n]*)*/gc; return }

sub key_path {
  my @path;
  while (1) {
    $T =~ /\G$BLANKS/gc;
    if ($T =~ /\G"((?:[^"\\\n]|\\.)*)"/gc) { push @path, unescape($1) }
    elsif ($T =~ /\G'([^'\n]*)'/gc) { push @path, $1 }
    elsif ($T =~ /\G([A-Za-z0-9_-]+)/gc) { push @path, $1 }
    else { unreadable() }
    $T =~ /\G$BLANKS/gc;
    last unless $T =~ /\G\./gc;
  }
  return @path;
}

# One value at pos: {type, start, end, str, items (of an array), members (of an inline table, as [path, value])}.
sub value {
  $T =~ /\G$BLANKS/gc;
  my %v = (start => pos($T) // 0);
  if ($T =~ /\G"""(?:\r?\n)?((?:[^\\]|\\.)*?"{0,2})"""/gcs) { @v{qw(type str)} = ('string', unescape($1)) }
  elsif ($T =~ /\G'''(?:\r?\n)?(.*?'{0,2})'''/gcs) { @v{qw(type str)} = ('string', $1) }
  elsif ($T =~ /\G"((?:[^"\\\n]|\\.)*)"/gc) { @v{qw(type str)} = ('string', unescape($1)) }
  elsif ($T =~ /\G'([^'\n]*)'/gc) { @v{qw(type str)} = ('string', $1) }
  elsif ($T =~ /\G\[/gc) {
    @v{qw(type items)} = ('array', []);
    while (1) {
      skip_all();
      last if $T =~ /\G\]/gc;
      push @{$v{items}}, value();
      skip_all();
      next if $T =~ /\G,/gc;
      $T =~ /\G\]/gc or unreadable();
      last;
    }
  }
  elsif ($T =~ /\G\{/gc) {
    @v{qw(type members)} = ('table', []);
    while (1) {
      skip_all();
      last if $T =~ /\G\}/gc;
      my @path = key_path();
      $T =~ /\G=/gc or unreadable();
      push @{$v{members}}, [\@path, value()];
      skip_all();
      next if $T =~ /\G,/gc;
      $T =~ /\G\}/gc or unreadable();
      last;
    }
  }
  elsif ($T =~ /\G([0-9]{4}-[0-9]{2}-[0-9]{2} [0-9][^\s,\]\}#]*|[A-Za-z0-9_+.:-]+)/gc) { @v{qw(type str)} = ('bare', $1) }
  else { unreadable() }
  $v{end} = pos($T);
  return \%v;
}

# The statements of $T: headers as {path, aot, from, to} and keys as {path, table, value, from, to}, from and to being the
# whole lines; flat holds every value by its joined path, members of inline tables included.
sub parse {
  my %doc = (headers => [], keys => [], flat => {});
  my @table;
  pos($T) = 0;
  while (1) {
    skip_all();
    last if pos($T) >= length $T;
    my $start = pos($T);
    my $from = rindex($T, "\n", $start) + 1;
    if ($T =~ /\G\[/gc) {
      my $aot = $T =~ /\G\[/gc ? 1 : 0;
      @table = key_path();
      ($aot ? $T =~ /\G\]\]/gc : $T =~ /\G\]/gc) or unreadable();
      $T =~ /\G$END_OF_LINE/gc or unreadable();
      push @{$doc{headers}}, {path => [@table], aot => $aot, from => $from, to => pos($T)};
      next;
    }
    my @key = key_path();
    $T =~ /\G=/gc or unreadable();
    my $v = value();
    $T =~ /\G$END_OF_LINE/gc or unreadable();
    my @path = (@table, @key);
    push @{$doc{keys}}, {path => \@path, table => [@table], value => $v, from => $from, to => pos($T)};
    flatten($doc{flat}, \@path, $v);
  }
  return \%doc;
}

sub flatten {
  my ($flat, $path, $v) = @_;
  $flat->{join $SEP, @$path} = $v;
  flatten($flat, [@$path, @{$_->[0]}], $_->[1]) for @{$v->{members} || []};
}

sub same { my ($a, $b) = @_; return join($SEP, @$a) eq join($SEP, @$b) }
sub begins { my ($path, $with) = @_; return @$path >= @$with && same([@$path[0 .. $#$with]], $with) }
sub found { my ($doc, $path) = @_; my ($k) = grep { same($_->{path}, $path) } @{$doc->{keys}}; return $k }
sub header { my ($doc, $path) = @_; my ($h) = grep { !$_->{aot} && same($_->{path}, $path) } @{$doc->{headers}}; return $h }

sub quote {
  my ($s) = @_;
  $s =~ s/(["\\])/\\$1/g;
  $s =~ s/([\x00-\x1f\x7f])/sprintf '\\u%04X', ord $1/ge;
  return qq{"$s"};
}

sub cut { my ($from, $to) = @_; substr($T, $from, $to - $from) = '' }
# Takes out a key with its value; a comment the person wrote behind it stays, on a line of its own.
sub cut_key {
  my ($k) = @_;
  my $end = $k->{value}{end};
  my ($comment) = substr($T, $end, $k->{to} - $end) =~ /\A[ \t]*(#[^\n]*\n?)/;
  substr($T, $k->{from}, $k->{to} - $k->{from}) = $comment // '';
}
sub put { my ($at, $text) = @_; substr($T, $at, 0) = $text }

# Why $path cannot be added to as it is written now; undef when it can.
sub blocked {
  my ($doc, $path) = @_;
  my $name = join '.', @$path;
  my @parent = @$path[0 .. $#$path - 1];
  for my $n (1 .. @parent) {
    my $v = $doc->{flat}{join $SEP, @$path[0 .. $n - 1]};
    return "$name: " . join('.', @$path[0 .. $n - 1]) . ' is written as one value; write it as a table' if $v;
  }
  return "$name: it is written as an array of tables" if grep { $_->{aot} && (same($_->{path}, $path) || same($_->{path}, \@parent)) } @{$doc->{headers}};
  return if found($doc, $path) || header($doc, \@parent);
  my @dotted = grep { @{$_->{table}} < @parent && begins($_->{path}, \@parent) } @{$doc->{keys}};
  return "$name: " . join('.', @parent) . ' is written with dotted keys; write it as a table' if @dotted;
  return;
}

# Puts `$line` under the table of $path, making the table at the end of the file when there is none. Returns what it made.
sub add_line {
  my ($path, $line) = @_;
  my @parent = @$path[0 .. $#$path - 1];
  my $head = header(parse(), \@parent);
  if ($head) {
    my $at = $head->{to};
    put($at, (substr($T, $at - 1, 1) eq "\n" ? '' : "\n") . $line);
    return ();
  }
  my $gap = $T eq '' ? '' : $T =~ /\n\z/ ? "\n" : "\n\n";
  $T .= $gap . '[' . join('.', @parent) . "]\n" . $line;
  return ($TABLE_MARK . join('.', @parent));
}

# A table the kit made goes again once it holds nothing, with the blank line before it; not when the person wrote a
# comment on its line.
sub drop_table {
  my ($path, $created) = @_;
  my @parent = @$path[0 .. $#$path - 1];
  return unless delete $created->{$TABLE_MARK . join('.', @parent)};
  my $doc = parse();
  my $head = header($doc, \@parent) or return;
  if (grep { same($_->{table}, \@parent) } @{$doc->{keys}}) { $created->{$TABLE_MARK . join('.', @parent)} = 1; return }
  return if substr($T, $head->{from}, $head->{to} - $head->{from}) =~ /#/;
  my $from = $head->{from};
  $from -= 1 if substr($T, 0, $from) =~ /(?:\A|\n)\n\z/;
  cut($from, $head->{to});
}

sub remove_item {
  my ($path, $text) = @_;
  my $k = found(parse(), $path) or return 0;
  my ($item) = grep { defined $_->{str} && $_->{str} eq $text } @{$k->{value}{items} || []};
  return 0 unless $item;
  my ($from, $to) = @$item{qw(start end)};
  pos($T) = $to;
  my $comma = $T =~ /\G$BLANKS,/gc;
  $to = pos($T) if $comma;
  my $line = rindex($T, "\n", $from) + 1;
  pos($T) = $to;
  if (substr($T, $line, $from - $line) =~ /\A$BLANKS\z/ && $T =~ /\G$BLANKS\r?\n/gc) { cut($line, pos($T)) }
  elsif ($comma) { pos($T) = $to; $T =~ /\G$BLANKS/gc; cut($from, pos($T)) }
  else {
    $from -= length $1 if substr($T, 0, $from) =~ /(,$BLANKS)\z/;
    cut($from, $to);
  }
  return 1;
}

sub add_items {
  my ($path, $texts, $created) = @_;
  my $k = found(parse(), $path);
  unless ($k) {
    my @made = add_line($path, "$path->[-1] = [\n" . join('', map { $NEW_INDENT . quote($_) . ",\n" } @$texts) . "]\n");
    $created->{$_} = 1 for $ARRAY_MARK, @made;
    return;
  }
  my $array = $k->{value};
  my @items = @{$array->{items}};
  pos($T) = $array->{start} + 1;
  if ($T =~ /\G$BLANKS(?:#[^\n]*)?\r?\n/gc) {
    my $at = pos($T);
    my $indent = $NEW_INDENT;
    if (@items) {
      my $line = rindex($T, "\n", $items[0]{start}) + 1;
      my $before = substr($T, $line, $items[0]{start} - $line);
      $indent = $before if $before =~ /\A$BLANKS\z/;
    }
    put($at, join('', map { $indent . quote($_) . ",\n" } @$texts));
  }
  elsif (@items) { put($items[0]{start}, join('', map { quote($_) . ', ' } @$texts)) }
  else { put($array->{start} + 1, join(', ', map { quote($_) } @$texts)) }
}

sub lines_of { my ($name) = @_; return grep { length } split /\n/, $ENV{$name} // '' }
sub report { my ($tag, $text) = @_; print "$tag\t$text\n" }

sub edit_array {
  my ($path, $created) = @_;
  my @want = lines_of('TOML_ITEMS');
  my %had = map { $_ => 1 } lines_of('TOML_HAD_ITEMS');
  my %want = map { $_ => 1 } @want;
  my $doc = parse();
  my $k = found($doc, $path);
  if ($k && $k->{value}{type} ne 'array') { report('conflict', join('.', @$path) . ': it is not a list') if @want; return }
  my %there = map { $_->{str} => 1 } grep { defined $_->{str} } @{$k ? $k->{value}{items} : []};
  for my $text (grep { !$want{$_} } sort keys %had) {
    report('drop-item', $text) if remove_item($path, $text);
  }
  my @missing = grep { !$there{$_} } @want;
  if (@missing) {
    my $why = blocked(parse(), $path);
    if ($why) { report('conflict', $why); return }
    add_items($path, \@missing, $created);
    report('add-item', $_) for @missing;
  }
  report('own-item', $_) for grep { !$there{$_} || $had{$_} } @want;
  return if @want;
  $k = found(parse(), $path);
  if ($created->{$ARRAY_MARK} && $k && !@{$k->{value}{items}}
      && substr($T, $k->{value}{start} + 1, $k->{value}{end} - $k->{value}{start} - 2) =~ /\A\s*\z/) {
    delete $created->{$ARRAY_MARK};
    cut_key($k);
  }
  drop_table($path, $created);
}

sub edit_value {
  my ($path, $created) = @_;
  my $want = $ENV{TOML_VALUE} // '';
  my %had = map { $_ => 1 } lines_of('TOML_HAD_VALUE');
  my $name = join '.', @$path;
  my $k = found(parse(), $path);
  my $now = $k ? $k->{value}{str} : undef;
  my $ours = defined $now && $had{$now};
  if ($want eq '') {
    if ($ours) {
      cut_key($k);
      delete $created->{$VALUE_MARK};
      report('drop-value', $name);
      drop_table($path, $created);
    }
    return;
  }
  if (!$k) {
    my $why = blocked(parse(), $path);
    if ($why) { report('conflict', $why); return }
    my @made = add_line($path, "$path->[-1] = " . quote($want) . "\n");
    $created->{$_} = 1 for $VALUE_MARK, @made;
  }
  elsif (defined $now && $now eq $want) { report('own-value', $want) if $had{$want}; return }
  elsif ($ours) { substr($T, $k->{value}{start}, $k->{value}{end} - $k->{value}{start}) = quote($want) }
  else { report('conflict', "$name is already set to something else; remove that line"); return }
  report('add-value', $name);
  report('own-value', $want);
}

my ($mode, $file, @rest) = @ARGV;
die "usage: toml-entries.pl get|list|edit FILE ...\n" unless defined $file && $mode =~ /\A(?:get|list|edit)\z/;
if (-e $file) {
  open my $in, '<:raw', $file or do { print STDERR "cannot read\n"; exit $EXIT_UNREADABLE };
  local $/;
  $T = <$in> // '';
}
if ($mode eq 'edit') {
  my @array = split /\./, $ENV{TOML_ARRAY};
  my @value = split /\./, $ENV{TOML_KEY};
  my %created = map { $_ => 1 } lines_of('TOML_HAD_CREATED');
  my $open_end = $T ne '' && $T !~ /\n\z/ ? length $T : 0;
  parse();
  edit_array(\@array, \%created);
  edit_value(\@value, \%created);
  # The line break the kit had to put at the end goes again with the last of its entries.
  if (lines_of('TOML_ITEMS') || length($ENV{TOML_VALUE} // '')) { $created{"$NEWLINE_MARK$open_end"} = 1 if $open_end && $T =~ /\n\z/ }
  else {
    for my $mark (grep { index($_, $NEWLINE_MARK) == 0 } keys %created) {
      delete $created{$mark};
      chop $T if $T =~ /\n\z/ && length($T) == 1 + substr $mark, length $NEWLINE_MARK;
    }
  }
  report('created', $_) for sort keys %created;
  open my $out, '>:raw', $rest[0] or die "cannot write $rest[0]\n";
  print {$out} $T;
  close $out or die "cannot write $rest[0]\n";
  exit 0;
}
my $v = parse()->{flat}{join $SEP, @rest};
exit $EXIT_ABSENT unless $v;
if ($mode eq 'list') {
  exit $EXIT_ABSENT unless $v->{type} eq 'array';
  print "$_->{str}\n" for grep { defined $_->{str} } @{$v->{items}};
}
else {
  exit $EXIT_ABSENT unless defined $v->{str};
  print "$v->{str}\n";
}
