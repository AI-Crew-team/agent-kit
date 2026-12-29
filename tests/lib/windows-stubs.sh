# shellcheck shell=bash
# Stand-ins for what Git for Windows has and this machine lacks, for the suites in tests/windows/. Source it, then call
# windows_stubs DIR. DIR gets:
#   bin/cygpath   maps a Windows path C:\x or C:/x to /x and back, so a converted path still names the same file; like the
#                 real one it takes `..` out by text, not through a link
#   bin/cmd.exe   only `cmd.exe /c mklink /J LINK TARGET`, made as a symlink; each call is one line in $MKLINK_LOG.
#                 Like MSYS, it needs MSYS2_ARG_CONV_EXCL='*', or /c would reach it rewritten
#   native/jq.exe a jq as the Windows build behaves: CRLF without -b, Windows paths only for files, no /dev/fd or /proc,
#                 MSYS argument rewriting unless excluded, HOME in Windows form, no loaded file
#                 (-f, --slurpfile, --rawfile, -L) by a path with a non-ASCII letter, and at most 32767 characters of command line. Each call is one line in $FAKE_JQ_LOG
#   root/C:       a link to /, so that a `C:/...` path opens from a process whose folder is $WIN_ROOT
# The stubs folder goes on PATH. AGENT_KIT_OS is left to the suite.
# shellcheck disable=SC2034  # the names are for the suites

readonly WIN_DRIVE=C:
readonly WIN_BASH_EXE="C:/Program Files/Git/bin/bash.exe"

# win_of P: the mixed Windows form (C:/x) of a posix path, as the cygpath stub gives it.
win_of() { printf '%s%s\n' "$WIN_DRIVE" "$1"; }
# winback P: the backslash form (C:\x).
winback() { local w; w="$(win_of "$1")"; printf '%s\n' "${w//\//\\}"; }
# slashed TEXT: backslashes as slashes, to compare either Windows form.
slashed() { printf '%s\n' "${1//\\//}"; }
# posix_of P: back from either Windows form.
posix_of() { local p="${1//\\//}"; printf '%s\n' "${p#"$WIN_DRIVE"}"; }

# ps_words TEXT: the words of a PowerShell command made of bare words and single-quoted strings, one per line.
ps_words() {
  printf '%s' "$1" | perl -e '
    local $/; my $s = <STDIN>;
    while ($s =~ /\G\s*(?:\x27((?:[^\x27]|\x27\x27)*)\x27|([^\s\x27]+))/gc) {
      my $w = defined $1 ? $1 : $2; $w =~ s/\x27\x27/\x27/g if defined $1; print "$w\n";
    }
    print "UNPARSED\n" if $s =~ /\G\s*\S/;'
}

windows_stubs() {   # windows_stubs DIR
  local dir="$1" real_jq
  real_jq="$(command -v jq)"
  WIN_STUBS="$dir"; WIN_ROOT="$dir/root"; FAKE_JQ="$dir/native/jq.exe"
  export MKLINK_LOG="$dir/mklink.log" FAKE_JQ_LOG="$dir/jq.log"
  mkdir -p "$dir/bin" "$dir/native" "$WIN_ROOT"
  [ -L "$WIN_ROOT/$WIN_DRIVE" ] || ln -s / "$WIN_ROOT/$WIN_DRIVE"
  : >"$MKLINK_LOG"; : >"$FAKE_JQ_LOG"

  cat >"$dir/bin/cygpath" <<'CYG'
#!/usr/bin/env bash
mode=unix abs=0
while [ $# -gt 0 ]; do
  case "$1" in
    --) shift; break ;;
    --unix) mode=unix ;; --windows) mode=windows ;; --mixed) mode=mixed ;; --absolute) abs=1 ;;
    -*) f="${1#-}"
      case "$f" in *u*) mode=unix ;; esac
      case "$f" in *w*) mode=windows ;; esac
      case "$f" in *m*) mode=mixed ;; esac
      case "$f" in *a*) abs=1 ;; esac ;;
    *) break ;;
  esac
  shift
