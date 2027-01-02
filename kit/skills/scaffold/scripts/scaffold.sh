#!/usr/bin/env bash
# scaffold.sh: makes a new project, or adapts an existing one, from an answers file. It does every file and git step of
# /scaffold, so a run repeats and can be tested without a model. `scaffold.sh --help` lists the flags, the steps and the answers fields.
#
# It knows no stack: the generator, the check and the preview commands come from the answers file. It reads the kit
# (templates and bin, found from its own physical path), the target folder and the files passed to it. In the parent of the
# target it touches only its own progress file. Arguments never go into a shell string, except the stack commands the
# answers file supplies, which run as given in the project folder. Adapt mode works inside the existing repository and
# touches nothing in its parent.
# shellcheck disable=SC2154  # the A_<field> variables come from one eval of the answers file
set -eEu
unset CDPATH   # a set CDPATH makes `cd` print the folder

STEPS="target generator answers kit-files install mutation-tool stack-check commit dev-branch check-commit remote-created pushed protected tracker-setup"
STR_FIELDS="name target goal platform package_manager generator check test_file preview preview_stop tracker writes code_host account visibility design tag_format tag_format_text mutation"
ARR_FIELDS="needs test_paths runtime_paths lookups"
# With `parts` the stack fields come from part_stacks, so the top-level ones are not asked for.
STR_FIELDS_PARTS="name target goal platform package_manager tracker writes code_host account visibility design tag_format tag_format_text mutation"
ARR_FIELDS_PARTS="lookups"
CLIENT_PARTS="macos iphone ipad android windows linux"
PARTS_ALLOWED="server web site $CLIENT_PARTS"
OLD_PART="apple"   # an older answers file may still hold it; the refusal names the parts that replace it
PART_STR_REQUIRED="generator check test_file"
PART_STR_OPTIONAL="package_manager preview preview_stop lint format up test profile"
PART_ARR_REQUIRED="needs test_paths runtime_paths"
# Adapt mode: its own required fields, and the new-mode fields it refuses.
ADAPT_STR_FIELDS="name target layout code_host dev_branch prod_branch dev_deploy prod_deploy check preview preview_stop smoke smoke_prod e2e tracker writes mutation"
ADAPT_ARR_FIELDS="test_paths runtime_paths lookups"
ADAPT_FORBIDDEN="generator platform package_manager test_file database database_reason api_style api_reason signin google_client analytics posthog_key parts part_stacks repo_layout"
MOMENT_KEYS="planning-started spec-approved build-started build-finished landed release-checked released sent-back"
START_MARK="<!-- agent-kit:task-tracking:start -->"
END_MARK="<!-- agent-kit:task-tracking:end -->"
# The optional auto_merge answer. unset: the file's key stays as it is.
readonly AUTO_MERGE_ON="on" AUTO_MERGE_OFF="off" AUTO_MERGE_UNSET="unset"
readonly AUTO_MERGE_JSON='{"after_minutes": 60}'   # what "on" writes
# Needed only when `mutation` is on or ready.
MUTATION_FIELDS="mutation_tool mutation_reader mutation_test mutation_install mutation_install_ok"
EXIT_HOOK=3
readonly EXIT_FAILED=1
readonly EXIT_REFUSAL=2
readonly FLAG_AND_VALUE=2
readonly MODE_NEW="new"
readonly MODE_ADAPT="adapt"
readonly STAGE_GENERATE="generate"
readonly PLATFORM_WEB="web"
readonly FORMATTER_OXFMT="oxfmt" FORMATTER_PRETTIER="prettier"
readonly DB_VALUES="postgres mongodb both" API_VALUES="rest graphql"
readonly SIGNIN_METHODS="email passkey google" SIGNIN_NONE="none" SIGNIN_GOOGLE="google"
readonly GOOGLE_SET="set" GOOGLE_MISSING="missing"
readonly GOOGLE_OFF_LINE="google sign-in is off: no client id"
readonly ANALYTICS_ON="on" ANALYTICS_OFF="off"
readonly ANALYTICS_TEMPLATE_DIR="analytics/web"
readonly ANALYTICS_NO_KEY_LINE="analytics is off: no PostHog key. File an item to add the PostHog key to .env (VITE_POSTHOG_KEY); until then the banner shows and nothing is sent."
readonly ANALYTICS_FEATURES="replay flags surveys experiments" POSTHOG_TS="src/analytics/posthog.ts"
readonly FEATURE_REPLAY="replay" FEATURE_FLAGS="flags" FEATURE_SURVEYS="surveys" FEATURE_EXPERIMENTS="experiments"
readonly OPT_DISABLE_REPLAY="disable_session_recording: true" OPT_DISABLE_SURVEYS="disable_surveys: true" OPT_DISABLE_FLAGS="advanced_disable_feature_flags: true"
readonly ENV_FILE=".env" ENV_KEY_NAME="VITE_POSTHOG_KEY" ENV_CLIENT_NAME="VITE_CLIENT_NAME" ENV_CLIENT_VALUE="web"
readonly POSTHOG_PACKAGE="posthog-js" POSTHOG_RANGE="^1.467.2"
readonly PNPM_LENIENT_BUILDS="--config.strictDepBuilds=false"
readonly PNPM_SETTINGS=pnpm-workspace.yaml PNPM_BUILDS_KEY=allowBuilds: PNPM_NO_CORE_JS="  core-js: false"
readonly SRC_APP_VUE="src/App.vue" SRC_MAIN_TS="src/main.ts"
readonly HOST_GIT="git"
readonly HOST_GITHUB="github"
readonly HOST_GITLAB="gitlab"
readonly PROTECTED_BRANCHES="main develop"
readonly GITLAB_GROUP_PATTERN='^[A-Za-z0-9][A-Za-z0-9._-]*(/[A-Za-z0-9][A-Za-z0-9._-]*)*$'
readonly TRACKER_GITHUB="github"
readonly TRACKER_LANIFY="lanify"
readonly LANIFY_LAUNCHER="lanify-tracker.sh"
# The Lanify adapter refuses a write unless its command sets this. Each writing command the scaffold generates starts with it.
readonly LANIFY_WRITE_SWITCH="AGENT_KIT_LANIFY_WRITE=1"
# What may stand in front of `scripts/` in a command: environment assignments, then an interpreter word.
readonly SCRIPT_LEAD_RE='([A-Za-z_][A-Za-z0-9_]*=[^ ]* +)*([A-Za-z0-9_-]+ +)?'
# write_switch($sw): a command that calls a writing command of scripts/tracker.sh starts with $sw, so that it reaches the
# script through an interpreter or a wrapper. A compound command (a list, a pipe, a group, a keyword) exports it, as a
# leading assignment would reach its first part only. A command that has it, a reading command, an agent: or owner: line
# and null stay. With an empty $sw (another tracker) nothing changes.
readonly WRITE_SWITCH_JQ='def write_switch($sw):
  if $sw == "" or type != "string" or test("^(agent|owner):") or contains($sw)
    or (test("(^|[\\s;&|(\"=/\u0027])scripts/tracker[.]sh[\"\u0027]?\\s+(new|create-slice|file-bug|move)($|[\\s;&|)\"\u0027])") | not) then .
  elif test("[;|\n]|&&|(^|[^<>])&($|[^>])|^\\s*([({!]|(if|for|while|until|case)\\s)") then "export " + $sw + "; " + .
  else $sw + " " + . end;
def switched($sw):
  .tracker |= (reduce ("new", "create_slice", "file_bug") as $k (.; if has($k) then .[$k] |= write_switch($sw) else . end)
    | if has("moments") then .moments |= map_values(write_switch($sw)) else . end);
