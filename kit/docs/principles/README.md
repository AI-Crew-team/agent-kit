# Principles

Short files that help an agent make one decision at one step of its work. A skill or agent names the file at that step, as `kit-docs/principles/<file>` in the agent config folder. Open only the file your step names.

| File | What it helps you decide | Who reads it |
|---|---|---|
| [fix-root-causes](fix-root-causes.md) | Does this fix treat the cause or hide it? | `reviewer` agent |
| [boundary-discipline](boundary-discipline.md) | Does this check, or this logic, sit in the right place? | `reviewer` agent |
| [subtract-before-you-add](subtract-before-you-add.md) | What should this change have removed or never written? | `reviewer` agent |
| [sequence-verifiable-units](sequence-verifiable-units.md) | How big is each slice, and which goes first? | `planning` skill |
| [type-system-discipline](type-system-discipline.md) | Which types stop a wrong value from compiling? | `planning` skill |
| [explain-the-number](explain-the-number.md) | Can I trust and report this measurement? | `diagnosing-bugs` skill |

The project's instructions and the owner's rules win over these files. Each file also names a case where its advice does not apply.
