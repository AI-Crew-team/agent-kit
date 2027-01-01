#!/usr/bin/env bash
# packaging/build-linux-repo: the signed apt and rpm repositories as static files, with throwaway keys and small packages.
# Signatures are checked with gpgv against the published key, and the apt half with apt itself when it is there.
# The rpm and apk halves need the pinned nFPM archive for their packages: AGENT_KIT_TEST_LINUX_TOOLS, else the cache.
# createrepo_c is a stand-in that records its calls.
# Usage: bash tests/linux-repo.test.sh
# reads: packaging/build-linux-repo packaging/apk.py packaging/lib.sh packaging/fetch-linux-tools tests/linux/build.sh tests/linux/common.sh .github/workflows/linux-package-tests.yml
# shellcheck source=lib/dist.sh
source "$(dirname "$0")/lib/dist.sh"

[ "$(uname -s)" = Linux ] || { incomplete "the repository is built on Linux only"; finish; }
for need in dpkg-deb gpg gpgv; do
  command -v "$need" >/dev/null 2>&1 || { incomplete "no $need on this computer"; finish; }
done

readonly BUILDER="$src/packaging/build-linux-repo"
readonly TOOLS_DIR="${AGENT_KIT_TEST_LINUX_TOOLS:-${XDG_CACHE_HOME:-$HOME/.cache}/agent-kit/linux-tools}"
readonly NFPM_VERSION=2.49.2
readonly KEY_BITS=rsa3072 APK_KEY_BITS=2048
readonly APK_DIR=apk/stable APK_PUBLIC=apk/agent-kit.rsa.pub APK_KEY_NAME=agent-kit.rsa.pub
readonly APK_SIGN_RE='^\.SIGN\.RSA(256)?\.agent-kit\.rsa\.pub$' INDEX_SEGMENTS=2 APK_MIN_NODE=18
readonly KEY_UID="Test repository <repo@example.invalid>" LOCKED_UID="Locked repository <locked@example.invalid>"
readonly PASSPHRASE=plumbus-kettle-zorblax
readonly UNKNOWN_KEY=0000000000000000000000000000000000000000
readonly EXIT_NOT_RUNNABLE=126
# gpg's numbers for SHA-256, SHA-384 and SHA-512.
readonly STRONG_DIGESTS=" 8 9 10 "
readonly VALIDSIG_DIGEST_FIELD=10
readonly DEB_DIR=apt/pool/main/a/agent-kit
readonly DIST=apt/dists/stable
readonly DEB_ARCHES="amd64 arm64" RPM_ARCHES="x86_64 aarch64"
readonly APT_ARCH=amd64
readonly PUBLIC_DIR_MODE=755 PUBLIC_FILE_MODE=644
readonly PRIVATE_DIR_MODE=700 PRIVATE_FILE_MODE=600 SERVING_UMASK=022
# How many arguments stand before the list each helper takes.
readonly BUILD_ARGS=2 MUST_BUILD_ARGS=2 REFUSED_ARGS=4 HOLDS_ARGS=3 SIGNED_ARGS=2
# 0.0.10 and 0.0.9 tell a text sort from a version sort.
readonly OLDEST=0.0.5 SIXTH=0.0.6
readonly -a KEPT=(0.0.7 0.0.8 0.0.9 0.0.10 0.0.11)

tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
cleanup() {
  local h
  for h in "$tmp"/gpg-*; do
    [ ! -d "$h" ] || gpgconf --homedir "$h" --kill all >/dev/null 2>&1
  done
  chmod -R u+w "${tmp:?}" 2>/dev/null; rm -rf "${tmp:?}"
}
trap cleanup EXIT
umask "$SERVING_UMASK"
mkdir -p "$tmp/stubs" "$tmp/debs" "$tmp/rpms" "$tmp/home"
export HOME="$tmp/home"
unset AGENT_KIT_REPO_PASSPHRASE_FILE GPG_TTY DISPLAY WAYLAND_DISPLAY

# --- stand-ins -------------------------------------------------------------------------------------------------------
createrepo_log="$tmp/createrepo.log"
cat >"$tmp/stubs/createrepo_c" <<'STUB'
#!/usr/bin/env bash
# Records the call, and writes a repomd.xml that names every rpm of the folder with its hash.
printf '%s\n' "$*" >>"$CREATEREPO_LOG"
[ -z "${CREATEREPO_FAIL:-}" ] || { echo "createrepo_c: stand-in failure" >&2; exit 1; }
dir="" out=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o|--outputdir) out="$2"; shift ;;
    --outputdir=*) out="${1#*=}" ;;
    -*) ;;
    *) [ ! -d "$1" ] || dir="$1" ;;
  esac
  shift
done
[ -n "$dir" ] || { echo "createrepo_c: no folder given" >&2; exit 1; }
out="${out:-$dir}"
mkdir -p "$out/repodata"
{ echo '<repomd>'; (cd "$dir" && find . -name '*.rpm' | LC_ALL=C sort | xargs -r sha256sum); echo '</repomd>'; } >"$out/repodata/repomd.xml"
STUB
# A gpg that records its arguments: the passphrase must never be one of them.
real_gpg="$(command -v gpg)"
gpg_log="$tmp/gpg-args.log"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"%s"\nexec "%s" "$@"\n' "$gpg_log" "$real_gpg" >"$tmp/stubs/gpg"
chmod +x "$tmp/stubs/createrepo_c" "$tmp/stubs/gpg"
export CREATEREPO_LOG="$createrepo_log"
export PATH="$tmp/stubs:$PATH"

