# shellcheck shell=bash
# Stand-ins for old gitleaks releases, which a suite cannot download. They refuse what the real ones refuse (an unknown
# command: exit 1, an unknown flag: exit 126), hide a finding behind `gitleaks:allow` unless told not to, really read the
# --source file, and write a JSON report in gitleaks' shape. `protect --staged` reads the staged lines and, like the real
# one, ends with 0 and an ERR line when git fails.
# Flavours: 8.16.0 (no --ignore-gitleaks-allow, no --gitleaks-ignore-path), 8.18.4 (has both, applies a .gitleaksignore of
# the current folder, which the stand-in takes as ignoring everything, and `detect` reads a file 10000 bytes at a time, so
# that a finding across two reads is lost; `protect` does not cut), 8.10.0 (no --no-banner).

# old_gitleaks_make DIR FLAVOUR: DIR/gitleaks. Each call adds "cwd-entries=N ARGS" to DIR/log.
old_gitleaks_make() {
  mkdir -p "$1"
  cat >"$1/standin.py" <<'PY'
import json, os, re, subprocess, sys

folder, flavour, args = sys.argv[1], sys.argv[2], sys.argv[3:]
with open(os.path.join(folder, "log"), "a") as log:
    log.write("cwd-entries=%d %s\n" % (len(os.listdir(".")), " ".join(args)))

def stop(code, text):
    sys.stderr.write(text + "\n")
    sys.exit(code)

if args[:1] == ["version"]:
    # Debian's build of 8.16.0 knows no version number, so nothing may rest on it.
    print("version is set by build process" if flavour == "8.16.0" else flavour)
    sys.exit(0)
if args[:1] == ["protect"] and flavour != "8.10.0":
    for word in args[1:]:
        if word not in ("--staged", "--redact", "--no-banner", "--help"):
            stop(126, "Error: unknown flag: %s" % word)
    if "--help" in args:
        sys.exit(0)
    diff = subprocess.run(["git", "diff", "--cached", "-U0"], capture_output=True, text=True, errors="replace")
    if diff.returncode:
        stop(0, "ERR " + diff.stderr)
    for line in diff.stdout.split("\n"):
        if line.startswith("+") and "gitleaks:allow" not in line and re.search(r"ghp_[0-9A-Za-z]{36}", line):
            stop(1, "WRN leaks found: 1")
    sys.exit(0)
if args[:1] != ["detect"]:
    stop(1, 'Error: unknown command "%s" for "gitleaks"' % (args[0] if args else ""))

switches = {"--no-git", "--redact", "--verbose", "-v", "--help", "-h"}
valued = {"--source", "-s", "--config", "-c", "--report-format", "-f", "--report-path", "-r", "--exit-code",
          "--log-level", "-l", "--log-opts"}
if flavour != "8.10.0":
    switches.add("--no-banner")
if flavour == "8.18.4":
    switches.add("--ignore-gitleaks-allow")
    valued.update({"--gitleaks-ignore-path", "-i"})

opts, rest = {}, args[1:]
while rest:
    word = rest.pop(0)
    name, eq, value = word.partition("=")
    if name in switches:
        opts[name] = True
    elif name in valued and (eq or rest):
        opts[name] = value if eq else rest.pop(0)
    else:
        stop(126, "Error: unknown flag: %s" % name)
if "--help" in opts or "-h" in opts:
    print("detect secrets in code\n\nFlags:")
    for flag in sorted(switches | valued):
        print("      " + flag)
    sys.exit(0)

def opt(long, short, default=None):
    return opts.get(long, opts.get(short, default))

source = opt("--source", "-s", ".")
if "--no-git" not in opts and not os.path.isdir(os.path.join(source, ".git")):
    stop(1, "not a git repository")

config = opt("--config", "-c") or os.environ.get("GITLEAKS_CONFIG")
rules = [("github-pat", r"ghp_[0-9A-Za-z]{36}")]
if config:
    with open(config) as handle:
        text = handle.read()
    own = re.findall(r'^\s*id\s*=\s*"([^"]*)"\s*\n\s*regex\s*=\s*"([^"]*)"', text, re.M)
    if not re.search(r"^\s*useDefault\s*=\s*true", text, re.M):
        rules = []
    rules += own

if os.path.isdir(source):
    files = [os.path.join(top, name) for top, _, names in os.walk(source) for name in names]
else:
    files = [source]
allow_counts = "--ignore-gitleaks-allow" not in opts
PIECE = 10000 if flavour == "8.18.4" else 0
found = []
for path in files:
    with open(path, "rb") as handle:
        data = handle.read()
    size = PIECE or max(len(data), 1)
    before = 0
    for start in range(0, len(data), size):
        lines = data[start:start + size].decode("utf-8", "replace").split("\n")
        for number, line in enumerate(lines, before):
            if allow_counts and "gitleaks:allow" in line:
                continue
            for rule, regex in rules:
                if re.search(regex, line):
                    found.append({"RuleID": rule, "StartLine": number, "EndLine": number, "File": path,
                                  "Match": "REDACTED", "Secret": "REDACTED"})
        before += len(lines) - 1
if flavour == "8.18.4":
    ignore = opt("--gitleaks-ignore-path", "-i", ".")
    if os.path.isdir(ignore):
        ignore = os.path.join(ignore, ".gitleaksignore")
    if os.path.isfile(ignore):
        found = []

report = opt("--report-path", "-r")
if report:
    with open(report, "w") as handle:
        json.dump(found, handle)
sys.exit(int(opt("--exit-code", "--exit-code", 1)) if found else 0)
PY
  printf '#!/bin/sh\nexec python3 -I "%s/standin.py" "%s" "%s" "$@"\n' "$1" "$1" "$2" >"$1/gitleaks"
  chmod +x "$1/gitleaks"
}

# path_without_gitleaks DIR: DIR holds a link to every program on PATH except gitleaks, to be used as the whole PATH.
path_without_gitleaks() {
  local entry program
  local -a entries
  mkdir -p "$1"
  IFS=: read -r -a entries <<<"$PATH"
  for entry in "${entries[@]}"; do
    [ -n "$entry" ] || continue
    for program in "$entry"/*; do
      [ -x "$program" ] && [ ! -e "$1/${program##*/}" ] || continue
      [ "${program##*/}" = gitleaks ] || ln -s "$program" "$1/${program##*/}" 2>/dev/null
    done
  done
}
