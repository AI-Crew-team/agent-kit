#!/usr/bin/env bash
# packaging/build-linux-packages and packaging/fetch-linux-tools, from a throwaway committed clone of this checkout.
# Nothing reaches the network. The refusals, the bundle, the config and the download checks always run, with stand-ins
# for the pinned archives. The packages themselves are built only when the real archives are at hand.
# Usage: bash tests/linux-package.test.sh
#   AGENT_KIT_TEST_LINUX_TOOLS: the folder packaging/fetch-linux-tools filled. Default: its default folder.
# reads: packaging LICENSE tests/linux/build.sh tests/linux/common.sh .github/workflows/linux-package-tests.yml
# shellcheck source=lib/dist.sh
source "$(dirname "$0")/lib/dist.sh"

readonly VERSION=v9.9.0 TEST_BUILD=v9.9.1-rc1 PLAIN=9.9.0 TEST_PLAIN='9.9.1~rc1' RPM_RELEASE=1
readonly OLD_1=v9.0.0 OLD_2=v9.0.1 OLD_RC=v9.0.2-rc1 NEWER=v10.0.0 SIDE=v9.5.0 OTHER_TAG=keep-me
readonly NFPM_ARM=nfpm_2.49.2_Linux_arm64.tar.gz NFPM_X86=nfpm_2.49.2_Linux_x86_64.tar.gz
readonly LEAKS_ARM=gitleaks_8.30.1_linux_arm64.tar.gz LEAKS_X86=gitleaks_8.30.1_linux_x64.tar.gz
readonly NFPM_ARM_SHA=c8fbda66464c76d0dff238ac6edbca5d818c14b333a10611f7dd9a492b7cefde
readonly NFPM_X86_SHA=494554fc9105c0bcea5c5e8e6cb9b4ac155ff5b22f27501c9e9e8d8803ca1c15
readonly LEAKS_ARM_SHA=e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080
readonly LEAKS_X86_SHA=551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb
readonly ARCHIVES=("$NFPM_ARM" "$NFPM_X86" "$LEAKS_ARM" "$LEAKS_X86")
readonly PINS=("$NFPM_ARM_SHA" "$NFPM_X86_SHA" "$LEAKS_ARM_SHA" "$LEAKS_X86_SHA")
readonly NFPM_URL=https://github.com/goreleaser/nfpm/releases/download/v2.49.2
readonly LEAKS_URL=https://github.com/gitleaks/gitleaks/releases/download/v8.30.1
readonly LEAKS_VERSION=8.30.1
readonly DEFAULT_URL=https://packages.ai-crew.dev OWN_URL=https://mirror.example.invalid/kit
readonly DEB_SOURCES=etc/apt/sources.list.d/agent-kit.sources
readonly RPM_REPO=etc/yum.repos.d/agent-kit.repo RPM_KEY=etc/pki/rpm-gpg/RPM-GPG-KEY-agent-kit
readonly DEB_DEPENDS=(bash ca-certificates curl git jq lsof 'nodejs (>= 18)' perl procps sqlite3)
readonly DEB_RECOMMENDS=(libnotify-bin libsecret-tools 'systemd-sysv | cron' 'wl-clipboard | xclip')
readonly RPM_REQUIRES=(bash git jq perl /usr/bin/shasum curl ca-certificates lsof /usr/bin/sqlite3 /usr/bin/ps
  findutils diffutils gawk "nodejs >= 18")
readonly APK_DEPENDS=(bash git jq perl perl-utils curl ca-certificates lsof sqlite "nodejs>=18" procps-ng coreutils
  findutils grep sed gawk diffutils tar)
readonly APK_RELEASE=r1 APK_KEY_NAME=agent-kit.rsa.pub APK_KEY_BITS=2048
readonly APK_SIGN_RE='^\.SIGN\.RSA(256)?\.agent-kit\.rsa\.pub$'
readonly APK_REPOSITORIES=etc/apk/repositories APK_KEY_FILE=etc/apk/keys/agent-kit.rsa.pub
readonly APK_LINE=https://packages.ai-crew.dev/apk/stable APK_UPDATE="apk -U upgrade"
readonly ZYPP_DIR=etc/zypp/repos.d ZYPP_REPO=etc/zypp/repos.d/agent-kit.repo
readonly REMOVED=0 UPGRADED=1
readonly RPM_RECOMMENDS=(cronie libnotify libsecret wl-clipboard)
readonly FLAG_CONFIG=1 FLAG_NOREPLACE=16
readonly MODE_RUN=0755 MODE_PLAIN=0644 EXIT_USAGE=2 NOTE_LINES=3 DOC_FILES=2 BUILD_GAP=1
readonly SHA_BITS=256 KEY_DIR_MODE=700 REFUSED_FIXED=3 EXPECTED_FIXED=2 PACKAGE_FIXED=5 BUILD_FIXED=2
readonly RELEASES_URL=https://github.com/AI-Crew-team/agent-kit/releases/latest
readonly UNSIGNED_RE='unsigned|not signed'
readonly DEAD_PROXY=http://127.0.0.1:1 STAND_IN=stand-in-nfpm-was-reached
readonly PASSPHRASE=test-passphrase-4711 KEY_BITS=rsa3072 KEY_USER="agent-kit test <kit@example.invalid>"
readonly SUBKEY_USER="agent-kit subkey test <subkey@example.invalid>"

tools="${AGENT_KIT_TEST_LINUX_TOOLS:-${XDG_CACHE_HOME:-$HOME/.cache}/agent-kit/linux-tools}"
asked_tools="${AGENT_KIT_TEST_LINUX_TOOLS:-}"

setup_home
# A caller's own values would reach the builds.
unset AGENT_KIT_BUNDLE NFPM_PASSPHRASE NFPM_RPM_PASSPHRASE XDG_CACHE_HOME
export GIT_ALLOW_PROTOCOL=file http_proxy="$DEAD_PROXY" https_proxy="$DEAD_PROXY" ALL_PROXY="$DEAD_PROXY"
reader="$src/tests/lib/rpm-read.py" apk_reader="$src/tests/lib/apk.py"
dist="$tmp/dist"
copy_checkout "$dist"
builder=packaging/build-linux-packages fetcher=packaging/fetch-linux-tools
[ -f "$dist/$builder" ] || { fail "there is no $builder"; finish; }
[ -f "$dist/$fetcher" ] || { fail "there is no $fetcher"; finish; }
[ -x "$dist/$builder" ] || fail "$builder is not executable"
[ -x "$dist/$fetcher" ] || fail "$fetcher is not executable"

# History: two older releases, a test version, a higher release and a tag that is none, and a release on a side branch.
next_commit() { echo "$1" >"$dist/kit/release-$1.txt"; git -C "$dist" add -A; gitc -C "$dist" commit -qm "$1"; }
gitc -C "$dist" tag "$OLD_1"
next_commit second
for tag in "$OLD_2" "$OLD_RC" "$NEWER" "$OTHER_TAG"; do gitc -C "$dist" tag "$tag"; done
git -C "$dist" checkout -q -b side; next_commit side; gitc -C "$dist" tag "$SIDE"
git -C "$dist" checkout -q main; next_commit third
commit="$(git -C "$dist" rev-parse HEAD)"
commit_time="$(git -C "$dist" log -1 --format=%ct)"
git -C "$dist" show "$commit:LICENSE" >"$tmp/kit-LICENSE"
git -C "$dist" show "$commit:packaging/linux/agent-kit.sh" >"$tmp/wrapper.committed" 2>/dev/null ||
  fail "there is no packaging/linux/agent-kit.sh"

