#!/usr/bin/env bash
# The delivery flow names no tracker and no code host. The kit holds the rule and a generic tool; a project's adapter
# names GitHub or Jira, and the kit shows it only as an example under templates/project/trackers/, code-hosts/ and pipelines/
#
# A flow file fails when a line has any of:
#   - GitHub, GitLab, Bitbucket, or a tracker from kit/bin/checks/check-skill.mjs's list (Trello, Jira, Linear, Asana, ClickUp,
#     YouTrack, Basecamp, Monday.com, Shortcut), as a whole word (case does not matter, except Linear and Shortcut, which
#     must be capitalised to count);
#   - a `gh` or `glab` command (the word, followed by a space or a backtick);
#   - "pull request" or "merge request" (the flow says "change request").
# Exception: one line per file that names both "pull request (GitHub)" and "merge request (GitLab)" style examples, i.e. holds
# pull request, merge request, GitHub and GitLab. A second such line in the same file is an offence.
# The address of the kit's own repository, or of gitleaks, is where a person downloads something: it does not count.
# Scanned: kit/skills/{planning,build,playtest,release,auto-ship,approve-ship} (the fast track reaches a host only through
# kit-bin/host/code-host; not their ADAPTATION.md, which records the upstream they came from; in playtest not the overview's
# references and scripts, which read either host's requests and say so), kit/docs (not vetting-log.md, and
# not code-host-driver.md, which names the kit's built-in drivers so a project can pick one), kit/agents (not researcher.md),
# kit/templates/project (not trackers/, code-hosts/ or pipelines/), kit/README.md. Each offence prints as file:line: text.
source "$(dirname "$0")/../lib/lib.sh"
readonly MIN_SCANNED_FILES=20 OTHER_ADDRESSES=3
readonly DOWNLOAD_RE='https://github[.]com/(AI-Crew-team/agent-kit|gitleaks/gitleaks)([.]git|[/#][^ )]*)?($|[ )])'
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

# scan_file FILE: print `FILE:LINE: text` for each offending line.
scan_file() {
  awk -v f="$1" -v download="$DOWNLOAD_RE" '
    BEGIN {
      names = "(^|[^a-z0-9])(github|gitlab|bitbucket|trello|jira|asana|clickup|youtrack|basecamp|monday\\.com)($|[^a-z0-9])"
      caps  = "(^|[^A-Za-z0-9])(Linear|Shortcut)($|[^A-Za-z0-9])"
      cmds  = "(^|[^A-Za-z0-9])(gh|glab)([ `]|$)"
    }
    {
      text = $0
      gsub(download, " ")
      lc = tolower($0)
      bad = ($0 ~ cmds) || (lc ~ names) || ($0 ~ caps) || (lc ~ /pull request/) || (lc ~ /merge request/)
      if (bad && lc ~ /pull request/ && lc ~ /merge request/ && lc ~ /github/ && lc ~ /gitlab/ && !seen) { seen = 1; bad = 0 }
      if (bad) printf "%s:%d: %s\n", f, NR, text
    }' "$1"
}

# --- the matcher itself ------------------------------------------------------------------------------------------------------------------
t="$tmp/sample.md"
expect_hits() {   # expect_hits LABEL N: the sample has N offending lines
  local got; got="$(scan_file "$t" | wc -l | tr -d ' ')"
  [ "$got" = "$2" ] || { echo "  matcher: $1: expected $2 offending lines, got $got"; fails=$((fails+1)); }
}
printf 'Open the change request from the dev branch.\nA high bar, through every step.\nA linear scan of the shortcut keys.\n' >"$t"
expect_hits "clean prose is not flagged ('high ' is not gh, lower-case linear and shortcut are words)" 0
for bad in 'Open the pull request.' 'Merge requests are listed.' 'Run gh pr list first.' 'Run `glab mr list`.' 'Needs the `gh` tool.' 'It uses GitHub issues.' \
           'Ask GitLab.' 'The Bitbucket board.' 'A Jira ticket.' 'The Trello card.' 'Linear issue.' 'A Shortcut story.' 'See monday.com.' \
           'In ClickUp, Asana or YouTrack or Basecamp.' 'a github.com link'; do
  printf '%s\n' "$bad" >"$t"; expect_hits "flags: $bad" 1
done
printf 'e.g. a pull request (GitHub) or a merge request (GitLab).\n' >"$t"; expect_hits "the one example line is allowed" 0
printf 'e.g. a pull request (GitHub) or a merge request (GitLab).\nclean\ne.g. a pull request (GitHub) or a merge request (GitLab).\n' >"$t"
expect_hits "a second example line in one file is flagged" 1
printf 'a pull request (GitHub) only.\n' >"$t"; expect_hits "a line with one of the two examples is not the example line" 1
printf 'See [Install](https://github.com/AI-Crew-team/agent-kit#install).\ngit clone https://github.com/AI-Crew-team/agent-kit.git\n' >"$t"
expect_hits "the address of the kit's repository is allowed" 0
printf 'https://github.com/AI-Crew-team/agent-kit-other\nhttps://github.com/some/project/pulls\nOn GitHub: https://github.com/AI-Crew-team/agent-kit\n' >"$t"
expect_hits "another repository, and the word beside an allowed address, are flagged" "$OTHER_ADDRESSES"
printf 'x\nRun gh pr view\n' >"$t"; got="$(scan_file "$t")"
contains "matcher: prints file:line: text" "$t:2: Run gh pr view" "$got"

# --- the flow files ----------------------------------------------------------------------------------------------------------------------
files=()
add_tree() {   # add_tree DIR PRUNE-NAME...: every file under DIR, not under a folder or file of the given names
  local d="$1" args=() n; shift
  [ -e "$d" ] || { echo "  $d does not exist"; fails=$((fails+1)); return; }
  for n in "$@"; do args+=(-name "$n" -prune -o); done
  while IFS= read -r f; do files+=("$f"); done < <(find -L "$d" "${args[@]}" -type f -print | LC_ALL=C sort)
}
for s in planning build release auto-ship approve-ship; do add_tree "$src/kit/skills/$s" ADAPTATION.md; done
add_tree "$src/kit/skills/playtest" ADAPTATION.md overview.md config.md notes.md scripts
add_tree "$src/kit/docs" vetting-log.md code-host-driver.md
add_tree "$src/kit/agents" researcher.md
add_tree "$src/kit/templates/project" trackers code-hosts pipelines
[ -f "$src/kit/README.md" ] && files+=("$src/kit/README.md")
[ "${#files[@]}" -gt "$MIN_SCANNED_FILES" ] || { echo "  host-neutral: only ${#files[@]} files found to scan; the paths are wrong"; fails=$((fails+1)); }

offences="$tmp/offences"; : >"$offences"
for f in "${files[@]}"; do
  grep -Iq . "$f" 2>/dev/null || continue   # skip binary and empty files
  ( cd "$src" && scan_file "${f#"$src"/}" ) >>"$offences"
done
if [ -s "$offences" ]; then
  echo "  the flow files name a tracker, a code host or a pull request: say 'the project's tracker' and 'change request'"
  echo "  (one example line per file may name both 'pull request (GitHub)' and 'merge request (GitLab)'):"
  sed 's/^/  /' "$offences"
  fails=$((fails+1))
fi

[ "$fails" -eq 0 ] || exit 1
exit 0
