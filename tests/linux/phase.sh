#!/usr/bin/env bash
# One phase of the install job, inside a container. tests/linux/install.sh calls it, as root or as the test user.
# Usage: phase.sh NAME [ARGS]     FAMILY is deb, rpm, zypper or apk; NOTES is the file whose lines go into the report.
# What runs on Alpine without bash is in alpine.sh.
set -Eeuo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"
readonly ZYPP_CONF_FILE=/tmp/agent-kit-zypp.conf
readonly PHASE="$1"; shift
readonly REPO="${AGENT_KIT_CI_REPO:-/repo}"
# The product's own overrides; unset in the containers, set for a run without an installed package.
readonly PACKAGE_GITLEAKS="${AGENT_KIT_PACKAGE_LIB:-/usr/lib/agent-kit}/bin/gitleaks"
readonly BUNDLE="${AGENT_KIT_BUNDLE:-/usr/share/agent-kit/agent-kit.bundle}"
readonly DOWNLOAD="$HOME/.local/share/agent-kit/source" ACCOUNTS="$HOME/.config/agent-kit/accounts.tsv"
readonly OWN_LINK="$HOME/.local/bin/agent-kit" STUBS="$HOME/stubs" OLD_REPO="$HOME/old-repo"
readonly ACCOUNT=claude-main TIMER_LABEL=local.agent-kit.auto-land EXIT_HIT=1
# What the kit calls. A package that leaves one out has a missing dependency.
readonly PROGRAMS="agent-kit bash git jq perl shasum curl lsof sqlite3 node ps tar find awk sed grep cmp xargs"
readonly SCRIPT_INSTALL_NEEDS="git jq perl curl ca-certificates"
readonly FOLDERS_OF_PACKAGE="/usr/share/agent-kit /usr/lib/agent-kit /usr/share/doc/agent-kit"

# The key in packaging/linux/agent-kit-packages.asc, and how rpm names it.
readonly RELEASE_FINGERPRINT=4D7A35C77BBB615DEAAF02BB646E1C76A5689193 RELEASE_RPM_NAME=a5689193

trap 'echo "FAILED in phase $PHASE, line $LINENO: $BASH_COMMAND" >&2' ERR
fail() { echo "FAILED in phase $PHASE: $*" >&2; exit 1; }
note() { echo "$*" >>"$NOTES"; echo "note: $*"; }
# expect LABEL TEXT OUTPUT
expect() { case "$3" in *"$2"*) ;; *) fail "$1: the output lacks '$2'" ;; esac; }
# run COMMAND...: shows the output and leaves it in $out and the exit code in $rc.
run() {
  rc=0
  out="$("$@" 2>&1)" || rc=$?
  printf '%s\n' "$out"
}
ok_run() { run "$@"; [ "$rc" -eq 0 ] || fail "'$*' ended with $rc"; }
apt_get() { DEBIAN_FRONTEND=noninteractive apt-get "$@"; }
zypper_do() { zypper --non-interactive "$@"; }
installed_version() {
  case "$FAMILY" in
    deb) dpkg-query -W -f='${Version}' agent-kit ;;
    # apk writes release 1 as -r1.
    apk) apk list -I agent-kit | sed -n 's/^agent-kit-\([^ ]*\)-r\([0-9]*\) .*/\1-\2/p' ;;
    *) rpm -q --qf '%{VERSION}-%{RELEASE}' agent-kit ;;
  esac
}
expect_installed() { [ "$(installed_version)" = "$1" ] || fail "the installed package is $(installed_version), not $1"; }
# documented FILE: the command of install-commands/FILE, with the test server for the real host and no questions.
documented() {
  sed -e "s#$RELEASE_HOST#$REPO_URL#g" -e "s#$PACKAGES_HOST#$REPO_URL#g" -e 's/apt-get install "/apt-get install -y "/' \
    -e 's/dnf install /dnf install -y /' -e 's/zypper install /zypper --non-interactive install /' \
    "$REPO/packaging/linux/install-commands/$1"
}
run_documented() {
  documented "$1"
  DEBIAN_FRONTEND=noninteractive bash -e -c "$(documented "$1")" || fail "the documented command of $1 failed"
}
use_stubs() {
  mkdir -p "$STUBS"
  printf '#!/bin/sh\necho "STUB claude $*"\n' >"$STUBS/claude"
  chmod +x "$STUBS/claude"
  export PATH="$STUBS:$PATH"
}
profile() { awk -F '\t' -v n="$ACCOUNT" '$1 == n { print $3 }' "$ACCOUNTS"; }
account_release() { jq -r '.release // empty' "$(profile)/.agent-kit/manifest.json"; }
expect_release() { [ "$(account_release)" = "$1" ] || fail "the account is on $(account_release), not $1"; }
# The fake token is put together here, so that no secret scanner finds one in this file.
check_scan() {   # check_scan SCAN_TEXT
  local folder token
  folder="$(mktemp -d)"
  token="ghp_$(printf '%s%s' a1B2c3D4e5F6g7H8i9 J0k1L2m3N4o5P6q7R8)"
  printf 'A clean title\n' >"$folder/clean"
  printf 'token %s\n' "$token" >"$folder/secret"
  run "$1" title "$folder/clean"
  [ "$rc" -eq 0 ] || fail "scan-text on a clean text ended with $rc"
  run "$1" title "$folder/secret"
  [ "$rc" -eq "$EXIT_HIT" ] || fail "scan-text on a fake secret ended with $rc, not $EXIT_HIT"
  rm -rf "$folder"
}

