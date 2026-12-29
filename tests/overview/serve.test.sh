#!/usr/bin/env bash
# serve.mjs: in a remote session the overview page is served once over HTTP, so a Ctrl-click on the
# printed URL in the terminal opens it on the user's own machine.
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1
readonly WAIT_POLLS=50
readonly POLL_MS=100
readonly TOKEN_HEX_LEN=32
readonly HTTP_OK=200
readonly HTTP_NOT_FOUND=404
readonly HTTP_METHOD_NOT_ALLOWED=405
readonly SERVE_MINUTES=0.02
readonly EXIT_PORT_BUSY=3
readonly STEP_OPEN=5
readonly STEP_REPORT=6
readonly TUNNEL_PORT=8765

serve="$src/kit/skills/playtest/scripts/serve.mjs"
skill=kit/skills/playtest/references/overview.md
tmp="$(mktemp -d)"; pids=()
trap 'for p in "${pids[@]}"; do kill "$p" 2>/dev/null; done; rm -rf "$tmp"' EXIT
printf '<!doctype html><title>overview</title><p>page body</p>\n' >"$tmp/overview-7.html"

# get URL: prints the HTTP status, then the body.
get() { node -e 'fetch(process.argv[1]).then(async r=>{console.log(r.status);console.log(await r.text())}).catch(e=>{console.log("ERR "+e.cause?.code);})' "$1"; }
# alive PID: 0 while the process runs.
alive() { kill -0 "$1" 2>/dev/null; }
# wait_dead PID: up to 5 s.
wait_dead() { local _; for _ in $(seq 1 "$WAIT_POLLS"); do alive "$1" || return 0; node -e "setTimeout(()=>{},$POLL_MS)"; done; return 1; }

# Serving: one line, the URL, with a random path ending in the file's name; the command returns at once.
out="$(node "$serve" "$tmp/overview-7.html" --listen 127.0.0.1:0 2>&1)"; check "serve" 0 $?
url="$(printf '%s\n' "$out" | head -1)"
[ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 1 ] || { echo "  serve: printed more than one line: $out"; fails=$((fails+1)); }
re_url="^http://127\.0\.0\.1:[0-9]+/[0-9a-f]{$TOKEN_HEX_LEN}/overview-7\.html\$"
[[ "$url" =~ $re_url ]] || { echo "  serve: not a 127.0.0.1 URL with a 32-hex path: $url"; fails=$((fails+1)); }
port="$(sed -E 's#^http://127\.0\.0\.1:([0-9]+)/.*#\1#' <<<"$url")"
pid="$(lsof -nP -iTCP:"$port" -sTCP:LISTEN -t 2>/dev/null | head -1)"; [ -n "$pid" ] && pids+=("$pid")
[ -n "$pid" ] || { echo "  serve: nothing listens on port $port after the command returned"; fails=$((fails+1)); }

# Another path, the bare token or a POST gets nothing; the server keeps waiting.
base="${url%/overview-7.html}"
contains "wrong path" "$HTTP_NOT_FOUND" "$(get "http://127.0.0.1:$port/overview-7.html")"
contains "token only" "$HTTP_NOT_FOUND" "$(get "$base/")"
contains "other name under the token" "$HTTP_NOT_FOUND" "$(get "$base/overview-8.html")"
post="$(node -e 'fetch(process.argv[1],{method:"POST"}).then(r=>console.log(r.status))' "$url")"
contains "POST" "$HTTP_METHOD_NOT_ALLOWED" "$post"
[ -n "$pid" ] && { alive "$pid" || { echo "  serve: stopped after a refused request"; fails=$((fails+1)); }; }

# The page itself: 200, the file's bytes, no caching; then the server stops.
page="$(get "$url")"
contains "page" "$HTTP_OK" "$page"; contains "page" "page body" "$page"
hdr="$(curl -sI "$url" 2>/dev/null || true)"   # HEAD may race the stop; only checked when it answers
[ -z "$hdr" ] || contains "HEAD" "text/html" "$hdr"
[ -n "$pid" ] && { wait_dead "$pid" || { echo "  serve: still running after it served the page"; fails=$((fails+1)); }; }

