#!/usr/bin/env bash
# Reproduces a fault that only a person's actions can trigger.
#
# The agent copies this file to its scratch folder and edits the part between the EDIT lines.
# The person runs the copy in their own terminal:  bash <copy>
# The script prints a block with every answer. The person pastes that block back to the agent.
#
# Answers go to the agent, so ask only for what the person sees or hears. Never ask for a password or a token:
# make signing in an instruction (step), not a question (ask).
#
#   step "TEXT"        shows an instruction and waits for Enter
#   ask NAME "TEXT"    asks a question and keeps the answer, which may have several lines, under NAME
set -euo pipefail

readonly EXIT_USAGE=2
readonly EXIT_INPUT_ENDED=3
readonly ANSWER_END="."
readonly LINE_JOIN=" [newline] "
readonly NEWLINE=$'\n'

captured=""

step() {
  printf '\n>>> %s\n    Press Enter when this is done. ' "$1"
  if ! read -r; then
    printf '\nInput ended before the last step. Run the script again.\n' >&2
    exit "$EXIT_INPUT_ENDED"
  fi
}

ask() {
  local name="$1" question="$2" answer="" separator="" line=""
  printf '\n>>> %s\n    Type or paste the answer. Then type %s alone on a line and press Enter.\n' "$question" "$ANSWER_END"
  while IFS= read -r line || [ -n "$line" ]; do
    [ "$line" != "$ANSWER_END" ] || break
    answer+="$separator$line"
    separator="$LINE_JOIN"
  done
  captured+="$name=$answer$NEWLINE"
}

if [ ! -t 0 ]; then
  echo "This script asks a person questions. Run it in your own terminal, not through the agent." >&2
  exit "$EXIT_USAGE"
fi

echo "Your answers go to the agent. Leave out passwords, tokens and other secrets, also from pasted errors."

# ---- EDIT FROM HERE: replace this example with your own steps and questions ----

step "Connect the wireless headset, open the app and start any recording."
step "While it plays, switch the headset off."
ask SOUND_AFTER_SWITCH "Where did the sound come from in the next five seconds: the speakers, or nowhere?"
ask MESSAGE_ON_SCREEN "Which message did the app show? Paste all of it, or write: none."

# ---- EDIT UP TO HERE ----

printf '\nCopy everything between the two lines and paste it to the agent.\n'
printf -- '----- answers -----\n%s----- end -----\n' "$captured"