case "$PHASE" in
make-user)
  if ! command -v useradd >/dev/null; then
    if [ "$FAMILY" = zypper ]; then zypper_do install shadow; else dnf install -y shadow-utils; fi
  fi
  id "$TEST_USER" >/dev/null 2>&1 || useradd -m -s /bin/bash "$TEST_USER"
  ;;

install-first)
  case "$FAMILY" in
    deb) run_documented deb-root.sh ;;
    *)
      # The README line has sudo, which a container image may lack.
      if ! command -v sudo >/dev/null; then
        if [ "$FAMILY" = zypper ]; then zypper_do install sudo; else dnf install -y sudo; fi
        note "sudo installed by the test: the image has none"
      fi
      run_documented "$([ "$FAMILY" = zypper ] && echo zypper.sh || echo rpm.sh)"
      [ "$FAMILY" != zypper ] || [ -L /etc/zypp/repos.d/agent-kit.repo ] || fail "zypper has no repository file" ;;
  esac
  expect_installed "$OLD_PACKAGE"
  ;;

prepare-sudo)
  apt_get update
  apt_get install -y wget ca-certificates sudo
  echo "$TEST_USER ALL=(ALL) NOPASSWD: ALL" >"/etc/sudoers.d/$TEST_USER"
  ;;

install-with-sudo)
  run_documented deb.sh
  expect_installed "$OLD_PACKAGE"
  note "the sudo line works for a normal user"
  ;;

no-coding-tool)
  run agent-kit setup </dev/null
  [ "$rc" -ne 0 ] || fail "setup succeeded with no coding tool"
  expect "no coding tool" "found none of" "$out"
  expect "how to install one" "https://claude.ai/install.sh" "$out"
  ;;

setup)
  use_stubs
  AGENT_KIT_TOOLS=claude ok_run agent-kit setup </dev/null
  expect_release "$OLD_VERSION"
  ok_run agent-kit check
  expect "agent-kit check" "doctor: 0 failed" "$out"
  grep -E '^  warn ' <<<"$out" | while IFS= read -r line; do note "doctor ${line#  }"; done || true
  # shellcheck source=/dev/null
  used="$(source "$DOWNLOAD/kit/bin/lib.sh" && gitleaks_program)"
  [ "$used" = "$PACKAGE_GITLEAKS" ] || fail "the kit uses gitleaks at $used, not the packaged one"
  check_scan "$(profile)/kit-bin/checks/scan-text"
  ;;

