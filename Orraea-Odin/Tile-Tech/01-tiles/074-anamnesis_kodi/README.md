# ANAMNESIS-KODI a001

Two questions in one integer library in Odin. What was there before (which origins fit what is left, and which questions
settle it fastest)? And how is damage undone (two stabilizer codes and a nonlinear codebook)? State vectors use exact
numbers in Z[ζ₈, 1/√2], up to 7 qubits. No rounding anywhere.

This is classical computation. It uses no quantum hardware, claims no speedup, and does not claim that the codebook beats
linear codes; it does not (see limits). Status: **proposed / HOLD**, written and reviewed by one AI, nobody has verified it
independently.

## Use

```odin
import ak "../anamnesis_kodi/src"

st: ak.State
_ = ak.code5_encode(&st, 3)               // logical (1, zeta^3) in the five-qubit code
_ = ak.apply_pauli_str(&st, "IIYII")      // one fault
syndrome, status := ak.code5_repair(&st)  // 7, OK_REPAIRED

book: ak.Codebook
census := ak.census_run(&book, 16)        // smallest distance 15, radius 7

ch := ak.chain_init()
receipt := ak.op_decode(&ch, &book, received, census.radius)   // 64 bytes, chained to the receipt before
```

Always look at the returned status. A refused gate leaves the state unchanged.

```powershell
.\build-ak.ps1                    # everything, about two minutes
.\build-ak.ps1 -VerifyManifest    # compare the files with the manifest
```

The program goes to `C:/orraea-odin-target/anamnesis_kodi/ak.exe`: no argument runs the gates, `--timing` measures,
`--byte-flip` must end with exit code 4, `--tamper-sweep` changes every byte of the snapshot. `--out DIR` sets the folder.

## What the gates show

| Gate | Result |
|---|---|
| AK-G1 | phase-flip code 32 of 32 repaired, a bit flip slips past; perfect code 128 of 128; XXIII has syndrome 9 and ruins all 8 states |
| AK-G2 | ZIIII (5) and YIIII (13) turn D0 into 0/16, repair on the partner alone gives 16/16, projection gives 16/32 |
| AK-G3 | smallest distance 1, 3, 16, 14, 15 after 2, 4, 8, 12, 16 steps; no reversal error; 7 flips repaired, 8 flips tie or mislead |
| AK-G4 | exact ≤ greedy ≤ fixed in all 500 cases; true origin in 32 of 32 fibers |
| AK-G5 | chance of agreement in Z, X, Y: BRANCHED 1, 1/2, 1/2; SCRAMBLED 1/2, 1, 1/2; PARITY 1/2, 1/2, 1/2 |

AK-G0 (hygiene, memory, equal runs) and AK-G6 (refusals, Python check, damage, timing, manifest) are in
`ANAMNESIS-KODI-A001-RECEIPT.json`, with all counts. `oracles/verify_ak.py` recomputes the results with other methods; the
195,840 worst-direction repairs in AK-G3 run in the program only.

## Limits worth knowing

- **greedy ≤ fixed is not a law.** It held in all 500 cases, as specified. But the ten candidates 38, 42, 1, 12, 32, 13, 34,
  51, 20, 8 with 6 questions need 5 questions with greedy and only 4 in the fixed order. AK-G4 contains this case. Only
  exact ≤ greedy and exact ≤ fixed always hold.
- **Two faults are never noticed by the five-qubit code.** All 90 double faults look like a single one, and the repair adds
  a wrong logical operation. XXIII changes all 8 test states; 60 of the 90 leave 2 of the 8 unharmed, up to a global phase.
- **D0 = 0/16 is a flipped phase, not lost coherence.** S is still in a pure state, only the opposite one. X faults on the
  partner do no harm even without repair.
- **The trial operations know the answer.** `REFUSED_CORRUPTED` after a wrong repair comes from comparing with the encoded
  state. A real decoder has no such reference: `code5_repair` reports `OK_REPAIRED` for XXIII.
- **The codebook is no good code.** 256 words of 64 bits at distance 15 or 16; the extended BCH code with 1,024 words of 64
  bits has distance 28. More steps do not mean more distance: 16 after 8 steps, 14 after 12.
- **Up to the radius a repair is right, beyond it nothing is promised.** 8 flips after 16 steps can be repaired to the wrong
  origin with `OK_REPAIRED`.
- **The quick check finds accidents, not forgeries.** Whoever knows the rule can write any codeword; 1 to 16 flips are enough.
- **PARITY hides S from any five fragments together**, checked on their joint density matrices. All six reveal it.
- Questions: at most 12 candidates and 16 questions. Fibers: at most 12 erased cells.
- The norm check sees no wrong signs; the stabilizers do. Snapshots show damage, not forgery: the digest has no key.
- "No divide" is checked in the source, not in the machine code.

## Files

`src/` library, `cold/` snapshot format, `cli/` gates and timing, `tests/` unit tests and planted faults, `oracles/` the
Python check, `receipts/` results of the final run and the list of failed attempts. Arithmetic, chain and snapshot code
started as a copy of ENTROPIA a001; nothing is imported from it.