# --- keys ------------------------------------------------------------------------------------------------------------
# gpg_in HOME ARGS...: the real gpg on one keyring.
gpg_in() { local h="$1"; shift; "$real_gpg" --homedir "$h" --batch --quiet --pinentry-mode loopback "$@"; }
new_home() { mkdir -p "$1"; chmod "$PRIVATE_DIR_MODE" "$1"; }
fingerprint() { gpg_in "$1" --with-colons --list-keys "$2" | awk -F: '$1 == "fpr" { print $10; exit }'; }
# make_key NAME UID PASSPHRASE: a certifying primary and a signing subkey. gpg-NAME gets only the subkey's secret.
make_key() {
  local master="$tmp/gpg-master-$1" signer="$tmp/gpg-$1" fpr
  new_home "$master"; new_home "$signer"
  gpg_in "$master" --passphrase "$3" --quick-generate-key "$2" "$KEY_BITS" cert never 2>/dev/null || return 1
  fpr="$(fingerprint "$master" "$2")"
  gpg_in "$master" --passphrase "$3" --quick-add-key "$fpr" "$KEY_BITS" sign never 2>/dev/null || return 1
  gpg_in "$master" --passphrase "$3" --armor --export-secret-subkeys "$fpr" >"$tmp/subkey-$1.asc" || return 1
  gpg_in "$signer" --passphrase "$3" --import "$tmp/subkey-$1.asc" 2>/dev/null || return 1
  gpg_in "$master" --armor --export "$fpr" >"$tmp/public-$1.asc"
}
make_key plain "$KEY_UID" "" || { fail "fixture: no throwaway key"; finish; }
make_key locked "$LOCKED_UID" "$PASSPHRASE" || { fail "fixture: no locked throwaway key"; finish; }
key="$(fingerprint "$tmp/gpg-master-plain" "$KEY_UID")"
locked_key="$(fingerprint "$tmp/gpg-master-locked" "$LOCKED_UID")"
new_home "$tmp/gpg-public-only"
gpg_in "$tmp/gpg-public-only" --import "$tmp/public-plain.asc" 2>/dev/null
export GNUPGHOME="$tmp/gpg-plain"

# --- packages --------------------------------------------------------------------------------------------------------
# make_deb VERSION ARCH [NAME] [MARK] [FILE]: a small deb; sets $deb. VERSION is without the -1 revision.
make_deb() {
  local version="$1" arch="$2" name="${3:-agent-kit}" mark="${4:-first}" root="$tmp/debroot"
  deb="${5:-$tmp/debs/agent-kit_${version}-1_$arch.deb}"
  rm -rf "${tmp:?}/debroot"; mkdir -p "$root/DEBIAN" "$root/usr/share/doc/agent-kit"
  cat >"$root/DEBIAN/control" <<CONTROL
Package: $name
Version: ${version}-1
Architecture: $arch
Maintainer: Test <test@example.invalid>
Depends: bash, git, nodejs (>= 18)
Description: test package
 A second line of the description.
CONTROL
  echo "$mark $name $version $arch" >"$root/usr/share/doc/agent-kit/mark"
  dpkg-deb --root-owner-group -b "$root" "$deb" >/dev/null || fail "fixture: no deb $deb"
}

nfpm=""
case "$(uname -m)" in x86_64) nfpm_arch=x86_64 ;; aarch64|arm64) nfpm_arch=arm64 ;; *) nfpm_arch="" ;; esac
nfpm_archive="$TOOLS_DIR/nfpm_${NFPM_VERSION}_Linux_${nfpm_arch}.tar.gz"
if [ -n "$nfpm_arch" ] && [ -f "$nfpm_archive" ]; then
  mkdir -p "$tmp/nfpm"
  if tar -xzf "$nfpm_archive" -C "$tmp/nfpm" nfpm; then nfpm="$tmp/nfpm/nfpm"; else fail "fixture: cannot unpack $nfpm_archive"; fi
else
  incomplete "the rpm and apk halves, no nFPM $NFPM_VERSION archive in $TOOLS_DIR (packaging/fetch-linux-tools gets it)"
fi

# make_rpm VERSION ARCH SIGNED(yes|no) [NAME] [MARK] [FILE]: ARCH is nFPM's name; sets $rpm.
make_rpm() {
  local version="$1" arch="$2" signed="$3" name="${4:-agent-kit}" mark="${5:-first}" file_arch
  case "$arch" in amd64) file_arch=x86_64 ;; arm64) file_arch=aarch64 ;; *) file_arch="$arch" ;; esac
  rpm="${6:-$tmp/rpms/agent-kit-${version}-1.$file_arch.rpm}"
  echo "$mark $name $version $arch" >"$tmp/rpm-mark"
  {
    printf 'name: %s\narch: %s\nversion: "%s"\nrelease: "1"\nmaintainer: Test <test@example.invalid>\ndescription: test package\n' "$name" "$arch" "$version"
    printf 'contents:\n  - src: %s\n    dst: /usr/share/doc/agent-kit/mark\n' "$tmp/rpm-mark"
    [ "$signed" != yes ] || printf 'rpm:\n  signature:\n    key_file: %s\n' "$tmp/subkey-plain.asc"
  } >"$tmp/nfpm.yaml"
  "$nfpm" package -f "$tmp/nfpm.yaml" -p rpm -t "$rpm" >"$tmp/nfpm.out" 2>&1 || fail "fixture: nFPM made no rpm: $(cat "$tmp/nfpm.out")"
}

