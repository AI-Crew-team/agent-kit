#!/usr/bin/env bash
# pick.sh: the database rule and the API style rule of /scaffold. It prints the result on line 1 and one reason line
# ("reason: ...") on line 2, so the skill can record both in the answers file. The rule's text is references/data-rules.md.
# Usage: pick.sh db PART... | api CLIENTS | tracker CODE_HOST | --help
set -eu
readonly EXIT_OK=0
readonly EXIT_USAGE=2
readonly UI_CLIENTS_REST_MAX=1
readonly DOC_SIGNALS="variable-fields high-volume-events nested-document"
readonly KEEP_SIGNALS="money bookings stock atomic-multi-record cross-kind-reports"
readonly SIGNAL_SEPARATOR=","
readonly PART_SEPARATOR=":"
readonly HOST_GIT="git"
readonly HOST_GITHUB="github"
readonly HOST_GITLAB="gitlab"
readonly LANIFY_CONFIG_DEFAULT="${HOME:-}/.config/agent-kit/lanify"
readonly SECRETS_DEFAULT="${HOME:-}/.config/agent-kit/secrets.txt"
readonly KEY_URL="url="
readonly KEY_ITEM="token_item="
readonly KEY_CONNECTION="connection="
readonly CONNECTOR="connector"
readonly CONNECTOR_SETUP="${HOME:-}/.config/lanify-connect/setup.json"
readonly CONNECTOR_RECORD='"written"'
readonly CONNECTOR_TOKEN="${HOME:-}/.config/lanify-connect/token"   # on Linux

usage() {
  cat <<USAGE
usage: pick.sh db PART... | api CLIENTS | tracker CODE_HOST
  db PART...   each PART is NAME:SIGNALS, SIGNALS a comma list (empty when no signal holds) of
               document signals: $DOC_SIGNALS
               keep-Postgres signals: $KEEP_SIGNALS
               prints postgres, mongodb or both, then a reason line
  api CLIENTS  the number of UI clients (0 or more); prints rest (up to $UI_CLIENTS_REST_MAX) or graphql, then a reason line
  tracker CODE_HOST  CODE_HOST is git, github or gitlab; prints lanify, github or file, then a reason line. Lanify only when
               the profile's Lanify file ($LANIFY_CONFIG_DEFAULT, or AGENT_KIT_LANIFY_CONFIG) has a url= and a token_item= value and that
               item is the first word of a line of $SECRETS_DEFAULT (or AGENT_KIT_SECRETS), or has connection=connector while the
               Lanify connector is set up. Names only: the Keychain is never asked.
Exit $EXIT_USAGE and a message on stderr for an input it cannot read; nothing on stdout then.
USAGE
}
refuse() { printf 'pick.sh: %s\n' "$1" >&2; exit "$EXIT_USAGE"; }
has_word() { case " $1 " in *" $2 "*) return 0 ;; *) return 1 ;; esac; }   # has_word LIST WORD

pick_db() {
  [ "$#" -gt 0 ] || refuse "db needs at least one PART as NAME:SIGNALS"
  local part name signals s doc_names="" rel_names="" all_names=""
  for part in "$@"; do
    case "$part" in *"$PART_SEPARATOR"*) ;; *) refuse "the part '$part' must be NAME${PART_SEPARATOR}SIGNALS" ;; esac
    name="${part%%"$PART_SEPARATOR"*}"; signals="${part#*"$PART_SEPARATOR"}"
    [ -n "$name" ] || refuse "the part '$part' has no name"
    local is_doc=0 is_keep=0
    local IFS="$SIGNAL_SEPARATOR"
    for s in $signals; do
      if has_word "$DOC_SIGNALS" "$s"; then is_doc=1
      elif has_word "$KEEP_SIGNALS" "$s"; then is_keep=1
      else refuse "unknown signal '$s' in '$part'. Document signals: $DOC_SIGNALS. Keep-Postgres signals: $KEEP_SIGNALS"
      fi
    done
    unset IFS
    all_names="$all_names${all_names:+, }$name"
    if [ "$is_doc" = 1 ] && [ "$is_keep" = 0 ]; then doc_names="$doc_names${doc_names:+, }$name"
    else rel_names="$rel_names${rel_names:+, }$name"; fi
  done
  if [ -z "$doc_names" ]; then
    printf 'postgres\nreason: no document signal without a keep-Postgres signal in %s, so Postgres.\n' "$all_names"
  elif [ -z "$rel_names" ]; then
    printf 'mongodb\nreason: every part (%s) matches a document signal, so MongoDB.\n' "$doc_names"
  else
    printf 'both\nreason: %s match a document signal and %s need a relational store, so Postgres and MongoDB.\n' "$doc_names" "$rel_names"
  fi
}

