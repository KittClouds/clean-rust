# foundry-syntax a002

Copy of `foundry-syntax` with a different rule for linking calls. The original is unchanged. Package name: `foundry_syntax_a002`.

| Fault | Before | Now |
|---|---|---|
| A call was linked to every symbol with that name and marked resolved | 2.4 million links at 2,000 files | 42,000 links; one definition or none |
| Callers were not linked again when a definition moved, or if its file came later | link lost | links follow; the same result in any order |
| Names inside comments and text counted as calls | counted | ignored |
| `//` or `#` inside text was taken for a comment | the change was missed | seen as a change |
| Repeated names in one file (Rust `fn new`) became one symbol | one kept | all kept |
| `line_start` was a byte position | byte position | line number |

How a call is linked (names only, no types):
- Odin `f(`: the same folder. `x.f(`: the only `f` in another folder.
- Rust, Python: the same file, then the same folder, then the only one in the tree.
- A match in the same file or folder is `Structurally_Resolved`; a single match further away is `Syntax_Observed`. If several fit, no link is made. So some real calls have no link.

`pharos-graph` never drops replaced evidence, so the graph is built again once more than half of it is dead.

Measurements, limits and tests: `foundry-search-a002/README.md`.
Status: proposed, HOLD. AI-only review.