# --- running the builder ---------------------------------------------------------------------------------------------
# build SITE KEY PACKAGE...: sets $out and $status.
build() {
  local site="$1" with="$2"; shift "$BUILD_ARGS"
  out="$(run_bounded bash "$BUILDER" "$site" --key "$with" "$@" </dev/null 2>&1)"; status=$?
}
must_build() {   # must_build LABEL SITE PACKAGE...
  local label="$1" site="$2"; shift "$MUST_BUILD_ARGS"
  build "$site" "$key" "$@"
  [ "$status" -eq 0 ] || fail "$label: expected exit 0, got $status: $out"
}
# state DIR: every path under DIR with its mode and its contents' hash; "absent" when there is no DIR.
state() {
  [ -e "$1" ] || { echo absent; return; }
  (cd "$1" && find . -print0 | LC_ALL=C sort -z | while IFS= read -r -d '' p; do
    if [ -f "$p" ]; then echo "$p $(stat -c %a "$p") $(sha256sum <"$p")"; else echo "$p $(stat -c %a "$p")"; fi
  done)
}
beside() { [ ! -d "$(dirname "$1")" ] || find "$(dirname "$1")" -mindepth 1 -maxdepth 1 ! -name "$(basename "$1")" -printf '%f '; }
# refused LABEL SITE NEEDLE KEY PACKAGE...: it fails by its own choice, says NEEDLE, and leaves SITE and its folder as they were.
refused() {
  local label="$1" site="$2" needle="$3" with="$4" before near; shift "$REFUSED_ARGS"
  before="$(state "$site")"; near="$(beside "$site")"
  build "$site" "$with" "$@"
  [ "$status" -ne 0 ] || fail "$label: accepted: $out"
  [ "$status" -lt "$EXIT_NOT_RUNNABLE" ] || fail "$label: the builder did not run to its own refusal (exit $status): $out"
  contains "$label: the message" "$needle" "$out"
  [ "$before" = "$(state "$site")" ] || fail "$label: SITE_DIR changed"
  [ "$near" = "$(beside "$site")" ] || fail "$label: something is left beside SITE_DIR: $(beside "$site")"
}
# holds SITE DIR SUFFIX FILE...: DIR of the site holds these package files, by contents, and no other.
holds() {
  local site="$1" dir="$2" suffix="$3" want="" have="" f; shift "$HOLDS_ARGS"
  for f in "$@"; do want+="$(sha256sum <"$f")"$'\n'; done
  for f in "$site/$dir"/*"$suffix"; do [ ! -f "$f" ] || have+="$(sha256sum <"$f")"$'\n'; done
  [ "$(printf '%s' "$want" | LC_ALL=C sort)" = "$(printf '%s' "$have" | LC_ALL=C sort)" ] ||
    fail "$dir holds [$(cd "$site/$dir" 2>/dev/null && echo *)], expected the contents of [$(for f in "$@"; do printf '%s ' "${f##*/}"; done)]"
}

# --- checking a site -------------------------------------------------------------------------------------------------
# signed_by_key SITE SIGNATURE [DATA]: gpgv accepts it with the published key, from our primary, with a strong digest.
signed_by_key() {
  local site="$1" sig="$2" ring="$tmp/ring.gpg" report valid digest; shift "$SIGNED_ARGS"
  rm -f "${tmp:?}/ring.gpg"
  gpg_in "$tmp/gpg-public-only" --output "$ring" --dearmor "$site/agent-kit.asc" 2>/dev/null || { fail "agent-kit.asc is no armoured key"; return; }
  report="$(gpgv --keyring "$ring" --status-fd 1 "$sig" "$@" 2>/dev/null)" || { fail "${sig#"$site/"}: the signature does not verify with agent-kit.asc"; return; }
  valid="$(grep ' VALIDSIG ' <<<"$report")"
  [ "${valid##* }" = "$key" ] || fail "${sig#"$site/"}: not signed by the key that was asked for"
  digest="$(awk -v f="$VALIDSIG_DIGEST_FIELD" '{ print $f }' <<<"$valid")"
  case "$STRONG_DIGESTS" in *" $digest "*) ;; *) fail "${sig#"$site/"}: weak digest $digest" ;; esac
}
# changed_byte_fails SITE SIGNATURE DATA: the same check refuses the data with one byte added.
changed_byte_fails() {
  cp "$3" "$tmp/changed"; printf x >>"$tmp/changed"
  ! gpgv --keyring "$tmp/ring.gpg" "$2" "$tmp/changed" >/dev/null 2>&1 || fail "${3#"$1/"}: still verifies after a byte was added"
}
field() { sed -n "s/^$2: //p" "$1"; }