pick_api() {
  [ "$#" -eq 1 ] || refuse "api needs one number: the UI clients"
  [[ "$1" =~ ^[0-9]+$ ]] || refuse "api needs a whole number of UI clients, 0 or more; got '$1'"
  n="${1#"${1%%[!0]*}"}"
  if [ "${n:-0}" -le "$UI_CLIENTS_REST_MAX" ]; then
    printf 'rest\nreason: %s UI client(s), so REST with an OpenAPI file.\n' "$1"
  else
    printf 'graphql\nreason: %s UI clients, so GraphQL through gqlgen.\n' "$1"
  fi
}

# cfg_value FILE KEY=: the first non-empty value of a `KEY=value` line (a commented line does not count)
cfg_value() {
  local line val
  [ -f "$1" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in "$2"*) val="${line#"$2"}"; val="${val%$'\r'}"; if [ -n "$val" ]; then printf '%s\n' "$val"; return 0; fi ;; esac
  done <"$1"
}

item_listed() {   # item_listed FILE ITEM: ITEM is the first word of an uncommented line
  local line first
  [ -f "$1" ] || return 1
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in '' | '#'*) continue ;; esac
    # shellcheck disable=SC2086  # splitting the line into words is the point
    set -- "$1" "$2" $line
    first="${3:-}"
    [ "$first" = "$2" ] && return 0
  done <"$1"
  return 1
}

pick_tracker() {
  [ "$#" -eq 1 ] || refuse "tracker needs one CODE_HOST: $HOST_GIT, $HOST_GITHUB or $HOST_GITLAB"
  local host="$1" cfg sec url item
  case "$host" in "$HOST_GIT" | "$HOST_GITHUB" | "$HOST_GITLAB") ;; *) refuse "unknown code host '$host': $HOST_GIT, $HOST_GITHUB or $HOST_GITLAB" ;; esac
  cfg="${AGENT_KIT_LANIFY_CONFIG:-$LANIFY_CONFIG_DEFAULT}"
  sec="${AGENT_KIT_SECRETS:-$SECRETS_DEFAULT}"
  url="$(cfg_value "$cfg" "$KEY_URL")"; item="$(cfg_value "$cfg" "$KEY_ITEM")"
  if [ "$(cfg_value "$cfg" "$KEY_CONNECTION")" = "$CONNECTOR" ]; then
    url=""; if grep -q "$CONNECTOR_RECORD" "$CONNECTOR_SETUP" 2>/dev/null || [ -f "$CONNECTOR_TOKEN" ]; then url="$CONNECTOR"; fi
  fi
  if [ "$url" = "$CONNECTOR" ]; then
    printf 'lanify\nreason: this computer is connected to Lanify through the Lanify connector.\n'
  elif [ -n "$url" ] && [ -n "$item" ] && item_listed "$sec" "$item"; then
    printf 'lanify\nreason: this profile has a Lanify address and a token item that is listed in its secrets file.\n'
  elif [ "$host" = "$HOST_GITHUB" ]; then
    printf 'github\nreason: no Lanify token is configured in this profile, so the code host'"'"'s own issues.\n'
  else
    printf 'file\nreason: no Lanify token is configured in this profile, and %s has no issues adapter, so the file tracker.\n' "$host"
  fi
}

case "${1:-}" in
  --help|-h) usage; exit "$EXIT_OK" ;;
  db) shift; pick_db "$@" ;;
  api) shift; pick_api "$@" ;;
  tracker) shift; pick_tracker "$@" ;;
  *) usage >&2; exit "$EXIT_USAGE" ;;
esac
