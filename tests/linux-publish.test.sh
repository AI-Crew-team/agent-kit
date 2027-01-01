#!/usr/bin/env bash
# packaging/publish-linux: sign, build, upload and undo, with throwaway keys and a stand-in store. Nothing reaches the
# network. It runs from a committed clone of this checkout, where the package builder and the tool download are
# stand-ins. The rpms are made with nFPM when its pinned archive is at hand (AGENT_KIT_TEST_LINUX_TOOLS, else the
# cache folder), otherwise written by hand with real gpg signatures; the apks likewise, signed with openssl. aws and
# createrepo_c are always stand-ins.
# The stand-in aws checks after every write that no list in the store names a file that is not there.
# Usage: bash tests/linux-publish.test.sh
# reads: packaging .github/workflows/linux.yml tests/linux/build.sh tests/linux/common.sh .github/workflows/linux-package-tests.yml
# shellcheck source=lib/dist.sh
source "$(dirname "$0")/lib/dist.sh"

[ "$(uname -s)" = Linux ] || { incomplete "the packages are published from Linux only"; finish; }
for need in dpkg-deb gpg gpgv python3 openssl jq; do
  command -v "$need" >/dev/null 2>&1 || { incomplete "no $need on this computer"; finish; }
done

readonly PUBLISHER=packaging/publish-linux WORKFLOW="$src/.github/workflows/linux.yml"
readonly REPO_KEY=packaging/linux/agent-kit-packages.asc APK_REPO_KEY=packaging/linux/agent-kit.rsa.pub
# The fingerprints of the primary key and of the subkey that signs.
readonly RELEASE_FINGERPRINT="4D7A35C77BBB615DEAAF02BB646E1C76A5689193 E19E4A10E577715FC6469D61CD34EAAEA33C3870"
readonly APK_DIR=apk/stable APK_PUBLIC=apk/agent-kit.rsa.pub APK_KEY_BITS=2048
readonly APK_LIB="$src/tests/lib/apk.py"
readonly TOOLS_DIR="${AGENT_KIT_TEST_LINUX_TOOLS:-${XDG_CACHE_HOME:-$HOME/.cache}/agent-kit/linux-tools}"
readonly NFPM_VERSION=2.49.2
readonly KEY_BITS=rsa2048 KEY_UID="Test packages <packages@example.invalid>" OTHER_UID="Other key <other@example.invalid>"
# The subkey has more than the 90 days that are asked for, but not by much. The short one has less.
readonly GOOD_EXPIRY=100d SHORT_EXPIRY=60d
readonly PASSPHRASE=plumbus-kettle-zorblax WRONG_PASSPHRASE=not-the-passphrase-0815
readonly KEY_ID=r2keyid-zorblax-4711 SECRET=fake-fake-secret
readonly ENDPOINT=https://account.r2.example.invalid BUCKET=test-packages
readonly IMMUTABLE="public, max-age=31536000, immutable" REVALIDATE=no-cache
readonly SECRET_VARS=(PACKAGES_SIGNING_KEY PACKAGES_SIGNING_PASSPHRASE PACKAGES_ALPINE_KEY R2_ACCESS_KEY_ID
  R2_SECRET_ACCESS_KEY)
readonly PLAIN_VARS=(R2_ENDPOINT R2_BUCKET)
readonly POOL=apt/pool/main/a/agent-kit DIST=apt/dists/stable
readonly PUBLIC_KEY=agent-kit.asc
readonly MANIFEST=agent-kit.packages ARCHIVE=undo/metadata.tar CURRENT=undo/current.tar
readonly NEXT_SIGNATURE=undo/agent-kit.packages.asc.next
readonly UNDO_ONLY="PACKAGES_SIGNING_KEY PACKAGES_SIGNING_PASSPHRASE PACKAGES_ALPINE_KEY"
readonly EXIT_NOT_RUNNABLE=126 PRIVATE_DIR_MODE=700 REFUSED_ARGS=2
# Five versions are kept: the sixth publish drops the first from the lists, the seventh from the undo copy too.
readonly FIRST_LATER_PUBLISH=3 SIXTH_PUBLISH=6 SEVENTH_PUBLISH=7
readonly SERVING_UMASK=022 SHOWN_LINES=3 MIN_DAYS=90
# Which of the writes that match a pattern the publisher is made to fail at.
readonly FIRST=1 SECOND=2 THIRD=3
# The pauses in seconds between the tries of one upload; there is one try more than there are pauses.
readonly UPLOAD_PAUSES="2 4 8 16 32"

# --- the workflow job --------------------------------------------------------------------------------------------------
job="$(awk '/^  [A-Za-z_-]+:[[:space:]]*$/ { on = ($1 == "publish:") } on' "$WORKFLOW")"
if [ -z "$job" ]; then
  fail "linux.yml has no job publish"
else
  has() { grep -qE -- "$2" <<<"$job" || fail "linux.yml publish: $1"; }
  has "needs build and install" 'needs:.*build.*install|needs:.*install.*build'
  has "runs only when LINUX_PACKAGES is on" "vars\.LINUX_PACKAGES *== *'on'"
  has "runs only for a tag" "refs/tags/v|ref_type *== *'tag'"
  has "leaves out test versions" "'-rc'|'-'"
  has "uses the environment linux-packages" 'environment: *linux-packages|name: *linux-packages'
  has "has a concurrency group of its own" '^    concurrency:'
  has "does not cancel a publish in progress" 'cancel-in-progress: *false'
  has "may only read the repository" 'contents: *read'
  lacks "linux.yml publish asks for no write permission" ": write" "$job"
  has "runs the publisher" 'packaging/publish-linux'
  has "keeps the release files as an artifact" 'upload-artifact'
  has "uploads WORK_DIR/release" 'path:.*release'
  for var in "${SECRET_VARS[@]}"; do has "takes $var from the environment's secrets" "$var: *\\\$\{\{ *secrets\.$var"; done
  for var in "${PLAIN_VARS[@]}"; do has "sets $var" "$var:"; done
fi

# --- the undo job: the only way to undo, because the store's keys are in the GitHub environment alone -------------------
job_of_workflow() { awk -v name="$1:" '/^  [A-Za-z_-]+:[[:space:]]*$/ { on = ($1 == name) } on' "$WORKFLOW"; }
grep -qE -- '^      undo:$' "$WORKFLOW" && grep -qE -- '^        type: boolean$' "$WORKFLOW" ||
  fail "linux.yml has no boolean input undo for a run by hand"
job="$(job_of_workflow undo)"
if [ -z "$job" ]; then
  fail "linux.yml has no job undo"
else
  has() { grep -qE -- "$2" <<<"$job" || fail "linux.yml undo: $1"; }
  has "runs only by hand, with undo set" "github\.event_name *== *'workflow_dispatch' *&& *inputs\.undo"
  has "runs only when LINUX_PACKAGES is on" "vars\.LINUX_PACKAGES *== *'on'"
  has "uses the environment linux-packages" 'environment: *linux-packages'
  has "shares the publish job's concurrency group" 'group: *linux-packages-publish'
  has "does not cancel an upload in progress" 'cancel-in-progress: *false'
  has "may only read the repository" 'contents: *read'
  lacks "linux.yml undo asks for no write permission" ": write" "$job"
  lacks "linux.yml undo gets no signing key" "PACKAGES_" "$(grep -v 'vars\.LINUX_PACKAGES' <<<"$job")"
  has "runs the publisher's undo" 'run: packaging/publish-linux --undo '
  for var in R2_ACCESS_KEY_ID R2_SECRET_ACCESS_KEY; do has "takes $var from the secrets" "$var: *\\\$\{\{ *secrets\.$var"; done
  for var in "${PLAIN_VARS[@]}"; do has "sets $var" "$var:"; done
fi
# Both hand the checkout the store's keys, so neither starts from a branch, whatever the environment allows.
readonly RELEASE_TAG_ONLY="github.ref_type == 'tag' && startsWith(github.ref_name, 'v') && !contains(github.ref_name, '-') && "
for name in publish undo; do
  condition="$(grep -E '^    if: ' <<<"$(job_of_workflow "$name")")"
  contains "linux.yml $name runs for a release tag only" "$RELEASE_TAG_ONLY" "$condition"
  lacks "linux.yml $name has no other way in" "||" "$condition"
done
for name in build suites report; do
  grep -qE -- '^    if: .*!inputs\.undo' <<<"$(job_of_workflow "$name")" || fail "linux.yml $name also runs for an undo"
done
for name in install publish; do
  grep -qE -- '^    needs: .*build' <<<"$(job_of_workflow "$name")" || fail "linux.yml $name does not wait for build"
done
! grep -qE -- 'run:.*inputs\.' "$WORKFLOW" || fail "linux.yml: an input's text goes into a run line"

# --- the clone, with stand-ins for the builder and the tool download ---------------------------------------------------
setup_home
umask "$SERVING_UMASK"
unset GNUPGHOME GPG_TTY DISPLAY WAYLAND_DISPLAY XDG_CACHE_HOME NFPM_PASSPHRASE NFPM_RPM_PASSPHRASE
unset AGENT_KIT_REPO_PASSPHRASE_FILE AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_PROFILE AWS_REGION AWS_DEFAULT_REGION
export http_proxy=http://127.0.0.1:1 https_proxy=http://127.0.0.1:1 ALL_PROXY=http://127.0.0.1:1
dist="$tmp/dist" store="$tmp/store" logs="$tmp/logs" keys="$tmp/keys" scratch="$tmp/t"
mkdir -p "$store" "$logs" "$keys" "$scratch"
copy_checkout "$dist"
[ -f "$dist/$PUBLISHER" ] || { fail "there is no $PUBLISHER"; finish; }
[ -x "$dist/$PUBLISHER" ] || fail "$PUBLISHER is not executable"

