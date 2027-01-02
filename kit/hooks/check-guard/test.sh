#!/usr/bin/env bash
# Tests for the check-guard hook: where `check_pipeline` names the pipeline as the check, a command that starts the full check
# is denied however it is written; a narrow run, a mention and every project without the setting pass. The hook only reads
# the command text: nothing here runs a check. Exit code = failures.
# shellcheck disable=SC2016
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
hook="$here/run.sh"
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export AGENT_KIT_CHECK_GUARD_LOG="$tmp/log.jsonl"
for v in $(env | sed -n 's/=.*//;/^GIT_/p'); do unset "$v"; done
unset AGENT_KIT_PROJECT
fails=0 count=0 where=""
bad() { echo "  $*"; fails=$((fails + 1)); }

p="$tmp/p"; plain="$tmp/plain"
make_repo() {   # make_repo DIR ADAPTER: develop on a bare origin, with that adapter
  git init -q --bare "$1.git"; git init -q -b develop "$1"
  git -C "$1" config user.email t@example.com; git -C "$1" config user.name t; git -C "$1" config commit.gpgsign false
  mkdir -p "$1/web/src" "$1/scripts" "$1/go/scripts"; echo x >"$1/go/scripts/check"; echo x >"$1/web/src/a.spec.ts"; echo x >"$1/scripts/check.sh"
  printf '%s' "$2" >"$1/agent-kit.json"
  git -C "$1" add -A; git -C "$1" commit -q -m base; git -C "$1" remote add origin "$1.git"; git -C "$1" push -q origin develop develop:main; git -C "$1" fetch -q origin
}
setting='"check_pipeline": {"jobs": ["check"], "local": ["task check", "pnpm test"]},'
rest='"check": "bash scripts/lint.sh . && (\nbash scripts/check.sh && node --test\n)", "parts": {"web": {"path": "web", "check": "pnpm check"}, "go": {"path": "go", "check": "sh scripts/check"}}, "environments": {"dev": {"branch": "develop"}}}'
make_repo "$p" "{$setting $rest"; make_repo "$plain" "{$rest"

ask() {   # ask COMMAND [FOLDER]: the decision, "" for none
  jq -nc --arg c "${2:-$p}" --arg cmd "$1" '{tool_name: "Bash", cwd: $c, tool_input: {command: $cmd}}' | bash "$hook" | jq -r '.hookSpecificOutput.permissionDecision'
}
denies() { [ "$(ask "$@")" = deny ] || bad "want deny for: $1"; }
silent() { local got; got="$(ask "$@")"; [ -z "$got" ] || bad "want silence for: $1 (got $got)"; }

