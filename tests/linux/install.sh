#!/usr/bin/env bash
# The `install` job, on the runner: serves the sites, drives containers of one unprepared image through
# tests/linux/phase.sh, and swaps the served site between phases.
# Usage: tests/linux/install.sh IMAGE ARCH SITES_DIR     SITES_DIR is what tests/linux/build.sh wrote.
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"
readonly SERVER_TRIES=30 SERVER_PAUSE_SECONDS=1 NOTES_MODE=a+rwX REPO_MOUNT=/repo NOTES_MOUNT=/ci-notes GITLEAKS_MOUNT=/newer-gitleaks
# A check that hangs must not take the rest of the job with it.
readonly EXCERPT_LINES=15 FAIL_CONTEXT_LINES=12 PHASE_SECONDS=3600

stop() { echo "install: $*" >&2; exit 1; }
image="$1" arch="$2" sites="$(cd "$3" && pwd)"
root="$(cd "$(dirname "$0")/../.." && pwd)"
case "$image" in
  ubuntu:* | debian:*) family=deb ;;
  fedora:* | almalinux:* | rockylinux/*) family=rpm ;;
  alpine:*) family=apk ;;
  opensuse/*) family=zypper ;;
  *) stop "unknown image $image" ;;
esac
work="$(mktemp -d)"
containers=() server=""
cleanup() {
  local name
  for name in ${containers[@]+"${containers[@]}"}; do docker rm -f "$name" >/dev/null 2>&1 || true; done
  [ -z "$server" ] || kill "$server" 2>/dev/null || true
  cp "$work/server.log" "${AGENT_KIT_CI_REPORT:-$work}/server.log" 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT
notes="$work/notes"
# Made here, or a phase as root would own it and the test user could not add to it.
mkdir "$notes"; : >"$notes/notes"; chmod "$NOTES_MODE" "$work" "$notes" "$notes/notes"

# serve SITE: from now on the web server answers with this site.
serve() { ln -sfn "$sites/$1" "$sites/$SITE_LIVE"; echo "== serving $1"; }
serve "$SITE_OLD"
python3 -m http.server "$SERVE_PORT" --bind "$SERVE_HOST" --directory "$sites/$SITE_LIVE" >"$work/server.log" 2>&1 &
server=$!
for ((try = 0; try < SERVER_TRIES; try++)); do
  ! curl -fsS -o /dev/null "$REPO_URL/agent-kit.asc" || break
  sleep "$SERVER_PAUSE_SECONDS"
done
curl -fsS -o /dev/null "$REPO_URL/agent-kit.asc" || { cat "$work/server.log" >&2; stop "the web server does not answer"; }

# start NAME [docker run options]: a fresh container of the image, with the test user in it.
start() {
  local name="$1"; shift
  docker run -d --init --name "$name" --network host -v "$root:$REPO_MOUNT:ro" -v "$notes:$NOTES_MOUNT" "$@" "$image" sleep infinity >/dev/null
  containers+=("$name")
  as_root "$name" make-user
}
# A phase that fails does not end the job: one run then shows every defect, not only the first. A later phase may fail
# because an earlier one did, so the report lists them in order.
failed=0
in_container() {
  local label="$1"; shift
  echo "== $label"
  timeout "$PHASE_SECONDS" docker exec "$@" 2>&1 | tee "$work/phase.log" && return 0
  failed=$((failed + 1))
  [ -z "${AGENT_KIT_CI_REPORT:-}" ] ||
    { printf 'FAILED: %s\n' "$label"; grep -A "$FAIL_CONTEXT_LINES" '^  FAIL ' "$work/phase.log"; tail -n "$EXCERPT_LINES" "$work/phase.log"; echo; } >>"$AGENT_KIT_CI_REPORT/excerpt" || true
}
as_root() {
  local name="$1"; shift
  local program=(bash "$REPO_MOUNT/tests/linux/phase.sh")
  # Alpine has no bash before the package is installed, nor after it is removed.
  case "$family:$1" in apk:make-user | apk:install-first | apk:remove-package) program=(sh "$REPO_MOUNT/tests/linux/alpine.sh") ;; esac
  in_container "[$name, root] $*" -e FAMILY="$family" -e NOTES="$NOTES_MOUNT/notes" "$name" "${program[@]}" "$@"
}
as_user() {
  local name="$1"; shift
  in_container "[$name, $TEST_USER] $*" -u "$TEST_USER" -e HOME="/home/$TEST_USER" -e FAMILY="$family" \
    -e NOTES="$NOTES_MOUNT/notes" "$name" bash "$REPO_MOUNT/tests/linux/phase.sh" "$@"
}
# What the phases noted goes into the job's report, also when a later phase fails.
keep_notes() { [ -z "${AGENT_KIT_CI_REPORT:-}" ] || [ ! -f "$notes/notes" ] || cp "$notes/notes" "$AGENT_KIT_CI_REPORT/notes"; }
trap 'keep_notes; cleanup' EXIT

start main
as_root main install-first
as_user main no-coding-tool
as_user main programs
as_user main setup
as_root main need-crontab
as_user main hourly-merge
serve "$SITE_NEW"
as_root main upgrade
as_user main move-to-new
as_root main downgrade
as_user main move-to-old

for case in packages:"$SITE_TAMPERED" metadata:"$SITE_BADMETA"; do
  serve "$SITE_OLD"
  start "tamper-${case%%:*}"
  as_root "tamper-${case%%:*}" install-first
  serve "${case#*:}"
  as_root "tamper-${case%%:*}" upgrade-refused "${case%%:*}"
done

serve "$SITE_OLD"
# apk reads the plain RSA key as it reads the test key, which openssl made the same way.
[ "$family" = apk ] || as_root tamper-metadata release-key

serve "$SITE_NEW"
as_user main remove-account
as_root main remove-package

if [ "$image" = "$EXTRA_IMAGE" ] && [ "$arch" = "$EXTRA_ARCH" ]; then
  serve "$SITE_OLD"
  start sudo-user
  as_root sudo-user prepare-sudo
  as_user sudo-user install-with-sudo

  # The pinned gitleaks of a built package: the old-gitleaks suite needs a new one beside the distribution's.
  dpkg-deb -x "$sites/$SITE_OLD/$FIRST_PATH/agent-kit_amd64.deb" "$work/unpacked"
  start no-package -v "$work/unpacked/usr/lib/agent-kit/bin:$GITLEAKS_MOUNT:ro"
  as_root no-package old-gitleaks "$GITLEAKS_MOUNT"

  start takeover
  as_root takeover prepare-script-install
  as_user takeover script-install
  as_root takeover install-first
  as_user takeover take-over
fi
[ "$failed" -eq 0 ] || stop "$failed phase(s) failed"