# --- the committed public keys, which every package and the publisher take from the commit --------------------------------
key_packets="$(gpg --batch --list-packets "$src/$REPO_KEY" 2>/dev/null)"
key_records="$(gpg --batch --with-colons --show-keys "$src/$REPO_KEY" 2>/dev/null)"
lacks "$REPO_KEY holds no secret" "secret" "$key_packets"
[ "$(awk -F: '$1 == "fpr" { print $10 }' <<<"$key_records" | xargs)" = "$RELEASE_FINGERPRINT" ] ||
  fail "$REPO_KEY does not hold the release key and its signing subkey: $key_records"
[ "$(awk -F: '$1 == "pub" || $1 == "sub" { print $12 }' <<<"$key_records" | tr -d '[:upper:]\n')" = cs ] ||
  fail "$REPO_KEY: the primary key only certifies and the subkey only signs: $key_records"
openssl pkey -pubin -in "$src/$APK_REPO_KEY" -noout 2>/dev/null || fail "$APK_REPO_KEY is not a public key"
lacks "$APK_REPO_KEY holds no secret" "PRIVATE" "$(cat "$src/$APK_REPO_KEY")"

real_gpg="$(command -v gpg)"
# gpg_in HOME ARGS...: the real gpg on one keyring.
gpg_in() { local h="$1"; shift; "$real_gpg" --homedir "$h" --batch --quiet --pinentry-mode loopback "$@"; }
new_home() { mkdir -p "$1"; chmod "$PRIVATE_DIR_MODE" "$1"; }
fingerprint() { gpg_in "$1" --with-colons --list-keys | awk -F: '$1 == "fpr" { print $10; exit }'; }
# make_key NAME UID: a certifying primary and a signing subkey with a passphrase; only the subkey's secret is exported.
make_key() {
  local home="$keys/$1" fpr
  new_home "$home"
  gpg_in "$home" --passphrase "$PASSPHRASE" --quick-generate-key "$2" "$KEY_BITS" cert never 2>/dev/null || return 1
  fpr="$(fingerprint "$home")"
  gpg_in "$home" --passphrase "$PASSPHRASE" --quick-add-key "$fpr" "$KEY_BITS" sign "$GOOD_EXPIRY" 2>/dev/null || return 1
  gpg_in "$home" --passphrase "$PASSPHRASE" --armor --export-secret-subkeys "$fpr" >"$keys/$1.secret.asc" || return 1
  gpg_in "$home" --armor --export "$fpr" >"$keys/$1.public.asc"
}
make_key main "$KEY_UID" && make_key other "$OTHER_UID" || { fail "fixture: no throwaway key"; finish; }
main_fpr="$(fingerprint "$keys/main")"
# The same key with a subkey that ends soon, as the public key would be when nobody renewed it.
gpg_in "$keys/main" --passphrase "$PASSPHRASE" --quick-set-expire "$main_fpr" "$SHORT_EXPIRY" '*' 2>/dev/null ||
  fail "fixture: cannot shorten the subkey"
gpg_in "$keys/main" --armor --export "$main_fpr" >"$keys/short.public.asc"
new_home "$keys/verify"
gpg_in "$keys/verify" --import "$keys/main.public.asc" 2>/dev/null
gpg_in "$keys/verify" --output "$keys/ring.gpg" --export "$main_fpr"

openssl genrsa -out "$keys/apk.pem" "$APK_KEY_BITS" 2>/dev/null &&
  openssl genrsa -out "$keys/apk-other.pem" "$APK_KEY_BITS" 2>/dev/null &&
  openssl pkey -in "$keys/apk.pem" -pubout -out "$keys/apk.pub" 2>/dev/null || { fail "fixture: no apk key"; finish; }
echo "not a key" >"$keys/apk-garbage.pem"

nfpm=""
case "$(uname -m)" in x86_64) nfpm_arch=x86_64 ;; *) nfpm_arch=arm64 ;; esac
nfpm_archive="$TOOLS_DIR/nfpm_${NFPM_VERSION}_Linux_${nfpm_arch}.tar.gz"
if [ -f "$nfpm_archive" ] && mkdir -p "$tmp/nfpm" && tar -xzf "$nfpm_archive" -C "$tmp/nfpm" nfpm; then
  nfpm="$tmp/nfpm/nfpm"
else
  incomplete "no nFPM $NFPM_VERSION in $TOOLS_DIR (packaging/fetch-linux-tools gets it), so the rpms are written by hand and nFPM's signing is not tried"
fi

# The stand-in builder says in $logs/builder what it was given, and refuses a sign key that nFPM 2.49.2 could not use.
cat >"$dist/packaging/build-linux-packages" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
die() { echo "stand-in builder: $*" >&2; exit 1; }
version="$1" out="$2"; shift 2
repo_key="" sign_key="" apk_key=""
while [ $# -gt 0 ]; do
  case "$1" in
    --repo-key) repo_key="$2"; shift 2 ;;
    --sign-key) sign_key="$2"; shift 2 ;;
    --apk-sign-key) apk_key="$2"; shift 2 ;;
    --tools|--repo-url) shift 2 ;;
    *) die "unknown option $1" ;;
  esac
done
echo "build $version" >>"$STUB_LOGS/builder"
[ -z "${PACKAGES_ALPINE_KEY:-}" ] || echo "PACKAGES_ALPINE_KEY" >>"$STUB_LOGS/inherited"
[ -z "$apk_key" ] || echo "apk-key-dir-mode $(stat -c %a "$(dirname "$apk_key")")" >>"$STUB_LOGS/builder"
[ -z "${BUILD_FAIL:-}" ] || die "stand-in failure"
[ ! -e "$out" ] || die "$out exists"
[ -f "$repo_key" ] && grep -q 'BEGIN PGP PUBLIC KEY' "$repo_key" || die "--repo-key is no public key"
! grep -q 'PRIVATE KEY' "$repo_key" || die "--repo-key is private"
[ -f "$sign_key" ] || die "no --sign-key"
echo "sign-key-dir-mode $(stat -c %a "$(dirname "$sign_key")")" >>"$STUB_LOGS/builder"
box="$(mktemp -d)"
trap 'gpgconf --homedir "$box/gnupg" --kill all >/dev/null 2>&1; rm -rf "${box:?}"' EXIT
mkdir -m 700 "$box/gnupg"
g() { "$REAL_GPG" --homedir "$box/gnupg" --batch --quiet --pinentry-mode loopback --passphrase '' "$@"; }
g --import "$sign_key" 2>/dev/null || die "--sign-key does not import"
g --with-colons --list-secret-keys | awk -F: '$1 == "sec" { exit $15 != "#" }' || die "--sign-key holds the primary"
echo x | g --detach-sign >/dev/null 2>&1 || die "--sign-key cannot sign without a passphrase"
plain="${version#v}"
export SOURCE_DATE_EPOCH
SOURCE_DATE_EPOCH="$(git -C "$(dirname "$0")/.." log -1 --format=%ct)"
mkdir -p "$out/latest"
for arch in amd64:x86_64 arm64:aarch64; do
  deb_arch="${arch%:*}" rpm_arch="${arch#*:}" root="$box/root"
  rm -rf "${box:?}/root"; mkdir -p "$root/DEBIAN" "$root/usr/share/doc/agent-kit"
  printf 'Package: agent-kit\nVersion: %s-1\nArchitecture: %s\nMaintainer: Test <test@example.invalid>\nDescription: test\n' \
    "$plain" "$deb_arch" >"$root/DEBIAN/control"
  echo "${MARK_DEB:-first} $version" >"$root/usr/share/doc/agent-kit/mark"
  find "$root" -exec touch -d "@$SOURCE_DATE_EPOCH" {} +
  dpkg-deb --root-owner-group -b "$root" "$out/agent-kit_$plain-1_$deb_arch.deb" >/dev/null
  cp "$out/agent-kit_$plain-1_$deb_arch.deb" "$out/latest/agent-kit_$deb_arch.deb"
  rpm="$out/agent-kit-$plain-1.$rpm_arch.rpm"
  echo "${MARK_RPM:-first} $version $rpm_arch" >"$box/mark"
  if [ -n "$NFPM" ]; then
    printf 'name: agent-kit\narch: %s\nversion: "%s"\nrelease: "1"\nmaintainer: Test <test@example.invalid>\ndescription: test\ncontents:\n  - src: %s\n    dst: /usr/share/doc/agent-kit/mark\nrpm:\n  buildhost: stand-in\n  signature:\n    key_file: %s\n' \
      "$deb_arch" "$plain" "$box/mark" "$sign_key" >"$box/nfpm.yaml"
    touch -d "@$SOURCE_DATE_EPOCH" "$box/mark"
    "$NFPM" package -f "$box/nfpm.yaml" -p rpm -t "$rpm" >"$box/nfpm.out" 2>&1 || die "nFPM: $(cat "$box/nfpm.out")"
  else
    GNUPG_BOX="$box/gnupg" python3 -I - "$rpm" "$plain" "$rpm_arch" "$box/mark" <<'PYTHON'
import os
import struct
import subprocess
import sys
import uuid

path, version, arch, mark = sys.argv[1:]
MAGIC = b"\x8e\xad\xe8\x01"


def header(entries):
    index, store = b"", b""
    for tag, kind, value in entries:
        count = len(value) if kind == 7 else 1
        index += struct.pack(">IIiI", tag, kind, len(store), count)
        store += value
    return MAGIC + bytes(4) + struct.pack(">II", len(entries), len(store)) + index + store


