#!/usr/bin/env perl
# Removes secrets and personal identifiers from text before it goes into a bug report.
# Usage: redact.pl <text >clean        stderr: "redactions: N"
# REDACT_KEEP (optional): email addresses that stay, separated by spaces.
# It works on bytes and every pattern is ASCII, so UTF-8 passes through unharmed. Running it twice changes nothing.
# Patterns start at a fixed word or behind a lookbehind: a transcript can hold one line of megabytes, and a pattern that
# retries from every character of a long run would take minutes.
use strict;
use warnings;
use Sys::Hostname ();

use constant {
    KEPT_ADDRESS => 'reports@ai-crew.dev',
    MIN_NAME     => 3,
    HOME_MARK    => '~',
    SECRET       => '[secret]',
    EMAIL        => '[email]',
    USER_MARK    => '[user]',
    HOST_MARK    => '[host]',
    IP           => '[ip]',
    IPV6_COLONS  => 7,
};
# Account names that say nothing about a person but are ordinary words in a report. A home folder of theirs still goes.
my %GENERIC_NAMES = map { $_ => 1 } qw(admin administrator node root runner runneradmin ubuntu user vscode);
my %KEPT_IPS = map { $_ => 1 } ('127.0.0.1', '0.0.0.0', '::1');

binmode STDIN;
binmode STDOUT;
local $/;
my $text = <STDIN>;
$text = '' unless defined $text;
my $count = 0;

# Private key blocks. Without an END line only the encoded lines after BEGIN go.
$text =~ s{-----BEGIN [A-Z0-9 ]{0,40}PRIVATE[ ]KEY(?:[ ]BLOCK)?-----
           (?:.*?-----END [A-Z0-9 ]{0,40}PRIVATE[ ]KEY(?:[ ]BLOCK)?-----|(?:[A-Za-z0-9+/=\s]|\\[rn])*)}
          {$count++; SECRET}gsex;

