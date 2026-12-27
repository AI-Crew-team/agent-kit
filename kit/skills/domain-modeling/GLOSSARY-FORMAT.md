# Glossary format

A glossary tells the test author, the builder and the reviewer which word to use and what counts as one. Write each entry so that they need not ask.

## The file

Open with the area's name and one or two sentences on what it covers and why it exists. Then list the terms.

```markdown
# Shelter care

Everything that happens to an animal between its arrival and its departure. It exists so that staff on any shift know what each animal needs today.

**Resident**:
An animal the shelter is legally responsible for, whether it sleeps in a kennel or in a volunteer's home. It stops being one when an adopter or owner signs for it, or when it dies.
_Avoid_: inmate, guest, stock

**Stray hold** (de: Fundfrist):
The period in which a found animal's owner can still claim it, so nobody else may adopt it. An animal handed in by its owner has none.
_Avoid_: quarantine, waiting time, Wartezeit
```

Keep the marks exactly so: the term in bold, a colon, the meaning on the next line, `_Avoid_:` on the line after it. Agents search for `_Avoid_`. Leave that line out when there is no rejected word. Add subheadings only when a long list has clear groups.

## Which words get in

Ask whether a good developer who joins from another company would guess the meaning right. If yes, leave the word out. "Retry", "session" and "admin user" stay out even if the code uses them on every page. "Resident" goes in, because a newcomer would leave out the animals in volunteers' homes.

A common word goes in when this project narrows it. "Intake" could be any arrival, but here a birth in the shelter counts as one too, and only the glossary can say that.

## Writing the entry

- **Pick one word.** Put every competing word on the `_Avoid_` line. "Resident or guest" leaves the choice to each reader, and the code ends up with both.
- **Two sentences at most.** Say what the thing is. Leave out what the software does with it, since that changes more often than the meaning.
- **Give the deciding condition.** A role, state or event is often clear only through the condition that makes something count. Name it, and name the near miss that does not count.
- **Terms in the code's language.** If the owner speaks another one, add the owner's own word after the term with its language code, as in `**Stray hold** (de: Fundfrist):`. Other words the owner uses for it go on the `_Avoid_` line. A later session can then match what the owner says to the term.

Weak:

```markdown
**Foster**:
Handles fostering. Stored in `placements` with type 2, and sends a reminder email every week.
```

It repeats the word, describes the software, and leaves open whether a foster is a person, a home or a stay.

Repaired:

```markdown
**Foster stay**:
A period in which a Resident lives in a volunteer's home while the shelter stays responsible for it. A trial week with a future adopter is not one.
_Avoid_: foster, placement, temporary adoption
```

## One area or several

One glossary per repo is the default. If `GLOSSARY-MAP.md` stands at the root, the repo has several areas and the map says where each glossary is. If there is only a root glossary, there is one area. If there is neither, start `GLOSSARY.md` at the root with the first settled term.

The map lists the areas, then how they depend on each other: who sends what to whom, which types they share, and which words change meaning at the border.

```markdown
# Glossary map

## Areas

- [Care](src/care/GLOSSARY.md): keeps each animal healthy and housed.
- [Adoption](src/adoption/GLOSSARY.md): finds a home and checks that it fits.

## Between the areas

- Care sends "cleared for adoption" to Adoption. Adoption never reads medical notes.
- Both share the type `AnimalId`.
- "Case" is one illness and its treatment in Care, but one person's application in Adoption. Across the border, say "medical case" or "application".
```

Before you write a term, work out which area the talk concerns. If the subject fits two, ask the owner.
