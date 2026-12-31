#!/usr/bin/env bash
# kit/bin/gates/one-way-ask N --base REF --head SHA: may /auto-ship merge this change into the dev branch without a question?
# Exit 0 with one line (`two-way`, or `one-way, effect in production: <what a revert does not restore>`), exit 1 with one line
# `ask: <why>`, exit 2 on a usage error or an unreadable file. The door and its effect come from the item's item.md; the diff is
# read for migrations that remove or rewrite stored data. Fixture repos and adapters are made up; no network.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_ASK=1
readonly EXIT_USAGE=2
readonly ROOT_UID=0
readonly ID=12
readonly ID_OTHER=13
readonly ID_NONE=14
readonly KEY_ID=ABC-7
readonly WHAT="customer emails cannot be unsent"
readonly WHAT_NESTED="sent mail (and SMS) cannot be unsent"
readonly DATE=2027-01-02
readonly DOOR_FAST="Door: one-way ($WHAT) (fast track, $DATE)"
readonly DOOR_PLAYTEST="Door: one-way ($WHAT) (playtest, $DATE)"
readonly DOOR_BARE="Door: one-way (playtest, $DATE)"
readonly NO_REASON_TEXT="names no reason"
readonly DOOR_NESTED="Door: one-way ($WHAT_NESTED) (playtest, $DATE)"
readonly DOOR_GUESS="Door: one-way (guess: it sends mail, $DATE)"
readonly DOOR_GUESS_TWO="Door: two-way (guess: a label change, $DATE)"
readonly DOOR_TWO="Door: two-way (a revert is enough) (fast track, $DATE)"
readonly DOOR_TWO_BARE="Door: two-way (playtest, $DATE)"
readonly EFFECT_PROD="One-way effect: production (nothing is sent until the release deploys it)"
readonly EFFECT_MERGE="One-way effect: merge (the dev deploy sends the digest)"
readonly EFFECT_UNCLEAR="One-way effect: unclear (whether the dev deploy sends it)"
readonly EFFECT_WORD="One-way effect: later (not one of the three words)"
readonly OUT_PROD="one-way, effect in production: $WHAT"
readonly OUT_TWO=two-way
readonly ASK_PREFIX="ask: "
tmp="$(mktemp -d)" || exit 1; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
owa="$src/kit/bin/gates/one-way-ask"
[ -x "$owa" ] || { echo "  kit/bin/gates/one-way-ask is missing or not executable"; fails=$((fails+1)); }

repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
printf 'private/\n' >"$repo/.gitignore"
mkdir -p "$repo/migrations"
printf 'DROP TABLE old_stuff;\n' >"$repo/migrations/0000_old.sql"
git -C "$repo" add -A; git -C "$repo" commit -q -m first
git -C "$repo" checkout -q -b develop

cfg="$tmp/agent-kit.json"
export AGENT_KIT_PROJECT="$cfg"
adapter() { jq -n --argjson env "$1" '{environments: $env, one_way_paths: ["src/mail/**", "db/schema/**", "config/keys/*"]}' >"$cfg"; }
readonly ENV_SPLIT='{"dev":{"branch":"develop"},"prod":{"branch":"main"}}'
adapter "$ENV_SPLIT"

# item ID LINE...: replaces the item's handoff folder with an item.md of those lines
item() {
  local id="$1"; shift
  rm -rf "$repo/private/features/$id"-*
  mkdir -p "$repo/private/features/$id-thing"
  printf '%s\n' 'Title: A thing' "$@" >"$repo/private/features/$id-thing/item.md"
}
# change FILE CONTENT [FILE CONTENT...]: a branch from develop with those files; $head is its commit, develop stays checked out
branches=0
change() {
  branches=$((branches + 1))
  git -C "$repo" checkout -q -b "change-$branches" develop
  while [ $# -gt 1 ]; do
    mkdir -p "$(dirname "$repo/$1")"
    printf '%b\n' "$2" >"$repo/$1"
    shift; shift
  done
  git -C "$repo" add -A; git -C "$repo" commit -q -m "change $branches"
  head="$(git -C "$repo" rev-parse HEAD)"
  git -C "$repo" checkout -q develop
}
run() { out="$( cd "$repo" && "$owa" "$@" 2>"$tmp/err" )"; rc=$?; err="$(cat "$tmp/err")"; }
gate() { run "${1:-$ID}" --base develop --head "$head"; }
merges() {   # merges LABEL WANT-LINE: exit 0 and exactly that line
  check "$1: exit" 0 "$rc"
  [ "$out" = "$2" ] || { echo "  $1: stdout is '$out', want '$2' (stderr: $err)"; fails=$((fails+1)); }
}
asks() {   # asks LABEL: exit 1 and one line `ask: <why>`
  check "$1: exit" "$EXIT_ASK" "$rc"
  case "$out" in
    *$'\n'*) echo "  $1: more than one line: $out"; fails=$((fails+1)) ;;
    "$ASK_PREFIX"?*) ;;
    *) echo "  $1: stdout is not 'ask: <why>': '$out' (stderr: $err)"; fails=$((fails+1)) ;;
  esac
}

