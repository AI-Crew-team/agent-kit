#!/usr/bin/env bash
# Inside the container of the `suites` job. `prepare` (root) installs what the package depends on and what the suites
# need; `run GITLEAKS_DIR REPORT_DIR PART` (the test user) runs its part of the
# suites with tests/run.sh, on a copy of the checkout.
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"
readonly REPO=/repo SUITE_JOBS=4 SUITE_SECONDS=5400 LOG_LINES=25 EXIT_TIMED_OUT=137
# The package's own dependencies first, then the tools only the suites use.
readonly DEB_PACKAGES="bash git jq perl curl ca-certificates lsof sqlite3 nodejs procps cron
  python3 python3-yaml make shellcheck zip unzip file xz-utils diffutils findutils gawk bsdutils"
readonly RPM_PACKAGES="bash git jq perl /usr/bin/shasum curl ca-certificates lsof sqlite nodejs procps-ng cronie
  python3 python3-pyyaml make which ShellCheck zip unzip file xz diffutils findutils gawk tar /usr/bin/script shadow-utils"
readonly APK_LINKED_TOOLS="grep stat mktemp"   # in /bin only
# Alpine has only busybox versions of the tools from coreutils on; the last four are for the suites.
readonly APK_PACKAGES="bash git jq perl perl-utils curl ca-certificates lsof sqlite nodejs procps-ng coreutils
  findutils grep sed gawk diffutils tar busybox-suid python3 py3-yaml make shellcheck zip unzip file xz util-linux-misc
  shadow openssl"
# They need pnpm, Go, Swift, Chromium or lefthook: about projects and about work on the kit, not the distribution. A full
# run before a release has to run them on a machine that has these.
readonly NEEDS_TOOLCHAINS='^tests/(scaffold/(analytics|stacks|layout-lint)|repo/release-gate-hook)\.test\.sh$'
readonly NEEDS_GO='^tests/(scaffold-stacks/(go-build|no-go|stacks)|scaffold-stops/(complete-stop|printed|refusals|stop|untracked|wrong-kind)|scaffold-checks/(cannot-run-adapt|cannot-run-new|new-parts)|lang-checks/code-checks-(coverage|go))\.test\.sh$'
# They ask mise for the eslint this repository pins.
readonly NEEDS_ESLINT='^tests/(code-checks/code-checks-(eslint|files|repo|stray)|lang-checks/code-checks-shim|lint-rules/literal-rule-eslint)\.test\.sh$'
# The bug-report service runs on our server, with a newer node than some distributions have.
readonly NEEDS_NODE_SQLITE='^tests/report/(service|e2e)\.test\.sh$'
# The Windows shim for jq passes -b, which jq has since 1.7.
readonly NEEDS_JQ_BINARY='^tests/windows/shims\.test\.sh$'
# They end as SKIP without a node_modules folder that holds oxlint and Vue (AGENT_KIT_TEST_NODE_MODULES) or the pinned ESLint.
# The computer of the change and of the release has them.
readonly NEEDS_OXLINT='^tests/(code-checks/code-checks-(oxlint|templates|vue)|lint-rules/(literal-rule-oxlint|vue-template-check)|checks/comment-limit-template|scaffold-checks/review-tools|project-checks/follow-steps)\.test\.sh$'
# These three need the tools that build packages: the build job (build.sh) runs them. It runs linux-wrapper too, which
# needs none of them and so runs here as well, in each distribution.
readonly NEEDS_PACKAGE_TOOLS='^tests/linux-(package|repo|publish)\.test\.sh$'

