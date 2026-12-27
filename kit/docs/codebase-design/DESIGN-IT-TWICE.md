# Design it twice

Use this when the short procedure in [README.md](README.md) left a costly decision open, or the owner asked for alternatives. A first design is seldom the best available, and another costs little before code exists.

## 1. Tell the owner the problem

In plain words, give:

- the modules involved and who owns which state now
- what any answer must satisfy
- the dependencies, each with its category from [DEEPENING.md](DEEPENING.md)
- a small code sketch that makes the limits concrete, labelled "not a proposal"

Then carry on without waiting.

## 2. Start the agents

Start at least three at once, so that none sees another's answer. Write each its own technical brief: file paths, how the code is coupled, dependency categories, and what to hide. Point each to the words in `kit-docs/codebase-design/README.md` and to the project's glossary (`GLOSSARY.md`, or where its `AGENTS.md` says). They edit no files.

Give each a different goal:

- **Fewest entry points.** One to three, each doing a whole job.
- **Room to extend.** Many uses, including future ones.
- **Effortless common call.** Rare cases may take more work.
- **Ports for the outside.** Only when the module depends on something outside the process.

If two results share state owners and seams, they count as one. Send one back with a constraint that rules that shape out.

## 3. What each returns

1. The full interface: types, rules, call order, failures, configuration and speed.
2. A sample call from a real caller in the code.
3. What it hides.
4. How it handles each dependency, with its adapters.
5. Where the design is strong and where it is weak.

## 4. Compare and recommend

Check each design against the requirements from step 1 and drop any that fails one, saying which. Show the designs one after another. Then contrast them in running text on depth, locality, seam position and state ownership. Show the hardest real caller under each, since an easy call seldom separates them.

Recommend one and give the reason. You may combine designs when the parts fit without giving any state a second owner. A neutral list of options fails the task. Say what new fact would change your choice, so the owner knows what to challenge.

Record the choice as the short procedure does: signatures, and one line for why each other design lost.
