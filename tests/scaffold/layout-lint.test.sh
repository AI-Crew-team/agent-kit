#!/usr/bin/env bash
# The architecture lint, proven with the real generators of the Go server and Vue 3 rows of references/stacks.md, run as the
# two parts of one monorepo project (answers `parts` and `part_stacks`, built from the rows). Network, golangci-lint, go, pnpm and
# oxlint; several minutes. The suite starts no server and leaves no process behind: every command runs to its end.
#   server/: internal/tasks/{domain,app,adapters/memory}, tasks.go and .golangci.yml with depguard. The unmodified project passes
#     `golangci-lint run ./...` and `go test ./...`. A file in domain that imports another module's package, another module that
#     imports tasks/domain, and a domain file that imports adapters/memory all fail lint (the first two name depguard); another
#     module that imports only the entry package `internal/tasks` passes.
#   web/: src/modules/tasks/{domain,data,ui} and index.ts, and .oxlintrc.json restricting imports. The unmodified project passes
#     `pnpm lint` and `pnpm test`; domain importing ui, and data importing ui, fail `pnpm lint`.
source "$(dirname "$0")/../lib/lib.sh"
readonly PROOF_NAME=house-proof TAIL_LINES=8 TAIL_N=3 PREVIEW_BYTES=300
readonly ROW_VUE="Vue 3 (web)" ROW_GO="Go server (server)"
stacks="$src/kit/skills/scaffold/references/stacks.md"
script="$src/kit/skills/scaffold/scripts/scaffold.sh"
bad() { echo "  $1"; fails=$((fails+1)); }
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
val() {
  awk -v h="### $2" -v k="- $3: \`" '
    $0 == h { f = 1; next }
    /^##/ && f { exit }
    f && index($0, k) == 1 { v = substr($0, length(k) + 1); if (v ~ /`[[:space:]]*$/) { sub(/`[[:space:]]*$/, "", v); print v }; exit }' "$1"
}
[ -f "$stacks" ] || { bad "stacks.md does not exist"; exit "$fails"; }
real_home="$HOME"
export MISE_DATA_DIR="${MISE_DATA_DIR:-$real_home/.local/share/mise}" MISE_CONFIG_DIR="${MISE_CONFIG_DIR:-$real_home/.config/mise}" MISE_CACHE_DIR="${MISE_CACHE_DIR:-$real_home/.cache/mise}"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
mkdir -p "$tmp/home"
printf '[user]\n\tname = Test User\n\temail = t@example.com\n[commit]\n\tgpgsign = false\n' >"$tmp/gitconfig"
moments="$(jq -c '.tracker.moments' "$src/kit/templates/project/agent-kit.json")"
for t in go golangci-lint pnpm node curl; do command -v "$t" >/dev/null 2>&1 || { bad "the tool '$t' is not on PATH"; exit "$fails"; }; done

# part_entry ROW: the part_stacks entry built from a stacks.md row
part_entry() {
  local h="$1" gen; gen="$(val "$stacks" "$h" generator)"; gen="${gen//<name>/$PROOF_NAME}"
  jq -n --arg gen "$gen" --arg chk "$(val "$stacks" "$h" check)" --arg tf "$(val "$stacks" "$h" test_file)" --arg pm "$(val "$stacks" "$h" package_manager)" \
    --arg pv "$(val "$stacks" "$h" preview)" --arg ps "$(val "$stacks" "$h" preview_stop)" --arg prof "$(val "$stacks" "$h" profile)" \
    --argjson needs "$(val "$stacks" "$h" needs)" --argjson tp "$(val "$stacks" "$h" test_paths)" --argjson rp "$(val "$stacks" "$h" runtime_paths)" '
    { generator: $gen, profile: $prof, needs: $needs, check: $chk, test_file: $tf, test_paths: $tp, runtime_paths: $rp, package_manager: $pm, preview: $pv, preview_stop: $ps }'
}
t="$tmp/ws/$PROOF_NAME"; mkdir -p "$tmp/ws"
jq -n --arg t "$t" --arg name "$PROOF_NAME" --argjson m "$moments" --argjson s "$(part_entry "$ROW_GO")" --argjson w "$(part_entry "$ROW_VUE")" '
  { name: $name, target: $t, goal: "A small proof that the layers hold.", platform: "web", package_manager: "pnpm",
    parts: ["server", "web"], part_stacks: {server: $s, web: $w},
    tracker: "file", writes: "auto", moments: $m, code_host: "git", account: "me", visibility: "private", design: "no",
    tag_format: "default", tag_format_text: "", mutation: "off", lookups: [] }' >"$tmp/answers.json"
scaf() { (cd "$tmp" && HOME="$tmp/home" GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1 bash "$script" --answers "$tmp/answers.json" "$@" >"$tmp/out.$1.txt" 2>&1); }
scaf --yes --stage generate; rc=$?
[ "$rc" = 0 ] || { bad "the generator call exited $rc: $(tail -n "$TAIL_LINES" "$tmp/out.--yes.txt" | tr '\n' ' ')"; exit "$fails"; }
jq '[.generator_paths | . as $p | range(0; length) | {key: $p[.], value: "Generated line"}] | from_entries' "$t/private/scaffold-state.json" >"$tmp/files.json" 2>/dev/null || echo '{}' >"$tmp/files.json"
(cd "$tmp" && HOME="$tmp/home" GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1 bash "$script" --answers "$tmp/answers.json" --generator-files "$tmp/files.json" --yes >"$tmp/out2.txt" 2>&1); rc=$?
[ "$rc" = 0 ] || { bad "the create call exited $rc: $(tail -n "$TAIL_LINES" "$tmp/out2.txt" | tr '\n' ' ')"; exit "$fails"; }