sha() {
  local line
  if command -v sha256sum >/dev/null 2>&1; then line="$(sha256sum "$1")"; else line="$(shasum -a "$SHA_BITS" "$1")"; fi
  echo "${line%% *}"
}
lines_sorted() { LC_ALL=C sort | tr '\n' ' '; }
names() { local name; for name; do echo "$name"; done | lines_sorted; }
same() { [ "$2" = "$3" ] || fail "$1: expected '$2', got '$3'"; }
files_in() { [ ! -d "$1" ] || find "$1" -type f -o -type l; }

# The pinned hashes are written down in one file.
for pin in "${PINS[@]}"; do
  holders="$(cd "$dist/packaging" && grep -rl -- "$pin" . | lines_sorted)"
  case "$holders" in
    "./lib.sh "|"./fetch-linux-tools ") ;;
    *) fail "the pinned hash $pin must be in lib.sh or fetch-linux-tools only, found in: ${holders:-nowhere}" ;;
  esac
done

# --- stand-ins for the pinned archives --------------------------------------------------------------------------------
# The stand-in nfpm keeps the bundle the builder made and then fails, so a build with it shows the bundle and what a
# failed build leaves. A stand-in for the hash tools answers the pinned hash for exactly these four files.
standin="$tmp/standin" hashstub="$tmp/hashstub" table="$tmp/pins.table"
got="$tmp/got" scratch="$tmp/scratch"
mkdir -p "$standin" "$hashstub" "$got" "$scratch"
: >"$table"
for i in "${!ARCHIVES[@]}"; do
  archive="${ARCHIVES[$i]}" box="$tmp/box"
  mkdir -p "$box"
  echo "stand-in for $archive" >"$box/README.md"
  echo "stand-in licence" >"$box/LICENSE"
  case "$archive" in
    nfpm*)
      cat >"$box/nfpm" <<NFPM
#!/bin/sh
case "\$1" in --version|version) echo "nfpm version 2.49.2"; exit 0 ;; esac
: >"$got/$STAND_IN"
find "$scratch" "$tmp/refused" "\$PWD" -name agent-kit.bundle -exec cp {} "$got/agent-kit.bundle" \; 2>/dev/null
exit 1
NFPM
      chmod +x "$box/nfpm"
      tar -czf "$standin/$archive" -C "$box" README.md LICENSE nfpm ;;
    *)
      printf '#!/bin/sh\necho stand-in\n' >"$box/gitleaks"; chmod +x "$box/gitleaks"
      tar -czf "$standin/$archive" -C "$box" README.md LICENSE gitleaks ;;
  esac
  echo "$(cksum <"$standin/$archive")|${PINS[$i]}" >>"$table"
  rm -rf "$box"
done
for tool in sha256sum shasum; do
  real="$(command -v "$tool")" || continue
  cat >"$hashstub/$tool" <<STUB
#!/usr/bin/env bash
pinned() { local line; line="\$(grep -F -- "\$(cksum <"\$1")|" "$table")" && echo "\${line##*|}"; }
hash_of() { local out; pinned "\$1" && return; if [ "$tool" = shasum ]; then out="\$("$real" -a 256 "\$1")"; else out="\$("$real" "\$1")"; fi; echo "\${out%% *}"; }
check=0 quiet=0 files=()
while [ \$# -gt 0 ]; do
  case "\$1" in
    -a) shift ;;
    -c|--check) check=1 ;;
    --status|--quiet|-s) quiet=1 ;;
    -) ;;
    -*) ;;
    *) files+=("\$1") ;;
  esac
  shift
done
if [ "\$check" -eq 1 ]; then
  status=0
  while read -r want file; do
    file="\${file#\\*}"
    if [ -f "\$file" ] && [ "\$(hash_of "\$file")" = "\$want" ]; then [ "\$quiet" -eq 1 ] || echo "\$file: OK"
    else status=1; [ "\$quiet" -eq 1 ] || echo "\$file: FAILED"; fi
  done < <(cat "\${files[@]:-/dev/stdin}")
  exit \$status