'
readonly PROJECT_KEY_PATTERN='^[A-Za-z0-9][A-Za-z0-9_-]*$'
readonly MCP_NAME_PATTERN='^[A-Za-z0-9][A-Za-z0-9_.-]*$'
readonly HOSTING_OWN="own-machine" HOSTING_MANAGED="managed" HOSTING_LATER="later"
readonly ADDRESS_PATTERN='^https?://[^[:space:]]+$'
readonly ENV_DEV="dev" ENV_PROD="prod"
readonly TAG_FORMAT_OWN="own" TAG_FORMAT_SEMVER="semver"
readonly PIPELINE_FILE_GITLAB=".gitlab-ci.yml"
readonly PIPELINE_FILE_GITHUB=".github/workflows/pipeline.yml"
readonly PIPELINE_TEMPLATE_GITLAB="pipelines/gitlab-ci.yml"
readonly PIPELINE_TEMPLATE_GITHUB="pipelines/github-actions.yml"
readonly PIPELINE_SCRIPTS="pipeline.sh deploy.sh smoke.sh"
readonly PIPE_DQ='"' PIPE_DEV_WORD="develop" PIPE_PROD_WORD="main" PIPE_CHECK_TAIL="bash scripts/pipeline.sh check" PIPE_MAIN_TAIL="bash scripts/pipeline.sh main-checks"
readonly PIPE_INSTALL_PNPM="pnpm install --frozen-lockfile" PIPE_INSTALL_NPM="npm ci" PIPE_INSTALL_GO="go mod download" NEEDS_GO="go"
readonly LOCK_PNPM="pnpm-lock.yaml" LOCK_NPM="package-lock.json" LOCK_GO="go.mod" PM_PNPM="pnpm" PIPE_CD_FORMAT="(cd %s && %s)"
readonly PIPE_TAG_COMMENT_SEMVER="a tag v<digits>.<digits>.<digits>" PIPE_TAG_COMMENT_DEFAULT="a tag release-YYYY-MM-DD.N"
readonly PIPE_TAG_GITHUB_SEMVER="'v[0-9]+.[0-9]+.[0-9]+'" PIPE_TAG_GITHUB_DEFAULT="'release-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].[0-9]*'"
readonly PIPE_TAG_GITLAB_SEMVER='/^v\d+\.\d+\.\d+$/' PIPE_TAG_GITLAB_DEFAULT='/^release-\d{4}-\d{2}-\d{2}\.\d+$/'
readonly PIPE_PROD_GITHUB_REF="refs/heads/main'" PIPE_PROD_QUOTED='"main"' PIPE_PROD_LIST=", main]"
readonly PIPE_DEV_GITHUB_REF="refs/heads/develop'" PIPE_DEV_QUOTED='"develop"' PIPE_DEV_LIST="[develop,"
readonly PM_NONE="none"
readonly LAYOUT_ONE_REPO="one-repo" LAYOUT_PER_PART="per-part"
readonly CLIENTS_DIR="clients" CONTRACTS_DIR="contracts" ADR_FILE="docs/adr/0001-project-shape.md" TASKFILE="Taskfile.yml"
readonly ADR_DB_FILE="docs/adr/0002-database.md" ADR_API_FILE="docs/adr/0003-api-style.md"
readonly ADR_DB_NUMBER=2 ADR_API_NUMBER=3
readonly TASKFILE_VERSION="3"
readonly PART_SCRIPTS="check-parts.sh check-layout.sh"
# the folder structure check a project carries: its folder below the scripts folder, its call and its baseline
readonly STRUCTURE_DIR="structure"
readonly STRUCTURE_SCRIPT="check-structure.sh"
readonly STRUCTURE_BASELINE="structure-baseline.json"
readonly LAYOUT_CHECK_CMD="bash scripts/check-layout.sh"
readonly PARTS_CHECK_CMD="bash scripts/check-parts.sh && bash scripts/check-tests.sh"
# joins the commands of a check, one per line, so that the kit's project checks read each call by itself
readonly AND_LINE=$' &&\n'
readonly UPDATE_BASELINE="--update-baseline"
# the code checks a project carries where they apply: the folder, the runner, its check names and their baselines
readonly LINT_DIR="lint"
readonly LINT_SCRIPT="code-checks.mjs"
readonly WIRED_LIB="lib/wired.sh"
# how a code check that cannot run starts the line that names what to install
readonly NEEDS_LINE="code-checks needs: "
# a check's exit codes, how a line of a finding starts, and what check_run makes of them
readonly CHECK_FOUND=1 CHECK_CANNOT=2
readonly FINDING_LINE='^(check-structure|code-checks): '
readonly CHECK_RAN=0 CHECK_LACKS=1 CHECK_BROKE=2
# the structure check's name in a message
readonly STRUCTURE_NAME="folder structure"
# record_cases: the arguments before the command
readonly ARGS_BEFORE_COMMAND=2
# comm: leave out the lines that are in both files
readonly COMM_NOT_IN_BOTH=-3
# what a later run has to know of the code checks
readonly CHECK_STATE="lint_literals lint_vue literals_runs vue_runs literals_reason literals_need vue_reason vue_need"
# what wired.sh calls the folder structure check
readonly STRUCTURE_KIND="structure"
readonly LITERALS_CHECK="literals" VUE_CHECK="vue-template"
readonly LITERALS_BASELINE="literals-baseline.json" VUE_BASELINE="vue-template-baseline.json"
# the kit's own project checks that say whether a code check applies, below kit/bin
readonly CODE_PROJECT_CHECKS="../project-checks/code"
readonly LITERALS_PROJECT_CHECK="code-literals.sh" VUE_PROJECT_CHECK="vue-template.sh"
readonly CHECK_NOT_APPLICABLE=2
readonly ADAPTER_FILE="agent-kit.json"
# A project's own tracker script has `children`: a case arm for it (as written out, or as the kit's adapters name it),
# or it is the Lanify launcher, which hands every command to the kit's adapter. Comments do not count.
readonly CHILDREN_ARM_RE='^[^#]*(\$\{?CMD_CHILDREN\}?"|(^[[:space:]]*|\||;;|[[:space:]]in[[:space:]]+)\(?["'\'']?children["'\'']?)[[:space:]]*[)|]'
readonly LANIFY_LAUNCHER_MARK="kit-bin/host/lanify"
# the state file is written beside itself first and then moved into place
readonly STATE_TMP_SUFFIX=.tmp
# read by the candidates, never written by the kit-files step
readonly PACKAGE_FILE="package.json"
# the line that keeps the script's own files out of git on every branch
readonly PRIVATE_IGNORE_LINE="private/"
# what bin/checks/commit-hooks writes into the hooks folder
readonly HOOK_FILES="commit-msg pre-push hook-scope.sh check-commits.sh check-branch.sh"
readonly EXCLUDE_VENDORED="vendored"
readonly COPIES_EXCLUDE_REASON="copied from agent-kit"
# the formatters that read .prettierignore, and that file
readonly FORMATTERS="oxfmt prettier" FORMAT_IGNORE=".prettierignore"
# set where the files to judge are known
lint_literals=0 lint_vue=0 literals_runs=1 vue_runs=1
readonly FOLDER_SIZE_FINDING='^check-structure: folder-size[a-z-]* '
# how a check command of the private layout names the main worktree from any linked one; wired.sh reads the same words
readonly MAIN_WORKTREE='$(git rev-parse --path-format=absolute --git-common-dir)/..'
readonly MONO_MIN_PARTS=2
readonly TASK_NAMES="check test lint format up"
readonly PM_NPM="npm"
readonly MUTATION_OFF="off"
readonly MUTATION_READY="ready"
readonly FEATURE_DOCS_PRIVATE="private" FEATURE_DOCS_SHARED="shared"
readonly APPROVERS_PATTERN='^[1-9][0-9]*(,[1-9][0-9]*)*$'
readonly APPROVER_ID_PATTERN='^[1-9][0-9]*$'
readonly FEATURE_DOCS_NEEDS_COMMITTED="feature_docs shared needs the committed layout: a private layout promises no tracked changes, and shared docs are committed under docs/features/. Set up the committed layout first (/scaffold, adapt, layout committed), or keep feature_docs private."
readonly FEATURE_DOCS_NO_APPROVERS="Warning: feature_docs is shared and feature_docs_approvers is not set, so publication cannot be verified on another machine until it is set."
readonly FEATURE_DOCS_REMOVED="feature_docs_approvers is removed: it applies to shared feature docs only."
readonly FEATURE_DOCS_SWITCH_NOTE="Open items finish in the mode they started in. Switching neither publishes nor deletes any file."
readonly LAYOUT_PRIVATE="private"
readonly LAYOUT_COMMITTED="committed"
readonly ANSWER_YES="yes"
readonly UTC_STAMP=+%Y-%m-%dT%H:%M:%SZ
readonly FIELD_MUTATION_INSTALL_OK="mutation_install_ok"
# a mktemp pattern under private/: the kit branch's files, while a rerun reads them
readonly BRANCH_COPY_NAME="branch.XXXXXX"
# adapt_unsolved: the arguments before the names of the code checks
readonly ARGS_BEFORE_NAMES=2
readonly ROOT_DIR="/"
readonly CLAUDE_MD="CLAUDE.md"
readonly AGENTS_MD="AGENTS.md"
readonly MODE_EXECUTABLE=755
readonly VIEWPORT_WIDTH=1280
readonly VIEWPORT_PLACEHOLDER='`<1280 | 390>`'
readonly DIFF_BODY_START=3
readonly DIFF_SHOW_MAX_LINES=12
readonly REMOVED_LINES_SHOWN=3
readonly PORCELAIN_STATUS_LEN=2
readonly PORCELAIN_PATH_START=3
readonly DIRTY_PATHS_SHOWN=20

say() { printf '%s\n' "$*"; }
die() { printf 'scaffold: %s\n' "$1" >&2; exit "${2:-$EXIT_REFUSAL}"; }   # die MESSAGE [CODE]: code 2 is a refusal, 1 a failed step

# The kit, from this script's own physical path (a profile links the skill folder, so $0 can be a symlink path).
self="${BASH_SOURCE[0]}"
while [ -L "$self" ]; do
  d="$(cd -P "$(dirname "$self")" && pwd)"; self="$(readlink "$self")"
  case "$self" in /*) ;; *) self="$d/$self" ;; esac
done
here="$(cd -P "$(dirname "$self")" && pwd)"
tpl="$(cd -P "$here/../../../templates/project" 2>/dev/null && pwd)" || die "I cannot find the kit's templates next to this script ($here)" "$EXIT_FAILED"
kit_bin="$(cd -P "$here/../../../bin" 2>/dev/null && pwd)" || die "I cannot find the kit's bin folder next to this script ($here)" "$EXIT_FAILED"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

help_text() {
  cat <<'HELP'
scaffold.sh: make a new project, or adapt an existing one, from an answers file.

Usage
  scaffold.sh --answers FILE [--generator-files FILE] [--stage generate] [--yes] [--create-remote] [--tracker-setup]
  scaffold.sh --feature-docs private|shared [--approvers ID,ID] [--yes]
  scaffold.sh --help

With no action flag it prints its plan and changes nothing.

Flags
  --answers FILE          the answers file (JSON, fields below). Required.
  --yes                   do the local steps: folder, app, kit files, first commit, branches. Nothing leaves this machine.
                          In adapt mode this is the only action flag: the kit files, and in the committed layout one commit on kit-setup.
  --stage generate        with --yes: stop after the generator and print the top-level paths it wrote.
  --generator-files FILE  JSON map from each path the generator wrote to one plain line about it. Needed by the call that
                          follows --stage generate, which exits 2 naming a path with no line.
  --create-remote         create the remote repository (scripts/code-host.sh create NAME ACCOUNT VISIBILITY), push main
                          and develop, then protect both (scripts/code-host.sh protect main develop: no force push, no
                          deletion). Plain git protects nothing. A failed protect exits 1 and the repository stays; a rerun
                          only protects. Works without --yes, after the local steps are finished.
  --tracker-setup         run the tracker's one-time setup (scripts/tracker.sh setup-labels). Same rules as --create-remote.
  --feature-docs VALUE    change where an existing project keeps feature specs and plans: private or shared. It needs no
                          answers file, runs inside the project and takes only --approvers and --yes. See "Switching feature docs".
  --approvers ID,ID       with --feature-docs shared: the numeric code-host user IDs whose approval of a docs request counts.
  --help                  this text.

Switching feature docs (--feature-docs)
  It finds the adapter as the kit does: AGENT_KIT_PROJECT, else agent-kit.json at the repository's top folder, else
  private/agent-kit.json of the main checkout. It changes only feature_docs and feature_docs_approvers, keeps the key order and
  writes what jq writes. Without --yes it prints what would change and writes nothing. With --yes it writes and commits nothing.
  shared without --approvers keeps the approvers the adapter has. A switch from shared to private removes them.
  It refuses (exit 2) shared for a private adapter, a symlinked adapter, a file that is not one JSON object, and an unknown
  feature_docs value or approver list. Open items finish in the mode they started in. Switching publishes and deletes nothing.

The two calls (new mode)
  1. scaffold.sh --answers FILE --yes --stage generate        steps target, generator, answers; prints the stored paths.
  2. scaffold.sh --answers FILE --generator-files FILE2 --yes the rest of the local steps.
  Then, after the person's yes for each: --create-remote and --tracker-setup.

Adapt mode ("mode": "adapt") is one call: scaffold.sh --answers FILE --yes. It takes none of --stage, --generator-files,
--create-remote and --tracker-setup.

Steps of new mode, in order. Each finished step is recorded in the state file, and a rerun skips it.
  target          the folder must be missing or empty and lie outside any git worktree; the script creates it. A path with a
                  . or .. part, or a link to nothing, is refused.
  generator       the generator command runs in the folder; a .git folder it made is removed. A failed generator removes
                  the folder (or empties one that was empty), deletes the state file and exits 1.
  answers         the answers are copied to private/scaffold-answers.json and the state file moves to private/.
  kit-files       git init, .gitignore, scripts, agent-kit.json, AGENTS.md, CLAUDE.md, the browser entry, README.md.
  install         web platform with a package manager only: add @playwright/mcp (exact, dev dependency, latest tag) and
                  download the browser.
  mutation-tool   mutation on or ready only: run mutation_install in the project folder.
  stack-check     the stack's own check command.
  commit          the first commit on main.
  dev-branch      create develop and leave the folder on it.
  check-commit    kit-bin check-commit on that commit; the failure goes into the state file.
  remote-created  --create-remote: the repository exists; its link is stored.
  pushed          --create-remote: main and develop are on the remote.
  protected       --create-remote: main and develop are protected on the code host (github and gitlab only).
  tracker-setup   --tracker-setup: the tracker's one-time setup ran.

Steps of adapt mode, in order, recorded the same way in <target>/private/scaffold-state.json.
  answers         the answers are copied to private/scaffold-answers.json and the state file is made there.
  kit-files       the files below. On a rerun that finds nothing to change, nothing is written.
  mutation-tool   mutation on or ready only: run mutation_install in the project folder.
  commit          committed layout: one commit on the new branch kit-setup. Then the checked out branch comes back.
                  private layout: no commit. Both end with `doctor --project TARGET`, and show each line of it that is not ok.

The folder structure check, both modes: scripts/structure/ (private/scripts/structure/ in the private layout) is copied
whole and `check` calls it first. After the dependencies are installed, the cases it finds that day are written down and
pass from then on: the file is committed, or stays in private/ in the private layout. One that exists already stays.

Adapt mode never runs a generator or git init, and never deletes or empties anything. It refuses, exit 2, a target that is not a
git repository (naming the repositories one level down), a committed layout on a repository with no commit ("make a first
commit") and a committed layout on a working tree with uncommitted changes (naming the files).
  committed layout  agent-kit.json at the root, scripts under scripts/, the Task tracking section in AGENTS.md (CLAUDE.md when
                    there is no AGENTS.md), the ignore lines in .gitignore. One commit on kit-setup, cut from the current head.
                    The hand-over says to merge kit-setup.
  private layout    private/agent-kit.json, private/scripts/, the Task tracking section in CLAUDE.local.md, the ignore lines
                    (private/, .worktrees/, CLAUDE.local.md) in .git/info/exclude. No commit, no branch.
  In the private layout every kit command in agent-kit.json, the moments too, is written with private/scripts/ for scripts/.
  An existing agent-kit.json keeps every key the answers do not cover, and gains every tracker key it lacks (children only where its script has that command). A script is copied only when its path does not exist; one
  that exists and differs from the kit's template is left alone and listed with the diff. The section sits between the lines
  <!-- agent-kit:task-tracking:start --> and <!-- agent-kit:task-tracking:end -->, and a rerun replaces what is between them.

Answers file, new mode: one JSON object. Every field must be present, except the mutation_* fields when mutation is off and mode.
  mode               new (the default) or adapt.
  name               folder and repository name; a-z, 0-9 and - only, starting with a letter or digit.
  target             the project folder, an absolute path.
  goal               one sentence about the project. Goes into README.md and AGENTS.md.
  platform           web, desktop, mobile, server or other.
  package_manager    pnpm, npm or none. Not none: node_modules/ is ignored; with the web platform the browser package is installed.
  generator          shell command that makes the app in the current folder and asks no questions.
  needs              list of commands the stack needs on PATH. Stored; the script does not use it.
  check              the stack's own check command.
  test_paths         list of globs for test files. Becomes test_paths in agent-kit.json.
  test_file          the one test the generator made. Stored; the script does not use it.
  runtime_paths      list of globs. Becomes runtime_paths in agent-kit.json.
  formatter          optional, web platform only: oxfmt or prettier. Stored in the answers file. Set it from the result of
                     scripts/fmt-probe.sh, which prints oxfmt or `prettier: <reason>`.
  formatter_reason   one line, required when formatter is prettier and refused with oxfmt or without a formatter. Stored.
  database           optional: postgres, mongodb or both, from `scripts/pick.sh db`. Needs database_reason. Stored.
  database_reason    one line, the reason line of pick.sh. Needs database. Stored.
  api_style          optional: rest or graphql, from `scripts/pick.sh api`. Needs api_reason. Stored.
  api_reason         one line, the reason line of pick.sh. Needs api_style. Stored.
  signin             optional: none, or a comma list of email, passkey and google (no repeats). Stored.
  google_client      optional, only when signin includes google: set, or missing. Missing: the hand-over says
                     "google sign-in is off: no client id" and the skill files a tracker item. Stored.
  analytics          optional, new mode only: on or off. No answer is read as off. On, for a web project: copies
                     kit/templates/analytics/web (consent banner, PostHog start after consent, contracts/events.json, .env.example,
                     e2e/analytics.spec.ts), wires src/main.ts and src/App.vue, adds posthog-js to the dependencies (pnpm add, npm
                     install, or a package.json edit with no package manager) and ignores .env. With pnpm, pnpm-workspace.yaml
                     keeps the install script of core-js, which comes with it, off. Other platforms: the hand-over says
                     "no PostHog code for <platform> yet". Stored.
  profile            optional, flat project only: the structure profile of the folder structure check (kit/docs/structure.md),
                     such as vue, go-server or scripts. With parts, each part_stacks entry takes its own. Without the field the
                     profile is derived from the project's files when exactly one fits; none or several stops before a kit file
                     is written (exit 2) and names them, and a run with the field added goes on. A project with no source gets
                     none. Stored as layout.profile, or parts.<name>.profile.
  lint               optional, flat project only: the stack's lint command. The check runs it before the stack's check, so
                     a lint failure stops the check before the tests. A project with parts takes its lint in part_stacks.
  analytics_features optional, only with analytics on: a list from replay, flags, surveys and experiments. A feature not in the
                     list is switched off in src/analytics/posthog.ts (session recording, surveys, feature flags); experiments
                     keep flags on. No list switches all three off. Another value, a non-list or analytics off: exit 2.
  posthog_key        optional, only with analytics on: one non-empty line. Goes into .env, which git ignores, and nowhere else. No
                     key: .env has an empty key, the hand-over says "analytics is off: no PostHog key" and the skill files an item.
  repo_layout        optional, new mode only, needs parts: one-repo or per-part. No answer: one-repo for 2 or more parts. one-repo
                     puts each part in its own folder of this repo (server/, web/, site/, clients/<platform>/, and contracts/).
                     per-part makes only the first part, flat as with no parts, records repo_layout in agent-kit.json, and the
                     hand-over names the other parts as to be scaffolded in their own repo.
  parts              optional, new mode only: a non-empty list of names from server, web, site, macos, iphone, ipad, android,
                     windows, linux, no repeats. Refused in adapt mode. No answer: a flat single-part project. With parts the top-level
                     generator, needs, check, test_file, test_paths, runtime_paths, preview and preview_stop are not needed
                     (platform and package_manager stay). One part, or per-part: the flat path, with that part's stack. Several
                     parts in one repo: each part's generator runs in its folder, each part gets an AGENTS.md, and the root gets
                     Taskfile.yml, contracts/, docs/adr/0001-project-shape.md, scripts/check-parts.sh and scripts/check-layout.sh.
                     agent-kit.json gets one `parts` map and the check bash scripts/check-parts.sh. Mutation must be off.
                     analytics on puts the PostHog code in web/ and the events in contracts/.
  part_stacks        needed with parts: an object from part name to that part's stack fields: generator, needs, check, test_file,
                     test_paths, runtime_paths (all needed) and package_manager, preview, preview_stop, lint, format, up, test
                     and profile (optional). Paths in test_paths and runtime_paths are relative to the part's folder.
  preview            command that starts the app and prints its address. Becomes preview.
  preview_stop       command that stops it. Becomes preview_stop.
  tracker            file, github, linear, jira, lanify, or agent:NAME (NAME is the tracker's name; show, size, children, create_slice,
                     new and file_bug become agent: lines). The first four copy that adapter to scripts/tracker.sh. lanify copies the kit's
                     launcher there, which calls kit-bin/host/lanify; that reads the machine-local file
                     ~/.config/agent-kit/lanify (url, workspace and token_item lines), or LANIFY_TOKEN from the environment.
  tracker_project    optional, lanify only: the Lanify project key, such as DEM. Becomes tracker.project. The tracker commands
                     refuse to run until agent-kit.json has it.
  tracker_mcp_server optional, agent:NAME only: the name of the tracker's MCP server, as .mcp.json or the profile's .claude.json
                     lists it, or none when the agent: lines need no MCP server. Becomes tracker.mcp_server. The autoloop
                     does not start without it.
  writes             auto, ask or never. Becomes tracker.writes.
  moments            object with the eight keys planning-started, spec-approved, build-started, build-finished, landed,
                     release-checked, released and sent-back. Each is a command, an agent: line, an owner: line or null.
                     Written through unchanged to tracker.moments.
  code_host          git, github or gitlab. The github tracker needs the github code host.
  account            account or organisation name, or me. Passed to create.
  visibility         private or public. Passed to create.
  design             yes or no. yes makes docs/design/.
  commit_style       no longer read: every project uses Conventional Commits 1.0.0. An older answers file that still has it,
                     or commit_style_text, works unchanged.
  tag_format         default (release-YYYY-MM-DD.N), semver (vX.Y.Z) or own.
  tag_format_text    the person's own tag format, word for word, when tag_format is own.
                     Both go into agent-kit.json as tag_format and tag_format_text, for /release.
  hosting            optional: own-machine, managed or later. No answer is read as later. own-machine: agent-kit.json gets
                     environments.dev.deploy and environments.prod.deploy (bash scripts/deploy.sh dev|prod), smoke and smoke_prod
                     (bash scripts/smoke.sh dev|prod) and name; scripts/pipeline.sh, deploy.sh and smoke.sh are copied from the
                     kit; the host's pipeline file is written (.gitlab-ci.yml for gitlab, .github/workflows/pipeline.yml for
                     github, none for git, and the hand-over says so). managed and later keep the placeholders; the hand-over
                     says what is still to set.
  dev_address, prod_address  http:// or https:// addresses. Required with own-machine, optional with managed (they become
                     environments.dev.address and environments.prod.address), refused with later or no hosting answer.
  lookups            list of commands a lookup returned. Kept only in private/scaffold-answers.json. Never run.
  auto_merge         optional: on or off. The hourly merge of a ready change request into the dev branch is off without the
                     key, so no answer writes no key. on writes "auto_merge": {"after_minutes": 60} into agent-kit.json; off
                     writes false. It also needs the project on the auto-land list and the timer job installed, which the skill
                     does (kit-bin/landing/auto-land); plain git has no change requests, so it does not apply.
  mutation           on, ready (set up, off by default) or off. Becomes mutation in agent-kit.json: the object, the object
                     with "enabled": false, or false.
  mutation_tool      the command that runs the mutation tool. Becomes mutation.tool.
  mutation_reader    stryker, gremlins, mutmut or cargo-mutants. Becomes mutation.reader.
  mutation_test      the command that runs the project's tests once. Becomes mutation.test.
  mutation_install   the command that installs and sets up the mutation tool. Run once, in the project folder.
  mutation_install_ok  yes, once the person agreed to that install. Anything else refuses on and ready.
  feature_docs       optional: private or shared. Where feature specs and plans live. private keeps them under private/features/
                     on each machine (the default when absent, and for all existing projects). shared commits them under
                     docs/features/ so everyone with repository access can read them. Becomes feature_docs in agent-kit.json.
  feature_docs_approvers  optional, only with feature_docs shared: a non-empty JSON array of positive integer host user IDs
                     whose approval is required before a spec is published to the shared location. Becomes
                     feature_docs_approvers in agent-kit.json. Without it an approval cannot be verified on another machine,
                     and the plan and the hand-over warn.

Answers file, adapt mode: "mode": "adapt" and these fields, all present. The fields generator, platform, package_manager and
test_file are refused.
  name, target       as above. target is the repository's top folder.
  layout             committed or private.
  code_host          git, github or gitlab.
  dev_branch, prod_branch  the branches. Become environments.dev.branch and environments.prod.branch.
  dev_deploy, prod_deploy  the deploy commands. An empty one, or the template's placeholder, stays a placeholder and is listed
                     in the hand-over as not set.
  check, test_paths, runtime_paths, preview, preview_stop  as above.
  profile            optional, for a project without parts: as above. A profile agent-kit.json already names stays. With a
                     parts map in agent-kit.json, name it there as parts.<name>.profile when it cannot be derived.
  smoke, smoke_prod, e2e  the commands, with the same rule for a placeholder.
  hosting, dev_address, prod_address  optional, as in new mode. With own-machine, an empty dev_deploy, prod_deploy, smoke or
                     smoke_prod (or the placeholder) becomes the scripts' command, a non-empty one stays, and the files
                     scripts/pipeline.sh, deploy.sh and smoke.sh and the host's pipeline file (committed layout only) are added
                     only where the path does not exist. An existing file is left alone: the output names its path.
  tag_format, tag_format_text  optional: default (release-YYYY-MM-DD.N), semver or own, as in new mode. With own-machine
                     only semver is accepted (exit 2 naming semver). It sets the tag filter of the pipeline file; no answer is
                     the default format. The pipeline file also uses dev_branch and prod_branch, not develop and main.
  tracker, tracker_project, tracker_mcp_server, writes, moments  as above.
  sizes              object from XS, S, M, L, XL to the tracker's estimate values. Empty when the tracker has none.
  mutation, mutation_*  as above.
  lookups            as above.
  auto_merge         optional, as in new mode. No answer keeps what an existing agent-kit.json says, and on keeps an object there.
  feature_docs       optional, as in new mode. No answer keeps what an existing agent-kit.json says. private or shared.
  feature_docs_approvers  optional, as in new mode. Only with feature_docs shared. Non-empty array of positive integers.
                     No answer keeps what an existing agent-kit.json says. private removes the approvers of an adapter that
                     said shared. The private layout refuses shared (exit 2).
  migrate_old_keys   optional. yes lets the script remove tracker.set_status and tracker.release_items from an existing
                     agent-kit.json, once the person said yes to the playback. Any other value keeps them.

State file (JSON). Starts at PARENT/.scaffold-state-NAME.json and moves to TARGET/private/scaffold-state.json at step answers.
  steps             finished step names, in order.
  generator_paths   top-level paths the generator wrote, never .git.
  created           true when the script made the folder, false when it found it empty.
  remote_url        link of the remote repository, once created. A rerun that finds origin already set records its link and does not create again.
  failure           set when check-commit fails; cleared when it passes.
  A rerun whose answers differ from private/scaffold-answers.json is refused, naming the first differing field.
  A rerun for the same folder under another name takes over the file that the first run left in the parent.

Environment
  SCAFFOLD_FAIL_AFTER=STEP  stop with exit 3 after STEP is recorded (a test hook; any step name above).

Exit codes
  0 done. 1 a step failed: generator, check, check-commit or an outward command. 2 a refusal: nothing was changed by it.
HELP
}

# ---- switching where feature docs live -------------------------------------------------------------------------------------
# feature_docs_says MODE HAS_APPROVERS(0|1) REMOVED(0|1): the plan and hand-over lines. An empty MODE says nothing.
feature_docs_says() {
  case "$1" in
    "$FEATURE_DOCS_SHARED")
      say "Feature docs: shared, committed under docs/features/ for everyone with repository access. In a public repository anyone can read them, including from history after removal."
      [ "$2" = 1 ] || say "$FEATURE_DOCS_NO_APPROVERS" ;;
    "$FEATURE_DOCS_PRIVATE") say "Feature docs: private, kept on this machine under private/features/." ;;
  esac
  if [ "$3" = 1 ]; then say "$FEATURE_DOCS_REMOVED"; fi
}

# feature_docs_valid_approvers FILE: the file has no approvers, or a non-empty list of positive integers.
feature_docs_valid_approvers() {
  jq -e --arg re "$APPROVER_ID_PATTERN" '(has("feature_docs_approvers") | not) or (.feature_docs_approvers
    | type == "array" and length > 0 and all(.[]; type == "number" and (tostring | test($re))))' "$1" >/dev/null
}

migrate_feature_docs() {   # migrate_feature_docs VALUE APPROVERS_GIVEN(0|1) APPROVERS YES(0|1)
  local value="$1" given="$2" list="$3" write="$4" top path current approvers=null next removed=0 has=0
  case "$value" in "$FEATURE_DOCS_PRIVATE"|"$FEATURE_DOCS_SHARED") ;; *) die "--feature-docs takes $FEATURE_DOCS_PRIVATE or $FEATURE_DOCS_SHARED" ;; esac
  if [ "$given" = 1 ]; then
    [ "$value" = "$FEATURE_DOCS_SHARED" ] || die "--approvers goes with --feature-docs $FEATURE_DOCS_SHARED"
    [[ "$list" =~ $APPROVERS_PATTERN ]] || die "--approvers takes numeric code-host user IDs, comma separated"
    approvers="[$list]"
  fi
  top="$(git rev-parse --show-toplevel 2>/dev/null)" || die "run this inside the project's git repository"
  [ ! -L "$top/agent-kit.json" ] || die "$top/agent-kit.json is a symlink, so I will not change it"
  # shellcheck source=/dev/null
  path="$(set +eu; . "$kit_bin/lib.sh"; project_config)"
  [ -n "$path" ] || die "this project has no agent-kit.json. Set it up with /scaffold first."
  [ ! -L "$path" ] || die "$path is a symlink, so I will not change it"
  if [ "$value" = "$FEATURE_DOCS_SHARED" ] && ! [ "$path" -ef "$top/agent-kit.json" ]; then die "$FEATURE_DOCS_NEEDS_COMMITTED"; fi
  jq -e -s 'length == 1 and (.[0] | type == "object")' "$path" >/dev/null 2>&1 || die "$path is not one JSON object, so I will not change it"
  current="$(jq -r --arg p "$FEATURE_DOCS_PRIVATE" --arg s "$FEATURE_DOCS_SHARED" \
    'if has("feature_docs") | not then "" elif .feature_docs == $p or .feature_docs == $s then .feature_docs else "?" end' "$path")"
  [ "$current" != "?" ] || die "$path has an unknown feature_docs value. Fix it first."
  if [ "$value" = "$FEATURE_DOCS_SHARED" ] && [ "$given" = 0 ]; then
    feature_docs_valid_approvers "$path" || die "$path has a feature_docs_approvers that is not a list of numeric user IDs. Give --approvers."
  fi
  if [ "$value" = "$FEATURE_DOCS_PRIVATE" ] && [ "$current" = "$FEATURE_DOCS_SHARED" ] && jq -e 'has("feature_docs_approvers")' "$path" >/dev/null; then removed=1; fi
  next="$(mktemp "${TMPDIR:-/tmp}/scaffold-fd.XXXXXX")"
  # shellcheck disable=SC2064  # the path is fixed now
  trap "rm -f '$next'" EXIT
  jq --arg v "$value" --argjson ap "$approvers" --argjson removed "$removed" \
    '.feature_docs = $v | if $ap != null then .feature_docs_approvers = $ap elif $removed == 1 then del(.feature_docs_approvers) else . end' "$path" >"$next"
  if jq -e 'has("feature_docs_approvers")' "$next" >/dev/null; then has=1; fi
  say "Adapter: $path"
  feature_docs_says "$value" "$has" "$removed"
  say "$FEATURE_DOCS_SWITCH_NOTE"
  if [ "$(jq -S -c . "$path")" = "$(jq -S -c . "$next")" ]; then say "The adapter already says this, so nothing changes."; return 0; fi
  if [ "$write" != 1 ]; then say "Nothing has been changed. Run again with --yes to write it."; return 0; fi
  cat "$next" >"$path"   # keeps the file's permissions
  say "Updated feature_docs in $path. Nothing was committed."
}

# ---- arguments ------------------------------------------------------------------------------------------------------------
answers=""; gfiles=""; stage=""; yes=0; do_remote=0; do_tracker=0
switch_docs=0; switch_value=""; approvers_given=0; approvers_list=""
if [ $# -eq 0 ]; then help_text >&2; exit "$EXIT_REFUSAL"; fi
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) help_text; exit 0 ;;
    --answers) [ $# -ge "$FLAG_AND_VALUE" ] || die "--answers needs a file"; answers="$2"; shift "$FLAG_AND_VALUE" ;;
    --generator-files) [ $# -ge "$FLAG_AND_VALUE" ] || die "--generator-files needs a file"; gfiles="$2"; shift "$FLAG_AND_VALUE" ;;
    --stage) [ $# -ge "$FLAG_AND_VALUE" ] || die "--stage needs a value"; [ "$2" = "$STAGE_GENERATE" ] || die "--stage takes only: generate"; stage="$2"; shift "$FLAG_AND_VALUE" ;;
    --yes) yes=1; shift ;;
    --feature-docs) [ $# -ge "$FLAG_AND_VALUE" ] || die "--feature-docs needs $FEATURE_DOCS_PRIVATE or $FEATURE_DOCS_SHARED"; switch_docs=1; switch_value="$2"; shift "$FLAG_AND_VALUE" ;;
    --approvers) [ $# -ge "$FLAG_AND_VALUE" ] || die "--approvers needs a list of user IDs"; approvers_given=1; approvers_list="$2"; shift "$FLAG_AND_VALUE" ;;
    --create-remote) do_remote=1; shift ;;
    --tracker-setup) do_tracker=1; shift ;;
    *) die "unknown argument '$1'. Run with --help." ;;
  esac
done
if [ "$switch_docs" = 1 ]; then
  if [ -n "$answers$gfiles$stage" ] || [ "$do_remote" = 1 ] || [ "$do_tracker" = 1 ]; then die "--feature-docs goes only with --approvers and --yes"; fi
  migrate_feature_docs "$switch_value" "$approvers_given" "$approvers_list" "$yes"
  exit 0
fi
[ "$approvers_given" = 0 ] || die "--approvers goes with --feature-docs"
[ -n "$answers" ] || die "I need --answers FILE. Run with --help."
[ -f "$answers" ] || die "the answers file '$answers' does not exist"
answers="$(cd -- "$(dirname -- "$answers")" && pwd)/$(basename -- "$answers")"
if [ -n "$gfiles" ]; then
  [ -f "$gfiles" ] || die "the generator-files file '$gfiles' does not exist"
  gfiles="$(cd -- "$(dirname -- "$gfiles")" && pwd)/$(basename -- "$gfiles")"
fi
if [ -n "${SCAFFOLD_FAIL_AFTER:-}" ]; then
  case " $STEPS " in *" $SCAFFOLD_FAIL_AFTER "*) ;; *) die "SCAFFOLD_FAIL_AFTER names '$SCAFFOLD_FAIL_AFTER', which is not a step. The steps are: $STEPS" ;; esac
fi
if [ -n "$stage" ] && { [ "$do_remote" = 1 ] || [ "$do_tracker" = 1 ]; }; then die "--stage generate cannot go with --create-remote or --tracker-setup"; fi

# ---- parts ----------------------------------------------------------------------------------------------------------------
# part_path PART: the folder of a part in the one-repo layout
part_path() {
  case " $CLIENT_PARTS " in *" $1 "*) printf '%s/%s' "$CLIENTS_DIR" "$1" ;; *) printf '%s' "$1" ;; esac
}
part_field() { jq -r --arg p "$1" --arg k "$2" '.part_stacks[$p][$k] // ""' "$answers"; }
# validate_parts: refuses (exit 2) a bad `parts`, `part_stacks` or `repo_layout`, naming the field. Sets repo_layout.
repo_layout=""
validate_parts() {
  local msg
  if ! jq -e 'has("parts")' "$answers" >/dev/null; then
    if jq -e 'has("part_stacks") or has("repo_layout")' "$answers" >/dev/null; then die "the fields \`part_stacks\` and \`repo_layout\` need the field \`parts\`"; fi
    return 0
  fi
  msg="$(jq -r --arg ok "$PARTS_ALLOWED" --arg sreq "$PART_STR_REQUIRED" --arg sopt "$PART_STR_OPTIONAL" --arg areq "$PART_ARR_REQUIRED" \
    --arg old "$OLD_PART" --arg l1 "$LAYOUT_ONE_REPO" --arg l2 "$LAYOUT_PER_PART" '
    . as $root | ($ok | split(" ")) as $okl | .parts as $p | .part_stacks as $ps | ($sreq | split(" ")) as $sr | ($sopt | split(" ")) as $so | ($areq | split(" ")) as $ar |
    ( if ($p | type) != "array" or ($p | all(type == "string") | not) then "the field `parts` must be a list of part names: \($ok)"
      elif ($p | length) == 0 then "the field `parts` is empty. Name at least one of: \($ok)"
      elif ($p | index($old)) != null then "the field `parts` has the old part name `\($old)`. Name the platform the app runs on: `macos`, `iphone` or `ipad`"
      elif ($ps | type) == "object" and ($ps | has($old)) then "the field `part_stacks` has the old part name `\($old)`. Name the platform the app runs on: `macos`, `iphone` or `ipad`"
      elif ($p - $okl | length) > 0 then "the field `parts` has `\(($p - $okl)[0])`, which is not a part. The parts are: \($ok)"
      elif ($p | unique | length) != ($p | length) then "the field `parts` names a part twice"
      elif ($ps | type) != "object" then "the field `part_stacks` must be an object with one entry for each part"
      else
        ( [ $p[] | select($ps[.] == null) | "the field `part_stacks` has no entry for the part `\(.)`" ]
        + [ ($ps | keys[]) | select(. as $k | $p | index($k) | not) | "the field `part_stacks` has an entry for `\(.)`, which is not in `parts`" ]
        + [ $p[] | . as $n | select(($ps[$n] | type) != "object") | "the entry `\($n)` of `part_stacks` must be an object" ]
        + [ $p[] | . as $n | select(($ps[$n] | type) == "object") | $sr[] | . as $k | select((($ps[$n][$k] // "") | type) != "string" or ($ps[$n][$k] // "") == "") | "the entry `\($n)` of `part_stacks` needs the text field `\($k)`" ]
        + [ $p[] | . as $n | select(($ps[$n] | type) == "object") | $so[] | . as $k | select(($ps[$n] | has($k)) and (($ps[$n][$k] | type) != "string")) | "the entry `\($n)` of `part_stacks` has a field `\($k)` that is not text" ]
        + [ $p[] | . as $n | select(($ps[$n] | type) == "object") | $ar[] | . as $k | select((($ps[$n][$k] | type) == "array" and ($ps[$n][$k] | all(type == "string"))) | not) | "the entry `\($n)` of `part_stacks` needs the field `\($k)` as a list of text" ]
        )[0] // empty
      end )
    // (if has("repo_layout") and ((.repo_layout | type) != "string" or ([$l1, $l2] | index($root.repo_layout) == null)) then "the field `repo_layout` must be \($l1) or \($l2)" else empty end)' "$answers")"
  [ -z "$msg" ] || die "$msg"
  repo_layout="$(jq -r --arg d "$LAYOUT_ONE_REPO" '.repo_layout // $d' "$answers")"
}

# ---- the answers ----------------------------------------------------------------------------------------------------------
jq -e -s 'length == 1 and (.[0] | type == "object")' "$answers" >/dev/null 2>&1 || die "the answers file is not one JSON object"
mode="$(jq -r 'if has("mode") then (.mode | if type == "string" then . else "?" end) else "new" end' "$answers")"
case "$mode" in new|adapt) ;; *) die "the field \`mode\` must be new or adapt" ;; esac
if [ "$mode" = "$MODE_ADAPT" ]; then
  str_fields="$ADAPT_STR_FIELDS"; arr_fields="$ADAPT_ARR_FIELDS"
  for f in $ADAPT_FORBIDDEN; do
    if jq -e --arg f "$f" 'has($f)' "$answers" >/dev/null; then die "the field \`$f\` belongs to new mode. Adapt mode runs no generator and makes no new project."; fi
  done
  if [ -n "$stage" ] || [ -n "$gfiles" ] || [ "$do_remote" = 1 ] || [ "$do_tracker" = 1 ]; then
    die "adapt mode is one call: --answers FILE --yes. It takes none of --stage, --generator-files, --create-remote and --tracker-setup."
  fi
else
  str_fields="$STR_FIELDS"; arr_fields="$ARR_FIELDS"
  if jq -e 'has("parts")' "$answers" >/dev/null; then str_fields="$STR_FIELDS_PARTS"; arr_fields="$ARR_FIELDS_PARTS"; fi
fi
msg="$(jq -r --arg s "$str_fields" --arg a "$arr_fields" --arg m "$MOMENT_KEYS" --arg mode "$mode" '
  . as $x | ($s | split(" ")) as $strs | ($a | split(" ")) as $arrs | ($m | split(" ")) as $ms | .moments as $mo
  | ( [ ($strs + $arrs)[] | select($x[.] == null) | "the answers file has no field `\(.)`. Run with --help for the list." ]
    + (if $x.moments == null then ["the answers file has no field `moments`. Run with --help for the list."] else [] end)
    + (if $mode == "adapt" and $x.sizes == null then ["the answers file has no field `sizes`. Run with --help for the list."] else [] end)
    + [ $strs[] | select(($x[.] // "") | type != "string") | "the field `\(.)` must be text" ]
    + [ $arrs[] | select(($x[.] | type == "array" and all(.[]; type == "string")) | not) | "the field `\(.)` must be a list of text" ]
    + (if $x.moments != null and ($mo | type) != "object" then ["the field `moments` must be an object with the eight moment keys"] else [] end)
    + (if ($mo | type) == "object" then
         [ $ms[] | . as $k | select($mo | has($k) | not) | "the field `moments` has no key `\($k)`. Every moment needs a key, null when nothing happens." ]
       + [ $ms[] | . as $k | select($mo | has($k)) | select(($mo[$k] | type) as $t | $t != "string" and $t != "null") | "the moment `\($k)` must be text or null" ]
       + [ $ms[] | . as $k | select(($mo[$k] | type) == "string" and ($mo[$k] | contains("\n"))) | "the moment `\($k)` must be one line" ]
       else [] end)
    + (if $mode == "adapt" and $x.sizes != null and ($x.sizes | type) != "object" then ["the field `sizes` must be an object, empty when the tracker has no estimates"] else [] end)
    + (if ($x | has("migrate_old_keys")) and ($x.migrate_old_keys | type) != "string" then ["the field `migrate_old_keys` must be text"] else [] end)
    )[0] // empty' "$answers")"
[ -z "$msg" ] || die "$msg"
# One eval of jq's own quoting: every scalar becomes a shell variable A_<field>.
eval "$(jq -r --arg s "$str_fields" '. as $x | $s | split(" ") | map("A_\(.)=" + ($x[.] | @sh)) | join("\n")' "$answers")"

[[ "$A_name" =~ ^[a-z0-9][a-z0-9-]*$ ]] || die "the name '$A_name' must hold only a-z, 0-9 and -, and start with a letter or digit"
case "$A_target" in /*) ;; *) die "the target '$A_target' must be an absolute path" ;; esac
while [ "${#A_target}" -gt 1 ] && [ "${A_target%/}" != "$A_target" ]; do A_target="${A_target%/}"; done
[ "$A_target" != "$ROOT_DIR" ] || die "the target cannot be the root folder"
case "/$A_target/" in */./*|*/../*) die "the target '$A_target' has a . or .. part. Give the whole path with no . or .. in it." ;; esac
case "$A_writes" in auto|ask|never) ;; *) die "writes must be auto, ask or never" ;; esac
case "$A_code_host" in "$HOST_GIT"|"$HOST_GITHUB"|"$HOST_GITLAB") ;; *) die "code_host must be git, github or gitlab" ;; esac
# hosting, dev_address and prod_address are optional. No hosting answer is read as later.
for f in hosting dev_address prod_address; do
  if jq -e --arg f "$f" 'has($f) and (.[$f] | type) != "string"' "$answers" >/dev/null; then die "the field \`$f\` must be text"; fi
done
hosting="$(jq -r --arg d "$HOSTING_LATER" '.hosting // $d' "$answers")"
case "$hosting" in "$HOSTING_OWN"|"$HOSTING_MANAGED"|"$HOSTING_LATER") ;; *) die "the field \`hosting\` must be $HOSTING_OWN, $HOSTING_MANAGED or $HOSTING_LATER" ;; esac
dev_address="$(jq -r '.dev_address // ""' "$answers")"; prod_address="$(jq -r '.prod_address // ""' "$answers")"
for f in dev_address prod_address; do
  eval "v=\$$f"
  case "$hosting" in
    "$HOSTING_OWN") [[ "$v" =~ $ADDRESS_PATTERN ]] || die "hosting is $HOSTING_OWN, so the field \`$f\` must be an http:// or https:// address" ;;
    "$HOSTING_MANAGED") [ -z "$v" ] || [[ "$v" =~ $ADDRESS_PATTERN ]] || die "the field \`$f\` must be an http:// or https:// address" ;;
    *) [ -z "$v" ] || die "the field \`$f\` needs the field \`hosting\` to be $HOSTING_OWN or $HOSTING_MANAGED" ;;
  esac
done
own_machine=0; if [ "$hosting" = "$HOSTING_OWN" ]; then own_machine=1; fi
# auto_merge is optional in both modes. No answer leaves the key alone, and a missing key means the hourly merge is off.
auto_merge="$(jq -r --arg no "$AUTO_MERGE_UNSET" 'if has("auto_merge") then (.auto_merge | if type == "string" then . else "?" end) else $no end' "$answers")"
case "$auto_merge" in "$AUTO_MERGE_UNSET"|"$AUTO_MERGE_ON"|"$AUTO_MERGE_OFF") ;; *) die "the field \`auto_merge\` must be $AUTO_MERGE_ON or $AUTO_MERGE_OFF" ;; esac
# feature_docs is optional in both modes; when present it must be a non-empty valid value.
if jq -e 'has("feature_docs")' "$answers" >/dev/null; then
  jq -e '.feature_docs | type == "string" and length > 0' "$answers" >/dev/null ||
    die "the field \`feature_docs\` must be $FEATURE_DOCS_PRIVATE or $FEATURE_DOCS_SHARED"
  feature_docs="$(jq -r '.feature_docs' "$answers")"
  case "$feature_docs" in
    "$FEATURE_DOCS_PRIVATE"|"$FEATURE_DOCS_SHARED") ;;
    *) die "the field \`feature_docs\` must be $FEATURE_DOCS_PRIVATE or $FEATURE_DOCS_SHARED" ;;
  esac
else
  feature_docs=""
fi
# feature_docs_approvers: optional array of positive integers (host user IDs), only valid with feature_docs: shared
if jq -e 'has("feature_docs_approvers")' "$answers" >/dev/null; then
  [ "$feature_docs" = "$FEATURE_DOCS_SHARED" ] ||
    die "the field \`feature_docs_approvers\` needs the field \`feature_docs\` set to $FEATURE_DOCS_SHARED"
  feature_docs_valid_approvers "$answers" ||
    die "the field \`feature_docs_approvers\` must be a non-empty list of positive integer host user IDs"
fi
adapt_tag_kind="" flat_lint=""
if [ "$mode" = "$MODE_ADAPT" ]; then
  # tag_format (and tag_format_text for own) is optional in adapt mode: it sets the pipeline's tag filter. No answer is the default format.
  for f in tag_format tag_format_text; do
    if jq -e --arg f "$f" 'has($f) and (.[$f] | type) != "string"' "$answers" >/dev/null; then die "the field \`$f\` must be text"; fi
  done
  adapt_tag_kind="$(jq -r '.tag_format // "default"' "$answers")"
  case "$adapt_tag_kind" in
    default|semver) ;;
    own) [ -n "$(jq -r '.tag_format_text // ""' "$answers")" ] || die "tag_format is own, so tag_format_text cannot be empty" ;;
    *) die "tag_format must be default, semver or own" ;;
  esac
  if [ "$own_machine" = 1 ] && [ "$adapt_tag_kind" != "$TAG_FORMAT_SEMVER" ] && jq -e 'has("tag_format")' "$answers" >/dev/null; then
    die "own-machine hosting deploys on a vX.Y.Z tag, so tag_format must be semver"
  fi
  for f in check dev_branch prod_branch; do
    eval "v=\$A_$f"; [ -n "$v" ] || die "the field \`$f\` is empty"
  done
  case "$A_layout" in committed|private) ;; *) die "layout must be committed or private" ;; esac
  adapter_now="$A_target/agent-kit.json"
  if [ "$A_layout" = "$LAYOUT_PRIVATE" ]; then adapter_now="$A_target/private/agent-kit.json"; fi
  docs_now="$feature_docs"
  if [ -z "$docs_now" ] && [ -f "$adapter_now" ]; then
    docs_now="$(jq -r '.feature_docs // "" | tostring' "$adapter_now" 2>/dev/null || true)"
    case "$docs_now" in ""|"$FEATURE_DOCS_PRIVATE"|"$FEATURE_DOCS_SHARED") ;; *) die "$adapter_now has an unknown feature_docs value. Fix it, or give the field \`feature_docs\`." ;; esac
  fi
  if [ "$A_layout" = "$LAYOUT_PRIVATE" ] && [ "$docs_now" = "$FEATURE_DOCS_SHARED" ]; then die "$FEATURE_DOCS_NEEDS_COMMITTED"; fi
else
  nonempty="goal generator check"
  if [ "$str_fields" = "$STR_FIELDS_PARTS" ]; then nonempty="goal"; fi
  for f in $nonempty; do
    eval "v=\$A_$f"; [ -n "$v" ] || die "the field \`$f\` is empty"
  done
  case "$A_platform" in web|desktop|mobile|server|other) ;; *) die "platform must be web, desktop, mobile, server or other" ;; esac
  # formatter and formatter_reason are optional and belong to a web project: oxfmt takes no reason, prettier needs one.
  fmt="$(jq -r '.formatter // ""' "$answers")"; fmt_reason="$(jq -r '.formatter_reason // ""' "$answers")"
  if jq -e '(has("formatter") and (.formatter | type) != "string") or (has("formatter_reason") and (.formatter_reason | type) != "string")' "$answers" >/dev/null; then
    die "the fields \`formatter\` and \`formatter_reason\` must be text"
  fi
  if { [ -n "$fmt" ] || jq -e 'has("formatter") or has("formatter_reason")' "$answers" >/dev/null; } && [ "$A_platform" != "$PLATFORM_WEB" ]; then
    die "the field \`formatter\` belongs to a web project, and the platform is $A_platform"
  fi
  if jq -e 'has("formatter_reason") and (has("formatter") | not)' "$answers" >/dev/null; then die "the field \`formatter_reason\` needs the field \`formatter\` set to $FORMATTER_PRETTIER"; fi
  if jq -e 'has("formatter")' "$answers" >/dev/null; then
    case "$fmt" in
      "$FORMATTER_OXFMT") [ -z "$fmt_reason" ] || die "the field \`formatter_reason\` is for $FORMATTER_PRETTIER only; $FORMATTER_OXFMT takes no reason" ;;
      "$FORMATTER_PRETTIER") [ -n "$fmt_reason" ] || die "the field \`formatter\` is $FORMATTER_PRETTIER, so \`formatter_reason\` must say why in one line" ;;
      *) die "the field \`formatter\` must be $FORMATTER_OXFMT or $FORMATTER_PRETTIER" ;;
    esac
  fi
  # database, api_style and their reasons, signin and google_client are optional, new mode only.
  if jq -e '[.database, .database_reason, .api_style, .api_reason, .signin, .google_client] | any(. != null and type != "string")' "$answers" >/dev/null; then
    die "the fields \`database\`, \`database_reason\`, \`api_style\`, \`api_reason\`, \`signin\` and \`google_client\` must be text"
  fi
  pair_check() {   # pair_check KIND_FIELD REASON_FIELD VALUES: a value from VALUES, and a reason, or neither
    local v r
    v="$(jq -r --arg k "$1" '.[$k] // ""' "$answers")"; r="$(jq -r --arg k "$2" '.[$k] // ""' "$answers")"
    if jq -e --arg k "$1" 'has($k)' "$answers" >/dev/null; then
      case " $3 " in *" $v "*) ;; *) die "the field \`$1\` must be one of: $3" ;; esac
      [ -n "$r" ] || die "the field \`$1\` is set, so \`$2\` must say why in one line"
    elif jq -e --arg k "$2" 'has($k)' "$answers" >/dev/null; then
      die "the field \`$2\` needs the field \`$1\`"
    fi
  }
  pair_check database database_reason "$DB_VALUES"
  pair_check api_style api_reason "$API_VALUES"
  analytics="$ANALYTICS_OFF"; posthog_key=""; analytics_on=0
  if jq -e 'has("analytics")' "$answers" >/dev/null; then
    jq -e '.analytics | type == "string"' "$answers" >/dev/null || die "the field \`analytics\` must be text: $ANALYTICS_ON or $ANALYTICS_OFF"
    analytics="$(jq -r .analytics "$answers")"
    case "$analytics" in "$ANALYTICS_ON"|"$ANALYTICS_OFF") ;; *) die "the field \`analytics\` must be $ANALYTICS_ON or $ANALYTICS_OFF" ;; esac
  fi
  if [ "$analytics" = "$ANALYTICS_ON" ]; then analytics_on=1; fi
  # analytics_features: the PostHog features the person wants, a list from ANALYTICS_FEATURES. None chosen: all of them stay off.
  analytics_features=""
  if jq -e 'has("analytics_features")' "$answers" >/dev/null; then
    [ "$analytics_on" = 1 ] || die "the field \`analytics_features\` needs the field \`analytics\` set to $ANALYTICS_ON"
    jq -e '.analytics_features | type == "array" and all(.[]; type == "string")' "$answers" >/dev/null || die "the field \`analytics_features\` must be a list of text from: $ANALYTICS_FEATURES"
    analytics_features="$(jq -r '.analytics_features[]' "$answers")"
    for f in $analytics_features; do
      case " $ANALYTICS_FEATURES " in *" $f "*) ;; *) die "the field \`analytics_features\` has '$f', which is not one of: $ANALYTICS_FEATURES" ;; esac
    done
  fi
  if jq -e 'has("posthog_key")' "$answers" >/dev/null; then
    [ "$analytics_on" = 1 ] || die "the field \`posthog_key\` needs the field \`analytics\` set to $ANALYTICS_ON"
    jq -e '.posthog_key | type == "string"' "$answers" >/dev/null || die "the field \`posthog_key\` must be text"
    posthog_key="$(jq -r .posthog_key "$answers")"
    [ -n "$posthog_key" ] || die "the field \`posthog_key\` is empty. Leave it out when there is no key yet."
    case "$posthog_key" in *$'\n'*) die "the field \`posthog_key\` must be one line" ;; esac
  fi
  web_analytics=0
  if [ "$analytics_on" = 1 ] && [ "$A_platform" = "$PLATFORM_WEB" ]; then web_analytics=1; fi
  signin="$(jq -r '.signin // ""' "$answers")"; google_client="$(jq -r '.google_client // ""' "$answers")"
  if jq -e 'has("signin")' "$answers" >/dev/null; then
    if [ "$signin" != "$SIGNIN_NONE" ]; then
      [ -n "$signin" ] || die "the field \`signin\` is empty. Use $SIGNIN_NONE or a comma list of: $SIGNIN_METHODS"
      seen=" "
      IFS=, read -ra signin_items <<<"$signin"
      for item in "${signin_items[@]}"; do
        case " $SIGNIN_METHODS " in *" $item "*) ;; *) die "the field \`signin\` has '$item'. Use $SIGNIN_NONE or a comma list of: $SIGNIN_METHODS" ;; esac
        case "$seen" in *" $item "*) die "the field \`signin\` names '$item' twice" ;; esac
        seen="$seen$item "
      done
    fi
  fi
  signin_google=0
  case ",$signin," in *",$SIGNIN_GOOGLE,"*) signin_google=1 ;; esac
  if jq -e 'has("google_client")' "$answers" >/dev/null; then
    [ "$signin_google" = 1 ] || die "the field \`google_client\` needs the field \`signin\` to include $SIGNIN_GOOGLE"
    case "$google_client" in "$GOOGLE_SET"|"$GOOGLE_MISSING") ;; *) die "the field \`google_client\` must be $GOOGLE_SET or $GOOGLE_MISSING" ;; esac
  fi
  case "$A_package_manager" in pnpm|npm|none) ;; *) die "package_manager must be pnpm, npm or none" ;; esac
  case "$A_visibility" in private|public) ;; *) die "visibility must be private or public" ;; esac
  case "$A_design" in yes|no) ;; *) die "design must be yes or no" ;; esac
  validate_parts
  if jq -e 'has("profile") and has("parts")' "$answers" >/dev/null; then die "the field \`profile\` belongs to a project in one flat folder. A project with parts gives each part its own profile in part_stacks."; fi
  # lint is optional and belongs to a flat project (parts carry their own lint line): it runs before the tests in the check.
  if jq -e 'has("lint") and (.lint | type) != "string"' "$answers" >/dev/null; then die "the field \`lint\` must be text"; fi
  if jq -e 'has("lint") and has("parts")' "$answers" >/dev/null; then die "the field \`lint\` belongs to a project in one flat folder. A project with parts gives each part its own lint line in part_stacks."; fi
  flat_lint="$(jq -r '.lint // ""' "$answers")"
  case "$A_tag_format" in default|semver) ;; own) [ -n "$A_tag_format_text" ] || die "tag_format is own, so tag_format_text cannot be empty" ;; *) die "tag_format must be default, semver or own" ;; esac
  if [ "$hosting" = "$HOSTING_OWN" ] && [ "$A_tag_format" != "$TAG_FORMAT_SEMVER" ]; then die "own-machine hosting deploys on a vX.Y.Z tag, so tag_format must be semver"; fi
  if [ "$A_code_host" = "$HOST_GITHUB" ]; then
    [[ "$A_account" =~ ^[A-Za-z0-9][A-Za-z0-9-]*$ ]] || die "account '$A_account' must be an account or organisation name, or me"
  elif [ "$A_code_host" = "$HOST_GITLAB" ]; then
    [[ "$A_account" =~ $GITLAB_GROUP_PATTERN ]] || die "account '$A_account' must be a group name (subgroups as group/subgroup), or me"
  fi
fi
# profile is optional: a shipped structure profile, for a flat project or for one part
shipped_profiles=""
for f in "$tpl/$STRUCTURE_DIR/profiles"/*.json; do f="${f##*/}"; shipped_profiles="$shipped_profiles${shipped_profiles:+ }${f%.json}"; done
msg="$(jq -r --arg ok "$shipped_profiles" '($ok | split(" ")) as $known
  | [ (select(has("profile")) | {field: "profile", value: .profile}),
      (.part_stacks? | objects | to_entries[] | select(.value | type == "object" and has("profile"))
       | {field: "profile of part_stacks.\(.key)", value: .value.profile}) ]
  | map(select(.value as $v | ($v | type) != "string" or ($known | index([$v]) | not)))[0] // empty
  | "the field `\(.field)` is \(.value | tojson), which is no profile. The profiles are: \($known | join(", "))"' "$answers")"