check_apt() {
  local site="$1" d="$1/$DIST" release="$1/$DIST/Release" arch f text hash size path listed="" packages
  for f in Release InRelease Release.gpg; do
    [ -f "$d/$f" ] || { fail "no $DIST/$f"; return; }
  done
  [ -f "$site/agent-kit.asc" ] || { fail "no agent-kit.asc"; return; }
  contains "agent-kit.asc is armoured" "BEGIN PGP PUBLIC KEY BLOCK" "$(cat "$site/agent-kit.asc")"
  lacks "agent-kit.asc holds no secret" "PRIVATE KEY" "$(cat "$site/agent-kit.asc")"
  signed_by_key "$site" "$d/Release.gpg" "$release"
  changed_byte_fails "$site" "$d/Release.gpg" "$release"
  signed_by_key "$site" "$d/InRelease"
  contains "InRelease is clearsigned" "BEGIN PGP SIGNED MESSAGE" "$(head -1 "$d/InRelease")"
  rm -f "${tmp:?}/inner"
  gpgv --keyring "$tmp/ring.gpg" --output "$tmp/inner" "$d/InRelease" >/dev/null 2>&1
  [ "$(cat "$tmp/inner" 2>/dev/null)" = "$(cat "$release")" ] || fail "InRelease does not sign the text of Release"
  sed 's/^Suite: stable$/Suite: stablf/' "$d/InRelease" >"$tmp/changed"
  ! gpgv --keyring "$tmp/ring.gpg" "$tmp/changed" >/dev/null 2>&1 || fail "InRelease still verifies after a byte was changed"

  for f in Origin Label Date Architectures; do
    [ -n "$(field "$release" "$f")" ] || fail "Release lacks $f"
  done
  [ "$(field "$release" Suite)" = stable ] || fail "Release: Suite is not stable"
  [ "$(field "$release" Codename)" = stable ] || fail "Release: Codename is not stable"
  [ "$(field "$release" Components)" = main ] || fail "Release: Components is not main"
  case "$(field "$release" Date)" in *UTC|*GMT|*+0000) ;; *) fail "Release: Date is not in UTC: $(field "$release" Date)" ;; esac
  for arch in $DEB_ARCHES; do
    contains "Release: Architectures" "$arch" "$(field "$release" Architectures)"
  done

  while read -r hash size path; do
    listed+=" $path"
    [ -f "$d/$path" ] || { fail "Release lists $path, which is not there"; continue; }
    [ "$(sha256sum <"$d/$path" | cut -d' ' -f1)" = "$hash" ] || fail "Release: wrong SHA256 for $path"
    [ "$(stat -c %s "$d/$path")" = "$size" ] || fail "Release: wrong size for $path"
  done < <(sed -n '/^SHA256:/,/^[^ S]/{/^ /p}' "$release")
  [ "$(field "$release" Acquire-By-Hash)" = yes ] || fail "Release: Acquire-By-Hash is not yes"
  while read -r hash size path; do
    cmp -s "$d/$path" "$d/${path%/*}/by-hash/SHA256/$hash" || fail "no copy of $path named by its hash"
  done < <(sed -n '/^SHA256:/,/^[^ S]/{/^ /p}' "$release")
  for arch in $DEB_ARCHES; do
    packages="$d/main/binary-$arch/Packages"
    for f in Packages Packages.gz; do
      contains "Release lists $arch $f" " main/binary-$arch/$f " "$listed "
    done
    [ -f "$packages" ] && [ -f "$packages.gz" ] || { fail "no Packages and Packages.gz for $arch"; continue; }
    [ "$(gzip -dc "$packages.gz" | sha256sum)" = "$(sha256sum <"$packages")" ] || fail "$arch: Packages.gz differs from Packages"
    # Every stanza describes a file of the pool exactly, and every deb of this architecture has a stanza.
    local indexed=0 there=0
    while read -r path size hash text; do
      indexed=$((indexed + 1))
      [ -f "$site/apt/$path" ] || { fail "$arch Packages: no file at apt/$path"; continue; }
      case "$path" in "${DEB_DIR#apt/}"/*) ;; *) fail "$arch Packages: $path is outside the pool" ;; esac
      [ "$(stat -c %s "$site/apt/$path")" = "$size" ] || fail "$arch Packages: wrong Size for $path"
      [ "$(sha256sum <"$site/apt/$path" | cut -d' ' -f1)" = "$hash" ] || fail "$arch Packages: wrong SHA256 for $path"
      [ "$text" = "agent-kit $arch $(dpkg-deb -f "$site/apt/$path" Version)" ] || fail "$arch Packages: stanza of $path says '$text'"
    done < <(awk 'BEGIN { RS = ""; FS = "\n" } { split("", v); for (i = 1; i <= NF; i++) if ($i ~ /^[A-Za-z0-9-]+: /) { k = $i; sub(/: .*/, "", k); x = $i; sub(/^[^:]*: /, "", x); v[k] = x }
      print v["Filename"], v["Size"], v["SHA256"], v["Package"], v["Architecture"], v["Version"] }' "$packages")
    for f in "$site/$DEB_DIR"/*_"$arch".deb; do [ ! -f "$f" ] || there=$((there + 1)); done
    [ "$indexed" = "$there" ] || fail "$arch Packages has $indexed stanzas for $there files"
    if [ "$indexed" -gt 0 ]; then
      text="$(cat "$packages")"
      contains "$arch Packages keeps Depends" "Depends: bash, git, nodejs (>= 18)" "$text"
      contains "$arch Packages keeps the description" $'\n A second line of the description.' "$text"
    fi
  done
}

check_rpm() {
  local site="$1" arch dir f
  for arch in $RPM_ARCHES; do
    dir="$site/rpm/$arch"
    [ -f "$dir/repodata/repomd.xml" ] && [ -f "$dir/repodata/repomd.xml.asc" ] || { fail "no signed repodata for $arch"; continue; }
    contains "$arch repomd.xml.asc is armoured" "BEGIN PGP SIGNATURE" "$(head -1 "$dir/repodata/repomd.xml.asc")"
    signed_by_key "$site" "$dir/repodata/repomd.xml.asc" "$dir/repodata/repomd.xml"
    changed_byte_fails "$site" "$dir/repodata/repomd.xml.asc" "$dir/repodata/repomd.xml"
    # The stand-in wrote the hashes of what it saw: the metadata must be of the files that are there now.
    for f in "$dir"/*.rpm; do
      [ ! -f "$f" ] || grep -qF -- "$(sha256sum <"$f" | cut -d' ' -f1)" "$dir/repodata/repomd.xml" || fail "$arch repodata is older than ${f##*/}"
    done
    [ "$(grep -c '\.rpm$' "$dir/repodata/repomd.xml")" = "$(find "$dir" -name '*.rpm' | wc -l)" ] || fail "$arch repodata names files that are gone"
  done
}

check_public() {   # a static web server and apt's own user must be able to read all of it
  local odd
  odd="$(find "$1" \( -type d ! -perm "$PUBLIC_DIR_MODE" \) -o \( -type f ! -perm "$PUBLIC_FILE_MODE" \))"
  [ -z "$odd" ] || fail "not readable by everyone under umask $SERVING_UMASK: $odd"
}

# --- a new site, then an extended one --------------------------------------------------------------------------------
site="$tmp/www/site"; mkdir -p "$tmp/www"
declare -A debs=() rpms=()
for version in 0.0.1 0.0.2 "$OLDEST" "$SIXTH" "${KEPT[@]}"; do
  make_deb "$version" amd64; debs[$version]="$deb"
  [ -z "$nfpm" ] || { make_rpm "$version" amd64 yes; rpms[$version]="$rpm"; }
done
make_deb 0.0.1 arm64; arm_old="$deb"
make_deb 0.0.2 arm64; arm_new="$deb"
first=("${debs[0.0.10]}" "$arm_old")
if [ -n "$nfpm" ]; then
  make_rpm 0.0.1 arm64 yes; rpm_arm_old="$rpm"
  make_rpm 0.0.2 arm64 yes; rpm_arm_new="$rpm"
  first+=("${rpms[0.0.10]}" "$rpm_arm_old")
