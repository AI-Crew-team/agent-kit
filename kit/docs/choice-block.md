# Choice block

The layout for any message that asks the owner to pick an option. Every skill and stage that offers options uses it: `scaffold`, the interview rounds (`rounds.md`), the stage checkpoints and any other "which one?" question.

## Why a template

Markdown joins consecutive lines into one paragraph. `a) Yes. b) No.` on two lines, or one line, shows as a single run of text in a chat view such as T3 Code, and the recommendation hides in it. A list item per option and a quote for the recommendation render the same in a terminal and in a chat view.

## The block

```text
**Q3. Where should the code live?**

The question, ending with a question mark. A fact the owner needs goes here, in one sentence.

- **a)** Option text. **Recommended**
- **b)** Option text.
- **c)** I'm not sure.

> **Recommended: a**, because <reason in one sentence>.
```

The fence above only marks the template. Print the block as Markdown, never inside a code block, so the list and the quote render.

## Rules

- One list item per option, one line each, a letter in bold followed by `)`. Never put two options in one line or one paragraph.
- Put the word **Recommended** in bold at the end of the recommended option, so the eye finds it in the list. It is the only mark on an option.
- The quote line under the list repeats the letter and gives the reason: `> **Recommended: a**, because <reason>.` One reason, one sentence. A recommendation with no source says `guess` in place of the reason.
- A blank line before the quote and between blocks. A list may follow a one-line lead-in such as `Alternatives:` directly; a list item per line is what keeps the options apart.
- A yes or no question is the same block with `a)` as the yes: `- **a)** Yes, run it. **Recommended**` and `- **b)** Change something. Say what.` Word the question so a plain "yes" accepts the recommendation.
- A question with a closed set of answers ends with `I'm not sure` as the last option, where the skill's own rules ask for it (`scaffold` does). A free-text question (a name, a goal) has no options, so it has no block.
- Bold marks the letter, the heading and the word Recommended. Nothing else in the block is bold. No emoji and no table: a table breaks in a narrow terminal.
- One question per block. A skill that asks several in one message prints one block per question, numbered, with a blank line between them.

## Interview rounds

A round item is a statement, as `rounds.md` says. Its alternatives use the same list, labelled with the item id so a terse reply such as `yes but 3b` still names one thing:

```text
**3.** I will use cursor paging for the list endpoint. Source: api/list.ts:41.

Alternatives:
- **3a** offset paging.
- **3b** no paging.
```

## Where the text goes

The block is the last thing in a message that needs an answer, except a "My calls" list in a round. Nothing follows the quote line.
