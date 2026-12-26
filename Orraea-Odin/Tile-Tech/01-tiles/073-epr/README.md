# EPR a001

Exact integer model of Bell-type correlations in Odin: the noise threshold of Werner states, the GHZ paradox, monogamy of
Bell violations, tables beyond quantum theory, lost detections, and entanglement swapping. Up to 4 qubits (16 amplitudes),
all numbers in Z[ζ₈, 1/√2], no rounding anywhere.

This is classical computation about small models. It is no experiment, uses no quantum hardware and claims no speedup.
Status: **proposed / HOLD**, written and reviewed by one AI, nobody has verified it independently. The gates EP-G0 to EP-G7
were set by that same AI, following the design study and the rules of ENTROPIA a001; there was no separate specification.

## Use

```odin
import ep "../epr/src"

st: ep.State
_ = ep.prepare_singlet(&st, 2)
c := ep.correlation(&st, 0, 1)      // all nine Pauli correlations
s := ep.chsh_largest(&c)            // value u + v*sqrt(2) over 1 << shift, the four settings, the class

ch := ep.chain_init()
receipt := ep.op_werner(&ch, 46)    // 64 bytes, chained to the receipt before
```

Always look at the returned status. A refused gate leaves the state unchanged.

```powershell
.\build-epr.ps1                    # everything, about two minutes
.\build-epr.ps1 -VerifyManifest    # compare the files with the manifest
```

The program goes to `C:/orraea-odin-target/epr/epr.exe`: no argument runs the gates, `--timing` measures, `--byte-flip` must
end with exit code 4, `--tamper-sweep` changes every byte of the snapshot. `--out DIR` sets the folder.

## What the gates show

| Gate | Result |
|---|---|
| EP-G1 | Werner states: no violation up to p = 45/64, violation from 46/64 on; the threshold is 1/√2 |
| EP-G2 | GHZ gives 4; all 64 local strategies give +2 or -2, and none matches more than three of the four answers |
| EP-G3 | S_AB² + S_AC² stays at or below 8 for all states tried; four named states reach exactly 8 |
| EP-G4 | PR box: 4 without signaling; every signaling table is refused; 2,024,784 local models with losses, none passes for nonlocal |
| EP-G5 | A and D show S = 2√2 after each of the four results, and no correlation at all without the result |
| EP-G6 | exponents, coefficients, qubit numbers, norms and impossible counts are refused |

EP-G0 (hygiene, memory, equal runs) and EP-G7 (Python check, damage, timing, manifest) are in `EPR-A001-RECEIPT.json`, with
all counts. `oracles/verify_epr.py` recomputes the results with a different method. The one
exception is the run over 2,024,784 loss models: there it tests about 4,900 mixtures of its own, with unequal weights.

## Where this differs from the design study

- **GHZ and monogamy.** The study finds 0 + 0 = 0 for GHZ, because its four settings all lie in the xy plane. With Z
  measurements each pair reaches S = 2, so the sum is 4 + 4 = 8: the bound is reached without any Bell violation.
- **How much loss is too much.** In the study's local model each detector fires 3 times in 4. What counts for a value
  computed from pairs is how often a click has a partner, and that is 2 in 3. Local models reach S = 4/η − 2 with this η,
  so 2/3 allows exactly the faked S = 4. A value of 2√2 counts only above η = 2√2 − 2 = 82.84%.
- **Name of that threshold.** 82.84% is the limit of Garg and Mermin for maximally entangled pairs. Eberhard's lower limit
  of 2/3 needs other states and counts the losses instead of dropping them.

## Limits worth knowing

- **18 directions.** The largest CHSH value is searched over 18 measurement directions. For Werner states and swapped pairs
  this is the true maximum. For other states a better choice may exist, so `OK_NO_VIOLATION` means none was found here.
- **No violation does not mean no entanglement.** Werner states are entangled from p = 1/3 on.
- **`OK_NONLOCAL` for a table** says that S is at most 2√2, not that a quantum state can produce the whole table.
- **Tables are exact distributions.** One count of difference in a marginal is signaling. Measured data with statistical
  noise needs a statistical test, which is not here.
- **Losses:** only the pair-efficiency loophole is covered, not timing, locality or memory.
- **Numbers:** correlations accept states up to exponent 24, gates up to 61. The norm check sees no wrong signs.
- **Snapshots show damage, not forgery.** The digest has no key.
- "No divide" is checked in the source, not in the machine code.

## Files

`src/` library, `cold/` snapshot format, `cli/` gates and timing, `tests/` unit tests and planted faults, `oracles/` the
Python check, `receipts/` results of the final run and of the earlier attempt. The arithmetic, chain and snapshot code
started as a copy of ENTROPIA a001; nothing is imported from it.