[ -z "$msg" ] || die "$msg"
# tracker_adapter is the kit's adapter for the tracker (a file under templates/project/trackers), empty for an agent: tracker.
tracker_name="" tracker_text="" tracker_adapter="" tracker_template=""
case "$A_tracker" in
  file) tracker_text="the file tracker"; tracker_adapter="file" ;;
  github) tracker_text="GitHub issues"; tracker_adapter=github ;;
  linear) tracker_text="Linear"; tracker_adapter=linear ;;
  jira) tracker_text="Jira"; tracker_adapter=jira ;;
  lanify) tracker_text="Lanify"; tracker_adapter=lanify; tracker_template="$LANIFY_LAUNCHER" ;;
  agent:*) tracker_name="$(printf '%s' "${A_tracker#agent:}" | sed -E 's/^ +//; s/ +$//')"
           [ -n "$tracker_name" ] || die "tracker agent: needs the tracker's name after the colon"
           case "$tracker_name" in *$'\n'*) die "the tracker's name must be one line" ;; esac
           tracker_text="$tracker_name" ;;
  *) die "tracker must be file, github, linear, jira, lanify or agent:NAME" ;;
esac
tracker_template="${tracker_template:-trackers/$tracker_adapter.sh}"   # the file under templates/project/ copied to scripts/tracker.sh
tracker_project="$(jq -r '.tracker_project // "" | if type == "string" then . else "?" end' "$answers")"
if [ -n "$tracker_project" ]; then
  [ "$tracker_adapter" = "$TRACKER_LANIFY" ] || die "the field \`tracker_project\` goes with the lanify tracker only"
  [[ "$tracker_project" =~ $PROJECT_KEY_PATTERN ]] || die "the field \`tracker_project\` must be a Lanify project key: letters, digits, _ and -"
fi
tracker_mcp_server="$(jq -r '.tracker_mcp_server // "" | if type == "string" then . else "?" end' "$answers")"
if [ -n "$tracker_mcp_server" ]; then
  [ -n "$tracker_name" ] || die "the field \`tracker_mcp_server\` goes with an agent:NAME tracker only"
  [[ "$tracker_mcp_server" =~ $MCP_NAME_PATTERN ]] || die "the field \`tracker_mcp_server\` must be the name of an MCP server (letters, digits, _, . and -), or none"
fi
if [ "$A_tracker" = "$TRACKER_GITHUB" ] && [ "$A_code_host" != "$HOST_GITHUB" ]; then die "the github tracker needs the github code host. Use the file tracker with plain git."; fi
case "$A_mutation" in on|ready|off) ;; *) die "mutation must be on, ready or off" ;; esac
mutation_install=""
if [ "$A_mutation" != "$MUTATION_OFF" ]; then
  for f in $MUTATION_FIELDS; do
    v="$(jq -r --arg f "$f" '.[$f] // "" | if type == "string" then . else "" end' "$answers")"
    if [ "$f" = "$FIELD_MUTATION_INSTALL_OK" ]; then
      [ "$v" = "$ANSWER_YES" ] || die "mutation is $A_mutation, which installs a tool: set mutation_install_ok to yes once the person agrees, or set mutation to off"
    else
      [ -n "$v" ] || die "mutation is $A_mutation, so the answers need the field \`$f\`. A stack with no mutation fields (references/stacks.md) can only be off."
    fi
  done
  case "$(jq -r .mutation_reader "$answers")" in stryker|gremlins|mutmut|cargo-mutants) ;; *) die "mutation_reader must be stryker, gremlins, mutmut or cargo-mutants" ;; esac
  mutation_install="$(jq -r .mutation_install "$answers")"
fi

# ---- the shape of a project with parts --------------------------------------------------------------------------------------
# eff is the answers file the flat readers use: the answers themselves, or, with parts, the answers with the stack fields filled
# from part_stacks. The stored copy of the answers is always the original. mono is 1 for several parts in one repo.
eff="$answers"; eff_tmp=""; mono=0; part_list=""; first_part=""; preview_part=""
if [ "$mode" = "$MODE_NEW" ] && jq -e 'has("parts")' "$answers" >/dev/null; then
  part_list="$(jq -r '.parts | join(" ")' "$answers")"
  first_part="${part_list%% *}"
  if [ "$(jq '.parts | length' "$answers")" -ge "$MONO_MIN_PARTS" ] && [ "$repo_layout" = "$LAYOUT_ONE_REPO" ]; then mono=1; fi
  tpl_preview="$(jq -r .preview "$tpl/agent-kit.json")"; tpl_preview_stop="$(jq -r .preview_stop "$tpl/agent-kit.json")"
  eff_tmp="$(mktemp "${TMPDIR:-/tmp}/scaffold-eff.XXXXXX")"
  trap 'rm -f "$eff_tmp"' EXIT
  eff="$eff_tmp"
  if [ "$mono" = 1 ]; then
    [ "$A_mutation" = "$MUTATION_OFF" ] || die "the field \`mutation\` must be $MUTATION_OFF with several parts in one repo: the mutation tool is set up for one part only"
    for f in $part_list; do case "$f" in web|site) preview_part="${preview_part:-$f}" ;; esac; done
    preview_part="${preview_part:-$first_part}"
    jq --arg parts "$part_list" --arg cl "$CLIENTS_DIR" --arg cp "$CLIENT_PARTS" --arg pp "$preview_part" --arg tp "$tpl_preview" --arg ts "$tpl_preview_stop" --arg chk "$PARTS_CHECK_CMD" '
      ($parts | split(" ")) as $names | ($cp | split(" ")) as $clients
      | def pth: . as $n | if ($clients | index($n)) != null then "\($cl)/\($n)" else $n end;
      . as $x
      | .test_paths = [ $names[] | . as $n | $x.part_stacks[$n].test_paths[] | "\($n | pth)/\(.)" ]
      | .runtime_paths = [ $names[] | . as $n | $x.part_stacks[$n].runtime_paths[] | "\($n | pth)/\(.)" ]
      | .needs = ([ $names[] | . as $n | $x.part_stacks[$n].needs[] ] | unique)
      | .check = $chk | .test_file = "" | .generator = ""
      | .preview = (if ($x.part_stacks[$pp].preview // "") == "" then $tp else "cd \"\($pp | pth)\" || exit 1; \($x.part_stacks[$pp].preview)" end)
      | .preview_stop = (if ($x.part_stacks[$pp].preview_stop // "") == "" then $ts else "cd \"\($pp | pth)\" || exit 1; \($x.part_stacks[$pp].preview_stop)" end)' "$answers" >"$eff"
  else
    jq --arg f "$first_part" --arg tp "$tpl_preview" --arg ts "$tpl_preview_stop" '
      .part_stacks[$f] as $s
      | .generator = $s.generator | .needs = $s.needs | .check = $s.check | .test_file = $s.test_file
      | .test_paths = $s.test_paths | .runtime_paths = $s.runtime_paths
      | .preview = ($s.preview // $tp) | .preview_stop = ($s.preview_stop // $ts)
      | if $s.profile != null then .profile = $s.profile else . end' "$answers" >"$eff"
  fi
  A_generator="$(jq -r .generator "$eff")"; A_check="$(jq -r .check "$eff")"
  A_preview="$(jq -r .preview "$eff")"; A_preview_stop="$(jq -r .preview_stop "$eff")"
fi

target="$A_target"; parent="$(dirname "$target")"
state_parent="$parent/.scaffold-state-$A_name.json"
state_project="$target/private/scaffold-state.json"
stored_answers="$target/private/scaffold-answers.json"
web_install=0
if [ "$mode" = "$MODE_NEW" ] && [ "$A_platform" = "$PLATFORM_WEB" ] && [ "$A_package_manager" != "$PM_NONE" ] && [ "$mono" != 1 ]; then web_install=1; fi
web_part=""
if [ "$mono" = 1 ]; then
  case " $part_list " in *" web "*) web_part="web" ;; esac
  web_analytics=0
  if [ "$analytics_on" = 1 ] && [ -n "$web_part" ]; then web_analytics=1; fi
fi

# auto_merge_on FILE: the adapter turns the hourly merge on
auto_merge_on() { [ -f "$1" ] && jq -e -s 'length == 1 and (.[0] | .auto_merge | type == "object")' "$1" >/dev/null 2>&1; }

# auto_merge_says ON(0|1) DEV_BRANCH PROD_BRANCH: what the person gets, for the plan and the hand-over
auto_merge_says() {
  if [ "$A_code_host" = "$HOST_GIT" ]; then
    say "Hourly merge: does not apply, plain git has no change requests."
  elif [ "$2" = "$3" ]; then
    say "Hourly merge: does not apply, the dev branch is the production branch."
  elif [ "$1" != 1 ]; then
    say "Hourly merge: off. A change request merges when you say \"merge #N\". \"auto_merge\": $AUTO_MERGE_JSON in agent-kit.json turns it on."
  else
    say "Hourly merge: on (\"auto_merge\" in agent-kit.json). A ready change request merges into $2 by itself after its quiet minutes (60 unless after_minutes says otherwise), never into production. Each computer merges only the requests its own agents opened. It needs this project on the auto-land list and the timer job (kit-bin/landing/auto-land --add and --install-job); kit-bin/landing/auto-land --applies says whether it happens. That merge does not run the land command. \"auto_merge\": false in agent-kit.json turns it off."
  fi
}

# ---- the plan ---------------------------------------------------------------------------------------------------------------
plan_pipeline_line() {
  case "$A_code_host" in
    "$HOST_GITLAB") say "  $PIPELINE_FILE_GITLAB       the GitLab pipeline: check, deploy to dev, smoke test, deploy to prod on a version tag" ;;
    "$HOST_GITHUB") say "  $PIPELINE_FILE_GITHUB  the GitHub pipeline: check, deploy to dev, smoke test, deploy to prod on a version tag" ;;
    *) say "  no pipeline file: plain git has no host to run one" ;;
  esac
}

print_plan() {
  local p
  say "This is the plan for '$A_name'. Nothing has been changed."
  say ""
  say "Folder: $target"
  if [ "$mono" = 1 ]; then
    say "The parts live in one repo. Each part's generator runs in the part's folder:"
    for p in $part_list; do say "  $(part_path "$p")/: $(part_field "$p" generator)"; done
  else
    say "The app comes from this command, run inside that folder:"
    say "  $A_generator"
  fi
  say ""
  say "The kit adds these files and folders:"
  say "  AGENTS.md           the rules the AI helpers follow in this project"
  say "  CLAUDE.md           one line that points Claude at AGENTS.md"
  say "  README.md           what the project is and what each file is for"
  say "  agent-kit.json      the commands the delivery flow runs: check, start the app, track items"
  feature_docs_says "$feature_docs" "$(jq 'if has("feature_docs_approvers") then 1 else 0 end' "$answers")" 0
  say "  .gitignore          what git leaves out, including your private notes"
  say "  .prettierignore     only when the project formats with oxfmt or prettier: the copied check folders"
  say "  private/            your private notes and work files. Git ignores this folder."
  if [ "$tracker_name" = "" ]; then say "  scripts/tracker.sh      files and reads the project's items"; fi
  say "  scripts/code-host.sh    how finished work reaches the code host"
  say "  scripts/land.sh         merges a finished item into develop"
  say "  scripts/check-tests.sh  refuses a test change that is not marked as one"
  say "  scripts/structure/, structure-baseline.json  refuses a folder over 12 source files and other breaks of the folder structure"
  say "  scripts/lint/, literals-baseline.json, vue-template-baseline.json  refuse values written in code and logic in Vue templates; each only for code it can read"
  if [ "$own_machine" = 1 ]; then
    say "  scripts/pipeline.sh, deploy.sh, smoke.sh  the steps a pipeline runs: check, deploy with Docker Compose, smoke test"
    say "  environments.dev and environments.prod in agent-kit.json get these deploy and smoke commands and the two addresses"
    plan_pipeline_line
  fi
  if [ "$web_analytics" = 1 ]; then say "  src/analytics/, ConsentBanner.vue, contracts/events.json, .env.example, e2e/analytics.spec.ts  PostHog (EU) that starts only after the visitor accepts the cookie banner; the key goes in .env, which git ignores"; fi
  if [ "$web_install" = 1 ]; then say "  .mcp.json           lets Claude open a browser to try the app"; fi
  if [ "$A_design" = "$ANSWER_YES" ]; then say "  docs/design/        where the design notes go"; fi
  if [ "$mono" = 1 ]; then
    say "  Taskfile.yml, contracts/, docs/adr/0001-project-shape.md, a folder AGENTS.md for each part, scripts/check-parts.sh and scripts/check-layout.sh"
  fi
  say "  whatever the generator writes: the app and its first test"
  say ""
  if [ "$web_install" = 1 ]; then
    say "It installs the browser package @playwright/mcp with $A_package_manager and downloads one browser."
  fi
  if [ "$A_mutation" != "$MUTATION_OFF" ]; then
    say "It installs the mutation testing tool with this command: $mutation_install"
    if [ "$A_mutation" = "$MUTATION_READY" ]; then say "Mutation testing stays off until you turn it on for one item with mutation:on."; fi
  fi
  if [ "$mono" = 1 ]; then say "Then it runs each part's own check in the part's folder."; else say "Then it runs the app's own check: $A_check"; fi
  say "It makes the first commit on main, creates develop, leaves the folder on develop and checks the commit."
  auto_merge_says "$([ "$auto_merge" = "$AUTO_MERGE_ON" ] && echo 1 || echo 0)" develop main
  say ""
  say "Two actions leave this machine. Each needs its own flag, so none runs by itself:"
  say "  --create-remote   makes the repository for the $A_code_host code host ($A_visibility, account $A_account), uploads main and develop and protects both (plain git has no host to protect them on)"
  say "  --tracker-setup   runs the one-time setup of the $A_tracker tracker"
  say ""
  say "To start, run the script again with --yes --stage generate."
}

# The plan runs before adapt_layout, so it finds the adapter itself. adapter_now and docs_now come from the answers check.
adapt_plan_feature_docs() {
  local has removed=0 had=0 was=""
  has="$(jq 'if has("feature_docs_approvers") then 1 else 0 end' "$answers")"
  if [ -f "$adapter_now" ]; then
    was="$(jq -r '.feature_docs // ""' "$adapter_now" 2>/dev/null || true)"
    if jq -e -s 'length == 1 and (.[0] | has("feature_docs_approvers"))' "$adapter_now" >/dev/null 2>&1; then had=1; fi
  fi
  if [ "$had" = 1 ]; then
    if [ "$feature_docs" = "$FEATURE_DOCS_PRIVATE" ] && [ "$was" = "$FEATURE_DOCS_SHARED" ]; then removed=1; else has=1; fi
  fi
  feature_docs_says "$docs_now" "$has" "$removed"
}

print_plan_adapt() {
  say "This is the plan for adapting '$A_name'. Nothing has been changed."
  say ""
  say "Folder: $target. It is a git repository that already has a project, so the kit adds files and creates nothing new."
  say "It never deletes or overwrites a file of the project. These are the only files it writes:"
  code_checks_of "$target"
  if [ "$own_machine" = 1 ]; then
    say "Hosting is $HOSTING_OWN: it also adds scripts/pipeline.sh, deploy.sh and smoke.sh, real deploy and smoke commands for the keys that hold a placeholder, and the two addresses."
    if [ "$A_layout" = "$LAYOUT_COMMITTED" ]; then plan_pipeline_line; fi
  fi
  if [ "$A_layout" = "$LAYOUT_PRIVATE" ]; then
    say "  private/agent-kit.json   the commands the delivery flow runs; an existing one keeps every key the answers do not cover"
    say "  private/scripts/         the kit's scripts for the tracker, the code host, landing and the structure check, only where the path does not exist"
    say "  private/structure-baseline.json  the folders that are over a limit today"
    if lint_applies; then say "  private/scripts/lint/, private/*-baseline.json  the code checks for hard-coded values and Vue templates, and what they find today"; fi
    say "  CLAUDE.local.md          the Task tracking section, between two marker lines; the rest of the file stays as it is"
    say "  .git/info/exclude        the lines private/, .worktrees/ and CLAUDE.local.md, so git ignores all of it"
    say "Nothing is committed and no branch is made. The folder stays as it is for git."
  else
    say "  agent-kit.json           the commands the delivery flow runs; an existing one keeps every key the answers do not cover"
    say "  scripts/                 the kit's scripts for the tracker, the code host, landing and the structure check, only where the path does not exist"
    say "  structure-baseline.json  the folders that are over a limit today"
    if lint_applies; then say "  scripts/lint/, *-baseline.json  the code checks for hard-coded values and Vue templates, and what they find today"; fi
    say "  AGENTS.md                the Task tracking section, between two marker lines; the rest of the file stays as it is (CLAUDE.md when there is no AGENTS.md)"
    say "  .gitignore               the lines private/ and .worktrees/"
    if formats "$target"; then say "  .prettierignore          the copied check folders, so the project's formatter leaves them as they are"; fi
    say "  .git/info/exclude        the line private/, so git ignores the script's own answers and state on your branch"
  fi
  if [ "$A_mutation" != "$MUTATION_OFF" ]; then
    say "It installs the mutation testing tool with this command: $mutation_install"
    if [ "$A_mutation" = "$MUTATION_READY" ]; then say "Mutation testing stays off until you turn it on for one item with mutation:on."; fi
  fi
  if [ "$A_layout" = "$LAYOUT_COMMITTED" ]; then
    say "It makes one commit on a new branch kit-setup, cut from the branch that is checked out now, and then returns to that branch. You merge kit-setup yourself."
    say "Before it changes anything it refuses a symbolic link or an ignore rule in the way of a file it writes. It also refuses a working tree with uncommitted changes, and a repository with no commit. A rerun checks again, and stops when the branch or the files are not as it left them. A step that fails after its first write stops and undoes nothing: it lists the files it wrote and the branch it was on, and the same command goes on when those files are as it left them."
  fi
  local hourly=0
  if [ "$auto_merge" = "$AUTO_MERGE_ON" ]; then hourly=1
  elif [ "$auto_merge" = "$AUTO_MERGE_UNSET" ] && auto_merge_on "$adapter_now"; then hourly=1
  fi
  adapt_plan_feature_docs
  auto_merge_says "$hourly" "$A_dev_branch" "$A_prod_branch"
  say "It ends with doctor --project and shows every line that is not ok."
  say ""
  say "To start, run the script again with --yes."
}

# ---- state ----------------------------------------------------------------------------------------------------------------
STATE=""
find_state() {
  if [ -f "$state_project" ]; then STATE="$state_project"
  elif [ -f "$state_parent" ]; then STATE="$state_parent"
  else STATE=""; adopt_state; fi
}
# A run that stopped after step target, rerun with another name for the same folder: take over its progress file.
adopt_state() {
  local f
  for f in "$parent"/.scaffold-state-*.json; do
    [ -f "$f" ] || continue
    if [ "$(jq -r '.target // empty' "$f" 2>/dev/null)" = "$target" ]; then
      jq --arg n "$A_name" '.name = $n' "$f" >"$state_parent.tmp" && mv "$state_parent.tmp" "$state_parent" && rm -f "$f"
      STATE="$state_parent"
      return 0
    fi
  done
}
st_has() { [ -n "$STATE" ] && jq -e -s --arg s "$1" 'length == 1 and (.[0] | (.steps // []) | index($s) != null)' "$STATE" >/dev/null 2>&1; }
st_update() {   # st_update FILTER [jq args]: rewrite the state file in one move
  local filter="$1"; shift
  jq "$@" "$filter" "$STATE" >"$STATE$STATE_TMP_SUFFIX"
  mv "$STATE$STATE_TMP_SUFFIX" "$STATE"
}
st_get() { jq -r --arg k "$1" '.[$k] | if . == null then empty else . end' "$STATE"; }
st_done() { st_update '.steps |= (if index($s) then . else . + [$s] end)' --arg s "$1"; }
hook() {   # the test hook: stop after the step is recorded
  if [ "${SCAFFOLD_FAIL_AFTER:-}" = "$1" ]; then
    say "scaffold: stopped after step $1 because SCAFFOLD_FAIL_AFTER says so" >&2
    exit "$EXIT_HOOK"
  fi
}
finish() { st_done "$1"; hook "$1"; }

# A rerun must use the answers the project was made with.
check_same_answers() {
  local k same=.
  [ -f "$stored_answers" ] || return 0
  if st_has answers; then
    # until the kit's files are written, a profile may still be added: the run stops there to ask for one
    if ! st_has kit-files; then same='del(.profile) | if has("part_stacks") then .part_stacks |= map_values(del(.profile)) else . end'; fi
    if [ "$(jq -S "$same" "$stored_answers")" != "$(jq -S "$same" "$answers")" ]; then
      k="$(jq -nr --slurpfile a "$answers" --slurpfile b "$stored_answers" \
        '[($a[0] | keys[]), ($b[0] | keys[])] | unique | map(select($a[0][.] != $b[0][.])) | .[0] // empty')"
      if [ "$mode" = "$MODE_ADAPT" ]; then
        die "these answers differ from the ones this project was adapted with. The first difference is the field '$k'. Use the same answers, or delete $state_project and $stored_answers and run again."
      fi
      die "these answers differ from the ones this project was made with. The first difference is the field '$k'. Use the same answers, or start a new folder."
    fi
    if ! st_has kit-files; then store_answers; fi
  fi
  return 0
}
# store_answers: keep the answers in the project. The file passed may be that very copy.
store_answers() { [ "$answers" -ef "$stored_answers" ] || cp "$answers" "$stored_answers"; }

# ---- the target folder ----------------------------------------------------------------------------------------------------
phys() { (cd -P "$1" && pwd); }
empty_folder() {   # -H: a target that is a link to a folder is emptied through the link
  find -H "$1" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
  [ -z "$(ls -A "$1")" ] || die "I could not empty the folder $1" "$EXIT_FAILED"
}

check_target_usable() {
  local d top
  if [ -e "$target" ] && [ ! -d "$target" ]; then die "$target exists and is not a folder"; fi
  d="$target"
  while [ ! -d "$d" ]; do
    if [ -L "$d" ]; then die "$d is a link to nothing. Pick a folder that exists or can be made."; fi
    d="$(dirname "$d")"
  done
  if top="$(git -C "$d" rev-parse --show-toplevel 2>/dev/null)"; then
    if [ "$d" != "$target" ] || [ "$top" != "$(phys "$target")" ]; then
      die "$target lies inside the git folder $top. Pick a folder outside every git project."
    fi
  fi
  if [ -d "$target" ] && [ -n "$(ls -A "$target")" ]; then
    if git -C "$target" rev-parse -q --verify HEAD >/dev/null 2>&1; then
      die "this folder already has a project: $target. New mode needs a missing or empty folder. To add the kit to the project, use adapt mode."
    fi
    die "$target is not empty. Pick a missing or empty folder. To add the kit to a project that is a git repository, use adapt mode."
  fi
}

step_target() {
  local created
  if [ -z "$STATE" ]; then
    check_target_usable
    if [ -d "$target" ]; then created=false; else created=true; fi
    mkdir -p "$parent"
    STATE="$state_parent"
    jq -n --arg n "$A_name" --arg t "$target" --argjson c "$created" \
      '{name: $n, target: $t, created: $c, steps: [], generator_paths: []}' >"$STATE"
    mkdir -p "$target"
    say "Folder ready: $target"
    finish target
    return 0
  fi
  [ "$(st_get target)" = "$target" ] || die "the progress file $STATE belongs to another folder: $(st_get target)"
  if ! st_has target; then
    mkdir -p "$target"; finish target; return 0
  fi
  mkdir -p "$target"
  if ! st_has generator && [ -n "$(ls -A "$target")" ]; then
    say "An earlier run stopped inside the generator. I am emptying $target before I run it again."
    empty_folder "$target"
  fi
  return 0
}

# ---- the generator --------------------------------------------------------------------------------------------------------
# run_generators: the generator in the project folder, or, for parts in one repo, each part's generator in the part's folder
run_generators() {
  local p d
  if [ "$mono" != 1 ]; then (cd "$target" && sh -c "$A_generator"); return; fi
  for p in $part_list; do
    d="$target/$(part_path "$p")"
    mkdir -p "$d"
    say "Part $p:"
    (cd "$d" && sh -c "$(part_field "$p" generator)") || return 1
  done
}

step_generator() {
  local created paths p
  if st_has generator; then return 0; fi
  say "Running the generator in $target. Its own output follows."
  if ! run_generators; then
    created="$(st_get created)"
    if [ "$created" = true ]; then
      rm -rf "$target"
      say "The generator failed. I removed the folder $target and the progress file, so you can start again."
    else
      empty_folder "$target"
      say "The generator failed. I emptied the folder $target and removed the progress file, so you can start again."
    fi
    rm -f "$STATE"
    exit "$EXIT_FAILED"
  fi
  rm -rf "$target/.git"
  for p in $part_list; do rm -rf "${target:?}/$(part_path "$p")/.git"; done
  paths="$(LC_ALL=C ls -A "$target" | jq -R . | jq -sc .)"
  st_update '.generator_paths = $p' --argjson p "$paths"
  finish generator
}

step_answers() {
  if st_has answers; then return 0; fi
  mkdir -p "$target/private"
  store_answers
  if [ "$STATE" = "$state_parent" ]; then mv "$state_parent" "$state_project"; STATE="$state_project"; fi
  finish answers
}

print_generator_paths() {
  say ""
  say "The generator wrote these top-level paths. Write one plain line about each, in a JSON map from path to line, and pass it with --generator-files:"
  jq -r '.generator_paths[] | "  " + .' "$STATE"
}

check_generator_files() {
  local n missing
  if st_has kit-files; then return 0; fi
  n="$(jq '.generator_paths | length' "$STATE")"
  [ "$n" -gt 0 ] || return 0
  [ -n "$gfiles" ] || die "I need --generator-files FILE: a JSON map with one plain line for each of these paths: $(jq -r '.generator_paths | join(", ")' "$STATE")"
  jq -e 'type == "object"' "$gfiles" >/dev/null 2>&1 || die "the generator-files file must be one JSON object, from path to line"
  missing="$(jq -r --slurpfile m "$gfiles" '.generator_paths[] | select((($m[0][.] // "") | type != "string") or (($m[0][.] // "") | gsub("\\s"; "") == ""))' "$STATE")"
  [ -z "$missing" ] || die "the generator-files file has no line for: $(printf '%s' "$missing" | tr '\n' ' ')"
}

# ---- the structure profile ----------------------------------------------------------------------------------------------------
# The profile of each root that needs one: {"<part name, or empty for a flat project>": "<profile>"}
profiles_json="{}"

# derive_profiles DIR SETTINGS_FILE GIVEN_JSON: profiles_json is GIVEN_JSON plus the one profile that fits each other root with
# source. None or several fit: stop, naming them. DIR's git index is what is read.
derive_profiles() {
  local found unclear
  command -v node >/dev/null 2>&1 || die "Node.js (node) is not on PATH, and the folder structure check needs it" "$EXIT_FAILED"
  found="$(node "$here/suggest-profile.mjs" "$1" "$2")" || die "I cannot tell which structure profile fits this project. The line above says why." "$EXIT_FAILED"
  unclear="$(jq -r --arg all "$shipped_profiles" '[ .[] | select((.profiles | length) != 1)
    | (if .part == "" then "this project" else "the part `\(.part)`" end) as $what
    | (if (.profiles | length) == 0
       then "no profile that fits \($what) covers all its source (\(.short | map("\(.profile) lacks \(.lacks | join(", "))") | join("; ")))"
       else "\(.profiles | join(" and ")) both fit \($what)" end) ] | join("; ")
    | if . == "" then "" else "\(.). The profiles are: \($all | split(" ") | join(", "))" end' <<<"$found")"
  [ -z "$unclear" ] || die "I cannot pick the structure profile by myself: $unclear. Add the field \`profile\` (top level, or part_stacks.<part>.profile; in adapt mode parts.<part>.profile in agent-kit.json) and run again. No kit file was written."
  profiles_json="$(jq -c --argjson given "$3" '$given + (map({key: .part, value: .profiles[0]}) | from_entries)' <<<"$found")"
}