fi
if [ \${#files[@]} -eq 0 ]; then
  in="\$(mktemp)"; cat >"\$in"; echo "\$(hash_of "\$in")  -"; rm -f "\$in"
else
  for file in "\${files[@]}"; do echo "\$(hash_of "\$file")  \$file"; done
fi
STUB
  chmod +x "$hashstub/$tool"
done

# build_in REPO ARGS...: the builder of that clone.
build_in() { local repo="$1"; shift; (cd "$repo" && TMPDIR="$scratch" run_bounded bash "$builder" "$@" </dev/null 2>&1); }
standin_build() { PATH="$hashstub:$PATH" build_in "$dist" "$@"; }

# --- the bundle -------------------------------------------------------------------------------------------------------
# check_bundle LABEL FILE VERSION: main at the commit, VERSION, the older releases of its history, nothing else.
check_bundle() {
  local label="$1" file="$2" version="$3" clone="$tmp/from-bundle" tag
  same "$label: the bundle's refs" \
    "$(names HEAD refs/heads/main "refs/tags/$OLD_1" "refs/tags/$OLD_2" "refs/tags/$version")" \
    "$(git ls-remote "$file" 2>&1 | awk '{ print $2 }' | grep -vF '^{}' | lines_sorted)"
  rm -rf "$clone"
  git clone -q -b main "$file" "$clone" 2>"$tmp/clone.err" ||
    { fail "$label: cannot clone the bundle: $(cat "$tmp/clone.err")"; return; }
  same "$label: main in the bundle" "$commit" "$(git -C "$clone" rev-parse main)"
  same "$label: the tag $version" "$commit" "$(git -C "$clone" rev-parse "$version^{commit}" 2>/dev/null)"
  for tag in "$OLD_1" "$OLD_2"; do
    same "$label: the tag $tag" "$(git -C "$dist" rev-parse "$tag^{commit}")" \
      "$(git -C "$clone" rev-parse "$tag^{commit}" 2>/dev/null)"
  done
}

refs_before="$(git -C "$dist" for-each-ref)"
for version in "$VERSION" "$TEST_BUILD"; do
  rm -rf "$got" "$tmp/refused"; mkdir -p "$got" "$tmp/refused"
  out="$(standin_build "$version" "$tmp/refused" --tools "$standin")" && fail "a failing nfpm does not fail the build"
  [ -z "$(files_in "$tmp/refused")" ] || fail "a failing nfpm leaves: $(files_in "$tmp/refused")"
  if [ -f "$got/agent-kit.bundle" ]; then check_bundle "$version" "$got/agent-kit.bundle" "$version"
  else fail "$version: the build never gave nfpm a bundle: $out"; fi
done
[ "$refs_before" = "$(git -C "$dist" for-each-ref)" ] || fail "the build changed the refs of the repository (a tag?)"

# --- refusals ---------------------------------------------------------------------------------------------------------
# refused LABEL REPO WORD ARGS...: the build fails, says WORD, never reaches nfpm and writes no file.
refused() {
  local label="$1" repo="$2" word="$3"; shift "$REFUSED_FIXED"
  rm -rf "$got" "$tmp/refused"; mkdir -p "$got" "$tmp/refused"
  out="$(PATH="$hashstub:$PATH" build_in "$repo" "$@")" && fail "$label: not refused"
  contains "$label" "$word" "$out"
  [ ! -e "$got/$STAND_IN" ] || fail "$label: refused only after nfpm ran"
  [ -z "$(files_in "$tmp/refused")" ] || fail "$label: it left $(files_in "$tmp/refused")"
}
args=("$tmp/refused" --tools "$standin")
out="$(standin_build)"; ok_exit "no arguments" "$EXIT_USAGE" $?
out="$(standin_build "$VERSION" "${args[@]}" --nonsense x)"; ok_exit "an unknown option" "$EXIT_USAGE" $?
refused "a version without v" "$dist" version "$PLAIN" "${args[@]}"
refused "a version that is not vX.Y.Z" "$dist" version v9.9 "${args[@]}"
echo change >>"$dist/README.md"
refused "a changed tracked file" "$dist" uncommitted "$VERSION" "${args[@]}"
git -C "$dist" add README.md
refused "a staged change" "$dist" uncommitted "$VERSION" "${args[@]}"
git -C "$dist" reset -q --hard
echo new >"$dist/untracked.txt"
refused "an untracked file" "$dist" uncommitted "$VERSION" "${args[@]}"
rm "$dist/untracked.txt"
git clone -q --depth 1 "file://$dist" "$tmp/shallow"
refused "a shallow clone" "$tmp/shallow" shallow "$VERSION" "${args[@]}"
gitc -C "$dist" tag "$VERSION" "$commit~1"
refused "a tag on another commit" "$dist" "another commit" "$VERSION" "${args[@]}"
git -C "$dist" tag -d "$VERSION" >/dev/null
rm -rf "$got" "$tmp/refused"; mkdir -p "$got" "$tmp/refused"
echo mine >"$tmp/refused/agent-kit_$PLAIN-1_arm64.deb"
out="$(standin_build "$VERSION" "${args[@]}")" && fail "an existing output is not refused"
contains "an existing output" exists "$out"
same "the existing output" mine "$(cat "$tmp/refused/agent-kit_$PLAIN-1_arm64.deb")"

# The keys here are not real: the builder only has to tell a public one from a private one.
armor() { printf -- '-----BEGIN PGP %s KEY BLOCK-----\n\n%s\n%s\n=abcd\n-----END PGP %s KEY BLOCK-----\n' \
  "$1" mQINBGRlbW9kZW1vZGVtb2RlbW9kZW1v ZGVtb2RlbW9kZW1vZGVtb2RlbW9kZW1v "$1"; }
public_key="$tmp/public.asc"
armor PUBLIC >"$public_key"
armor PRIVATE >"$tmp/private.asc"
cat "$public_key" "$tmp/private.asc" >"$tmp/both.asc"
refused "a private key as the repository key" "$dist" private "$VERSION" "${args[@]}" --repo-key "$tmp/private.asc"
refused "a file with a private key behind a public one" "$dist" private "$VERSION" "${args[@]}" \
  --repo-key "$tmp/both.asc"
refused "a repository key that is not there" "$dist" none.asc "$VERSION" "${args[@]}" --repo-key "$tmp/none.asc"
refused "an apk key that is not there" "$dist" none.pem "$VERSION" "${args[@]}" --apk-sign-key "$tmp/none.pem"
rm -rf "$got" "$tmp/refused"; mkdir -p "$got" "$tmp/refused"
echo mine >"$tmp/refused/agent-kit-$PLAIN-$APK_RELEASE.aarch64.apk"
out="$(standin_build "$VERSION" "${args[@]}")" && fail "an existing apk is not refused"
contains "an existing apk" exists "$out"
same "the existing apk" mine "$(cat "$tmp/refused/agent-kit-$PLAIN-$APK_RELEASE.aarch64.apk")"

# An archive that is not the pinned one. The real hash tools refuse every stand-in.
rm -rf "$got" "$tmp/refused"; mkdir -p "$got" "$tmp/refused"
out="$(build_in "$dist" "$VERSION" "${args[@]}")" && fail "archives with a wrong hash are not refused"
[ ! -e "$got/$STAND_IN" ] || fail "an archive with a wrong hash was run"
[ -z "$(files_in "$tmp/refused")" ] || fail "a wrong hash leaves: $(files_in "$tmp/refused")"
rm -rf "$got" "$tmp/refused"; mkdir -p "$got" "$tmp/refused" "$tmp/empty"
out="$(standin_build "$VERSION" "$tmp/refused" --tools "$tmp/empty")" && fail "a tools folder without archives passes"
[ -z "$(files_in "$tmp/refused")" ] || fail "no archives leaves: $(files_in "$tmp/refused")"

# --- the config -------------------------------------------------------------------------------------------------------
config="$dist/packaging/linux/nfpm.yaml"
if [ -f "$config" ]; then
  for name in jq lsof procps procps-ng sqlite3 sqlite ca-certificates nodejs /usr/bin/shasum /usr/bin/sqlite3 \
    /usr/bin/ps perl-utils coreutils findutils gawk diffutils cron cronie libsecret-tools libsecret \
    wl-clipboard xclip libnotify-bin libnotify; do
    grep -q -- "$name" "$config" || fail "nfpm.yaml does not name $name"
  done
else
  fail "there is no packaging/linux/nfpm.yaml"
fi

# check_note LABEL SCRIPT [REPO-FILE]: three short lines, and the home folder stays as it was. The script runs with /etc
# moved into an empty folder, which holds REPO-FILE when one is named: the package's repository file at install time,
# or for Alpine the repository line and key that the user added before the install.
check_note() {
  local label="$1" script="$2" repo_file="${3:-}" root="$tmp/note-root" before said
  rm -rf "$root"; mkdir -p "$root/etc" "$tmp/note-home/.local/bin"
  local path="$PATH"
  [ -z "$repo_file" ] || { mkdir -p "$(dirname "$root/$repo_file")"; echo repository >"$root/$repo_file"; }
  if [ "$repo_file" = "$APK_REPOSITORIES" ]; then
    mkdir -p "$(dirname "$root/$APK_KEY_FILE")" "$tmp/apk-bin"
    echo "$APK_LINE" >"$root/$repo_file"; echo key >"$root/$APK_KEY_FILE"; echo 3.22.0 >"$root/etc/alpine-release"
    printf '#!/bin/sh\nexit 0\n' >"$tmp/apk-bin/apk"; chmod +x "$tmp/apk-bin/apk"
    path="$tmp/apk-bin:$PATH"
  fi
  sed "s|/etc/|$root/etc/|g" "$script" >"$tmp/note.sh"
  echo old >"$tmp/note-home/.local/bin/agent-kit"
  before="$(snapshot "$tmp/note-home")"
  said="$(cd "$tmp/note-home" && PATH="$path" HOME="$tmp/note-home" run_bounded sh "$tmp/note.sh" configure </dev/null 2>&1)"
  ok_exit "$label" 0 $?
  same "$label: lines" "$NOTE_LINES" "$(grep -c . <<<"$said")"
  contains "$label" "/usr/bin/agent-kit" "$said"
  if [ -z "$repo_file" ]; then contains "$label: where a newer package is" "$RELEASES_URL" "$said"
  else
    lacks "$label: a repository brings the updates" "$RELEASES_URL" "$said"
    grep -qi update <<<"$said" || fail "$label: nothing about updates: $said"
  fi
  [ "$repo_file" != "$APK_REPOSITORIES" ] || contains "$label: how to update" "$APK_UPDATE" "$said"
  [ "$before" = "$(snapshot "$tmp/note-home")" ] || fail "$label changed the home folder"
}
note="$dist/packaging/linux/postinstall.sh"
if [ -f "$note" ]; then
  check_note "postinstall without a repository" "$note"
  check_note "postinstall with the apt repository" "$note" "$DEB_SOURCES"
  check_note "postinstall with the rpm repository" "$note" "$RPM_REPO"
  check_note "postinstall on Alpine with the repository" "$note" "$APK_REPOSITORIES"
else fail "there is no packaging/linux/postinstall.sh"; fi

# --- the repository file for zypper -----------------------------------------------------------------------------------
# zypp_root [folder] [repo]: an empty /etc, with zypper's folder and the package's repository file when asked for.
zypp="$tmp/zypp-root"
zypp_root() {
  local part
  rm -rf "$zypp"; mkdir -p "$zypp/etc"
  for part; do
    case "$part" in
      folder) mkdir -p "$zypp/$ZYPP_DIR" ;;
      repo) mkdir -p "$(dirname "$zypp/$RPM_REPO")"; printf '[agent-kit]\n' >"$zypp/$RPM_REPO" ;;
    esac
  done
}
# scriptlet SCRIPT ARG: runs a package script with /etc moved into $zypp. Sets said.
scriptlet() {
  sed "s|/etc/|$zypp/etc/|g" "$1" >"$tmp/scriptlet.sh"
  said="$(run_bounded sh "$tmp/scriptlet.sh" "$2" </dev/null 2>&1)"
  ok_exit "$(basename "$1") $2: $said" 0 $?
}
linked() { [ -L "$zypp/$ZYPP_REPO" ] && [ "$zypp/$ZYPP_REPO" -ef "$zypp/$RPM_REPO" ]; }
# check_zypp LABEL POSTINSTALL POSTREMOVE
check_zypp() {
  local label="$1" install="$2" remove="$3" before arg
  zypp_root folder repo
  scriptlet "$install" "$UPGRADED"
  linked || fail "$label: no link to the repository file in $ZYPP_DIR"
  scriptlet "$install" "$((UPGRADED + 1))"
  linked || fail "$label: the link is gone after an upgrade's postinstall"
  scriptlet "$remove" "$UPGRADED"
  linked || fail "$label: an upgrade's postremove took the link away"
  echo other >"$zypp/$ZYPP_DIR/other.repo"
  rm "$zypp/$RPM_REPO"      # rpm has removed the package's own files by then
  scriptlet "$remove" "$REMOVED"
  [ ! -L "$zypp/$ZYPP_REPO" ] && [ ! -e "$zypp/$ZYPP_REPO" ] || fail "$label: a removal leaves the link"
  [ -f "$zypp/$ZYPP_DIR/other.repo" ] || fail "$label: a removal took another repository file"

  zypp_root repo
  scriptlet "$install" "$UPGRADED"
  [ ! -e "$zypp/etc/zypp" ] || fail "$label: made a zypper folder where there was none"
  scriptlet "$remove" "$REMOVED"
  zypp_root folder
  scriptlet "$install" "$UPGRADED"
  [ ! -L "$zypp/$ZYPP_REPO" ] && [ ! -e "$zypp/$ZYPP_REPO" ] || fail "$label: a link without a repository file"

  # What the user has at that name stays, at install and at removal.
  zypp_root folder repo
  echo mine >"$zypp/$ZYPP_REPO"
  scriptlet "$install" "$UPGRADED"
  [ ! -L "$zypp/$ZYPP_REPO" ] && [ "$(cat "$zypp/$ZYPP_REPO")" = mine ] || fail "$label: replaced the user's file"
  scriptlet "$remove" "$REMOVED"
  [ -f "$zypp/$ZYPP_REPO" ] || fail "$label: removed the user's file"
  zypp_root folder repo
  ln -s "$zypp/etc/elsewhere.repo" "$zypp/$ZYPP_REPO"
  before="$(readlink "$zypp/$ZYPP_REPO")"
  scriptlet "$install" "$UPGRADED"
  same "$label: the user's link at install" "$before" "$(readlink "$zypp/$ZYPP_REPO")"
  scriptlet "$remove" "$REMOVED"
  same "$label: the user's link at removal" "$before" "$(readlink "$zypp/$ZYPP_REPO")"

  zypp_root
  for arg in remove upgrade purge; do scriptlet "$remove" "$arg"; done
}
unnote="$dist/packaging/linux/postremove.sh"
if [ -f "$unnote" ] && [ -f "$note" ]; then check_zypp "the scripts" "$note" "$unnote"
else
  fail "there is no packaging/linux/postremove.sh"
  zypp_root folder repo
  [ ! -f "$note" ] || scriptlet "$note" "$UPGRADED"
  linked || fail "postinstall: no link to the repository file in $ZYPP_DIR"