$count += $text =~ s{https?://(?:[a-z]+\.)?discord(?:app)?\.com/api/(?:v\d+/)?webhooks/[^\s"'<>\\]+}{${\SECRET}}gi;

# Authorization headers and bearer values. The scheme word stays; "?+" keeps a second run from taking it as the value.
$count += $text =~ s{(Authorization(?:\\*["'])?[ \t]*[:=][ \t]*(?:\\*["'])?(?:(?:Bearer|Basic|Token|Digest|ApiKey)[ \t]+)?+)(?!\[secret\])[^\s"'\\,;]+}{$1${\SECRET}}gi;
$count += $text =~ s{(?<![A-Za-z])(Bearer[ \t]+)[A-Za-z0-9._~+/=-]{6,}}{$1${\SECRET}}gi;

# Common token shapes.
$count += $text =~ s{(?<![A-Za-z0-9])(?:
      sk-[A-Za-z0-9_-]{8,}
    | gh[pousr]_[A-Za-z0-9]{8,}
    | github_pat_[A-Za-z0-9_]{8,}
    | glpat-[A-Za-z0-9_-]{8,}
    | xox[a-z]-[A-Za-z0-9-]{8,}
    | (?:AKIA|ASIA)[0-9A-Z]{12,}
    | AIza[0-9A-Za-z_-]{20,}
    | npm_[A-Za-z0-9]{8,}
    | eyJ[A-Za-z0-9_-]{4,}\.[A-Za-z0-9_-]{4,}\.[A-Za-z0-9_-]*
  )}{${\SECRET}}gx;

# KEY=, TOKEN=, SECRET=, PASSWORD= assignments and JSON keys with these names, quoted or not. The word may end a longer
# name (API_KEY, apiKey) but not sit inside another word (monkey).
my $WORD = qr{(?:(?<![A-Za-z])(?i:key|token|secret|password|passwd)|(?<=[a-z])(?:Key|Token|Secret|Password))(?:_[A-Z0-9_]{1,32}|[0-9]{1,4})?};
$text =~ s{($WORD(?:\\*["'])?[ \t]*(?:=>|:=|=(?!=)|:(?![:=]))[ \t]*)
           (?: (\\*["']) (?!\[secret\]) (?:(?!\2)[^\n])+ (?=\2)
             | (?!\\*["']) (?![\[\{]) [^\s"'\\,;&]+ )}
          {$count++; $1 . (defined $2 ? $2 : '') . SECRET}gex;
# The same words as command line options.
$count += $text =~ s{(?<![A-Za-z0-9-])(--(?:password|token|secret|api-key|client-secret)[ \t]+)(?![\[-])[^\s"']+}{$1${\SECRET}}gi;

# URL userinfo and token query values.
$count += $text =~ s{(?<=://)(?!\[secret\]@)[^\s/?#"'<>\\]+@}{${\SECRET}@}g;
$count += $text =~ s{([?&#][A-Za-z0-9_.-]{0,32}?(?:token|key|secret|password|sig|signature|auth|code)=)(?!\[secret\])[^&#\s"'<>\\]+}{$1${\SECRET}}gi;

my %keep = map { lc($_) => 1 } KEPT_ADDRESS, split(' ', $ENV{REDACT_KEEP} // '');
$text =~ s{(?<![A-Za-z0-9._%+-])([A-Za-z0-9._%+-]++\@(?:[A-Za-z0-9-]++\.)+[A-Za-z]{2,})}
          {$keep{lc $1} ? $1 : do { $count++; EMAIL }}ge;

# Home folders: Linux, macOS, Windows (also JSON-escaped), Git Bash and WSL. A Windows name may hold one space.
my $PART = qr{[^\\/\s"'<>:|*?\[\],;()]+};
my $SEP = qr{(?:\\{1,4}|/)};
$count += $text =~ s{(?<![A-Za-z0-9_])[A-Za-z]:${SEP}Users${SEP}(?:$PART(?:[ ]$PART)?(?=[\\/])|$PART)}{${\HOME_MARK}}gi;
$count += $text =~ s{(?<![A-Za-z0-9_])(?:(?:/mnt)?/[a-z])?/Users/$PART}{${\HOME_MARK}}g;
$count += $text =~ s{(?<![A-Za-z0-9_])/home/$PART}{${\HOME_MARK}}g;
# A home folder anywhere else, such as /root or /var/users/x.
my $home = $ENV{HOME} // '';
$count += $text =~ s{(?<![A-Za-z0-9_])\Q$home\E(?![A-Za-z0-9_.-])}{${\HOME_MARK}}g if $home =~ m{^/.{3,}};

$text =~ s{(?<![0-9.])((?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d))(?![0-9]|\.[0-9])}
          {$KEPT_IPS{$1} ? $1 : do { $count++; IP }}ge;
# IPv6 is eight groups, or fewer with "::". A time or a MAC address has neither.
$text =~ s{(?<![A-Za-z0-9_:.])([0-9A-Fa-f]{0,4}(?::[0-9A-Fa-f]{0,4}){2,7})(?:%[A-Za-z0-9]+)?(?![A-Za-z0-9_])}
          {ipv6($1, $&)}ge;

sub ipv6 {
    my ($address, $whole) = @_;
    my $colons = ($address =~ tr/://);
    return $whole if $KEPT_IPS{$address} || $address !~ /[0-9A-Fa-f]/ || ($address !~ /::/ && $colons != IPV6_COLONS);
    $count++;
    return IP;
}

sub words {
    my ($mark, @names) = @_;
    my %seen;
    my @found = grep { defined $_ && length($_) >= MIN_NAME && lc($_) ne 'localhost' && !$seen{lc $_}++ } @names;
    return unless @found;
    my $names = join '|', map { quotemeta } sort { length($b) <=> length($a) } @found;
    # A marker already in the text is left alone, so a user called "user" does not nest it.
    $text =~ s{(\[(?:secret|email|user|host|ip)\])|(?<![A-Za-z0-9_])(?:$names)(?![A-Za-z0-9_])}
              {defined $1 ? $1 : do { $count++; $mark }}gie;
}

my $login = eval { (getpwuid($<))[0] };
words(USER_MARK, grep { defined && !$GENERIC_NAMES{lc $_} } @ENV{qw(USER LOGNAME USERNAME)}, $login);
my $host = eval { Sys::Hostname::hostname() };
my @hosts = grep { defined } $host, @ENV{qw(HOSTNAME COMPUTERNAME)};
words(HOST_MARK, @hosts, map { (split /\./)[0] } @hosts);

print $text;
print STDERR "redactions: $count\n";