# new_profiles: the profiles of a new project, read before a kit file is written, through a git folder of its own
new_profiles() {
  local tmpd given
  # beside the state file, not under TMPDIR: a new project writes nothing outside its own folder
  tmpd="$(mktemp -d "$target/private/profile.XXXXXX")"
  profile_tmp="$tmpd"
  trap 'rm -rf "${profile_tmp:-}"; rm -f "${eff_tmp:-}"' EXIT
  if [ "$mono" = 1 ]; then
    given="$(jq -c '.part_stacks | with_entries(select(.value.profile != null) | .value = .value.profile)' "$answers")"
    jq -c --arg cl "$CLIENTS_DIR" --arg cp "$CLIENT_PARTS" --argjson given "$given" '($cp | split(" ")) as $clients
      | {parts: (reduce .parts[] as $n ({}; .[$n] = ({path: (if ($clients | index($n)) != null then "\($cl)/\($n)" else $n end)}
          + (if $given[$n] != null then {profile: $given[$n]} else {} end))))}' "$answers" >"$tmpd/settings.json"
  else
    given="$(jq -c 'if .profile != null then {"": .profile} else {} end' "$eff")"
    jq -c 'if .profile != null then {layout: {profile: .profile}} else {} end' "$eff" >"$tmpd/settings.json"
  fi
  (
    export GIT_DIR="$tmpd/git" GIT_WORK_TREE="$target"
    git init -q
    printf 'node_modules/\n.venv/\nprivate/\n' >>"$GIT_DIR/info/exclude"
    git add -A
  )
  GIT_DIR="$tmpd/git" GIT_WORK_TREE="$target" derive_profiles "$target" "$tmpd/settings.json" "$given"
  rm -rf "${tmpd:?}"
  profile_tmp=""
}

# adapt_profiles ADAPTER_FILE: the profiles an existing project is missing. A profile it names stays.
adapt_profiles() {
  local given answered settings="$cand/settings.json"
  given="{}"
  if [ -f "$1" ]; then cp "$1" "$settings"; else echo '{}' >"$settings"; fi
  answered="$(jq -r '.profile // ""' "$answers")"
  if [ -n "$answered" ]; then
    jq -e '(.parts // {}) == {}' "$settings" >/dev/null || die "the field \`profile\` is for a project without parts. agent-kit.json has parts: name each profile as parts.<name>.profile there."
    if jq -e '.layout.profile == null' "$settings" >/dev/null; then
      jq --arg p "$answered" '.layout.profile = $p' "$settings" >"$settings.new" && mv "$settings.new" "$settings"
      given="$(jq -cn --arg p "$answered" '{"": $p}')"
    fi
  fi
  derive_profiles "$target" "$settings" "$given"
}

# profiles_says ADAPTER_FILE: the hand-over line that names the profiles
profiles_says() {
  local text
  text="$(jq -r '[ (.layout.profile // empty | "\(.) (layout.profile)"), (.parts // {} | to_entries[] | select(.value.profile != null) | "\(.value.profile) (parts.\(.key))") ] | join(", ")' "$1")"
  if [ -n "$text" ]; then say "Structure profile: $text. The folder structure check judges the folders by it."
  else say "Structure profile: none yet, as there is no source to judge. Add one to agent-kit.json with the first source file."; fi
}

# ---- the kit's files ------------------------------------------------------------------------------------------------------
add_ignore() {   # add_ignore FILE COMMENT LINE: append the line to FILE once, with its comment
  if grep -qxF -- "$3" "$1"; then return 0; fi
  if [ -s "$1" ]; then
    if [ -n "$(tail -c1 "$1")" ]; then printf '\n' >>"$1"; fi
    printf '\n' >>"$1"
  fi
  if [ -n "$2" ]; then printf '%s\n' "$2" >>"$1"; fi
  printf '%s\n' "$3" >>"$1"
}

merge_ignore() {   # merge_ignore FILE: the template's lines, each once
  local line pending=""
  touch "$1"
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      "#"*) pending="$line" ;;
      "") ;;
      *) add_ignore "$1" "$pending" "$line"; pending="" ;;
    esac
  done <"$tpl/gitignore.txt"
}

# formats DIR: the package.json in DIR names a formatter that reads .prettierignore
formats() {
  jq -e --arg names "$FORMATTERS" '[.dependencies, .devDependencies | objects | keys[]] | any(IN($names | split(" ")[]))' \
    "$1/package.json" >/dev/null 2>&1
}
# ignore_copies FILE: the copied check folders, which the project's formatter leaves as they are
ignore_copies() {
  local comment="# The checks copied from agent-kit" folder
  for folder in "$STRUCTURE_DIR" $(if lint_applies; then echo "$LINT_DIR"; fi); do
    add_ignore "$1" "$comment" "scripts/$folder/"; comment=""
  done
}
ignore_says() { say "$FORMAT_IGNORE: the copied check folders are listed there, so the project's formatter leaves them as they are."; }

merge_gitignore() {
  merge_ignore .gitignore
  if [ "$A_package_manager" != "$PM_NONE" ]; then add_ignore .gitignore "# Libraries the package manager downloads (agent-kit)" "node_modules/"; fi
}

lockfile() {
  case "$A_package_manager" in pnpm) echo pnpm-lock.yaml ;; npm) echo package-lock.json ;; esac
}

# The host's pipeline file path (relative to the project) and its kit template; empty for plain git.
pipeline_file_rel() {
  case "$A_code_host" in "$HOST_GITLAB") echo "$PIPELINE_FILE_GITLAB" ;; "$HOST_GITHUB") echo "$PIPELINE_FILE_GITHUB" ;; esac
}
pipeline_template() {
  case "$A_code_host" in "$HOST_GITLAB") echo "$PIPELINE_TEMPLATE_GITLAB" ;; "$HOST_GITHUB") echo "$PIPELINE_TEMPLATE_GITHUB" ;; esac
}
# pipeline_installs: the dependency install commands of the check job, one per line: the package manager's install from the
# lockfile, then the Go modules when the stack needs go. Nothing for a project with neither.
# install_for_file NAME: the install command for a lockfile or go.mod name; nothing for any other name. New and adapt mode share it.
install_for_file() {
  case "$1" in "$LOCK_PNPM") echo "$PIPE_INSTALL_PNPM" ;; "$LOCK_NPM") echo "$PIPE_INSTALL_NPM" ;; "$LOCK_GO") echo "$PIPE_INSTALL_GO" ;; esac
}
# install_in DIR CMD: CMD, run in DIR when DIR is not the project root (empty)
install_in() { if [ -n "$1" ]; then printf "$PIPE_CD_FORMAT\n" "$1" "$2"; else printf '%s\n' "$2"; fi; }
# pipeline_installs: the dependency install commands of the check job, one per line. A project with several parts in one repo gets
# the lines of each part, run in the part's folder. Otherwise: the package manager's install from the lockfile, then the Go modules
# when the stack needs go. Nothing for a project with neither.
pipeline_installs() {
  local p dir pm
  if [ "$mono" = 1 ]; then
    for p in $part_list; do
      dir="$(part_path "$p")"
      pm="$(part_field "$p" package_manager)"
      case "$pm" in
        "$PM_PNPM") install_in "$dir" "$(install_for_file "$LOCK_PNPM")" ;;
        "$PM_NPM") install_in "$dir" "$(install_for_file "$LOCK_NPM")" ;;
      esac
      if jq -e --arg p "$p" --arg g "$NEEDS_GO" '(.part_stacks[$p].needs // []) | index($g) != null' "$answers" >/dev/null 2>&1; then
        install_in "$dir" "$(install_for_file "$LOCK_GO")"
      fi
    done
    return 0
  fi
  case "$A_package_manager" in "$PM_PNPM") install_for_file "$LOCK_PNPM" ;; "$PM_NPM") install_for_file "$LOCK_NPM" ;; esac
  if jq -e --arg g "$NEEDS_GO" '(.needs // []) | index($g) != null' "$answers" >/dev/null 2>&1; then install_for_file "$LOCK_GO"; fi
}
# adapt_installs DIR: the install lines of an existing project, from the lockfiles and go.mod in its root and its first-level folders
adapt_installs() {
  local d f rel
  for d in "$1" "$1"/*/; do
    [ -d "$d" ] || continue
    rel=""; if [ "${d%/}" != "${1%/}" ]; then rel="$(basename "$d")"; fi
    case "$rel" in node_modules|.*) continue ;; esac
    for f in "$LOCK_PNPM" "$LOCK_NPM" "$LOCK_GO"; do
      if [ -f "$d/$f" ]; then install_in "$rel" "$(install_for_file "$f")"; fi
    done
  done
}
# render_pipeline DEST DEV PROD TAG_KIND INSTALLS: the host's pipeline template with the project's branches, the tag filter
# (TAG_KIND semver or anything else for the default release- format) and the install lines before the check. With the
# defaults develop, main, semver and no installs it is the template byte for byte.
render_pipeline() {
  local dest="$1" dev="$2" prod="$3" kind="$4" installs="$5" l c
  local prod_ref="refs/heads/$prod'" dev_ref="refs/heads/$dev'" prod_q="$PIPE_DQ$prod$PIPE_DQ" dev_q="$PIPE_DQ$dev$PIPE_DQ"
  mkdir -p "$(dirname "$dest")"
  # no outer quotes where l is replaced: bash 3.2 would write the inner quotes into the file
  while IFS= read -r l || [ -n "$l" ]; do
    if [ "$kind" != "$TAG_FORMAT_SEMVER" ]; then
      l=${l//"$PIPE_TAG_COMMENT_SEMVER"/"$PIPE_TAG_COMMENT_DEFAULT"}
      l=${l//"$PIPE_TAG_GITHUB_SEMVER"/"$PIPE_TAG_GITHUB_DEFAULT"}
      l=${l//"$PIPE_TAG_GITLAB_SEMVER"/"$PIPE_TAG_GITLAB_DEFAULT"}
    fi
    case "$l" in
      "#"*) l=${l//"$PIPE_DEV_WORD"/"$dev"} ;;
      *)
        l=${l//"$PIPE_PROD_GITHUB_REF"/"$prod_ref"}; l=${l//"$PIPE_PROD_QUOTED"/"$prod_q"}; l=${l//"$PIPE_PROD_LIST"/", $prod]"}
        l=${l//"$PIPE_DEV_GITHUB_REF"/"$dev_ref"}; l=${l//"$PIPE_DEV_QUOTED"/"$dev_q"}; l=${l//"$PIPE_DEV_LIST"/"[$dev,"} ;;
    esac
    case "$l" in
      *"AGENT_KIT_RELEASE_BASE: origin/main") l="${l%main}$prod" ;;
      *"$PIPE_CHECK_TAIL")
        while IFS= read -r c; do [ -z "$c" ] || printf '%s\n' "${l%"$PIPE_CHECK_TAIL"}$c"; done <<<"$installs" ;;
      *"$PIPE_MAIN_TAIL")
        while IFS= read -r c; do [ -z "$c" ] || printf '%s\n' "${l%"$PIPE_MAIN_TAIL"}$c"; done <<<"$installs" ;;
    esac
    printf '%s\n' "$l"
  done <"$tpl/$(pipeline_template)" >"$dest"
}
# own_cmd KIND ENV: the command of a pipeline script, written for the layout's scripts folder
own_cmd() { printf 'bash %sscripts/%s.sh %s' "$lp" "$1" "$2"; }

# writable PATH...: what `cp` took from the kit keeps its mode, and `agent-kit update` makes its release copy read-only.
# chmod runs only where something is read-only.
writable() { find "$@" ! -type l ! -perm -u=w -exec chmod u+w {} +; }

copy_scripts() {
  local n
  mkdir -p scripts
  if [ -n "$tracker_adapter" ]; then cp "$tpl/$tracker_template" scripts/tracker.sh; fi
  case "$A_code_host" in
    git) cp "$tpl/code-hosts/git.sh" scripts/code-host.sh ;;
    github) cp "$tpl/code-hosts/github.sh" scripts/code-host.sh ;;
    gitlab) cp "$tpl/code-hosts/gitlab.sh" scripts/code-host.sh ;;
  esac
  cp "$tpl/land.sh" scripts/land.sh
  cp "$tpl/check-tests.sh" scripts/check-tests.sh
  mkdir -p "scripts/$STRUCTURE_DIR"
  cp -R "$tpl/$STRUCTURE_DIR/." "scripts/$STRUCTURE_DIR/"
  chmod "$MODE_EXECUTABLE" scripts/code-host.sh scripts/land.sh scripts/check-tests.sh
  if [ "$own_machine" = 1 ]; then
    for n in $PIPELINE_SCRIPTS; do cp "$tpl/$n" "scripts/$n"; chmod "$MODE_EXECUTABLE" "scripts/$n"; done
    n="$(pipeline_file_rel)"
    if [ -n "$n" ]; then render_pipeline "$n" "$PIPE_DEV_WORD" "$PIPE_PROD_WORD" "$TAG_FORMAT_SEMVER" "$(pipeline_installs)"; fi
  fi
  if [ -f scripts/tracker.sh ]; then chmod "$MODE_EXECUTABLE" scripts/tracker.sh; fi
  writable scripts
}

# The code checks go in where they apply to what the generator made.
copy_code_checks() {
  git add -A
  code_checks_of "$target"
  if lint_applies; then mkdir -p "scripts/$LINT_DIR"; cp -R "$tpl/$LINT_DIR/." "scripts/$LINT_DIR/"; writable "scripts/$LINT_DIR"; fi
  # a check that is there and cannot run stops here, before anything that a second run would not write alike
  probe_code_checks "$target"
}

# The six tracker keys for a tracker with no adapter, as agent: lines. The wording is fixed; only the name changes.
# The moments are not here: they come from the answers.
agent_tracker_json() {
  jq -n --arg n "$tracker_name" '{
    show: "agent: use the \($n) tools to read item <N> and print its title on the first line, then its description",
    size: "agent: use the \($n) tools to read the size of item <N> and print one of XS, S, M, L or XL, or nothing when it has none",
    children: "agent: use the \($n) tools to list every subtask of item <N>, one tab-separated line each, in order: id, open or closed, the ids that block it or -, title; nothing when there is none",
    create_slice: "agent: use the \($n) tools to create a slice as a child item of item <N> from the title and brief you were given, set as blocked by each item its After: line names when the tracker has such links, and print the new id",
    new: "agent: use the \($n) tools to create a new item from the title and description you were given, and print the new id",
    file_bug: "agent: use the \($n) tools to file a new item with the severity, title and description you were given, and print the new id"
  }'
}

# The `mutation` value of agent-kit.json: false, or the tool, reader and test, with "enabled": false for ready.
mutation_json() {
  jq -c 'if .mutation == "off" then false
         else (if .mutation == "ready" then {enabled: false} else {} end)
              + {tool: .mutation_tool, reader: .mutation_reader, test: .mutation_test} end' "$answers"
}

# code_checks_of DIR: which code checks apply to the files git has in DIR, as the kit's own project checks decide; exit 2
# is "does not apply". Sets lint_literals and lint_vue.
code_checks_of() {
  local rc=0
  lint_literals=0 lint_vue=0 literals_runs=1 vue_runs=1
  bash "$kit_bin/$CODE_PROJECT_CHECKS/$VUE_PROJECT_CHECK" "$1" >/dev/null 2>&1 || rc=$?
  [ "$rc" = "$CHECK_NOT_APPLICABLE" ] || lint_vue=1
  rc=0
  bash "$kit_bin/$CODE_PROJECT_CHECKS/$LITERALS_PROJECT_CHECK" "$1" >/dev/null 2>&1 || rc=$?
  [ "$rc" = "$CHECK_NOT_APPLICABLE" ] || lint_literals=1
  # the copied lint/ folder has its own package.json, which makes the literals check apply too
  if [ "$lint_vue" = 1 ] && [ "${A_layout:-}" != "$LAYOUT_PRIVATE" ]; then lint_literals=1; fi
}
lint_applies() { [ "$lint_literals" = 1 ] || [ "$lint_vue" = 1 ]; }
# code_checks: the names of the checks that apply and can run, one per line
code_checks() {
  if [ "$lint_literals" = 1 ] && [ "$literals_runs" = 1 ]; then echo "$LITERALS_CHECK"; fi
  if [ "$lint_vue" = 1 ] && [ "$vue_runs" = 1 ]; then echo "$VUE_CHECK"; fi
}
# The one place that runs one of the three checks and reads its exit code. "Could not run" never passes for "clean" or
# "nothing to report": a check is left out only when its own "cannot run" code comes with what to install, and everything
# else stops the run.
# check_run DIR COMMAND...: runs COMMAND in DIR; its output is check_out, its exit code check_rc, what it lacks check_need.
# Returns CHECK_RAN (it looked: clean, or findings), CHECK_LACKS or CHECK_BROKE.
check_run() {
  local dir="$1"
  shift
  check_rc=0
  check_out="$(cd "$dir" && "$@" 2>&1)" || check_rc=$?
  check_need="$(sed -n "s/^$NEEDS_LINE//p" <<<"$check_out")"
  check_out="$(grep -v "^$NEEDS_LINE" <<<"$check_out")"
  if [ "$check_rc" = 0 ]; then return "$CHECK_RAN"; fi
  # a finding's line: without one, the exit code of a finding is a program that died
  if [ "$check_rc" = "$CHECK_FOUND" ] && grep -qE "$FINDING_LINE" <<<"$check_out"; then return "$CHECK_RAN"; fi
  if [ "$check_rc" = "$CHECK_CANNOT" ] && [ -n "$check_need" ]; then return "$CHECK_LACKS"; fi
  return "$CHECK_BROKE"
}
# check_stops NAME: ends the run for the check NAME that check_run just ran
check_stops() {
  local next="Fix what it says, then run the same command again."
  if [ -n "$check_need" ]; then next="Install $check_need, then run the same command again."; fi
  if [ "$mode" != "$MODE_ADAPT" ]; then next="$next The folder is still there: $target"; fi
  adapt_stop "the $1 check could not run (exit $check_rc):
${check_out:-it printed nothing}
$next"
}
# probe_code_check NAME DIR: run the kit's copy of the check on the project, with a throwaway baseline. 1 when a tool it
# needs is missing: it is left out of `check`, and code_check_reason and code_check_need say why and what to install.
probe_code_check() {
  local tmpd ran=0 under="${TMPDIR:-/tmp}"
  # a new project writes nothing outside its own folder
  [ "$mode" = "$MODE_ADAPT" ] || under="$target/private"
  tmpd="$(mktemp -d "$under/scaffold.XXXXXX")"
  check_run "$2" node "$tpl/$LINT_DIR/$LINT_SCRIPT" "$1" . --baseline "$tmpd/$(baseline_of "$1")" "$UPDATE_BASELINE" || ran=$?
  rm -rf "${tmpd:?}"
  [ "$ran" != "$CHECK_BROKE" ] || check_stops "$1"
  code_check_reason="$check_out" code_check_need="$check_need"
  [ "$ran" = "$CHECK_RAN" ]
}
# probe_kit_view: the literals trial over the scripts the run would add, which a project that exists does not hold yet.
# They are copied from the kit into a temporary folder; nothing of the project is.
probe_kit_view() {
  local view="$pipe_dir/view" n src dir at="" batch=()
  rm -rf "${view:?}"
  mkdir -p "$view"
  git -C "$view" init -q
  # one cp for the files that follow each other into one folder under their own names
  while read -r n src; do
    [ ! -e "$target/$n" ] || continue
    dir=.; [ "$n" = "${n%/*}" ] || dir="${n%/*}"
    if [ "$dir" != "$at" ] || [ "${src##*/}" != "${n##*/}" ]; then
      [ "${#batch[@]}" -eq 0 ] || cp "${batch[@]}" "$view/$at/"
      batch=() at="$dir"
      mkdir -p "$view/$dir"
    fi
    if [ "${src##*/}" = "${n##*/}" ]; then batch+=("$src"); else cp "$src" "$view/$n"; fi
  done < <(adapt_scripts)
  [ "${#batch[@]}" -eq 0 ] || cp "${batch[@]}" "$view/$at/"
  probe_code_check "$LITERALS_CHECK" "$view"
}
# literals_trial DIR: the trial of the literals check, over the project and over what the run would add to it
literals_trial() {
  probe_code_check "$LITERALS_CHECK" "$1" || return 1
  if [ "$mode" != "$MODE_ADAPT" ] || [ "$A_layout" != "$LAYOUT_COMMITTED" ]; then return 0; fi
  probe_kit_view
}
probe_code_checks() {
  if [ "$lint_literals" = 1 ] && ! literals_trial "$1"; then literals_runs=0 literals_reason="$code_check_reason" literals_need="$code_check_need"; fi
  if [ "$lint_vue" = 1 ] && ! probe_code_check "$VUE_CHECK" "$1"; then vue_runs=0 vue_reason="$code_check_reason" vue_need="$code_check_need"; fi
}
# wired_sh FUNCTION ARGS...: a function of the project checks' wired.sh, in a shell of its own: it sets readonly names
wired_sh() { bash -c 'set -u; source "$1"; shift; "$@"' _ "$kit_bin/$CODE_PROJECT_CHECKS/$WIRED_LIB" "$@"; }
# unrun_says NAME REASON NEED: how to add a check that is left out because NEED is not there
unrun_says() {
  local baseline="" record
  if [ "${A_layout:-}" = "$LAYOUT_PRIVATE" ]; then baseline="$lp$(baseline_of "$1")"; fi
  record="node $scripts_rel/$LINT_DIR/$LINT_SCRIPT $1 .${baseline:+ --baseline $baseline} $UPDATE_BASELINE"
  say "  The $1 check is not in \`check\`, because it cannot run here: $2"
  say "  To add it: install $3, run \`$record\` in the project, and make the \`check\` command this, written as a JSON string holds it:"
  say "    $(wired_sh wrap_form "$(code_check_call "$scripts_rel" "$1" "$baseline")")"
}
# code_checks_unrun_say [DIR]: each check left out; with DIR, only one that the check of the adapter there does not call
code_checks_unrun_say() {
  if [ "$lint_literals" = 1 ] && [ "$literals_runs" = 0 ] && ! adapter_calls "${1:-}" "$LITERALS_CHECK"; then
    unrun_says "$LITERALS_CHECK" "$literals_reason" "$literals_need"
  fi
  if [ "$lint_vue" = 1 ] && [ "$vue_runs" = 0 ] && ! adapter_calls "${1:-}" "$VUE_CHECK"; then
    unrun_says "$VUE_CHECK" "$vue_reason" "$vue_need"
  fi
}
# adapter_calls DIR NAME: the check of the adapter in DIR runs the code check NAME, by the project checks' own rules
adapter_calls() { [ -n "$1" ] && wired_sh makes "$1/$ak_rel" "$1" "$2" ""; }
baseline_of() { if [ "$1" = "$LITERALS_CHECK" ]; then echo "$LITERALS_BASELINE"; else echo "$VUE_BASELINE"; fi; }
# code_check_call SCRIPTS_DIR NAME [BASELINE]: the command that runs one code check
# A BASELINE is named only in the private layout, whose files the call finds in the main worktree.
code_check_call() {
  if [ -z "${3:-}" ]; then printf 'node %s/%s/%s %s .' "$1" "$LINT_DIR" "$LINT_SCRIPT" "$2"; return; fi
  printf 'node %s %s . --baseline %s' "$(in_main "$1/$LINT_DIR/$LINT_SCRIPT")" "$2" "$(in_main "$3")"
}