# The time limit: with nobody clicking, the server stops by itself.
out="$(node "$serve" "$tmp/overview-7.html" --listen 127.0.0.1:0 --minutes "$SERVE_MINUTES" 2>&1)"; check "serve with a limit" 0 $?
port2="$(sed -E 's#^http://127.0.0.1:([0-9]+)/.*#\1#' <<<"$out")"
pid2="$(lsof -nP -iTCP:"$port2" -sTCP:LISTEN -t 2>/dev/null | head -1)"; [ -n "$pid2" ] && pids+=("$pid2")
[ -n "$pid2" ] && { wait_dead "$pid2" || { echo "  serve: still running past --minutes 0.02"; fails=$((fails+1)); }; }

# A listen address that is not localhost appears in the URL as given (a tailnet address, say).
out="$(node "$serve" "$tmp/overview-7.html" --listen 127.0.0.2:0 --minutes "$SERVE_MINUTES" 2>&1)"; rc=$?
if [ "$rc" = 0 ]; then
  contains "other host" "http://127.0.0.2:" "$out"
  p3="$(sed -E 's#^http://127\.0\.0\.2:([0-9]+)/.*#\1#' <<<"$out")"; q="$(lsof -nP -iTCP:"$p3" -sTCP:LISTEN -t 2>/dev/null | head -1)"; [ -n "$q" ] && pids+=("$q")
else
  contains "other host refused" "cannot listen on 127.0.0.2" "$out"   # macOS binds only 127.0.0.1 unless aliased
fi

# A busy port: exit 3 and say so, nothing left running.
node -e 'require("net").createServer().listen(0,"127.0.0.1",function(){console.log(this.address().port)})' >"$tmp/busy" &
pids+=("$!")
for _ in $(seq 1 "$WAIT_POLLS"); do [ -s "$tmp/busy" ] && break; node -e "setTimeout(()=>{},$POLL_MS)"; done
busy="$(cat "$tmp/busy")"
out="$(node "$serve" "$tmp/overview-7.html" --listen "127.0.0.1:$busy" 2>&1)"; check "busy port" "$EXIT_PORT_BUSY" $?
contains "busy port" "cannot listen on 127.0.0.1:$busy" "$out"

# Usage: a missing or unreadable file, a bad --listen or --minutes: exit 1, nothing served.
node "$serve" >/dev/null 2>&1; check "no file" 1 $?
node "$serve" "$tmp/none.html" --listen 127.0.0.1:0 >/dev/null 2>&1; check "missing file" 1 $?
node "$serve" "$tmp/overview-7.html" --listen nope >/dev/null 2>&1; check "bad --listen" 1 $?
node "$serve" "$tmp/overview-7.html" --listen 127.0.0.1:0 --minutes 0 >/dev/null 2>&1; check "bad --minutes" 1 $?

# --pid-file holds the PID of the server left running, so the caller can record it with kit-bin/stages/started.
out="$(node "$serve" "$tmp/overview-7.html" --listen 127.0.0.1:0 --minutes "$SERVE_MINUTES" --pid-file "$tmp/serve.pid" 2>&1)"; check "serve with --pid-file" 0 $?
port4="$(sed -E 's#^http://127.0.0.1:([0-9]+)/.*#\1#' <<<"$out")"
pid4="$(lsof -nP -iTCP:"$port4" -sTCP:LISTEN -t 2>/dev/null | head -1)"; [ -n "$pid4" ] && pids+=("$pid4")
[ -n "$pid4" ] && [ "$(cat "$tmp/serve.pid" 2>/dev/null)" = "$pid4" ] || { echo "  --pid-file: holds '$(cat "$tmp/serve.pid" 2>/dev/null)', the server is '$pid4'"; fails=$((fails+1)); }

# The skill: step 5 serves in a remote session instead of opening on the remote screen, gives the URL a line of its own
# (so a click in the terminal finds it), names the laptop's tunnel line and the variable that sets the address; a plain `open` stays for a local session.
open_re="^## Step ${STEP_OPEN}: Open"; report_re="^## Step ${STEP_REPORT}: Report"
s5="$(awk -v start="$open_re" -v stop="$report_re" '$0 ~ start {p=1} $0 ~ stop {p=0} p' "$skill")"
for want in 'SSH_CONNECTION' 'or `AGENT_KIT_OVERVIEW_SERVE` is set' '<scripts>/serve.mjs' 'on a line by itself' "LocalForward $TUNNEL_PORT 127.0.0.1:$TUNNEL_PORT" \
            'open <html>' 'xdg-open <html>' 'do not run `open`'; do
  contains "step $STEP_OPEN" "$want" "$s5"
done
contains "Finished when" 'or its URL was served' "$(awk '/^## Finished when/{p=1} p' "$skill")"

exit "$fails"