fi

must_build "new site" "$site" "${first[@]}"
[ -d "$site" ] || { fail "no SITE_DIR was made; the rest needs one"; finish; }
[ -z "$(beside "$site")" ] || fail "the build left something beside SITE_DIR: $(beside "$site")"
holds "$site" "$DEB_DIR" .deb "${debs[0.0.10]}" "$arm_old"
check_apt "$site"
check_public "$site"
if [ -n "$nfpm" ]; then
  holds "$site" rpm/x86_64 .rpm "${rpms[0.0.10]}"
  holds "$site" rpm/aarch64 .rpm "$rpm_arm_old"
  check_rpm "$site"
  [ -s "$createrepo_log" ] || fail "createrepo_c was never called"
fi

echo keep >"$site/CNAME"
second=("${debs[0.0.9]}" "$arm_new")
[ -z "$nfpm" ] || second+=("${rpms[0.0.9]}" "$rpm_arm_new")
must_build "extended site" "$site" "${second[@]}"
holds "$site" "$DEB_DIR" .deb "${debs[0.0.10]}" "${debs[0.0.9]}" "$arm_old" "$arm_new"
[ "$(cat "$site/CNAME" 2>/dev/null)" = keep ] || fail "a file that was in SITE_DIR is gone"
check_apt "$site"
[ -z "$nfpm" ] || check_rpm "$site"

same=("${debs[0.0.9]}"); [ -z "$nfpm" ] || same+=("${rpms[0.0.9]}")
must_build "the same files again" "$site" "${same[@]}"
holds "$site" "$DEB_DIR" .deb "${debs[0.0.10]}" "${debs[0.0.9]}" "$arm_old" "$arm_new"
check_apt "$site"

# --- pruning: the newest 5 versions of each format and architecture ---------------------------------------------------
later=("${debs[0.0.7]}" "${debs[0.0.8]}" "${debs[0.0.11]}" "${debs[$SIXTH]}")
[ -z "$nfpm" ] || later+=("${rpms[0.0.7]}" "${rpms[0.0.8]}" "${rpms[0.0.11]}" "${rpms[$SIXTH]}")
must_build "six versions" "$site" "${later[@]}"
kept_debs=("$arm_old" "$arm_new"); kept_rpms=()
for version in "${KEPT[@]}"; do
  kept_debs+=("${debs[$version]}")
  [ -z "$nfpm" ] || kept_rpms+=("${rpms[$version]}")
done
holds "$site" "$DEB_DIR" .deb "${kept_debs[@]}"
check_apt "$site"
if [ -n "$nfpm" ]; then
  holds "$site" rpm/x86_64 .rpm "${kept_rpms[@]}"
  holds "$site" rpm/aarch64 .rpm "$rpm_arm_old" "$rpm_arm_new"
  check_rpm "$site"
fi
older=("${debs[$OLDEST]}"); [ -z "$nfpm" ] || older+=("${rpms[$OLDEST]}")
must_build "a version older than the five" "$site" "${older[@]}"
holds "$site" "$DEB_DIR" .deb "${kept_debs[@]}"
[ -z "$nfpm" ] || holds "$site" rpm/x86_64 .rpm "${kept_rpms[@]}"
check_apt "$site"

# --- refusals: SITE_DIR stays as it was ------------------------------------------------------------------------------
new=0.0.12
make_deb "$new" amd64; good="$deb"
# The rc is in the file's own version; its name does not show it.
rc_deb="$tmp/debs/agent-kit_0.0.13-1_amd64.deb"
make_deb "0.0.13~rc1" amd64 agent-kit first "$rc_deb"
refused "an rc deb" "$site" "${rc_deb##*/}" "$key" "$rc_deb"
refused "a good deb beside an rc deb" "$site" "${rc_deb##*/}" "$key" "$good" "$rc_deb"
make_deb "$new" amd64 other-tool first "$tmp/debs/agent-kit_0.0.14-1_amd64.deb"
refused "a deb of another name" "$site" agent-kit_0.0.14-1_amd64.deb "$key" "$deb"
make_deb "$new" armhf
refused "a deb for another architecture" "$site" "${deb##*/}" "$key" "$deb"
mkdir -p "$tmp/other"
make_deb 0.0.9 amd64 agent-kit second "$tmp/other/agent-kit_0.0.9-1_amd64.deb"
refused "a version that is there with other contents" "$site" agent-kit_0.0.9-1_amd64.deb "$key" "$deb"
make_deb 0.0.9 amd64 agent-kit second "$tmp/other/renamed.deb"
refused "the same, under another file name" "$site" renamed.deb "$key" "$deb"
echo "not a package" >"$tmp/other/broken.deb"
refused "a file that is no package" "$site" broken.deb "$key" "$good" "$tmp/other/broken.deb"
refused "an unknown key" "$site" key "$UNKNOWN_KEY" "$good"
GNUPGHOME="$tmp/gpg-public-only" refused "a key without its secret" "$site" key "$key" "$good"
refused "an rc on a site that is not there" "$tmp/www2/site" "${rc_deb##*/}" "$key" "$rc_deb"
refused "a missing key on a site that is not there" "$tmp/www2/site" key "$UNKNOWN_KEY" "$good"