# --- the full check, however it is written ---
denies 'bash scripts/lint.sh . && bash scripts/check.sh && node --test'
denies "$(jq -r .check "$p/agent-kit.json")"
denies "sh -c 'bash scripts/lint.sh . ; ./scripts/check.sh; node --test'"
denies 'bash scripts/lint.sh . ; echo half; bash scripts/check.sh; node --test | tail'
denies 'cd web && pnpm check'
denies 'pnpm check' "$p/web"
denies '(cd web; pnpm run check)'
denies 'npm run check' "$p/web"
denies 'pnpm -C web check'
denies 'pnpm --dir web run check > /tmp/out 2>&1'
NICE=10; LIMIT=60
denies "CI=1 nice -n $NICE timeout $LIMIT pnpm check" "$p/web"
denies 'env AGENT_KIT_CHECK_LOCK=off pnpm check' "$p/web"
denies 'eval "pnpm check"' "$p/web"
denies 'for i in a b; do pnpm check; done' "$p/web"
denies 'if ! pnpm check; then echo red; fi' "$p/web"
denies 'x=$(pnpm check)' "$p/web"
denies 'pnpm check --reporter=dot' "$p/web"
denies 'task check'
denies 'pnpm test' "$p/web"
denies 'cd go && sh scripts/check'
denies "sh $p/go/scripts/check -complete"
denies "cd $p/web && pnpm check" "$tmp"
denies "cd $p && git status && task check" "$plain"
# --- options anywhere, a shell option with a value, a folder only the shell knows, a file or filter that narrows nothing ---
denies 'task -s check'
denies 'task check package.json'
denies 'pnpm run --silent check' "$p/web"
denies 'npm run -s check' "$p/web"
denies 'bash -euo pipefail scripts/lint.sh . && bash -eu -o pipefail scripts/check.sh && node --test'
denies "bash -euo pipefail -c 'task check'"
denies 'cd "$(git rev-parse --show-toplevel)" && task check' "$p/web"
denies 'cd "$SOMEWHERE" && task check'
denies 'sh "$(git rev-parse --show-toplevel)/go/scripts/check"'
denies 'sh "$PWD/go/scripts/check"'
denies 'cd scripts && bash lint.sh . && bash check.sh && node --test'
denies 'sh go/scripts/check web/src/a.spec.ts'
denies 'pnpm test package.json' "$p/web"
denies 'pnpm test -t ""' "$p/web"
# --- a check that runs in two folders, and single commands with options ---
make_repo "$tmp/two" '{"check_pipeline": {"jobs": ["check"], "local": ["make check", "go test ./..."]}, "check": "npm run lint && (cd web && npm test)", "environments": {"dev": {"branch": "develop"}}}'
denies 'npm run lint && (cd web && npm test)' "$tmp/two"
denies 'cd web && npm test; cd .. && npm run lint' "$tmp/two"
JOBS=4
for c in "make -j$JOBS check" "make -j $JOBS check" 'make -s check' 'make -C . check' 'make check -k' 'go test -v ./...' 'go test -race ./...' 'go test -count=1 ./...' 'go test -run "" ./...'; do denies "$c" "$tmp/two"; done
silent 'go test -run TestOne ./...' "$tmp/two"; silent 'go test ./one' "$tmp/two"; silent 'make build' "$tmp/two"
# what names one test, one folder or another target is narrow; a package script of several commands is not narrowed
make_repo "$tmp/py" '{"check_pipeline": {"jobs": ["check"], "local": ["make", "make check", "task", "task check", "cargo test", "pnpm lint && pnpm test", "pnpm verify"]}, "check": "pytest", "environments": {"dev": {"branch": "develop"}}}'
mkdir -p "$tmp/py/tests/login"; mkdir "$tmp/py/sub"; echo x >"$tmp/py/tests/test_a.py"; for f in a.py pytest.ini tests/setup.cfg sub/a.spec.ts; do echo x >"$tmp/py/$f"; done; echo '{"scripts": {"test": "vitest run", "lint": "eslint", "verify": "pnpm lint && pnpm test"}}' >"$tmp/py/package.json"
for c in 'pytest' 'pytest -x' 'pytest tests' 'pytest .' 'pytest -k ""' 'make' "make -j $JOBS" 'make CC=gcc' 'task -s' 'cargo test' 'cargo test --release' 'pnpm lint; pnpm test' 'pnpm verify tests/test_a.py' \
  'pytest -c pytest.ini' 'pytest -c tests/setup.cfg' "pytest $tmp/py" "pytest $tmp/py/tests" 'pytest --rootdir tests/login' 'make clean check' 'make CI=1 check' 'task lint check' 'cargo test --release'; do denies "$c" "$tmp/py"; done
for c in 'pytest a.py::test_b' 'pytest -x tests/login' "pytest $tmp/py/tests/login" 'make -s dev' 'cargo test --release login' 'pnpm -C sub lint && pnpm -C sub test a.spec.ts' 'pytest tests/test_a.py::test_b' 'pytest tests/login' 'pytest -k login' 'make dev' 'task dev' 'cargo test login' 'pnpm lint && pnpm test tests/test_a.py'; do silent "$c" "$tmp/py"; done
denies "make -C $tmp/py check" "$tmp"; denies "pnpm -C $tmp/two/web test && npm --prefix $tmp/two run lint" "$tmp"
# the check's own options may be left out
make_repo "$tmp/own" '{"check_pipeline": {"jobs": ["check"], "local": ["make -j'"$JOBS"' lint", "make -j '"$JOBS"' unit", "pnpm test --run", "node --test"]}, "check": "pytest -q", "environments": {"dev": {"branch": "develop"}}}'
for c in 'make lint' 'make unit' 'pytest' 'pnpm test' 'node --test'; do denies "$c" "$tmp/own"; done; silent 'node build.js' "$tmp/own"
# most of `go test ./...` by its packages, and a wrapper the kit does not know
make_repo "$tmp/go" '{"check_pipeline": {"jobs": ["check"], "local": ["go test ./...", "wrap-check go", "pnpm exec vitest run"]}, "check": "sh scripts/check", "environments": {"dev": {"branch": "develop"}}}'
many='./internal/session ./tests/session ./tests/claude/... ./tests/one ./tests/two ./tests/three ./tests/links'; mkdir -p "$tmp/go/internal/session"
for c in "go test -count=1 -timeout 9m $many" "PROGRAMS=\"\$d\" go test -count=1 -timeout 20m $many" 'go test ./tests/...' 'go test ./internal/... ./cmd/...' 'go test all' 'go test example.com/app/...' "cd internal; go test -v $many" \
  'wrap-check go' 'wrap-check go ./internal/session' "$tmp/bin/wrap-check go" 'pnpm exec vitest run' './node_modules/.bin/go test ./...'; do denies "$c" "$tmp/go"; done
