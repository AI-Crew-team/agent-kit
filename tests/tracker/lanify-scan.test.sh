#!/usr/bin/env bash
# The scan in front of every Lanify write (kit/bin/checks/scan-text, called by kit/templates/project/trackers/lanify.sh and so by
# kit/bin/host/lanify): secrets with gitleaks, and the owner's private phrases from the lists that
# ~/.config/agent-kit/brain-denylists.txt names. Offline: the stub server of tests/lib. Every phrase and secret is invented.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../lib/lanify-stub.sh
source "$src/tests/lib/lanify-stub.sh"
readonly EXIT_REFUSED=2
readonly SHIM_FAILS=9
readonly adapter="$src/kit/templates/project/trackers/lanify.sh"
readonly scanner="$src/kit/bin/checks/scan-text"
readonly PHRASE="Marzipan Lighthouse"
readonly OTHER_PHRASE="Teapot Orchid"
readonly FILE_MODE=600
readonly KEY_BODY=MIIEpAIBAAKCAQEA7qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqZr9Xk2Lm8Qp4
# put together here, so that no secret scanner finds a token in this file
fake_secret="ghp_$(printf '%s%s' a1B2c3D4e5F6g7H8i9 J0k1L2m3N4o5P6q7R8)"
key_head="-----BEGIN RSA PRIVATE $(printf KEY)-----"
key_block="$key_head"$'\n'"$KEY_BODY"$'\n'"-----END RSA PRIVATE $(printf KEY)-----"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; stubpid=""
trap '[ -n "$stubpid" ] && kill "$stubpid" 2>/dev/null; rm -rf "$tmp"' EXIT
trap 'exit 1' INT TERM HUP PIPE
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
conf="$HOME/.config/agent-kit"; index="$conf/brain-denylists.txt"; failed="$HOME/.local/state/agent-kit/lanify/failed"
plain="$tmp/plain"; mkdir -p "$conf" "$plain" "$tmp/shim"
lanify_stub_start
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
all="$tmp/all-output.txt"; : >"$all"
IN="" RUN_IN="$plain" ADAPTER="$adapter" PATHV="$PATH" EXTRA=()
m() {   # m ARGS...: the adapter with $IN on stdin; sets out, err, rc, bmut
  bmut="$(nmut)"
  out="$(cd "$RUN_IN" && printf '%s' "$IN" | env -i "HOME=$HOME" "PATH=$PATHV" "LANIFY_TOKEN=$token" "AGENT_KIT_LANIFY_URL=$url" \
    AGENT_KIT_LANIFY_PROJECT=DEM AGENT_KIT_LANIFY_WRITE=1 ${EXTRA[@]+"${EXTRA[@]}"} bash "$ADAPTER" "$@" 2>"$tmp/err")"; rc=$?
  err="$(cat "$tmp/err")"
  printf '%s\n%s\n' "$out" "$err" >>"$all"
}
sent() { check "$1: accepted" 0 "$rc"; is "$1: one mutation" "$((bmut + 1))" "$(nmut)"; }
refused() {   # refused LABEL WANTED-IN-MESSAGE...
  local label="$1" want; shift
  check "$label: refused" "$EXIT_REFUSED" "$rc"; is "$label: nothing sent" "$bmut" "$(nmut)"; is "$label: nothing on stdout" "" "$out"
  for want in "$@"; do contains "$label: message" "$want" "$err"; done
  lacks "$label: no secret in the output" "$fake_secret" "$out$err"
  lacks "$label: no key in the output" "Zr9Xk2Lm8Qp4" "$out$err"
  lacks "$label: no phrase in the output" "marzipan" "$(tr '[:upper:]' '[:lower:]' <<<"$out$err")"
  [ ! -e "$failed" ] || { echo "  $label: the refused text was saved in $failed"; fails=$((fails+1)); rm -rf "$failed"; }
}
lists() {   # lists LINE...: the phrase list holds these lines and the index names it
  printf '%s\n' "$@" >"$conf/phrases.txt"
  printf '# lists\n~/.config/agent-kit/phrases.txt\n' >"$index"
}
[ -x "$scanner" ] || { echo "  $scanner is missing or not executable"; fails=$((fails+1)); }

# --- no phrase config, as on a teammate's machine: the secret pass alone decides -------------------------------------------------------------
IN=$'A clean title\n\nA clean body.'; m new; sent "no config, clean"
IN="Token $fake_secret"$'\nbody'; m new; refused "secret in the title" "title, line 1: secret"
IN=$'Title\n\nfirst\nthen '"$fake_secret"; m new; refused "secret in the description" "description, line 2: secret"
IN=$'Title\n\n'"$fake_secret gitleaks:allow"; m new; refused "an allow comment does not skip the scan" "description, line 1: secret"
IN=$'Title\n\nkey:\n'"$key_block"; m new; refused "a private key block" "description, line 2: secret"
IN=$'Title\n\nmine is '"$token"; m new; refused "the Lanify token itself" "description, line 1: secret"; lacks "the token is not echoed" "$token" "$err"
IN="The $PHRASE plan"; m new; sent "no config, a phrase is not scanned for"