if [ -n "$nfpm" ]; then
  make_rpm "$new" amd64 yes; good_rpm="$rpm"
  make_rpm "$new" arm64 no
  refused "an rpm without a signature" "$site" "${rpm##*/}" "$key" "$good" "$rpm"
  make_rpm "0.0.13-rc1" amd64 yes agent-kit first "$tmp/rpms/agent-kit-0.0.13-1.x86_64.rpm"
  refused "an rc rpm" "$site" agent-kit-0.0.13-1.x86_64.rpm "$key" "$rpm"
  make_rpm "$new" amd64 yes other-tool first "$tmp/rpms/agent-kit-0.0.14-1.x86_64.rpm"
  refused "an rpm of another name" "$site" agent-kit-0.0.14-1.x86_64.rpm "$key" "$rpm"
  make_rpm "$new" arm7 yes
  refused "an rpm for another architecture" "$site" "${rpm##*/}" "$key" "$rpm"
  make_rpm 0.0.9 amd64 yes agent-kit second "$tmp/other/agent-kit-0.0.9-1.x86_64.rpm"
  refused "an rpm version that is there with other contents" "$site" agent-kit-0.0.9-1.x86_64.rpm "$key" "$rpm"
  CREATEREPO_FAIL=1 refused "createrepo_c fails half way" "$site" createrepo_c "$key" "$good" "$good_rpm"
fi

# --- a missing program is named before anything is written -----------------------------------------------------------
# without NAME...: a PATH that has every program of this one except these.
without() {
  local bin="$tmp/without-$1" dir dirs name
  if [ ! -d "$bin" ]; then
    mkdir -p "$bin"
    IFS=: read -r -a dirs <<<"$PATH"
    for dir in "${dirs[@]}"; do
      [ -d "$dir" ] && ln -s "$dir"/* "$bin/" 2>/dev/null   # the first folder of a name wins, as on PATH
    done
    for name in "$@"; do rm -f "${bin:?}/${name:?}"; done
  fi
  echo "$bin"
}
both=("$good"); [ -z "$nfpm" ] || both+=("$good_rpm")
base_path="$PATH"
for program in gpg dpkg-deb gzip createrepo_c python3; do
  case "$program" in
    python3) [ -n "$nfpm" ] || continue; path="$(without python3 rpm)" ;;
    *) path="$(without "$program")" ;;
  esac
  PATH="$path"
  refused "no $program" "$site" "$program" "$key" "${both[@]}"
  refused "no $program, new site" "$tmp/www3/site" "$program" "$key" "${both[@]}"
  PATH="$base_path"
done

# --- a key with a passphrase -----------------------------------------------------------------------------------------
locked_site="$tmp/www4/site"; mkdir -p "$tmp/www4"
gpgconf --homedir "$tmp/gpg-locked" --kill all >/dev/null 2>&1
GNUPGHOME="$tmp/gpg-locked" refused "no passphrase for a locked key" "$locked_site" key "$locked_key" "$good"
printf '%s\n' "$PASSPHRASE" >"$tmp/passphrase"; chmod "$PRIVATE_FILE_MODE" "$tmp/passphrase"
: >"$gpg_log"
GNUPGHOME="$tmp/gpg-locked" AGENT_KIT_REPO_PASSPHRASE_FILE="$tmp/passphrase" build "$locked_site" "$locked_key" "$good"
[ "$status" -eq 0 ] || fail "passphrase file: expected exit 0, got $status: $out"
lacks "the passphrase is not printed" "$PASSPHRASE" "$out"
lacks "the passphrase is not an argument of gpg" "$PASSPHRASE" "$(cat "$gpg_log")"
[ ! -d "$locked_site" ] || ! grep -rqF -- "$PASSPHRASE" "$locked_site" || fail "the passphrase is in the site"
[ -f "$locked_site/$DIST/InRelease" ] || fail "passphrase file: no InRelease"

# --- the Alpine repository -------------------------------------------------------------------------------------------
apk_reader="$src/tests/lib/apk.py"
read_apk() { python3 -I "$apk_reader" "$@"; }
# make_apk VERSION ARCH KEY [NAME] [MARK] [FILE]: ARCH is nFPM's name; an empty KEY leaves it unsigned. Sets $apk.
make_apk() {
  local version="$1" arch="$2" signer="$3" name="${4:-agent-kit}" mark="${5:-first}" file_arch
  case "$arch" in amd64) file_arch=x86_64 ;; arm64) file_arch=aarch64 ;; *) file_arch="$arch" ;; esac
  apk="${6:-$tmp/apks/agent-kit-${version}-r1.$file_arch.apk}"
  echo "$mark $name $version $arch" >"$tmp/apk-mark"
  {
    printf 'name: %s\narch: %s\nversion: "%s"\nrelease: "1"\n' "$name" "$arch" "$version"
    printf 'maintainer: Test <test@example.invalid>\ndescription: test package\nlicense: MIT\n'
    printf 'homepage: https://example.invalid\ndepends:\n  - bash\n  - nodejs>=%s\n' "$APK_MIN_NODE"
    printf 'contents:\n  - src: %s\n    dst: /usr/share/doc/agent-kit/mark\n' "$tmp/apk-mark"
    [ -z "$signer" ] || printf 'apk:\n  signature:\n    key_file: %s\n    key_name: agent-kit\n' "$signer"
  } >"$tmp/nfpm-apk.yaml"
  "$nfpm" package -f "$tmp/nfpm-apk.yaml" -p apk -t "$apk" >"$tmp/nfpm.out" 2>&1 ||
    fail "fixture: nFPM made no apk: $(cat "$tmp/nfpm.out")"
}
# apk_verifies INDEX PUBLIC-KEY [EXTRA]: the index's signature fits its signed part, or that part with a byte added.
apk_verifies() {
  local digest dir="$tmp/apk-sig"
  rm -rf "${tmp:?}/apk-sig"; mkdir -p "$dir"
  digest="$(read_apk signature "$1" "$dir" 2>/dev/null)" || return 1
  [ -z "${3:-}" ] || printf x >>"$dir/data"
  openssl dgst "-$digest" -verify "$2" -signature "$dir/sig" "$dir/data" >/dev/null 2>&1
}
# check_apk_repo SITE: the key, and for each architecture an index that describes exactly the files beside it.
check_apk_repo() {
  local site="$1" arch dir index info count file record entry name version
  [ -f "$site/$APK_PUBLIC" ] || { fail "no $APK_PUBLIC"; return; }
  [ "$(openssl pkey -pubin -in "$site/$APK_PUBLIC" -pubout 2>/dev/null)" = "$(cat "$tmp/apk.pub")" ] ||
    fail "$APK_PUBLIC is not the public half of --apk-key"
  ! grep -rqa -- "PRIVATE KEY" "$site/apk" || fail "the apk repository holds a private key"
  for arch in $RPM_ARCHES; do
    dir="$site/$APK_DIR/$arch" index="$site/$APK_DIR/$arch/APKINDEX.tar.gz"
    [ -f "$index" ] || { fail "no $APK_DIR/$arch/APKINDEX.tar.gz"; continue; }
    info="$(read_apk index "$index")" || { fail "$arch APKINDEX: cannot be read"; continue; }
    [ "$(jq '.segments' <<<"$info")" = "$INDEX_SEGMENTS" ] || fail "$arch APKINDEX: not a signature segment and an index segment"
    grep -qE -- "$APK_SIGN_RE" <<<"$(jq -r '.signatures[]' <<<"$info")" ||
      fail "$arch APKINDEX: the signature does not name $APK_KEY_NAME: $(jq -c .signatures <<<"$info")"
    contains "$arch APKINDEX: one tar stream holds the signature and the list" '"APKINDEX"' "$(jq -c .members <<<"$info")"
    apk_verifies "$index" "$tmp/apk.pub" || fail "$arch APKINDEX: the signature does not verify with the published key"
    ! apk_verifies "$index" "$tmp/apk.pub" changed || fail "$arch APKINDEX: still verifies after a byte was added"
    count=0
    for file in "$dir"/*.apk; do
      [ -f "$file" ] || continue
      count=$((count + 1))
      entry="$(read_apk info "$file")"
      name="$(jq -r '.pkginfo.pkgname[0]' <<<"$entry")" version="$(jq -r '.pkginfo.pkgver[0]' <<<"$entry")"
      # apk asks for a package by this name, built from the index.
      [ "${file##*/}" = "$name-$version.apk" ] || fail "$arch: apk asks for $name-$version.apk, the file is ${file##*/}"
      record="$(jq -cS --arg v "$version" '[.records[] | select(.V == $v)] | if length == 1 then .[0] else {} end
        | {P, V, A, S, I, T, U, L, D, C}' <<<"$info")"
      [ "$record" = "$(jq -cS '{P: .pkginfo.pkgname[0], V: .pkginfo.pkgver[0], A: .pkginfo.arch[0],
        S: (.size | tostring), I: .pkginfo.size[0], T: .pkginfo.pkgdesc[0], U: .pkginfo.url[0],
        L: .pkginfo.license[0], D: (.pkginfo.depend | join(" ")), C: .checksum}' <<<"$entry")" ] ||
        fail "$arch APKINDEX: wrong entry for ${file##*/}: $record"
    done
    [ "$(jq '.records | length' <<<"$info")" = "$count" ] || fail "$arch APKINDEX lists other than the $count files"
  done
}

