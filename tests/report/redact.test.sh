#!/usr/bin/env bash
# redact.pl: each kind of secret or identifier is gone, plain text stays byte for byte, and a second pass changes nothing.
# The made-up secrets are built from pieces, so no scanner takes this file for a leak.
# Covers kit/bin/report/redact.pl.
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/helpers.sh"   # tests/report/helpers.sh
[ -f "$redact" ] || { bad "${redact#"$src"/} is missing"; exit 1; }
rep() { local i s=""; for ((i = 0; i < $2; i++)); do s+="$1"; done; printf '%s' "$s"; }
scrub() { perl "$redact" 2>"$tmp/count"; }

readonly GITLAB_LEN=20
readonly SLACK_LEN=24
readonly GOOGLE_LEN=35
readonly GITHUB_LEN=36
readonly SK_LEN=40
readonly SIGNATURE_LEN=43
readonly PAT_LEN=50
readonly WEBHOOK_LEN=60
readonly MIN_NAME=3
readonly ROW=3
readonly JSON_PASSWORD_TAIL='value sixes'
readonly V6_PART='8a2e:370'
readonly LINK_LOCAL_PART='fe23:4567'
me=zoeexample; export USER="$me"; host="$(uname -n)"
# table: LABEL, the input, the part that must not survive
table=(
  "private key" $'-----BEGIN OPENSSH ''PRIVATE KEY-----\nb3BlbnNzaC1rZXktdjEAAAAA\nMORESECRETLINE\n-----END OPENSSH ''PRIVATE KEY-----' "MORESECRETLINE"
  "rsa key" $'-----BEGIN RSA ''PRIVATE KEY-----\nMIIEowIBAAKCAQEA\n-----END RSA ''PRIVATE KEY-----' "MIIEowIBAAKCAQEA"
  "Authorization header" "Authorization: Basic dXNlcjpwYXNzd29yZA==" "dXNlcjpwYXNzd29yZA"
  "Bearer value" "sent Bearer abcdef1234567890abcdef to it" "abcdef1234567890abcdef"
  "sk key" "key sk-""$(rep q "$SK_LEN") end" "$(rep q "$SK_LEN")"
  "sk-ant key" "key sk-""ant-api03-$(rep r "$SK_LEN") end" "$(rep r "$SK_LEN")"
  "ghp" "x ghp_""$(rep a "$GITHUB_LEN") y" "$(rep a "$GITHUB_LEN")"
  "gho" "x gho_""$(rep c "$GITHUB_LEN") y" "$(rep c "$GITHUB_LEN")"
  "ghu" "x ghu_""$(rep d "$GITHUB_LEN") y" "$(rep d "$GITHUB_LEN")"
  "ghs" "x ghs_""$(rep e "$GITHUB_LEN") y" "$(rep e "$GITHUB_LEN")"
  "ghr" "x ghr_""$(rep f "$GITHUB_LEN") y" "$(rep f "$GITHUB_LEN")"
  "github_pat" "x github_""pat_11ABCDEFG0$(rep g "$PAT_LEN") y" "$(rep g "$PAT_LEN")"
  "glpat" "x glpat-""$(rep h "$GITLAB_LEN") y" "$(rep h "$GITLAB_LEN")"
  "slack" "x xoxb-""123456789012-$(rep i "$SLACK_LEN") y" "$(rep i "$SLACK_LEN")"
  "aws" "x AKIA""IOSFODNN7EXAMPLE y" "IOSFODNN7EXAMPLE"
  "google" "x AIza""$(rep j "$GOOGLE_LEN") y" "$(rep j "$GOOGLE_LEN")"
  "npm" "x npm_""$(rep k "$GITHUB_LEN") y" "$(rep k "$GITHUB_LEN")"
  "jwt" "x eyJ""hbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NSJ9.$(rep l "$SIGNATURE_LEN") y" "$(rep l "$SIGNATURE_LEN")"
  "webhook" "post to https://discord.com/api/webhooks/123456789012345678/$(rep m "$WEBHOOK_LEN") now" "$(rep m "$WEBHOOK_LEN")"
  "KEY=" "API_KEY=zzvalue111" "zzvalue111"
  "TOKEN=" "export GH_TOKEN=\"zzvalue222\"" "zzvalue222"
  "SECRET=" "CLIENT_SECRET='zzvalue333'" "zzvalue333"
  "PASSWORD=" "PASSWORD=zzvalue444" "zzvalue444"
  "json key" '{"token": "zzvalue555", "n": 1}' "zzvalue555"
  "json password" '{"password":"zz value sixes"}' "$JSON_PASSWORD_TAIL"
  "json api_key" '{"api_key":"zzvalue777"}' "zzvalue777"
  "url userinfo" "git clone https://bob:zzpass888@example.com/r.git" "zzpass888"
  "token query" "GET https://example.com/a?access_token=zzvalue999&page=2" "zzvalue999"
  "email" "write to jane.doe+x@example.co.uk please" "jane.doe"
  "linux home" "in /home/alicexample/project/a.sh" "alicexample"
  "mac home" "in /Users/bobexample/project" "bobexample"
  "windows home" 'in C:\Users\carolexample\AppData' "carolexample"
  "git bash home" "in /c/Users/daveexample/x" "daveexample"
  "escaped windows home" '{"path":"C:\\Users\\erinexample\\x"}' "erinexample"
  "ipv4" "peer 203.0.113.45 closed" "203.0.113.45"
  "private ipv4" "peer 10.1.2.3:8080 closed" "10.1.2.3"
  "ipv6" "peer 2001:db8:85a3::8a2e:370:7334 closed" "$V6_PART"
  "ipv6 link local" "addr fe80::1ff:fe23:4567:890a up" "$LINK_LOCAL_PART"
)
table+=("user name" "files owned by $me today" "owned by $me today")
[ "${#host}" -lt "$MIN_NAME" ] || table+=("host name" "ran on $host today" "on $host today")

