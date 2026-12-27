# Portable task handoff

Copy this template into the next session and fill in the fields for one task and one role. Keep the complete handoff in the project workspace. Send external chat only the minimum material approved for that service, such as a redacted diff, a synthetic example or a short test excerpt. Remove credentials, customer data, private URLs and paths, unrelated files and transcript history. When the real task ID or revision is sensitive, use placeholders in chat and keep the exact mapping locally.

## Choose how to run the task

- **Claude Code** can run the installed slash skills against the checkout and use configured hooks and roles.
- **Codex** can run its installed typed skills, such as `$planning`, `$build` and `$playtest`, using the checkout and role instructions. It lands on the owner's typed "merge"; headless delivery hands the reviewed revision back to the owner.
- **Grok** runs the installed typed skills, such as `/planning`, `/build` and `/playtest`, the same way Codex does, and lands on the owner's typed "merge".
- **Chat-only or manual use** works by pasting the approved handoff into a session, for example with ChatGPT or Gemini. Use the same manual exchange with any other agent without a verified kit integration. Ask for the output the session can produce and run any remaining checks in the trusted checkout. T3 is an optional session surface. Confirm which checkout, tools and permissions the session actually has.

Use separate sessions for the test author, builder and independent reviewer when scope calls for those roles. The test author records the intended failure before the fix. The builder makes the change. The reviewer examines the resulting revision and evidence. Record each role's output in the same task handoff.

## Copyable template

| Field | What to record |
|---|---|
| Task and role | Exact tracker ID, current stage, assigned role and requested outcome |
| Revision | Base commit and full reviewed commit ID when available. If the work is uncommitted, identify the exact diff and mark the final revision pending. |
| Scope | Allowed files or behavior, excluded work, constraints and affected users |
| Examples and checks | One representative input and expected result, observable acceptance criteria and a failure case with its expected result |
| Inputs | Approved requirements and the smallest relevant diff, fixture or output excerpt |
| Capabilities and limits | Checkout and write access, available tools, network access and actions allowed in this session |
| Evidence | Commands actually run, revision or artifact tested, relevant tool and runtime versions, exit codes and observed results |
| Unverified claims | Checks skipped or unavailable and what the next session must verify |
| Output | Requested patch, test proof or review findings, plus remaining work and the next command if known |
| Stop and owner decisions | Stop when the assigned output is delivered, a prerequisite is missing or the reviewed revision changes. Leave merge, tag, push and deploy decisions with the owner. |

Return review results for the exact input supplied. If the revision changes, request a fresh review before acting on an earlier decision.
