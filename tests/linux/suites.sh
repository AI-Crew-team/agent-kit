#!/usr/bin/env bash
# The `suites` job, on the runner: one part of the kit's suites in a container of one image, as a normal user.
# Usage: tests/linux/suites.sh IMAGE PART     PART is 1 to SUITE_PARTS
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"
readonly NAME=suites REPO_MOUNT=/repo GITLEAKS_MOUNT=/pinned-gitleaks REPORT_MOUNT=/ci-report REPORT_MODE=a+rwX
image="$1" part="$2"
root="$(cd "$(dirname "$0")/../.." && pwd)"
report="${AGENT_KIT_CI_REPORT:?run it through tests/linux/run-job.sh}"
work="$(mktemp -d)"
trap 'docker rm -f "$NAME" >/dev/null 2>&1 || true; rm -rf "$work"' EXIT
"$root/packaging/fetch-linux-tools" "$work/tools"
mkdir "$work/gitleaks" "$work/report"
tar -xzf "$work/tools"/gitleaks_*_linux_x64.tar.gz -C "$work/gitleaks" gitleaks
# Some suites ask the real gh about its flags; the distributions pack it late or not at all.
cp "$(command -v gh)" "$work/gitleaks/gh"
chmod "$REPORT_MODE" "$work" "$work/report" "$work/gitleaks"
docker run -d --init --name "$NAME" --network host -v "$root:$REPO_MOUNT:ro" -v "$work/gitleaks:$GITLEAKS_MOUNT:ro" \
  -v "$work/report:$REPORT_MOUNT" "$image" sleep infinity >/dev/null
# The script below is bash, which an Alpine image lacks.
case "$image" in alpine:*) docker exec "$NAME" apk add -U bash ;; esac
docker exec "$NAME" bash "$REPO_MOUNT/tests/linux/suites-inside.sh" prepare
status=0
docker exec -u "$TEST_USER" -e HOME="/home/$TEST_USER" "$NAME" bash "$REPO_MOUNT/tests/linux/suites-inside.sh" run "$GITLEAKS_MOUNT" "$REPORT_MOUNT" "$part" ||
  status=$?
for file in excerpt notes; do [ ! -f "$work/report/$file" ] || cp "$work/report/$file" "$report/$file"; done
exit "$status"
