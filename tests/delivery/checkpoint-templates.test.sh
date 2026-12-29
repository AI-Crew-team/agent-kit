#!/usr/bin/env bash
# A skill step that shows the owner something and then waits for their answer prints a fixed Markdown template: the
# shared one in kit/docs/stages.md ("The checkpoint message") or its own ```markdown block in the step. Without one the
# model improvises the layout.
# A step is a numbered list item with its indented lines, or a stop-block section. It needs a template when it says
# "show the owner" (or "shows the owner", "show it to the owner") and also waits: "wait", "ask for", "on the owner's yes", "on
# the owner's word" or "approval" ("without waiting" does not count).
source "$(dirname "$0")/../lib/lib.sh"
readonly WANT_BAD_LINE=3
cd "$src" || exit 1

# untemplated FILE...: prints FILE:LINE for each step that shows the owner something, waits, and names no template.
untemplated() {
  awk '
    function check() {
      t = tolower(text); gsub(/without waiting/, "", t)
      if (start && t ~ /show(s)? (it to )?the owner/ \
          && t ~ /(wait|ask for|on the owner.s (yes|word)|approval([^-]|$))/ \
          && text !~ /checkpoint message/ && text !~ /```markdown/) print FILENAME ":" start
      start = 0; text = ""
    }
    FNR == 1 { check(); infence = 0 }
    /^```/ && !/^```markdown/ { infence = !infence }
    !infence && /^[0-9]+\. / { check(); start = FNR }
    !infence && (/^#/ || (/^[^ \t0-9]/ && !/^```/)) { check() }
    start { text = text "\n" $0 }
    END { check() }
  ' "$@"
}

# The checker finds an untemplated checkpoint and passes a templated one and a step that does not wait.
fx="$(mktemp -d)"; trap 'rm -rf "$fx"' EXIT
cat >"$fx/bad.md" <<'EOF'
## Steps

1. **Ask.** Show the owner the list and the results.
   Then wait for the answer.
2. **Run.** Show the owner the exact command and run it without asking.
EOF
cat >"$fx/good.md" <<'EOF'
## Steps

1. **Ask.** Show the owner the list as a checkpoint message, then wait for the answer.
2. **Own.** Show the owner this and wait for the owner's word:

   ```markdown
   ## ask: #<N>
   ```
EOF
[ "$(untemplated "$fx/bad.md")" = "$fx/bad.md:$WANT_BAD_LINE" ] || { echo "  checker missed the untemplated step: $(untemplated "$fx/bad.md")"; fails=$((fails+1)); }
[ -z "$(untemplated "$fx/good.md")" ] || { echo "  checker flagged a templated step: $(untemplated "$fx/good.md")"; fails=$((fails+1)); }

# The shared template exists.
grep -q '^## The checkpoint message' kit/docs/stages.md || { echo "  kit/docs/stages.md has no '## The checkpoint message'"; fails=$((fails+1)); }

# Every kit skill passes.
hits="$(untemplated kit/skills/*/SKILL.md)"
[ -z "$hits" ] || { echo "  steps that show the owner something and wait, with no template (use the checkpoint message):"; echo "$hits" | sed 's/^/    /'; fails=$((fails+1)); }

exit "$fails"
