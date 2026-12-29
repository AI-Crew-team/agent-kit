#!/usr/bin/env bash
# packaging/build-windows-package, from a throwaway committed clone of this checkout.
# Usage: bash tests/package.test.sh   (AGENT_KIT_TEST_JQ_EXE: a real jq-windows-amd64.exe, when one is at hand)
# shellcheck source=lib/dist.sh
source "$(dirname "$0")/lib/dist.sh"

readonly VERSION=v9.9.0 TEST_BUILD=v9.9.1-rc1
readonly JQ_SHA=a6fc67fedaf9128a3309a1e2ebb8b986aeccf70122ee46d2cb4849e423f0c627
readonly JQ_MARK=PRETEND-JQ-EXE

setup_home
copy_checkout "$tmp/dist"
dist="$tmp/dist"

# build OUT ARGS...: VERSION and any options; OUT must exist.
build() { local out="$1" version="$2"; shift 2; (cd "$dist" && run_bounded bash packaging/build-windows-package "$version" "$out" "$@" </dev/null 2>&1); }
unzip_into() {
  mkdir -p "$2"
  if command -v unzip >/dev/null 2>&1; then unzip -q "$1" -d "$2"
  else python3 -I -m zipfile -e "$1" "$2"; fi
}
if command -v sha256sum >/dev/null 2>&1; then sha() { sha256sum "$1" | cut -d' ' -f1; }
else sha() { shasum -a 256 "$1" | cut -d' ' -f1; }; fi

# check_package DIR: what every package holds, and that SHA256SUMS names each file with its own hash.
check_package() {
  local dir="$1" f listed actual
  for f in install.ps1 agent-kit.bundle README-WINDOWS.txt PACKAGE.json SHA256SUMS; do
    [ -f "$dir/$f" ] || fail "package lacks $f (holds: $(cd "$dir" && echo *))"
  done
  [ -f "$dir/SHA256SUMS" ] || return 0
  listed="$(tr -d '\r' <"$dir/SHA256SUMS" | sed 's/^[0-9a-f]*[ *]*//' | LC_ALL=C sort)"
  actual="$(cd "$dir" && find . -type f ! -name SHA256SUMS | sed 's|^\./||' | LC_ALL=C sort)"
  [ "$listed" = "$actual" ] || fail "SHA256SUMS lists [$listed] but the zip holds [$actual]"
  while read -r hash f; do
    f="${f#\*}"
    [ "$(sha "$dir/$f")" = "$hash" ] || fail "SHA256SUMS: wrong hash for $f"
  done < <(tr -d '\r' <"$dir/SHA256SUMS")
}

# --- the package -----------------------------------------------------------------------------------------------------
commit="$(git -C "$dist" rev-parse HEAD)"
refs_before="$(git -C "$dist" for-each-ref)"
mkdir -p "$tmp/out"
out="$(build "$tmp/out" "$VERSION")"; ok_exit "build" 0 $?
zip="$tmp/out/agent-kit-$VERSION-windows.zip"
[ -f "$zip" ] || { fail "no $zip: $out"; finish; }
contains "build prints the zip's SHA-256" "$(sha "$zip")" "$out"
[ "$refs_before" = "$(git -C "$dist" for-each-ref)" ] || fail "the build changed the refs of the repo (a tag?)"
[ -z "$(git -C "$dist" status --porcelain)" ] || fail "the build left the tree dirty"
[ "$commit" = "$(git -C "$dist" rev-parse HEAD)" ] || fail "the build moved HEAD"

unzip_into "$zip" "$tmp/pkg" || fail "the zip cannot be unpacked"
pkg="$tmp/pkg"
check_package "$pkg"
[ ! -e "$pkg/jq.exe" ] || fail "jq.exe is in a package built without --jq"
[ "$(jq -r .version "$pkg/PACKAGE.json" 2>/dev/null)" = "$VERSION" ] || fail "PACKAGE.json: wrong version"
[ "$(jq -r .commit "$pkg/PACKAGE.json" 2>/dev/null)" = "$commit" ] || fail "PACKAGE.json: wrong commit"
! LC_ALL=C grep -q '[^[:print:][:space:]]' "$pkg/install.ps1" 2>/dev/null || fail "install.ps1 is not ASCII"

# --- the bundle ------------------------------------------------------------------------------------------------------
bundle="$pkg/agent-kit.bundle"
heads="$(git ls-remote "$bundle" 2>&1)"
contains "bundle holds main" refs/heads/main "$heads"
contains "bundle holds the tag" "refs/tags/$VERSION" "$heads"
# autocrlf=true is what Git for Windows does by default: scripts must stay LF even then.
if git -c core.autocrlf=true clone -q -b main "$bundle" "$tmp/from-bundle" 2>"$tmp/clone.err"; then
  [ "$(git -C "$tmp/from-bundle" rev-parse "$VERSION^{commit}" 2>/dev/null)" = "$commit" ] || fail "the tag is not on the built commit"
  [ "$(git -C "$tmp/from-bundle" rev-parse main)" = "$commit" ] || fail "main in the bundle is not the built commit"
  crlf=""
  while IFS= read -r -d '' f; do
    case "$f" in
      *.sh|*.pl|*.jq|agent-kit) ;;
      *) [ "$(head -c 2 "$tmp/from-bundle/$f" 2>/dev/null)" = "#!" ] || continue ;;
    esac
    ! grep -q $'\r' "$tmp/from-bundle/$f" || crlf="$crlf $f"
  done < <(git -C "$tmp/from-bundle" ls-files -z)
  [ -z "$crlf" ] || fail "CRLF after a clone with core.autocrlf=true:$crlf"