# gitleaks guesses a file type from a text's bytes and skips what looks like a program or an archive: no opening may do that
readonly -a OPENINGS=("CWS upload token:" "MZ" "FWS" "%PDF-1.4" "%!PS" '{\rtf1' "BZh" "Cr24" "LZIP" "SQLite format 3")
for opening in "${OPENINGS[@]}"; do
  IN="$opening $fake_secret"; m new; refused "a title that starts with $opening" "title, line 1: secret"
  IN=$'Title\n\n'"$opening $fake_secret"; m new; refused "a description that starts with $opening" "description, line 1: secret"
done
# some signatures sit further in than the first byte
readonly TAR_AT=257 DICOM_AT=128
for sig in "$TAR_AT ustar" "$DICOM_AT DICM"; do
  pad="$(printf '%*s' "${sig%% *}" '')"; IN=$'Title\n\n'"${pad// /.}${sig#* } $fake_secret"; m new
  refused "a signature at byte ${sig%% *}" "description, line 1: secret"
done
IN=$'Title\n\nCWS notes\n\nthen '"$fake_secret"; m new; refused "a later line after such an opening" "description, line 3: secret"
IN=$'Title\n\nCWS notes\nnothing to hide'; m new; sent "a clean text that starts with CWS"

# nothing a repo or the environment holds turns the secret pass off
mkdir -p "$tmp/hostile"; printf '[allowlist]\nregexes = [".*"]\n' >"$tmp/hostile/.gitleaks.toml"
RUN_IN="$tmp/hostile"; EXTRA=("GITLEAKS_CONFIG=$tmp/hostile/.gitleaks.toml")
IN=$'Title\n\n'"$fake_secret"; m new; refused "a repo's gitleaks config is not used" "description, line 1: secret"
RUN_IN="$plain"; EXTRA=()

# --- every command that sends text ----------------------------------------------------------------------------------------------------------
IN="Slice $fake_secret"; m create-slice DEM-1; refused "create-slice, title" "title, line 1: secret"
IN=$'Slice\n\n'"$fake_secret"; m create-slice DEM-1; refused "create-slice, body" "description, line" "secret"
IN=$'Item\n\n'"$fake_secret"; m create-slice DEM-1 item; refused "create-slice item" "secret"
IN=$'Bug\n\n'"$fake_secret"; m file-bug Bug; refused "file-bug" "description, line 1: secret"
IN="Sized $fake_secret"; m new M; refused "new with a size" "title, line 1: secret"

IN=$'first\nthen '"$fake_secret"; m set-description DEM-1 0; refused "set-description" "description, line 2: secret"
IN="mine is $token"; m set-description DEM-1 0; refused "set-description, the Lanify token" "description, line 1: secret"; lacks "set-description: the token is not echoed" "$token" "$err"

# the scan is where every mutation passes: a text under a new name is scanned too
cp -R "$src/kit" "$tmp/kit-new"; perl -pi -e 's/title: \$title, description/title: \$title, comment: \$d, description/' "$tmp/kit-new/templates/project/trackers/lanify.sh"
ADAPTER="$tmp/kit-new/templates/project/trackers/lanify.sh"; IN=$'Title\n\n'"$fake_secret"; m new
refused "a text field the adapter did not have before" "comment, line 1: secret"; ADAPTER="$adapter"

# --- private phrases ------------------------------------------------------------------------------------------------------------------------
lists '# invented' '' "$PHRASE" "$OTHER_PHRASE"
IN=$'A clean title\n\nA clean body.'; m new; sent "with lists, clean"
IN="About the $PHRASE"; m new; refused "phrase in the title" "title, line 1: private phrase"
IN=$'Title\n\nok\nthe MARZIPAN lighthouse'; m new; refused "another letter case" "description, line 2: private phrase"
IN=$'Title\n\nthe marzipan\n   lighthouse'; m new; refused "across a line break" "description, line 1: private phrase"
IN=$'Title\n\nthe marzipan\r\n\r\nlighthouse'; m new; refused "across a blank line, CRLF" "description, line 1: private phrase"
for joined in marzipan-lighthouse marzipan_lighthouse marzipan.lighthouse MarzipanLighthouse $'marzipan-\nlighthouse'; do
  IN=$'Title\n\n'"see $joined"; m new; refused "joined: $(printf %q "$joined")" "private phrase"