if [ -n "$nfpm" ] && command -v openssl >/dev/null 2>&1; then
  mkdir -p "$tmp/apks"
  openssl genrsa -out "$tmp/apk.pem" "$APK_KEY_BITS" 2>/dev/null &&
    openssl genrsa -out "$tmp/apk-other.pem" "$APK_KEY_BITS" 2>/dev/null &&
    openssl pkey -in "$tmp/apk.pem" -pubout -out "$tmp/apk.pub" 2>/dev/null || fail "fixture: no apk key"
  signed=(--apk-key "$tmp/apk.pem")
  declare -A apks=()
  for version in 0.0.1 "$OLDEST" "$SIXTH" "${KEPT[@]}"; do
    make_apk "$version" amd64 "$tmp/apk.pem"; apks[$version]="$apk"
  done
  make_apk 0.0.1 arm64 "$tmp/apk.pem"; apk_arm="$apk"

  apk_site="$tmp/www6/site"; mkdir -p "$tmp/www6"
  must_build "new site with all three formats" "$apk_site" "${signed[@]}" \
    "${debs[0.0.10]}" "${rpms[0.0.10]}" "${apks[0.0.10]}" "$apk_arm"
  if [ -d "$apk_site" ]; then
    holds "$apk_site" "$DEB_DIR" .deb "${debs[0.0.10]}"
    holds "$apk_site" rpm/x86_64 .rpm "${rpms[0.0.10]}"
    holds "$apk_site" "$APK_DIR/x86_64" .apk "${apks[0.0.10]}"
    holds "$apk_site" "$APK_DIR/aarch64" .apk "$apk_arm"
    check_apk_repo "$apk_site"
    check_apt "$apk_site"
    check_rpm "$apk_site"
    check_public "$apk_site"

    must_build "an apk beside the others" "$apk_site" "${signed[@]}" "${apks[0.0.9]}"
    must_build "the same apk again" "$apk_site" "${signed[@]}" "${apks[0.0.9]}"
    holds "$apk_site" "$APK_DIR/x86_64" .apk "${apks[0.0.10]}" "${apks[0.0.9]}"
    check_apk_repo "$apk_site"

    must_build "six apk versions" "$apk_site" "${signed[@]}" \
      "${apks[0.0.7]}" "${apks[0.0.8]}" "${apks[0.0.11]}" "${apks[$SIXTH]}"
    kept_apks=()
    for version in "${KEPT[@]}"; do kept_apks+=("${apks[$version]}"); done
    holds "$apk_site" "$APK_DIR/x86_64" .apk "${kept_apks[@]}"
    holds "$apk_site" "$APK_DIR/aarch64" .apk "$apk_arm"
    must_build "an apk older than the five" "$apk_site" "${signed[@]}" "${apks[$OLDEST]}"
    holds "$apk_site" "$APK_DIR/x86_64" .apk "${kept_apks[@]}"
    check_apk_repo "$apk_site"

    # Refusals: the needle is the file that is wrong.
    make_apk "$new" amd64 "$tmp/apk.pem"; good_apk="$apk"
    refused "an apk without --apk-key" "$apk_site" apk-key "$key" "$good_apk"
    refused "an --apk-key that is not there" "$apk_site" no-such.pem "$key" --apk-key "$tmp/no-such.pem" "$good_apk"
    make_apk "$new" arm64 ""
    refused "an unsigned apk" "$apk_site" "${apk##*/}" "$key" "${signed[@]}" "$good_apk" "$apk"
    make_apk "$new" arm64 "$tmp/apk-other.pem"
    refused "an apk signed with another key" "$apk_site" "${apk##*/}" "$key" "${signed[@]}" "$good_apk" "$apk"
    rc_apk="$tmp/apks/agent-kit-0.0.13-r1.x86_64.apk"
    make_apk "0.0.13-rc1" amd64 "$tmp/apk.pem" agent-kit first "$rc_apk"
    refused "an rc apk" "$apk_site" "${rc_apk##*/}" "$key" "${signed[@]}" "$rc_apk"
    refused "an rc apk on a site that is not there" "$tmp/www7/site" "${rc_apk##*/}" "$key" "${signed[@]}" "$rc_apk"
    make_apk "$new" amd64 "$tmp/apk.pem" other-tool first "$tmp/apks/agent-kit-0.0.14-r1.x86_64.apk"
    refused "an apk of another name" "$apk_site" "${apk##*/}" "$key" "${signed[@]}" "$apk"
    make_apk "$new" arm7 "$tmp/apk.pem"
    refused "an apk for another architecture" "$apk_site" "${apk##*/}" "$key" "${signed[@]}" "$apk"
    make_apk 0.0.9 amd64 "$tmp/apk.pem" agent-kit second "$tmp/other/agent-kit-0.0.9-r1.x86_64.apk"
    refused "an apk version that is there with other contents" "$apk_site" "${apk##*/}" "$key" "${signed[@]}" "$apk"
    base_path="$PATH"
    PATH="$(without openssl)"
    refused "no openssl" "$apk_site" openssl "$key" "${signed[@]}" "$good_apk"
    PATH="$base_path"
  fi