def signature(data):
    # A notation that is new each time: like a real signature, two builds never give the same one.
    return subprocess.run(
        [os.environ["REAL_GPG"], "--homedir", os.environ["GNUPG_BOX"], "--batch", "--pinentry-mode", "loopback",
         "--passphrase", "", "--sig-notation", "nonce@example.invalid=" + uuid.uuid4().hex, "--detach-sign"],
        input=data, capture_output=True, check=True).stdout


names = ((1000, "agent-kit"), (1001, version), (1002, "1"), (1022, arch))
main = header([(tag, 6, text.encode() + b"\0") for tag, text in names])
with open(mark, "rb") as handle:
    payload = handle.read()
sig = header([(268, 7, signature(main)), (1002, 7, signature(main + payload))])
lead = b"\xed\xab\xee\xdb\x03\x00".ljust(96, b"\0")
with open(path, "wb") as handle:
    handle.write(lead + sig + bytes(-len(sig) % 8) + main + payload)
PYTHON
  fi
  cp "$rpm" "$out/latest/agent-kit.$rpm_arch.rpm"
  # Unsigned without --apk-sign-key, as the real builder does it.
  apk="$out/agent-kit-$plain-r1.$rpm_arch.apk"
  echo "${MARK_APK:-first} $version $rpm_arch" >"$box/apk-mark"
  touch -d "@$SOURCE_DATE_EPOCH" "$box/apk-mark"
  if [ -n "$NFPM" ]; then
    {
      printf 'name: agent-kit\narch: %s\nversion: "%s"\nrelease: "1"\n' "$deb_arch" "$plain"
      printf 'maintainer: Test <test@example.invalid>\ndescription: test\nlicense: MIT\ndepends:\n  - bash\n'
      printf 'contents:\n  - src: %s\n    dst: /usr/share/doc/agent-kit/mark\n' "$box/apk-mark"
      [ -z "$apk_key" ] || printf 'apk:\n  signature:\n    key_file: %s\n    key_name: agent-kit\n' "$apk_key"
    } >"$box/nfpm-apk.yaml"
    "$NFPM" package -f "$box/nfpm-apk.yaml" -p apk -t "$apk" >"$box/nfpm.out" 2>&1 || die "nFPM: $(cat "$box/nfpm.out")"
  else
    python3 -I "$APK_LIB" make "$apk" "$plain" "$rpm_arch" "$box/apk-mark" ${apk_key:+"$apk_key"}
  fi
  cp "$apk" "$out/latest/agent-kit.$rpm_arch.apk"
done
STUB
printf '#!/bin/sh\necho "stand-in: no download"\n' >"$dist/packaging/fetch-linux-tools"
chmod +x "$dist/packaging/build-linux-packages" "$dist/packaging/fetch-linux-tools"
mkdir -p "$dist/packaging/linux"
cp "$keys/main.public.asc" "$dist/$REPO_KEY"
cp "$keys/apk.pub" "$dist/$APK_REPO_KEY"
git -C "$dist" add -A; gitc -C "$dist" commit -qm "stand-ins and the public key" || fail "fixture: no commit"

# --- stand-ins on PATH -------------------------------------------------------------------------------------------------
# createrepo_c: repodata with a list named by its hash, as the real one does.
cat >"$tmp/stubs/createrepo_c" <<'STUB'
#!/usr/bin/env bash
for dir; do :; done
mkdir -p "$dir/repodata"
list="$(cd "$dir" && for f in *.rpm; do [ ! -f "$f" ] || printf '<location href="%s"/>\n' "$f"; done)"
hash="$(sha256sum <<<"$list")"; name="repodata/${hash%% *}-primary.xml.gz"
gzip -9nc <<<"$list" >"$dir/$name"
printf '<repomd><data type="primary"><location href="%s"/></data></repomd>\n' "$name" >"$dir/repodata/repomd.xml"
STUB
# gpg: records its arguments, and can spoil what it just signed.
cat >"$tmp/stubs/gpg" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$STUB_LOGS/gpg-args"
"$REAL_GPG" "$@"; status=$?
out="" prev="" last=""
for arg; do [ "$prev" != --output ] && [ "$prev" != -o ] || out="$arg"; prev="$arg"; last="$arg"; done
case "${CORRUPT:-}:$out" in
  apt:*/InRelease) sed -i 's/^Suite: stable$/Suite: stablf/' "$out" ;;
  rpm:*/repomd.xml.asc) echo "<!-- changed -->" >>"$last" ;;
esac
exit "$status"
STUB
# check.py STORE [full]: no list names a file that is not there; with full, every hash in the lists is right too.
cat >"$tmp/check.py" <<'PYTHON'
import glob
import gzip
import hashlib
import json
import os
import re
import subprocess
import sys


def apk_read(command, path):
    return json.loads(subprocess.run([sys.executable, "-I", os.environ["APK_LIB"], command, path],
                                     capture_output=True, check=True).stdout)


def read(path):
    opener = gzip.open if path.endswith(".gz") else open
    with opener(path, "rb") as handle:
        return handle.read().decode("utf-8", "replace")


def digest(path):
    with open(path, "rb") as handle:
        return hashlib.sha256(handle.read()).hexdigest()


def problems(store, full):
    found = []

    def named(listing, base, name, want=None):
        path = os.path.join(base, name)
        if not os.path.isfile(path):
            found.append("%s names %s, which is not there" % (os.path.relpath(listing, store), name))
        elif full and want and digest(path) != want:
            found.append("%s has a wrong hash for %s" % (os.path.relpath(listing, store), name))

    apt = os.path.join(store, "apt")
    dist = os.path.join(apt, "dists/stable")
    for listing in (os.path.join(dist, "Release"), os.path.join(dist, "InRelease")):
        if os.path.isfile(listing):
            for want, name in re.findall(r"^ ([0-9a-f]{64}) +\d+ (\S+)$", read(listing), re.M):
                named(listing, dist, name, want)
                # apt asks for a list by its hash, so that copy has to be there for as long as InRelease names it.
                if listing.endswith("InRelease"):
                    named(listing, dist, "%s/by-hash/SHA256/%s" % (os.path.dirname(name), want), want)
    for listing in glob.glob(os.path.join(dist, "main/*/Packages*")):
        for stanza in read(listing).split("\n\n"):
            name = re.search(r"^Filename: (.+)$", stanza, re.M)
            if name:
                want = re.search(r"^SHA256: (.+)$", stanza, re.M)
                named(listing, apt, name.group(1), want and want.group(1))
    for repomd in glob.glob(os.path.join(store, "rpm/*/repodata/repomd.xml")):
        base = os.path.dirname(os.path.dirname(repomd))
        for href in re.findall(r'href="([^"]+)"', read(repomd)):
            named(repomd, base, href)
            if os.path.isfile(os.path.join(base, href)):
                for rpm in re.findall(r'href="([^"]+)"', read(os.path.join(base, href))):
                    named(repomd, base, rpm)
    for listing in glob.glob(os.path.join(store, "apk/stable/*/APKINDEX.tar.gz")):
        for record in apk_read("index", listing)["records"]:
            name = "%s-%s.apk" % (record["P"], record["V"])
            path = os.path.join(os.path.dirname(listing), name)
            named(listing, os.path.dirname(listing), name)
            if full and os.path.isfile(path):
                info = apk_read("info", path)
                if (record["C"], record["S"]) != (info["checksum"], str(info["size"])):
                    found.append("%s has a wrong checksum or size for %s" % (os.path.relpath(listing, store), name))
    return found


if __name__ == "__main__":
    print("\n".join(problems(sys.argv[1], sys.argv[2:] == ["full"])), end="")
PYTHON
# aws: the store is a folder; what each object was given at upload is kept beside it. FAIL_AT_WRITE=N: the Nth change
# and every call after it fail. FAIL_ONCE_AT=N: the Nth change fails, and only that one. FAIL_READS: every read fails. FAIL_GET: listing works, downloads fail.
cat >"$tmp/stubs/aws" <<'PYTHON'
#!/usr/bin/env python3
import fnmatch
import hashlib
import json
import os
import shutil
import sys

sys.dont_write_bytecode = True
STORE, LOGS, BUCKET = os.environ["STORE"], os.environ["STUB_LOGS"], os.environ["FAKE_BUCKET"]
META = STORE + ".meta"
sys.path.insert(0, os.path.dirname(STORE))
import check  # noqa: E402

argv = sys.argv[1:]


def log(name, text):
    with open(os.path.join(LOGS, name), "a") as handle:
        handle.write(text + "\n")


def die(message, code=255):
    sys.stderr.write(message + "\n")
    sys.exit(code)


log("aws-args", " ".join(argv))
if os.environ.get("AWS_ACCESS_KEY_ID") != os.environ["FAKE_KEY_ID"] or os.environ.get("AWS_SECRET_ACCESS_KEY") != os.environ["FAKE_SECRET"]:
    die("An error occurred (InvalidAccessKeyId): the credentials are not in the environment")

FLAGS = {"--recursive", "--delete", "--quiet", "--only-show-errors", "--no-progress", "--no-cli-pager", "--exact-timestamps", "--size-only"}
options, words, filters = {}, [], []
position = 0
while position < len(argv):
    word = argv[position]
    if word.startswith("--"):
        name, eq, value = word.partition("=")
        if name not in FLAGS and not eq:
            position += 1
            value = argv[position]
        if name in ("--exclude", "--include"):
            filters.append((name == "--include", value))
        options[name] = value
    else:
        words.append(word)
    position += 1

if options.get("--endpoint-url") != os.environ["FAKE_ENDPOINT"]:
    die("Could not connect: --endpoint-url is not the R2 endpoint")