else
  fail "cannot clone the bundle: $(cat "$tmp/clone.err")"
fi

# --- refusals --------------------------------------------------------------------------------------------------------
sum="$(sha "$zip")"
out="$(build "$tmp/out" "$VERSION")" && fail "an existing output is not refused"
[ "$(sha "$zip")" = "$sum" ] || fail "the existing output was changed"

# refused LABEL ARGS...: the build fails and leaves no zip.
refused() {
  local label="$1" dir="$tmp/refused"; shift
  rm -rf "$dir"; mkdir -p "$dir"
  out="$(build "$dir" "$@")" && fail "$label: not refused"
  [ -z "$(find "$dir" -name '*.zip')" ] || fail "$label: it left a zip"
}
refused "a version without v" 9.9.0
refused "a version that is not vX.Y.Z" v9.9
[ -f "$dist/README.md" ] && echo change >>"$dist/README.md"
refused "a changed tracked file" "$VERSION"
git -C "$dist" add README.md
refused "a staged change" "$VERSION"
git -C "$dist" reset -q --hard
echo new >"$dist/untracked.txt"
refused "an untracked file" "$VERSION"
rm "$dist/untracked.txt"
echo "not jq" >"$tmp/wrong.exe"
refused "a wrong jq hash" "$VERSION" --jq "$tmp/wrong.exe"
refused "a jq file that is not there" "$VERSION" --jq "$tmp/none.exe"

# --- with --jq -------------------------------------------------------------------------------------------------------
# The real jq.exe cannot be fetched by a suite. Without one, the hash tools report the pinned hash for a marked stand-in.
jq_exe="${AGENT_KIT_TEST_JQ_EXE:-}"
saved_path="$PATH"
if [ -z "$jq_exe" ]; then
  jq_exe="$tmp/jq.exe"; echo "$JQ_MARK" >"$jq_exe"
  mkdir -p "$tmp/hashstub"
  for tool in sha256sum shasum; do
    real="$(command -v "$tool")" || continue
    cat >"$tmp/hashstub/$tool" <<STUB
#!/usr/bin/env bash
files=0
for a; do [ ! -f "\$a" ] || { files=1; [ "\$(head -n 1 "\$a")" != "$JQ_MARK" ] || { echo "$JQ_SHA  \$a"; exit 0; }; }; done
[ "\$files" -eq 0 ] || exec "$real" "\$@"
in="\$(mktemp)"; cat >"\$in"
if [ "\$(head -n 1 "\$in")" = "$JQ_MARK" ]; then echo "$JQ_SHA  -"; else "$real" "\$@" <"\$in"; fi
rm -f "\$in"
STUB
    chmod +x "$tmp/hashstub/$tool"
  done
  PATH="$tmp/hashstub:$PATH"
fi
mkdir -p "$tmp/out-jq"
out="$(build "$tmp/out-jq" "$VERSION" --jq "$jq_exe")"; ok_exit "build with --jq" 0 $?
if unzip_into "$tmp/out-jq/agent-kit-$VERSION-windows.zip" "$tmp/pkg-jq" 2>/dev/null; then
  cmp -s "$jq_exe" "$tmp/pkg-jq/jq.exe" || fail "jq.exe in the zip is not the file given"
  check_package "$tmp/pkg-jq"   # with the stand-in, the hash tools on PATH answer as the builder saw them
else
  fail "no package with --jq: $out"
fi
PATH="$saved_path"

# --- a test build installs when the package is the only origin -------------------------------------------------------
mkdir -p "$tmp/out-rc"
out="$(build "$tmp/out-rc" "$TEST_BUILD")"; ok_exit "build of a test version" 0 $?
if unzip_into "$tmp/out-rc/agent-kit-$TEST_BUILD-windows.zip" "$tmp/pkg-rc" 2>/dev/null; then
  mkdir -p "$home/package" "$home/.local/share/agent-kit"
  cp "$tmp/pkg-rc/agent-kit.bundle" "$home/package/agent-kit.bundle"
  source_dir="$home/.local/share/agent-kit/source"
  git clone -q -c core.autocrlf=false -b main "$home/package/agent-kit.bundle" "$source_dir"
  out="$(cd "$tmp/proj" && run_bounded bash "$source_dir/agent-kit" add codex-main --no-brain </dev/null 2>&1)"
  ok_exit "add from a package that holds a test version" 0 $?
  [ "$(jq -r .release "$home/.codex-main/.agent-kit/manifest.json" 2>/dev/null)" = "$TEST_BUILD" ] ||
    fail "the test version was not installed: $out"
  out="$(cd "$tmp/proj" && run_bounded bash "$source_dir/agent-kit" update </dev/null 2>&1)"
  ok_exit "update from the package" 0 $?
else
  fail "no package for the test version: $out"
fi

finish