programs)
  missing=""
  for program in $PROGRAMS; do command -v "$program" >/dev/null || missing="$missing $program"; done
  [ -x "$PACKAGE_GITLEAKS" ] || missing="$missing $PACKAGE_GITLEAKS"
  [ -z "$missing" ] || fail "missing after the install:$missing"
  note "node $(node --version), $(git --version)"
  ;;

need-crontab)
  # An installed Alpine has busybox-suid. Without it only root can use the crontab command, where the image has one.
  if [ "$FAMILY" = apk ]; then
    apk add busybox-suid
    note "busybox-suid installed by the test: the image leaves it out"
  fi
  command -v crontab >/dev/null && exit 0
  # The Fedora images turn weak dependencies off, so the recommended cron package does not come with ours.
  if [ "$FAMILY" = rpm ] && grep -Eiq '^install_weak_deps *= *(false|0)' /etc/dnf/dnf.conf; then
    dnf install -y cronie
    note "cronie installed by the test: this image turns weak dependencies off"
  elif [ "$FAMILY" = zypper ]; then
    zypper_do install cronie
    note "cronie installed by the test: this image installs no recommended packages"
  elif [ "$FAMILY" = apk ]; then fail "no crontab with busybox-suid"
  else
    dpkg-query -W -f '${Status}' systemd-sysv 2>/dev/null | grep -q ' installed$' ||
      fail "neither systemd nor cron after the install, though the package recommends one of them"
    # No systemd runs in a container, so the timer needs cron. The kit's message names this command.
    apt-get install -y --no-install-recommends cron
    note "cron installed by the test: the package brought systemd, which does not run in a container"
  fi
  ;;

hourly-merge)
  use_stubs
  auto_land="$(profile)/kit-bin/landing/auto-land"
  AGENT_KIT_TIMER_BACKEND=cron ok_run "$auto_land" --install-job
  ok_run crontab -l
  expect "the crontab line" "$TIMER_LABEL" "$out"
  expect "the crontab line runs auto-land" "/kit-bin/landing/auto-land" "$out"
  ok_run "$auto_land" --job-status
  ok_run "$auto_land" --remove-job
  run crontab -l
  case "$out" in *"$TIMER_LABEL"*) fail "the crontab line is still there" ;; esac
  ;;

upgrade)
  case "$FAMILY" in
    deb) apt_get update; apt_get upgrade -y ;;
    # No refresh of its own: a user's update has to find the new version by itself. zypper asks a repository again
    # after 10 minutes, and the new version is out sooner here.
    zypper)
      printf '[main]\nrepo.refresh.delay = 0\n' >"$ZYPP_CONF_FILE"
      ZYPP_CONF="$ZYPP_CONF_FILE" zypper_do update ;;
    apk) apk -U upgrade ;;
    *) dnf upgrade -y --refresh ;;
  esac
  expect_installed "$NEW_PACKAGE"
  ;;

move-to-new)
  use_stubs
  ok_run agent-kit accounts
  expect "the newer-version line" "$NEW_VERSION is out" "$out"
  ok_run agent-kit update </dev/null
  expect_release "$NEW_VERSION"
  ;;

downgrade)
  case "$FAMILY" in
    deb) apt_get install -y --allow-downgrades "agent-kit=$OLD_PACKAGE" ;;
    zypper) zypper_do install --oldpackage "agent-kit=$OLD_PACKAGE" ;;
    apk) apk add "agent-kit=${OLD_PACKAGE%-*}-r${OLD_PACKAGE##*-}" ;;
    *) dnf downgrade -y "$RPM_OLD_NAME" ;;
  esac
  expect_installed "$OLD_PACKAGE"
  ;;

move-to-old)
  use_stubs
  ok_run agent-kit update </dev/null
  expect_release "$OLD_VERSION"
  ;;