if (options.get("--region") or os.environ.get("AWS_REGION") or os.environ.get("AWS_DEFAULT_REGION")) != "auto":
    die("InvalidRegionName: the region is not auto")


def broken():
    return os.path.exists(os.path.join(LOGS, "broken"))


def reading(download=False):
    if broken() or os.environ.get("FAIL_READS") or (download and os.environ.get("FAIL_GET")):
        die("fatal error: An error occurred (InternalError): stand-in failure", 1)


def path_of(key):
    return os.path.join(STORE, key)


def keys(prefix=""):
    found = []
    for base, _, files in os.walk(STORE):
        found += [os.path.relpath(os.path.join(base, name), STORE) for name in files]
    return sorted(key for key in found if key.startswith(prefix))


def meta(key):
    try:
        with open(os.path.join(META, key)) as handle:
            return json.load(handle)
    except FileNotFoundError:
        return {}


def change(kind, key, source=None, data=None, given=None):
    count_file = os.path.join(LOGS, "count")
    count = 1
    if os.path.exists(count_file):
        with open(count_file) as handle:
            count += int(handle.read())
    with open(count_file, "w") as handle:
        handle.write(str(count))
    if broken() or count == int(os.environ.get("FAIL_AT_WRITE") or 0):
        open(os.path.join(LOGS, "broken"), "w").close()
        die("upload failed: An error occurred (InternalError): stand-in failure", 1)
    first = int(os.environ.get("FAIL_ONCE_AT") or 0)
    if first and first <= count < first + int(os.environ.get("FAIL_TIMES") or 1):
        log("failed-once", key)
        die("upload failed: An error occurred (InternalError): stand-in failure", 1)
    target = path_of(key)
    if kind == "delete":
        if os.path.isfile(target):
            os.remove(target)
    else:
        os.makedirs(os.path.dirname(target), exist_ok=True)
        if data is None:
            shutil.copyfile(source, target)
        else:
            with open(target, "wb") as handle:
                handle.write(data)
        os.makedirs(os.path.dirname(os.path.join(META, key)), exist_ok=True)
        with open(os.path.join(META, key), "w") as handle:
            json.dump(given or {}, handle)
    log("writes", "%s\t%s" % (kind, key))
    for problem in check.problems(STORE, False):
        log("violations", "after %s %s: %s" % (kind, key, problem))


def split(url):
    bucket, _, key = url[len("s3://"):].partition("/")
    if bucket != BUCKET:
        die("An error occurred (NoSuchBucket): " + bucket, 254)
    return key


def given():
    return {name: options[flag] for name, flag in (("CacheControl", "--cache-control"), ("ContentType", "--content-type")) if flag in options}


def wanted(name):
    keep = True
    for include, pattern in filters:
        if fnmatch.fnmatch(name, pattern):
            keep = include
    return keep


def transfer(source, target):
    remote_source, remote_target = source.startswith("s3://"), target.startswith("s3://")
    if remote_source:
        key = split(source)
        reading(download=not remote_target)
        if not os.path.isfile(path_of(key)):
            die("fatal error: An error occurred (404) when calling the HeadObject operation: Key does not exist", 1)
    if remote_target:
        key_to = split(target)
        if not key_to or key_to.endswith("/"):
            key_to += os.path.basename(source)
        if remote_source:
            change("put", key_to, source=path_of(split(source)), given={**meta(split(source)), **given()})
        elif source == "-":
            change("put", key_to, data=sys.stdin.buffer.read(), given=given())
        else:
            change("put", key_to, source=source, given=given())
    elif target == "-":
        with open(path_of(split(source)), "rb") as handle:
            sys.stdout.buffer.write(handle.read())
    else:
        if target.endswith("/") or os.path.isdir(target):
            target = os.path.join(target, os.path.basename(source))
        os.makedirs(os.path.dirname(target) or ".", exist_ok=True)
        shutil.copyfile(path_of(split(source)), target)


def tree(source, target, sync):
    def side(root):
        if root.startswith("s3://"):
            prefix = split(root)
            prefix += "/" if prefix and not prefix.endswith("/") else ""
            return {key[len(prefix):]: path_of(key) for key in keys(prefix)}, root.rstrip("/") + "/"
        found = {}
        for base, _, files in os.walk(root):
            for name in files:
                found[os.path.relpath(os.path.join(base, name), root)] = os.path.join(base, name)
        return found, root.rstrip("/") + "/"

    if source.startswith("s3://"):
        reading()
    have, from_root = side(source)
    there, to_root = side(target)
    for name in sorted(have):
        if not wanted(name):
            continue
        old = there.get(name)
        if sync and old and os.path.getsize(old) == os.path.getsize(have[name]) and os.path.getmtime(old) >= os.path.getmtime(have[name]):
            continue
        transfer(from_root + name, to_root + name)
    if sync and "--delete" in options:
        for name in sorted(there):
            if name not in have and wanted(name):
                if target.startswith("s3://"):
                    change("delete", split(to_root + name))
                else:
                    os.remove(there[name])


def missing(operation):
    die("An error occurred (404) when calling the %s operation: Not Found" % operation, 254)


def answer(data):
    query = options.get("--query")
    value = data
    for part in query.split(".") if query else ():
        many = part.endswith("[]")
        name = part[:-2] if many else part
        if "[" in name or "(" in name:
            die("the stand-in aws knows only plain --query paths such as Contents[].Key, not " + query)
        value = [item.get(name) for item in value] if isinstance(value, list) else (value or {}).get(name)
    if options.get("--output") == "text":
        if isinstance(value, list):
            print("\t".join(str(item) for item in value))
        else:
            print("None" if value is None else value)
    else:
        print(json.dumps(value))


def s3api(operation):
    key = options.get("--key", "")
    if options.get("--bucket") != BUCKET:
        die("An error occurred (NoSuchBucket)", 254)
    if operation == "put-object":
        data = b""
        if "--body" in options:
            with open(options["--body"], "rb") as handle:
                data = handle.read()
        change("put", key, data=data, given=given())
    elif operation in ("head-object", "get-object"):
        reading(download=operation == "get-object")
        if not os.path.isfile(path_of(key)):
            missing("HeadObject" if operation == "head-object" else "GetObject (NoSuchKey)")
        if operation == "get-object":
            shutil.copyfile(path_of(key), words[2])
        with open(path_of(key), "rb") as handle:
            body = handle.read()
        answer({"ContentLength": len(body), "ETag": '"%s"' % hashlib.md5(body).hexdigest(), "Metadata": {}, **meta(key)})
    elif operation in ("list-objects-v2", "list-objects"):
        reading()
        found = [{"Key": name, "Size": os.path.getsize(path_of(name))} for name in keys(options.get("--prefix", ""))]
        answer({"Contents": found} if found else {})
    elif operation == "delete-object":
        change("delete", key)
    elif operation == "delete-objects":
        spec = options["--delete"]
        if spec.startswith("file://"):
            with open(spec[len("file://"):]) as handle:
                spec = handle.read()
        for item in json.loads(spec)["Objects"]:
            change("delete", item["Key"])
    elif operation == "copy-object":
        source = options["--copy-source"].lstrip("/").partition("/")[2]
        if not os.path.isfile(path_of(source)):
            missing("CopyObject")
        kept = given() if options.get("--metadata-directive") == "REPLACE" else meta(source)
        change("put", key, source=path_of(source), given=kept)
    else:
        die("the stand-in aws does not know s3api " + operation)


if broken():
    die("fatal error: Could not connect to the endpoint (stand-in failure)", 1)
service, operation = words[0], words[1]
if service == "s3api":
    s3api(operation)
elif service == "s3" and operation in ("cp", "mv"):
    if "--recursive" in options:
        tree(words[2], words[3], False)
    else:
        transfer(words[2], words[3])
    if operation == "mv":
        change("delete", split(words[2])) if words[2].startswith("s3://") else os.remove(words[2])
elif service == "s3" and operation == "sync":
    tree(words[2], words[3], True)
elif service == "s3" and operation == "rm":
    prefix = split(words[2])
    if "--recursive" in options:
        for name in keys(prefix.rstrip("/") + "/" if prefix else ""):
            if wanted(name):
                change("delete", name)
    else:
        change("delete", prefix)
elif service == "s3" and operation == "ls":
    reading()
    prefix = split(words[2])
    found = keys(prefix)
    if "--recursive" in options:
        for name in found:
            print("2026-01-01 00:00:00 %10d %s" % (os.path.getsize(path_of(name)), name))
    else:
        base = prefix[:prefix.rfind("/") + 1]
        for name in sorted({key[len(base):].partition("/")[0] + ("/" if "/" in key[len(base):] else "") for key in found}):
            print("%30s %s" % ("PRE", name) if name.endswith("/") else "2026-01-01 00:00:00 %10d %s" % (os.path.getsize(path_of(base + name)), name))
    if not found and prefix:
        sys.exit(1)
else:
    die("the stand-in aws does not know %s %s" % (service, operation))
PYTHON
chmod +x "$tmp/stubs/aws" "$tmp/stubs/createrepo_c" "$tmp/stubs/gpg"
# The publisher's sleep: it only writes down how long it would have been.
mkdir -p "$tmp/no-sleep"
printf '#!/bin/sh\necho "$1" >>"$STUB_LOGS/pauses"\n' >"$tmp/no-sleep/sleep"
chmod +x "$tmp/no-sleep/sleep"
export STORE="$store" STUB_LOGS="$logs" REAL_GPG="$real_gpg" NFPM="$nfpm" APK_LIB
export FAKE_BUCKET="$BUCKET" FAKE_ENDPOINT="$ENDPOINT" FAKE_KEY_ID="$KEY_ID" FAKE_SECRET="$SECRET"