# structure_call SCRIPTS_DIR [SETTINGS]: the command that runs the folder structure check; SETTINGS names the adapter it reads
# when that is not agent-kit.json
structure_call() {
  if [ -z "${2:-}" ]; then printf 'bash %s/%s/%s' "$1" "$STRUCTURE_DIR" "$STRUCTURE_SCRIPT"; return; fi
  printf 'bash %s --config %s' "$(in_main "$1/$STRUCTURE_DIR/$STRUCTURE_SCRIPT")" "$(in_main "$2")"
}
# in_main PATH: PATH below the main worktree, as a check command names it from any linked one. private/ is only there.
in_main() { printf '"%s/%s"' "$MAIN_WORKTREE" "$1"; }

# wrapped COMMAND: COMMAND as one command of a chain, whatever it holds; the closing line is its own, after a comment too
wrapped() { printf '(\n%s\n)' "$1"; }

# join_and COMMAND...: the commands as one, each on its own line
join_and() {
  local out="" c
  for c in "$@"; do out="$out${out:+$AND_LINE}$c"; done
  printf '%s' "$out"
}

# The check of a new project: the structure and code checks, then the stack's own check and the test rule. With parts, the layout rule
# comes first and the parts and the tests last.
check_cmd() {
  local calls=() n
  calls+=("$(structure_call scripts)")
  for n in $(code_checks); do calls+=("$(code_check_call scripts "$n")"); done
  if [ "$mono" = 1 ]; then join_and "$LAYOUT_CHECK_CMD" "${calls[@]}" "$PARTS_CHECK_CMD"; return; fi
  if [ -n "$flat_lint" ]; then calls+=("$(wrapped "$flat_lint")"); fi
  join_and "${calls[@]}" "$(wrapped "$A_check") && scripts/check-tests.sh"
}
# check_line: the check of a new project on one line, for the instructions
check_line() { check_cmd | tr '\n' ' '; }

# parts_json: the `parts` map of agent-kit.json for parts in one repo (path, check, test and runtime globs under the part's folder), else null
parts_json() {
  if [ "$mono" != 1 ]; then echo null; return; fi
  jq -c --arg parts "$part_list" --arg cl "$CLIENTS_DIR" --arg cp "$CLIENT_PARTS" --argjson prof "$profiles_json" '
    ($parts | split(" ")) as $names | ($cp | split(" ")) as $clients | .part_stacks as $ps
    | def pth: . as $n | if ($clients | index($n)) != null then "\($cl)/\($n)" else $n end;
    [ $names[] | . as $n | ($n | pth) as $d | {key: $n, value: (({path: $d, check: (if ($ps[$n].lint // "") != "" then "\($ps[$n].check) && \($ps[$n].lint)" else $ps[$n].check end)}
        + ([ "lint", "format", "up", "test" ] | map(select($ps[$n][.] != null and $ps[$n][.] != "") | {(.): $ps[$n][.]}) | add // {})
        + {test_paths: [ $ps[$n].test_paths[] | "\($d)/\(.)" ], runtime_paths: [ $ps[$n].runtime_paths[] | "\($d)/\(.)" ]})
        + (if $prof[$n] != null then {profile: $prof[$n]} else {} end))} ]
    | from_entries' "$answers"
}

# The switch the tracker's writing commands need, else nothing.
write_switch() { if [ "$tracker_adapter" = "$TRACKER_LANIFY" ]; then printf '%s' "$LANIFY_WRITE_SWITCH"; fi; }

write_agent_kit_json() {
  local keys="null"
  if [ -n "$tracker_name" ]; then keys="$(agent_tracker_json)"; fi
  jq --argjson mutation "$(mutation_json)" --arg check "$(check_cmd)" \
     --argjson tp "$(jq -c .test_paths "$eff")" --argjson rp "$(jq -c .runtime_paths "$eff")" \
     --argjson parts "$(parts_json)" --arg rl "$(if [ "$repo_layout" = "$LAYOUT_PER_PART" ] && [ "$(jq '.parts | length' "$answers")" -ge "$MONO_MIN_PARTS" ]; then echo "$repo_layout"; fi)" \
     --arg pv "$A_preview" --arg ps "$A_preview_stop" --argjson agent "$keys" --arg tn "$tracker_text" \
     --arg wr "$A_writes" --argjson mo "$(jq -c '{"autoloop-stopped": null, "autoloop-resumed": null} + .moments' "$answers")" \
     --arg since "$(date -u "$UTC_STAMP")" \
     --arg tf "$A_tag_format" --arg tft "$A_tag_format_text" --arg own "$own_machine" --arg name "$A_name" \
     --arg dd "$(own_cmd deploy "$ENV_DEV")" --arg pd "$(own_cmd deploy "$ENV_PROD")" \
     --arg sd "$(own_cmd smoke "$ENV_DEV")" --arg sp "$(own_cmd smoke "$ENV_PROD")" \
     --arg da "$dev_address" --arg pa "$prod_address" --arg tfo "$TAG_FORMAT_OWN" \
     --arg am "$auto_merge" --arg amoff "$AUTO_MERGE_OFF" --arg amon "$AUTO_MERGE_ON" --argjson amkey "$AUTO_MERGE_JSON" --arg tkey "$tracker_project" --arg tmcp "$tracker_mcp_server" \
     --arg fd "$feature_docs" --argjson fda "$(jq -c '.feature_docs_approvers // null' "$answers")" \
     --arg sw "$(write_switch)" --argjson prof "$profiles_json" \
     "$WRITE_SWITCH_JQ"'(if $am == $amoff then .auto_merge = false elif $am == $amon then .auto_merge = $amkey else . end) | .check = $check | .commits_since = $since | .tag_format = $tf | (if $tf == $tfo then .tag_format_text = $tft else . end)
      | (if $own == "1" then .name = $name | .environments.dev.deploy = $dd | .environments.prod.deploy = $pd | .smoke = $sd | .smoke_prod = $sp else . end)
      | (if $da != "" then .environments.dev.address = $da else . end) | (if $pa != "" then .environments.prod.address = $pa else . end) | .test_paths = $tp | .runtime_paths = $rp | .risk_paths = [] | .preview = $pv | .preview_stop = $ps
      | (if $parts != null then .parts = $parts else . end) | (if $rl != "" then .repo_layout = $rl else . end)
      | .mutation = $mutation
      | if $agent == null then .tracker.name = $tn | .tracker.writes = $wr | .tracker.moments = $mo
        else .tracker = ($agent + {name: $tn, writes: $wr, moments: $mo}) end
      | (if $tkey != "" then .tracker.project = $tkey else . end)
      | (if $tmcp != "" then .tracker.mcp_server = $tmcp else . end)
      | (if $fd != "" then .feature_docs = $fd else . end)
      | (if $fda != null then .feature_docs_approvers = $fda else . end)
      | (if $prof[""] != null then .layout.profile = $prof[""] else . end)
      | switched($sw)' "$tpl/agent-kit.json" >agent-kit.json
}

write_mcp_json() {
  local src="$tpl/mcp-playwright.json"
  if [ "$A_package_manager" = "$PM_NPM" ]; then src="$tpl/mcp-playwright.npm.json"; fi
  if [ -f .mcp.json ]; then
    jq -s '.[0] * .[1]' .mcp.json "$src" >.mcp.json.tmp && mv .mcp.json.tmp .mcp.json
  else
    cp "$src" .mcp.json
    writable .mcp.json
  fi
}

# AGENTS.md: the template with each slot filled. A line that is not in the template is a template this script does not know.
c=""
rep() {   # rep OLD NEW: replace one exact string of the template
  case "$c" in *"$1"*) ;; *) die "the template AGENTS.md no longer has the text '$1'. The kit's template and scaffold.sh are out of step." "$EXIT_FAILED" ;; esac
  c=${c//"$1"/"$2"}
}

# The "Task tracking" slots of the template: new mode fills them in AGENTS.md, adapt mode in the section it writes.
# lp is the layout's folder prefix for the scripts ("" or "private/"); sizes_text is the size map, or none.
lp=""; sizes_text="none"
# One line per moment that does something, from the answers; a null moment leaves no line.
moments_text() {
  local m v label out=""
  for m in $MOMENT_KEYS; do
    v="$(jq -r --arg m "$m" '.moments[$m] // empty' "$answers")"
    [ -n "$v" ] || continue
    case "$m" in
      planning-started) label="planning starts" ;;
      spec-approved) label="the spec is approved" ;;
      build-started) label="the build starts" ;;
      build-finished) label="the build finishes" ;;
      landed) label="the item lands on the dev branch" ;;
      release-checked) label="the release checks pass" ;;
      released) label="the item is released" ;;
      sent-back) label="the item is sent back" ;;
    esac
    case "$v" in
      agent:*) v="the session does this:$(printf '%s' "${v#agent:}" | sed -E 's/^ *(.*)$/ \1/')" ;;
      owner:*) v="you do this by hand:$(printf '%s' "${v#owner:}" | sed -E 's/^ *(.*)$/ \1/')" ;;
      *) if [[ $v =~ ^(${SCRIPT_LEAD_RE})scripts/ ]]; then v="${BASH_REMATCH[1]}${lp}scripts/${v#*scripts/}"; fi
        v="run \`$(jq -rn --arg c "$v" --arg sw "$(write_switch)" "$WRITE_SWITCH_JQ"'$c | write_switch($sw)')\`" ;;
    esac
    out="$out"$'\n'"  - when $label: $v"
  done
  if [ -z "$out" ]; then printf '%s' "- When a moment comes, nothing changes in the tracker."
  else printf '%s' "- When a moment comes, the tracker follows:$out"; fi
}

filing=""
rep_tracking() {
  local slice_text writes_text
  case "$A_tracker" in
    file) slice_text="an item whose id continues its parent's, such as 12.1"; filing="run \`bash ${lp}scripts/tracker.sh new [SIZE]\` with the title on the first line and the description after it, on stdin. The item starts in \`backlog\`. SIZE is XS, S, M, L or XL." ;;
    github) slice_text='an issue labelled `slice`, linked to its parent as a sub-issue where GitHub offers it'; filing="run \`bash ${lp}scripts/tracker.sh new [SIZE]\` with the title on the first line and the description after it, on stdin. It opens an issue in the project's repository. Run \`bash ${lp}scripts/tracker.sh setup-labels\` once first." ;;
    linear) slice_text="a sub-issue of its parent"; filing="run \`bash ${lp}scripts/tracker.sh new [SIZE]\` with the title on the first line and the description after it, on stdin. It creates an issue in the Linear team named by \`LINEAR_TEAM\`, and needs \`LINEAR_API_KEY\` in the environment." ;;
    jira) slice_text="a sub-task of its parent"; filing="run \`bash ${lp}scripts/tracker.sh new [SIZE]\` with the title on the first line and the description after it, on stdin. It creates an issue in the Jira project named by \`JIRA_PROJECT\`, and needs \`JIRA_API_TOKEN\`, \`JIRA_EMAIL\` and \`JIRA_SITE\` in the environment." ;;
    lanify) slice_text="a subtask of its parent"; filing="run \`$LANIFY_WRITE_SWITCH bash ${lp}scripts/tracker.sh new [SIZE]\` with the title on the first line and the description after it, on stdin. It creates a task in the first backlog lane of the Lanify project named by \`tracker.project\` in \`agent-kit.json\`, and needs a Lanify connection in \`~/.config/agent-kit/lanify\` or \`LANIFY_TOKEN\` in the environment." ;;
    *) slice_text="a separate item marked as a slice, as the tracker allows"; filing="ask the session to file it with ${tracker_name}'s tools. The \`agent:\` keys in \`agent-kit.json\` say how." ;;
  esac
  case "$A_writes" in
    auto) writes_text='agents write to the tracker themselves (`writes` is `auto` in `agent-kit.json`)' ;;
    ask) writes_text='agents show what they would write and ask whether they or you do it (`writes` is `ask` in `agent-kit.json`)' ;;
    never) writes_text='agents never write to the tracker; they tell you what to change by hand (`writes` is `never` in `agent-kit.json`)' ;;
  esac
  rep 'Tracker: `<tracker name>`.' 'Tracker: @@TRACKER@@.'
  rep 'Filing an item: `<how an item is filed>`.' 'Filing an item: @@FILING@@'
  rep '`<what agents may write to the tracker>`' "$writes_text"
  rep '`<what a slice is in this tracker>`' "$slice_text"
  rep '`<how the tracker'"'"'s estimates map to XS to XL, or "none">`' "$sizes_text"
  rep '- When a moment comes, the tracker follows: `<one line per moment that does something, as in "when the build starts, the item moves to In Progress">`.' '@@MOMENTS@@'
}

# The text the person supplied goes in last, in one pass over the template's own text, so it is never searched for markers.
expand_markers() {   # expand_markers: the text in $c, with each @@NAME@@ replaced; the result is in $out
  local pre name rest="$c"
  out=""
  while [[ "$rest" == *@@*@@* ]]; do
    pre="${rest%%@@*}"; rest="${rest#*@@}"; name="${rest%%@@*}"; rest="${rest#*@@}"
    out="$out$pre"
    case "$name" in
      NAME) out="$out$A_name" ;;
      GOAL) out="$out$A_goal" ;;
      CHECK) out="$out$(check_line)" ;;
      PREVIEW) out="$out$A_preview" ;;
      TRACKER) out="$out$tracker_text" ;;
      FILING) out="$out$filing" ;;
      MOMENTS) out="$out$(moments_text)" ;;
      GLOBS) out="$out$globs" ;;
      TAG) out="$out$tag" ;;
      REMOTE) out="$out$remote" ;;
      *) die "the template AGENTS.md has the marker '@@$name@@', which this script does not know. The kit's template and scaffold.sh are out of step." "$EXIT_FAILED" ;;
    esac
  done
  out="$out$rest"
}

write_agents_md() {
  local remote globs tag design_text unfilled out
  case "$A_code_host" in
    git) remote='there is no remote yet. To add one, run `git remote add origin URL`, then `git push -u origin main develop`.' ;;
    github) remote='through `origin`, the project'"'"'s GitHub repository. If it is missing, add it with `git remote add origin URL`. `bash scripts/code-host.sh open-item` pushes an item'"'"'s branch and opens a pull request into `develop`. `scripts/land.sh --push` pushes `develop` after a merge.' ;;
    gitlab) remote='through `origin`, the project'"'"'s GitLab project. If it is missing, add it with `git remote add origin URL`. `bash scripts/code-host.sh open-item` pushes an item'"'"'s branch and opens a merge request into `develop`. `scripts/land.sh --push` pushes `develop` after a merge.' ;;
  esac
  case "$A_tag_format" in
    default) tag='`release-YYYY-MM-DD.N`, where N counts that day'"'"'s releases from 1.' ;;
    semver) tag='`vX.Y.Z`, for example `v1.2.0`.' ;;
    own) tag="$A_tag_format_text" ;;
  esac
  globs="$(jq -r '.test_paths | map("`" + . + "`") | join(", ")' "$eff")"
  design_text="none"; if [ "$A_design" = "$ANSWER_YES" ]; then design_text='`docs/design/`'; fi

  c="$(cat "$tpl/AGENTS.md")"
  rep '# <Project name>' '# @@NAME@@'
  rep '<One sentence: what this project is and who uses it.>' '@@GOAL@@'
  rep 'Check (lint, types, tests for one change): `<command>`.' 'Check (lint, types, tests for one change): `@@CHECK@@`.'
  if [ "$A_platform" = "$PLATFORM_WEB" ]; then
    rep 'Start the app for a hands-on check: `<command>`. It prints the address.' 'Start the app for a hands-on check: `@@PREVIEW@@`. It prints the address.'
  else
    rep 'Start the app for a hands-on check: `<command>`. It prints the address.' 'Start the app for a hands-on check: start the app by hand. It has no address for a browser.'
  fi
  rep 'Full E2E suite: `<command>`, or "none".' 'Full E2E suite: none yet.'
  rep '`<develop or main>`' '`develop`'
  rep '`<the tracker issue body | docs/specs/<N>-<slug>.md>`' '`docs/specs/<N>-<slug>.md`'
  rep_tracking
  rep '`<globs>`' '@@GLOBS@@'
  rep '`<light | dark>`' 'light'
  rep "$VIEWPORT_PLACEHOLDER" "$VIEWPORT_WIDTH"
  rep '`<how a tester signs in, or "none">`' 'none'
  rep '`<where they live, or "none">`' "$design_text"
  rep '- `<paths or data agents must never change: production config, real user data, generated files>`.' '- Never touch production config and real user data.'
  rep ' `<any daily limit or report the owner wants>`.' ''
  rep '`<for example /code-review once per release, or "none">`' 'none'
  rep 'Release tag format: `<release tag format>`.' 'Release tag format: @@TAG@@'
  rep 'How code reaches the remote: `<how code reaches the remote>`.' 'How code reaches the remote: @@REMOTE@@'
  rep '`<GLOSSARY.md | docs/glossary.md>`' '`GLOSSARY.md`'
  rep '`<docs/adr/>`' '`docs/adr/`'
  rep '`<tracker>`' "the project's tracker"
  rep "\`<money, auth, dates, migrations, or the project's equivalent>\`." 'Risk areas: none yet.'
  # Every slot is filled now. What is left in angle brackets is a slot this script does not know.
  unfilled="$(printf '%s\n' "$c" | grep -oE '<[A-Za-z][^<>]*>' | grep -vxE '<(N|slug|branch|dev branch|type|id)>' || true)"
  [ -z "$unfilled" ] || die "the template AGENTS.md has a slot this script does not fill: $(printf '%s' "$unfilled" | head -1). The kit's template and scaffold.sh are out of step." "$EXIT_FAILED"
  expand_markers
  if [ "$mono" = 1 ]; then out="$out"$'\n'"$(write_root_shape_section)"; fi
  printf '%s\n' "$out" >AGENTS.md
}

# README.md: the goal, and "What is in this folder" with one line for every top-level path.
kit_entries() {   # key TAB shown path TAB line, for what the kit adds
  printf '%s\t%s\t%s\n' .gitignore .gitignore "The list of files git leaves out, such as your private notes."
  printf '%s\t%s\t%s\n' AGENTS.md AGENTS.md "The rules the AI helpers follow in this project: how to check, branch and release."
  printf '%s\t%s\t%s\n' CLAUDE.md CLAUDE.md "One line that points Claude at AGENTS.md."
  printf '%s\t%s\t%s\n' README.md README.md "This file: what the project is and what each file is for."
  printf '%s\t%s\t%s\n' agent-kit.json agent-kit.json "The commands the delivery flow runs: check the code, start the app, track items."
  printf '%s\t%s\t%s\n' scripts 'scripts/' "Small programs the flow uses to file items, upload code and check tests and folders."
  printf '%s\t%s\t%s\n' "$STRUCTURE_BASELINE" "$STRUCTURE_BASELINE" "The folders that were already over a limit when the project started. It may only shrink."
  if [ "$lint_literals" = 1 ]; then printf '%s\t%s\t%s\n' "$LITERALS_BASELINE" "$LITERALS_BASELINE" "The values written in code when the project started. It may only shrink."; fi
  if [ "$lint_vue" = 1 ]; then printf '%s\t%s\t%s\n' "$VUE_BASELINE" "$VUE_BASELINE" "The logic and text in Vue templates when the project started. It may only shrink."; fi
  if formats .; then printf '%s\t%s\t%s\n' "$FORMAT_IGNORE" "$FORMAT_IGNORE" "What the formatter leaves as it is: the copied checks."; fi
  printf '%s\t%s\t%s\n' private 'private/' "Your private notes and work files. Git ignores this folder, so nothing in it is shared."
  if [ "$own_machine" = 1 ]; then
    case "$A_code_host" in
      "$HOST_GITLAB") printf '%s\t%s\t%s\n' "$PIPELINE_FILE_GITLAB" "$PIPELINE_FILE_GITLAB" "The GitLab pipeline: check, deploy to dev, smoke test, deploy to prod on a version tag." ;;
      "$HOST_GITHUB") printf '%s\t%s\t%s\n' .github "$PIPELINE_FILE_GITHUB" "The GitHub pipeline: check, deploy to dev, smoke test, deploy to prod on a version tag." ;;
    esac
  fi
  if [ "$web_install" = 1 ]; then printf '%s\t%s\t%s\n' .mcp.json .mcp.json "Lets Claude open a browser to try the app."; fi
  if [ "$A_design" = "$ANSWER_YES" ]; then printf '%s\t%s\t%s\n' docs 'docs/design/' "Where the design notes go."; fi
  if [ "$mono" = 1 ]; then
    printf '%s\t%s\t%s\n' "$CONTRACTS_DIR" "$CONTRACTS_DIR/" "What the parts share: the API schema, the design tokens and the event names."
    printf '%s\t%s\t%s\n' "$TASKFILE" "$TASKFILE" "The task runner: up, check, test, lint and format, each run in every part."
    printf '%s\t%s\t%s\n' docs 'docs/adr/' "The decision records, starting with the shape of the project."
  elif [ "$web_analytics" = 1 ]; then
    printf '%s\t%s\t%s\n' contracts 'contracts/' "The names of the analytics events the app sends."
    printf '%s\t%s\t%s\n' .env.example .env.example "The settings the app reads from .env, with the PostHog key left empty."
  fi
  if [ "$A_package_manager" != "$PM_NONE" ] && [ "$mono" != 1 ]; then
    printf '%s\t%s\t%s\n' node_modules 'node_modules/' "The libraries the app uses, downloaded by $A_package_manager. Git ignores this folder."
    printf '%s\t%s\t%s\n' "$(lockfile)" "$(lockfile)" "The exact version of every library, so each install gives the same result."
    if ! jq -e '.generator_paths | index("package.json")' "$STATE" >/dev/null; then
      printf '%s\t%s\t%s\n' package.json package.json "The app's name and the libraries it needs."
    fi
  fi
}

readme_section() {
  local kit p line shown
  kit="$(kit_entries)"
  {
    printf '%s\n\n' '## What is in this folder'
    {
      printf '%s\n' "$kit" | while IFS=$'\t' read -r key shown line; do
        printf '%s\t- `%s`: %s\n' "$key" "$shown" "$line"
      done
      jq -r '.generator_paths[]' "$STATE" | while IFS= read -r p; do
        if grep -qxF -- "$p" < <(printf '%s\n' "$kit" | cut -f1); then continue; fi
        line="$(jq -r --arg p "$p" '.[$p] // ""' "$gfiles" | tr '\n' ' ' | sed -E 's/ +$//')"
        shown="$p"; if [ -d "$p" ]; then shown="$p/"; fi
        printf '%s\t- `%s`: %s\n' "$p" "$shown" "$line"
      done
    } | LC_ALL=C sort | cut -f2-
  }
}

write_readme() {
  local section tmp
  section="$(readme_section)"
  if [ ! -f README.md ]; then
    printf '# %s\n\n%s\n\n%s\n' "$A_name" "$A_goal" "$section" >README.md
    return 0
  fi
  tmp="$(mktemp "$target/private/readme.XXXXXX")"
  awk 'BEGIN { s = 0 } /^## What is in this folder$/ { s = 1; next } s && /^## / { s = 0 } !s { a[++n] = $0 }
       END { while (n > 0 && a[n] == "") n--; for (i = 1; i <= n; i++) print a[i] }' README.md >"$tmp"
  { cat "$tmp"; printf '\n%s\n' "$section"; } >README.md
  rm -f "$tmp"
}

# ---- analytics (web, analytics on) ------------------------------------------------------------------------------------------
# wire_edit FILE PERL_SUBSTITUTIONS CHECK_TEXT: edit the generated file in place and refuse when the generator wrote a layout we do not know
wire_edit() {
  perl -0pi -e "$2" "$1"
  grep -qF -- "$3" "$1" || die "I could not wire analytics into $1: the generator wrote a layout the kit does not know. The folder is still there: $target" "$EXIT_FAILED"
}

# core-js comes with posthog-js and its install script only prints a message. pnpm 11 and later refuse every command, `pnpm exec` too, while
# nobody has decided about such a script, so the project itself records that this one stays off (pnpm 10.26 and later read the setting).
deny_core_js_script() {
  if grep -qF "${PNPM_NO_CORE_JS%%:*}:" "$PNPM_SETTINGS" 2>/dev/null; then return 0; fi
  if grep -qx "$PNPM_BUILDS_KEY" "$PNPM_SETTINGS" 2>/dev/null; then
    KEY="$PNPM_BUILDS_KEY" LINE="$PNPM_NO_CORE_JS" perl -pi -e '$_ .= "$ENV{LINE}\n" if $_ eq "$ENV{KEY}\n"' "$PNPM_SETTINGS"
  else
    if [ -s "$PNPM_SETTINGS" ] && [ -n "$(tail -c 1 "$PNPM_SETTINGS")" ]; then echo >>"$PNPM_SETTINGS"; fi
    printf '%s\n%s\n' "$PNPM_BUILDS_KEY" "$PNPM_NO_CORE_JS" >>"$PNPM_SETTINGS"
  fi
}