upgrade-refused)
  kind="$1"
  case "$FAMILY:$kind" in
    deb:packages) reason='Hash Sum mismatch|unexpected size' ;;
    deb:metadata) reason='BADSIG|GPG error|signature|not signed' ;;
    rpm:packages) reason='checksum|does not match|Cannot download|Downloading failed' ;;
    zypper:packages) reason='digest|checksum|does not match|Download.*failed|corrupt' ;;
    zypper:metadata) reason='Signature verification failed|GPG|signature' ;;
    # apk 3 words a damaged file differently from apk 2.
    apk:packages) reason='BAD|integrity|I/O error|IO ERROR|UNTRUSTED|checksum|format (error|is invalid)|unexpected end' ;;
    apk:metadata) reason='UNTRUSTED|BAD|signature|I/O error|IO ERROR|format|unexpected end' ;;
    *) reason='GPG|signature' ;;
  esac
  case "$FAMILY" in
    deb) run bash -c 'apt-get update; DEBIAN_FRONTEND=noninteractive apt-get upgrade -y' ;;
    zypper) run bash -c 'zypper --non-interactive refresh; zypper --non-interactive update' ;;
    apk) run apk -U upgrade ;;
    *) run dnf upgrade -y --refresh ;;
  esac
  expect_installed "$OLD_PACKAGE"
  grep -Eiq "$reason" <<<"$out" || fail "the upgrade left the old version, but no message says why ($reason)"
  note "tampered $kind refused"
  ;;

release-key)
  # The public key real releases are signed with. Only its owner can sign with it, so this shows that the image's own
  # programs read it: the repository here carries the test key, and with the release key in its place they refuse it
  # because the signer is another one, not because they cannot use the key.
  key="$REPO/packaging/linux/agent-kit-packages.asc"
  case "$FAMILY" in
    deb)
      sources=/etc/apt/sources.list.d/agent-kit.sources
      sed -i '/^Signed-By:/q' "$sources"
      sed -e 's/^$/./' -e 's/^/ /' "$key" >>"$sources"
      rm -rf /var/lib/apt/lists/*
      run apt-get update
      grep -Eq 'NO_PUBKEY|Missing key' <<<"$out" || fail "apt does not say that the signer's key is missing"
      ! grep -Eiq 'unsupported|malformed|ignored|expired' <<<"$out" || fail "apt cannot use the release key" ;;
    *)
      ok_run rpm --import "$key"
      ok_run rpm -qa 'gpg-pubkey*'
      grep -Fiq "$RELEASE_RPM_NAME" <<<"$out" || fail "rpm did not take the release key" ;;
  esac
  if [ "$FAMILY" = rpm ]; then
    cp "$key" "$(sed -n 's|^gpgkey=file://||p' /etc/yum.repos.d/agent-kit.repo)"
    dnf clean all
    # dnf keeps the keys it took for a repository, here the test key, and asks for the file only without them.
    find /var/lib /var/cache -depth -type d -name pubring -path '*/agent-kit-*' -print -exec rm -rf {} +
    run dnf makecache -y --repo agent-kit --setopt=agent-kit.skip_if_unavailable=0
    [ "$rc" -ne 0 ] || fail "dnf took a repository that the release key did not sign"
    expect "dnf shows the release key" "$RELEASE_FINGERPRINT" "$(tr -d ' ' <<<"$out" | tr '[:lower:]' '[:upper:]')"
  fi
  note "the key of the releases is accepted"
  ;;

remove-account)
  use_stubs
  ok_run agent-kit remove </dev/null
  if [ "$FAMILY" = apk ]; then expect "how to remove the command" "apk del agent-kit" "$out"
  else expect "how to remove the command" "remove agent-kit" "$out"; fi
  ;;

