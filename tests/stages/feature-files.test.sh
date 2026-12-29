#!/usr/bin/env bash
# kit/bin/stages/feature-files: validate, hydrate and cleanup shared feature documents.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_OK=0
readonly EXIT_ERROR=1
readonly EXIT_USAGE=2
readonly SHIFT_LABEL_WANT=2
readonly TOOL_NAME=feature-files NUMERIC_ID=42
ff="$src/kit/bin/stages/feature-files"

[ -x "$ff" ] || { echo "  kit/bin/stages/feature-files is missing or not executable"; exit 1; }

tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
repo="$tmp/repo"
git init -q -b main "$repo"
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=tester GIT_AUTHOR_EMAIL=tester@example.invalid
export GIT_COMMITTER_NAME=tester GIT_COMMITTER_EMAIL=tester@example.invalid

# Helpers
run() {
  local l="$1" want="$2"; shift "$SHIFT_LABEL_WANT"
  out="$(cd "$repo" && python3 "$ff" "$@" 2>"$tmp/err")"; rc=$?; err="$(cat "$tmp/err")"
  check "$l" "$want" "$rc"
}
err_starts() {
  case "$err" in "$TOOL_NAME:"*) ;; *) echo "  $1: stderr must start with '$TOOL_NAME:', got '$err'"; fails=$((fails+1)) ;; esac
}
no_err() { [ -z "$err" ] || { echo "  $1: unexpected stderr: $err"; fails=$((fails+1)); }; }
json_field() { printf '%s' "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); print(d.get('$1',''))" 2>/dev/null; }
json_array() { printf '%s' "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); print(','.join(d.get('$1',[])))" 2>/dev/null; }
json_null() { printf '%s' "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); print(d.get('$1'))" 2>/dev/null; }

make_commit() {
  git -C "$repo" add -A
  git -C "$repo" -c commit.gpgsign=false commit -qm fixture
}
write_valid_spec() {
  cat >"$1" <<'SPEC'
# Login

[Plan](plan.md)

## Goal
Let a user sign in.

## Scope
Session cookie and sign-in form.

## Decisions
Bcrypt for hashing.

## Acceptance criteria
1. Correct credentials set a session cookie.

## Exclusions
Password reset.

## Manual checks
Open /login on mobile.
SPEC
}
write_valid_plan() {
  cat >"$1" <<'PLAN'
Item: LAN-106
Size: M
Parent: none
Integration branch: feat/LAN-106-login
Door: two-way
Mutation: default
After: nothing

## Slices

- LAN-106.1 Login form. After: nothing
  Reuse the shared field.
- LAN-106.2 Session management. After: LAN-106.1 (needs the form)

## Build order

1. LAN-106.1
2. LAN-106.2

## Release exceptions

none

## Proof

1. Correct credentials set a session cookie.
   Proof: test | sign in | a session cookie is set

## Must not break

B1. The home page loads.
   Proof: test | GET / | the page answers 200
PLAN
}

# --- set up a git repo with a valid feature ---
feat_dir="$repo/docs/features/LAN-106-login"
mkdir -p "$feat_dir"
write_valid_spec "$feat_dir/spec.md"
write_valid_plan "$feat_dir/plan.md"
printf '{"private_dir":"private"}\n' >"$repo/agent-kit.json"
printf 'private/\n' >"$repo/.gitignore"
make_commit

# --- validate: valid input ---
run "validate HEAD" "$EXIT_OK" validate LAN-106 HEAD; no_err "validate HEAD"
contains "validate HEAD json dir" "docs/features/LAN-106-login" "$(json_field dir)"
contains "validate HEAD json spec" "spec.md" "$(json_field spec)"
contains "validate HEAD json plan" "plan.md" "$(json_field plan)"
contains "validate HEAD integration" "feat/LAN-106-login" "$(json_field integration)"
contains "validate HEAD slices" "LAN-106.1" "$(json_array slices)"
contains "validate HEAD order" "LAN-106.2" "$(json_array order)"
[ "$(json_null parent)" = "None" ] || { echo "  validate HEAD parent: expected None, got '$(json_null parent)'"; fails=$((fails+1)); }

# --- validate: index ---
run "validate index" "$EXIT_OK" validate LAN-106 :; no_err "validate index"
contains "validate index dir" "LAN-106" "$(json_field dir)"

# --- validate: invalid id chars ---
run "bad id" "$EXIT_ERROR" validate "LAN 106" HEAD; err_starts "bad id"
run "id with slash" "$EXIT_ERROR" validate "LAN/106" HEAD; err_starts "id with slash"
run "id with dot-dot" "$EXIT_ERROR" validate ".." HEAD; err_starts "id with dot-dot"
run "empty id" "$EXIT_ERROR" validate "" HEAD; err_starts "empty id"

