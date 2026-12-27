# The design item

The skill files this item when the person wants to settle the look before building, under the title "Pick the visual direction". It comes after the must-do items and before "Set up deploy and smoke checks". Its body is the text below, copied as it stands, so the item is complete in a project that has no prototype tool. Size it M.

## Item body

Goal: choose how the main screen looks and works, by trying three real variants.

Question first. Before building anything, write down the question the prototype answers in one sentence, for example "Should the first screen show a list, a board or one big action?". Put it at the top of the prototype's notes.

Build three variants. They differ in structure: layout, information hierarchy and main action, not only in colour. If two variants look alike, redo one of them with a rule that bans what the other uses (no card grid, say). Give each a letter, A, B and C, and a short name.

Where the variants live depends on the platform.

- Web: the variants share one route and switch with a `?variant=` parameter in the address. A small switcher fixed at the bottom of the page changes the parameter, and the arrow keys do the same. Hide the switcher in a production build.
- Desktop: three windows or screens behind a switch, built in a throwaway branch. The switch is a menu entry or a keyboard shortcut.
- Mobile: three screens behind a switch, built in a throwaway branch. The switch is a button on a debug screen.

Rules for the variants:

- Use the project's real data and real page, so each variant sits next to the rest of the app and not in a vacuum.
- Read only. A variant that has to write data points at a stub.
- No tests and no error handling are needed. The variant code is thrown away.

Finish:

- The owner flips through the three and says which wins and why. Taking the header from one and the list from another is a normal answer.
- The winner and the notes on why it won land as `docs/design/<N>-direction.md`, where `<N>` is this item's number.
- The losing variants are deleted before the item lands, and so is the switcher. The prototype's own code never goes into the dev branch. Keep it on the throwaway branch only if the owner says so.
- Building the real screen from the winner is a separate item.