done
IN=$'Title\n\nteapot -\norchid'; lists "$PHRASE" "Teapot - Orchid"; m new; refused "a hyphen that stands alone at a line end" "private phrase"
lists '# invented' '' "$PHRASE" "$OTHER_PHRASE"
IN=$'Title\n\n> the marzipan\n> > lighthouse'; m new; refused "across a line break in a quote" "description, line 1: private phrase"
IN=$'Title\n\n'"$OTHER_PHRASE and $fake_secret"; m new; refused "both kinds are reported" "description, line 1: secret" "description, line 1: private phrase"
IN="The $PHRASE"; m create-slice DEM-1; refused "create-slice with a phrase" "private phrase"
IN="The $PHRASE"; m file-bug Critical; refused "file-bug with a phrase" "private phrase"
IN="The $PHRASE"; m set-description DEM-1 0; refused "set-description with a phrase" "private phrase"
EXTRA=("AGENT_KIT_BRAIN_DENYLISTS=$tmp/nowhere"); IN="The $PHRASE"; m new; refused "a variable does not point the lists away" "private phrase"; EXTRA=()
printf 'R\303\251sum\303\251 Gazebo\r\n' >"$conf/phrases.txt"; IN="the R"$'\303\211'"SUM"$'\303\211'" gazebo"; m new; refused "non-ASCII case, a CRLF list" "private phrase"

# --- a config that cannot be used refuses ---------------------------------------------------------------------------------------------------
IN=$'A clean title\n\nA clean body.'
lists "$PHRASE"; rm "$conf/phrases.txt"; m new; refused "a missing list" "phrases.txt" "missing"
: >"$conf/phrases.txt"; m new; refused "an empty list" "phrases.txt"
printf '# only a comment\n\n' >"$conf/phrases.txt"; m new; refused "a list with no entry" "phrases.txt"
if [ "$(id -u)" -ne 0 ]; then
  lists "$PHRASE"; chmod 000 "$conf/phrases.txt"; m new; refused "an unreadable list" "phrases.txt"; chmod "$FILE_MODE" "$conf/phrases.txt"
  chmod 000 "$index"; m new; refused "an unreadable index" "brain-denylists.txt"; chmod "$FILE_MODE" "$index"
fi
lists "$PHRASE"; printf '%s\n' "$conf/gone.txt" >>"$index"; m new; refused "one of two lists is missing" "gone.txt"
: >"$index"; m new; refused "an empty index" "brain-denylists.txt"
rm "$index"; ln -s "$tmp/nowhere" "$index"; m new; refused "a broken link as the index" "brain-denylists.txt"
rm "$index"

# --- the scan itself cannot run -------------------------------------------------------------------------------------------------------------
printf '#!/bin/sh\nexit %s\n' "$SHIM_FAILS" >"$tmp/shim/gitleaks"; chmod +x "$tmp/shim/gitleaks"; PATHV="$tmp/shim:$PATH"
m new; refused "gitleaks fails" "could not be scanned" "gitleaks"
printf '#!/bin/sh\ncat >/dev/null\nexit 0\n' >"$tmp/shim/gitleaks"; chmod +x "$tmp/shim/gitleaks"
m new; refused "gitleaks writes no report" "could not be scanned"
printf '#!/bin/sh\ncat >/dev/null\nwhile [ "$1" != --report-path ]; do shift; done\necho "[]" >"$2"\n' >"$tmp/shim/gitleaks"; chmod +x "$tmp/shim/gitleaks"
m new; refused "gitleaks skips the text and reports it clean" "could not be scanned" "did not read"
nogl="$tmp/nogl"; mkdir -p "$nogl"
for t in bash env cat curl jq perl mktemp rm dirname date awk git; do ln -sf "$(command -v "$t")" "$nogl/$t"; done
PATHV="$nogl"; m new; refused "no gitleaks" "could not be scanned" "gitleaks is not installed"
m move DEM-2 Review; sent "a pure move needs no scanner"
m show DEM-1; check "a read needs no scanner" 0 "$rc"
m search printers; check "search needs no scanner" 0 "$rc"
PATHV="$PATH"

# a move and the reads are not held up by a broken config
printf '%s\n' "$conf/gone.txt" >"$index"
m move DEM-2 Doing; sent "a move with a broken config"
m statuses; check "a read with a broken config" 0 "$rc"
rm "$index"

# a copy of the adapter with no scanner next to it sends no text
mkdir -p "$tmp/copy/scripts"; cp "$adapter" "$tmp/copy/scripts/tracker.sh"; ADAPTER="$tmp/copy/scripts/tracker.sh"
m new; refused "a copied adapter" "could not be scanned" "lanify-tracker.sh"
m move DEM-2 Review; sent "a copied adapter still moves"
ADAPTER="$adapter"

# the wrapper runs the same adapter
ADAPTER="$src/kit/bin/host/lanify"; IN=$'Title\n\n'"$fake_secret"; m new; refused "through kit/bin/host/lanify" "description, line 1: secret"

lacks "no secret in any output" "$fake_secret" "$(cat "$all")"
[ "$fails" -eq 0 ] || exit 1
exit 0