# --- validate: not found ---
run "unknown id" "$EXIT_ERROR" validate NOTFOUND HEAD; err_starts "unknown id"

# --- validate: missing spec section ---
cp "$feat_dir/spec.md" "$tmp/spec.bak"
grep -v "## Goal" "$feat_dir/spec.md" >"$tmp/spec.tmp" && mv "$tmp/spec.tmp" "$feat_dir/spec.md"
make_commit
run "missing spec section" "$EXIT_ERROR" validate LAN-106 HEAD; err_starts "missing spec section"
cp "$tmp/spec.bak" "$feat_dir/spec.md"; make_commit

# --- validate: missing plan field ---
cp "$feat_dir/plan.md" "$tmp/plan.bak"
grep -v "^Integration branch:" "$feat_dir/plan.md" >"$tmp/plan.tmp" && mv "$tmp/plan.tmp" "$feat_dir/plan.md"
make_commit
run "missing plan field" "$EXIT_ERROR" validate LAN-106 HEAD; err_starts "missing plan field"
cp "$tmp/plan.bak" "$feat_dir/plan.md"; make_commit

# --- validate: secret in spec ---
cp "$feat_dir/spec.md" "$tmp/spec.bak"
printf '\npassword: hunter2\n' >>"$feat_dir/spec.md"
make_commit
run "secret in spec" "$EXIT_ERROR" validate LAN-106 HEAD; err_starts "secret in spec"
cp "$tmp/spec.bak" "$feat_dir/spec.md"; make_commit

# --- validate: secret in plan ---
cp "$feat_dir/plan.md" "$tmp/plan.bak"
printf '\napi_key: abc123\n' >>"$feat_dir/plan.md"
make_commit
run "secret in plan" "$EXIT_ERROR" validate LAN-106 HEAD; err_starts "secret in plan"
cp "$tmp/plan.bak" "$feat_dir/plan.md"; make_commit

# --- validate: symlink ---
mkdir -p "$repo/docs/features"
ln -s "$feat_dir" "$repo/docs/features/LAN-107-link"
make_commit
run "symlink dir" "$EXIT_ERROR" validate LAN-107 HEAD; err_starts "symlink dir"
rm "$repo/docs/features/LAN-107-link"
make_commit

# --- validate: duplicate directories ---
mkdir -p "$repo/docs/features/LAN-106-duplicate"
write_valid_spec "$repo/docs/features/LAN-106-duplicate/spec.md"
write_valid_plan "$repo/docs/features/LAN-106-duplicate/plan.md"
make_commit
run "duplicate dirs" "$EXIT_ERROR" validate LAN-106 HEAD; err_starts "duplicate dirs"
rm -rf "$repo/docs/features/LAN-106-duplicate"; make_commit

# --- validate: plan item id mismatch ---
cp "$feat_dir/plan.md" "$tmp/plan.bak"
sed 's/^Item: LAN-106/Item: LAN-999/' "$feat_dir/plan.md" >"$tmp/plan.tmp" && mv "$tmp/plan.tmp" "$feat_dir/plan.md"
make_commit
run "plan id mismatch" "$EXIT_ERROR" validate LAN-106 HEAD; err_starts "plan id mismatch"
cp "$tmp/plan.bak" "$feat_dir/plan.md"; make_commit

# --- validate: one edit each to a valid pair, every one refused ---
refuse_edit() {   # refuse_edit LABEL FILE PERL-EDIT
  cp "$feat_dir/$2" "$tmp/edit.bak"
  perl -0pi -e "$3" "$feat_dir/$2"
  ! cmp -s "$feat_dir/$2" "$tmp/edit.bak" || { echo "  $1: the edit changed nothing"; fails=$((fails+1)); }
  git -C "$repo" add -A
  run "$1" "$EXIT_ERROR" validate LAN-106 :; err_starts "$1"
  cp "$tmp/edit.bak" "$feat_dir/$2"; git -C "$repo" add -A
}
refuse_edit "no proof line" plan.md 's/\n   Proof: test \| sign in[^\n]*//'
refuse_edit "empty proof section" plan.md 's/## Proof\n\n.*?\n\n##/## Proof\n\n##/s'
refuse_edit "proof for another criterion" plan.md 's/\n1\. Correct/\n2. Correct/'
refuse_edit "slice without After" plan.md 's/Login form\. After: nothing/Login form./'
refuse_edit "build order against After" plan.md 's/1\. LAN-106\.1\n2\. LAN-106\.2/1. LAN-106.2\n2. LAN-106.1/'
refuse_edit "slice missing from the build order" plan.md 's/2\. LAN-106\.2\n//'
refuse_edit "empty release exceptions" plan.md 's/## Release exceptions\n\nnone/## Release exceptions\n/'
refuse_edit "unknown size" plan.md 's/Size: M/Size: huge/'
refuse_edit "After without a reason" plan.md 's/\nAfter: nothing/\nAfter: LAN-90/'
refuse_edit "branch of another item" plan.md 's/feat\/LAN-106-login/feat\/LAN-107-login/'
refuse_edit "two Size lines" plan.md 's/Size: M/Size: M\nSize: S/'
refuse_edit "no link to the plan" spec.md 's/\[Plan\]\(plan\.md\)//'
refuse_edit "broken link" spec.md 's/Bcrypt/[ADR](..\/..\/adr\/9.md) Bcrypt/'
refuse_edit "path on a machine" spec.md 's/Bcrypt/See private\/features\/x. Bcrypt/'
echo note >"$feat_dir/notes.md"; git -C "$repo" add -A
run "extra file" "$EXIT_ERROR" validate LAN-106 :; err_starts "extra file"
git -C "$repo" rm -qf docs/features/LAN-106-login/notes.md