add_posthog_dependency() {
  local tmp
  case "$A_package_manager" in
    # strictDepBuilds off: pnpm 10 and later exit 1 when a new package has an install script nobody approved, after it has installed.
    pnpm) deny_core_js_script
          pnpm add "$POSTHOG_PACKAGE" "$PNPM_LENIENT_BUILDS" || die "adding $POSTHOG_PACKAGE failed. The folder is still there: $target" "$EXIT_FAILED"
          pnpm exec playwright install chromium || die "downloading the browser for e2e/analytics.spec.ts failed. The folder is still there: $target" "$EXIT_FAILED" ;;
    npm) npm install "$POSTHOG_PACKAGE" || die "adding $POSTHOG_PACKAGE failed. The folder is still there: $target" "$EXIT_FAILED"
         npx playwright install chromium || die "downloading the browser for e2e/analytics.spec.ts failed. The folder is still there: $target" "$EXIT_FAILED" ;;
    *)
      [ -f package.json ] || die "analytics needs a package.json to list $POSTHOG_PACKAGE in, and the generator wrote none. The folder is still there: $target" "$EXIT_FAILED"
      tmp="$(mktemp "$target/private/package.XXXXXX")"
      jq --arg p "$POSTHOG_PACKAGE" --arg r "$POSTHOG_RANGE" '.dependencies = ((.dependencies // {}) + {($p): $r})' package.json >"$tmp"
      mv "$tmp" package.json ;;
  esac
}

# apply_analytics_features: the template's posthog.ts disables replay, surveys and feature flags. A chosen feature loses its
# disable line; experiments need flags, so they keep flags enabled too.
apply_analytics_features() {
  local f drop=""
  for f in $analytics_features; do
    case "$f" in
      "$FEATURE_REPLAY") drop="$drop$OPT_DISABLE_REPLAY"$'\n' ;;
      "$FEATURE_SURVEYS") drop="$drop$OPT_DISABLE_SURVEYS"$'\n' ;;
      "$FEATURE_FLAGS"|"$FEATURE_EXPERIMENTS") drop="$drop$OPT_DISABLE_FLAGS"$'\n' ;;
    esac
  done
  [ -n "$drop" ] || return 0
  grep -vxF -f <(printf '%s' "$drop" | sed 's/^/    /;s/$/,/') "$POSTHOG_TS" >"$POSTHOG_TS.new" || true
  mv "$POSTHOG_TS.new" "$POSTHOG_TS"
}

web_analytics_files() {
  local t="$tpl/../$ANALYTICS_TEMPLATE_DIR"
  [ -d "$t" ] || die "I cannot find the analytics template at $t" "$EXIT_FAILED"
  cp -R "$t/." .
  # only what came from the template: the project's other files keep their modes
  (cd "$t" && find . ! -name .) | while IFS= read -r n; do [ -w "$n" ] || chmod u+w "$n"; done
  apply_analytics_features
  wire_edit "$SRC_MAIN_TS" 's/(import App from [^\n]*\n)/$1import { startAnalytics } from \x27.\/analytics\/posthog\x27\n/; s/(app\.mount)/startAnalytics()\n\n$1/' "startAnalytics()"
  wire_edit "$SRC_APP_VUE" 's/<script setup lang="ts"><\/script>/<script setup lang="ts">\nimport ConsentBanner from \x27.\/components\/ui\/ConsentBanner.vue\x27\n<\/script>/; s/<\/template>/  <ConsentBanner \/>\n<\/template>/' "<ConsentBanner />"
  grep -qF "import ConsentBanner" "$SRC_APP_VUE" || die "I could not wire analytics into $SRC_APP_VUE: the generator wrote a layout the kit does not know. The folder is still there: $target" "$EXIT_FAILED"
  add_ignore .gitignore "# Local secrets, such as the PostHog key (agent-kit)" "$ENV_FILE"
  printf '%s=%s\n%s=%s\n' "$ENV_KEY_NAME" "$posthog_key" "$ENV_CLIENT_NAME" "$ENV_CLIENT_VALUE" >"$ENV_FILE"
  add_posthog_dependency
}

# mono_analytics_files: the analytics files go into the web part; the event names go into contracts/
mono_analytics_files() {
  local web_abs="$target/$web_part"
  (cd "$web_abs" && web_analytics_files)
  mv "$web_abs/$CONTRACTS_DIR/events.json" "$CONTRACTS_DIR/events.json"
  rmdir "$web_abs/$CONTRACTS_DIR"
}

step_kit_files() {
  if st_has kit-files; then return 0; fi
  new_profiles
  say "Adding the kit's files."
  if [ ! -d .git ]; then git init -q -b main; fi
  merge_gitignore
  copy_scripts
  copy_code_checks
  if formats "$target"; then touch "$FORMAT_IGNORE"; ignore_copies "$FORMAT_IGNORE"; fi
  if [ "$mono" = 1 ]; then mono_files; fi
  write_choice_adrs
  if [ "$web_analytics" = 1 ]; then
    if [ "$mono" = 1 ]; then mono_analytics_files; else web_analytics_files; fi
  fi
  # kept for the hand-over, which a rerun prints without coming here again
  st_update '.unrun_says = $t' --arg t "$(scripts_rel=scripts; code_checks_unrun_say)"
  write_agent_kit_json
  write_agents_md
  printf '@AGENTS.md\n' >CLAUDE.md
  if [ "$web_install" = 1 ]; then write_mcp_json; fi
  if [ "$A_design" = "$ANSWER_YES" ]; then mkdir -p docs/design; touch docs/design/.gitkeep; fi
  write_readme
  finish kit-files
}

# ---- install, check, commit ------------------------------------------------------------------------------------------------
step_install() {
  if [ "$web_install" != 1 ] || st_has install; then return 0; fi
  say "Installing the browser package and downloading a browser, with $A_package_manager."
  case "$A_package_manager" in
    pnpm)
      pnpm add -D --save-exact @playwright/mcp@latest "$PNPM_LENIENT_BUILDS" || die "installing @playwright/mcp failed. The folder is still there: $target" "$EXIT_FAILED"
      pnpm exec playwright-mcp install-browser chromium || die "downloading the browser failed. The folder is still there: $target" "$EXIT_FAILED" ;;
    npm)
      npm install --save-dev --save-exact @playwright/mcp@latest || die "installing @playwright/mcp failed. The folder is still there: $target" "$EXIT_FAILED"
      npx playwright-mcp install-browser chromium || die "downloading the browser failed. The folder is still there: $target" "$EXIT_FAILED" ;;
  esac
  finish install
}

step_mutation_tool() {
  if [ "$A_mutation" = "$MUTATION_OFF" ] || st_has mutation-tool; then return 0; fi
  say "Installing the mutation testing tool. Its output follows."
  sh -c "$mutation_install" || die "installing the mutation testing tool failed. The folder is still there: $target" "$EXIT_FAILED"
  finish mutation-tool
}

run_stack_checks() {
  local p
  if [ "$mono" != 1 ]; then sh -c "$A_check"; return; fi
  for p in $part_list; do
    say "Part $p:"
    (cd "$target/$(part_path "$p")" && sh -c "$(part_field "$p" check)") || return 1
  done
}

step_stack_check() {
  if st_has stack-check; then return 0; fi
  say "Running the app's own check. Its output follows."
  if ! run_stack_checks; then
    say "The app's own check failed, so nothing is committed. The folder is still there: $target" >&2
    exit "$EXIT_FAILED"
  fi
  finish stack-check
}

# Appends a line for any committed top-level name the README does not mention yet, so the README stays complete.
readme_complete() {
  local n
  git ls-files | cut -d/ -f1 | LC_ALL=C sort -u | while IFS= read -r n; do
    if ! grep -qE "\`$(printf '%s' "$n" | sed 's/[][\.*^$+?(){}|/]/\\&/g')(/[^\`]*)?\`" README.md; then
      printf -- '- `%s`: Made while the project was set up. Not described yet.\n' "$n" >>README.md
    fi
  done
}

# write_baselines SCRIPTS_DIR SETTINGS: record today's cases, once the dependencies are installed. SETTINGS is the adapter
# when it is not agent-kit.json. A baseline that exists stays. A check that cannot run stops the run.
write_baselines() {
  local dir="${2%/*}" name file
  [ -n "$2" ] || dir="."
  if [ ! -f "$dir/$STRUCTURE_BASELINE" ]; then
    say "Recording today's cases of the folder structure check."
    # findings no baseline may hold are printed, and the check reports them again
    record_cases "$STRUCTURE_NAME" "$dir/$STRUCTURE_BASELINE" bash "$1/$STRUCTURE_DIR/$STRUCTURE_SCRIPT" ${2:+--config "$2"} "$UPDATE_BASELINE"
  fi
  for name in "$LITERALS_CHECK" "$VUE_CHECK"; do
    file="$dir/$(baseline_of "$name")"
    if [ -f "$file" ] || ! wired_sh makes "${2:-$ADAPTER_FILE}" . "$name" ""; then continue; fi
    say "Recording today's cases of the $name check."
    record_cases "$name" "$file" node "$1/$LINT_DIR/$LINT_SCRIPT" "$name" . --baseline "$file" "$UPDATE_BASELINE"
  done
}
# record_cases NAME BASELINE COMMAND...: one check writes its BASELINE
record_cases() {
  local name="$1" file="$2" ran=0
  shift "$ARGS_BEFORE_COMMAND"
  # a link that appeared during the run would take the write out of the project
  if [ "$mode" = "$MODE_ADAPT" ] && [ -L "$file" ]; then adapt_stop "${file#./} is a symbolic link now, so the $name check does not write it."; fi
  check_run . "$@" || ran=$?
  if [ "$mode" = "$MODE_ADAPT" ] && [ -f "$file" ]; then adapt_note "$target/${file#./}"; fi
  [ "$ran" = "$CHECK_RAN" ] || check_stops "$name"
  [ -z "$check_out" ] || say "$check_out"
}

step_commit() {
  local subject
  if st_has commit; then return 0; fi
  if git rev-parse -q --verify HEAD >/dev/null 2>&1; then finish commit; return 0; fi
  say "Making the first commit on main."
  git add -A
  write_baselines scripts ""
  git add -A
  readme_complete
  git add README.md
  subject="chore: start the project from the kit's template"
  git commit -q -m "$subject" -m "The app and its test come from the stack's generator. The kit added AGENTS.md, agent-kit.json and the scripts the delivery flow uses."
  finish commit
}

step_dev_branch() {
  if st_has dev-branch; then return 0; fi
  if ! git rev-parse -q --verify refs/heads/develop >/dev/null 2>&1; then git branch develop; fi
  git checkout -q develop
  say "Created the branch develop. The folder stays on it."
  finish dev-branch
}

step_check_commit() {
  local rc=0
  if st_has check-commit; then return 0; fi
  say "Checking the first commit with the project's full check."
  env -u AGENT_KIT_PROJECT "$kit_bin/checks/check-commit" HEAD || rc=$?
  if [ "$rc" != 0 ]; then
    st_update '.failure = $f' --arg f "check-commit failed (exit $rc) on $(git rev-parse --short HEAD). The project's full check did not pass."
    say "The full check failed on the first commit. Nothing is uploaded. The folder is still there: $target" >&2
    exit "$EXIT_FAILED"
  fi
  st_update 'del(.failure)'
  finish check-commit
}

# install_commit_hook: the kit's commit-msg and pre-push hooks in this repo (kit-bin/checks/commit-hooks). Never fatal: a repo whose hooks a
# hook manager runs, or that has its own commit-msg hook, gets the line to add instead.
install_commit_hook() {
  local out link
  if [ "$mode" = "$MODE_ADAPT" ]; then
    link="$(hook_link)"
    if [ -n "$link" ]; then
      say "The commit message hook is not installed: $link is a symbolic link, and installing would write through it."
      return 0
    fi
  fi
  out="$("$kit_bin/checks/commit-hooks" repo . 2>&1)" || say "The commit message hook is not installed. $out"
  case "$out" in *"now has"*) say "Installed the commit message hook: git now refuses a message that is not Conventional Commits, and a push of a new branch not named <type>/<id>-<slug>." ;; esac
}

# hook_link: the first link among the hooks folder and the files the hooks installer writes there. With core.hooksPath set
# the installer writes nothing, so there is none.
hook_link() {
  local hooks name at
  [ -z "$(git config --get core.hooksPath || true)" ] || return 0
  hooks="$(git rev-parse --git-path hooks)"
  for name in "" $HOOK_FILES; do
    at="$hooks${name:+/$name}"
    if [ -L "$at" ]; then printf '%s' "$at"; return 0; fi
  done
}

# ---- outward actions ------------------------------------------------------------------------------------------------------
require_local_done() {
  local s
  for s in target generator answers kit-files stack-check commit dev-branch check-commit; do
    if ! st_has "$s"; then die "the local steps are not finished: the step '$s' is missing. Run again with --yes first, then repeat this."; fi
  done
}

step_remote() {
  local url
  if st_has pushed; then say "The code is already uploaded."; step_protect; return 0; fi
  if ! st_has remote-created && [ "$A_code_host" != "$HOST_GIT" ] && url="$(git remote get-url origin 2>/dev/null)" && [ -n "$url" ]; then
    say "The remote repository already exists, so I will not create it again: $url"
    st_update '.remote_url = $u' --arg u "$url"
    finish remote-created
  elif ! st_has remote-created; then
    say "Creating the remote repository."
    if ! env -u AGENT_KIT_PROJECT bash scripts/code-host.sh create "$A_name" "$A_account" "$A_visibility"; then
      say "The remote repository was not created. Nothing was uploaded." >&2
      exit "$EXIT_FAILED"
    fi
    url="$(git remote get-url origin 2>/dev/null || true)"
    if [ -z "$url" ]; then
      say "This code host has no remote repository to create, so nothing was uploaded. Nothing was protected: plain git has no branch protection."
      return 0
    fi
    st_update '.remote_url = $u' --arg u "$url"
    finish remote-created
  else
    url="$(st_get remote_url)"
    if ! git remote get-url origin >/dev/null 2>&1; then git remote add origin "$url"; fi
  fi
  say "Uploading main and develop to $url"
  if ! git push -u origin main develop; then
    git remote remove origin
    say "The upload failed. The repository exists at $url and stays there. I removed the link to it from this folder." >&2
    say "Run the same command again to retry. It will not create the repository twice." >&2
    exit "$EXIT_FAILED"
  fi
  finish pushed
  step_protect
}

# step_protect: protect main and develop on the code host (scripts/code-host.sh protect). A failure exits 1 and leaves the
# repository and the upload as they are; a rerun comes back here.
step_protect() {
  if st_has protected; then say "Main and develop are already protected."; return 0; fi
  say "Protecting $PROTECTED_BRANCHES: no force push and no deletion."
  # shellcheck disable=SC2086  # PROTECTED_BRANCHES is a fixed list of branch names
  if ! env -u AGENT_KIT_PROJECT bash scripts/code-host.sh protect $PROTECTED_BRANCHES; then
    say "The upload worked, but protecting main and develop failed. The repository and both branches stay on the remote. Run the same command again to retry only the protection." >&2
    exit "$EXIT_FAILED"
  fi
  finish protected
  say "Main and develop are protected on the $A_code_host host: no force push and no deletion."
}

step_tracker_setup() {
  if st_has tracker-setup; then say "The tracker setup already ran."; return 0; fi
  if [ "$A_tracker" != "$TRACKER_GITHUB" ]; then say "The $A_tracker tracker needs no setup."; return 0; fi
  say "Running the tracker's one-time setup."
  if ! env -u AGENT_KIT_PROJECT bash scripts/tracker.sh setup-labels; then
    say "The tracker setup failed. Run the same command again to retry." >&2
    exit "$EXIT_FAILED"
  fi
  finish tracker-setup
}

# ---- adapt mode -----------------------------------------------------------------------------------------------------------
# The kit's files go into a repository that already exists. Nothing is deleted or overwritten but the keys of agent-kit.json
# the answers cover, the marked section of the instructions file, and lines added to the ignore file. Each file is first built
# as a candidate in a temporary folder, so the script knows before it touches the project whether anything would change.
KIT_BRANCH="kit-setup"
cand=""
pipe_dir=""
# for the exit trap: the run reached its end, a refusal has said how to start over, the failed step is the tool's install
adapt_ok="" adapt_told="" adapt_installing=""
csrc=""   # where the candidates read the project's own files from: empty means the working tree
KIT_SUBJECT="chore: add the kit's files (agent-kit.json, scripts and the Task tracking section)"
# The subject before the kit took up Conventional Commits: a run killed right after its commit may have left it.
KIT_SUBJECT_OLD="Add the kit's files: agent-kit.json, scripts and the Task tracking section"
ak_rel="" scripts_rel="" instr_rel="" ign_abs=""

# exclude_file: git's own ignore file of the project, which no commit holds
exclude_file() {
  local ex
  ex="$(cd "$target" && git rev-parse --git-path info/exclude)"
  case "$ex" in /*) printf '%s' "$ex" ;; *) printf '%s' "$target/$ex" ;; esac
}

adapt_layout() {
  lp=""; ak_rel="agent-kit.json"; scripts_rel="scripts"; ign_abs="$target/.gitignore"
  sizes_text="$(jq -r '.sizes | to_entries | map("`\(.key)` is \(.value)") | join(", ") | if . == "" then "none" else . end' "$answers")"
  if [ "$A_layout" = "$LAYOUT_PRIVATE" ]; then
    lp="private/"; ak_rel=private/agent-kit.json; scripts_rel=private/scripts; instr_rel=CLAUDE.local.md
    ign_abs="$(exclude_file)"
  elif [ -f "$target/AGENTS.md" ]; then instr_rel=AGENTS.md
  elif [ -f "$target/CLAUDE.md" ]; then instr_rel=CLAUDE.md
  else instr_rel=AGENTS.md
  fi
}

# private_needs_main: the calls of a private layout find private/ beside the common git folder, from any linked worktree
private_needs_main() {
  local common main
  common="$(git -C "$target" rev-parse --path-format=absolute --git-common-dir)"
  [ "$(phys "$common/..")" != "$(phys "$target")" ] || return 0
  main="$(git -C "$target" worktree list --porcelain | sed -n '1s/^worktree //p')"
  if [ "$(phys "$main")" != "$(phys "$target")" ]; then
    die "$target is a linked worktree, and the private layout keeps its files in the main one only. Run this in $main instead. Nothing was written."
  fi
  die "the git folder of $target lies outside it, and the private layout's calls look for private/ beside that folder. Choose the committed layout. Nothing was written."
}

adapt_check_target() {
  local top d found=""
  [ -d "$target" ] || die "the folder $target does not exist. Adapt mode works in a project that already exists."
  if top="$(git -C "$target" rev-parse --show-toplevel 2>/dev/null)"; then
    [ "$top" = "$(phys "$target")" ] || die "$target is inside the git repository $top, not at its top. Give $top as the target."
    if [ "$A_layout" = "$LAYOUT_PRIVATE" ]; then private_needs_main; fi
    return 0
  fi
  for d in "$target"/*/; do
    [ -e "${d}.git" ] || continue
    d="${d%/}"; found="${found:+$found, }$(basename "$d")"
  done
  if [ -n "$found" ]; then
    die "$target is not a git repository. Adapt mode needs one and never runs git init. It found these repositories one level down: $found. Run it in one of them."
  fi
  die "$target is not a git repository. Adapt mode needs one and never runs git init. Run git init there and make a first commit, then run this again."
}

# adapt_wants_children SETTINGS: whether an adapter that lacks tracker.children may gain it. A project's own script may
# lack the command, and then the key would stop its ship runs.
adapt_wants_children() {
  local script="${csrc:-$target}/$scripts_rel/tracker.sh"
  if [ -n "$tracker_name" ]; then return 0; fi
  if [ -f "$script" ]; then grep -qE "$CHILDREN_ARM_RE" "$script" || grep -qF "$LANIFY_LAUNCHER_MARK" "$script"; return; fi
  [ ! -f "$1" ]
}

