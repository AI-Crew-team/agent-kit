# shellcheck shell=bash
# A suite that cannot run a part because this computer lacks a tool says so here, and never ends as a pass. Sourced by
# tests/lib/lib.sh and tests/lib/dist.sh, and first by a suite that ends before it reaches them.
#   incomplete REASON       remember that a part did not run; the suite goes on
#   end_suite FAILS         the suite's last line: 1 when something failed, else EXIT_INCOMPLETE after an `incomplete`, else 0
# tests/run.sh reads the line and the exit code (SKIP), and bin/release-gate refuses a release on it. bin/release-gate also runs
# every suite whose text calls incomplete again at each release: a pass in the ledger does not say which tools were there.
# A part that does not apply to this system, or a case about a missing tool, is no reason to call it.
if [ -z "${INCOMPLETE_DEFINED:-}" ]; then
  readonly INCOMPLETE_DEFINED=1
  readonly EXIT_INCOMPLETE=77 INCOMPLETE_MARK='suite-incomplete: '
  suite_is_incomplete=0
fi
incomplete() { echo "$INCOMPLETE_MARK$1"; suite_is_incomplete=1; }
end_suite() {
  [ "$1" -eq 0 ] || exit 1
  [ "$suite_is_incomplete" -eq 0 ] || exit "$EXIT_INCOMPLETE"
  exit 0
}
