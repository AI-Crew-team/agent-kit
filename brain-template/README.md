# Your brain

A private folder of Markdown notes that your coding agents read in every project. It starts empty and fills as you work.

## Set up

The `agent-kit` command makes this folder at `~/brain` and connects your accounts to it. For another folder or another account, see [Choose a brain](https://github.com/AI-Crew-team/agent-kit/blob/main/docs/guide.md#choose-a-brain). Then there is nothing to do here.

To set it up from a [clone of the kit](https://github.com/AI-Crew-team/agent-kit) instead, run these from the root of the clone. Change the paths if you keep the brain or your agent's settings elsewhere.

```sh
cp -R brain-template ~/brain
kit/bin/install --profile ~/.claude --brain ~/brain --dry-run
kit/bin/install --profile ~/.claude --brain ~/brain
```

The dry run lists every change first. The install links the four skills below and tells sessions where the brain is. Then start a new session, because an open one does not see the change. For Codex, add `--target codex` and use `--profile ~/.codex`. For Antigravity, add `--target antigravity` and use `--profile ~/.gemini`. For Grok, add `--target grok` and use `--profile ~/.grok`.

If `~/brain` already exists, choose another folder: `cp -R` would put the copy inside it.

Git is optional. With it you can see and undo what agents changed. If you push the folder anywhere, use a private repository.

## Use

| Say or type | What happens |
|---|---|
| "save this to my brain" | `brain-capture` puts one file in `inbox/` |
| `/brain-triage` | sorts the inbox and asks you before it writes a rule |
| `/brain-ask` and a question | answers from your notes, with the file behind each statement |
| `/brain-lint` | repairs the index and lists notes that disagree |

In Codex, type `$` instead of `/`.

Try it now: ask your agent to save a link you like and say why you like it. Then run `/brain-triage`.

## What is in the folder

| Path | Holds |
|---|---|
| `index.md` | one line per file, read at the start of every session |
| `taste.md` | what you like and refuse, with reasons |
| `guidelines/` | your rules for every project |
| `decisions/` | choices, with reason and date |
| `projects/` | one page per project: where it is and how it runs |
| `notes/` | things worth knowing again |
| `sources/` | the originals behind the notes |
| `inbox/` | unsorted items |
| `rules.local.md` | your own rules, added to every session |
| `skill-names.tsv` | your own names for skills, if you want any |

`rules.local.md` starts with two switches: whether agents may save here unasked, and whether they may commit here. Edit them in your own words. After a change to that file or to `skill-names.tsv`, run `agent-kit update`, or from a clone run the install again.

Keep secrets, money and health figures, and facts about other people out of this folder. Agents may repeat what they read here.
