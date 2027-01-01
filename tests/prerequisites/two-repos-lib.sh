# shellcheck shell=bash
# shellcheck disable=SC2034  # the suites that source this file read these
readonly TWO_REPOS_TAKEN=2
# Fixture of a feature over several repositories: main checkouts side by side, each with a bare origin on this machine.
# Source it after lib.sh. An origin URL reads as a made-up ssh identity, so `git remote get-url` gives that identity, and a
# stand-in for ssh serves the fetch from the bare repository. (A url.<base>.insteadOf that points at a local folder would
# make get-url print the folder, and the identity would be gone.) All names and ids are made up.
if [ -z "${TWO_LOADED:-}" ]; then
  readonly TWO_LOADED=1
  readonly TWO_HOST=host.invalid
  readonly TWO_OWNER=acme
  readonly TWO_APP_DEV=develop
  readonly TWO_APP_PROD=main
  readonly TWO_API_DEV=integration
  readonly TWO_API_PROD=stable
fi

identity() { printf '%s/%s/%s' "$TWO_HOST" "$TWO_OWNER" "$1"; }         # identity REPO
origin_url() { printf 'ssh://git@%s/%s/%s.git' "$TWO_HOST" "$TWO_OWNER" "$1"; }
bare_of() { printf '%s/%s/%s.git' "$SERVERS" "$TWO_OWNER" "$1"; }

# two_env ROOT: git sees no real config, the kit reads ROOT/settings.json (absent until a case writes it), ssh is the stand-in.
two_env() {
  export HOME="$1/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null SERVERS="$1/servers"
  export GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_NAME=fixture GIT_COMMITTER_EMAIL=test@example.invalid
  export AGENT_KIT_SETTINGS="$1/settings.json" GIT_SSH_COMMAND="$1/fake-ssh" GIT_SSH_VARIANT=simple
  unset AGENT_KIT_PROJECT
  mkdir -p "$HOME" "$SERVERS/$TWO_OWNER"
  cat >"$1/fake-ssh" <<'SSH_EOF'
#!/usr/bin/env bash
# Arguments: the host, then the command git wants run there, as `git-upload-pack '/owner/repo.git'`.
cmd="${!#}"
program="${cmd%% *}"; path="${cmd#* }"; path="${path#\'}"; path="${path%\'}"
exec "$program" "$SERVERS/${path#/}"
SSH_EOF
  chmod +x "$1/fake-ssh"
}

# adapter DIR DEV PROD REPOSITORIES-JSON
adapter() {
  printf '{"environments": {"dev": {"branch": "%s"}, "prod": {"branch": "%s"}}, "repositories": %s}\n' "$2" "$3" "$4" >"$1/agent-kit.json"
}

# two_repo DIR NAME DEV PROD REPOSITORIES-JSON: a main checkout at DIR whose origin is the identity of NAME, fetched.
two_repo() {
  local dir="$1" bare; bare="$(bare_of "$2")"
  git init -q -b "$3" "$dir"
  adapter "$dir" "$3" "$4" "$5"
  echo private/ >"$dir/.gitignore"
  git -C "$dir" add -A; git -C "$dir" commit -qm 'chore: start'
  git -C "$dir" branch -q "$4"
  git init -q --bare -b "$3" "$bare"
  git -C "$dir" push -q "$bare" "$3" "$4"
  git -C "$dir" remote add origin "$(origin_url "$2")"
  git -C "$dir" fetch -q origin
}

# land_on DIR ID: a commit with `Refs: #ID` on the branch DIR has checked out.
land_on() { git -C "$1" commit -q --allow-empty -m "feat: item $2" -m "Refs: #$2"; }
# server_clone NAME: a throwaway clone of NAME's origin, its path on stdout.
server_clone() {
  local at; at="$(mktemp -d "$SERVERS/clone.XXXXXX")"
  git clone -q "$(bare_of "$1")" "$at/c"; echo "$at/c"
}
# land_remote NAME BRANCH ID: ID lands on BRANCH of NAME's origin; no checkout fetches.
land_remote() {
  local c; c="$(server_clone "$1")"
  git -C "$c" checkout -q -B "$2" "origin/$2" 2>/dev/null || git -C "$c" checkout -q -b "$2"
  land_on "$c" "$3"
  git -C "$c" push -q origin "$2"
}
# release_remote NAME DEV PROD ID: ID lands on DEV, a release merge takes it to PROD, and DEV starts again without it.
release_remote() {
  local c base; c="$(server_clone "$1")"
  git -C "$c" checkout -q -B "$2" "origin/$2"
  base="$(git -C "$c" rev-parse HEAD)"
  land_on "$c" "$4"
  git -C "$c" checkout -q -B "$3" "origin/$3"
  git -C "$c" merge -q --no-ff -m 'chore: release' "$2"
  git -C "$c" push -q origin "$3"
  git -C "$c" push -q --force origin "$base:refs/heads/$2"
}

# handoff DIR ID: the item's handoff folder in DIR, made.
handoff() { mkdir -p "$1/private/features/$2-x" && echo "$1/private/features/$2-x"; }
# item_in DIR ID [LINE...]: its item.md holds these lines.
item_in() {
  local dir="$1" id="$2" d; shift ${TWO_REPOS_TAKEN}
  d="$(handoff "$dir" "$id")"
  { printf 'Title: item %s\n' "$id"; [ $# -eq 0 ] || printf '%s\n' "$@"; } >"$d/item.md"
}
# prerequisite_plan DIR ID LINE...: an approved planning handoff whose section holds these lines.
prerequisite_plan() {
  local d; d="$(handoff "$1" "$2")"; shift ${TWO_REPOS_TAKEN}
  { printf 'Spec: approved\n\n## Prerequisites in other repositories\n\n'; printf '%s\n' "$@"; } >"$d/planning-handoff.md"
}
