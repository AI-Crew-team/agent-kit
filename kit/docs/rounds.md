# Interview rounds

How to question a person about a plan until every choice that matters is made, in short batches of proposals called rounds. This file covers the talk only: change no file or outside tool because of it. The skill that loaded it decides what happens to the answers.

## 1. Read before you ask

Send a read-only helper agent through the project docs and the code the plan touches. Wait for its report before the first round. Ask it to sort every open point:

- **Answered.** The project already decides it. The helper names the file and line.
- **Yours.** The evidence favours one answer, and changing it later is cheap.
- **Theirs.** Everything else.

Open the first round with the answered points, one line and one source each, so the person can catch an outdated one. Never ask what the project already answers. With nothing to look at, say so and start.

## 2. Choose what to ask now

List the decisions and what each one waits for. Take a waiting list for a pottery class:

- A: who gets a freed place?
- B: how long is an offer held?
- C: may one person wait for several classes?

B matters only if A is "offer it to the first in line". Ask A and C now and hold B. An answer to A may remove B or raise a new decision. Repeat until nothing is open.

- Ask only what is ready: no item may depend on another item in the same round.
- Put first the item whose rejection would change most of the plan.
- Drop an item when no answer to it would change anything.
- Eight items is the limit. Move the rest to the next round, and do not settle one yourself to make room.

**Costly to undo goes to the person**, as an item and never under My calls, even when the round is full. Signs: existing data must be converted, other people's code depends on it, it costs money, or users have learned to rely on it.

## 3. Send the round

```text
I read your reply as: 1 and 2 accepted, M1 rejected, so cancelled classes stay visible. Still open: 5 decisions.

**3.** I will offer a freed place to the first person waiting and hold it for them. Source: docs/booking.md:22.

Alternatives:
- **3a** Offer it to everybody waiting. The first to accept gets it.
- **3b** Book the first person in without asking.

**4.** I will let one person wait for several classes. Source: `guess`. Cost: popular evenings fill with people who hold two places.

Alternatives:
- **4a** One class at a time.

**My calls**
- **M2** Show the list in joining order. Source: signup/list.ts:14.
```

Send it as Markdown, outside a code block.

- An item is one line that says what you will do, so "yes" is enough to accept it. Options sit below it, one per line, as in `kit-docs/choice-block.md`.
- Every item and every call names its source. With no source, put `guess`.
- Name the real cost when there is one, and do not make an option sound foolish. A proposal must be easy to refuse.
- Leave reasons out until asked. An item that is costly to undo may carry a reason of a few words.
- My calls come last. The person can refuse them.
- Numbers of items and calls run on through the whole session. Never use one twice.
- The round is the whole message, with no progress report. Send it, then stop and wait.

## 4. Read the reply

| Reply | What it does |
|---|---|
| `yes` | Accepts every item and every call. |
| `yes but 3b` | Accepts all, with option 3b for item 3. |
| `M2 no` | Rejects that call. It returns as an item unless the person said what they want. The items stay open. |
| An answer that fits no option | It is the decision. Repeat it in your own words in the next round. |
| A question | Answer it. The item stays open and returns in the next round. |
| "You decide" | It becomes one of My calls. If it is costly to undo, name the cost and ask for a plain yes to your proposal. |
| "I don't know" | Offer to look up the fact that would settle it, or propose the option that is cheapest to change. |
| A "yes" that could mean two things | Take only what is certain. Ask about the rest. |

An item the reply skips is still open unless the person accepted the rest.

Start the next round with how you understood the reply and how many decisions are open.

When an answer changes an item, check everything that depends on it, wherever it stands in the list. Ask again about the points that moved, and leave the others alone.

When two answers contradict each other, quote both and ask which one holds.

Do not edit or add to a round after you send it. New knowledge goes into the next one. If it contradicts an accepted answer, reopen that point under a new number and say what you found.

## 5. Look up facts along the way

You find facts: what a file says, what a tool does, what the tracker holds. The person makes choices. Give each lookup to a read-only sub-agent that gets only its question.

A running lookup holds back only the items whose question or proposal it could change. Send the others now.

## 6. Close with the playback

When nothing is open, send one message:

- one line per decision, with "my call" on yours and "you chose otherwise" where the person overruled your proposal
- what is out of scope

End with: "Does this match what you decided, and is anything missing?" Only a clear yes to this message closes the session. Silence does not, and neither does a yes to something else. After a correction, send the playback again.

**When the person stops early** or the answers turn short and careless, offer to close. Send the same playback with a list of open points, each with your proposal and what it blocks. An open point stays open.