# --- running the publisher ---------------------------------------------------------------------------------------------
: >"$logs/output"
# publish ARGS...: with the environment of the GitHub environment; sets $out and $status. The logs are of this run.
# Words in $without name variables to leave out; SIGNING_KEY, SIGNING_PASS and ALPINE_KEY replace the good ones.
publish() {
  local var settings=()
  rm -f "${logs:?}/writes" "${logs:?}/failed-once" "${logs:?}/count" "${logs:?}/broken" "${logs:?}/violations" "${logs:?}/builder" \
    "${logs:?}/pauses"
  : >"$logs/writes"
  settings=(
    "PATH=$tmp/no-sleep:$PATH"
    "PACKAGES_SIGNING_KEY=$(cat "${SIGNING_KEY:-$keys/main.secret.asc}")"
    "PACKAGES_SIGNING_PASSPHRASE=${SIGNING_PASS:-$PASSPHRASE}"
    "PACKAGES_ALPINE_KEY=$(cat "${ALPINE_KEY:-$keys/apk.pem}")"
    "R2_ACCESS_KEY_ID=$KEY_ID" "R2_SECRET_ACCESS_KEY=$SECRET" "R2_ENDPOINT=$ENDPOINT" "R2_BUCKET=$BUCKET"
  )
  for var in "${!settings[@]}"; do
    case " ${without:-} " in *" ${settings[var]%%=*} "*) unset "settings[var]" ;; esac
  done
  out="$(cd "$dist" && TMPDIR="$scratch" run_bounded env "${settings[@]}" "$PUBLISHER" "$@" </dev/null 2>&1)"; status=$?
  printf '%s\n' "$out" >>"$logs/output"
  [ ! -s "$logs/violations" ] || fail "$*: a list named a missing file: $(head -n "$SHOWN_LINES" "$logs/violations")"
  left="$(find "$scratch" -mindepth 1 2>/dev/null)"
  [ -z "$left" ] || { fail "$*: left in the temp folder: $(head -n "$SHOWN_LINES" <<<"$left")"; rm -rf "${scratch:?}"; mkdir -p "$scratch"; }
}
must_publish() { publish "$@"; [ "$status" -eq 0 ] || fail "$*: expected exit 0, got $status: $out"; }
release() { git -C "$dist" tag -f "$1" >/dev/null 2>&1; must_publish "$1" "$tmp/work/$1"; }
# tree DIR: each file under DIR with its hash. metadata: without the packages and the undo copy.
tree() { [ ! -d "$1" ] || (cd "$1" && find . -type f -exec sha256sum {} + | sed 's| \./| |' | LC_ALL=C sort -k2); }
metadata() { tree "$1" | grep -vE '\.(deb|rpm|apk)$| undo/'; }
# own SNAPSHOT: its metadata, without the lists that were only kept for the undo before it, which none of its own name.
own() {
  local line name
  metadata "$1" | while IFS= read -r line; do
    name="${line##* }"
    case "$name" in
      */by-hash/*) grep -qF -- "${name##*/}" "$1/$DIST/Release" || continue ;;
      */repodata/*.gz) grep -qF -- "${name##*/}" "$1/${name%/*}/repomd.xml" || continue ;;
    esac
    echo "$line"
  done
}
# restored LABEL SNAPSHOT: every list and signature of that snapshot's publish is back as it was.
restored() {
  local now lost
  now="$(tree "$store")"
  lost="$(own "$2" | while IFS= read -r line; do grep -qxF -- "$line" <<<"$now" || echo "${line##* }"; done)"
  [ -z "$lost" ] || fail "$1: not as before: $(tr '\n' ' ' <<<"$lost")"
}
keep() { rm -rf "${tmp:?}/$1" "${tmp:?}/$1.meta"; cp -a "$store" "$tmp/$1"; cp -a "$store.meta" "$tmp/$1.meta"; }
back_to() { rm -rf "${store:?}" "${store:?}.meta"; cp -a "$tmp/$1" "$store"; cp -a "$tmp/$1.meta" "$store.meta"; }
has_version() { [ -f "$store/$POOL/agent-kit_$1-1_amd64.deb" ] && [ -f "$store/$POOL/agent-kit_$1-1_arm64.deb" ] &&
  [ -f "$store/rpm/x86_64/agent-kit-$1-1.x86_64.rpm" ] && [ -f "$store/rpm/aarch64/agent-kit-$1-1.aarch64.rpm" ]; }
lists_version() { grep -qxF "Version: $1-1" "$store/$DIST/main/binary-amd64/Packages" 2>/dev/null; }
has_apk() { [ -f "$store/$APK_DIR/x86_64/agent-kit-$1-r1.apk" ] && [ -f "$store/$APK_DIR/aarch64/agent-kit-$1-r1.apk" ]; }
lists_apk() {
  local arch
  for arch in x86_64 aarch64; do
    python3 -I "$APK_LIB" index "$store/$APK_DIR/$arch/APKINDEX.tar.gz" 2>/dev/null |
      jq -e --arg v "$1-r1" 'any(.records[]; .V == $v)' >/dev/null || return 1
  done
}
# apk_site LABEL: the published key is the committed one, and each index verifies with it.
apk_site() {
  local arch digest dir="$tmp/apk-sig"
  cmp -s "$store/$APK_PUBLIC" "$dist/$APK_REPO_KEY" || fail "$1: $APK_PUBLIC is not the key of the commit"
  for arch in x86_64 aarch64; do
    rm -rf "${tmp:?}/apk-sig"; mkdir -p "$dir"
    digest="$(python3 -I "$APK_LIB" signature "$store/$APK_DIR/$arch/APKINDEX.tar.gz" "$dir" 2>/dev/null)" &&
      openssl dgst "-$digest" -verify "$keys/apk.pub" -signature "$dir/sig" "$dir/data" >/dev/null 2>&1 ||
      fail "$1: APKINDEX of $arch does not verify"
  done
}

# signed_site LABEL: every list is right, and every signature verifies with the key of the repository.
signed_site() {
  local bad arch sig data
  bad="$(python3 -I "$tmp/check.py" "$store" full)"
  [ -z "$bad" ] || fail "$1: $bad"
  gpgv --keyring "$keys/ring.gpg" "$store/$DIST/InRelease" >/dev/null 2>&1 || fail "$1: InRelease does not verify"
  gpgv --keyring "$keys/ring.gpg" "$store/$DIST/Release.gpg" "$store/$DIST/Release" >/dev/null 2>&1 ||
    fail "$1: Release.gpg does not verify"
  for arch in x86_64 aarch64; do
    data="$store/rpm/$arch/repodata/repomd.xml" sig="$store/rpm/$arch/repodata/repomd.xml.asc"
    gpgv --keyring "$keys/ring.gpg" "$sig" "$data" >/dev/null 2>&1 || fail "$1: repomd.xml.asc of $arch does not verify"
  done
  apk_site "$1"
  manifest_site "$1"
}
# manifest_site LABEL: the manifest is signed, and its hashes are those of the packages in the store.
manifest_site() {
  gpgv --keyring "$keys/ring.gpg" "$store/$MANIFEST.asc" "$store/$MANIFEST" >/dev/null 2>&1 ||
    fail "$1: $MANIFEST.asc does not verify"
  (cd "$store" && sha256sum --strict --status -c "$MANIFEST") 2>/dev/null ||
    fail "$1: $MANIFEST does not hold the hashes of the packages"
  [ ! -e "$store/$NEXT_SIGNATURE" ] || fail "$1: $NEXT_SIGNATURE was left behind"
}
# upload_order LABEL: packages, then the lists, then the signatures and InRelease; package files go away last.
upload_order() {
  local bad
  bad="$(awk -F'\t' '
    { key = $2; kind = "" }
    key ~ /^undo\/metadata/ { if ($1 == "put") { undo = NR }; next }
    key ~ /^undo\// { next }
    key ~ /\.(deb|rpm|apk)$/ { if ($1 == "delete") { if (!drop) drop = NR; next }; kind = "package" }
    key ~ /(^|\/)APKINDEX\.tar\.gz$/ { if ($1 == "put") { if (!apkindex) apkindex = NR; lastapk = NR }; next }
    key ~ /(^|\/)(InRelease|Release\.gpg|repomd\.xml|repomd\.xml\.asc)$/ { kind = "entry" }
    key ~ /(^|\/)(Release|Packages|Packages\.gz)$/ || (key ~ /\/repodata\// && kind == "") { kind = "list" }
    $1 != "put" || kind == "" { next }
    kind == "package" { package = NR }
    kind == "list" { if (!list) list = NR; lastlist = NR }
    kind == "entry" { if (!entry) entry = NR; lastentry = NR; if (key ~ /InRelease$/) inrelease = NR }
    END {
      if (!list || !entry || !inrelease) print "lists, signatures or InRelease were not uploaded"
      if (package > list) print "a package file was uploaded after a list"
      if (lastlist > entry) print "a list was uploaded after a signature or entry point"
      if (inrelease != lastentry) print "InRelease was not the last of them"
      if (undo > list) print "the undo copy was written after a list was replaced"
      if (drop && drop < lastentry) print "a package file was deleted before the new metadata was up"
      if (!apkindex) print "no APKINDEX was uploaded"
      else if (package > apkindex) print "a package file was uploaded after an APKINDEX"
      if (drop && drop < lastapk) print "a package file was deleted before the new APKINDEX was up"
    }' "$logs/writes")"
  [ -z "$bad" ] || fail "$1: $(tr '\n' ';' <<<"$bad") writes: $(tr '\n\t' '; ' <"$logs/writes")"
}

# --- refusals: nothing is built, written or uploaded -------------------------------------------------------------------
# refused LABEL NEEDLE ARGS...: fails by its own choice, says NEEDLE (a pattern), and the store is as it was.
refused() {
  local label="$1" needle="$2" before; shift "$REFUSED_ARGS"
  before="$(tree "$store")"
  publish "$@"
  [ "$status" -ne 0 ] || fail "$label: accepted: $out"
  [ "$status" -lt "$EXIT_NOT_RUNNABLE" ] || fail "$label: the publisher did not run to its own refusal (exit $status): $out"
  grep -qiE -- "$needle" <<<"$out" || fail "$label: the message lacks '$needle': $out"
  [ ! -s "$logs/writes" ] && [ "$before" = "$(tree "$store")" ] || fail "$label: the store was changed"
}
mkdir -p "$store.meta" "$tmp/work"
for version in v0.0.1-rc1 0.0.1 v0.0 v0.0.1.2 latest; do
  refused "version $version" "${version//./\\.}" "$version" "$tmp/work/refused"
  [ ! -s "$logs/builder" ] || fail "version $version: the builder was started"
done
for var in "${SECRET_VARS[@]}" "${PLAIN_VARS[@]}"; do
  without="$var" refused "no $var" "$var" v0.0.1 "$tmp/work/refused"
done
SIGNING_KEY="$keys/other.secret.asc" refused "a signing key of another public key" 'key' v0.0.1 "$tmp/work/refused"
SIGNING_PASS="$WRONG_PASSPHRASE" refused "a wrong passphrase" 'passphrase|key' v0.0.1 "$tmp/work/refused"
ALPINE_KEY="$keys/apk-other.pem" refused "an apk key of another public key" 'PACKAGES_ALPINE_KEY|agent-kit\.rsa' \
  v0.0.1 "$tmp/work/refused"
[ ! -s "$logs/builder" ] || fail "an apk key of another public key: the builder was started"
ALPINE_KEY="$keys/apk-garbage.pem" refused "an apk key that is none" 'PACKAGES_ALPINE_KEY' v0.0.1 "$tmp/work/refused"
git -C "$dist" rm -q "$APK_REPO_KEY"; gitc -C "$dist" commit -qm "no apk public key"
refused "no apk public key in the commit" 'agent-kit\.rsa\.pub' v0.0.1 "$tmp/work/refused"
cp "$keys/apk.pub" "$dist/$APK_REPO_KEY"
git -C "$dist" add "$APK_REPO_KEY"; gitc -C "$dist" commit -qm "the apk public key again"
good_commit="$(git -C "$dist" rev-parse HEAD)"
cp "$keys/short.public.asc" "$dist/$REPO_KEY"
gitc -C "$dist" commit -qam "a key that ends soon"
refused "a subkey with less than 90 days" "expir|renew|$MIN_DAYS days" v0.0.1 "$tmp/work/refused"
git -C "$dist" rm -q "$REPO_KEY"; gitc -C "$dist" commit -qm "no public key"
refused "no public key in the commit" 'agent-kit-packages\.asc' v0.0.1 "$tmp/work/refused"
cp "$keys/main.public.asc" "$dist/$REPO_KEY"
refused "a public key that is not committed" 'agent-kit-packages\.asc|uncommitted' v0.0.1 "$tmp/work/refused"
git -C "$dist" reset -q --hard "$good_commit"
BUILD_FAIL=1 refused "the build fails" . v0.0.1 "$tmp/work/refused"

# --- the first publish -------------------------------------------------------------------------------------------------
release v0.0.1
[ -f "$store/$DIST/InRelease" ] || { fail "the first publish made no site; the rest needs one"; finish; }
has_version 0.0.1 || fail "first publish: not all four packages are in the store: $(tree "$store")"
signed_site "first publish"
upload_order "first publish"
has_apk 0.0.1 || fail "first publish: the apks are not in the store: $(tree "$store")"
lists_apk 0.0.1 || fail "first publish: APKINDEX does not list the version"
contains "the apk key's folder is private" "apk-key-dir-mode $PRIVATE_DIR_MODE" "$(cat "$logs/builder")"
[ ! -s "$logs/inherited" ] || fail "the package builder inherits $(head -n 1 "$logs/inherited")"
contains "first publish: the builder got the version" "build v0.0.1" "$(cat "$logs/builder")"
contains "the signing key's folder is private" "sign-key-dir-mode $PRIVATE_DIR_MODE" "$(cat "$logs/builder")"
[ -f "$store/$PUBLIC_KEY" ] || fail "first publish: no $PUBLIC_KEY in the store"
while IFS=$'\t' read -r kind key_name; do
  [ "$kind" = put ] || continue
  case "$key_name" in undo/*) ;; *) contains "a line for each uploaded path" "$key_name" "$out" ;; esac
done <"$logs/writes"
want_files="$(printf '%s\n' agent-kit-0.0.1-1.aarch64.rpm agent-kit-0.0.1-1.x86_64.rpm agent-kit.aarch64.rpm agent-kit.x86_64.rpm \
  agent-kit_0.0.1-1_amd64.deb agent-kit_0.0.1-1_arm64.deb agent-kit_amd64.deb agent-kit_arm64.deb \
  agent-kit-0.0.1-r1.aarch64.apk agent-kit-0.0.1-r1.x86_64.apk agent-kit.aarch64.apk agent-kit.x86_64.apk |
  LC_ALL=C sort)"
have_files="$(cd "$tmp/work/v0.0.1/release" 2>/dev/null && find . -type f | sed 's|^\./||' | LC_ALL=C sort)"
[ "$want_files" = "$have_files" ] || fail "WORK_DIR/release holds: $(tr '\n' ' ' <<<"$have_files")"
# released DIR VERSION: the files for the GitHub release are the published ones, byte for byte.
released() {
  local pair named plain dir
  for pair in "agent-kit_$2-1_amd64.deb:agent-kit_amd64.deb:$POOL" "agent-kit_$2-1_arm64.deb:agent-kit_arm64.deb:$POOL" \
    "agent-kit-$2-1.x86_64.rpm:agent-kit.x86_64.rpm:rpm/x86_64" "agent-kit-$2-1.aarch64.rpm:agent-kit.aarch64.rpm:rpm/aarch64"; do
    IFS=: read -r named plain dir <<<"$pair"
    cmp -s "$1/release/$named" "$store/$dir/$named" || fail "release/$named differs from the published file"
    cmp -s "$1/release/$plain" "$store/$dir/$named" || fail "release/$plain differs from the published file"
  done
  for dir in x86_64 aarch64; do
    for named in "agent-kit-$2-r1.$dir.apk" "agent-kit.$dir.apk"; do
      cmp -s "$1/release/$named" "$store/$APK_DIR/$dir/agent-kit-$2-r1.apk" ||
        fail "release/$named differs from the published file"
    done
  done
}
released "$tmp/work/v0.0.1" 0.0.1
keep first
cp "$logs/writes" "$tmp/first.writes"

before="$(tree "$store")"
publish --undo "$tmp/work/undo"
[ "$before" = "$(tree "$store")" ] || fail "undo after the first publish changed the store"
grep -qiE 'undo|nothing' <<<"$out" || fail "undo after the first publish does not say that there is nothing to undo: $out"

# --- nothing is uploaded that does not verify, and a store that cannot be read is not an empty one ----------------------
git -C "$dist" tag -f v0.0.2 >/dev/null 2>&1
CORRUPT=apt refused "an InRelease that does not verify" . v0.0.2 "$tmp/work/bad-apt"
CORRUPT=rpm refused "a repomd.xml that does not verify" . v0.0.2 "$tmp/work/bad-rpm"
FAIL_READS=1 refused "the store cannot be read" . v0.0.2 "$tmp/work/bad-read"
FAIL_GET=1 refused "the store's files cannot be fetched" . v0.0.2 "$tmp/work/bad-get"

# --- only what this publisher made is signed again ----------------------------------------------------------------------
# refused_early LABEL NEEDLE: the publish of v0.0.2 over a tampered store stops before the builder runs.
refused_early() {
  refused "$1" "$2" v0.0.2 "$tmp/work/tampered"
  [ ! -s "$logs/builder" ] || fail "$1: the builder was started"
  back_to first
}
sign_manifest() {
  rm -f "${store:?}/$MANIFEST.asc"
  gpg_in "$keys/${1:-main}" --passphrase "$PASSPHRASE" --armor --output "$store/$MANIFEST.asc" --detach-sign "$store/$MANIFEST"
}
old_deb="$POOL/agent-kit_0.0.1-1_amd64.deb" old_rpm=rpm/x86_64/agent-kit-0.0.1-1.x86_64.rpm
old_apk="$APK_DIR/x86_64/agent-kit-0.0.1-r1.apk"
for file in "$old_deb" "$old_rpm" "$old_apk"; do
  foreign="${file/0.0.1/0.0.9}"
  echo changed >>"$store/$file"
  refused_early "changed bytes of $file" "$file"
  # A foreign package that the manifest names, which only the key holder can do.
  cp "$store/$file" "$store/$foreign"
  (cd "$store" && sha256sum "$foreign") >>"$store/$MANIFEST"
  refused_early "a foreign ${file##*.} added to the manifest" "$MANIFEST"
  # One that no manifest names is neither signed nor kept.
  cp "$store/$file" "$store/$foreign"
  must_publish v0.0.2 "$tmp/work/foreign"
  signed_site "a foreign ${file##*.} in the store"
  [ ! -e "$store/$foreign" ] || fail "a foreign ${file##*.} is still in the store"
  ! grep -qF -- "${foreign##*/}" "$store/$MANIFEST" || fail "the manifest names a foreign ${file##*.}"
  back_to first
done
rm "$store/$old_deb"
refused_early "a package the manifest names is gone" "$old_deb"
echo >>"$store/$MANIFEST"
refused_early "the manifest was changed" "$MANIFEST"
sign_manifest other
refused_early "the manifest is signed with another key" "$MANIFEST\.asc"
rm "$store/$MANIFEST.asc"
refused_early "the signature of the manifest is missing" "$MANIFEST\.asc"
rm "$store/$MANIFEST"
refused_early "the manifest is missing" "$MANIFEST"
rm "$store/$MANIFEST" "$store/$MANIFEST.asc"
find "$store/apt" "$store/rpm" "$store/apk" -type f ! -name '*.deb' -delete
refused_early "packages only, and no manifest" "$MANIFEST"
for path in apt/../../apk.pub "$POOL/../../../../../../apk.pub" "$DIST/Release" rpm/x86_64/agent-kit-0.0.1-1.aarch64.rpm; do
  printf '%064d  %s\n' 0 "$path" >>"$store/$MANIFEST"
  sign_manifest
  refused_early "a signed manifest that names $path" "${path//./\\.}"
done
echo changed >>"$store/$CURRENT"
refused "the copy of the live metadata was changed" "$CURRENT" v0.0.2 "$tmp/work/tampered"
back_to first

# A first publish that stops is finished by the same command: at each write around the manifest, at the first and the
# last package, at the first entry point, at the copy of the metadata, and at the last write.
empty_store() { rm -rf "${store:?}" "${store:?}.meta"; mkdir -p "$store" "$store.meta"; }
written() { grep -nE -- "$1" "$tmp/first.writes" | cut -d: -f1; }
points="$( { written "$MANIFEST|$NEXT_SIGNATURE|undo/publishing|$CURRENT"
  written '\.(deb|rpm|apk)$' | sed -n '1p;$p'; written 'InRelease$'; grep -c . "$tmp/first.writes"; } | sort -un)"
