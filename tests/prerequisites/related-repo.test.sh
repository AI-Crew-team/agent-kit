#!/usr/bin/env bash
# kit/bin/ship/related-repo NAME: the main checkout of the repository that agent-kit.json lists under `repositories` as NAME.
# Exit 0 with its path when the folder's origin (fetch and push) is that host/owner/repo; else 1 and one line; 2 usage.
# Where it lies: `repository_paths` of the machine settings, else ../NAME beside the main checkout. All names are made up.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../prerequisites/two-repos-lib.sh
source "$src/tests/prerequisites/two-repos-lib.sh"
readonly OK=0 NO=1 USAGE=2
readonly TOOL="$src/kit/bin/ship/related-repo"
tmp="$(mktemp -d)" || exit 1; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT

app=""; api=""; world=0
pair() {
  local root
  world=$((world + 1)); root="$tmp/$world"; mkdir -p "$root"
  two_env "$root"
  app="$root/app"; api="$root/api"
  two_repo "$app" app "$TWO_APP_DEV" "$TWO_APP_PROD" "{\"api\": \"$(identity api)\"}"
  two_repo "$api" api "$TWO_API_DEV" "$TWO_API_PROD" "{}"
}
run() {   # run ARGS...: in DIR (default app), sets out, err and rc
  out="$(cd "${DIR:-$app}" && "$TOOL" "$@" 2>"$tmp/err" </dev/null)"; rc=$?
  err="$(cat "$tmp/err")"
}
same() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
found() {   # found LABEL PATH
  run api; check "$1" "$OK" "$rc"; same "$1: stdout" "$2" "$out"; same "$1: stderr" "" "$err"
}
refused() {   # refused LABEL [NAME]: exit 1 and one line, which is not the path
  run "${2:-api}"; check "$1" "$NO" "$rc"
  same "$1: one line" 1 "$(printf '%s\n%s\n' "$out" "$err" | grep -c .)"
  [ "$out" != "$api" ] || { echo "  $1: printed the path"; fails=$((fails+1)); }
}
settings() { printf '{"repository_paths": {"%s": "%s"}}\n' "$1" "$2" >"$AGENT_KIT_SETTINGS"; }   # settings IDENTITY PATH

# --- found beside the main checkout ---------------------------------------------------------------------------------------------
pair
found "the folder beside the main checkout" "$api"
git -C "$app" worktree add -q -b side "${app%/*}/wt/side" "$TWO_APP_DEV"
DIR="${app%/*}/wt/side" found "from a linked worktree, beside the main checkout" "$api"

# --- one identity, however the remote is written --------------------------------------------------------------------------------
UPPER_HOST="$(tr '[:lower:]' '[:upper:]' <<<"$TWO_HOST")"
for url in "https://$TWO_HOST/$TWO_OWNER/api.git" "https://$TWO_HOST/$TWO_OWNER/api" "git@$TWO_HOST:$TWO_OWNER/api.git" \
  "https://$UPPER_HOST/$TWO_OWNER/api.git"; do
  git -C "$api" remote set-url origin "$url"
  found "origin $url" "$api"
done
git -C "$api" config "url.ssh://git@$TWO_HOST/$TWO_OWNER/.insteadOf" short:
git -C "$api" remote set-url origin short:api.git
found "an origin written short through insteadOf" "$api"

# --- where the machine settings say ---------------------------------------------------------------------------------------------
pair
mkdir -p "${app%/*}/far"
mv "$api" "${app%/*}/far/checkout"; api="${app%/*}/far/checkout"
settings "$(identity api)" "$api"
found "a path from repository_paths" "$api"
git -C "$api" worktree add -q -b side "${app%/*}/far/linked" "$TWO_API_DEV"
settings "$(identity api)" "${app%/*}/far/linked"
found "a linked worktree there gives its main checkout" "$api"

pair
settings "$(identity other)" "${app%/*}/nowhere"
found "an entry for another repository changes nothing" "$api"
settings "$(identity api)" "${app%/*}/nowhere"
refused "an entry whose folder is missing does not fall back to the sibling"

# --- exit 1 -----------------------------------------------------------------------------------------------------------------------
pair
refused "a name that agent-kit.json does not list" app
refused "a path is no name" ../api
refused "an absolute path is no name" "$api"
refused "a URL is no name" "$(origin_url api)"
refused "an identity is no name" "$(identity api)"

pair
printf '{}\n' >"$app/agent-kit.json"
refused "no repositories key"
rm "$app/agent-kit.json"
refused "no adapter"

pair
rm -rf "$api"
refused "no folder"
mkdir -p "$api"
refused "a folder that is no git repository"

pair
git -C "$api" remote set-url origin "$(origin_url other)"
refused "another repository"
git -C "$api" remote set-url origin "ssh://git@elsewhere.invalid/$TWO_OWNER/api.git"
refused "another host"
git -C "$api" remote set-url origin "$(origin_url api)"
git -C "$api" remote set-url --push origin "$(origin_url other)"
refused "pushes elsewhere"

pair
git -C "$api" remote rename origin upstream
refused "no origin"

# --- usage --------------------------------------------------------------------------------------------------------------------------
pair
run; check "no argument" "$USAGE" "$rc"
run api app; check "two arguments" "$USAGE" "$rc"
run -h; check "-h: exit" "$OK" "$rc"; contains "-h names the script" related-repo "$out"

[ "$fails" -eq 0 ] && echo "related-repo: all tests pass"
exit "$fails"