# --- the owner's case: customer emails sent only in production merge without a question ---------------------------------------------
change src/mail/digest.js 'export const send = () => mailer.send(digest());'
mail="$head"
item "$ID" "$DOOR_GUESS" "$DOOR_FAST" "$EFFECT_PROD"
gate; merges "emails only in production" "$OUT_PROD"
item "$ID" "$DOOR_PLAYTEST" "$EFFECT_PROD"
gate; merges "a playtest door" "$OUT_PROD"
item "$ID" "$DOOR_NESTED" "$EFFECT_PROD"
gate; merges "brackets inside the reason" "one-way, effect in production: $WHAT_NESTED"
item "$KEY_ID" "$DOOR_FAST" "$EFFECT_PROD"
gate "$KEY_ID"; merges "a tracker key" "$OUT_PROD"
# from a linked worktree, where /auto-ship works: the handoff folder is in the main worktree
git -C "$repo" worktree add -q "$tmp/linked" "change-$branches"
item "$ID" "$DOOR_FAST" "$EFFECT_PROD"
out="$( cd "$tmp/linked" && "$owa" "$ID" --base develop --head "$mail" 2>"$tmp/err" )"; rc=$?; err="$(cat "$tmp/err")"
merges "from a linked worktree" "$OUT_PROD"

# --- two-way ------------------------------------------------------------------------------------------------------------------------
item "$ID" "$DOOR_TWO"; gate; merges "two-way needs no effect line" "$OUT_TWO"
item "$ID" "$DOOR_GUESS" "$DOOR_TWO_BARE"; gate; merges "two-way from playtest, after a one-way guess" "$OUT_TWO"

# --- the effect line ----------------------------------------------------------------------------------------------------------------
head="$mail"
item "$ID" "$DOOR_FAST" "$EFFECT_MERGE"; gate; asks "effect merge"
item "$ID" "$DOOR_FAST" "$EFFECT_UNCLEAR"; gate; asks "effect unclear"
item "$ID" "$DOOR_FAST"; gate; asks "no effect line for a one-way door"
item "$ID" "$DOOR_FAST" "$EFFECT_WORD"; gate; asks "an effect word that is none of the three"
item "$ID" "$DOOR_GUESS" "$EFFECT_PROD" "$DOOR_FAST"; gate; asks "the effect line stands above the final door, not under it"

# --- the door line ------------------------------------------------------------------------------------------------------------------
item "$ID" "$DOOR_GUESS" "$EFFECT_PROD"; gate; asks "a one-way guess is no final door"
item "$ID" "$DOOR_GUESS_TWO"; gate; asks "a two-way guess is no final door"
item "$ID" "$EFFECT_PROD"; gate; asks "no door line at all"
item "$ID" "$DOOR_TWO" "$DOOR_FAST"; gate; asks "a later one-way door counts over an earlier two-way one"
# nobody can weigh an effect that is not written down, so a one-way door with no reason is a question
item "$ID" "$DOOR_BARE" "$EFFECT_PROD"; gate; asks "a one-way door with no reason"
contains "a one-way door with no reason: why" "$NO_REASON_TEXT" "$out"
gate "$ID_NONE"
[ "$rc" -eq "$EXIT_ASK" ] || [ "$rc" -eq "$EXIT_USAGE" ] || { echo "  an item with no folder: exit $rc, must not be a yes to merge"; fails=$((fails+1)); }

# --- a separate dev branch ----------------------------------------------------------------------------------------------------------
item "$ID" "$DOOR_FAST" "$EFFECT_PROD"
adapter '{"prod":{"branch":"main"}}'; gate; asks "no dev branch"
adapter '{"dev":{"branch":"main"},"prod":{"branch":"main"}}'; gate; asks "dev branch equal to the production branch"
adapter '{"dev":{"branch":"main"}}'; gate; asks "dev branch equal to the default production branch"
adapter '{"dev":{"branch":"develop"},"prod":{"branch":"develop"}}'; gate; asks "one branch for both"
adapter '{"dev":{"branch":"develop"}}'; gate; merges "production branch left to the default main" "$OUT_PROD"
rm "$cfg"; gate; asks "no adapter"
# the rule is about one-way changes: a two-way change still merges where there is one branch
adapter '{"dev":{"branch":"main"}}'; item "$ID" "$DOOR_TWO"; gate; merges "two-way with no separate dev branch" "$OUT_TWO"
adapter "$ENV_SPLIT"