# adapt_ak_candidate: the new agent-kit.json. An existing one keeps every key the answers do not cover.
adapt_ak_candidate() {
  local src="${csrc:-$target}/$ak_rel" ex='{}' agent=null children=false
  if [ -f "$src" ]; then
    ex="$(jq -c 'if type == "object" then . else error("not an object") end' "$src" 2>/dev/null)" ||
      die "$ak_rel is not one JSON object, so I cannot change it. Fix it or move it away, then run this again."
  fi
  if [ -n "$tracker_name" ]; then agent="$(agent_tracker_json)"; fi
  adapt_profiles "$src"
  if adapt_wants_children "$src"; then children=true; fi
  jq -n --argjson children "$children" --argjson ex "$ex" --slurpfile t "$tpl/agent-kit.json" --slurpfile a "$answers" --arg lp "$lp" --argjson agent "$agent" \
    --argjson prof "$profiles_json" --arg chk "$(adapt_check)" \
    --arg tn "$tracker_text" --argjson mutation "$(mutation_json)" --arg migrate "$(jq -r '.migrate_old_keys // ""' "$answers")" --arg since "$(date -u "$UTC_STAMP")" \
    --arg own "$own_machine" --arg da "$dev_address" --arg pa "$prod_address" --arg tk "$adapt_tag_kind" --arg tkt "$(jq -r '.tag_format_text // ""' "$answers")" --arg tkown "$TAG_FORMAT_OWN" \
    --arg dd "$(own_cmd deploy "$ENV_DEV")" --arg pd "$(own_cmd deploy "$ENV_PROD")" \
    --arg sd "$(own_cmd smoke "$ENV_DEV")" --arg sp "$(own_cmd smoke "$ENV_PROD")" \
    --arg tkey "$tracker_project" --arg tmcp "$tracker_mcp_server" --arg am "$auto_merge" --arg amon "$AUTO_MERGE_ON" --arg amoff "$AUTO_MERGE_OFF" --argjson amkey "$AUTO_MERGE_JSON" \
    --arg fd "$feature_docs" --argjson fda "$(jq -c '.feature_docs_approvers // null' "$answers")" \
    --arg fdp "$FEATURE_DOCS_PRIVATE" --arg fds "$FEATURE_DOCS_SHARED" \
    --arg sw "$(write_switch)" --arg lead "$SCRIPT_LEAD_RE" \
    "$WRITE_SWITCH_JQ"'
    $t[0] as $t | $a[0] as $an
    | def pfx: if type != "string" then .
        elif test("^" + $lead + "scripts/") then sub("^(?<a>" + $lead + ")scripts/"; .a + $lp + "scripts/")
        else . end;
      ($an.moments | map_values(pfx)) as $mo |
      def pick($new; $old; $ph): if ($new == "" or $new == $ph) then ($old // $ph) else $new end;
      def pickown($new; $old; $ph; $cmd): if $own != "1" then pick($new; $old; $ph)
        elif ($new == "" or $new == $ph) then (if ($old == null or $old == $ph or $old == "") then $cmd else $old end) else $new end;
      ($t.tracker | del(.moments, .sizes)
        | (if $agent != null then del(.show, .new, .create_slice, .file_bug, .size, .children) + $agent else . end)
        | (if $children then . else del(.children) end)
        | map_values(pfx)
        | .name = $tn | .writes = $an.writes | .moments = $mo
        | (if ($an.sizes | length) > 0 then .sizes = $an.sizes else . end)) as $dt
    | $ex
    | .check = $chk
    | reduce ($prof | to_entries[]) as $e (.; if $e.key == "" then .layout.profile = $e.value else .parts[$e.key].profile = $e.value end)
    | .test_paths = $an.test_paths | .runtime_paths = $an.runtime_paths
    | .environments = (.environments // $t.environments)
    | .environments.dev.branch = $an.dev_branch | .environments.prod.branch = $an.prod_branch
    | .environments.dev.deploy = pickown($an.dev_deploy; .environments.dev.deploy; $t.environments.dev.deploy; $dd)
    | .environments.prod.deploy = pickown($an.prod_deploy; .environments.prod.deploy; $t.environments.prod.deploy; $pd)
    | (if $da != "" then .environments.dev.address = $da else . end) | (if $pa != "" then .environments.prod.address = $pa else . end)
    | (if $own == "1" then .name //= $an.name else . end)
    | .preview = pick($an.preview; .preview; $t.preview)
    | .preview_stop = pick($an.preview_stop; .preview_stop; $t.preview_stop)
    | .smoke = pickown($an.smoke; .smoke; $t.smoke; $sd)
    | .smoke_prod = pickown($an.smoke_prod; .smoke_prod; $t.smoke_prod; $sp)
    | .e2e = pick($an.e2e; .e2e; $t.e2e)
    | .tracker = (if (.tracker | type) == "object" then (.tracker as $e | $e + ((if ($an.sizes | length) > 0 then $dt else ($dt | del(.size)) end) | with_entries(select(.key as $k | $e | has($k) | not)))) else $dt end)
    | .tracker.name = $tn | .tracker.writes = $an.writes | .tracker.moments = $mo
    | (if $tkey != "" then .tracker.project = $tkey else . end)
    | (if $tmcp != "" then .tracker.mcp_server = $tmcp else . end)
    | (if ($an.sizes | length) > 0 then .tracker.sizes = $an.sizes else . end)
    | (if $migrate == "yes" then .tracker |= del(.set_status, .release_items) else . end)
    | .mutation = $mutation
    | .tag_format = $tk
    | (if $tk == $tkown then .tag_format_text = $tkt else . end)
    | .commits_since //= $since
    | .land //= ($t.land | pfx)
    | .risk_paths //= [] | .critical_modules //= []
    | .code_host //= ($t.code_host | map_values(pfx))
    | (if $am == $amoff then .auto_merge = false elif $am == $amon and (.auto_merge | type) != "object" then .auto_merge = $amkey else . end)
    | (if (($fd | type) == "string" and $fd != "") then .feature_docs = $fd else . end)
    | (if $fda != null then .feature_docs_approvers = $fda else . end)
    | (if $fd == $fdp and $ex.feature_docs == $fds then del(.feature_docs_approvers) else . end)
    | switched($sw)' >"$cand/ak"
}

# adapt_check: the check of an existing project: the answers' command behind the calls it does not make yet
adapt_check() {
  local own settings="" calls=() n made
  own="$(jq -r .check "$answers")"
  # read by the project checks' own rules: a mention is not a call
  mkdir -p "$cand/own"; made="$cand/own/$ADAPTER_FILE"
  jq -n --arg c "$own" '{check: $c}' >"$made"
  if [ "$A_layout" = "$LAYOUT_PRIVATE" ]; then settings="$ak_rel"; fi
  wired_sh makes "$made" "$target" "$STRUCTURE_KIND" "$scripts_rel/$STRUCTURE_DIR/$STRUCTURE_SCRIPT" ||
    calls+=("$(structure_call "$scripts_rel" "$settings")")
  for n in $(code_checks); do
    if wired_sh makes "$made" "$target" "$n" "$scripts_rel/$LINT_DIR/$LINT_SCRIPT"; then continue; fi
    calls+=("$(code_check_call "$scripts_rel" "$n" "${settings:+$lp$(baseline_of "$n")}")")
  done
  if [ "${#calls[@]}" -eq 0 ]; then printf '%s' "$own"; return; fi
  join_and "${calls[@]}" "$(wrapped "$own")"
}

# adapt_instr_candidate: the instructions file with the Task tracking section, new or replaced between its markers.
adapt_instr_candidate() {
  local file="${csrc:-$target}/$instr_rel" starts ends unfilled
  c="$(awk '/^## Task tracking$/ { f = 1; print; next } f && /^## / { exit } f { print }' "$tpl/AGENTS.md")"
  [ -n "$c" ] || die "the kit's template AGENTS.md has no Task tracking section. The kit's template and scaffold.sh are out of step." "$EXIT_FAILED"
  rep_tracking
  unfilled="$(printf '%s\n' "$c" | grep -oE '<[A-Za-z][^<>]*>' | grep -vxE '<(N|slug|branch|dev branch|type|id)>' || true)"
  [ -z "$unfilled" ] || die "the template's Task tracking section has a slot this script does not fill: $(printf '%s' "$unfilled" | head -1). The kit's template and scaffold.sh are out of step." "$EXIT_FAILED"
  expand_markers
  { printf '%s\n' "$START_MARK"; printf '%s\n' "$out"; printf '%s\n' "$END_MARK"; } >"$cand/block"
  rm -f "$cand/claude"
  if [ ! -f "$file" ]; then
    cp "$cand/block" "$cand/instr"
    if [ "$instr_rel" = "$AGENTS_MD" ] && [ ! -e "${csrc:-$target}/CLAUDE.md" ]; then printf '@AGENTS.md\n' >"$cand/claude"; fi
    return 0
  fi
  starts="$(grep -cxF -- "$START_MARK" "$file" || true)"; ends="$(grep -cxF -- "$END_MARK" "$file" || true)"
  if [ "$starts" = 0 ] && [ "$ends" = 0 ]; then
    {
      cat "$file"
      if [ -s "$file" ]; then
        if [ -n "$(tail -c1 "$file")" ]; then printf '\n'; fi
        printf '\n'
      fi
      cat "$cand/block"
    } >"$cand/instr"
  elif [ "$starts" = 1 ] && [ "$ends" = 1 ] && awk -v s="$START_MARK" -v e="$END_MARK" '$0 == s { a = NR } $0 == e { b = NR } END { exit !(a && b && a < b) }' "$file"; then
    awk -v bf="$cand/block" -v s="$START_MARK" -v e="$END_MARK" '
      $0 == s { while ((getline l < bf) > 0) print l; skip = 1; next }
      skip { if ($0 == e) skip = 0; next }
      { print }' "$file" >"$cand/instr"
  else
    die "$instr_rel has the Task tracking marker lines in a way I cannot replace: it needs exactly one start line before exactly one end line. Fix or remove them, then run this again."
  fi
}

adapt_candidates() {
  local ign
  [ -n "$cand" ] || cand="$(mktemp -d "${TMPDIR:-/tmp}/scaffold.XXXXXX")"
  code_checks_of "$target"
  probe_code_checks "$target"
  adapt_ak_candidate
  adapt_instr_candidate
  ign="$ign_abs"; if [ -n "$csrc" ]; then ign="$csrc/.gitignore"; fi
  if [ -f "$ign" ]; then cp "$ign" "$cand/ign"; else : >"$cand/ign"; fi
  merge_ignore "$cand/ign"
  rm -f "$cand/format"
  if [ "$A_layout" = "$LAYOUT_COMMITTED" ] && formats "${csrc:-$target}"; then
    if [ -f "${csrc:-$target}/$FORMAT_IGNORE" ]; then cp "${csrc:-$target}/$FORMAT_IGNORE" "$cand/format"; else : >"$cand/format"; fi
    ignore_copies "$cand/format"
  fi
  if [ "$A_layout" = "$LAYOUT_PRIVATE" ]; then add_ignore "$cand/ign" "# Claude's local instructions (agent-kit)" "CLAUDE.local.md"; fi
}

# adapt_folder NAME: a whole folder of the templates, one line per file
adapt_folder() {
  local f
  (cd "$tpl" && find "$1" -type f | LC_ALL=C sort) | while IFS= read -r f; do printf '%s %s\n' "$scripts_rel/$f" "$tpl/$f"; done
}

adapt_scripts() {   # PATH SOURCE, one line per file the kit would copy; PATH is relative to the project
  local n
  printf '%s %s\n' "$scripts_rel/land.sh" "$tpl/land.sh"
  if [ -n "$tracker_adapter" ]; then printf '%s %s\n' "$scripts_rel/tracker.sh" "$tpl/$tracker_template"; fi
  printf '%s %s\n' "$scripts_rel/code-host.sh" "$tpl/code-hosts/$A_code_host.sh"
  adapt_folder "$STRUCTURE_DIR"
  if lint_applies; then adapt_folder "$LINT_DIR"; fi
  if [ "$own_machine" = 1 ]; then
    for n in $PIPELINE_SCRIPTS; do printf '%s %s\n' "$scripts_rel/$n" "$tpl/$n"; done
    # the pipeline file sits at the project root, so the private layout (which commits nothing) leaves it out
    if [ "$A_layout" = "$LAYOUT_COMMITTED" ] && [ -n "$(pipeline_file_rel)" ]; then
      render_pipeline "$pipe_dir/pipeline-file" "$A_dev_branch" "$A_prod_branch" "$adapt_tag_kind" "$(adapt_installs "$target")"
      printf '%s %s\n' "$(pipeline_file_rel)" "$pipe_dir/pipeline-file"
    fi
  fi
}

adapt_differs() { if [ -f "$2" ]; then ! cmp -s "$1" "$2"; else [ -s "$1" ]; fi; }   # adapt_differs CANDIDATE DEST
# Nothing the run wrote is ever removed or restored. What it wrote is kept in one record, path and hash: to print it when a
# step fails, and to see on the next run that the files are as this one left them. In the committed layout `tree` also holds
# every uncommitted path as the run left it.
# adapt_note DEST: the run wrote DEST
adapt_note() {
  local rel="${1#"$target"/}"
  st_update '.written[$p] = $h' --arg p "$rel" --arg h "$(adapt_hash "$1")"
  adapt_bless "$rel"
}
# adapt_line_path LINE: the path of a line of adapt_tree
adapt_line_path() { local p="${1:$PORCELAIN_PATH_START}"; printf '%s' "${p% *}"; }
# adapt_bless PATH: the uncommitted state of PATH, and of no other path, is what the run left
adapt_bless() {
  local line others=""
  [ -n "$(st_get tree)" ] || return 0
  local path
  while IFS= read -r line; do
    path="${line:$PORCELAIN_PATH_START}"   # adapt_line_path, without a shell for every line
    [ "${path% *}" = "$1" ] || others="$others$line"$'\n'
  done <<<"$(st_get tree)"
  st_update '.tree = $t' --arg t "$others$(adapt_tree "$1")"
}
# adapt_write SOURCE DEST
adapt_write() {
  mkdir -p "$(dirname "$2")"
  cp "$1" "$2" || adapt_stop "I could not write ${2#"$target"/}."
  adapt_note "$2"
  # after the note: a run cut here has recorded the file
  writable "$2" || adapt_stop "I could not make ${2#"$target"/} writable."
}
adapt_put() { if adapt_differs "$1" "$2"; then adapt_write "$1" "$2"; fi; }
adapt_written() { jq -r '.written // {} | keys[]' "$STATE"; }
# adapt_written_changed: the recorded paths that no longer hold what the run wrote
adapt_written_changed() {
  jq -r '.written // {} | to_entries[] | [.key, .value] | @tsv' "$STATE" |
    perl -e "$ADAPT_HASH_PL$ADAPT_CHANGED_PL" "$target"
}
# adapt_tree_changed: the paths whose uncommitted state is not the one the run recorded
adapt_tree_changed() {
  local line
  comm "$COMM_NOT_IN_BOTH" <(st_get tree | grep . | LC_ALL=C sort) <(adapt_tree | LC_ALL=C sort) | while IFS= read -r line; do
    adapt_line_path "${line#$'\t'}"
    printf '\n'
  done | LC_ALL=C sort -u
}
# adapt_start_over: the way out of a run that will not go on. A file that was there before the run keeps the owner's lines.
adapt_start_over() {
  local back="" wrote
  wrote="$(adapt_written | sed 's/^/  - /')"
  if [ -n "$(st_get branch)" ]; then
    back="go back with git checkout $(printf '%q' "$(st_get orig)"), delete the branch with git branch -D $KIT_BRANCH (only when it holds nothing you need), "
  fi
  printf 'I changed nothing, and I will not touch your files or the branch. To go on, put your own work somewhere safe, then either undo the changes named above or start over by hand: delete the files the run created and take out of the others only what it added, %sdelete %s and %s, and run this again.' "$back" "$state_project" "$stored_answers"
  if [ -n "$wrote" ]; then printf ' The run wrote:\n%s' "$wrote"; fi
}
# adapt_refuse PATHS: the rerun or the commit will not build on paths it cannot place
adapt_refuse() {
  local kind=""
  if [ "$A_layout" = "$LAYOUT_COMMITTED" ]; then kind="uncommitted "; fi
  adapt_told=1
  die "a run of this script stopped partway, and these ${kind}paths are not as it left them:
$(sed 's/^/  - /' <<<"$1")
$(adapt_start_over)" "$EXIT_REFUSAL"
}
# adapt_expect: before the run stages anything on its branch, the work tree is as it left it
adapt_expect() {
  local changed
  [ -n "$(st_get branch)" ] || return 0
  changed="$(adapt_tree_changed)"
  [ -z "$changed" ] || adapt_refuse "$changed"
}
# adapt_wrote_anything: this run, or the one it resumes, has written into the project and has not finished
adapt_wrote_anything() {
  [ "$mode" = "$MODE_ADAPT" ] && [ -n "$STATE" ] && ! st_has commit && { [ -n "$(st_get branch)" ] || [ -n "$(adapt_written)" ]; }
}
# adapt_stop MESSAGE [INSTALLING]: a step failed. Nothing more is changed: no delete, no restore, no reset, no checkout.
# INSTALLING is 1 when the failed step is the mutation tool's install.
adapt_stop() {
  printf 'scaffold: %s\n' "$1" >&2
  adapt_installing="${2:-}"
  exit "$EXIT_FAILED"
}
adapt_stop_says() {
  local branch
  say ""
  say "Nothing was undone. This run wrote these files:"
  adapt_written | sed 's/^/  - /'
  if [ -n "$adapt_installing" ] || { [ "$A_mutation" != "$MUTATION_OFF" ] && st_has mutation-tool; }; then
    say "The mutation tool's install command may have changed more: git status shows it."
  fi
  branch="$(git symbolic-ref -q --short HEAD 2>/dev/null || git rev-parse --short HEAD 2>/dev/null || true)"
  if [ -z "$(st_get branch)" ]; then say "No branch was made: the project is on $branch, as before."
  else
    say "The project is on the branch $branch now; it was on $(st_get orig)."
    if adapt_own_commit; then say "The kit's files are committed on $KIT_BRANCH; the run stopped after that commit."; fi
  fi
  say "To go on, run the same command again. It picks up where it stopped while these files are as the run left them, and refuses otherwise, saying how to start over."
}
# adapt_exit: the one exit trap of adapt mode. A run that does not reach its end after its first write says what it wrote,
# once, unless a refusal has said how to start over. The exit code stays. bash 3.2 can report 0 for an unbound variable.
adapt_exit() {
  local rc=$?
  [ "$BASH_SUBSHELL" = 0 ] || return "$rc"
  set +e
  if [ -z "$adapt_ok" ]; then
    [ "$rc" != 0 ] || rc="$EXIT_FAILED"
    if [ -z "$adapt_told" ] && adapt_wrote_anything; then adapt_stop_says >&2; fi
  fi
  rm -rf "${cand:-}" "$pipe_dir" ${branch_tree:+"$branch_tree" "$branch_tree.index"}
  exit "$rc"
}
# adapt_done: the run reached its end
adapt_done() { adapt_ok=1; exit 0; }
# adapt_link REL: the first symbolic link on the way to REL, or REL itself. In the private layout private/ may be one.
adapt_link() {
  local rest="$1" at="" part
  while [ -n "$rest" ]; do
    part="${rest%%/*}"
    if [ "$rest" = "$part" ]; then rest=""; else rest="${rest#*/}"; fi
    at="${at:+$at/}$part"
    if [ "$A_layout" = "$LAYOUT_PRIVATE" ] && [ "$at/" = "$lp" ]; then continue; fi
    if [ -L "$target/$at" ]; then printf '%s' "$at"; return 0; fi
  done
}
# Every path adapt mode writes is named here, relative to the project, for the preflight and for a resumed run: the files of
# the kit-files step, the baselines the checks record, and the script's own files. A name made by mktemp needs no entry.
# adapt_files: the files of the kit-files step
adapt_files() {
  printf '%s\n' "$ak_rel" "$instr_rel" "$CLAUDE_MD" "${ign_abs#"$target"/}" "$FORMAT_IGNORE"
  adapt_scripts | cut -d' ' -f1
}
adapt_baseline_files() {
  local n
  printf '%s\n' "$lp$STRUCTURE_BASELINE"
  for n in $(code_checks); do printf '%s\n' "$lp$(baseline_of "$n")"; done
}
adapt_own_files() {
  local state="${state_project#"$target"/}"
  printf '%s\n' "$state" "$state$STATE_TMP_SUFFIX" "${stored_answers#"$target"/}"
}
# adapt_would_write REL: a run would write REL, one of adapt_files or of adapt_baseline_files
adapt_would_write() {
  case "$1" in
    "$ak_rel") adapt_differs "$cand/ak" "$target/$1" ;;
    "$instr_rel") adapt_differs "$cand/instr" "$target/$1" ;;
    "$CLAUDE_MD") [ -f "$cand/claude" ] ;;
    "${ign_abs#"$target"/}") adapt_differs "$cand/ign" "$ign_abs" ;;
    "$FORMAT_IGNORE") [ -f "$cand/format" ] && adapt_differs "$cand/format" "$target/$1" ;;
    *) [ ! -e "$target/$1" ] ;;
  esac
}
# adapt_destinations: the paths in the project that the run would write, and the ones it would commit even unchanged
adapt_destinations() {
  local rel
  printf '%s\n' "$ak_rel"
  adapt_baseline_files
  while IFS= read -r rel; do
    if [ "$rel" != "$ak_rel" ] && adapt_would_write "$rel"; then printf '%s\n' "$rel"; fi
  done < <(adapt_files)
}
# adapt_check_kind REL: refused when a file stands where a folder is needed, or anything but a file where a file is
adapt_check_kind() {
  local rest="$1" at="" part
  while [ "$rest" != "${rest#*/}" ]; do
    part="${rest%%/*}" rest="${rest#*/}"
    at="${at:+$at/}$part"
    [ ! -e "$target/$at" ] || [ -d "$target/$at" ] || die "$at is a file, and the run needs a folder there. Nothing was written. Move it away, then run this again."
  done
  [ ! -e "$target/$1" ] || [ -f "$target/$1" ] || die "$1 is not a file, and the run keeps a file there. Nothing was written. Move it away, then run this again."
}
# adapt_check_paths: refused before the first write: a link that would take a write elsewhere, and in the committed layout an
# ignore rule that would keep a file of the kit out of its commit
adapt_check_paths() {
  local rel link rule
  while IFS= read -r rel; do
    link="$(adapt_link "$rel")"
    if [ -n "$link" ]; then
      die "$link is a symbolic link, and the run would write through it. Nothing was written. Replace the link with a file or folder of the project, then run this again."
    fi
  done < <(adapt_destinations; adapt_own_files)
  # the kit's scripts too: one is copied only when nothing is there
  while IFS= read -r rel; do adapt_check_kind "$rel"; done < <(adapt_destinations; adapt_scripts | cut -d' ' -f1; adapt_own_files)
  [ "$A_layout" = "$LAYOUT_COMMITTED" ] || return 0
  adapt_check_exclude
  while IFS= read -r rel; do
    if git -C "$target" check-ignore -q -- "$rel" 2>/dev/null; then
      rule="$(git -C "$target" check-ignore -v -- "$rel")"
      die "git ignores $rel, which the kit would commit. The rule: ${rule%%$'\t'*}. Nothing was written. Change the rule, or choose the private layout, which commits nothing."
    fi
  done < <(adapt_destinations)
}
# adapt_check_exclude: the committed layout adds its line to git's exclude file, never through a link
adapt_check_exclude() {
  local ex at
  ex="$(exclude_file)"
  [ ! -e "$ex" ] || [ -f "$ex" ] || die "$ex is not a file, and the run keeps a file there. Nothing was written. Move it away, then run this again."
  if grep -qxF -- "$PRIVATE_IGNORE_LINE" "$ex" 2>/dev/null; then return 0; fi
  for at in "$(dirname "$ex")" "$ex"; do
    [ ! -L "$at" ] || die "$at is a symbolic link, and the run would write through it. Nothing was written. Replace the link with a file or folder of the repository, then run this again."
  done
}
# adapt_checks_record, adapt_checks_restore: which code checks apply, which were left out and why, for a later run
adapt_checks_record() {
  local name value record='{}'
  for name in $CHECK_STATE; do
    value="${!name:-}"
    record="$(jq -c --arg k "$name" --arg v "$value" '.[$k] = $v' <<<"$record")"
  done
  st_update '.checks = $c' --argjson c "$record"
}
adapt_checks_restore() {
  local name
  jq -e -s 'length == 1 and (.[0] | has("checks"))' "$STATE" >/dev/null || return 0
  for name in $CHECK_STATE; do printf -v "$name" '%s' "$(jq -r --arg k "$name" '.checks[$k]' "$STATE")"; done
}

adapt_changed() {   # true when a run would write anything
  local rel
  while IFS= read -r rel; do
    if adapt_would_write "$rel"; then return 0; fi
  done < <(adapt_files; adapt_baseline_files)
  return 1
}

# adapt_check_own: with no state file, what lies where the script keeps its own files is the owner's. A copy of the answers
# that are passed is no loss.
adapt_check_own() {
  local tmp="$state_project$STATE_TMP_SUFFIX" found=""
  if [ -e "$stored_answers" ] && ! [ "$answers" -ef "$stored_answers" ] && ! cmp -s "$answers" "$stored_answers"; then found="$stored_answers"; fi
  if [ -e "$tmp" ]; then found="$tmp"; fi
  [ -z "$found" ] || die "$found is there, and no run of this script left a state file, so it may be yours, and the run would overwrite it. Nothing was written. Move it away, then run this again."
}

adapt_preflight() {
  local dirty
  adapt_check_target
  if [ "$A_layout" = "$LAYOUT_COMMITTED" ]; then
    git -C "$target" rev-parse -q --verify HEAD >/dev/null 2>&1 ||
      die "this repository has no commit yet, and the committed layout makes its change on a branch cut from one. To go on, make a first commit, or choose the private layout, which commits nothing."
    dirty="$(git -C "$target" status --porcelain --untracked-files=all 2>&1 | head -"$DIRTY_PATHS_SHOWN")"
    [ -z "$dirty" ] || die "the working tree has uncommitted changes, and the kit's commit must hold only its own files. Commit or stash these, or choose the private layout, which commits nothing:
$dirty"
  fi
  # the checks' trial reads the adapter, so its kind is looked at first
  adapt_check_kind "$ak_rel"
  adapt_candidates
  adapt_check_paths
  if [ -z "$STATE" ]; then adapt_check_own; fi
  if [ "$A_layout" = "$LAYOUT_COMMITTED" ] && { adapt_changed || [ "$A_mutation" != "$MUTATION_OFF" ]; } &&
     git -C "$target" rev-parse -q --verify "refs/heads/$KIT_BRANCH" >/dev/null 2>&1; then
    die "the branch $KIT_BRANCH already exists. Merge or delete it, then run this again."
  fi
}

adapt_answers() {
  if [ "$A_layout" = "$LAYOUT_COMMITTED" ]; then adapt_exclude_private; fi
  if [ -z "$STATE" ]; then
    mkdir -p "$target/private"
    STATE="$state_project"
    jq -n --arg n "$A_name" --arg t "$target" --arg l "$A_layout" '{name: $n, target: $t, mode: "adapt", layout: $l, steps: []}' >"$STATE"
  fi
  if st_has answers; then return 0; fi
  store_answers
  finish answers
}

# The committed layout ignores private/ through the project's .gitignore, but only on kit-setup. The exclude file makes the
# script's own answers and state files ignored on the branch the person comes back to.
adapt_exclude_private() {
  local ex
  ex="$(exclude_file)"
  mkdir -p "$(dirname "$ex")"
  [ -e "$ex" ] || touch "$ex"
  add_ignore "$ex" "# The kit's private folder (agent-kit)" "$PRIVATE_IGNORE_LINE"
}

adapt_kit_files() {
  local n src orig
  if st_has kit-files; then return 0; fi
  adapt_candidates
  adapt_check_paths
  adapt_checks_record
  if [ "$A_layout" = "$LAYOUT_COMMITTED" ] && [ -z "$(st_get branch)" ] && { adapt_changed || [ "$A_mutation" != "$MUTATION_OFF" ]; }; then
    orig="$(git symbolic-ref -q --short HEAD 2>/dev/null || git rev-parse HEAD)"
    git checkout -q -b "$KIT_BRANCH" || die "I could not make the branch $KIT_BRANCH" "$EXIT_FAILED"
    st_update '.orig = $o | .branch = $b | .base = $s | .tree = ""' --arg o "$orig" --arg b "$KIT_BRANCH" --arg s "$(git rev-parse HEAD)"
    say "Made the branch $KIT_BRANCH from $orig."
  fi
  say "Adding the kit's files."
  if jq -e 'has("feature_docs_approvers")' "$target/$ak_rel" >/dev/null 2>&1 && ! jq -e 'has("feature_docs_approvers")' "$cand/ak" >/dev/null; then
    st_update '.approvers_removed = true'
  fi
  adapt_put "$cand/ak" "$target/$ak_rel"
  adapt_put "$cand/instr" "$target/$instr_rel"
  if [ -f "$cand/claude" ]; then adapt_put "$cand/claude" "$target/CLAUDE.md"; fi
  if [ -s "$cand/ign" ]; then adapt_put "$cand/ign" "$ign_abs"; fi
  if [ -f "$cand/format" ]; then adapt_put "$cand/format" "$target/$FORMAT_IGNORE"; fi
  mkdir -p "$target/$scripts_rel"
  while read -r n src; do
    if [ ! -e "$target/$n" ]; then
      adapt_write "$src" "$target/$n"
      case "$n" in *.sh) chmod "$MODE_EXECUTABLE" "$target/$n" ;; esac
    fi
  done < <(adapt_scripts)
  if [ -n "$(st_get branch)" ]; then
    st_update '.tree = $t' --arg t "$(adapt_tree)"
  fi
  finish kit-files
}

# adapt_hash FILE: the hash of the file's content
adapt_hash() { local out; out="$(shasum <"$1")" || out=""; printf '%s\n' "${out%% *}"; }
# The same hash for many files in one process: a shasum and a cut for each file took most of a run in a large work tree.
# content_hash returns "" for a file that cannot be read. Names arrive as they are, so nothing needs escaping.
# shellcheck disable=SC2016  # perl variables
readonly ADAPT_HASH_PL='
use strict;
use warnings;
use Digest::SHA;
sub content_hash {
  my ($path) = @_;
  open(my $handle, "<:raw", $path) or do { warn "scaffold: $path: $!\n"; return "" };
  return Digest::SHA->new->addfile($handle)->hexdigest;
}
'
# stdin: `path<TAB>hash` lines; prints each path under ARGV[0] that no longer holds that content
# shellcheck disable=SC2016  # perl variables
readonly ADAPT_CHANGED_PL='
my ($root) = @ARGV;
while (my $line = <STDIN>) {
  chomp $line;
  my ($path, $hash) = split(/\t+/, $line);
  my $full = "$root/$path";
  print "$path\n" if -l $full || !-f $full || content_hash($full) ne $hash;
}
'
# stdin: the NUL-ended entries of adapt_status; ARGV: the length of the status and where the path starts
# shellcheck disable=SC2016  # perl variables
readonly ADAPT_TREE_PL='
my ($status_length, $path_start) = @ARGV;
local $/ = "\0";
while (defined(my $entry = <STDIN>)) {
  chomp $entry;
  my $path = substr($entry, $path_start);
  my $hash = -f $path ? content_hash($path) : "-";
  print substr($entry, 0, $status_length), " $path $hash\n";
}
'

# adapt_in_base REL FILE: true when the kit-setup base commit holds REL with exactly FILE's content
adapt_in_base() { git cat-file -e "$(st_get base):$1" 2>/dev/null && cmp -s <(git show "$(st_get base):$1") "$2"; }

adapt_handover() {
  local n src k tv v ak="$target/$ak_rel" lines first ready="Done. "
  if [ -n "$(st_get unsolved)" ]; then ready=""; fi
  say ""
  if [ "$A_layout" = "$LAYOUT_PRIVATE" ]; then
    say "${ready}The kit's files are under private/, and CLAUDE.local.md holds the Task tracking section. Git ignores all of it, nothing is committed and no branch was made."
  elif [ -n "$(st_get branch)" ] && [ -n "$(st_get commit_sha)" ]; then
    say "${ready}The kit's files are in one commit ($(st_get commit_sha)) on the branch $KIT_BRANCH. Your branch $(st_get orig) is as it was."
    say "To use them, a person merges it, because it changes \`check\` in agent-kit.json. Review that commit, then run git merge $KIT_BRANCH, or open a change request from $KIT_BRANCH and merge that yourself. The hourly merge is not for this one."
  else
    say "The project already has the kit's files as the answers describe, so nothing changed and no commit was made."
  fi
  for k in preview preview_stop smoke smoke_prod e2e; do
    tv="$(jq -r --arg k "$k" '.[$k]' "$tpl/agent-kit.json")"; v="$(jq -r --arg k "$k" '.[$k] // ""' "$ak")"
    if [ "$v" = "$tv" ]; then say "  $k: not set. agent-kit.json still holds the template's placeholder, which exits 2."; fi
  done
  for k in dev prod; do
    tv="$(jq -r --arg k "$k" '.environments[$k].deploy' "$tpl/agent-kit.json")"; v="$(jq -r --arg k "$k" '.environments[$k].deploy // ""' "$ak")"
    if [ "$v" = "$tv" ]; then say "  environments.$k.deploy: not set. agent-kit.json still holds the template's placeholder, which exits 2."; fi
  done
  while read -r n src; do
    if [ -f "$target/$n" ] && ! cmp -s "$src" "$target/$n"; then
      lines="$(diff -u "$target/$n" "$src" | tail -n +"$DIFF_BODY_START" || true)"
      if [ "$(printf '%s\n' "$lines" | wc -l | tr -d ' ')" -le "$DIFF_SHOW_MAX_LINES" ]; then
        say "  $n is left alone: it exists and differs from the kit's current template. The template would change it like this:"
        say "$(printf '%s\n' "$lines" | sed 's/^/    /')"
      else
        first="$(printf '%s\n' "$lines" | grep '^-' | head -"$REMOVED_LINES_SHOWN" | sed 's/^/    /' || true)"
        say "  $n is left alone: it exists and differs from the kit's current template by $(printf '%s\n' "$lines" | grep -c '^+' || true) added and $(printf '%s\n' "$lines" | grep -c '^-' || true) removed lines.${first:+ The first of your lines it would remove:}"
        if [ -n "$first" ]; then say "$first"; fi
        say "    To see the whole change: diff -u $(printf '%q %q' "$target/$n" "$src")"
      fi
    fi
  done < <(adapt_scripts)
  if jq -e '.tracker | has("children") | not' "$ak" >/dev/null; then
    say "  tracker.children: left out, as $scripts_rel/tracker.sh may lack the command. By hand: copy the newer adapter from kit/templates/project/trackers/ over $scripts_rel/tracker.sh if you never edited yours, and add \"children\": \"$scripts_rel/tracker.sh children <N>\" to tracker in $ak_rel."
  fi
  profiles_says "$ak"
  code_checks_unrun_say "$target"
  feature_docs_says "$(jq -r '.feature_docs // ""' "$ak")" "$(jq 'if has("feature_docs_approvers") then 1 else 0 end' "$ak")" \
    "$(jq 'if .approvers_removed then 1 else 0 end' "$STATE")"
  auto_merge_says "$(auto_merge_on "$ak" && echo 1 || echo 0)" "$A_dev_branch" "$A_prod_branch"
  if [ -n "$tracker_adapter" ] && [ -f "$target/$scripts_rel/tracker.sh" ] && ! grep -qw move "$target/$scripts_rel/tracker.sh" &&
     jq -e '[.tracker.moments[]? | strings | select(test("tracker\\.sh move"))] | length > 0' "$ak" >/dev/null; then
    say "  $scripts_rel/tracker.sh has no move command, and the moments in agent-kit.json call \`$scripts_rel/tracker.sh move <N> <status>\`. Add that command, or change the moments."
  fi
  if [ "$A_layout" = "$LAYOUT_COMMITTED" ] && formats "$target"; then ignore_says; fi
  if [ -n "$(st_get unsolved)" ]; then unsolved_says; fi
}

adapt_doctor() {
  local o rc=0
  o="$(env -u AGENT_KIT_PROJECT "$kit_bin/doctor" --project "$target" 2>&1)" || rc=$?
  printf '%s\n' "$o" | grep -v '^  ok ' || true
  if [ "$rc" != 0 ]; then say "doctor reported a problem (exit $rc). The lines above say which."; fi
}

# adapt_status [PATH...]: git's status as NUL-ended entries "XY path", every untracked file among them whatever the project's
# settings say, and names as they are. A rename or a copy gives an entry for each of its two names.
adapt_status() {
  local entry old
  git --literal-pathspecs status --porcelain -z --untracked-files=all -- "$@" | while IFS= read -r -d '' entry; do
    printf '%s\0' "$entry"
    case "${entry:0:PORCELAIN_STATUS_LEN}" in *[RC]*) IFS= read -r -d '' old && printf '%s\0' "${entry:0:PORCELAIN_PATH_START}$old" ;; esac
  done
}
# adapt_tree [PATH...]: one line per uncommitted path of the working tree, with its status and a hash of its content.
adapt_tree() {
  adapt_status "$@" | perl -e "$ADAPT_HASH_PL$ADAPT_TREE_PL" "$PORCELAIN_STATUS_LEN" "$PORCELAIN_PATH_START"
}
# adapt_record_installed ENTRY...: the paths whose status is none of the ENTRYs taken before the mutation tool's install
adapt_record_installed() {
  local entry was found paths=()
  while IFS= read -r -d '' entry; do
    found=""
    for was in "$@"; do
      if [ "$was" = "$entry" ]; then found=1; break; fi
    done
    [ -n "$found" ] || paths+=("./${entry:$PORCELAIN_PATH_START}")
  done < <(adapt_status)
  st_update '.installed = $p' --argjson p "$(jq -cn '$ARGS.positional' --args ${paths[@]+"${paths[@]}"})"
}