for n in $points; do
  empty_store
  FAIL_AT_WRITE="$n" publish v0.0.1 "$tmp/work/first-fail"
  [ "$status" -ne 0 ] || fail "first publish, a failure at write $n: the publisher said it succeeded"
  must_publish v0.0.1 "$tmp/work/first-fail"
  signed_site "first publish again after write $n"
done
back_to first

# --- a package file that is there with other contents -------------------------------------------------------------------
MARK_DEB=second refused "a published deb with other contents" 'agent-kit_0\.0\.1-1_|contents' v0.0.1 "$tmp/work/other-deb"
MARK_RPM=second refused "a published rpm with other contents" 'agent-kit-0\.0\.1-1|contents' v0.0.1 "$tmp/work/other-rpm"
MARK_APK=second refused "a published apk with other contents" 'agent-kit-0\.0\.1-r1|contents' v0.0.1 "$tmp/work/other-apk"
mkdir -p "$store/$APK_DIR/aarch64"; echo "something else" >"$store/$APK_DIR/aarch64/agent-kit-0.0.2-r1.apk"
refused "a file at a new apk's path that no list names" 'agent-kit-0\.0\.2-r1|contents' v0.0.2 "$tmp/work/planted-apk"
back_to first
echo "something else" >"$store/$POOL/agent-kit_0.0.2-1_arm64.deb"
refused "a file at a new version's path that no list names" 'agent-kit_0\.0\.2-1_arm64|contents' v0.0.2 "$tmp/work/planted"
back_to first

