#!/usr/bin/env bash
# The five idea skills (concept, competitors, segment, value, prototype): shared, typed-only, agnostic, and each names
# what the brief says it names. Required strings (exact, case-sensitive unless noted), by file:
#   every SKILL.md frontmatter:  "disable-model-invocation: true", "share: yes", "licence: MIT", "origin: own",
#                                a "tools:" line listing codex (e.g. "tools: [claude, codex]")
#   every SKILL.md body:         "## Codex", "Gotchas" (a heading line), "Done when"
#   every agents/openai.yaml:    "allow_implicit_invocation: false"
#   every file under each skill folder must NOT contain (case-insensitive): upstream, inspired by, GitHub, GitLab, Bitbucket,
#                                /Users/, ~/Projects
#   every SKILL.md frontmatter description: line starts with " or ', or contains no ": " (YAML plain scalar rule)
#   concept/SKILL.md:    "kit-docs/rounds.md", "/planning", "/scaffold", "/competitors", "/segment", "/value",
#                        "concept.md", "hypotheses", "H1", "observed", "assumption", "Kill", "Iterate", "Graduate",
#                        "five-line", "Experiment: accepted", "Experiment: done",
#                        "never reads raw feedback"
#                        (no longer "read-only sub-agent": /prototype owns raw feedback)
#   concept/references/concept-template.md: "Experiment: accepted", "Experiment: done"
#   competitors/SKILL.md: "research/competitors.md"
#   segment/SKILL.md:     "research/segments.md", "willingness to pay"
#   value/SKILL.md:       "research/value.md", "importance x (1 - satisfaction)", "What before"
#   prototype/SKILL.md:   "prototype/index.html", "prototype/test-script.md", "feedback.md", "describe_capabilities",
#                         "read-only sub-agent", "Experiment: accepted", "codex exec",
#                         "feedback-raw/", "the test has run"
#   kit/docs/rounds.md:   "never under My calls"
source "$(dirname "$0")/../lib/lib.sh"
k="$src/kit/skills"
readonly ARGS_SKIP=2
readonly SKILLS="concept competitors segment value prototype"
# shellcheck disable=SC2088  # a literal ~ on purpose: the check looks for the text "~/Projects", it must not expand
readonly BANNED_WORDS=(upstream "inspired by" GitHub GitLab Bitbucket "/Users/" "~/Projects")
readonly OPENAI_YAML="agents/openai.yaml" OPENAI_KEY="allow_implicit_invocation: false"
readonly TOOLS_RE='^[[:space:]]+tools:[[:space:]]*\[([^]]*[, ])?codex([, ][^]]*)?\]'
fm() { awk 'NR==1 && $0=="---" {f=1; next} f && $0=="---" {exit} f' "$1"; }
need() { grep -qF -- "$2" "$3" || { echo "  $1: ${3#"$src"/} lacks '$2'"; fails=$((fails+1)); }; }
needs() { local who="$1" file="$2"; shift "$ARGS_SKIP"; local s; for s in "$@"; do need "$who" "$s" "$file"; done; }

for s in $SKILLS; do
  d="$k/$s"; f="$d/SKILL.md"
  [ -f "$f" ] || { echo "  $s: kit/skills/$s/SKILL.md is missing"; fails=$((fails+1)); continue; }
  front="$(fm "$f")"
  for want in "disable-model-invocation: true" "share: yes" "licence: MIT" "origin: own"; do
    contains "$s frontmatter" "$want" "$front"
  done
  grep -Eq -- "$TOOLS_RE" <<<"$front" || { echo "  $s: frontmatter tools line does not list codex"; fails=$((fails+1)); }
  desc="$(grep -m1 '^description:' <<<"$front")"
  case "$desc" in
    'description: "'*|"description: '"*) ;;
    *": "*": "*) echo "  $s: frontmatter description is an unquoted plain scalar containing ': '"; fails=$((fails+1)) ;;
  esac
  needs "$s body" "$f" "## Codex" "Done when"
  grep -qE '^#+ .*Gotchas' "$f" || { echo "  $s: SKILL.md has no Gotchas heading"; fails=$((fails+1)); }
  y="$d/$OPENAI_YAML"
  if [ -f "$y" ] && grep -q '^policy:' "$y" && grep -qE "^[[:space:]]+${OPENAI_KEY}[[:space:]]*\$" "$y"; then :
  else echo "  $s: $OPENAI_YAML lacks policy.$OPENAI_KEY"; fails=$((fails+1)); fi
  while IFS= read -r file; do
    for w in "${BANNED_WORDS[@]}"; do
      ! grep -qiF -- "$w" "$file" || { echo "  $s: ${file#"$src"/} has banned text '$w'"; fails=$((fails+1)); }
    done
  done < <(find "$d" -type f)
done

c="$k/concept/SKILL.md"
if [ -f "$c" ]; then
  needs "concept names its hub links" "$c" "kit-docs/rounds.md" "/planning" "/scaffold" "/competitors" "/segment" "/value"
  needs "concept keeps one record and a hypotheses table" "$c" "concept.md" "hypotheses" "H1"
  needs "concept labels claims" "$c" "observed" "assumption"
  needs "concept names its three outcomes and the brief" "$c" "Kill" "Iterate" "Graduate" "five-line"
  needs "concept records the accepted experiment and leaves raw feedback alone" "$c" "Experiment: accepted" "Experiment: done" "never reads raw feedback"
fi
need "concept template shows the accepted experiment" "Experiment: accepted" "$k/concept/references/concept-template.md"
need "concept template shows the finished experiment" "Experiment: done" "$k/concept/references/concept-template.md"
need "rounds keeps the owner's call out of My call" "never under My calls" "$src/kit/docs/rounds.md"
need "competitors names its output" "research/competitors.md" "$k/competitors/SKILL.md"
need "segment names its output" "research/segments.md" "$k/segment/SKILL.md"
need "segment covers willingness to pay" "willingness to pay" "$k/segment/SKILL.md"
need "value names its output" "research/value.md" "$k/value/SKILL.md"
needs "value names its score and its first question" "$k/value/SKILL.md" "importance x (1 - satisfaction)" "What before"
needs "prototype names its files and feedback rule" "$k/prototype/SKILL.md" "prototype/index.html" "prototype/test-script.md" "feedback.md" "describe_capabilities" "read-only sub-agent" "Experiment: accepted" "codex exec" "feedback-raw/" "the test has run"
exit "$((fails > 0))"