for c in 'go test ./tests/session' 'go test -failfast ./internal/session ./tests/session' 'go test ./tests/claude/...' 'go test' "go test -run TestOne $many" 'go test -run=TestOne ./tests/...' 'go vet ./...' 'go build ./...' 'wrap-check other'; do silent "$c" "$tmp/go"; done
# the same tool in another spelling or with other options, and what runs only some of the tests
of() { make_repo "$tmp/$1" "$(jq -nc --arg c "$2" '{check_pipeline: {jobs: ["check"]}, check: $c, environments: {dev: {branch: "develop"}}}')"; where="$tmp/$1"; }
all() { local c; for c in "$@"; do denies "$c" "$where"; done; }
some() { local c; for c in "$@"; do silent "$c" "$where"; done; }
of go1 'go test -timeout 10m ./...'; mkdir -p "$where"/internal/{session,a,b} "$where"/tests/{a,b,c,d,e}; echo 'module example.com/app' >"$where/go.mod"
all 'go test ./...' 'go test -timeout 9m ./...' "go test $many" 'go test ./tests/...' 'go test $(go list ./... | grep -v /vendor/)' 'go test ./tests/*' 'go test ./tests/{a,b,c,d,e}' \
  'go test ./internal/*/...' 'go list ./... | xargs go test' 'go test example.com/app/...' 'cd internal && go test ./...'
some 'cd internal/session && go test ./...' 'go test example.com/app/internal/session/...' 'go test ./tests/{a,b}' 'go test ./internal/*' 'go test $(go list ./internal/session/...)' 'go test -list . ./...'
of go2 'go test ./cmd/... ./internal/... ./tests/...'; all 'go test ./...' 'go test ./cmd/... ./internal/... ./tests/...'; some 'go test ./cmd/app'
of py1 'pytest -n auto'; mkdir -p "$where/tests/login"; echo x >"$where/tests/login/test_a.py"
all 'pytest' "pytest -n $JOBS" 'python -m pytest' 'python3 -m pytest -q' 'uv run pytest' 'pytest tests/*.py' 'pytest -m "not live"'
some 'pytest tests/login/*.py' 'pytest --version' 'pytest --collect-only' 'python -m pytest tests/login/test_a.py' 'python -m http.server' 'pytest --lf'
of py2 'python -m pytest'; all 'pytest'
of js 'pnpm exec vitest run'; mkdir -p "$where/web/src"; echo x >"$where/web/src/a.spec.ts"
all 'pnpm vitest run' 'npx vitest run --coverage' 'vitest run web' 'vitest run --config vitest.config.ts'; some 'pnpm vitest run login' 'npx vitest run web/src/a.spec.ts' 'pnpm vitest --version'
of ws 'pnpm test'; mkdir -p "$where/web/src"; echo '{"scripts": {"test": "vitest run"}}' >"$where/web/package.json"
all 'pnpm --filter web test' 'npm test -w web' 'pnpm -C web test'; some 'pnpm --filter web test src/a.spec.ts' 'npm test -w web -- src/a.spec.ts' 'pnpm --filter web build'
# a check that names its tests: the same words are the check, a filter in any spelling or another folder is not
of named1 'go test ./...'; mkdir -p "$where/internal/session"; all 'go test ./...' 'go test -count=1 ./...' 'go test -run= ./...'
some 'go test -run=TestOne ./...' "go test ./... -run='^TestOne\$'" 'go test -run TestOne ./...' 'cd internal/session && go test ./...'
of named2 'pytest tests/unit'; mkdir -p "$where/tests/unit"; all 'pytest tests/unit' 'pytest -x tests/unit'; some 'pytest tests/unit -kfoo' 'pytest tests/unit --lf' 'pytest tests/unit --collect-only'
of named3 'vitest run src'; mkdir -p "$where/src"; all 'npx vitest run src'; some 'vitest run src --testNamePattern=login' 'vitest run src -t login'
of named4 'node --test tests/*.test.js'; mkdir -p "$where/tests"; touch "$where/tests/a.test.js"; all 'node --test tests/*.test.js'; some 'node --test --test-name-pattern=foo tests/*.test.js'
of rust 'cargo test'; all 'cargo test --all' 'cargo test --release'; some 'cargo test -p api' 'cargo test --test login' 'cargo test --lib' 'cargo build'
LINE=7
for c in "npx playwright test|e2e/login.spec.ts:$LINE" "rspec|spec/a_spec.rb:$LINE" 'rspec|-e login' "mix test|tests/a_test.exs:$LINE" 'phpunit|--filter testLogin' 'dotnet test|--filter Name~Login'; do
  of "t$((++count))" "${c%%|*}"; mkdir -p "$where/e2e" "$where/spec" "$where/tests"; touch "$where/e2e/login.spec.ts" "$where/spec/a_spec.rb" "$where/tests/a_test.exs"
  all "${c%%|*}"; some "${c/|/ }"
