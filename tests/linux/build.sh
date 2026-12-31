#!/usr/bin/env bash
# The `build` job: two test packages (OLD and NEW, from this commit), a throwaway signing key, the sites the install jobs
# serve, and the package, repository and publish suites with the real tools. It runs on the Ubuntu runner and installs
# createrepo-c there. The publish job needs this job, so nothing is published unless these suites ran and passed.
# Usage: tests/linux/build.sh OUT_DIR     OUT_DIR gets site-old, site-new, site-tampered and site-badmeta.
# The secret keys stay in a temp folder that is removed; only the public keys are in OUT_DIR (site/agent-kit.asc and
# site/apk/agent-kit.rsa.pub).
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"
readonly KEY_TYPE=rsa4096 KEY_NAME="agent-kit CI <ci@example.invalid>" NEW_SITE_GAP_SECONDS=2 NEW_PACKAGE_FILES=6 MIDDLE=2 APK_KEY_BITS=4096
readonly BYTE_AS_OCTAL='%03o'
# The last line of a suite that ran every part. One that lacks a tool exits EXIT_INCOMPLETE without it, which stops the job too.
readonly SUITE_DONE_LINE=ok

stop() { echo "build: $*" >&2; exit 1; }
out="$1"
root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$out"

sudo apt-get update
sudo apt-get install -y createrepo-c rpm
packaging/fetch-linux-tools

echo "== throwaway signing key: an RSA-4096 primary and an RSA-4096 signing subkey"
mkdir -m u=rwx,go= "$work/make" "$work/sign"
gpg_make() { GNUPGHOME="$work/make" gpg --batch --pinentry-mode loopback --passphrase "" "$@"; }
gpg_make --quick-generate-key "$KEY_NAME" "$KEY_TYPE" cert never
fingerprint="$(gpg_make --with-colons --list-secret-keys | awk -F: '$1 == "fpr" && !seen++ { print $10 }')"
[ -n "$fingerprint" ] || stop "gpg made no key"
gpg_make --quick-add-key "$fingerprint" "$KEY_TYPE" sign never
gpg_make --armor --export "$fingerprint" >"$work/public.asc"
gpg_make --armor --export-secret-subkeys "$fingerprint" >"$work/subkey.asc"
GNUPGHOME="$work/sign" gpg --batch --import "$work/subkey.asc"
openssl genrsa -out "$work/apk.pem" "$APK_KEY_BITS"

for version in "$OLD_VERSION" "$NEW_VERSION"; do
  echo "== packages of $version"
  packaging/build-linux-packages "$version" "$work/$version" \
    --repo-url "$REPO_URL" --repo-key "$work/public.asc" --sign-key "$work/subkey.asc" \
    --apk-sign-key "$work/apk.pem"
done

# site NAME VERSION...: the repositories of these versions, and the first-install files of the last one.
site() {
  local name="$1" version packages=(); shift
  for version in "$@"; do packages+=("$work/$version"/*.deb "$work/$version"/*.rpm "$work/$version"/*.apk); done
  GNUPGHOME="$work/sign" packaging/build-linux-repo "$out/$name" --key "$fingerprint" --apk-key "$work/apk.pem" "${packages[@]}"
  mkdir -p "$out/$name/$FIRST_PATH"
  cp "$work/$version/latest"/* "$out/$name/$FIRST_PATH/"
}
echo "== sites"
site "$SITE_OLD" "$OLD_VERSION"
# A newer site must have a newer time, or a web server answers "not modified" and apt keeps the old list.
sleep "$NEW_SITE_GAP_SECONDS"
site "$SITE_NEW" "$OLD_VERSION" "$NEW_VERSION"

# flip FILE OFFSET: changes the lowest bit of one byte, so the size stays.
flip() {
  local byte octal
  byte="$(od -An -tu1 -j "$2" -N 1 "$1" | tr -d ' ')"
  [ -n "$byte" ] || stop "no byte $2 in $1"
  printf -v octal "$BYTE_AS_OCTAL" "$((byte ^ 1))"
  printf '%b' "\\0$octal" | dd of="$1" bs=1 seek="$2" conv=notrunc status=none
}
# flip_after FILE TEXT: changes the first byte behind TEXT.
flip_after() {
  local at
  at="$(grep -a -b -o -m 1 -- "$2" "$1" | sed -n 1p)" || stop "no '$2' in $1"
  flip "$1" "$((${at%%:*} + ${#2}))"
}

echo "== tampered sites"
cp -a "$out/$SITE_NEW" "$out/$SITE_TAMPERED"
new="${NEW_VERSION#v}" changed=0
while IFS= read -r -d '' file; do
  flip "$file" "$(($(stat -c %s "$file") / MIDDLE))"
  echo "changed one byte in ${file#"$out"/}"
  changed=$((changed + 1))
done < <(find "$out/$SITE_TAMPERED/apt" "$out/$SITE_TAMPERED/rpm" "$out/$SITE_TAMPERED/apk" -type f \
  \( -name "*$new*.deb" -o -name "*$new*.rpm" -o -name "*$new*.apk" \) -print0)
[ "$changed" -eq "$NEW_PACKAGE_FILES" ] || stop "expected $NEW_PACKAGE_FILES packages of $new in the site, changed $changed"
cp -a "$out/$SITE_NEW" "$out/$SITE_BADMETA"
flip_after "$out/$SITE_BADMETA/apt/dists/stable/InRelease" "Date: "
for arch in $ARCHES; do
  flip_after "$out/$SITE_BADMETA/rpm/$arch/repodata/repomd.xml" "<revision>"
  index="$out/$SITE_BADMETA/apk/stable/$arch/APKINDEX.tar.gz"
  flip "$index" "$(($(stat -c %s "$index") / MIDDLE))"
done

echo "== package, repository and publish suites with the real tools"
failed="" skipped=""
for suite in tests/linux-package.test.sh tests/linux-repo.test.sh tests/linux-publish.test.sh; do
  echo "== $suite"
  if ! bash "$suite" 2>&1 | tee "$work/suite.log"; then
    failed="$failed $suite"
  elif ! grep -qxF -- "$SUITE_DONE_LINE" "$work/suite.log"; then
    skipped="$skipped $suite"
  fi
done
[ -z "$failed$skipped" ] || stop "failed:${failed:- none}; skipped:${skipped:- none}"
