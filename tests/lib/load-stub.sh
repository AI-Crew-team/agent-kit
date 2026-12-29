# shellcheck shell=bash
# Fake machine numbers for the suites that read the run time and load columns of the check logs, so no assertion
# depends on the real load or clock. Source it after lib.sh.
# install_load_stub DIR: write fake `getconf`, `date` and `sysctl` to DIR and the files they read. The caller puts DIR first on
# PATH and exports AGENT_KIT_LOADAVG_FILE="$DIR/load".
#   DIR/load   a /proc/loadavg line, first field STUB_LOAD_START
#   DIR/cpus   what `getconf _NPROCESSORS_ONLN` prints, STUB_CPUS
#   DIR/epoch  absent: `date +%s` is the real clock; present: `date +%s` prints it
#   DIR/slow   present (with DIR/epoch): the CPU count takes STUB_SAMPLE_COST seconds on the fake clock, a slow sampler
# `sysctl -n vm.loadavg` always fails, so a load file that cannot be read gives null on macOS too, never the real load.
# shellcheck disable=SC2034  # read by the suites that source this file
if [ -z "${STUB_LOAD_START:-}" ]; then
  readonly STUB_LOAD_START=2.5
  readonly STUB_LOAD_END=9.75
  readonly STUB_CPUS=6
  readonly STUB_SAMPLE_COST=100
  # true for a log row that has the four keys, each null
  readonly LOAD_KEYS_NULL='. as $r | ["ran_s", "load_start", "load_end", "cpus"] | all(. as $k | ($r | has($k)) and $r[$k] == null)'
  # true for a log row whose four keys are JSON numbers
  readonly LOAD_KEYS_NUMBERS='[.ran_s, .load_start, .load_end, .cpus] | all(type == "number")'
fi
# stub_load_line LOAD: a /proc/loadavg line with that 1-minute average
stub_load_line() { printf '%s 1.00 1.00 1/1 1\n' "$1"; }
install_load_stub() {
  local d="$1" real_getconf real_date real_sysctl
  mkdir -p "$d"
  real_getconf="$(command -v getconf)"; real_date="$(command -v date)"
  real_sysctl="$(command -v sysctl || echo false)"
  stub_load_line "$STUB_LOAD_START" >"$d/load"
  echo "$STUB_CPUS" >"$d/cpus"
  cat >"$d/getconf" <<STUB
#!/bin/sh
if [ "\$1" = _NPROCESSORS_ONLN ]; then
  if [ -f "$d/slow" ] && [ -f "$d/epoch" ]; then read -r now <"$d/epoch"; echo \$((now + $STUB_SAMPLE_COST)) >"$d/epoch"; fi
  exec cat "$d/cpus"
fi
exec "$real_getconf" "\$@"
STUB
  cat >"$d/date" <<STUB
#!/bin/sh
if [ "\$*" = +%s ] && [ -f "$d/epoch" ]; then exec cat "$d/epoch"; fi
exec "$real_date" "\$@"
STUB
  cat >"$d/sysctl" <<STUB
#!/bin/sh
[ "\$*" = "-n vm.loadavg" ] && exit 1
exec "$real_sysctl" "\$@"
STUB
  chmod +x "$d/getconf" "$d/date" "$d/sysctl"
}