remove-package)
  if [ "$FAMILY" = deb ]; then
    files="$(dpkg -L agent-kit)"
    apt_get remove -y agent-kit
    run bash -c 'apt-get update && DEBIAN_FRONTEND=noninteractive apt-get upgrade -y'
    bad="^(W|E):.*(agent-kit|$SERVE_HOST)"
  else
    files="$(rpm -ql agent-kit)"
    if [ "$FAMILY" = zypper ]; then
      zypper_do remove agent-kit
      [ ! -L /etc/zypp/repos.d/agent-kit.repo ] || fail "the link for zypper is still there"
      run bash -c 'zypper --non-interactive refresh && zypper --non-interactive update'
    else
      dnf remove -y agent-kit
      run dnf upgrade -y
    fi
    bad="(warning|error|failed).*(agent-kit|$SERVE_HOST)|(agent-kit|$SERVE_HOST).*(warning|error|failed)"
  fi
  [ "$rc" -eq 0 ] || fail "the upgrade after the removal ended with $rc"
  ! grep -Eiq "$bad" <<<"$out" || fail "warnings or errors about agent-kit after the removal"
  [ "$FAMILY" != deb ] || apt_get purge -y agent-kit
  left=""
  while IFS= read -r file; do
    # A folder such as /usr/bin belongs to the system; the package's own folders are checked below.
    { [ -e "$file" ] || [ -L "$file" ]; } && { [ ! -d "$file" ] || [ -L "$file" ]; } && left="$left $file"
  done <<<"$files"
  for file in $FOLDERS_OF_PACKAGE; do [ ! -e "$file" ] || left="$left $file"; done
  [ -z "$left" ] || fail "left after the removal:$left"
  ;;

old-gitleaks)
  newer="$1"
  apt_get update
  apt_get install -y gitleaks git jq perl python3
  note "distribution gitleaks: $(dpkg-query -W -f='${Version}' gitleaks)"
  [ ! -e "$PACKAGE_GITLEAKS" ] || fail "this container should have no package"
  check_scan "$REPO/kit/bin/checks/scan-text"
  AGENT_KIT_TEST_OLD_GITLEAKS=/usr/bin/gitleaks PATH="$newer:$PATH" ok_run bash "$REPO/tests/checks/old-gitleaks.test.sh"
  ;;

prepare-script-install)
  apt_get update
  # shellcheck disable=SC2086  # one word per package
  apt_get install -y $SCRIPT_INSTALL_NEEDS
  ;;

script-install)
  use_stubs
  git config --global --add safe.directory "$REPO"
  git config --global --add safe.directory "$REPO/.git"
  git clone --quiet --no-local "$REPO" "$OLD_REPO"
  old="$(git -C "$OLD_REPO" tag --sort=-v:refname | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sed -n 1p)" || true
  [ -n "$old" ] || fail "the checkout has no release tag to install from"
  git -C "$OLD_REPO" checkout --quiet -B main "$old"
  git -C "$OLD_REPO" tag --no-merged main | while IFS= read -r tag; do git -C "$OLD_REPO" tag -d "$tag"; done
  PATH="$HOME/.local/bin:$PATH" AGENT_KIT_REPO="$OLD_REPO" AGENT_KIT_TOOLS=claude ok_run bash "$REPO/install.sh" </dev/null
  [ -L "$OWN_LINK" ] || fail "install.sh made no link at $OWN_LINK"
  note "script install at $old"
  ;;

take-over)
  use_stubs
  export PATH="$HOME/.local/bin:$PATH"
  [ "$(command -v agent-kit)" = "$OWN_LINK" ] || fail "the old link is not first on PATH"
  ok_run /usr/bin/agent-kit accounts
  [ "$(git -C "$DOWNLOAD" remote get-url origin)" = "$BUNDLE" ] || fail "the download does not follow the package"
  [ ! -e "$OWN_LINK" ] && [ ! -L "$OWN_LINK" ] || fail "the old link is still there"
  hash -r
  [ "$(command -v agent-kit)" = /usr/bin/agent-kit ] || fail "agent-kit is not the package's command"
  # The launcher of the script install still runs here, and its setup makes a link for itself.
  ok_run agent-kit setup </dev/null
  expect_release "$OLD_VERSION"
  [ ! -e "$OWN_LINK" ] && [ ! -L "$OWN_LINK" ] || fail "setup put the old link back"
  hash -r
  [ "$(command -v agent-kit)" = /usr/bin/agent-kit ] || fail "after setup, agent-kit is not the package's command"
  ok_run agent-kit update </dev/null
  expect_release "$OLD_VERSION"
  ;;

*) fail "no such phase" ;;
esac
echo "ok: $PHASE"