for ((i = 0; i < ${#table[@]}; i += ROW)); do
  label="${table[i]}"; input="${table[i+1]}"; secret="${table[i+ROW-1]}"
  got="$(printf '%s\n' "$input" | scrub)"; rc=$?
  [ "$rc" -eq 0 ] || { bad "$label: redact.pl exit $rc: $(cat "$tmp/count")"; continue; }
  [[ "$got" != *"$secret"* ]] || bad "$label: survived: $got"
  grep -qE '^redactions: [1-9][0-9]*$' "$tmp/count" || bad "$label: count line: $(cat "$tmp/count")"
  again="$(printf '%s\n' "$got" | scrub)"
  [ "$again" = "$got" ] || bad "$label: a second pass changed '$got' to '$again'"
done

# markers
got="$(printf 'a@example.org 203.0.113.9 /home/someone/x\n' | scrub)"
readonly HOME_MARK=$'\x7e/x'
for m in "[email]" "[ip]" "$HOME_MARK"; do contains "marker $m" "$m" "$got"; done

# an account name that is an ordinary word stays, its home folder does not
got="$(printf 'the node process of root failed in /home/node/x\n' | USER=node LOGNAME=root USERNAME=Admin scrub)"
[ "$got" = "the node process of root failed in $HOME_MARK" ] || bad "a generic account name: $got"

# text with nothing to hide stays as it is
cat >"$tmp/clean.txt" <<'C'
The hook failed with exit 1 on line 42 of kit/bin/install at 12:34:56.
Version 1.2.3 listens on 127.0.0.1 and 0.0.0.0; the token count was 500 and no password prompt appeared.
Send reports to reports@ai-crew.dev. See https://example.com/docs?page=2&sort=asc for the key ideas.
Set KEY and TOKEN in the settings. The task-runner and risk-free flags stay; std::vector is C++.
Commit 0123456789abcdef0123456789abcdef01234567 is fine. /usr/local/lib and ~/.config stay.
Unicode: žluťoučký kůň, 日本語, café.
C
perl "$redact" <"$tmp/clean.txt" >"$tmp/clean.out" 2>"$tmp/count"
cmp -s "$tmp/clean.txt" "$tmp/clean.out" || bad "clean text changed: $(diff "$tmp/clean.txt" "$tmp/clean.out" | tr '\n' '|')"
grep -qx 'redactions: 0' "$tmp/count" || bad "clean text count: $(cat "$tmp/count")"

# UTF-8 next to a secret survives; no final newline is added
got="$(printf 'čaj a@example.org čaj' | scrub | od -An -tx1 | tr -d ' \n')"
want="$(printf 'čaj [email] čaj' | od -An -tx1 | tr -d ' \n')"
[ "$got" = "$want" ] || bad "UTF-8 around a secret: $got, want $want"

exit "$((fails > 0))"
