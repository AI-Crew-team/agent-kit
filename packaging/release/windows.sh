# shellcheck shell=bash
# The Windows package for bin/release: the pinned jq.exe of install.ps1 and packaging/build-windows-package.
readonly INSTALLER_FILE=install.ps1 JQ_FILE=jq.exe JQ_ARCH=AMD64
readonly DOWNLOAD_RETRIES=3

windows_zip_name() { echo "agent-kit-$VERSION-windows.zip"; }

# build_windows SOURCE_DIR OUT_DIR: the package of the commit checked out in SOURCE_DIR.
build_windows() {
  local base name jq_exe="$TMP/$JQ_FILE"
  base="$(awk -F"'" '/^\$script:JqBaseUrl *=/ { print $2 }' "$1/$INSTALLER_FILE")" || base=""
  name="$(awk -F"'" -v arch="$JQ_ARCH" '$2 == arch { print $4; exit }' "$1/$INSTALLER_FILE")" || name=""
  [ -n "$base" ] && [ -n "$name" ] || fail "cannot read the address of jq in $INSTALLER_FILE"
  curl -fsSL --retry "$DOWNLOAD_RETRIES" --output "$jq_exe" "$base$name" || fail "could not download $base$name"
  "$1/packaging/build-windows-package" "$VERSION" "$2" --jq "$jq_exe" || fail "packaging/build-windows-package failed"
  [ -f "$2/$(windows_zip_name)" ] || fail "packaging/build-windows-package made no $(windows_zip_name)"
}