fi

# --- packaging/fetch-linux-tools --------------------------------------------------------------------------------------
serve="$tmp/serve" netstub="$tmp/netstub" asked="$tmp/urls.log"
mkdir -p "$serve" "$netstub"
# A curl and a wget that serve from a folder, by the address's file name.
for tool in curl wget; do
  cat >"$netstub/$tool" <<NET
#!/usr/bin/env bash
url="" to="" named=0
while [ \$# -gt 0 ]; do
  case "\$1" in
    https://*|http://*) url="\$1" ;;
    --output|--output-document) to="\$2"; shift ;;
    --output=*|--output-document=*) to="\${1#*=}" ;;
    --remote-name) named=1 ;;
    --*) ;;
    -*) case "$tool\$1" in
          curl-*o|wget-*O) to="\$2"; shift ;;
          curl-*O*) named=1 ;;
        esac ;;
  esac
  shift
done
echo "\$url" >>"$asked"
[ "$tool" != wget ] || [ -n "\$to" ] || named=1
[ "\$named" -eq 0 ] || to="\${url##*/}"
[ -f "$serve/\${url##*/}" ] || exit 22
if [ -n "\$to" ] && [ "\$to" != - ]; then cp "$serve/\${url##*/}" "\$to"; else cat "$serve/\${url##*/}"; fi
NET
  chmod +x "$netstub/$tool"
done
fetch() { : >"$asked"; (cd "$tmp/proj" && PATH="$netstub:$PATH" run_bounded bash "$dist/$fetcher" "$@" </dev/null 2>&1); }

for archive in "${ARCHIVES[@]}"; do echo "not the release" >"$serve/$archive"; done
out="$(fetch "$tmp/bad")" && fail "a download with a wrong hash passes"
[ -s "$asked" ] || fail "nothing was downloaded: $out"
[ -z "$(files_in "$tmp/bad")" ] || fail "a download with a wrong hash stays: $(files_in "$tmp/bad")"

# --- the real archives ------------------------------------------------------------------------------------------------
missing=""
for i in "${!ARCHIVES[@]}"; do
  file="$tools/${ARCHIVES[$i]}"
  [ -f "$file" ] && [ "$(sha "$file")" = "${PINS[$i]}" ] || missing="$missing ${ARCHIVES[$i]}"
done
if [ -n "$missing" ]; then
  [ -z "$asked_tools" ] || fail "AGENT_KIT_TEST_LINUX_TOOLS=$asked_tools lacks:$missing"
  incomplete "the packages (contents, dependencies, repository files, signing, a complete download, a start from the unpacked package): no pinned archives in $tools; run packaging/fetch-linux-tools"
  finish
fi

# One file that is wrong and cannot be replaced: it is deleted, the good ones stay.
mkdir -p "$tmp/stale"; cp "${ARCHIVES[@]/#/$tools/}" "$tmp/stale/"
echo "old and wrong" >"$tmp/stale/$LEAKS_ARM"
out="$(fetch "$tmp/stale")" && fail "a wrong file with a wrong download passes"
[ ! -e "$tmp/stale/$LEAKS_ARM" ] || fail "a wrong file stays"
for archive in "$NFPM_ARM" "$NFPM_X86" "$LEAKS_X86"; do
  cmp -s "$tools/$archive" "$tmp/stale/$archive" || fail "a good $archive did not stay"
