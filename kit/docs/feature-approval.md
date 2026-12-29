# Approval of a docs request

`kit-bin/host/feature-approval ID REQUEST` answers one question: did a configured approver accept exactly these files? The other feature docs commands call it. A card, a file, a merge or a local note is no approval, and a new revision needs a new one.

## Who can approve

`feature_docs_approvers` in the committed `agent-kit.json` lists numeric user IDs of the code host. The list on the development branch counts, so an edit in one clone adds nobody. A switch to private mode drops the list, and older publications keep the list they were merged under. The commands that print an ID are in the `scaffold` skill's `references/options.md`, "Feature docs".

```json
{ "feature_docs": "shared", "feature_docs_approvers": [1234] }
```

## What it checks

- The request is merged into the development branch, and its description has one `Feature:`, one `Spec:` and one `Plan:` line that fit the item.
- Both files are valid at the merge commit and equal to the files at the request's head. A host may delete the branch of a merged request later. Then the host's own record of that head is read.
- Neither file changed on the development branch since. `--historical` leaves this out, for a release.
- An approver's latest review accepts that head, and no approver asks for changes.
- The host shows the spec at the merge commit. The link it prints comes from the host's own address.

`--open` checks a request before it merges. The landing check uses it.

## When the host cannot say it

Two cases need a yes in chat, on the machine that receives the item. The agent shows the item, the files and the full head, and passes that head as `--owner-head SHA` after the owner's yes.

- The host lists who approved and when, without the commit they saw. The approval on the host is needed as well, and it counts only when it came after the push of that head, not at the same moment. A host that does not say when either cannot be used for shared docs.
- The approver opened the request. Many hosts refuse an author's own approval, so the yes in chat takes its place.

On these hosts the hourly merge leaves a docs request to the owner, because nobody is there to say yes. A repository without change requests cannot use shared mode.

Exit codes: 0 verified, 1 refused with the reason, 2 a usage error.