case "$1" in
prepare)
  if command -v apt-get >/dev/null; then
    apt-get update
    # shellcheck disable=SC2086  # one word per package
    DEBIAN_FRONTEND=noninteractive apt-get install -y $DEB_PACKAGES
  elif command -v apk >/dev/null; then
    # shellcheck disable=SC2086  # one word per package
    apk add -U $APK_PACKAGES
    # The suites call these by their path on the other systems. tests/repo/portable-tools.test.sh keeps the kit from it.
    for tool in $APK_LINKED_TOOLS; do [ -e "/usr/bin/$tool" ] || ln -s "/bin/$tool" "/usr/bin/$tool"; done
  else
    # ShellCheck is in EPEL there.
    ! grep -q '^ID="*almalinux' /etc/os-release || dnf install -y epel-release
    # shellcheck disable=SC2086  # one word per package
    dnf install -y $RPM_PACKAGES
  fi
  useradd -m -s /bin/bash "$TEST_USER"
  # The repository pins its tools with mise; here `mise exec [-C FOLDER] -- TOOL` runs the distribution's TOOL.
  printf '#!/bin/sh\n[ "$1" = exec ] && shift\nif [ "$1" = -C ]; then cd "$2" || exit 1; shift; shift; fi\n[ "$1" = -- ] && shift\nexec "$@"\n' >/usr/local/bin/mise
  chmod +x /usr/local/bin/mise
  ;;
run)
  gitleaks_dir="$2" report="$3" part="$4"
  export PATH="$gitleaks_dir:$PATH"
  cp -R "$REPO" "$HOME/kit"
  cd "$HOME/kit"
  left_out="$NEEDS_TOOLCHAINS|$NEEDS_GO|$NEEDS_ESLINT|$NEEDS_OXLINT|$NEEDS_PACKAGE_TOOLS"
  node -e 'require("node:sqlite")' 2>/dev/null || left_out="$left_out|$NEEDS_NODE_SQLITE"
  jq -bn . >/dev/null 2>&1 || left_out="$left_out|$NEEDS_JQ_BINARY"
  mkdir "$HOME/tmp"
  log="$HOME/run.log" status=0
  # Every SUITE_PARTS-th suite, so that a slow area is spread over the parts. tests/live/ calls real services.
  all="$(git ls-files 'tests/*.test.sh' | grep -v '^tests/live/' | awk -v parts="$SUITE_PARTS" -v part="$part" 'NR % parts == part % parts')"
  suites="$(grep -vE "$left_out" <<<"$all" || true)"
  # without a name tests/run.sh would run every suite
  [ -n "$suites" ] || { echo "part $part of $SUITE_PARTS has no suite to run" | tee "$report/excerpt"; exit 1; }
  skipped="$(grep -E "$left_out" <<<"$all" | tr '\n' ' ' || true)"
  echo "node $(node --version), $(git --version), $(jq --version), mise is a pass-through; left to the computers that have their tools: ${skipped:-nothing}" >"$report/notes"
  # shellcheck disable=SC2086  # one word per suite
  TMPDIR="$HOME/tmp" AGENT_KIT_SUITE_JOBS="$SUITE_JOBS" timeout --signal=KILL "$SUITE_SECONDS" bash tests/run.sh $suites >"$log" 2>&1 || status=$?
  cat "$log"
  [ "$status" -ne 0 ] || exit 0
  {
    if [ "$status" -eq "$EXIT_TIMED_OUT" ]; then
      echo "tests/run.sh was stopped after $SUITE_SECONDS seconds. Suites that had failed by then:"
      # run.sh prints only at its end; its temp folder still holds each finished suite's exit code and log.
      for rc_file in "$HOME"/tmp/*/*.rc; do
        [ -f "$rc_file" ] && [ "$(cat "$rc_file")" != 0 ] || continue
        name="${rc_file%.rc}"
        printf '\nFAIL %s\n' "${name##*/}"
        tail -n "$LOG_LINES" "$name.log"
      done
    else
      echo "Failing suites:"
      grep -E '^(FAIL|SKIP) ' "$log" || echo "(none named; tests/run.sh ended with $status)"
      # a FAIL or SKIP line, then the suite's log or its reasons, indented by two spaces
      awk -v keep="$LOG_LINES" '
        function flush(   i) { if (name != "") { print ""; print name; for (i = (n > keep ? n - keep : 0); i < n; i++) print line[i] } name = ""; n = 0 }
        /^(FAIL|SKIP) / { flush(); name = $0; next }
        /^(pass|PENDING) / { flush(); next }
        name != "" { line[n++] = $0 }
        END { flush() }' "$log"
    fi
  } >"$report/excerpt"
  exit "$status"
  ;;
esac
