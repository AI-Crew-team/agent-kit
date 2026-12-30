# shellcheck shell=bash
# shellcheck disable=SC2034  # read by the scripts that source this file
# What the kit knows of the Lanify connector's connection, for lanify, lanify-setup and lanify-sessions. Source it; it runs nothing.
readonly LANIFY_CONNECTOR=connector   # the word after connection= in the machine file
readonly LANIFY_CONNECTOR_ITEM=lanify-connect@connect   # its token on a Mac: service and account in the Keychain
readonly LANIFY_CONNECTOR_FOLDER="$HOME/.config/lanify-connect"
readonly LANIFY_CONNECTOR_CONFIG="$LANIFY_CONNECTOR_FOLDER/config.json"
readonly LANIFY_CONNECTOR_SETUP="$LANIFY_CONNECTOR_FOLDER/setup.json"   # a record for each tool it serves; says nothing about the token
readonly LANIFY_CONNECTOR_RECORD='"written"'   # in setup.json: a file the connector put its hooks into
readonly LANIFY_CONNECTOR_TOKEN="$LANIFY_CONNECTOR_FOLDER/token"         # its token on Linux: one line, this user's file, mode 600
readonly LANIFY_DEFAULT_SERVER=https://api.lanify.app
readonly LANIFY_NO_TOKEN="No Lanify token. Run the connect command from Lanify (Agents, your agent), or the kit's own step: kit-bin/host/lanify-setup"

# The connector's server: `server` of its config.json, else the default the connector has. Fails on a file it cannot read.
lanify_connector_server() {
  if [ ! -e "$LANIFY_CONNECTOR_CONFIG" ]; then echo "$LANIFY_DEFAULT_SERVER"; return; fi
  jq -ers --arg d "$LANIFY_DEFAULT_SERVER" 'select(length == 1) | .[0] | if type != "object" then error("no object") else (.server // "") end
    | if type != "string" then error("no text") elif . == "" then $d else . end' "$LANIFY_CONNECTOR_CONFIG" 2>/dev/null
}

# Does the connector serve a tool? Its record can be there and hold none.
lanify_connector_serves() { grep -q "$LANIFY_CONNECTOR_RECORD" "$LANIFY_CONNECTOR_SETUP" 2>/dev/null; }

# lanify_limited SECONDS COMMAND...: runs it in its own process group and ends the whole group at the limit; macOS has no timeout(1).
# Returns 0 or 1. lanify_limited_status returns the command's own exit code instead; the limit is then 1 too.
# shellcheck disable=SC2016  # Perl code, not shell
readonly LANIFY_LIMITED_PERL='
  my $keep = shift; my $limit = shift; my $pid = fork; exit 1 unless defined $pid;
  if (!$pid) { setpgrp(0, 0); exec { $ARGV[0] } @ARGV; exit 1 }
  $SIG{ALRM} = sub { kill "KILL", -$pid, $pid; waitpid $pid, 0; exit 1 };
  $SIG{INT} = $SIG{TERM} = $SIG{HUP} = sub { kill "TERM", -$pid, $pid; waitpid $pid, 0; exit 1 };
  alarm $limit; waitpid $pid, 0; exit($keep && !($? & 127) ? $? >> 8 : $? ? 1 : 0)'
readonly LANIFY_STATUS_FLAT=0 LANIFY_STATUS_KEPT=1
lanify_limited() { perl -e "$LANIFY_LIMITED_PERL" "$LANIFY_STATUS_FLAT" "$@"; }
lanify_limited_status() { perl -e "$LANIFY_LIMITED_PERL" "$LANIFY_STATUS_KEPT" "$@"; }

# A Mac keeps the connector's token in the Keychain; elsewhere it is a file.
lanify_has_keychain() { command -v security >/dev/null 2>&1; }

# The connector's token from its file, for a computer with no Keychain. Fails, printing nothing, when there is none, or when it is not a
# plain file of this user that nobody else can read.
lanify_connector_token() {
  local token
  [ -f "$LANIFY_CONNECTOR_TOKEN" ] && [ -O "$LANIFY_CONNECTOR_TOKEN" ] || return 1
  case "$(/bin/ls -ld "$LANIFY_CONNECTOR_TOKEN" 2>/dev/null)" in -r[w-]-------*) ;; *) return 1 ;; esac
  IFS= read -r token <"$LANIFY_CONNECTOR_TOKEN" || [ -n "$token" ] || return 1
  [ -n "$token" ] && printf '%s' "$token"
}