done
[ $# -gt 0 ] || { echo "cygpath: no path" >&2; exit 1; }
for p in "$@"; do
  p="${p//\\//}"
  case "/$p/" in */../*)
    folded="" rest="$p/"
    while [ -n "$rest" ]; do
      part="${rest%%/*}"; rest="${rest#*/}"
      if [ "$part" = .. ]; then folded="${folded%/*}"; elif [ -n "$part" ]; then folded="$folded/$part"; fi
    done
    case "$p" in /*) p="$folded" ;; *) p="${folded#/}" ;; esac ;;
  esac
  if [ "$mode" = unix ]; then
    case "$p" in [Cc]:*) p="${p#??}"; [ -n "$p" ] || p=/ ;; esac
  else
    case "$p" in
      [A-Za-z]:*) ;;
      /*) p="C:$p" ;;
      *) [ "$abs" = 0 ] || p="C:$PWD/$p" ;;
    esac
    [ "$mode" != windows ] || p="${p//\//\\}"
  fi
  printf '%s\n' "$p"
done
CYG

  cat >"$dir/bin/cmd.exe" <<'CMD'
#!/usr/bin/env bash
[ "${MSYS2_ARG_CONV_EXCL:-}" = '*' ] || { echo "cmd.exe stub: MSYS would rewrite /c and /J; set MSYS2_ARG_CONV_EXCL" >&2; exit 1; }
case "${1:-}" in /c|/C) ;; *) echo "cmd.exe stub: only /c" >&2; exit 1 ;; esac
[ "${2:-}" = mklink ] && [ "${3:-}" = /J ] && [ $# -eq 5 ] || { echo "cmd.exe stub: only mklink /J LINK TARGET, got: $*" >&2; exit 1; }
for p in "$4" "$5"; do
  case "$p" in [A-Za-z]:\\*) ;; *) echo "cmd.exe stub: mklink wants a backslash Windows path, got $p" >&2; exit 1 ;; esac
done
printf '%s\t%s\n' "$4" "$5" >>"$MKLINK_LOG"
link="${4//\\//}"; link="${link#??}"
target="${5//\\//}"; target="${target#??}"
[ ! -e "$link" ] && [ ! -L "$link" ] || { echo "Cannot create a file when that file already exists." >&2; exit 1; }
ln -s "$target" "$link"
CMD

  {
    printf '#!/usr/bin/env bash\nREAL_JQ=%q\n' "$real_jq"
    cat <<'JQ'
printf '%s ' "$@" >>"${FAKE_JQ_LOG:-/dev/null}"; printf '\n' >>"${FAKE_JQ_LOG:-/dev/null}"
args=(); binary=0 filter=0 values=0
line=0; for a in "$@"; do quoted="${a//[\\\"]/xx}"; line=$((line + ${#quoted} + 3)); done
[ "$line" -le 32767 ] || { echo "$0: Argument list too long" >&2; exit 126; }
cannot() { echo "jq: error: Could not open $1: No such file or directory" >&2; exit 2; }
file_arg() {   # FILE: the posix path a Windows jq would open, or exit
  local p="${1//\\//}"
  case "$p" in
    /dev/fd/*|/proc/*) cannot "$1" ;;
    [A-Za-z]:*) p="${p#??}" ;;
    /*) cannot "$1" ;;
  esac
  converted="$p"
}
load_arg() {   # the same for a file jq loads itself
  case "$(LC_ALL=C; printf '%s' "$1" | LC_ALL=C tr -d '\040-\176')" in ?*) cannot "$1" ;; esac
  file_arg "$1"
}
while [ $# -gt 0 ]; do
  a="$1"; shift
  if [ "${MSYS2_ARG_CONV_EXCL:-}" != '*' ]; then case "$a" in /*) a="C:/Program Files/Git$a" ;; esac; fi
  case "$a" in
    -b|--binary) binary=1 ;;
    --arg|--argjson) args+=("$a" "$1" "$2"); shift 2 ;;
    --slurpfile|--rawfile) load_arg "$2"; args+=("$a" "$1" "$converted"); shift 2 ;;
    -f|--from-file) load_arg "$1"; args+=("$a" "$converted"); filter=1; shift ;;
    -L) load_arg "$1"; args+=("$a" "$converted"); shift ;;
    -L*) load_arg "${a#-L}"; args+=(-L "$converted") ;;
    --indent) args+=("$a" "$1"); shift ;;
    --args|--jsonargs) values=1; args+=("$a") ;;
    --*) args+=("$a") ;;
    -?*)
      case "$a" in *b*) binary=1; a="${a//b/}" ;; esac
      case "$a" in *f) load_arg "$1"; args+=("$a" "$converted"); filter=1; shift; continue ;; esac
      [ "$a" = - ] || args+=("$a") ;;
    *)
      if [ "$filter" = 0 ]; then filter=1; args+=("$a")
      elif [ "$values" = 1 ]; then args+=("$a")
      else file_arg "$a"; args+=("$converted"); fi ;;
  esac
done
[ -z "${HOME:-}" ] || { h="C:$HOME"; export HOME="${h//\//\\}"; }
if [ "$binary" = 1 ]; then exec "$REAL_JQ" ${args[@]+"${args[@]}"}; fi
"$REAL_JQ" ${args[@]+"${args[@]}"} | sed 's/$/\r/'
exit "${PIPESTATUS[0]}"
JQ
  } >"$FAKE_JQ"
  chmod +x "$dir/bin/cygpath" "$dir/bin/cmd.exe" "$FAKE_JQ"
  export PATH="$dir/bin:$PATH"
}
