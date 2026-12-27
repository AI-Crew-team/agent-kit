# Review a skill before it ships

Run the linter first: it checks names, lengths, links, leftover placeholders and file permissions. These questions need judgement. Answer each by pointing at a line or showing a result. "Probably" counts as a no. Repair every no before the skill ships.

## Starting

- Take the requests the person gave you and cover the skill's name. Do their words lead to this description?
- Which installed skill comes closest? Write one request that belongs to it. If either description could claim that request, change both.

## Doing the work

- Read the steps as an agent that saw none of the conversation. Where would you have to ask?
- Does work that never varies run from a script? Look for a step that spells out several commands with nothing to decide between them.
- Does each extra file have a step that opens it, and does that step say in which case?
- Can the agent settle each "Done when" by itself, with something it can run or look at? "The person is happy" needs an approval step instead.
- Is each thing called by one name in the steps, the scripts' messages and the file names?

## Preventing damage

- Find every point where something leaves this machine: a push, a message, an upload, a purchase, a change on a server. Is there a preview and a stop for approval before each?
- Does each forbidden outcome from the interview appear, at the step where it could happen or in the gotchas?
- Does each gotcha say what you would see and what causes it? "Watch out for the cache" says neither.
- Does any test or check in the skill perform a real release or send a real message? Replace it with a preview or a throwaway target.
- Are all files free of secrets and personal data, including examples and sample output?

## With the person

- Which line would they cut? Which mistake would they still expect a new colleague to make? Add the second to the gotchas.
