! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries#!/usr/bin/env bash
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# packaging/build-linux-packages and packaging/fetch-linux-tools, from a throwaway committed clone of this checkout.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# Nothing reaches the network. The refusals, the bundle, the config and the download checks always run, with stand-ins
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# for the pinned archives. The packages themselves are built only when the real archives are at hand.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# Usage: bash tests/linux-package.test.sh
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries#   AGENT_KIT_TEST_LINUX_TOOLS: the folder packaging/fetch-linux-tools filled. Default: its default folder.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# reads: packaging
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# shellcheck source=lib/dist.sh
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriessource "$(dirname "$0")/lib/dist.sh"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly VERSION=v9.9.0 TEST_BUILD=v9.9.1-rc1 PLAIN=9.9.0 TEST_PLAIN='9.9.1~rc1' RPM_RELEASE=1
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly OLD_1=v9.0.0 OLD_2=v9.0.1 OLD_RC=v9.0.2-rc1 NEWER=v10.0.0 SIDE=v9.5.0 OTHER_TAG=keep-me
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly NFPM_ARM=nfpm_2.49.2_Linux_arm64.tar.gz NFPM_X86=nfpm_2.49.2_Linux_x86_64.tar.gz
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly LEAKS_ARM=gitleaks_8.30.1_linux_arm64.tar.gz LEAKS_X86=gitleaks_8.30.1_linux_x64.tar.gz
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly NFPM_ARM_SHA=c8fbda66464c76d0dff238ac6edbca5d818c14b333a10611f7dd9a492b7cefde
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly NFPM_X86_SHA=494554fc9105c0bcea5c5e8e6cb9b4ac155ff5b22f27501c9e9e8d8803ca1c15
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly LEAKS_ARM_SHA=e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly LEAKS_X86_SHA=551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly ARCHIVES=("$NFPM_ARM" "$NFPM_X86" "$LEAKS_ARM" "$LEAKS_X86")
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly PINS=("$NFPM_ARM_SHA" "$NFPM_X86_SHA" "$LEAKS_ARM_SHA" "$LEAKS_X86_SHA")
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly NFPM_URL=https://github.com/goreleaser/nfpm/releases/download/v2.49.2
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly LEAKS_URL=https://github.com/gitleaks/gitleaks/releases/download/v8.30.1
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly LEAKS_VERSION=8.30.1
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly DEFAULT_URL=https://packages.ai-crew.dev OWN_URL=https://mirror.example.invalid/kit
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly DEB_SOURCES=etc/apt/sources.list.d/agent-kit.sources
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly RPM_REPO=etc/yum.repos.d/agent-kit.repo RPM_KEY=etc/pki/rpm-gpg/RPM-GPG-KEY-agent-kit
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly DEB_DEPENDS=(bash ca-certificates curl git jq lsof 'nodejs (>= 18)' perl procps sqlite3)
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly DEB_RECOMMENDS=(libnotify-bin libsecret-tools 'systemd-sysv | cron' 'wl-clipboard | xclip')
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly RPM_REQUIRES=(bash git jq perl /usr/bin/shasum curl ca-certificates lsof /usr/bin/sqlite3 /usr/bin/ps findutils diffutils gawk
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  "nodejs >= 18")
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly APK_DEPENDS=(bash git jq perl perl-utils curl ca-certificates lsof sqlite "nodejs>=18" procps-ng coreutils
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  findutils grep sed gawk diffutils tar)
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly APK_RELEASE=r1 APK_KEY_NAME=agent-kit.rsa.pub APK_KEY_BITS=2048
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly APK_SIGN_RE='^\.SIGN\.RSA(256)?\.agent-kit\.rsa\.pub$'
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly APK_REPOSITORIES=etc/apk/repositories APK_KEY_FILE=etc/apk/keys/agent-kit.rsa.pub
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly APK_LINE=https://packages.ai-crew.dev/apk/stable APK_UPDATE="apk -U upgrade"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly ZYPP_DIR=etc/zypp/repos.d ZYPP_REPO=etc/zypp/repos.d/agent-kit.repo
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly REMOVED=0 UPGRADED=1
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly RPM_RECOMMENDS=(cronie libnotify libsecret wl-clipboard)
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly FLAG_CONFIG=1 FLAG_NOREPLACE=16
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly MODE_RUN=0755 MODE_PLAIN=0644 EXIT_USAGE=2 NOTE_LINES=3 DOC_FILES=2 BUILD_GAP=1
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly SHA_BITS=256 KEY_DIR_MODE=700 REFUSED_FIXED=3 EXPECTED_FIXED=2 PACKAGE_FIXED=5 BUILD_FIXED=2
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly RELEASES_URL=https://github.com/AI-Crew-team/agent-kit/releases/latest
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly UNSIGNED_RE='unsigned|not signed'
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly DEAD_PROXY=http://127.0.0.1:1 STAND_IN=stand-in-nfpm-was-reached
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly PASSPHRASE=test-passphrase-4711 KEY_BITS=rsa3072 KEY_USER="agent-kit test <kit@example.invalid>"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreadonly SUBKEY_USER="agent-kit subkey test <subkey@example.invalid>"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriestools="${AGENT_KIT_TEST_LINUX_TOOLS:-${XDG_CACHE_HOME:-$HOME/.cache}/agent-kit/linux-tools}"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesasked_tools="${AGENT_KIT_TEST_LINUX_TOOLS:-}"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriessetup_home
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# A caller's own values would reach the builds.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesunset AGENT_KIT_BUNDLE NFPM_PASSPHRASE NFPM_RPM_PASSPHRASE XDG_CACHE_HOME
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesexport GIT_ALLOW_PROTOCOL=file http_proxy="$DEAD_PROXY" https_proxy="$DEAD_PROXY" ALL_PROXY="$DEAD_PROXY"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreader="$src/tests/lib/rpm-read.py" apk_reader="$src/tests/lib/apk.py"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesdist="$tmp/dist"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescopy_checkout "$dist"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesbuilder=packaging/build-linux-packages fetcher=packaging/fetch-linux-tools
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries[ -f "$dist/$builder" ] || { fail "there is no $builder"; finish; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries[ -f "$dist/$fetcher" ] || { fail "there is no $fetcher"; finish; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries[ -x "$dist/$builder" ] || fail "$builder is not executable"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries[ -x "$dist/$fetcher" ] || fail "$fetcher is not executable"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# History: two older releases, a test version, a higher release and a tag that is none, and a release on a side branch.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesnext_commit() { echo "$1" >"$dist/kit/release-$1.txt"; git -C "$dist" add -A; gitc -C "$dist" commit -qm "$1"; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesgitc -C "$dist" tag "$OLD_1"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesnext_commit second
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfor tag in "$OLD_2" "$OLD_RC" "$NEWER" "$OTHER_TAG"; do gitc -C "$dist" tag "$tag"; done
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesgit -C "$dist" checkout -q -b side; next_commit side; gitc -C "$dist" tag "$SIDE"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesgit -C "$dist" checkout -q main; next_commit third
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescommit="$(git -C "$dist" rev-parse HEAD)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescommit_time="$(git -C "$dist" log -1 --format=%ct)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesgit -C "$dist" show "$commit:LICENSE" >"$tmp/kit-LICENSE"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesgit -C "$dist" show "$commit:packaging/linux/agent-kit.sh" >"$tmp/wrapper.committed" 2>/dev/null ||
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  fail "there is no packaging/linux/agent-kit.sh"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriessha() {
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  local line
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  if command -v sha256sum >/dev/null 2>&1; then line="$(sha256sum "$1")"; else line="$(shasum -a "$SHA_BITS" "$1")"; fi
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  echo "${line%% *}"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries}
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carrieslines_sorted() { LC_ALL=C sort | tr '\n' ' '; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesnames() { local name; for name; do echo "$name"; done | lines_sorted; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriessame() { [ "$2" = "$3" ] || fail "$1: expected '$2', got '$3'"; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfiles_in() { [ ! -d "$1" ] || find "$1" -type f -o -type l; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# The pinned hashes are written down in one file.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfor pin in "${PINS[@]}"; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  holders="$(cd "$dist/packaging" && grep -rl -- "$pin" . | lines_sorted)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  case "$holders" in
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    "./lib.sh "|"./fetch-linux-tools ") ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    *) fail "the pinned hash $pin must be in lib.sh or fetch-linux-tools only, found in: ${holders:-nowhere}" ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  esac
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesdone
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# --- stand-ins for the pinned archives --------------------------------------------------------------------------------
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# The stand-in nfpm keeps the bundle the builder made and then fails, so a build with it shows the bundle and what a
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# failed build leaves. A stand-in for the hash tools answers the pinned hash for exactly these four files.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesstandin="$tmp/standin" hashstub="$tmp/hashstub" table="$tmp/pins.table"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesgot="$tmp/got" scratch="$tmp/scratch"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesmkdir -p "$standin" "$hashstub" "$got" "$scratch"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries: >"$table"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfor i in "${!ARCHIVES[@]}"; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  archive="${ARCHIVES[$i]}" box="$tmp/box"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  mkdir -p "$box"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  echo "stand-in for $archive" >"$box/README.md"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  echo "stand-in licence" >"$box/LICENSE"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  case "$archive" in
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    nfpm*)
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      cat >"$box/nfpm" <<NFPM
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries#!/bin/sh
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescase "\$1" in --version|version) echo "nfpm version 2.49.2"; exit 0 ;; esac
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries: >"$got/$STAND_IN"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfind "$scratch" "$tmp/refused" "\$PWD" -name agent-kit.bundle -exec cp {} "$got/agent-kit.bundle" \; 2>/dev/null
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesexit 1
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesNFPM
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      chmod +x "$box/nfpm"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      tar -czf "$standin/$archive" -C "$box" README.md LICENSE nfpm ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    *)
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      printf '#!/bin/sh\necho stand-in\n' >"$box/gitleaks"; chmod +x "$box/gitleaks"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      tar -czf "$standin/$archive" -C "$box" README.md LICENSE gitleaks ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  esac
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  echo "$(cksum <"$standin/$archive")|${PINS[$i]}" >>"$table"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  rm -rf "$box"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesdone
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfor tool in sha256sum shasum; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  real="$(command -v "$tool")" || continue
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  cat >"$hashstub/$tool" <<STUB
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries#!/usr/bin/env bash
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriespinned() { local line; line="\$(grep -F -- "\$(cksum <"\$1")|" "$table")" && echo "\${line##*|}"; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carrieshash_of() { local out; pinned "\$1" && return; if [ "$tool" = shasum ]; then out="\$("$real" -a 256 "\$1")"; else out="\$("$real" "\$1")"; fi; echo "\${out%% *}"; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescheck=0 quiet=0 files=()
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carrieswhile [ \$# -gt 0 ]; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  case "\$1" in
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    -a) shift ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    -c|--check) check=1 ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    --status|--quiet|-s) quiet=1 ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    -) ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    -*) ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    *) files+=("\$1") ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  esac
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  shift
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesdone
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesif [ "\$check" -eq 1 ]; then
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  status=0
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  while read -r want file; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    file="\${file#\\*}"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    if [ -f "\$file" ] && [ "\$(hash_of "\$file")" = "\$want" ]; then [ "\$quiet" -eq 1 ] || echo "\$file: OK"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    else status=1; [ "\$quiet" -eq 1 ] || echo "\$file: FAILED"; fi
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  done < <(cat "\${files[@]:-/dev/stdin}")
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  exit \$status
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfi
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesif [ \${#files[@]} -eq 0 ]; then
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  in="\$(mktemp)"; cat >"\$in"; echo "\$(hash_of "\$in")  -"; rm -f "\$in"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carrieselse
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  for file in "\${files[@]}"; do echo "\$(hash_of "\$file")  \$file"; done
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfi
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesSTUB
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  chmod +x "$hashstub/$tool"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesdone
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# build_in REPO ARGS...: the builder of that clone.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesbuild_in() { local repo="$1"; shift; (cd "$repo" && TMPDIR="$scratch" run_bounded bash "$builder" "$@" </dev/null 2>&1); }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesstandin_build() { PATH="$hashstub:$PATH" build_in "$dist" "$@"; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# --- the bundle -------------------------------------------------------------------------------------------------------
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# check_bundle LABEL FILE VERSION: main at the commit, VERSION, the older releases of its history, nothing else.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescheck_bundle() {
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  local label="$1" file="$2" version="$3" clone="$tmp/from-bundle" tag
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: the bundle's refs" \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    "$(names HEAD refs/heads/main "refs/tags/$OLD_1" "refs/tags/$OLD_2" "refs/tags/$version")" \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    "$(git ls-remote "$file" 2>&1 | awk '{ print $2 }' | grep -vF '^{}' | lines_sorted)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  rm -rf "$clone"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  git clone -q -b main "$file" "$clone" 2>"$tmp/clone.err" ||
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    { fail "$label: cannot clone the bundle: $(cat "$tmp/clone.err")"; return; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: main in the bundle" "$commit" "$(git -C "$clone" rev-parse main)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: the tag $version" "$commit" "$(git -C "$clone" rev-parse "$version^{commit}" 2>/dev/null)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  for tag in "$OLD_1" "$OLD_2"; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    same "$label: the tag $tag" "$(git -C "$dist" rev-parse "$tag^{commit}")" \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      "$(git -C "$clone" rev-parse "$tag^{commit}" 2>/dev/null)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  done
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries}
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesrefs_before="$(git -C "$dist" for-each-ref)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfor version in "$VERSION" "$TEST_BUILD"; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  rm -rf "$got" "$tmp/refused"; mkdir -p "$got" "$tmp/refused"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  out="$(standin_build "$version" "$tmp/refused" --tools "$standin")" && fail "a failing nfpm does not fail the build"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ -z "$(files_in "$tmp/refused")" ] || fail "a failing nfpm leaves: $(files_in "$tmp/refused")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  if [ -f "$got/agent-kit.bundle" ]; then check_bundle "$version" "$got/agent-kit.bundle" "$version"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  else fail "$version: the build never gave nfpm a bundle: $out"; fi
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesdone
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries[ "$refs_before" = "$(git -C "$dist" for-each-ref)" ] || fail "the build changed the refs of the repository (a tag?)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# --- refusals ---------------------------------------------------------------------------------------------------------
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# refused LABEL REPO WORD ARGS...: the build fails, says WORD, never reaches nfpm and writes no file.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesrefused() {
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  local label="$1" repo="$2" word="$3"; shift "$REFUSED_FIXED"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  rm -rf "$got" "$tmp/refused"; mkdir -p "$got" "$tmp/refused"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  out="$(PATH="$hashstub:$PATH" build_in "$repo" "$@")" && fail "$label: not refused"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  contains "$label" "$word" "$out"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ ! -e "$got/$STAND_IN" ] || fail "$label: refused only after nfpm ran"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ -z "$(files_in "$tmp/refused")" ] || fail "$label: it left $(files_in "$tmp/refused")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries}
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesargs=("$tmp/refused" --tools "$standin")
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesout="$(standin_build)"; ok_exit "no arguments" "$EXIT_USAGE" $?
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesout="$(standin_build "$VERSION" "${args[@]}" --nonsense x)"; ok_exit "an unknown option" "$EXIT_USAGE" $?
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesrefused "a version without v" "$dist" version "$PLAIN" "${args[@]}"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesrefused "a version that is not vX.Y.Z" "$dist" version v9.9 "${args[@]}"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesecho change >>"$dist/README.md"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesrefused "a changed tracked file" "$dist" uncommitted "$VERSION" "${args[@]}"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesgit -C "$dist" add README.md
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesrefused "a staged change" "$dist" uncommitted "$VERSION" "${args[@]}"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesgit -C "$dist" reset -q --hard
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesecho new >"$dist/untracked.txt"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesrefused "an untracked file" "$dist" uncommitted "$VERSION" "${args[@]}"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesrm "$dist/untracked.txt"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesgit clone -q --depth 1 "file://$dist" "$tmp/shallow"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesrefused "a shallow clone" "$tmp/shallow" shallow "$VERSION" "${args[@]}"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesgitc -C "$dist" tag "$VERSION" "$commit~1"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesrefused "a tag on another commit" "$dist" "another commit" "$VERSION" "${args[@]}"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesgit -C "$dist" tag -d "$VERSION" >/dev/null
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesrm -rf "$got" "$tmp/refused"; mkdir -p "$got" "$tmp/refused"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesecho mine >"$tmp/refused/agent-kit_$PLAIN-1_arm64.deb"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesout="$(standin_build "$VERSION" "${args[@]}")" && fail "an existing output is not refused"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescontains "an existing output" exists "$out"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriessame "the existing output" mine "$(cat "$tmp/refused/agent-kit_$PLAIN-1_arm64.deb")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# The keys here are not real: the builder only has to tell a public one from a private one.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesarmor() { printf -- '-----BEGIN PGP %s KEY BLOCK-----\n\n%s\n%s\n=abcd\n-----END PGP %s KEY BLOCK-----\n' \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  "$1" mQINBGRlbW9kZW1vZGVtb2RlbW9kZW1v ZGVtb2RlbW9kZW1vZGVtb2RlbW9kZW1v "$1"; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriespublic_key="$tmp/public.asc"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesarmor PUBLIC >"$public_key"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesarmor PRIVATE >"$tmp/private.asc"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescat "$public_key" "$tmp/private.asc" >"$tmp/both.asc"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesrefused "a private key as the repository key" "$dist" private "$VERSION" "${args[@]}" --repo-key "$tmp/private.asc"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesrefused "a file with a private key behind a public one" "$dist" private "$VERSION" "${args[@]}" \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  --repo-key "$tmp/both.asc"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesrefused "a repository key that is not there" "$dist" none.asc "$VERSION" "${args[@]}" --repo-key "$tmp/none.asc"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesrefused "an apk key that is not there" "$dist" none.pem "$VERSION" "${args[@]}" --apk-sign-key "$tmp/none.pem"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesrm -rf "$got" "$tmp/refused"; mkdir -p "$got" "$tmp/refused"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesecho mine >"$tmp/refused/agent-kit-$PLAIN-$APK_RELEASE.aarch64.apk"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesout="$(standin_build "$VERSION" "${args[@]}")" && fail "an existing apk is not refused"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescontains "an existing apk" exists "$out"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriessame "the existing apk" mine "$(cat "$tmp/refused/agent-kit-$PLAIN-$APK_RELEASE.aarch64.apk")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# An archive that is not the pinned one. The real hash tools refuse every stand-in.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesrm -rf "$got" "$tmp/refused"; mkdir -p "$got" "$tmp/refused"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesout="$(build_in "$dist" "$VERSION" "${args[@]}")" && fail "archives with a wrong hash are not refused"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries[ ! -e "$got/$STAND_IN" ] || fail "an archive with a wrong hash was run"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries[ -z "$(files_in "$tmp/refused")" ] || fail "a wrong hash leaves: $(files_in "$tmp/refused")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesrm -rf "$got" "$tmp/refused"; mkdir -p "$got" "$tmp/refused" "$tmp/empty"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesout="$(standin_build "$VERSION" "$tmp/refused" --tools "$tmp/empty")" && fail "a tools folder without archives passes"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries[ -z "$(files_in "$tmp/refused")" ] || fail "no archives leaves: $(files_in "$tmp/refused")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# --- the config -------------------------------------------------------------------------------------------------------
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesconfig="$dist/packaging/linux/nfpm.yaml"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesif [ -f "$config" ]; then
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  for name in jq lsof procps procps-ng sqlite3 sqlite ca-certificates nodejs /usr/bin/shasum /usr/bin/sqlite3 \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    /usr/bin/ps perl-utils coreutils findutils gawk diffutils cron cronie libsecret-tools libsecret \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    wl-clipboard xclip libnotify-bin libnotify; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    grep -q -- "$name" "$config" || fail "nfpm.yaml does not name $name"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  done
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carrieselse
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  fail "there is no packaging/linux/nfpm.yaml"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfi
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# check_note LABEL SCRIPT [REPO-FILE]: three short lines, and the home folder stays as it was. The script runs with /etc
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# moved into an empty folder, which holds REPO-FILE when one is named: the package's repository file at install time,
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# or for Alpine the repository line and key that the user added before the install.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescheck_note() {
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  local label="$1" script="$2" repo_file="${3:-}" root="$tmp/note-root" before said
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  rm -rf "$root"; mkdir -p "$root/etc" "$tmp/note-home/.local/bin"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  local path="$PATH"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ -z "$repo_file" ] || { mkdir -p "$(dirname "$root/$repo_file")"; echo repository >"$root/$repo_file"; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  if [ "$repo_file" = "$APK_REPOSITORIES" ]; then
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    mkdir -p "$(dirname "$root/$APK_KEY_FILE")" "$tmp/apk-bin"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    echo "$APK_LINE" >"$root/$repo_file"; echo key >"$root/$APK_KEY_FILE"; echo 3.22.0 >"$root/etc/alpine-release"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    printf '#!/bin/sh\nexit 0\n' >"$tmp/apk-bin/apk"; chmod +x "$tmp/apk-bin/apk"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    path="$tmp/apk-bin:$PATH"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  fi
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  sed "s|/etc/|$root/etc/|g" "$script" >"$tmp/note.sh"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  echo old >"$tmp/note-home/.local/bin/agent-kit"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  before="$(snapshot "$tmp/note-home")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  said="$(cd "$tmp/note-home" && PATH="$path" HOME="$tmp/note-home" run_bounded sh "$tmp/note.sh" configure </dev/null 2>&1)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  ok_exit "$label" 0 $?
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: lines" "$NOTE_LINES" "$(grep -c . <<<"$said")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  contains "$label" "/usr/bin/agent-kit" "$said"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  if [ -z "$repo_file" ]; then contains "$label: where a newer package is" "$RELEASES_URL" "$said"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  else
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    lacks "$label: a repository brings the updates" "$RELEASES_URL" "$said"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    grep -qi update <<<"$said" || fail "$label: nothing about updates: $said"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  fi
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ "$repo_file" != "$APK_REPOSITORIES" ] || contains "$label: how to update" "$APK_UPDATE" "$said"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ "$before" = "$(snapshot "$tmp/note-home")" ] || fail "$label changed the home folder"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries}
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesnote="$dist/packaging/linux/postinstall.sh"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesif [ -f "$note" ]; then
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  check_note "postinstall without a repository" "$note"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  check_note "postinstall with the apt repository" "$note" "$DEB_SOURCES"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  check_note "postinstall with the rpm repository" "$note" "$RPM_REPO"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  check_note "postinstall on Alpine with the repository" "$note" "$APK_REPOSITORIES"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carrieselse fail "there is no packaging/linux/postinstall.sh"; fi
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# --- the repository file for zypper -----------------------------------------------------------------------------------
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# zypp_root [folder] [repo]: an empty /etc, with zypper's folder and the package's repository file when asked for.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carrieszypp="$tmp/zypp-root"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carrieszypp_root() {
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  local part
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  rm -rf "$zypp"; mkdir -p "$zypp/etc"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  for part; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    case "$part" in
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      folder) mkdir -p "$zypp/$ZYPP_DIR" ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      repo) mkdir -p "$(dirname "$zypp/$RPM_REPO")"; printf '[agent-kit]\n' >"$zypp/$RPM_REPO" ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    esac
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  done
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries}
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# scriptlet SCRIPT ARG: runs a package script with /etc moved into $zypp. Sets said.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesscriptlet() {
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  sed "s|/etc/|$zypp/etc/|g" "$1" >"$tmp/scriptlet.sh"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  said="$(run_bounded sh "$tmp/scriptlet.sh" "$2" </dev/null 2>&1)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  ok_exit "$(basename "$1") $2: $said" 0 $?
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries}
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carrieslinked() { [ -L "$zypp/$ZYPP_REPO" ] && [ "$zypp/$ZYPP_REPO" -ef "$zypp/$RPM_REPO" ]; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# check_zypp LABEL POSTINSTALL POSTREMOVE
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescheck_zypp() {
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  local label="$1" install="$2" remove="$3" before arg
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  zypp_root folder repo
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  scriptlet "$install" "$UPGRADED"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  linked || fail "$label: no link to the repository file in $ZYPP_DIR"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  scriptlet "$install" "$((UPGRADED + 1))"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  linked || fail "$label: the link is gone after an upgrade's postinstall"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  scriptlet "$remove" "$UPGRADED"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  linked || fail "$label: an upgrade's postremove took the link away"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  echo other >"$zypp/$ZYPP_DIR/other.repo"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  rm "$zypp/$RPM_REPO"      # rpm has removed the package's own files by then
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  scriptlet "$remove" "$REMOVED"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ ! -L "$zypp/$ZYPP_REPO" ] && [ ! -e "$zypp/$ZYPP_REPO" ] || fail "$label: a removal leaves the link"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ -f "$zypp/$ZYPP_DIR/other.repo" ] || fail "$label: a removal took another repository file"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  zypp_root repo
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  scriptlet "$install" "$UPGRADED"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ ! -e "$zypp/etc/zypp" ] || fail "$label: made a zypper folder where there was none"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  scriptlet "$remove" "$REMOVED"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  zypp_root folder
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  scriptlet "$install" "$UPGRADED"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ ! -L "$zypp/$ZYPP_REPO" ] && [ ! -e "$zypp/$ZYPP_REPO" ] || fail "$label: a link without a repository file"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  # What the user has at that name stays, at install and at removal.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  zypp_root folder repo
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  echo mine >"$zypp/$ZYPP_REPO"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  scriptlet "$install" "$UPGRADED"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ ! -L "$zypp/$ZYPP_REPO" ] && [ "$(cat "$zypp/$ZYPP_REPO")" = mine ] || fail "$label: replaced the user's file"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  scriptlet "$remove" "$REMOVED"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ -f "$zypp/$ZYPP_REPO" ] || fail "$label: removed the user's file"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  zypp_root folder repo
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  ln -s "$zypp/etc/elsewhere.repo" "$zypp/$ZYPP_REPO"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  before="$(readlink "$zypp/$ZYPP_REPO")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  scriptlet "$install" "$UPGRADED"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: the user's link at install" "$before" "$(readlink "$zypp/$ZYPP_REPO")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  scriptlet "$remove" "$REMOVED"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: the user's link at removal" "$before" "$(readlink "$zypp/$ZYPP_REPO")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  zypp_root
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  for arg in remove upgrade purge; do scriptlet "$remove" "$arg"; done
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries}
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesunnote="$dist/packaging/linux/postremove.sh"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesif [ -f "$unnote" ] && [ -f "$note" ]; then check_zypp "the scripts" "$note" "$unnote"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carrieselse
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  fail "there is no packaging/linux/postremove.sh"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  zypp_root folder repo
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ ! -f "$note" ] || scriptlet "$note" "$UPGRADED"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  linked || fail "postinstall: no link to the repository file in $ZYPP_DIR"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfi
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# --- packaging/fetch-linux-tools --------------------------------------------------------------------------------------
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesserve="$tmp/serve" netstub="$tmp/netstub" asked="$tmp/urls.log"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesmkdir -p "$serve" "$netstub"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# A curl and a wget that serve from a folder, by the address's file name.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfor tool in curl wget; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  cat >"$netstub/$tool" <<NET
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries#!/usr/bin/env bash
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesurl="" to="" named=0
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carrieswhile [ \$# -gt 0 ]; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  case "\$1" in
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    https://*|http://*) url="\$1" ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    --output|--output-document) to="\$2"; shift ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    --output=*|--output-document=*) to="\${1#*=}" ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    --remote-name) named=1 ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    --*) ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    -*) case "$tool\$1" in
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries          curl-*o|wget-*O) to="\$2"; shift ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries          curl-*O*) named=1 ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries        esac ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  esac
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  shift
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesdone
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesecho "\$url" >>"$asked"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries[ "$tool" != wget ] || [ -n "\$to" ] || named=1
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries[ "\$named" -eq 0 ] || to="\${url##*/}"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries[ -f "$serve/\${url##*/}" ] || exit 22
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesif [ -n "\$to" ] && [ "\$to" != - ]; then cp "$serve/\${url##*/}" "\$to"; else cat "$serve/\${url##*/}"; fi
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesNET
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  chmod +x "$netstub/$tool"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesdone
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfetch() { : >"$asked"; (cd "$tmp/proj" && PATH="$netstub:$PATH" run_bounded bash "$dist/$fetcher" "$@" </dev/null 2>&1); }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfor archive in "${ARCHIVES[@]}"; do echo "not the release" >"$serve/$archive"; done
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesout="$(fetch "$tmp/bad")" && fail "a download with a wrong hash passes"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries[ -s "$asked" ] || fail "nothing was downloaded: $out"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries[ -z "$(files_in "$tmp/bad")" ] || fail "a download with a wrong hash stays: $(files_in "$tmp/bad")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# --- the real archives ------------------------------------------------------------------------------------------------
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesmissing=""
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfor i in "${!ARCHIVES[@]}"; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  file="$tools/${ARCHIVES[$i]}"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ -f "$file" ] && [ "$(sha "$file")" = "${PINS[$i]}" ] || missing="$missing ${ARCHIVES[$i]}"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesdone
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesif [ -n "$missing" ]; then
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ -z "$asked_tools" ] || fail "AGENT_KIT_TEST_LINUX_TOOLS=$asked_tools lacks:$missing"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  echo "  SKIP the packages: contents, dependencies, repository files, signing, a complete download and a start from"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  echo "  the unpacked package. No pinned archives in $tools (run packaging/fetch-linux-tools)."
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  finish
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfi
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# One file that is wrong and cannot be replaced: it is deleted, the good ones stay.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesmkdir -p "$tmp/stale"; cp "${ARCHIVES[@]/#/$tools/}" "$tmp/stale/"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesecho "old and wrong" >"$tmp/stale/$LEAKS_ARM"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesout="$(fetch "$tmp/stale")" && fail "a wrong file with a wrong download passes"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries[ ! -e "$tmp/stale/$LEAKS_ARM" ] || fail "a wrong file stays"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfor archive in "$NFPM_ARM" "$NFPM_X86" "$LEAKS_X86"; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  cmp -s "$tools/$archive" "$tmp/stale/$archive" || fail "a good $archive did not stay"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesdone
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# A complete download, then a second run that needs none.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescp "${ARCHIVES[@]/#/$tools/}" "$serve/"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carrieswanted_urls="$(names "$NFPM_URL/$NFPM_ARM" "$NFPM_URL/$NFPM_X86" "$LEAKS_URL/$LEAKS_ARM" "$LEAKS_URL/$LEAKS_X86")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesout="$(fetch "$tmp/fetched")"; ok_exit "fetch into a folder" 0 $?
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriessame "fetch: addresses" "$wanted_urls" "$(lines_sorted <"$asked")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfor archive in "${ARCHIVES[@]}"; do cmp -s "$tools/$archive" "$tmp/fetched/$archive" || fail "fetch: $archive differs"; done
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesout="$(fetch "$tmp/fetched")"; ok_exit "fetch again" 0 $?
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries[ ! -s "$asked" ] || fail "fetch again downloads what is there: $(cat "$asked")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesout="$(fetch)"; ok_exit "fetch into the default folder" 0 $?
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries[ -f "$home/.cache/agent-kit/linux-tools/$NFPM_ARM" ] || fail "fetch: nothing in ~/.cache/agent-kit/linux-tools"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesout="$(XDG_CACHE_HOME="$tmp/xdg" fetch)"; ok_exit "fetch with XDG_CACHE_HOME" 0 $?
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries[ -f "$tmp/xdg/agent-kit/linux-tools/$NFPM_ARM" ] || fail "fetch: nothing under XDG_CACHE_HOME"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# --- reading the packages ---------------------------------------------------------------------------------------------
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesread_rpm() { python3 -I "$reader" "$@"; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# deb_part DEB control|data: that tar archive of a deb, on standard output.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesdeb_part() {
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  local member
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  if command -v dpkg-deb >/dev/null 2>&1; then
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    if [ "$2" = data ]; then dpkg-deb --fsys-tarfile "$1"; else dpkg-deb --ctrl-tarfile "$1"; fi
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    return
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  fi
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  member="$(ar t "$1" | grep "^$2\.tar")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  ar p "$1" "$member"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries}
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# unpack_deb DEB DIR: DIR/control and DIR/data, and DIR/list with "type mode uid gid mtime path" for the data.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesunpack_deb() {
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  rm -rf "$2"; mkdir -p "$2/control" "$2/data"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  deb_part "$1" control >"$2/control.tar"; deb_part "$1" data >"$2/data.tar"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  tar -xf "$2/control.tar" -C "$2/control"; tar -xf "$2/data.tar" -C "$2/data"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  python3 -I -c 'import sys, tarfile
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfor m in tarfile.open(sys.argv[1]):
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    print("d" if m.isdir() else "f", "%04o" % m.mode, m.uid, m.gid, int(m.mtime), m.name.removeprefix("./"))' \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    "$2/data.tar" >"$2/list"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries}
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfield() { sed -n "s/^$2: //p" "$1/control/control"; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesrelations_of() { tr ',' '\n' <<<"$1" | sed 's/^ *//; s/ *$//' | lines_sorted; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# What the two package kinds share: the files under DIR, and the pinned gitleaks of ARCH_ARCHIVE.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescheck_tree() {
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  local label="$1" dir="$2" leaks="$3" box="$tmp/leaks-box" doc found_kit=0 found_leaks=0
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  cmp -s "$tmp/wrapper.committed" "$dir/usr/bin/agent-kit" || fail "$label: /usr/bin/agent-kit is not the committed wrapper"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  rm -rf "$box"; mkdir -p "$box"; tar -xzf "$tools/$leaks" -C "$box" gitleaks LICENSE
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  cmp -s "$box/gitleaks" "$dir/usr/lib/agent-kit/bin/gitleaks" || fail "$label: gitleaks is not the one of $leaks"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  for doc in "$dir/usr/share/doc/agent-kit"/*; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    ! cmp -s "$doc" "$tmp/kit-LICENSE" || found_kit=1
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    ! cmp -s "$doc" "$box/LICENSE" || found_leaks=1
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  done
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ "$found_kit" -eq 1 ] || fail "$label: the kit's LICENSE is not in usr/share/doc/agent-kit"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ "$found_leaks" -eq 1 ] || fail "$label: the gitleaks licence is not in usr/share/doc/agent-kit"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  check_bundle "$label" "$dir/usr/share/agent-kit/agent-kit.bundle" "$4"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries}
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# expected_files LABEL PATHS EXTRA...: the files are the wrapper, gitleaks, the bundle, two licences and EXTRA.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesexpected_files() {
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  local label="$1" paths="$2" rest; shift "$EXPECTED_FIXED"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: files" "$(names usr/bin/agent-kit usr/lib/agent-kit/bin/gitleaks usr/share/agent-kit/agent-kit.bundle "$@")" \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    "$(grep -v '^usr/share/doc/agent-kit/' <<<"$paths" | lines_sorted)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  rest="$(grep -c '^usr/share/doc/agent-kit/' <<<"$paths")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: licence files" "$DOC_FILES" "$rest"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries}
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# check_deb FILE ARCH LEAKS VERSION_TEXT TAG REPO-PATHS...
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescheck_deb() {
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  local file="$1" arch="$2" leaks="$3" full="$4" tag="$5" dir="$tmp/deb-$2" label; shift "$PACKAGE_FIXED"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  label="$(basename "$file")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ -f "$file" ] || { fail "there is no $label"; return; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  unpack_deb "$file" "$dir"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: Package" agent-kit "$(field "$dir" Package)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: Version" "$full-1" "$(field "$dir" Version)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: Architecture" "$arch" "$(field "$dir" Architecture)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: Depends" "$(names "${DEB_DEPENDS[@]}")" "$(relations_of "$(field "$dir" Depends)")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: Recommends" "$(names "${DEB_RECOMMENDS[@]}")" "$(relations_of "$(field "$dir" Recommends)")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  expected_files "$label" "$(awk '$1 == "f" { print $6 }' "$dir/list")" "$@"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: owners" "0 0" "$(awk '{ print $3, $4 }' "$dir/list" | LC_ALL=C sort -u | tr '\n' ' ' | sed 's/ $//')"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: file times" "$commit_time" "$(awk '$1 == "f" { print $5 }' "$dir/list" | LC_ALL=C sort -u)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: mode of the command" "$MODE_RUN" "$(awk '$6 == "usr/bin/agent-kit" { print $2 }' "$dir/list")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: mode of gitleaks" "$MODE_RUN" \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    "$(awk '$6 == "usr/lib/agent-kit/bin/gitleaks" { print $2 }' "$dir/list")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  check_tree "$label" "$dir/data" "$leaks" "$tag"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  if [ -f "$dir/control/postinst" ]; then check_note "$label: postinst" "$dir/control/postinst"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  else fail "$label: no postinst"; fi
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries}
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesread_apk() { python3 -I "$apk_reader" "$@"; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# check_apk FILE ARCH LEAKS VERSION_TEXT TAG: an apk never carries a repository file or a key.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescheck_apk() {
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  local file="$1" arch="$2" leaks="$3" full="${4/\~/_}" tag="$5" dir="$tmp/apk-$2" label info files
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  label="$(basename "$file")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ -f "$file" ] || { fail "there is no $label"; return; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  info="$(read_apk info "$file")" || { fail "$label: cannot be read"; return; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: pkgname" agent-kit "$(jq -r '.pkginfo.pkgname[]' <<<"$info")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: pkgver" "$full-$APK_RELEASE" "$(jq -r '.pkginfo.pkgver[]' <<<"$info")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: arch" "$arch" "$(jq -r '.pkginfo.arch[]' <<<"$info")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: depends" "$(names "${APK_DEPENDS[@]}")" "$(jq -r '.pkginfo.depend[]' <<<"$info" | lines_sorted)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: datahash" "$(jq -r .datahash <<<"$info")" "$(jq -r '.pkginfo.datahash[]' <<<"$info")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  files="$(jq -r '.files[] | select(.dir | not) | .path' <<<"$info")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  expected_files "$label" "$files"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: owners" "0 0" "$(jq -r '.files[] | "\(.uid) \(.gid)"' <<<"$info" | LC_ALL=C sort -u)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: file times" "$commit_time" "$(jq -r '.files[] | select(.dir | not) | .mtime' <<<"$info" | LC_ALL=C sort -u)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: mode of the command" "$MODE_RUN" "$(jq -r '.files[] | select(.path == "usr/bin/agent-kit") | .mode' <<<"$info")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: mode of gitleaks" "$MODE_RUN" \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    "$(jq -r '.files[] | select(.path == "usr/lib/agent-kit/bin/gitleaks") | .mode' <<<"$info")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  rm -rf "$dir"; mkdir -p "$dir"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  read_apk extract "$file" "$dir" || { fail "$label: cannot be unpacked"; return; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  check_tree "$label" "$dir" "$leaks" "$tag"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  jq -r '.scripts[".post-install"] // empty' <<<"$info" >"$tmp/apk-post-install"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  if [ -s "$tmp/apk-post-install" ]; then
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    same "$label: the postinstall's shell" "#!/bin/sh" "$(head -n 1 "$tmp/apk-post-install")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    check_note "$label: post-install" "$tmp/apk-post-install" "$APK_REPOSITORIES"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  else fail "$label: no post-install script"; fi
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries}
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# check_rpm FILE ARCH LEAKS VERSION_TEXT TAG REPO-PATHS...
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescheck_rpm() {
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  local file="$1" arch="$2" leaks="$3" full="$4" tag="$5" dir="$tmp/rpm-$2" label info host; shift "$PACKAGE_FIXED"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  label="$(basename "$file")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ -f "$file" ] || { fail "there is no $label"; return; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  info="$(read_rpm header "$file")" || { fail "$label: cannot be read"; return; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: name" agent-kit "$(jq -r .name <<<"$info")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: version" "$full" "$(jq -r .version <<<"$info")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: release" "$RPM_RELEASE" "$(jq -r .release <<<"$info")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: arch" "$arch" "$(jq -r .arch <<<"$info")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  # rpmlib(...) entries are the format's own.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: Requires" "$(names "${RPM_REQUIRES[@]}")" \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    "$(jq -r '.requires[] | select(startswith("rpmlib(") | not)' <<<"$info" | lines_sorted)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: Recommends" "$(names "${RPM_RECOMMENDS[@]}")" \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    "$(jq -r '.recommends[]' <<<"$info" | lines_sorted)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  host="$(hostname)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ "$host" = localhost ] || [ "$(jq -r .buildhost <<<"$info")" != "$host" ] ||
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    fail "$label: carries the build machine's host name"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  expected_files "$label" "$(jq -r '.files[] | select(.dir | not) | .path[1:]' <<<"$info")" "$@"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: owners" root:root "$(jq -r '.files[].owner' <<<"$info" | LC_ALL=C sort -u)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: file times" "$commit_time" "$(jq -r '.files[] | select(.dir | not) | .mtime' <<<"$info" | LC_ALL=C sort -u)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: mode of the command" "$MODE_RUN" "$(jq -r '.files[] | select(.path == "/usr/bin/agent-kit") | .mode' <<<"$info")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$label: mode of gitleaks" "$MODE_RUN" \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    "$(jq -r '.files[] | select(.path == "/usr/lib/agent-kit/bin/gitleaks") | .mode' <<<"$info")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  contains "$label: postinstall" "/usr/bin/agent-kit" "$(jq -r .postinstall <<<"$info")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  jq -r .postinstall <<<"$info" >"$tmp/rpm-postinstall"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  jq -r .postremove <<<"$info" >"$tmp/rpm-postremove"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  if [ -n "$(jq -r .postremove <<<"$info")" ]; then check_zypp "$label" "$tmp/rpm-postinstall" "$tmp/rpm-postremove"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  else fail "$label: no postremove script"; fi
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  rm -rf "$dir"; mkdir -p "$dir"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  read_rpm extract "$file" "$dir" || { fail "$label: cannot be unpacked"; return; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  check_tree "$label" "$dir" "$leaks" "$tag"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries}
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# outputs PLAIN_VERSION: the six names of a build. apk writes a test version with _ where deb and rpm have ~.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesoutputs() {
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  printf '%s\n' "agent-kit_$1-1_amd64.deb" "agent-kit_$1-1_arm64.deb" \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    "agent-kit-$1-1.x86_64.rpm" "agent-kit-$1-1.aarch64.rpm" \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    "agent-kit-${1/\~/_}-$APK_RELEASE.x86_64.apk" "agent-kit-${1/\~/_}-$APK_RELEASE.aarch64.apk"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries}
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# check_outputs DIR VERSION_TEXT SAID: the six files, their copies in latest/, and a SHA-256 line for each.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescheck_outputs() {
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  local dir="$1" full="$2" said="$3" name copy
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  # shellcheck disable=SC2046  # six names without spaces
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  same "$full: output files" \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    "$(names $(outputs "$full") latest/agent-kit_{amd64,arm64}.deb latest/agent-kit.{x86_64,aarch64}.{rpm,apk})" \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    "$(cd "$dir" && find . -type f | sed 's|^\./||' | lines_sorted)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  for name in $(outputs "$full"); do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    case "$name" in
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      *.deb) copy="latest/agent-kit_${name##*_}" ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      *.apk) name="${name%.apk}" copy="latest/agent-kit.${name##*.}.apk" name="$name.apk" ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      *) copy="latest/agent-kit.${name#*-1.}" ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    esac
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    [ -f "$dir/$name" ] || continue
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    cmp -s "$dir/$name" "$dir/$copy" || fail "$copy is not a copy of $name"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    contains "$full: the SHA-256 of $name" "$(sha "$dir/$name")" "$said"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  done
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries}
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesreal_build() { local version="$1" dir="$2"; shift "$BUILD_FIXED"; build_in "$dist" "$version" "$dir" --tools "$tools" "$@"; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# check_all DIR VERSION_TEXT TAG REPO?: the six packages. With REPO, the deb and rpm carry the repository files.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescheck_all() {
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  local dir="$1" full="$2" tag="$3" deb_extra=() rpm_extra=()
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ -z "${4:-}" ] || { deb_extra=("$DEB_SOURCES"); rpm_extra=("$RPM_REPO" "$RPM_KEY"); }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  check_deb "$dir/agent-kit_$full-1_amd64.deb" amd64 "$LEAKS_X86" "$full" "$tag" ${deb_extra[@]+"${deb_extra[@]}"}
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  check_deb "$dir/agent-kit_$full-1_arm64.deb" arm64 "$LEAKS_ARM" "$full" "$tag" ${deb_extra[@]+"${deb_extra[@]}"}
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  check_rpm "$dir/agent-kit-$full-1.x86_64.rpm" x86_64 "$LEAKS_X86" "$full" "$tag" ${rpm_extra[@]+"${rpm_extra[@]}"}
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  check_rpm "$dir/agent-kit-$full-1.aarch64.rpm" aarch64 "$LEAKS_ARM" "$full" "$tag" ${rpm_extra[@]+"${rpm_extra[@]}"}
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  check_apk "$dir/agent-kit-${full/\~/_}-$APK_RELEASE.x86_64.apk" x86_64 "$LEAKS_X86" "$full" "$tag"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  check_apk "$dir/agent-kit-${full/\~/_}-$APK_RELEASE.aarch64.apk" aarch64 "$LEAKS_ARM" "$full" "$tag"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries}
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# --- the packages -----------------------------------------------------------------------------------------------------
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# Changes that git status does not show: what is packaged must come from the commit, not from the work tree.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfor path in packaging/linux/agent-kit.sh LICENSE; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  git -C "$dist" update-index --assume-unchanged "$path"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  echo "# only in the work tree" >>"$dist/$path"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesdone
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesrefs_before="$(git -C "$dist" for-each-ref)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriessaid="$(real_build "$VERSION" "$tmp/out")"; ok_exit "build" 0 $?
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesgrep -qiE -- "$UNSIGNED_RE" <<<"$said" || fail "the build does not say that the rpms are unsigned: $said"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesgrep -iE -- "$UNSIGNED_RE" <<<"$said" | grep -qi apk || fail "the build does not say that the apks are unsigned: $said"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfor arch in x86_64 aarch64; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  file="$tmp/out/agent-kit-$PLAIN-$APK_RELEASE.$arch.apk"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ ! -f "$file" ] || same "$arch apk without a key: signatures" 0 "$(read_apk info "$file" | jq '.signatures | length')"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesdone
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescheck_outputs "$tmp/out" "$PLAIN" "$said"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries[ "$refs_before" = "$(git -C "$dist" for-each-ref)" ] || fail "the build changed the refs of the repository (a tag?)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries[ -z "$(git -C "$dist" status --porcelain)" ] || fail "the build left the tree dirty"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescheck_all "$tmp/out" "$PLAIN" "$VERSION"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriessleep "$BUILD_GAP"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriessaid="$(real_build "$VERSION" "$tmp/out-again")"; ok_exit "second build" 0 $?
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfor name in "agent-kit_$PLAIN-1_amd64.deb" "agent-kit_$PLAIN-1_arm64.deb"; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  cmp -s "$tmp/out/$name" "$tmp/out-again/$name" || fail "two builds of one commit differ: $name"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesdone
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriessum="$(find "$tmp/out" -type f -exec cksum {} + | LC_ALL=C sort)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriessaid="$(real_build "$VERSION" "$tmp/out")" && fail "a second build into the same folder is not refused"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries[ "$sum" = "$(find "$tmp/out" -type f -exec cksum {} + | LC_ALL=C sort)" ] || fail "the existing output was changed"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriessaid="$(real_build "$TEST_BUILD" "$tmp/out-rc")"; ok_exit "build of a test version" 0 $?
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescheck_outputs "$tmp/out-rc" "$TEST_PLAIN" "$said"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescheck_all "$tmp/out-rc" "$TEST_PLAIN" "$TEST_BUILD"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# One archive that is not the pinned one stops the whole build, whichever architecture it is for.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfor archive in "${ARCHIVES[@]}"; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  case "$archive" in gitleaks*) ;; *) continue ;; esac
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  rm -rf "$tmp/tools-bad" "$tmp/out-bad"; mkdir -p "$tmp/tools-bad" "$tmp/out-bad"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  cp "${ARCHIVES[@]/#/$tools/}" "$tmp/tools-bad/"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  echo tail >>"$tmp/tools-bad/$archive"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  said="$(build_in "$dist" "$VERSION" "$tmp/out-bad" --tools "$tmp/tools-bad")" && fail "a changed $archive passes"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ -z "$(files_in "$tmp/out-bad")" ] || fail "a changed $archive leaves: $(files_in "$tmp/out-bad")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesdone
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# --- the repository files ---------------------------------------------------------------------------------------------
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# check_repo DIR URL: after check_all with repository files.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescheck_repo() {
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  local url="$2" arch sources rpm_dir info key_lines
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  for arch in amd64 arm64; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    sources="$tmp/deb-$arch/data/$DEB_SOURCES"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    [ -f "$sources" ] || { fail "$arch deb: no $DEB_SOURCES"; continue; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    for line in "Types: deb" "URIs: $url/apt" "Suites: stable" "Components: main"; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      grep -qxF -- "$line" "$sources" || fail "$arch deb sources lack '$line': $(cat "$sources")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    done
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    grep -qx 'Signed-By: *' "$sources" || fail "$arch deb sources: the key is not embedded under Signed-By"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    key_lines="$(sed -n '/^Signed-By:/,$p' "$sources" | sed 1d)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    ! grep -qv '^ ' <<<"$key_lines" || fail "$arch deb sources: a key line is not indented"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    same "$arch deb sources: the key" "$(cat "$public_key")" "$(sed 's/^ \.$//; s/^ //' <<<"$key_lines")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    grep -qxF -- "/$DEB_SOURCES" "$tmp/deb-$arch/control/conffiles" 2>/dev/null ||
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      fail "$arch deb: the sources file is not a conffile"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    same "$arch deb: mode of the sources" "$MODE_PLAIN" \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      "$(awk -v p="$DEB_SOURCES" '$6 == p { print $2 }' "$tmp/deb-$arch/list")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  done
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  for arch in x86_64 aarch64; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    rpm_dir="$tmp/rpm-$arch"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    [ -f "$rpm_dir/$RPM_REPO" ] || { fail "$arch rpm: no $RPM_REPO"; continue; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    head -n 1 "$rpm_dir/$RPM_REPO" | grep -q '^\[.*\]$' || fail "$arch rpm repo: no section line"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    for line in "baseurl=$url/rpm/\$basearch" gpgcheck=1 repo_gpgcheck=1 enabled=1 "gpgkey=file:///$RPM_KEY"; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      grep -qxF -- "$line" "$rpm_dir/$RPM_REPO" || fail "$arch rpm repo lacks '$line': $(cat "$rpm_dir/$RPM_REPO")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    done
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    cmp -s "$public_key" "$rpm_dir/$RPM_KEY" || fail "$arch rpm: the key file is not the key given"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    info="$(read_rpm header "$1/agent-kit-$PLAIN-1.$arch.rpm")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    same "$arch rpm: the repo file is config and noreplace" "$((FLAG_CONFIG | FLAG_NOREPLACE))" \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      "$(jq -r --arg p "/$RPM_REPO" '.files[] | select(.path == $p) | .flags' <<<"$info")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  done
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries}
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfor url in "" "$OWN_URL"; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  rm -rf "$tmp/out-repo"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  if [ -z "$url" ]; then said="$(real_build "$VERSION" "$tmp/out-repo" --repo-key "$public_key")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  else said="$(real_build "$VERSION" "$tmp/out-repo" --repo-key "$public_key" --repo-url "$url")"; fi
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  ok_exit "build with a repository key (${url:-default address})" 0 $?
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  check_all "$tmp/out-repo" "$PLAIN" "$VERSION" repo
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  check_repo "$tmp/out-repo" "${url:-$DEFAULT_URL}"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesdone
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# --- signing ----------------------------------------------------------------------------------------------------------
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesif command -v gpg >/dev/null 2>&1 && command -v gpgv >/dev/null 2>&1; then
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  export GNUPGHOME="$tmp/gnupg"; mkdir -m "$KEY_DIR_MODE" "$GNUPGHOME"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  trap 'gpgconf --kill gpg-agent >/dev/null 2>&1; chmod -R u+w "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  quiet_gpg() { local pass="$1"; shift; gpg --batch --quiet --pinentry-mode loopback --passphrase "$pass" "$@" 2>/dev/null; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  # make_key USER PASSPHRASE: a key with a signing subkey. Prints its fingerprint.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  make_key() {
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    local fingerprint
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    quiet_gpg "$2" --quick-generate-key "$1" "$KEY_BITS" cert,sign never
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    fingerprint="$(gpg --batch --list-keys --with-colons "$1" 2>/dev/null | awk -F: '$1 == "fpr" { print $10; exit }')"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    quiet_gpg "$2" --quick-add-key "$fingerprint" "$KEY_BITS" sign never
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    echo "$fingerprint"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  whole="$(make_key "$KEY_USER" "$PASSPHRASE")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  # The subkey alone, without a passphrase: nFPM 2.49.2 cannot open a locked one when the primary key is left out.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  alone="$(make_key "$SUBKEY_USER" "")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  quiet_gpg "$PASSPHRASE" --armor --export-secret-keys "$whole" >"$tmp/sign-all.asc"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  quiet_gpg "" --armor --export-secret-subkeys "$alone" >"$tmp/sign-sub.asc"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  gpg --batch --export "$whole" "$alone" >"$tmp/sign-public.gpg" 2>/dev/null
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ -s "$tmp/sign-all.asc" ] && [ -s "$tmp/sign-sub.asc" ] || fail "fixture: no test key"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  openssl genrsa -out "$tmp/apk.pem" "$APK_KEY_BITS" 2>/dev/null &&
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    openssl pkey -in "$tmp/apk.pem" -pubout -out "$tmp/apk.pub" 2>/dev/null || fail "fixture: no apk key"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  for key in "$tmp/sign-all.asc" "$tmp/sign-sub.asc"; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    rm -rf "$tmp/out-sign"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    said="$(NFPM_RPM_PASSPHRASE="$PASSPHRASE" real_build "$VERSION" "$tmp/out-sign" --sign-key "$key" \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      --apk-sign-key "$tmp/apk.pem")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    ok_exit "build signed with $(basename "$key")" 0 $?
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    lacks "the signed build's output (passphrase)" "$PASSPHRASE" "$said"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    lacks "the signed build's output (key)" "PRIVATE KEY" "$said"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    ! grep -qiE -- "$UNSIGNED_RE" <<<"$said" || fail "a signed build calls a package unsigned: $said"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    for arch in x86_64 aarch64; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      file="$tmp/out-sign/agent-kit-$PLAIN-$APK_RELEASE.$arch.apk"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      [ -f "$file" ] || { fail "no signed $arch apk"; continue; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      info="$(read_apk info "$file")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      # The name apk looks the key up by: the file the user puts in /etc/apk/keys.
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      grep -qE -- "$APK_SIGN_RE" <<<"$(jq -r '.signatures[]' <<<"$info")" ||
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries        fail "$arch apk: the signature does not name $APK_KEY_NAME: $(jq -c .signatures <<<"$info")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      contains "$arch apk: one tar stream holds the signature and the package" ".PKGINFO" "$(jq -c .members <<<"$info")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      rm -rf "$tmp/sig"; mkdir -p "$tmp/sig"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      digest="$(read_apk signature "$file" "$tmp/sig" 2>/dev/null)" &&
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries        openssl dgst "-$digest" -verify "$tmp/apk.pub" -signature "$tmp/sig/sig" "$tmp/sig/data" >/dev/null 2>&1 ||
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries        fail "$arch apk: the signature does not fit the key"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      rm -rf "$tmp/sig"; mkdir -p "$tmp/sig"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      read_apk extract "$file" "$tmp/sig"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      ! grep -rqa -- "PRIVATE KEY" "$tmp/sig" || fail "$arch apk carries a private key"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    done
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    for arch in x86_64 aarch64; do
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      file="$tmp/out-sign/agent-kit-$PLAIN-1.$arch.rpm"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      [ -f "$file" ] || { fail "no signed $arch rpm"; continue; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      same "$arch rpm is signed" true "$(read_rpm header "$file" | jq .signed)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      rm -rf "$tmp/sig"; mkdir -p "$tmp/sig"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      read_rpm signature "$file" "$tmp/sig" 2>/dev/null &&
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries        gpgv --keyring "$tmp/sign-public.gpg" "$tmp/sig/sig" "$tmp/sig/data" >/dev/null 2>&1 ||
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries        fail "$arch rpm: the signature does not fit the key"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      rm -rf "$tmp/sig"; mkdir -p "$tmp/sig"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      read_rpm extract "$file" "$tmp/sig"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries      ! grep -rqa -- "PRIVATE KEY BLOCK" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null ||
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries        fail "$arch rpm holds a private key"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    done
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    [ -d "$tmp/out-sign" ] && ! grep -rqaF -- "$PASSPHRASE" "$tmp/out-sign" || fail "the output holds the passphrase"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    ! grep -rqa -- "BEGIN PGP PRIVATE KEY" "$tmp/out-sign" || fail "the output holds the private key"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  done
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  rm -rf "$tmp/out-sign"; mkdir -p "$tmp/out-sign"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  said="$(NFPM_RPM_PASSPHRASE=wrong real_build "$VERSION" "$tmp/out-sign" --sign-key "$tmp/sign-all.asc")" &&
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries    fail "a wrong passphrase passes"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  [ -z "$(files_in "$tmp/out-sign")" ] || fail "a failed signing leaves: $(files_in "$tmp/out-sign")"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carrieselse
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  echo "  SKIP signing: no gpg and gpgv"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfi
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries# --- a start from the unpacked package --------------------------------------------------------------------------------
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesif [ "$(uname -s)" != Linux ]; then echo "  SKIP the start from the unpacked package: Linux only"; finish; fi
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescase "$(uname -m)" in
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  x86_64) host_arch=amd64 ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  aarch64|arm64) host_arch=arm64 ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  *) echo "  SKIP the start from the unpacked package: no package for $(uname -m)"; finish ;;
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesesac
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfile="$tmp/out/agent-kit_$PLAIN-1_$host_arch.deb"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries[ -f "$file" ] || { fail "no package to start from"; finish; }
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesunpack_deb "$file" "$tmp/installed"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesroot="$tmp/installed/data"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriescontains "the unpacked gitleaks runs" "$LEAKS_VERSION" "$("$root/usr/lib/agent-kit/bin/gitleaks" version 2>&1)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesrm -rf "$home"; mkdir -p "$home"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesgit config --file "$GIT_CONFIG_GLOBAL" gc.auto 0; git config --file "$GIT_CONFIG_GLOBAL" maintenance.auto false
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriessaid="$(cd "$tmp/proj" && AGENT_KIT_BUNDLE="$root/usr/share/agent-kit/agent-kit.bundle" \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  run_bounded "$root/usr/bin/agent-kit" setup </dev/null 2>&1)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesok_exit "setup through the unpacked package" 0 $?
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriessame "setup through the unpacked package installs" "$VERSION" \
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries  "$(jq -r .release "$home/.claude-main/.agent-kit/manifest.json" 2>/dev/null)"
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carries
! grep -rqa -- "PRIVATE KEY" "$tmp/sig/etc" "$tmp/sig/usr/share/doc" 2>/dev/null || fail "$arch apk carriesfinish
