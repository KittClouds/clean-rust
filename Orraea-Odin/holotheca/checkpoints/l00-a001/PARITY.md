# Parity

The Python engine (`oracles/reference.py`) was written from `fixtures/SEMANTICS.md`: dicts and sets, no indexes. When the two
disagree, neither wins by default. The page decides, and this table records who was wrong.

| Date | Found by | Disagreement | Wrong | Settled |
| --- | --- | --- | --- | --- |
| 2026-12-23 | WITNESS audit in the benchmark, 100,000 associations | Lookups could miss triples after a page split | Native | `falling-keys.trace` reproduces it; see DISCOVERIES 1 |
| 2026-12-23 | The verifier itself | 11 of the 12 kill rounds ran on a trace that the harness had overwritten | Harness | Traces have their own names, and a round now fails unless the kill lands mid-run |

**One author.** The same AI wrote the page, both engines and the checks in one sitting. The Python engine shares no code or layout
with the native one, but it can share a misreading. The owner's own inspection is the independent one.

## Using it

```text
python -B oracles/reference.py <trace>                       the expected result
holotheca trace <folder> <trace>                             the native result, same format
python -B oracles/verify_l00.py <holotheca.exe> <folder>     random traces, recovery checks, kills
```

`oracles/disk.py` reads `snapshot.holo` and `journal.holo` without the engine: `disk.load(folder)` returns the state.
A trace that disagrees is cut down and kept under `<folder>/failures`.
