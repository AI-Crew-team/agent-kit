#!/usr/bin/env bash
# Which lines make the call of a code check: the lines of one YAML block scalar are one program, as the lines of a shell file
# are, and a `||` reaches over a line break only when it ends the line.
# reads: kit/project-checks/code
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_DONE=0 EXIT_MISSING=1
readonly CALL='node lint/code-checks.mjs literals .'
readonly CHECK="$src/kit/project-checks/code/code-literals.sh"
readonly WORKFLOW=.github/workflows/ci.yml HOOKS=lefthook.yml PIPELINE=.gitlab-ci.yml TASKS=Taskfile.yml SCRIPT=scripts/check.sh
readonly ADAPTER=agent-kit.json
# a block header that names its indentation
readonly INDENTED_HEADER='run: |2'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "${tmp:?}"' EXIT
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
printf '[init]\n\tdefaultBranch = main\n' >"$tmp/gitconfig"
p="$tmp/p"
put() { local path="$1"; shift; mkdir -p "$(dirname "$p/$path")"; printf '%s\n' "$@" >"$p/$path"; }
# of LABEL WANT FILE LINE...: the code check of a project whose FILE holds the LINEs
of() {
  local label="$1" want="$2" file="$3" rc=0
  shift; shift; shift
  rm -rf "${p:?}"; mkdir -p "$p"; git -C "$p" init -q
  put package.json '{}'; put lint/code-checks.mjs '// the copied runner'; put "$file" "$@"
  git -C "$p" add -A
  bash "$CHECK" "$p" >/dev/null 2>&1 || rc=$?
  check "$label" "$want" "$rc"
}
unwired() { local label="$1"; shift; of "$label" "$EXIT_MISSING" "$@"; }
counted() { local label="$1"; shift; of "$label" "$EXIT_DONE" "$@"; }
# step HEADER LINE...: a workflow whose one step is `- HEADER` with the LINEs as its block
step() {
  local header="$1" line
  shift
  printf '%s\n' 'jobs:' '  lint:' '    steps:' "      - $header"
  for line in "$@"; do printf '%s\n' "${line:+          $line}"; done
}
in_step() { local verdict="$1" label="$2" header="$3"; shift; shift; shift; "$verdict" "$label" "$WORKFLOW" "$(step "$header" "$@")"; }

# --- the lines of a block are one program ------------------------------------------------------------------------------------
for header in 'run: |' 'run: >' 'run: |-' 'run: |+' "$INDENTED_HEADER" 'run: >-'; do
  in_step unwired "an exit on an earlier line, $header" "$header" 'exit 0' "$CALL"
  in_step counted "no exit before it, $header" "$header" 'make build' "$CALL"
done
in_step unwired "an exec on an earlier line" 'run: |' 'exec make check' "$CALL"
in_step unwired "a blank line does not end the block" 'run: |' 'exit 0' '' "$CALL"
in_step counted "an exit inside an if over three lines" 'run: |' 'if [ -z "$CI" ]; then' '  exit 0' 'fi' "$CALL"
# the indentation is taken off: a here document ends where it does in the script
in_step unwired "an exit after an indented here document" 'run: |' 'cat <<EOF' 'text' 'EOF' 'exit 0' "$CALL"
in_step counted "an exit written inside a here document" 'run: |' 'cat <<EOF' 'exit 0' 'EOF' "$CALL"
unwired "a block under a key of its own" "$HOOKS" 'pre-commit:' '  commands:' '    lint:' '      run: |' '        exit 0' "        $CALL"
unwired "a block as a list item" "$PIPELINE" 'lint:' '  script:' '    - |' '      exit 0' "      $CALL"
unwired "a block of a task" "$TASKS" 'tasks:' '  lint:' '    cmds:' '      - |' '        exit 0' "        $CALL"

# --- the block ends, and the next one starts fresh ----------------------------------------------------------------------------
counted "an exit in one step says nothing about the next" "$WORKFLOW" "$(step 'run: |' 'exit 0')" "      - run: $CALL"
counted "an exit in one block and the call in the next block" "$WORKFLOW" "$(step 'run: |' 'exit 0')" '      - run: |' "          $CALL"
counted "an exit in one job says nothing about the next" "$WORKFLOW" "$(step 'run: |' 'exit 0')" '  again:' '    steps:' "      - run: $CALL"
# the key of `- run: |` stands where `run` does, so a line at that column is outside the block
counted "a key beside run ends the block" "$WORKFLOW" "$(step 'run: |' 'exit 0')" '        env:' '          A: b' "      - run: $CALL"
counted "a command of its own after a block" "$HOOKS" 'pre-commit:' '  commands:' '    first:' '      run: |' '        exit 0' \
  '    second:' "      run: $CALL"
counted "separate items of a list stay on their own" "$PIPELINE" 'lint:' '  script:' '    - exit 0' "    - $CALL"

# --- a `||` and the line break -------------------------------------------------------------------------------------------------
readonly FIRST='test -f go.mod || exit 1'
# the script run as a program has nothing before it on its line, which is where the line break was lost
for call in "$CALL" "./${CALL#node }"; do
  counted "a || on the line before, ended there, a script: $call" "$SCRIPT" "$FIRST" "$call"
  in_step counted "a || on the line before, ended there, a block: $call" 'run: |' "$FIRST" "$call"
  counted "a || on the line before, ended there, the adapter's check: $call" "$ADAPTER" "$(jq -n --arg c "$FIRST"$'\n'"$call" '{check: $c}')"
done
unwired "after || on its line: a script" "$SCRIPT" "true || $CALL"
in_step unwired "after || on its line: a block" 'run: |' "true || $CALL"
unwired "after || on its line: the adapter's check" "$ADAPTER" "$(jq -n --arg c "true || $CALL" '{check: $c}')"
unwired "after || at the end of the line before: a script" "$SCRIPT" 'true ||' "  $CALL"
in_step unwired "after || at the end of the line before: a block" 'run: |' 'true ||' "  $CALL"
unwired "after || at the end of the line before: the adapter's check" "$ADAPTER" "$(jq -n --arg c "true ||"$'\n'"$CALL" '{check: $c}')"
[ "$fails" -eq 0 ] || exit 1
