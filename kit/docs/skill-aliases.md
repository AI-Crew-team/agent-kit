# Your own names for skills

A profile installed with a brain (`install --brain DIR`) can call any skill by a second name. The kit name keeps working: kit text, other skills and the hooks use it.

## Add an alias

1. Open `skill-names.tsv` in the brain folder. Create it when it is missing. The brain folder is the `BRAIN_DIR` value in the profile's `settings.json`.
2. Add one line per alias: the skill's name, a tab, your name. Lines that start with `#` and blank lines are skipped.

   ```
   # kit name<TAB>own name
   planning	plan
   playtest	ship
   ```

   The first column is a skill the profile has: a kit skill or one in the brain's `skills/`. The second column uses lowercase letters, digits and hyphens. A real tab separates them; spaces do not.
3. Run `kit/bin/install --profile DIR` again, from the same kit copy that installed the profile; it remembers the brain. The plan prints `+ skill-alias skills/<own name>/SKILL.md` for each new alias.
4. Start a new session and type `/<own name>`, with the same arguments the skill takes.

## What install writes

Each line becomes `skills/<own name>/SKILL.md` in the profile. That file tells the model to read the original `SKILL.md` and follow it, so kit updates reach the alias with no new install. The alias has `disable-model-invocation: true`: it appears in the `/` menu, and the model never picks it on its own.

The `next-step` hook treats a typed alias of `/planning`, `/build`, `/playtest` or `/release` as that stage. Agents still name the kit command in a stop block.

## Change or remove an alias

Edit or delete the line, then run install again. A deleted line removes its alias folder. An alias file edited by hand is a conflict at the next install: move it away, or undo the edit.

## When install refuses

Install changes nothing and names the line when:

- the first column names no installed skill
- the second column is already a skill's name, or is used on two lines
- the second column has characters other than lowercase letters, digits and hyphens
- the line has no tab

Fix the line and run install again.