# --- a migration that removes or rewrites stored data asks, whatever the line says --------------------------------------------------
item "$ID" "$DOOR_FAST" "$EFFECT_PROD"
destroys() {   # destroys LABEL FILE CONTENT
  change "$2" "$3"; gate; asks "$1"
}
destroys "drop table" migrations/0001.sql 'DROP TABLE sessions;'
destroys "drop column" migrations/0001.sql 'ALTER TABLE users DROP COLUMN nickname;'
destroys "lower case" migrations/0001.sql 'alter table users drop column nickname;'
destroys "truncate" migrations/0001.sql 'TRUNCATE sessions;'
destroys "delete from" migrations/0001.sql "DELETE FROM users WHERE state = 'old';"
destroys "update set" migrations/0001.sql 'UPDATE users SET email = lower(email);'
destroys "update, set on the next line" migrations/0001.sql 'UPDATE users\nSET email = lower(email);'
destroys "alter column type" migrations/0001.sql 'ALTER TABLE users ALTER COLUMN age TYPE text;'
destroys "set data type" migrations/0001.sql 'ALTER TABLE users ALTER COLUMN age SET DATA TYPE text;'
destroys "rename column" migrations/0001.sql 'ALTER TABLE users RENAME COLUMN name TO full_name;'
destroys "rename table" migrations/0001.sql 'RENAME TABLE users TO accounts;'
destroys "alter table rename to" migrations/0001.sql 'ALTER TABLE a RENAME TO b;'
destroys "drop without COLUMN" migrations/0001.sql 'ALTER TABLE a DROP col;'
destroys "drop schema" migrations/0001.sql 'DROP SCHEMA reports;'
destroys "drop database" migrations/0001.sql 'DROP DATABASE reports;'
destroys "lower case over two lines" migrations/0001.sql 'alter table a rename\n  to b;'
destroys "renameTable" migrations/0001.js "exports.up = (db) => db.renameTable('users', 'accounts');"
destroys "rename_table" db/migrate/0001_change.rb "class Change < Migration\n  def up\n    rename_table :users, :accounts\n  end\nend"
# one function serves as both parts
destroys "up and down cannot be told apart" migrations/0001.js "exports.down = exports.up = (db) => db.dropTable('notes');"
for call in dropColumn dropTable renameColumn removeColumn changeColumn; do
  destroys "$call" migrations/0001.js "exports.up = (db) => db.$call('users', 'name');"
done
for call in drop_column drop_table rename_column remove_column alter_column; do
  destroys "$call" db/migrate/0001_change.rb "class Change < Migration\n  def up\n    $call :users, :name\n  end\nend"
done
# where a migration lives
destroys "folder migration" app/migration/0001.sql 'DROP TABLE sessions;'
destroys "folder migrate" db/migrate/0001.sql 'DROP TABLE sessions;'
destroys "folder name in another case" Data/Migrations/0001.cs 'migrationBuilder.DropColumn(name: "nickname", table: "users");'
destroys "a one_way_paths .sql file" db/schema/users.sql 'ALTER TABLE users DROP COLUMN nickname;'
destroys "a space in the file name" "migrations/0001 drop nickname.sql" 'ALTER TABLE users DROP COLUMN nickname;'
destroys "a non-ASCII file name" "migrations/0001_löschen.sql" 'DROP TABLE sessions;'
destroys "a line added to an existing migration" migrations/0000_old.sql 'DROP TABLE old_stuff;\nDROP TABLE sessions;'
# down in a name is not a down migration
destroys "countdown is not a down file" migrations/0001_drop_countdown.sql 'DROP TABLE countdown;'
destroys "an up file" migrations/0001_cleanup.up.sql 'DROP TABLE sessions;'
# a drop outside the down section, in a file that has one
destroys "a drop in the up section" migrations/0001.sql '-- +goose Up\nDROP TABLE sessions;\n-- +goose Down\nCREATE TABLE sessions (id int);'
destroys "the up section after the down section" migrations/0001.sql '-- +goose Down\nCREATE TABLE sessions (id int);\n-- +goose Up\nDROP TABLE sessions;'
change migrations/0001.sql 'DROP TABLE sessions;'; item "$ID" "$DOOR_TWO"; gate; asks "a drop asks though the door says two-way"
item "$ID" "$DOOR_FAST" "$EFFECT_PROD"
# the diff is --head, whatever is checked out; one bad file among harmless ones is enough
change migrations/0001.sql 'CREATE TABLE notes (id int);' migrations/0002.sql 'DROP TABLE sessions;' src/app.js 'export {};'
gate; asks "one destroying migration among harmless files"