done

# A complete download, then a second run that needs none.
cp "${ARCHIVES[@]/#/$tools/}" "$serve/"
wanted_urls="$(names "$NFPM_URL/$NFPM_ARM" "$NFPM_URL/$NFPM_X86" "$LEAKS_URL/$LEAKS_ARM" "$LEAKS_URL/$LEAKS_X86")"
out="$(fetch "$tmp/fetched")"; ok_exit "fetch into a folder" 0 $?
same "fetch: addresses" "$wanted_urls" "$(lines_sorted <"$asked")"
for archive in "${ARCHIVES[@]}"; do cmp -s "$tools/$archive" "$tmp/fetched/$archive" || fail "fetch: $archive differs"; done
out="$(fetch "$tmp/fetched")"; ok_exit "fetch again" 0 $?
[ ! -s "$asked" ] || fail "fetch again downloads what is there: $(cat "$asked")"
out="$(fetch)"; ok_exit "fetch into the default folder" 0 $?
[ -f "$home/.cache/agent-kit/linux-tools/$NFPM_ARM" ] || fail "fetch: nothing in ~/.cache/agent-kit/linux-tools"
out="$(XDG_CACHE_HOME="$tmp/xdg" fetch)"; ok_exit "fetch with XDG_CACHE_HOME" 0 $?
[ -f "$tmp/xdg/agent-kit/linux-tools/$NFPM_ARM" ] || fail "fetch: nothing under XDG_CACHE_HOME"

# --- reading the packages ---------------------------------------------------------------------------------------------
read_rpm() { python3 -I "$reader" "$@"; }
# deb_part DEB control|data: that tar archive of a deb, on standard output.
deb_part() {
  local member
  if command -v dpkg-deb >/dev/null 2>&1; then
    if [ "$2" = data ]; then dpkg-deb --fsys-tarfile "$1"; else dpkg-deb --ctrl-tarfile "$1"; fi
    return
  fi
  member="$(ar t "$1" | grep "^$2\.tar")"
  ar p "$1" "$member"
}
# unpack_deb DEB DIR: DIR/control and DIR/data, and DIR/list with "type mode uid gid mtime path" for the data.
unpack_deb() {
  rm -rf "$2"; mkdir -p "$2/control" "$2/data"
  deb_part "$1" control >"$2/control.tar"; deb_part "$1" data >"$2/data.tar"
  tar -xf "$2/control.tar" -C "$2/control"; tar -xf "$2/data.tar" -C "$2/data"
  python3 -I -c 'import sys, tarfile
for m in tarfile.open(sys.argv[1]):
    print("d" if m.isdir() else "f", "%04o" % m.mode, m.uid, m.gid, int(m.mtime), m.name.removeprefix("./"))' \
    "$2/data.tar" >"$2/list"
}
field() { sed -n "s/^$2: //p" "$1/control/control"; }
relations_of() { tr ',' '\n' <<<"$1" | sed 's/^ *//; s/ *$//' | lines_sorted; }