fi

# --- apt itself ------------------------------------------------------------------------------------------------------
if command -v apt-get >/dev/null 2>&1 && command -v apt-cache >/dev/null 2>&1; then
  apt_site="$tmp/www5/site"; apt_dir="$tmp/apt"; mkdir -p "$tmp/www5"
  # apt_private: an apt of our own, as this user, that knows one repository and trusts one key.
  apt_private() {
    rm -rf "${tmp:?}/apt"
    mkdir -p "$apt_dir"/state/lists/partial "$apt_dir"/cache/archives/partial "$apt_dir"/etc/{apt.conf.d,preferences.d,sources.list.d,trusted.gpg.d} "$apt_dir"/{log,download}
    : >"$apt_dir/status"
    cp "$apt_site/agent-kit.asc" "$apt_dir/agent-kit.asc"
    echo "deb [signed-by=$apt_dir/agent-kit.asc] copy:$apt_site/apt stable main" >"$apt_dir/etc/sources.list"
    cat >"$apt_dir/apt.conf" <<CONF
Dir::State "$apt_dir/state";
Dir::State::status "$apt_dir/status";
Dir::Cache "$apt_dir/cache";
Dir::Etc "$apt_dir/etc";
Dir::Log "$apt_dir/log";
APT::Architecture "$APT_ARCH";
APT::Architectures { "$APT_ARCH"; };
APT::Sandbox::User "";
APT::Update::Error-Mode "any";
Debug::NoLocking "true";
CONF
  }
  in_apt() { (cd "$apt_dir/download" && APT_CONFIG="$apt_dir/apt.conf" LC_ALL=C run_bounded "$@" 2>&1); }
  candidate() { in_apt apt-cache policy agent-kit | sed -n 's/^ *Candidate: //p'; }

  must_build "site for apt" "$apt_site" "${debs[0.0.9]}"
  if [ -f "$apt_site/agent-kit.asc" ]; then
    apt_private
    out="$(in_apt apt-get update)" || fail "apt-get update: $out"
    [ "$(candidate)" = 0.0.9-1 ] || fail "apt: candidate is '$(candidate)', expected 0.0.9-1"
    must_build "a newer version for apt" "$apt_site" "${debs[0.0.10]}"
    out="$(in_apt apt-get update)" || fail "apt-get update after a new version: $out"
    [ "$(candidate)" = 0.0.10-1 ] || fail "apt: the newer version is not the candidate: '$(candidate)'"
    out="$(in_apt apt-get download agent-kit)" || fail "apt-get download: $out"

    # An upload that stopped after the lists: by name they are another version's, by hash still this InRelease's.
    for f in "$apt_site/$DIST"/main/binary-*/Packages*; do echo "half uploaded" >"$f"; done
    apt_private
    out="$(in_apt apt-get update)" || fail "apt-get update with newer lists under the old InRelease: $out"
    [ "$(candidate)" = 0.0.10-1 ] || fail "apt did not take the list by its hash: candidate '$(candidate)'"

    # A deb of the same size with one byte changed, after the metadata was signed.
    for f in "$apt_site/$DEB_DIR"/*0.0.10*.deb; do
      printf '\377' | dd of="$f" bs=1 seek="$(($(stat -c %s "$f") - 1))" conv=notrunc status=none
    done
    rm -f "${apt_dir:?}"/download/*.deb
    ! out="$(in_apt apt-get download agent-kit)" || fail "apt took a deb with a changed byte: $out"

    apt_private
    perl -pi -e 's/^Suite: stable$/Suite: stablf/' "$apt_site/$DIST/InRelease"
    ! out="$(in_apt apt-get update)" || fail "apt-get update took a changed InRelease: $out"
    [ -z "$(candidate)" ] || fail "apt offers a package from a changed InRelease"
  fi
else
  incomplete "the check with apt itself, no apt-get on this computer"
fi

finish
