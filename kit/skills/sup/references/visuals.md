# Use a picture

For the long form, when screenshots exist or a picture would explain a change faster than text. A picture here is a screenshot, a Mermaid diagram or a chart of real figures. A table is text.

## When it helps

| Use a picture for | Use text for |
|---|---|
| How the parts of a system or design connect | A list of states |
| Change requests that depend on each other, with the state of each | A list of decisions |
| A fix, before and after | Things with no link between them. Boxes without arrows are a list |
| Alternatives next to each other | One number, or two |

Test it by covering the picture. If the text loses nothing, delete the picture. If the picture tells it better, delete the sentence. Each fact appears once, in one or the other.

## Screenshots

For a change people can see, show the image itself, not only a link to it. If nobody captured one, say so on that change's line and describe the difference: "No screenshot. The total now sits above the pay button, not below it."

Check that the picture shows the present state. A screenshot from before the last fix misleads more than none.

## Diagrams

Keep to about 6 boxes and 8 words per box. If you need more, you are drawing how it was built, not what they must know. Label boxes with everyday words, and put the state in the box:

```mermaid
flowchart LR
  a["Save the address: live"] --> b["Suggest it at checkout: needs your approval"]
  b --> c["Edit saved addresses: waiting"]
```

## When images or Mermaid do not display

- For an image, give its full path and describe what it shows.
- Use a Mermaid block only where the chat renders it. Elsewhere, draw a small text sketch:

```text
Save the address (live) -> Suggest it at checkout (needs you) -> Edit saved addresses (waiting)
```

## Nothing invented

Plot only figures you looked up. Do not draw a screen that was never captured, not even as a sketch of how it probably looks. Open or list each file and link before you point to it.