# --- a second publish and its undo -------------------------------------------------------------------------------------
release v0.0.2
has_version 0.0.1 && has_version 0.0.2 || fail "second publish: a version is missing: $(tree "$store")"
lists_version 0.0.2 && lists_version 0.0.1 || fail "second publish: Packages does not list both versions"
has_apk 0.0.1 && has_apk 0.0.2 || fail "second publish: an apk version is missing"
lists_apk 0.0.2 && lists_apk 0.0.1 || fail "second publish: APKINDEX does not list both versions"
signed_site "second publish"
upload_order "second publish"
cp "$logs/writes" "$tmp/second.writes"
while read -r hash name; do
  case "$name" in *.deb|*.rpm|*.apk) [ "$(sha256sum <"$store/$name" 2>/dev/null)" = "$hash  -" ] || fail "second publish: $name changed" ;; esac
done < <(tree "$tmp/first")
# cache LABEL: packages are kept for good, everything else is asked for again.
cache() {
  local name want have
  while read -r _ name; do
    case "$name" in *.deb|*.rpm|*.apk) want="$IMMUTABLE" ;; *) want="$REVALIDATE" ;; esac
    have="$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1])).get("CacheControl",""))' "$store.meta/$name" 2>/dev/null)"
    [ "$have" = "$want" ] || fail "$1: $name has Cache-Control '$have', expected '$want'"
  done < <(tree "$store")
}
cache "second publish"
grep -qE ' undo/' <<<"$(tree "$store")" || fail "second publish: no copy under undo/"
lacks "undo/ holds no deb" ".deb" "$(tree "$store" | grep ' undo/')"
lacks "undo/ holds no rpm" ".rpm" "$(tree "$store" | grep ' undo/')"
lacks "undo/ holds no apk" ".apk" "$(tree "$store" | grep ' undo/')"
keep second

must_publish --undo "$tmp/work/undo2"
restored "undo" "$tmp/first"
signed_site "undo"
upload_order "undo"
cache "undo"
if command -v apt-get >/dev/null 2>&1 && command -v apt-cache >/dev/null 2>&1; then
  apt_dir="$tmp/apt"
  mkdir -p "$apt_dir"/state/lists/partial "$apt_dir"/cache/archives/partial "$apt_dir"/etc/{apt.conf.d,preferences.d,sources.list.d,trusted.gpg.d} "$apt_dir/log"
  : >"$apt_dir/status"
  echo "deb [signed-by=$keys/main.public.asc] copy:$store/apt stable main" >"$apt_dir/etc/sources.list"
  printf 'Dir::State "%s/state";\nDir::State::status "%s/status";\nDir::Cache "%s/cache";\nDir::Etc "%s/etc";\nDir::Log "%s/log";\n' \
    "$apt_dir" "$apt_dir" "$apt_dir" "$apt_dir" "$apt_dir" >"$apt_dir/apt.conf"
  printf 'APT::Architecture "amd64";\nAPT::Architectures { "amd64"; };\nAPT::Sandbox::User "";\nAPT::Update::Error-Mode "any";\nDebug::NoLocking "true";\n' >>"$apt_dir/apt.conf"
  apt_out="$(APT_CONFIG="$apt_dir/apt.conf" LC_ALL=C run_bounded apt-get update 2>&1)" || fail "apt-get update after undo: $apt_out"
  apt_out="$(APT_CONFIG="$apt_dir/apt.conf" LC_ALL=C run_bounded apt-cache policy agent-kit 2>&1)"
  contains "apt offers the older version after undo" "Candidate: 0.0.1-1" "$apt_out"
fi

# --- a failure half way, then the same command again -------------------------------------------------------------------
# at PATTERN NTH [WRITES]: the number of the NTH write of the second publish whose "kind<TAB>key" line matches.
at() { grep -nE -- "$1" "${3:-$tmp/second.writes}" | sed -n "$2p" | cut -d: -f1; }
entry_pattern='(InRelease|Release\.gpg|repomd\.xml(\.asc)?)$'
# In the undo copy, between the packages, between the lists, and at the last signature.
points="$(printf '%s\n' "$(at $'\tundo/' "$SECOND")" "$(at '\.(deb|rpm)$' "$SECOND")" "$(at '/(Release|Packages(\.gz)?)$|primary' "$THIRD")" \
  "$(at $'\t'"$DIST/InRelease\$" "$FIRST")" "$(at '\.apk$' "$FIRST")" "$(at APKINDEX "$FIRST")" \
  "$(at APKINDEX "$SECOND")" | grep . | sort -un)"
[ -n "$(at APKINDEX "$SECOND")" ] || fail "no failure between the two APKINDEX uploads was tried"
for n in $points; do
  back_to first
  FAIL_AT_WRITE="$n" publish v0.0.2 "$tmp/work/fail$n"
  [ "$status" -ne 0 ] || fail "a failure at write $n: the publisher said it succeeded"
  must_publish v0.0.2 "$tmp/work/fail$n"
  has_version 0.0.2 && lists_version 0.0.2 || fail "after the failure at write $n, the second run did not finish the publish"
  signed_site "rerun after write $n"
  cache "rerun after write $n"
  released "$tmp/work/fail$n" 0.0.2
  must_publish --undo "$tmp/work/undo-fail$n"
  restored "undo after a failure at write $n and a second run" "$tmp/first"
  signed_site "undo after a failure at write $n"
done

# Undo straight after a publish that stopped between the lists and the signatures.
back_to first
FAIL_AT_WRITE="$(at "$entry_pattern" "$FIRST")" publish v0.0.2 "$tmp/work/half"
must_publish --undo "$tmp/work/half-undo"
restored "undo of a half publish" "$tmp/first"
signed_site "undo of a half publish"

# Undo that fails half way, then again.
back_to second
FAIL_AT_WRITE="$(at "$entry_pattern" "$FIRST")" publish --undo "$tmp/work/undo-half"
[ "$status" -ne 0 ] || fail "a failing undo said it succeeded"
must_publish --undo "$tmp/work/undo-half"
restored "undo run again" "$tmp/first"
signed_site "undo run again"

# --- a run that stopped, then the next version --------------------------------------------------------------------------
# The undo goes back to the last repositories that were whole. Here the second version ran again and changed nothing.
back_to second
FAIL_AT_WRITE="$SECOND" publish v0.0.2 "$tmp/work/repeat"
[ "$status" -ne 0 ] && [ "$(cat "$logs/writes")" = $'put\tundo/publishing' ] ||
  fail "fixture: the second version, run again, did not stop right after its mark: $(cat "$logs/writes")"