# --- neighbouring changes that must not ask -----------------------------------------------------------------------------------------
harmless() {   # harmless LABEL FILE CONTENT
  change "$2" "$3"; gate; merges "$1" "$OUT_PROD"
}
harmless "a new nullable column" migrations/0001.sql 'ALTER TABLE users ADD COLUMN nickname text NULL;'
harmless "a new table with a cascade rule" migrations/0001.sql 'CREATE TABLE notes (id int, user_id int REFERENCES users(id) ON DELETE CASCADE, updated_at timestamp);'
harmless "a column made required" migrations/0001.sql 'ALTER TABLE users ALTER COLUMN age SET NOT NULL;'
harmless "a dropped constraint" migrations/0001.sql 'ALTER TABLE a DROP CONSTRAINT c;'
harmless "a drop only in a goose down section" migrations/0001.sql '-- +goose Up\nALTER TABLE users ADD COLUMN nickname text;\n-- +goose Down\nALTER TABLE users DROP COLUMN nickname;'
harmless "a drop only in a sql-migrate down section" migrations/0001.sql '-- +migrate Up\nCREATE TABLE notes (id int);\n-- +migrate Down\nDROP TABLE notes;'
harmless "a drop only in a dbmate down section" db/migrations/0001.sql '-- migrate:up\nCREATE TABLE notes (id int);\n-- migrate:down\nDROP TABLE notes;'
harmless "a drop only in exports.down" migrations/0001.js "exports.up = (db) => db.createTable('notes');\nexports.down = (db) => db.dropTable('notes');"
harmless "a drop only in an exported down function" migrations/0001.ts "export async function up(db) {\n  await db.schema.createTable('notes');\n}\nexport async function down(db) {\n  await db.schema.dropTable('notes');\n}"
harmless "a drop only in def down" db/migrate/0001_notes.rb 'class Notes < Migration\n  def up\n    create_table :notes\n  end\n  def down\n    drop_table :notes\n  end\nend'
harmless "a .down.sql file" migrations/0001_notes.down.sql 'DROP TABLE notes;'
harmless "a file named down" migrations/0001_notes/down.sql 'DROP TABLE notes;'
harmless "delete from in application code" src/store.js "db.query('DELETE FROM users WHERE id = ?', id);"
harmless "a .sql file that is no migration" reports/cleanup.sql 'DELETE FROM report_cache;'
harmless "a one_way_paths file that is not .sql" config/keys/readme.txt 'Never drop table users by hand.'
harmless "a folder that only starts like migrations" migrations-notes/plan.sql 'DROP TABLE sessions;'
git -C "$repo" checkout -q -b change-removed develop
git -C "$repo" rm -q migrations/0000_old.sql; git -C "$repo" commit -q -m "remove an old migration"
head="$(git -C "$repo" rev-parse HEAD)"; git -C "$repo" checkout -q develop
gate; merges "removed lines do not count" "$OUT_PROD"

# --- usage and unreadable files ------------------------------------------------------------------------------------------------------
head="$mail"
usage() {   # usage LABEL ARG...
  local label="$1"; shift
  run "$@"; check "$label" "$EXIT_USAGE" "$rc"
  [ -z "$out" ] || { echo "  $label: prints on stdout: $out"; fails=$((fails+1)); }
}
usage "no arguments"
usage "no item id" --base develop --head "$head"
usage "no --base" "$ID" --head "$head"
usage "no --head" "$ID" --base develop
usage "--base with no value" "$ID" --head "$head" --base
usage "an unknown option" "$ID" --base develop --head "$head" --bogus
usage "a bad item id" 'a/b' --base develop --head "$head"
usage "--base is no commit" "$ID" --base no-such-ref --head "$head"
usage "--head is no commit" "$ID" --base develop --head no-such-ref
out="$( cd "$tmp" && "$owa" "$ID" --base develop --head "$head" 2>/dev/null )"; rc=$?; check "outside a git worktree" "$EXIT_USAGE" "$rc"
item "$ID_OTHER" "$DOOR_FAST" "$EFFECT_PROD"; mkdir -p "$repo/private/features/$ID_OTHER-twin"
usage "two folders for one id" "$ID_OTHER" --base develop --head "$head"
if [ "$(id -u)" -ne "$ROOT_UID" ]; then
  item "$ID" "$DOOR_FAST" "$EFFECT_PROD"; chmod a-r "$repo/private/features/$ID-thing/item.md"
  usage "an unreadable item.md" "$ID" --base develop --head "$head"
fi
run -h; check "-h: exit" 0 "$rc"; contains "-h: the usage" "one-way-ask" "$out"; contains "-h: the base flag" "--base" "$out"

exit "$fails"