# --- validate: numeric IDs, and an ID that starts another ---
for id in "$NUMERIC_ID" LAN; do
  mkdir -p "$repo/docs/features/$id-login"
  write_valid_spec "$repo/docs/features/$id-login/spec.md"
  write_valid_plan "$repo/docs/features/$id-login/plan.md"
  perl -pi -e "s/^Item: .*/Item: $id/; s/LAN-106-login/$id-login/" "$repo/docs/features/$id-login/plan.md"
  git -C "$repo" add -A
  run "ID $id" "$EXIT_OK" validate "$id" :; contains "ID $id" "docs/features/$id-login" "$(json_field dir)"
  git -C "$repo" rm -rqf "docs/features/$id-login"
done
run "LAN alone is not LAN-106" "$EXIT_ERROR" validate LAN :

# --- hydrate: writes stage files ---
run "hydrate" "$EXIT_OK" hydrate LAN-106 HEAD; no_err "hydrate"
handoff="$repo/private/features/LAN-106-login/planning-handoff.md"
item_file="$repo/private/features/LAN-106-login/item.md"
[ -f "$handoff" ] || { echo "  hydrate: planning-handoff.md not written"; fails=$((fails+1)); }
[ -f "$item_file" ] || { echo "  hydrate: item.md not written"; fails=$((fails+1)); }
grep -q "^Spec: approved" "$handoff" 2>/dev/null || { echo "  hydrate: planning-handoff.md missing 'Spec: approved'"; fails=$((fails+1)); }
grep -q "^feat/LAN-106-login" "$handoff" 2>/dev/null || grep -q "feat/LAN-106-login" "$handoff" 2>/dev/null || { echo "  hydrate: integration branch not in handoff"; fails=$((fails+1)); }
grep -q "LAN-106.1" "$handoff" 2>/dev/null || { echo "  hydrate: slice not in build order"; fails=$((fails+1)); }
grep -q "^Size: M" "$item_file" 2>/dev/null || { echo "  hydrate: size not in item.md"; fails=$((fails+1)); }
grep -q "^Door: two-way" "$item_file" 2>/dev/null || { echo "  hydrate: door not in item.md"; fails=$((fails+1)); }

# --- check-local: the final door is the stage's to write, the scope is not ---
perl -pi -e 's/^Door: .*/Door: one-way (playtest, 2027-01-02)/' "$item_file"
run "check-local after playtest" "$EXIT_OK" check-local LAN-106 HEAD
run "hydrate keeps a valid local file" "$EXIT_OK" hydrate LAN-106 HEAD
grep -q '^Door: one-way (playtest' "$item_file" || { echo "  hydrate dropped the final door"; fails=$((fails+1)); }
perl -pi -e 's/a session cookie is set/anything happens/' "$item_file"
run "check-local with other proof" "$EXIT_ERROR" check-local LAN-106 HEAD; err_starts "check-local with other proof"
run "hydrate restores the scope" "$EXIT_OK" hydrate LAN-106 HEAD
run "check-local after hydrate" "$EXIT_OK" check-local LAN-106 HEAD
[ -f "$item_file.before-rebuild" ] || { echo "  hydrate kept no copy of the changed file"; fails=$((fails+1)); }