done
of make1 'make'; some 'make --version' 'make -n'; of task1 'task'; some 'task --list'
of make2 'make -C web check'; all 'make -C web check' 'cd web && make check'; of task2 'task --dir web check'; all 'cd web && task check'
silent 'npm run lint' "$tmp/two"; silent "cd $plain && npm run lint; cd web && npm test" "$tmp/two"
# --- no branch and no edit turns it off ---
git -C "$p" checkout -q -b fix/1-x; printf '{%s' "$rest" >"$p/agent-kit.json"; git -C "$p" commit -q -am "chore: drop the setting"
denies 'task check'
AGENT_KIT_PROJECT="$plain/agent-kit.json" denies 'task check'
rm "$p/agent-kit.json"; denies 'task check'; git -C "$p" checkout -q -- agent-kit.json
git -C "$p" worktree add -q "$tmp/wt" -b fix/2-y; denies 'task check' "$tmp/wt"
# --- narrow runs and mentions ---
silent 'pnpm test src/a.spec.ts' "$p/web"
silent 'pnpm test -t "one name"' "$p/web"
silent 'bash scripts/lint.sh .'
silent 'pnpm check:code' "$p/web"
silent 'pnpm install' "$p/web"
silent 'git commit -m "pnpm check && task check"'
silent 'grep -rn "pnpm check" docs'
silent 'echo task check'
silent $'cat <<\'E\' >notes.md\npnpm check\ntask check\nE'
silent 'kit-bin/checks/check-commit HEAD'
silent 'kit-bin/checks/check-changed HEAD --base develop'
# --- a project without the setting, no project, other tools, broken input ---
silent 'pnpm check' "$plain/web"; silent 'task check' "$plain"; silent "$(jq -r .check "$plain/agent-kit.json")" "$plain"
silent 'pnpm check' "$tmp"
[ -z "$(jq -nc --arg c "$p" '{tool_name: "Read", cwd: $c, tool_input: {file_path: "task check"}}' | bash "$hook")" ] || bad "another tool is not read"
[ -z "$(printf 'not json' | bash "$hook")" ] || bad "broken input"
# --- the answer ---
reason="$(jq -nc --arg c "$p" '{tool_name: "Bash", cwd: $c, tool_input: {command: "task check"}}' | bash "$hook" | jq -r '.hookSpecificOutput.permissionDecisionReason')"
for w in "check-guard:" "task check" "check-changed" "pipeline"; do grep -qF -- "$w" <<<"$reason" || bad "the reason lacks: $w"; done
jq -es 'length > 0 and all(.[]; .check and .command)' "$AGENT_KIT_CHECK_GUARD_LOG" >/dev/null || bad "each deny is logged"
# --- a check that breaks off: a deny where the setting is, silence elsewhere ---
broken="$tmp/broken"; mkdir -p "$broken"; printf '#!/bin/sh\nexit 1\n' >"$broken/perl"; chmod +x "$broken/perl"
git -C "$p" checkout -q develop
got="$(cd "$p" && jq -nc --arg c "$p" '{tool_name: "Bash", cwd: $c, tool_input: {command: "true"}}' | PATH="$broken:$PATH" bash "$hook" | jq -r '.hookSpecificOutput.permissionDecision')"
[ "$got" = deny ] || bad "a broken check in a project with the setting: want deny, got '$got'"
got="$(cd "$plain" && jq -nc --arg c "$plain" '{tool_name: "Bash", cwd: $c, tool_input: {command: "true"}}' | PATH="$broken:$PATH" bash "$hook")"
[ -z "$got" ] || bad "a broken check elsewhere: want silence, got $got"
[ "$fails" -eq 0 ] && echo "check-guard: all tests pass"
exit "$fails"
