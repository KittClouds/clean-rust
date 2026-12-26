# WALSHVEIL

Exact control of interference between blocks, for operators that can only be called. Integers only. Editions
WALSHVEIL-A001 and WALSHVEIL-Ω-V2 in one package. Standing: proposed, HOLD.

Take an input split into blocks and an operator `F`. Negate some blocks, call `F`, negate the same blocks of the answer,
and average over a schedule of sign patterns. What block `j` contributes to block `i` then cancels unless the two blocks
have the same label. Distinct labels leave exactly what each block does to itself. Keeping all answers instead of the
average gives every interference channel, one per XOR of two labels.

| Faculty | File | What it does |
|---|---|---|
| PINCH | `src/wv_pinch.odin` | block projection from 2^m calls; also masking and isolation |
| NORMLOCK | `src/wv_normlock.odin` | operators with a gain that ignores block signs, such as RMSNorm |
| SPECTRAL | `src/wv_fwht.odin` | all channels, inverse, weighted channels |
| CHROMATIC | `src/wv_chromatic.odin` | far fewer calls when a certified graph says which blocks interact |
| CODEVEIL | `src/wv_codeveil.odin` | labels from codes, which remove products of several blocks |
| HOLO_DEMUX | `src/wv_holo.odin` | many items in sign-coded sums, and back |
| PARALLAX | `src/wv_parallax.odin` | checks a declared graph with other schedules and locates what is missing |
| PRISM | `src/wv_prism.odin` | only the channels asked for |
| AEGIS | `src/wv_aegis.odin` | energy balance, frame identity, loss and repair |
| RENT | `src/wv_rent.odin` | cheapest legal route, with fallback |

`cold/` stores a half-finished schedule and lets another process finish it. The core in `src/` imports only
`core:math/bits`, never allocates, and has no float, division or remainder. Storage uses the Mnemosyne format from
`../mnemosyne-bc01`, read only.

## Use

`project_blocks` in `src/wv_rent.odin` is the usual entry: give it an operator with its contract, a partition and an
input, and read the block projection from `w.out` and the claim from the receipt. For single steps, see
`tests/wv_test.odin`.

Read `status` before using a result:

- `CERTIFIED_EXACT`: exact, given that the operator's contract is true.
- `CERTIFIED_CONDITIONAL`: exact if the declared graph is complete (or, for frames, if they arrived unchanged).
- `PARTIAL_SHIELD`: the exact average, of an operator for which that is no block projection. `shift` is the
  denominator's power of two.
- `UNRESOLVED_AUDIT`: some blocks under a shared label were zero, so nothing was learnt about them; see `coverage`.
- `REFUSED_*`: no result.

## Build

```powershell
.\build-wv.ps1
```

It checks the donors, builds, tests, times, runs the gates twice, damages the stored files, runs the independent checker
and the deliberate faults, and seals. Output goes to `C:\orraea-odin-target\walshveil`. `-SkipFaults` is quicker and does
not seal.

Results are in `RESULTS.md`, limits in `LIMITS.json`, what did not work in `NEGATIVE-RESULTS.json`.
