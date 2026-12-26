# ENTROPIA a001

Exact integer model of small open quantum systems in Odin: reduced density matrices, step-by-step decoherence, records in
the environment, a decoherence-free subspace and a phase-damping channel. Up to 7 qubits (128 amplitudes), all numbers in
Z[ζ₈, 1/√2], no rounding anywhere.

This is classical computation. It claims no quantum hardware and no speedup. Status: **proposed / HOLD**, written and
reviewed by one AI, nobody has verified it independently.

## Use

```odin
import en "../entropia/src"

st: en.State
_ = en.collision_start(&st)          // |+> on S, six environment qubits in |0>
_ = en.apply_CH(&st, 0, 1)           // S meets E_1
rho := en.reduced_rho_qubit0(&st)    // purity 3/4: rho.pur_u + rho.pur_v*sqrt(2) over 1 << (2*rho.sde)

ch := en.chain_init()
receipt := en.op_collision(&ch, 6, false)   // 64 bytes, chained to the receipt before
```

Always look at the returned status. A refused gate leaves the state unchanged.

```powershell
.\build-entropia.ps1                    # everything, about 90 seconds
.\build-entropia.ps1 -VerifyManifest    # compare the files with the manifest
```

The program goes to `C:/orraea-odin-target/entropia/entropia.exe`: no argument runs the gates, `--timing` measures,
`--byte-flip` must end with exit code 4, `--tamper-sweep` changes every byte of the snapshot. `--out DIR` sets the folder.

## What the gates show

| Gate | Result |
|---|---|
| EN-G1 | purity 1, 3/4, 5/8, 9/16, 17/32, 33/64, 65/128 after 0 to 6 collisions; undoing them restores all 128 amplitudes |
| EN-G2 | six copies: each agrees with S with probability 1; one copy left keeps purity at 1/2; undoing all six restores 1 |
| EN-G3 | the encoded pair stays pure under shared noise for 8 of 8 phases; independent noise drops it to 1/2 |
| EN-G4 | Kraus and Stinespring forms agree on 8 of 8 phases and on the reduced states of random circuits |
| EN-G5 | exponents, coefficients, qubit numbers and norms out of range are refused |

EN-G0 (hygiene, memory, equal runs) and EN-G6 (Python check, damage, timing, manifest) are in
`ENTROPIA-A001-RECEIPT.json`, with all counts. `oracles/verify_entropia.py` recomputes everything with a different method.

## Limits worth knowing

- **"Scrambled" is weaker than it sounds.** After H on every environment qubit, each one agrees with S only half the time,
  as the specification asks. But H only turns the record into another basis: measured there, each qubit still gives S
  without error. `fragment_knowledge` shows this for 6 of 6. The extra arrangement `PARITY` hides S for real: no single
  environment qubit says anything about it, in any basis.
- **Shared noise here is parity noise.** Two CNOTs into one qubit record q0 xor q1. The pair |01>, |10> is protected
  against that; the model says nothing about other couplings.
- **The norm check has a blind spot.** It catches every single changed coefficient tried, but not a wrong sign or phase.
- **Receipts have 64-bit purity fields.** From exponent 32 on, purity usually does not fit, and the receipt refuses. The
  engine itself is exact up to exponent 61.
- **Snapshots show damage, not forgery.** The digest has no key. Someone who recomputes digest and chain can write a valid
  file; keep the digest elsewhere if that matters.
- **Purity of the encoded pair is not renormalized.** Weight outside the pair is reported as `leak`.
- "No divide" is checked in the source, not in the machine code.

## Files

`src/` library, `cold/` snapshot format, `cli/` gates and timing, `tests/` unit tests and planted faults, `oracles/` the
Python check, `receipts/` results of the final run and of the earlier failed attempts.