# run DIR CMD...: a command in a part folder; sets out and rc
run() { local d="$1"; shift; out="$(cd "$d" && HOME="$tmp/home" "$@" 2>&1)"; rc=$?; }
nonzero() { [ "$rc" != 0 ] || bad "$1: exited 0, expected a failure"; }

# --- the Go server ----------------------------------------------------------------------------------------------------------------
s="$t/server"
for f in internal/tasks/domain/task.go internal/tasks/app/service.go internal/tasks/adapters/memory/store.go internal/tasks/tasks.go .golangci.yml; do
  [ -f "$s/$f" ] || bad "server: $f does not exist"
done
for f in domain/task_test.go app/service_test.go; do [ -f "$s/internal/tasks/$f" ] || bad "server: internal/tasks/$f (a test) does not exist"; done
grep -q depguard "$s/.golangci.yml" 2>/dev/null || bad "server: .golangci.yml has no depguard rule"
grep -q '^package tasks' "$s/internal/tasks/tasks.go" 2>/dev/null || bad "server: tasks.go is not package tasks"
run "$s" golangci-lint run ./...; is "server: the unmodified project passes lint: $(tail -n "$TAIL_N" <<<"$out" | tr '\n' ' ')" 0 "$rc"
run "$s" go test ./...; is "server: the unmodified project passes go test: $(tail -n "$TAIL_N" <<<"$out" | tr '\n' ' ')" 0 "$rc"
mod="$(awk '$1 == "module" {print $2; exit}' "$s/go.mod")"
[ -n "$mod" ] || bad "server: no module line in go.mod"
# a domain file that reaches another module
mkdir -p "$s/internal/other"; printf 'package other\n\nconst Name = "other"\n' >"$s/internal/other/other.go"
printf 'package domain\n\nimport _ "%s/internal/other"\n' "$mod" >"$s/internal/tasks/domain/bad.go"
run "$s" golangci-lint run ./...; nonzero "server: domain importing another project package"
grep -qi depguard <<<"$out" || bad "server: domain importing another project package: the output does not name depguard: $(head -c "$PREVIEW_BYTES" <<<"$out")"
rm -f "$s/internal/tasks/domain/bad.go"
# the case of the handoff: domain importing adapters/memory (also an import cycle, so only the failure is asserted)
printf 'package domain\n\nimport _ "%s/internal/tasks/adapters/memory"\n' "$mod" >"$s/internal/tasks/domain/bad.go"
run "$s" golangci-lint run ./...; nonzero "server: domain importing adapters/memory"
rm -f "$s/internal/tasks/domain/bad.go"
# another module reaching into the domain of tasks
printf 'package other\n\nimport _ "%s/internal/tasks/domain"\n' "$mod" >"$s/internal/other/bad.go"
run "$s" golangci-lint run ./...; nonzero "server: another module importing tasks/domain"
grep -qi depguard <<<"$out" || bad "server: another module importing tasks/domain: the output does not name depguard: $(head -c "$PREVIEW_BYTES" <<<"$out")"
rm -f "$s/internal/other/bad.go"
# another module through the entry package passes
printf 'package other\n\nimport _ "%s/internal/tasks"\n' "$mod" >"$s/internal/other/ok.go"
run "$s" golangci-lint run ./...; is "server: another module importing the entry package passes: $(tail -n "$TAIL_N" <<<"$out" | tr '\n' ' ')" 0 "$rc"
rm -f "$s/internal/other/ok.go"
run "$s" golangci-lint run ./...; is "server: lint is clean again after the cases" 0 "$rc"

# --- the Vue web client ---------------------------------------------------------------------------------------------------------------
w="$t/web"
for f in src/modules/tasks/domain/task.ts src/modules/tasks/data/tasks.ts src/modules/tasks/ui/TaskList.vue src/modules/tasks/index.ts .oxlintrc.json; do
  [ -f "$w/$f" ] || bad "web: $f does not exist"
done
for w_ in 'no-restricted-imports' 'src/modules/\*/domain/\*\*' 'src/modules/\*/data/\*\*'; do
  grep -q -- "$w_" "$w/.oxlintrc.json" 2>/dev/null || bad "web: .oxlintrc.json lacks $w_"
done
run "$w" pnpm lint; is "web: the unmodified project passes pnpm lint: $(tail -n "$TAIL_N" <<<"$out" | tr '\n' ' ')" 0 "$rc"
run "$w" pnpm test; is "web: the unmodified project passes pnpm test: $(tail -n "$TAIL_N" <<<"$out" | tr '\n' ' ')" 0 "$rc"
printf "import TaskList from '../ui/TaskList.vue'\n\nexport const bad = TaskList\n" >"$w/src/modules/tasks/domain/bad.ts"
run "$w" pnpm lint; nonzero "web: domain importing ui"
rm -f "$w/src/modules/tasks/domain/bad.ts"
printf "import TaskList from '../ui/TaskList.vue'\n\nexport const bad = TaskList\n" >"$w/src/modules/tasks/data/bad.ts"
run "$w" pnpm lint; nonzero "web: data importing ui"
rm -f "$w/src/modules/tasks/data/bad.ts"
printf "import { tasks } from '../data/tasks'\n\nexport const bad = tasks\n" >"$w/src/modules/tasks/domain/bad.ts"
run "$w" pnpm lint; nonzero "web: domain importing data"
rm -f "$w/src/modules/tasks/domain/bad.ts"
run "$w" pnpm lint; is "web: lint is clean again after the cases" 0 "$rc"
exit "$fails"
