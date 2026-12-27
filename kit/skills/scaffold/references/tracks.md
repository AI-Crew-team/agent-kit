# Tracks

The first question of every run, before the mode and before step 2, is "Do you write code yourself?". `scripts/track.sh open` decides whether to ask: it prints the question and exits 3 when the profile has no saved track, else it prints one line that names the track and how to switch. Print that line as the run's first message and ask nothing.

- A yes saves `technical`, a no saves `non-technical`, through `scripts/track.sh set`. "I'm not sure" gets the non-technical track for this run only and is not saved.
- "Switch" in the person's reply changes the track for this run. "Switch for good" also saves it.
- Adapt mode asks the same question and reads the same saved track.
- The track changes how you ask, never what the script does. The answers file is the same on both tracks.

## Non-technical track

Ask only these product questions, one per message, in the question format of `SKILL.md`. Each ends with "I'm not sure" except the free-text ones. The beginner assumption of `SKILL.md` applies here: explain a term in one sentence the first time it appears.

- Q1. What should the app do, in one sentence?
- Q2. Who will use it?
- Q3. On which devices should it work: a phone, a computer, a browser, or several?
- Q4. Do people need to sign in?
- Q5. Will it take payments?
- Q6. What data should it keep about people or their work?
- Q7. Does it need more than one language for its users?

Everything technical is picked by you from [stacks.md](stacks.md) and [options.md](options.md): the platform, the stack, the hosting and the tools. Report it in one plain sentence ("I will build it as a website that works on phones, kept in a private repository on GitHub"), with no product or tool names beyond the code host, and ask for a yes. Write the chosen stack into the project's docs, so the next person who reads them finds it. The audit of an existing project reports only critical problems and large proposals, in plain words.

## Technical track

Ask the technology questions (platform, stack, code host, tracker, hosting, mutation testing) one per message. Each accepts "you pick", which gives the recommended row or the house default; show what was picked in the playback. Skip the one-sentence explanations of terms. A question may name libraries, languages and tools.