# --- a corrected brief, manual check or release exception reaches the local handoff; a stage's own lines stay ---
local_plan="$repo/docs/features/LAN-106-login/plan.md" local_spec="$repo/docs/features/LAN-106-login/spec.md"
before="$(git -C "$repo" rev-parse HEAD)"
printf '\n## Notes of the build\n\nWorktree: x\n' >>"$handoff"
perl -0pi -e 's/(\n## Build order)/\nPrototype: none$1/' "$handoff"
run "check-local with a stage's lines" "$EXIT_OK" check-local LAN-106 HEAD
correct() {   # correct LABEL FILE FROM TO WANT: publish the change; the old handoff is refused, then rebuilt with a copy kept
  FROM="$3" TO="$4" perl -0pi -e 's/\Q$ENV{FROM}\E/$ENV{TO}/ or die "no text to correct\n"' "$2" || fails=$((fails+1))
  make_commit
  run "$1: the old handoff" "$EXIT_ERROR" check-local LAN-106 HEAD
  rm -f "$handoff.before-rebuild"
  run "$1: hydrate" "$EXIT_OK" hydrate LAN-106 HEAD
  grep -qxF "$5" "$handoff" || { echo "  $1: the handoff keeps the old text"; fails=$((fails+1)); }
  [ -f "$handoff.before-rebuild" ] || { echo "  $1: no copy of the old handoff"; fails=$((fails+1)); }
}
correct "a slice brief" "$local_plan" "Reuse the shared field." "Reuse the wide field." "  Reuse the wide field."
correct "a release exception" "$local_plan" $'exceptions\n\nnone' $'exceptions\n\nShip on Monday.' "Ship on Monday."
correct "a manual check" "$local_spec" "Open /login on mobile." "Open /login on a tablet." "Open /login on a tablet."
git -C "$repo" reset -q --hard "$before"
run "hydrate the first revision again" "$EXIT_OK" hydrate LAN-106 HEAD
perl -pi -e 's/^Published plan: .*\n//' "$handoff"
run "a handoff without its revision" "$EXIT_ERROR" check-local LAN-106 HEAD
run "hydrate restores the revision" "$EXIT_OK" hydrate LAN-106 HEAD

# --- cleanup: stages removal when files match ---
make_commit
rev_before="$(git -C "$repo" rev-parse HEAD)"
run "cleanup" "$EXIT_OK" cleanup LAN-106 "$rev_before"; no_err "cleanup"
# files should now be staged for removal
staged="$(git -C "$repo" diff --cached --name-only)"
contains "cleanup staged spec" "spec.md" "$staged"
contains "cleanup staged plan" "plan.md" "$staged"
# restore for further tests
git -C "$repo" reset HEAD -- docs/features/LAN-106-login/ 2>/dev/null

# --- cleanup: repeat is a no-op ---
# stage and then reset to simulate already-removed
git -C "$repo" rm -qf "$feat_dir/spec.md" "$feat_dir/plan.md"
run "cleanup noop" "$EXIT_OK" cleanup LAN-106 "$rev_before"; no_err "cleanup noop"
# restore
git -C "$repo" reset HEAD -- docs/features/LAN-106-login/ 2>/dev/null
git -C "$repo" checkout -- docs/features/LAN-106-login/ 2>/dev/null

# --- cleanup: modified file is refused ---
printf '\nextra line\n' >>"$feat_dir/spec.md"
git -C "$repo" add "$feat_dir/spec.md"
run "cleanup modified" "$EXIT_ERROR" cleanup LAN-106 "$rev_before"; err_starts "cleanup modified"
git -C "$repo" reset HEAD -- docs/features/LAN-106-login/ 2>/dev/null
git -C "$repo" checkout -- docs/features/LAN-106-login/ 2>/dev/null

# --- usage ---
out2="$(cd "$repo" && python3 "$ff" 2>"$tmp/err2")"; rc2=$?
[ "$rc2" = "$EXIT_USAGE" ] || { echo "  no args: expected exit $EXIT_USAGE, got $rc2"; fails=$((fails+1)); }

out2="$(cd "$repo" && python3 "$ff" unknown LAN-106 HEAD 2>"$tmp/err2")"; rc2=$?
[ "$rc2" = "$EXIT_USAGE" ] || { echo "  unknown cmd: expected exit $EXIT_USAGE, got $rc2"; fails=$((fails+1)); }

out2="$(cd "$repo" && python3 "$ff" validate LAN-106 2>"$tmp/err2")"; rc2=$?
[ "$rc2" = "$EXIT_USAGE" ] || { echo "  too few args: expected exit $EXIT_USAGE, got $rc2"; fails=$((fails+1)); }

out2="$(cd "$repo" && python3 "$ff" -h 2>/dev/null)"; rc2=$?
[ "$rc2" = "$EXIT_OK" ] || { echo "  -h: expected exit $EXIT_OK, got $rc2"; fails=$((fails+1)); }
case "$out2" in *"$TOOL_NAME"*) ;; *) echo "  -h: output must name $TOOL_NAME"; fails=$((fails+1)) ;; esac

out2="$(cd "$repo" && python3 "$ff" --help 2>/dev/null)"; rc2=$?
[ "$rc2" = "$EXIT_OK" ] || { echo "  --help: expected exit $EXIT_OK, got $rc2"; fails=$((fails+1)); }

[ "$fails" = 0 ] && echo "feature-files: all tests pass"
[ "$fails" -eq 0 ] || exit 1
exit 0
