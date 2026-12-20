# GR05 Stage 0: reproduction of the handoff controls

Campaign `grimoire-gr05-autodidact-v01`, package `AD-DF-01`. Packet: `D:\1Download\GR05-AD-DF-01-Deep-Forge-Handoff` (proposed, not dispatched). Owner GO recorded in the session.

## Inputs verified

- `SHA256SUMS.txt` (9 files) and `AD-deep-forge-SHA256.txt` (4 files): all OK on the original packet, on `packet-original/`, and on the working copy `stage0/`.
- Python 3.13.15 (the README requires 3.10+). Standard library only; the packet imports nothing else.
- Each script reads only its own directory and the sibling control it names. None touches the network, a subprocess or a native binary. Read in full before running.

## Procedure

1. `packet-original/`: verbatim copy of the packet, preserved and not run.
2. `reference/`: copies of the three reference result files, preserved and not run.
3. `stage0/`: disposable working copy. Run in the README order with `python -I -B`:
   `AD-law-development-control.py`, then `AD-law-batch-control.py`, then `AD-dive-controls.py`. All exited 0 in about four seconds with empty stderr. Each rewrote its result file (timestamps 12:49:51–12:49:53).
4. `tools/compare_reference.py reference stage0`: compares deterministic fields, excluding any key containing `elapsed` or `seconds`.

## Result

| File | Deterministic comparison |
|---|---|
| AD-law-development-control-results.json | identical |
| AD-law-batch-control-results.json | identical |
| AD-dive-controls-results.json | identical |

Total deterministic differences: 0. Timing fields differ between runs, as expected, and are excluded.

## Reproduced figures quoted by the plan

| Plan statement | Regenerated value | Check |
|---|---|---|
| 41 selected rules shared by incremental and batch | 41 shared rule strings (13 stage 1 + 28 stage 2) | reproduced |
| 912 incremental constructions | 189 (stage 1, budget 5) + 723 (stage 2 with prior) = 912 | reproduced |
| 2283 batch constructions | 2283 | reproduced |
| 14028 memoization constructions (4 variables, size 9) | 14028 (`exact_signature_dp`) | reproduced |
| 19636 learned-rule enumeration | 19636 (`learned_generations_1_2`) | reproduced |

## Independent checker

The development control verifies each proposed rule by truth table (`scalar`), separately from the packed bit signature used for grouping. It asserts equality on every world of the 3-variable universe before a rule is added. This is an exhaustive check within scope, not a proof for larger universes.

## Gaps recorded, not fabricated

- **Native bridge:** not exercised. The packet is standalone Python. The frozen K0 kernel (`grimoire-k0`, in `experiments/grimoire-gr00-sisa-kernel-v01`) has a native consumer example, but no bridge from this packet to it exists. Any native run requires owner-authorized engineering, which the packet itself flags.
- **Expanded comparators:** the packet has no matched-budget flat expanded search (C1), no exact memoization with extraction (C2), and no guard grammars G2/G3. These need sidecar code and are not part of Stage 0.
- **Stage 0 is reproduction only.** It is not evidence of capability and has no independent holdout.

## Custody

The append-only ledger is `custody/attempts.json` (entry `stage0-a001`). Registration goes through the Workbench route in the same ledger's `manifests/library/REGISTRATIONS.json`. The results files in `stage0/` are regenerated and not promoted.