# adapt_own_commit: true when kit-setup is exactly one commit above its recorded base and that commit has the subject the script
# gives its own commit. A run killed right after its commit leaves this state.
adapt_own_commit() {
  local base at
  base="$(st_get base)"; at="$(git rev-parse -q --verify "refs/heads/$KIT_BRANCH" 2>/dev/null || true)"
  [ -n "$base" ] && [ -n "$at" ] && [ "$at" != "$base" ] &&
    [ "$(git rev-parse -q --verify "$at^" 2>/dev/null || true)" = "$base" ] &&
    case "$(git log -1 --format=%s "$at")" in "$KIT_SUBJECT" | "$KIT_SUBJECT_OLD") ;; *) false ;; esac
}

# adapt_branch_problem: empty when HEAD is on kit-setup and kit-setup is where the script left it. Otherwise one plain clause.
adapt_branch_problem() {
  local head at
  head="$(git symbolic-ref -q --short HEAD 2>/dev/null || true)"
  at="$(git rev-parse -q --verify "refs/heads/$KIT_BRANCH" 2>/dev/null || true)"
  if [ "$head" != "$KIT_BRANCH" ]; then
    printf 'the checkout is on %s now, not on %s' "${head:-a detached HEAD}" "$KIT_BRANCH"
  elif [ "$at" != "$(st_get base)" ] && ! adapt_own_commit; then
    printf 'the branch %s holds commits this script did not make' "$KIT_BRANCH"
  fi
}

# adapt_prove_paths: a run killed inside the kit-files step recorded nothing it wrote. Every path the step writes that differs
# from the base commit must be byte for byte what the script would write from the base commit's own files; anything else may hold
# the owner's edit, and the script stops without building from it.
adapt_prove_paths() {
  local base bd rel n src bad="" keep_cand="$cand"
  base="$(st_get base)"
  bd="$(mktemp -d "${TMPDIR:-/tmp}/scaffold.XXXXXX")"
  # what the candidates are built from: the files of the kit-files step, and package.json
  while IFS= read -r rel; do
    if git cat-file -e "$base:$rel" 2>/dev/null; then mkdir -p "$bd/$(dirname "$rel")"; git show "$base:$rel" >"$bd/$rel"; fi
  done < <(adapt_files; printf '%s\n' "$PACKAGE_FILE")
  cand="$(mktemp -d "${TMPDIR:-/tmp}/scaffold.XXXXXX")"; csrc="$bd"
  adapt_candidates
  csrc=""
  prove_one() {   # prove_one REL EXPECTED: ok when REL is absent, as in the base commit, or exactly EXPECTED
    [ -f "$target/$1" ] || return 0
    if adapt_in_base "$1" "$target/$1"; then return 0; fi
    [ -f "$2" ] && cmp -s "$2" "$target/$1" || bad="${bad:+$bad, }$1"
  }
  prove_one "$ak_rel" "$cand/ak"
  prove_one "$instr_rel" "$cand/instr"
  if [ "$instr_rel" != "$CLAUDE_MD" ]; then prove_one "$CLAUDE_MD" "$cand/claude"; fi
  prove_one "${ign_abs#"$target"/}" "$cand/ign"
  prove_one "$FORMAT_IGNORE" "$cand/format"
  while read -r n src; do prove_one "$n" "$src"; done < <(adapt_scripts)
  rm -rf "$cand" "$bd"; cand="$keep_cand"
  [ -z "$bad" ] || adapt_told=1
  [ -z "$bad" ] || die "an earlier run of this script stopped while it wrote the kit's files, and these paths differ from the commit it started from in a way I cannot prove I wrote: $bad. They may hold your edits, so I will not build on them. Your files were left alone and nothing was changed. $(adapt_start_over)" "$EXIT_REFUSAL"
}

# A rerun of a run that stopped partway: go on only when everything is as the script left it. Otherwise the kit's commit
# would take the owner's changes along.
adapt_resume_check() {
  local problem
  if [ -n "$(st_get branch)" ]; then
    problem="$(adapt_branch_problem)"
    [ -z "$problem" ] || adapt_told=1
    [ -z "$problem" ] || die "an earlier run of this script stopped partway after it made the branch $KIT_BRANCH, and $problem. $(adapt_start_over)" "$EXIT_REFUSAL"
    adapt_resume_tree
  fi
  problem="$(adapt_written_changed)"
  [ -z "$problem" ] || adapt_refuse "$problem"
}
adapt_resume_tree() {
  local now bad="" line p allowed
  now="$(adapt_tree)"
  if adapt_own_commit; then
    [ -n "$now" ] || return 0
  elif st_has kit-files; then
    now="$(adapt_tree_changed)"
    [ -z "$now" ] || adapt_refuse "$now"
    return 0
  else
    allowed=" $(adapt_files | tr '\n' ' ')"
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      p="${line:$PORCELAIN_PATH_START}"; p="${p% *}"
      case "$allowed" in *" $p "*) ;; *) bad=1 ;; esac
    done <<<"$now"
    if [ -z "$bad" ]; then adapt_prove_paths; return 0; fi
  fi
  adapt_refuse "$(adapt_tree | head -"$DIRTY_PATHS_SHOWN" | while IFS= read -r line; do adapt_line_path "$line"; printf '\n'; done)"
}

adapt_mutation_tool() {
  local entry before=()
  if [ "$A_mutation" = "$MUTATION_OFF" ] || st_has mutation-tool; then return 0; fi
  say "Installing the mutation testing tool. Its output follows."
  if [ -n "$(st_get branch)" ]; then
    while IFS= read -r -d '' entry; do before+=("$entry"); done < <(adapt_status)
  fi
  sh -c "$mutation_install" || adapt_stop "installing the mutation testing tool failed." 1
  if [ -n "$(st_get branch)" ]; then
    adapt_record_installed ${before[@]+"${before[@]}"}
    st_update '.tree = $t' --arg t "$(adapt_tree)"
  fi
  finish mutation-tool
}

# adapt_exclude_copies: when the files the kit put into scripts/ itself push that folder past its limit, the structure
# check leaves those copies out; the project's own files still count. Committed layout, after `git add`.
adapt_exclude_copies() {
  local list updated n src copies=()
  check_run . bash "$scripts_rel/$STRUCTURE_DIR/$STRUCTURE_SCRIPT" --list || check_stops "$STRUCTURE_NAME"
  list="$check_out"
  grep -qE -- "$FOLDER_SIZE_FINDING$scripts_rel: " <<<"$list" || return 0
  while read -r n src; do
    if [ "${n%/*}" = "$scripts_rel" ] && ! git cat-file -e "$(st_get base):$n" 2>/dev/null; then copies+=("$n"); fi
  done < <(adapt_scripts)
  [ "${#copies[@]}" -gt 0 ] || return 0
  updated="$(jq --arg kind "$EXCLUDE_VENDORED" --arg reason "$COPIES_EXCLUDE_REASON" \
    '.layout.exclude = ((.layout.exclude // []) + [$ARGS.positional[] | {path: ., kind: $kind, reason: $reason}])' \
    "$ak_rel" --args "${copies[@]}")" || die "I could not add the exclusions to $ak_rel" "$EXIT_FAILED"
  # pipe_dir, not cand: a resumed run has built no candidates
  printf '%s\n' "$updated" >"$pipe_dir/excluded"
  adapt_write "$pipe_dir/excluded" "$target/$ak_rel"
  git add -- "$ak_rel"
  adapt_bless "$ak_rel"
  say "$scripts_rel/ would be over its limit with the kit's scripts, so the structure check leaves those copies out: ${copies[*]}."
}

# adapt_add: stage by name what the run wrote and what the tool's install changed, names taken as they are
adapt_add() {
  local path paths=() take=()
  eval "paths=($(jq -r '(.written // {} | keys) + (.installed // []) | @sh' "$STATE"))"
  for path in ${paths[@]+"${paths[@]}"}; do
    # a deleted file that is still in the index is staged as deleted; one that is in neither place has nothing to stage
    if [ -e "$path" ] || [ -L "$path" ] || git --literal-pathspecs ls-files --error-unmatch -- "$path" >/dev/null 2>&1; then
      take+=("$path")
    fi
  done
  [ "${#take[@]}" -eq 0 ] || git --literal-pathspecs add -- "${take[@]}"
}
# adapt_stage: everything of the run on the run's branch, once the work tree is known to hold only what the run left
adapt_stage() {
  adapt_expect
  adapt_add
  st_update '.tree = $t' --arg t "$(adapt_tree)"
}

# adapt_baselines: today's cases of the checks. One that cannot run now stops the run.
adapt_baselines() {
  local settings=""
  if [ "$A_layout" = "$LAYOUT_PRIVATE" ]; then settings="$ak_rel"; fi
  # a run that was killed right after its commit has recorded them already
  if [ -n "$(st_get branch)" ] && [ "$(git rev-parse HEAD)" != "$(st_get base)" ]; then return 0; fi
  if [ -n "$(st_get branch)" ]; then adapt_stage; adapt_exclude_copies; fi
  write_baselines "$scripts_rel" "$settings"
  # shellcheck disable=SC2046  # the names are single words
  adapt_unsolved "$target" "$settings" $(code_checks)
  st_update '.unsolved = $u' --arg u "$unsolved_found"
}

# adapt_unsolved DIR SETTINGS NAME...: unsolved_found is what the calls of the structure check and of the code checks NAME
# still report in DIR with the baselines written, so no baseline can hold it. Not called in a subshell: it may stop the run.
adapt_unsolved() {
  local dir="$1" settings="$2" at calls=() names=()
  shift "$ARGS_BEFORE_NAMES"
  names=("$STRUCTURE_NAME" "$@")
  calls+=("$(structure_call "$scripts_rel" "$settings")")
  for at in "$@"; do calls+=("$(code_check_call "$scripts_rel" "$at" "${settings:+$lp$(baseline_of "$at")}")"); done
  unsolved_found=""
  for at in "${!calls[@]}"; do
    check_run "$dir" sh -c "${calls[$at]}" || check_stops "${names[$at]}"
    [ "$check_rc" = 0 ] || unsolved_found="$unsolved_found${unsolved_found:+$'\n'}$(grep -E "$FINDING_LINE" <<<"$check_out")"
  done
}
# branch_copy DIR: the files of the kit's branch in DIR, a repository of its own, with the project's installed libraries
branch_copy() {
  local lib
  GIT_INDEX_FILE="$1.index" git read-tree "$KIT_BRANCH"
  GIT_INDEX_FILE="$1.index" git checkout-index -q -a --prefix="$1/"
  rm -f "$1.index"
  git -C "$1" init -q
  git -C "$1" add -A -f
  while IFS= read -r lib; do
    lib="${lib#"$target"/}"
    if [ -d "$1/$(dirname "$lib")" ] && [ ! -e "$1/$lib" ]; then ln -s "$target/$lib" "$1/$lib"; fi
  done < <(find "$target" -path "$target/private" -prune -o -name node_modules -type d -print -prune)
}
# adapt_rerun_says: a rerun reads what no baseline can hold, and which checks are still left out, from the project as it
# is: the work tree, where its adapter makes the structure check's call, else the kit's branch
adapt_rerun_says() {
  local dir="$target" settings="" name names=() read_it=1
  if [ "$A_layout" = "$LAYOUT_PRIVATE" ]; then settings="$ak_rel"; fi
  if ! wired_sh makes "$target/$ak_rel" "$target" "$STRUCTURE_KIND" ""; then
    st_update '.unsolved = ""'
    if git rev-parse -q --verify "refs/heads/$KIT_BRANCH" >/dev/null 2>&1; then
      branch_tree="$(mktemp -d "$target/private/$BRANCH_COPY_NAME")"
      branch_copy "$branch_tree"
      dir="$branch_tree"
    else
      read_it=0
    fi
  fi
  if [ "$read_it" = 1 ]; then
    for name in "$LITERALS_CHECK" "$VUE_CHECK"; do
      if wired_sh makes "$dir/$ak_rel" "$dir" "$name" ""; then names+=("$name"); fi
    done
    adapt_unsolved "$dir" "$settings" ${names[@]+"${names[@]}"}
    st_update '.unsolved = $u' --arg u "$unsolved_found"
  fi
  code_checks_unrun_say "$dir"
  if [ -n "$branch_tree" ]; then rm -rf "${branch_tree:?}"; branch_tree=""; fi
}
# unsolved_says: the end of the hand-over when the check cannot pass yet
unsolved_says() {
  say ""
  say "The project's check fails until these findings, which no baseline can hold, are solved:"
  say "$(st_get unsolved)"
  say "Solve each as its line says: move the files, or name their folder in layout.roots with a profile that covers them, or in layout.exclude, in $ak_rel (kit-docs/structure.md)."
}

adapt_commit() {
  local orig sha handover
  if st_has commit; then return 0; fi
  orig="$(st_get orig)"
  adapt_baselines
  if [ -n "$(st_get branch)" ] && [ "$(git rev-parse HEAD)" != "$(st_get base)" ]; then
    # the script's own commit, made by a run that was killed right after it (adapt_resume_check proved it)
    st_update '.commit_sha = $s' --arg s "$(git rev-parse --short HEAD)"
  elif [ -n "$(st_get branch)" ]; then
    adapt_stage
    if git diff --cached --quiet; then
      git checkout -q "$orig"
      git branch -q -d "$KIT_BRANCH"
      st_update 'del(.branch)'
    else
      git commit -q -m "$KIT_SUBJECT" \
        -m "Made by /scaffold in adapt mode. Nothing else in the project changed. Merge this branch to use the kit's flow." ||
        adapt_stop "the commit of the kit's files failed. The lines above say why."
      sha="$(git rev-parse --short HEAD)"
      st_update '.commit_sha = $s' --arg s "$sha"
    fi
  fi
  install_commit_hook
  adapt_doctor
  handover="$(adapt_handover)"
  if [ -n "$(st_get branch)" ] && [ "$(git symbolic-ref -q --short HEAD 2>/dev/null || true)" = "$KIT_BRANCH" ]; then git checkout -q "$orig"; fi
  say "$handover"
  finish commit
}

adapt_main() {
  pipe_dir="$(mktemp -d "${TMPDIR:-/tmp}/scaffold.XXXXXX")"
  branch_tree=""
  trap adapt_exit EXIT
  if [ "$yes" = 0 ]; then print_plan_adapt; adapt_done; fi
  adapt_check_target
  adapt_layout
  if [ -f "$state_project" ]; then STATE="$state_project"; fi
  if [ -z "$STATE" ]; then adapt_preflight; fi
  check_same_answers
  cd "$target"
  # A rerun that has no branch yet still checks the tree and the branch name before it touches anything.
  if [ -n "$STATE" ] && ! st_has commit && ! st_has kit-files && [ -z "$(st_get branch)" ] && [ "$A_layout" = "$LAYOUT_COMMITTED" ]; then adapt_preflight; fi
  adapt_answers
  adapt_checks_restore
  if st_has commit; then
    say "This project is already adapted: every step is recorded in $state_project."
    adapt_rerun_says
    if [ -n "$(st_get unsolved)" ]; then unsolved_says; fi
    if git rev-parse -q --verify "refs/heads/$KIT_BRANCH" >/dev/null 2>&1; then
      say "The kit's files are on the branch $KIT_BRANCH. To use them, a person merges it: git merge $KIT_BRANCH."
    fi
    adapt_done
  fi
  adapt_resume_check
  adapt_kit_files
  adapt_mutation_tool
  adapt_commit
  adapt_done
}

# hosting_handover: what the answers set up for deploy and smoke, and what is still to do
hosting_handover() {
  case "$hosting" in
    "$HOSTING_OWN")
      say "Hosting is $HOSTING_OWN: environments.dev.deploy and environments.prod.deploy run scripts/deploy.sh, smoke and smoke_prod run scripts/smoke.sh, and both addresses are in agent-kit.json. deploy.sh runs Docker Compose, so the project needs a compose.yaml."
      if [ -n "$(pipeline_file_rel)" ]; then say "The pipeline file is $(pipeline_file_rel). It runs scripts/pipeline.sh on the host's runner."
      else say "There is no pipeline file: plain git has no host to run one."; fi ;;
    "$HOSTING_MANAGED")
      say "Hosting is $HOSTING_MANAGED: set the deploy and smoke commands for it in agent-kit.json (environments.dev.deploy, environments.prod.deploy, smoke, smoke_prod). They still hold placeholders that exit 2." ;;
    *)
      say "Hosting is not set up: environments.dev.deploy, environments.prod.deploy, smoke and smoke_prod still hold placeholders that exit 2. Set the deploy and smoke commands in agent-kit.json when you know where the app runs." ;;
  esac
}

# ---- parts in one repo (mono) ---------------------------------------------------------------------------------------------
# part_blurb PART: one line about what the part is
part_blurb() {
  case "$1" in
    server) echo "the API and the business logic" ;;
    web) echo "the web app" ;;
    site) echo "the public site" ;;
    macos) echo "the Mac app" ;;
    iphone) echo "the iPhone app" ;;
    ipad) echo "the iPad app" ;;
    android) echo "the Android app" ;;
    windows) echo "the Windows app" ;;
    linux) echo "the Linux app" ;;
  esac
}

# part_rules PART: the layer rules of a part's AGENTS.md
part_rules() {
  case "$1" in
    server)
      cat <<'RULES'
Code is organised by module (business area) first. A module lives in `internal/<module>/` and has three layers and one entry file:

- `domain`: types, rules and errors. It imports nothing from the project.
- `app`: use cases and the ports they need, as interfaces. It imports domain only.
- `adapters`: postgres, graphql, posthog and the like. They import app and domain.
- `<module>.go`: the module's public entry. Other modules import only this.

Imports go inward only. `.golangci.yml` enforces it with depguard, so `golangci-lint run ./...` fails on a wrong import.
A port is written only when a use case reaches something outside. No interface for code with one implementation and no outside effect.
RULES
      ;;
    web|site)
      cat <<'RULES'
Code is organised by module (business area) first, in `src/modules/<module>/`. A module has three layers and one entry file `index.ts`: domain, then data, then ui.

- `domain`: types and pure rules. It imports nothing from the project.
- `data`: API queries, cache and local storage. It imports domain.
- `ui`: components, pages and view state. It imports data and domain.

Imports go inward only. `.oxlintrc.json` enforces it with no-restricted-imports, so `pnpm lint` fails on a wrong import. Other modules import only `index.ts`.
RULES
      ;;
    *)
      cat <<'RULES'
Keep the module names the other parts use. Inside a module, keep rules and types apart from the code that talks to the outside, and let imports go inward only.
RULES
      ;;
  esac
}

write_part_agents_md() {   # write_part_agents_md PART: AGENTS.md and CLAUDE.md in the part's folder
  local p="$1" d v k label
  d="$(part_path "$p")"
  {
    printf '# %s: %s\n\n' "$A_name" "$p"
    printf 'This folder is the %s part of %s: %s. The root AGENTS.md rules apply here too. This file holds what is specific to this part.\n\n' "$p" "$A_name" "$(part_blurb "$p")"
    printf '## Commands\n\nRun them in this folder, or from the root with `task <name>`.\n\n'
    printf -- '- Check: `%s`\n' "$(part_field "$p" check)"
    for k in lint format up; do
      v="$(part_field "$p" "$k")"
      [ -z "$v" ] || { label="$(tr '[:lower:]' '[:upper:]' <<<"${k:0:1}")${k:1}"; printf -- '- %s: `%s`\n' "$label" "$v"; }
    done
    printf '\n## Layers\n\n'
    part_rules "$p"
  } >"$d/$AGENTS_MD"
  printf '@AGENTS.md\n' >"$d/$CLAUDE_MD"
}

write_root_shape_section() {   # appended to the root AGENTS.md
  local p
  printf '\n## Project shape\n\nSeveral parts live in this one repo. Each part keeps its own build tool and has its own AGENTS.md with its commands and layer rules.\n\n'
  for p in $part_list; do printf -- '- `%s/`: %s\n' "$(part_path "$p")" "$(part_blurb "$p")"; done
  printf -- '- `%s/`: the API schema (`api/`), the design tokens (`tokens/`) and the event names. Clients regenerate their API code from it and fail on a difference.\n' "$CONTRACTS_DIR"
  printf '\nThe task runner is `%s` at the root (go-task). It has `up`, `check`, `test`, `lint` and `format`, and each runs the part commands in the part folder. The root check is `%s`: the layout rule, the structure check, the check of every part a change touches, then the test rule.\n' "$TASKFILE" "$(check_line)"
  printf '\nImports go inward only in every module: domain imports nothing from the project, then app (or data) imports domain, then adapters (or ui) import the layers inside. `bash scripts/check-layout.sh` refuses a top-level folder outside these names and a module named differently between parts. The reasons are in `%s`.\n' "$ADR_FILE"
}

write_taskfile() {
  local t p d c k first
  {
    printf "version: '%s'\n\ntasks:\n" "$TASKFILE_VERSION"
    for t in $TASK_NAMES; do
      printf '  %s:\n    desc: Run the %s command of every part that has one\n    cmds:\n' "$t" "$t"
      first=1
      for p in $part_list; do
        k="$t"
        c="$(part_field "$p" "$k")"
        if [ -z "$c" ] && [ "$t" = test ]; then c="$(part_field "$p" check)"; fi
        [ -n "$c" ] || continue
        d="$(part_path "$p")"
        printf '      - cmd: %s\n        dir: %s\n' "$(jq -n --arg c "$c" '$c')" "$(jq -n --arg d "$d" '$d')"
        first=0
      done
      if [ "$first" = 1 ]; then printf '      - cmd: %s\n' "$(jq -n --arg c "echo no part has a $t command yet" '$c')"; fi
    done
  } >"$TASKFILE"
}

write_adr() {
  local p
  mkdir -p "$(dirname "$ADR_FILE")"
  {
    cat <<'ADR'
# 1. Project shape

## Status

Accepted.

## Context

The product has more than one part. Keeping them in one repo gives one history and one change for work that crosses parts. Separate repos fit only a part with its own team, its own access rights, or its own publishing.

## Decision

All parts live in this repo, in fixed folders:

ADR
    for p in $part_list; do printf -- '- `%s/`: %s\n' "$(part_path "$p")" "$(part_blurb "$p")"; done
    cat <<'ADR'
- `contracts/`: the API schema, the design tokens and the event names. Clients regenerate their API code from it in the pipeline and fail on a difference.
- `clients/<platform>/`: one folder per client app, named after exactly the platform it runs on, for example `macos`, `iphone`, `ipad`, `android` or `windows`.
- `services/<name>/`: any further server, when one is needed.

Each part keeps its own build tool. A task runner (`Taskfile.yml` at the root) starts each part's commands under the same names in every project: `up`, `check`, `test`, `lint`, `format`. One `agent-kit.json` at the root lists the parts, and its check runs the check of every part a change touches.

Code is organised by module (business area) first, with the same module names in every part. A server module has three layers and one public entry file: domain imports nothing from the project, app imports domain, adapters import app and domain. A client module has domain, data and ui under the same rule. Imports go inward only, and the linter of each part enforces it. A port is written only when a use case reaches something outside.

## Consequences

- `scripts/check-layout.sh` refuses a top-level folder outside these names and a module named differently between parts.
- A part that must be published or staffed on its own can move to its own repo later: its folder is self-contained.
ADR
  } >"$ADR_FILE"
}

# write_choice_adr FILE NUMBER TITLE CHOICE_FIELD REASON_FIELD CONSEQUENCE: a short ADR for one choice the skill made from a digest.
# Nothing is written when the answers file has no reason for it.
write_choice_adr() {
  local file="$1" num="$2" title="$3" choice reason
  choice="$(jq -r --arg k "$4" '.[$k] // ""' "$answers")"; reason="$(jq -r --arg k "$5" '.[$k] // ""' "$answers")"
  if [ -z "$choice" ] || [ -z "$reason" ]; then return 0; fi
  mkdir -p "$(dirname "$file")"
  {
    printf '# %s. %s\n\n## Status\n\nAccepted.\n\n## Context\n\n%s\n\n' "$num" "$title" "$reason"
    printf '## Decision\n\nUse %s.\n\n## Consequences\n\n%s\n' "$choice" "$6"
  } >"$file"
}

write_choice_adrs() {
  write_choice_adr "$ADR_DB_FILE" "$ADR_DB_NUMBER" "Database" database database_reason "Changing the database later means moving the data and rewriting the code that reads it."
  write_choice_adr "$ADR_API_FILE" "$ADR_API_NUMBER" "API style" api_style api_reason "Every client uses this style, so changing it later changes every client."
}

write_contracts() {
  mkdir -p "$CONTRACTS_DIR/api" "$CONTRACTS_DIR/tokens"
  touch "$CONTRACTS_DIR/api/.gitkeep" "$CONTRACTS_DIR/tokens/.gitkeep"
  cat >"$CONTRACTS_DIR/README.md" <<'CONTRACTS'
# contracts

What the parts share.

- `api/`: the API schema. Clients regenerate their API code from it and the pipeline fails on a difference.
- `tokens/`: the design tokens.
- `events.json`: the names of the analytics events, when the project has analytics.
CONTRACTS
}

# mono_files: the files of parts in one repo that the generators do not write
mono_files() {
  local p s
  for p in $part_list; do write_part_agents_md "$p"; done
  for s in $PART_SCRIPTS; do cp "$tpl/$s" "scripts/$s"; chmod "$MODE_EXECUTABLE" "scripts/$s"; done
  write_contracts
  write_taskfile
  write_adr
}

# analytics_handover: what the analytics answer set up and what is still to do
analytics_handover() {
  if [ "$analytics_on" != 1 ]; then return 0; fi
  if [ "$web_analytics" != 1 ]; then say "no PostHog code for $A_platform yet"; return 0; fi
  if [ -n "$posthog_key" ]; then
    say "PostHog key: set in .env, which git ignores. The banner asks first; PostHog starts only after Accept. Make a second PostHog project for production and set its key where the app is built."
  else
    say "$ANALYTICS_NO_KEY_LINE"
  fi
}

# layout_handover: what the parts answers set up, and what is left for the person
layout_handover() {
  local p first=1
  [ -n "$part_list" ] || return 0
  if [ "$mono" = 1 ]; then
    say "The parts live in one repo: $(for p in $part_list; do printf '%s/ ' "$(part_path "$p")"; done)and contracts/. Each part has its own AGENTS.md; $TASKFILE at the root runs up, check, test, lint and format in every part and needs go-task (https://taskfile.dev). The root check is $(jq -r .check "$target/$ADAPTER_FILE" | tr '\n' ' ')."
    say "The browser tooling (.mcp.json) is not set up for parts in one repo yet."
  elif [ "$repo_layout" = "$LAYOUT_PER_PART" ]; then
    for p in $part_list; do
      if [ "$first" = 1 ]; then first=0; continue; fi
      say "Part $p: to be scaffolded in its own repo. Run /scaffold again for it."
    done
  fi
}

# ---- main -----------------------------------------------------------------------------------------------------------------
if [ "$mode" = "$MODE_ADAPT" ]; then adapt_main; fi
if [ "$yes" = 0 ] && [ "$do_remote" = 0 ] && [ "$do_tracker" = 0 ]; then print_plan; exit 0; fi

find_state
check_same_answers

if [ "$yes" = 1 ]; then
  step_target
  cd "$target"
  step_generator
  step_answers
  if [ "$stage" = "$STAGE_GENERATE" ]; then
    print_generator_paths
    exit 0
  fi
  check_generator_files
  step_kit_files
  step_install
  step_mutation_tool
  step_stack_check
  step_commit
  install_commit_hook
  step_dev_branch
  step_check_commit
  say "The project is ready in $target, on the branch develop."
  hosting_handover
  feature_docs_says "$feature_docs" "$(jq 'if has("feature_docs_approvers") then 1 else 0 end' "$answers")" 0
  auto_merge_says "$(auto_merge_on "$target/agent-kit.json" && echo 1 || echo 0)" develop main
  if [ "$signin_google" = 1 ] && [ "$google_client" = "$GOOGLE_MISSING" ]; then say "$GOOGLE_OFF_LINE"; fi
  analytics_handover
  layout_handover
  profiles_says agent-kit.json
  if formats "$target"; then ignore_says; fi
  if [ -n "$(st_get unrun_says)" ]; then say "$(st_get unrun_says)"; fi
fi

if [ "$do_remote" = 1 ] || [ "$do_tracker" = 1 ]; then
  require_local_done
  cd "$target"
  if [ "$do_remote" = 1 ]; then step_remote; fi
  if [ "$do_tracker" = 1 ]; then step_tracker_setup; fi
fi
exit 0