release v0.0.3
cp "$logs/writes" "$tmp/third.writes"
must_publish --undo "$tmp/work/undo-repeat"
restored "undo of a publish after a repeat that stopped" "$tmp/second"
signed_site "undo of a publish after a repeat that stopped"

# next_after LABEL WRITE [SNAPSHOT]: the third version stops at WRITE, the fourth is published, and its undo goes back to
# SNAPSHOT, or to what the third had left.
next_after() {
  local label="undo after the third version stopped $1" want="${3:-stopped}"
  [ -n "$2" ] || { fail "$label: the third publish has no such write"; return; }
  back_to second
  FAIL_AT_WRITE="$2" publish v0.0.3 "$tmp/work/third-stopped"
  [ "$status" -ne 0 ] || fail "$label: the publisher said it succeeded"
  keep stopped
  release v0.0.4
  signed_site "$label: the fourth"
  must_publish --undo "$tmp/work/undo-third"
  restored "$label" "$tmp/$want"
  signed_site "$label"
}
third_at() { at "$1" "$2" "$tmp/third.writes"; }
next_after "between its lists" "$(third_at '/(Release|Packages(\.gz)?)$|primary' "$THIRD")" second
next_after "between the copy of its metadata and the signature" "$(third_at $'\t'"$CURRENT\.asc\$" "$FIRST")" second
next_after "while it deleted old files" "$(third_at $'^delete\t(apt|rpm|apk)/' "$FIRST")"
next_after "before it took its mark away" "$(third_at $'^delete\tundo/publishing$' "$FIRST")"

# --- the manifest of a publish that stopped between it and its signature ------------------------------------------------
back_to first
FAIL_AT_WRITE="$(at $'\t'"$MANIFEST\.asc\$" "$FIRST")" publish v0.0.2 "$tmp/work/pair"
[ "$status" -ne 0 ] || fail "a failure between the manifest and its signature: the publisher said it succeeded"
keep pair
# The second run stops too, after the new signature is beside the old one and before the manifest is replaced.
FAIL_AT_WRITE="$(at $'\t'"$MANIFEST\$" "$FIRST")" publish v0.0.2 "$tmp/work/pair"
[ "$status" -ne 0 ] || fail "a second failure at the manifest: the publisher said it succeeded"
must_publish v0.0.2 "$tmp/work/pair"
signed_site "two failures at the manifest"
back_to pair
must_publish --undo "$tmp/work/pair-undo"
restored "undo of a publish that stopped at the manifest" "$tmp/first"
signed_site "undo of a publish that stopped at the manifest"

# --- one upload that fails once is tried again ---------------------------------------------------------------------------
for name in "$MANIFEST" repomd.xml.asc InRelease; do
  back_to first
  FAIL_ONCE_AT="$(at "${name//./\\.}\$" "$FIRST")" publish v0.0.2 "$tmp/work/once"
  [ "$status" -eq 0 ] || fail "an upload of $name that failed once stopped the publish: $out"
  [ -f "$logs/failed-once" ] || fail "fixture: the upload of $name did not fail"
  signed_site "a failed upload of $name"
done
# A store that is away for longer: up to the last try, with pauses that grow.
read -ra pauses <<<"$UPLOAD_PAUSES"
for tries_left in 1 0; do
  back_to first
  FAIL_ONCE_AT="$(at 'repomd\.xml\.asc$' "$FIRST")" FAIL_TIMES="$((${#pauses[@]} + 1 - tries_left))" \
    publish v0.0.2 "$tmp/work/longer"
  [ "$(tr '\n' ' ' <"$logs/pauses" 2>/dev/null)" = "$UPLOAD_PAUSES " ] ||
    fail "the pauses between uploads are '$(tr '\n' ' ' <"$logs/pauses" 2>/dev/null)', expected '$UPLOAD_PAUSES'"
  if [ "$tries_left" -eq 1 ]; then
    [ "$status" -eq 0 ] || fail "an upload whose last try works stopped the publish: $out"
    signed_site "an upload whose last try works"
  else
    [ "$status" -ne 0 ] || fail "an upload that failed at every try: the publisher said it succeeded"
    contains "an upload that failed at every try" "cannot upload rpm/" "$out"
  fi
done
pairs="$(awk -F'\t' 'want { print ($2 == want ? "pair" : "apart"); want = "" }
  $1 == "put" && $2 ~ /repomd\.xml$/ { want = $2 ".asc" }' "$tmp/second.writes")"
[ "$pairs" = $'pair\npair' ] || fail "repomd.xml and its signature are not uploaded one after the other: $pairs"

# --- undo puts back nothing that does not verify -------------------------------------------------------------------------
back_to second
without="$UNDO_ONLY" must_publish --undo "$tmp/work/undo-r2"
restored "undo with the four store values only" "$tmp/first"
back_to second
echo changed >>"$store/$ARCHIVE"
refused "a changed undo copy" "$ARCHIVE" --undo "$tmp/work/bad-undo"
back_to second
rm "$store/$ARCHIVE.asc"
refused "an undo copy without a signature" "$ARCHIVE" --undo "$tmp/work/bad-undo"
back_to second
python3 -I - "$store/$ARCHIVE" <<'PYTHON'
import io
import sys
import tarfile

with tarfile.open(sys.argv[1], "w") as archive:
    link = tarfile.TarInfo("out")
    link.type, link.linkname = tarfile.SYMTYPE, "/"
    archive.addfile(link)
    for name in ("../escaped", "apt/../../escaped"):
        member = tarfile.TarInfo(name)
        member.size = 1
        archive.addfile(member, io.BytesIO(b"x"))
PYTHON
refused "an undo copy that writes outside its folder" "$ARCHIVE" --undo "$tmp/work/bad-undo"
[ -z "$(find "$tmp" -name escaped)" ] || fail "the undo copy wrote outside its folder"
back_to second

# --- pruning keeps what undo needs -------------------------------------------------------------------------------------
back_to second
for patch in $(seq "$FIRST_LATER_PUBLISH" "$SIXTH_PUBLISH"); do release "v0.0.$patch"; done
lists_version 0.0.1 && fail "six versions: Packages still lists the oldest"
has_version 0.0.1 || fail "six versions: the oldest was deleted although the metadata in undo/ names it"
lists_apk 0.0.1 && fail "six versions: APKINDEX still lists the oldest"
has_apk 0.0.1 || fail "six versions: the oldest apk was deleted although the APKINDEX in undo/ names it"
upload_order "sixth publish"
keep sixth
release "v0.0.$SEVENTH_PUBLISH"
for file in "$POOL"/agent-kit_0.0.1-1_{amd64,arm64}.deb rpm/x86_64/agent-kit-0.0.1-1.x86_64.rpm rpm/aarch64/agent-kit-0.0.1-1.aarch64.rpm; do
  [ ! -f "$store/$file" ] || fail "seven versions: $file was not deleted"
done
while read -r _ file; do
  case "$file" in */by-hash/*) [ ! -f "$store/$file" ] || fail "seven versions: $file is named by nothing and still there" ;; esac
done < <(tree "$tmp/first")
has_version 0.0.2 || fail "seven versions: a version that undo/ names was deleted"
for arch in x86_64 aarch64; do
  [ ! -f "$store/$APK_DIR/$arch/agent-kit-0.0.1-r1.apk" ] || fail "seven versions: the oldest apk of $arch was not deleted"
done
has_apk 0.0.2 || fail "seven versions: an apk that undo/ names was deleted"
signed_site "seventh publish"
upload_order "seventh publish"
first_delete="$(grep -nE $'^delete\t.*\\.(deb|rpm|apk)$'"$logs/writes" | sed -n 1p | cut -d: -f1)"
must_publish --undo "$tmp/work/undo7"
restored "undo after pruning" "$tmp/sixth"
signed_site "undo after pruning"
if [ -n "$first_delete" ]; then
  back_to sixth
  FAIL_AT_WRITE="$first_delete" publish "v0.0.$SEVENTH_PUBLISH" "$tmp/work/prune-fail"
  must_publish "v0.0.$SEVENTH_PUBLISH" "$tmp/work/prune-fail"
  [ ! -f "$store/$POOL/agent-kit_0.0.1-1_amd64.deb" ] || fail "a failure while pruning: the second run did not delete the old files"
  signed_site "rerun after a failure while pruning"
  must_publish --undo "$tmp/work/undo-prune"
  restored "undo after a failure while pruning" "$tmp/sixth"
  signed_site "undo after a failure while pruning"
fi

# --- no secret shows ---------------------------------------------------------------------------------------------------
for secret in "$PASSPHRASE" "$KEY_ID" "$SECRET" "PRIVATE KEY BLOCK" "$(sed -n 2p "$keys/apk.pem")"; do
  # The logs hold the output and the arguments of aws and gpg. The stand-in builder's own text names a key.
  found="$(grep -rlF --exclude-dir=.git --exclude=build-linux-packages -- "$secret" "$logs" "$tmp/work" "$scratch" "$home" "$store" "$dist" 2>/dev/null |
    grep -v '/dist/tests/')"
  [ -z "$found" ] || fail "a secret ($secret) is in: $(tr '\n' ' ' <<<"$found")"
done
found="$(find "$tmp/work" "$scratch" "$home" "$dist" -path '*private-keys-v1.d/*.key' 2>/dev/null)"
[ -z "$found" ] || fail "key files were left: $(head -n "$SHOWN_LINES" <<<"$found")"

finish