# What the two package kinds share: the files under DIR, and the pinned gitleaks of ARCH_ARCHIVE.
check_tree() {
  local label="$1" dir="$2" leaks="$3" box="$tmp/leaks-box" doc found_kit=0 found_leaks=0
  cmp -s "$tmp/wrapper.committed" "$dir/usr/bin/agent-kit" || fail "$label: /usr/bin/agent-kit is not the committed wrapper"
  rm -rf "$box"; mkdir -p "$box"; tar -xzf "$tools/$leaks" -C "$box" gitleaks LICENSE
  cmp -s "$box/gitleaks" "$dir/usr/lib/agent-kit/bin/gitleaks" || fail "$label: gitleaks is not the one of $leaks"
  for doc in "$dir/usr/share/doc/agent-kit"/*; do
    ! cmp -s "$doc" "$tmp/kit-LICENSE" || found_kit=1
    ! cmp -s "$doc" "$box/LICENSE" || found_leaks=1
  done
  [ "$found_kit" -eq 1 ] || fail "$label: the kit's LICENSE is not in usr/share/doc/agent-kit"
  [ "$found_leaks" -eq 1 ] || fail "$label: the gitleaks licence is not in usr/share/doc/agent-kit"
  check_bundle "$label" "$dir/usr/share/agent-kit/agent-kit.bundle" "$4"
}
# expected_files LABEL PATHS EXTRA...: the files are the wrapper, gitleaks, the bundle, two licences and EXTRA.
expected_files() {
  local label="$1" paths="$2" rest; shift "$EXPECTED_FIXED"
  same "$label: files" "$(names usr/bin/agent-kit usr/lib/agent-kit/bin/gitleaks usr/share/agent-kit/agent-kit.bundle "$@")" \
    "$(grep -v '^usr/share/doc/agent-kit/' <<<"$paths" | lines_sorted)"
  rest="$(grep -c '^usr/share/doc/agent-kit/' <<<"$paths")"
  same "$label: licence files" "$DOC_FILES" "$rest"
}

# check_deb FILE ARCH LEAKS VERSION_TEXT TAG REPO-PATHS...
check_deb() {
  local file="$1" arch="$2" leaks="$3" full="$4" tag="$5" dir="$tmp/deb-$2" label; shift "$PACKAGE_FIXED"
  label="$(basename "$file")"
  [ -f "$file" ] || { fail "there is no $label"; return; }
  unpack_deb "$file" "$dir"
  same "$label: Package" agent-kit "$(field "$dir" Package)"
  same "$label: Version" "$full-1" "$(field "$dir" Version)"
  same "$label: Architecture" "$arch" "$(field "$dir" Architecture)"
  same "$label: Depends" "$(names "${DEB_DEPENDS[@]}")" "$(relations_of "$(field "$dir" Depends)")"
  same "$label: Recommends" "$(names "${DEB_RECOMMENDS[@]}")" "$(relations_of "$(field "$dir" Recommends)")"
  expected_files "$label" "$(awk '$1 == "f" { print $6 }' "$dir/list")" "$@"
  same "$label: owners" "0 0" "$(awk '{ print $3, $4 }' "$dir/list" | LC_ALL=C sort -u | tr '\n' ' ' | sed 's/ $//')"
  same "$label: file times" "$commit_time" "$(awk '$1 == "f" { print $5 }' "$dir/list" | LC_ALL=C sort -u)"
  same "$label: mode of the command" "$MODE_RUN" "$(awk '$6 == "usr/bin/agent-kit" { print $2 }' "$dir/list")"
  same "$label: mode of gitleaks" "$MODE_RUN" \
    "$(awk '$6 == "usr/lib/agent-kit/bin/gitleaks" { print $2 }' "$dir/list")"
  check_tree "$label" "$dir/data" "$leaks" "$tag"
  if [ -f "$dir/control/postinst" ]; then check_note "$label: postinst" "$dir/control/postinst"
  else fail "$label: no postinst"; fi
}

read_apk() { python3 -I "$apk_reader" "$@"; }
# check_apk FILE ARCH LEAKS VERSION_TEXT TAG: an apk never carries a repository file or a key.
check_apk() {
  local file="$1" arch="$2" leaks="$3" full="${4/\~/_}" tag="$5" dir="$tmp/apk-$2" label info files
  label="$(basename "$file")"
  [ -f "$file" ] || { fail "there is no $label"; return; }
  info="$(read_apk info "$file")" || { fail "$label: cannot be read"; return; }
  same "$label: pkgname" agent-kit "$(jq -r '.pkginfo.pkgname[]' <<<"$info")"
  same "$label: pkgver" "$full-$APK_RELEASE" "$(jq -r '.pkginfo.pkgver[]' <<<"$info")"
  same "$label: arch" "$arch" "$(jq -r '.pkginfo.arch[]' <<<"$info")"
  same "$label: depends" "$(names "${APK_DEPENDS[@]}")" "$(jq -r '.pkginfo.depend[]' <<<"$info" | lines_sorted)"
  same "$label: datahash" "$(jq -r .datahash <<<"$info")" "$(jq -r '.pkginfo.datahash[]' <<<"$info")"
  files="$(jq -r '.files[] | select(.dir | not) | .path' <<<"$info")"
  expected_files "$label" "$files"
  same "$label: owners" "0 0" "$(jq -r '.files[] | "\(.uid) \(.gid)"' <<<"$info" | LC_ALL=C sort -u)"
  same "$label: file times" "$commit_time" "$(jq -r '.files[] | select(.dir | not) | .mtime' <<<"$info" | LC_ALL=C sort -u)"
  same "$label: mode of the command" "$MODE_RUN" "$(jq -r '.files[] | select(.path == "usr/bin/agent-kit") | .mode' <<<"$info")"
  same "$label: mode of gitleaks" "$MODE_RUN" \
    "$(jq -r '.files[] | select(.path == "usr/lib/agent-kit/bin/gitleaks") | .mode' <<<"$info")"
  rm -rf "$dir"; mkdir -p "$dir"
  read_apk extract "$file" "$dir" || { fail "$label: cannot be unpacked"; return; }
  check_tree "$label" "$dir" "$leaks" "$tag"
  jq -r '.scripts[".post-install"] // empty' <<<"$info" >"$tmp/apk-post-install"
  if [ -s "$tmp/apk-post-install" ]; then
    same "$label: the postinstall's shell" "#!/bin/sh" "$(head -n 1 "$tmp/apk-post-install")"
    check_note "$label: post-install" "$tmp/apk-post-install" "$APK_REPOSITORIES"
  else fail "$label: no post-install script"; fi
}

# check_rpm FILE ARCH LEAKS VERSION_TEXT TAG REPO-PATHS...
check_rpm() {
  local file="$1" arch="$2" leaks="$3" full="$4" tag="$5" dir="$tmp/rpm-$2" label info host; shift "$PACKAGE_FIXED"
  label="$(basename "$file")"
  [ -f "$file" ] || { fail "there is no $label"; return; }
  info="$(read_rpm header "$file")" || { fail "$label: cannot be read"; return; }
  same "$label: name" agent-kit "$(jq -r .name <<<"$info")"
  same "$label: version" "$full" "$(jq -r .version <<<"$info")"
  same "$label: release" "$RPM_RELEASE" "$(jq -r .release <<<"$info")"
  same "$label: arch" "$arch" "$(jq -r .arch <<<"$info")"
  # rpmlib(...) entries are the format's own.
  same "$label: Requires" "$(names "${RPM_REQUIRES[@]}")" \
    "$(jq -r '.requires[] | select(startswith("rpmlib(") | not)' <<<"$info" | lines_sorted)"
  same "$label: Recommends" "$(names "${RPM_RECOMMENDS[@]}")" \
    "$(jq -r '.recommends[]' <<<"$info" | lines_sorted)"
  host="$(hostname)"
  [ "$host" = localhost ] || [ "$(jq -r .buildhost <<<"$info")" != "$host" ] ||
    fail "$label: carries the build machine's host name"
  expected_files "$label" "$(jq -r '.files[] | select(.dir | not) | .path[1:]' <<<"$info")" "$@"
  same "$label: owners" root:root "$(jq -r '.files[].owner' <<<"$info" | LC_ALL=C sort -u)"
  same "$label: file times" "$commit_time" "$(jq -r '.files[] | select(.dir | not) | .mtime' <<<"$info" | LC_ALL=C sort -u)"
  same "$label: mode of the command" "$MODE_RUN" "$(jq -r '.files[] | select(.path == "/usr/bin/agent-kit") | .mode' <<<"$info")"
  same "$label: mode of gitleaks" "$MODE_RUN" \
    "$(jq -r '.files[] | select(.path == "/usr/lib/agent-kit/bin/gitleaks") | .mode' <<<"$info")"
  contains "$label: postinstall" "/usr/bin/agent-kit" "$(jq -r .postinstall <<<"$info")"
  jq -r .postinstall <<<"$info" >"$tmp/rpm-postinstall"
  jq -r .postremove <<<"$info" >"$tmp/rpm-postremove"
  if [ -n "$(jq -r .postremove <<<"$info")" ]; then check_zypp "$label" "$tmp/rpm-postinstall" "$tmp/rpm-postremove"
  else fail "$label: no postremove script"; fi
  rm -rf "$dir"; mkdir -p "$dir"
  read_rpm extract "$file" "$dir" || { fail "$label: cannot be unpacked"; return; }
  check_tree "$label" "$dir" "$leaks" "$tag"
}

# outputs PLAIN_VERSION: the six names of a build. apk writes a test version with _ where deb and rpm have ~.
outputs() {
  printf '%s\n' "agent-kit_$1-1_amd64.deb" "agent-kit_$1-1_arm64.deb" \
    "agent-kit-$1-1.x86_64.rpm" "agent-kit-$1-1.aarch64.rpm" \
    "agent-kit-${1/\~/_}-$APK_RELEASE.x86_64.apk" "agent-kit-${1/\~/_}-$APK_RELEASE.aarch64.apk"
}
# check_outputs DIR VERSION_TEXT SAID: the six files, their copies in latest/, and a SHA-256 line for each.
check_outputs() {
  local dir="$1" full="$2" said="$3" name copy
  # shellcheck disable=SC2046  # six names without spaces
  same "$full: output files" \
    "$(names $(outputs "$full") latest/agent-kit_{amd64,arm64}.deb latest/agent-kit.{x86_64,aarch64}.{rpm,apk})" \
    "$(cd "$dir" && find . -type f | sed 's|^\./||' | lines_sorted)"
  for name in $(outputs "$full"); do
    case "$name" in
      *.deb) copy="latest/agent-kit_${name##*_}" ;;
      *.apk) name="${name%.apk}" copy="latest/agent-kit.${name##*.}.apk" name="$name.apk" ;;
      *) copy="latest/agent-kit.${name#*-1.}" ;;
    esac
    [ -f "$dir/$name" ] || continue
    cmp -s "$dir/$name" "$dir/$copy" || fail "$copy is not a copy of $name"
    contains "$full: the SHA-256 of $name" "$(sha "$dir/$name")" "$said"
  done
}
real_build() { local version="$1" dir="$2"; shift "$BUILD_FIXED"; build_in "$dist" "$version" "$dir" --tools "$tools" "$@"; }
# check_all DIR VERSION_TEXT TAG REPO?: the six packages. With REPO, the deb and rpm carry the repository files.
check_all() {
  local dir="$1" full="$2" tag="$3" deb_extra=() rpm_extra=()
  [ -z "${4:-}" ] || { deb_extra=("$DEB_SOURCES"); rpm_extra=("$RPM_REPO" "$RPM_KEY"); }
  check_deb "$dir/agent-kit_$full-1_amd64.deb" amd64 "$LEAKS_X86" "$full" "$tag" ${deb_extra[@]+"${deb_extra[@]}"}
  check_deb "$dir/agent-kit_$full-1_arm64.deb" arm64 "$LEAKS_ARM" "$full" "$tag" ${deb_extra[@]+"${deb_extra[@]}"}
  check_rpm "$dir/agent-kit-$full-1.x86_64.rpm" x86_64 "$LEAKS_X86" "$full" "$tag" ${rpm_extra[@]+"${rpm_extra[@]}"}
  check_rpm "$dir/agent-kit-$full-1.aarch64.rpm" aarch64 "$LEAKS_ARM" "$full" "$tag" ${rpm_extra[@]+"${rpm_extra[@]}"}
  check_apk "$dir/agent-kit-${full/\~/_}-$APK_RELEASE.x86_64.apk" x86_64 "$LEAKS_X86" "$full" "$tag"
  check_apk "$dir/agent-kit-${full/\~/_}-$APK_RELEASE.aarch64.apk" aarch64 "$LEAKS_ARM" "$full" "$tag"
}

# --- the packages -----------------------------------------------------------------------------------------------------
# Changes that git status does not show: what is packaged must come from the commit, not from the work tree.
for path in packaging/linux/agent-kit.sh LICENSE; do
  git -C "$dist" update-index --assume-unchanged "$path"
  echo "# only in the work tree" >>"$dist/$path"
done
refs_before="$(git -C "$dist" for-each-ref)"
said="$(real_build "$VERSION" "$tmp/out")"; ok_exit "build" 0 $?
grep -qiE -- "$UNSIGNED_RE" <<<"$said" || fail "the build does not say that the rpms are unsigned: $said"
grep -iE -- "$UNSIGNED_RE" <<<"$said" | grep -qi apk || fail "the build does not say that the apks are unsigned: $said"
for arch in x86_64 aarch64; do
  file="$tmp/out/agent-kit-$PLAIN-$APK_RELEASE.$arch.apk"
  [ ! -f "$file" ] || same "$arch apk without a key: signatures" 0 "$(read_apk info "$file" | jq '.signatures | length')"
done
check_outputs "$tmp/out" "$PLAIN" "$said"
[ "$refs_before" = "$(git -C "$dist" for-each-ref)" ] || fail "the build changed the refs of the repository (a tag?)"
[ -z "$(git -C "$dist" status --porcelain)" ] || fail "the build left the tree dirty"
check_all "$tmp/out" "$PLAIN" "$VERSION"

sleep "$BUILD_GAP"
said="$(real_build "$VERSION" "$tmp/out-again")"; ok_exit "second build" 0 $?
for name in "agent-kit_$PLAIN-1_amd64.deb" "agent-kit_$PLAIN-1_arm64.deb"; do
  cmp -s "$tmp/out/$name" "$tmp/out-again/$name" || fail "two builds of one commit differ: $name"
done

sum="$(find "$tmp/out" -type f -exec cksum {} + | LC_ALL=C sort)"
said="$(real_build "$VERSION" "$tmp/out")" && fail "a second build into the same folder is not refused"
[ "$sum" = "$(find "$tmp/out" -type f -exec cksum {} + | LC_ALL=C sort)" ] || fail "the existing output was changed"

said="$(real_build "$TEST_BUILD" "$tmp/out-rc")"; ok_exit "build of a test version" 0 $?
check_outputs "$tmp/out-rc" "$TEST_PLAIN" "$said"
check_all "$tmp/out-rc" "$TEST_PLAIN" "$TEST_BUILD"

# One archive that is not the pinned one stops the whole build, whichever architecture it is for.
for archive in "${ARCHIVES[@]}"; do
  case "$archive" in gitleaks*) ;; *) continue ;; esac
  rm -rf "$tmp/tools-bad" "$tmp/out-bad"; mkdir -p "$tmp/tools-bad" "$tmp/out-bad"
  cp "${ARCHIVES[@]/#/$tools/}" "$tmp/tools-bad/"
  echo tail >>"$tmp/tools-bad/$archive"
  said="$(build_in "$dist" "$VERSION" "$tmp/out-bad" --tools "$tmp/tools-bad")" && fail "a changed $archive passes"
  [ -z "$(files_in "$tmp/out-bad")" ] || fail "a changed $archive leaves: $(files_in "$tmp/out-bad")"
done

# --- the repository files ---------------------------------------------------------------------------------------------
# check_repo DIR URL: after check_all with repository files.
check_repo() {
  local url="$2" arch sources rpm_dir info key_lines
  for arch in amd64 arm64; do
    sources="$tmp/deb-$arch/data/$DEB_SOURCES"
    [ -f "$sources" ] || { fail "$arch deb: no $DEB_SOURCES"; continue; }
    for line in "Types: deb" "URIs: $url/apt" "Suites: stable" "Components: main"; do
      grep -qxF -- "$line" "$sources" || fail "$arch deb sources lack '$line': $(cat "$sources")"
    done
    grep -qx 'Signed-By: *' "$sources" || fail "$arch deb sources: the key is not embedded under Signed-By"
    key_lines="$(sed -n '/^Signed-By:/,$p' "$sources" | sed 1d)"
    ! grep -qv '^ ' <<<"$key_lines" || fail "$arch deb sources: a key line is not indented"
    same "$arch deb sources: the key" "$(cat "$public_key")" "$(sed 's/^ \.$//; s/^ //' <<<"$key_lines")"
    grep -qxF -- "/$DEB_SOURCES" "$tmp/deb-$arch/control/conffiles" 2>/dev/null ||
      fail "$arch deb: the sources file is not a conffile"
    same "$arch deb: mode of the sources" "$MODE_PLAIN" \
      "$(awk -v p="$DEB_SOURCES" '$6 == p { print $2 }' "$tmp/deb-$arch/list")"
  done
  for arch in x86_64 aarch64; do
    rpm_dir="$tmp/rpm-$arch"
    [ -f "$rpm_dir/$RPM_REPO" ] || { fail "$arch rpm: no $RPM_REPO"; continue; }
    head -n 1 "$rpm_dir/$RPM_REPO" | grep -q '^\[.*\]$' || fail "$arch rpm repo: no section line"
    for line in "baseurl=$url/rpm/\$basearch" gpgcheck=1 repo_gpgcheck=1 enabled=1 \
      skip_if_unavailable=1 autorefresh=1 "gpgkey=file:///$RPM_KEY"; do
      grep -qxF -- "$line" "$rpm_dir/$RPM_REPO" || fail "$arch rpm repo lacks '$line': $(cat "$rpm_dir/$RPM_REPO")"
    done
    cmp -s "$public_key" "$rpm_dir/$RPM_KEY" || fail "$arch rpm: the key file is not the key given"
    info="$(read_rpm header "$1/agent-kit-$PLAIN-1.$arch.rpm")"
    same "$arch rpm: the repo file is config and noreplace" "$((FLAG_CONFIG | FLAG_NOREPLACE))" \
      "$(jq -r --arg p "/$RPM_REPO" '.files[] | select(.path == $p) | .flags' <<<"$info")"
  done
}
for url in "" "$OWN_URL"; do
  rm -rf "$tmp/out-repo"
  if [ -z "$url" ]; then said="$(real_build "$VERSION" "$tmp/out-repo" --repo-key "$public_key")"
  else said="$(real_build "$VERSION" "$tmp/out-repo" --repo-key "$public_key" --repo-url "$url")"; fi
  ok_exit "build with a repository key (${url:-default address})" 0 $?
  check_all "$tmp/out-repo" "$PLAIN" "$VERSION" repo
  check_repo "$tmp/out-repo" "${url:-$DEFAULT_URL}"
done

# --- signing ----------------------------------------------------------------------------------------------------------
if command -v gpg >/dev/null 2>&1 && command -v gpgv >/dev/null 2>&1; then
  export GNUPGHOME="$tmp/gnupg"; mkdir -m "$KEY_DIR_MODE" "$GNUPGHOME"
  trap 'gpgconf --kill gpg-agent >/dev/null 2>&1; chmod -R u+w "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
  quiet_gpg() { local pass="$1"; shift; gpg --batch --quiet --pinentry-mode loopback --passphrase "$pass" "$@" 2>/dev/null; }
  # make_key USER PASSPHRASE: a key with a signing subkey. Prints its fingerprint.
  make_key() {
    local fingerprint
    quiet_gpg "$2" --quick-generate-key "$1" "$KEY_BITS" cert,sign never
    fingerprint="$(gpg --batch --list-keys --with-colons "$1" 2>/dev/null | awk -F: '$1 == "fpr" { print $10; exit }')"
    quiet_gpg "$2" --quick-add-key "$fingerprint" "$KEY_BITS" sign never
    echo "$fingerprint"
  }
  whole="$(make_key "$KEY_USER" "$PASSPHRASE")"
  # The subkey alone, without a passphrase: nFPM 2.49.2 cannot open a locked one when the primary key is left out.
  alone="$(make_key "$SUBKEY_USER" "")"
  quiet_gpg "$PASSPHRASE" --armor --export-secret-keys "$whole" >"$tmp/sign-all.asc"
  quiet_gpg "" --armor --export-secret-subkeys "$alone" >"$tmp/sign-sub.asc"
  gpg --batch --export "$whole" "$alone" >"$tmp/sign-public.gpg" 2>/dev/null
  [ -s "$tmp/sign-all.asc" ] && [ -s "$tmp/sign-sub.asc" ] || fail "fixture: no test key"
  openssl genrsa -out "$tmp/apk.pem" "$APK_KEY_BITS" 2>/dev/null &&
    openssl pkey -in "$tmp/apk.pem" -pubout -out "$tmp/apk.pub" 2>/dev/null || fail "fixture: no apk key"
  for key in "$tmp/sign-all.asc" "$tmp/sign-sub.asc"; do
    rm -rf "$tmp/out-sign"
    said="$(NFPM_RPM_PASSPHRASE="$PASSPHRASE" real_build "$VERSION" "$tmp/out-sign" --sign-key "$key" \
      --apk-sign-key "$tmp/apk.pem")"
    ok_exit "build signed with $(basename "$key")" 0 $?
    lacks "the signed build's output (passphrase)" "$PASSPHRASE" "$said"
    lacks "the signed build's output (key)" "PRIVATE KEY" "$said"
    ! grep -qiE -- "$UNSIGNED_RE" <<<"$said" || fail "a signed build calls a package unsigned: $said"
    for arch in x86_64 aarch64; do
      file="$tmp/out-sign/agent-kit-$PLAIN-$APK_RELEASE.$arch.apk"
      [ -f "$file" ] || { fail "no signed $arch apk"; continue; }
      info="$(read_apk info "$file")"
      # The name apk looks the key up by: the file the user puts in /etc/apk/keys.
      grep -qE -- "$APK_SIGN_RE" <<<"$(jq -r '.signatures[]' <<<"$info")" ||
        fail "$arch apk: the signature does not name $APK_KEY_NAME: $(jq -c .signatures <<<"$info")"
      contains "$arch apk: one tar stream holds the signature and the package" ".PKGINFO" "$(jq -c .members <<<"$info")"
      rm -rf "$tmp/sig"; mkdir -p "$tmp/sig"
      digest="$(read_apk signature "$file" "$tmp/sig" 2>/dev/null)" &&
        openssl dgst "-$digest" -verify "$tmp/apk.pub" -signature "$tmp/sig/sig" "$tmp/sig/data" >/dev/null 2>&1 ||
        fail "$arch apk: the signature does not fit the key"
      rm -rf "$tmp/sig"; mkdir -p "$tmp/sig"
      read_apk extract "$file" "$tmp/sig"
      # Not the whole package: the gitleaks program holds that text as a rule.
      ! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null ||
        fail "$arch apk carries a private key"
    done
    for arch in x86_64 aarch64; do
      file="$tmp/out-sign/agent-kit-$PLAIN-1.$arch.rpm"
      [ -f "$file" ] || { fail "no signed $arch rpm"; continue; }
      same "$arch rpm is signed" true "$(read_rpm header "$file" | jq .signed)"
      rm -rf "$tmp/sig"; mkdir -p "$tmp/sig"
      read_rpm signature "$file" "$tmp/sig" 2>/dev/null &&
        gpgv --keyring "$tmp/sign-public.gpg" "$tmp/sig/sig" "$tmp/sig/data" >/dev/null 2>&1 ||
        fail "$arch rpm: the signature does not fit the key"
      rm -rf "$tmp/sig"; mkdir -p "$tmp/sig"
      read_rpm extract "$file" "$tmp/sig"
      ! grep -rqa -- "PRIVATE KEY BLOCK" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null ||
        fail "$arch rpm holds a private key"
    done
    [ -d "$tmp/out-sign" ] && ! grep -rqaF -- "$PASSPHRASE" "$tmp/out-sign" || fail "the output holds the passphrase"
    ! grep -rqa -- "BEGIN PGP PRIVATE KEY" "$tmp/out-sign" || fail "the output holds the private key"
  done
  rm -rf "$tmp/out-sign"; mkdir -p "$tmp/out-sign"
  said="$(NFPM_RPM_PASSPHRASE=wrong real_build "$VERSION" "$tmp/out-sign" --sign-key "$tmp/sign-all.asc")" &&
    fail "a wrong passphrase passes"
  [ -z "$(files_in "$tmp/out-sign")" ] || fail "a failed signing leaves: $(files_in "$tmp/out-sign")"
else
  incomplete "signing: no gpg and gpgv"
fi

# --- a start from the unpacked package --------------------------------------------------------------------------------
if [ "$(uname -s)" != Linux ]; then incomplete "the start from the unpacked package: Linux only"; finish; fi
case "$(uname -m)" in
  x86_64) host_arch=amd64 ;;
  aarch64|arm64) host_arch=arm64 ;;
  *) incomplete "the start from the unpacked package: no package for $(uname -m)"; finish ;;
esac
file="$tmp/out/agent-kit_$PLAIN-1_$host_arch.deb"
[ -f "$file" ] || { fail "no package to start from"; finish; }
unpack_deb "$file" "$tmp/installed"
root="$tmp/installed/data"
contains "the unpacked gitleaks runs" "$LEAKS_VERSION" "$("$root/usr/lib/agent-kit/bin/gitleaks" version 2>&1)"
rm -rf "$home"; mkdir -p "$home"
git config --file "$GIT_CONFIG_GLOBAL" gc.auto 0; git config --file "$GIT_CONFIG_GLOBAL" maintenance.auto false
said="$(cd "$tmp/proj" && AGENT_KIT_BUNDLE="$root/usr/share/agent-kit/agent-kit.bundle" \
  run_bounded "$root/usr/bin/agent-kit" setup </dev/null 2>&1)"
ok_exit "setup through the unpacked package" 0 $?
same "setup through the unpacked package installs" "$VERSION" \
  "$(jq -r .release "$home/.claude-main/.agent-kit/manifest.json" 2>/dev/null)"

finish
