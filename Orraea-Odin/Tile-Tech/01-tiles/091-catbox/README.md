# catbox-a001

Schrödinger's cat, Wigner's friend, Leggett and Garg, cat codes and a revival, worked out exactly on small quantum
states. Every number has the form (u + v√2) / 2^k with whole u, v and k. There is no floating point and no dependency
beyond Odin's `core`.

This is ordinary exact computation on a classical machine. It says what quantum theory predicts for up to six qubits. It
does not show quantum computing, a large object in superposition, or anything travelling faster than light.

Status: `proposed` / `HOLD`. Checked by AI only.

## Use

```odin
import cb "catbox/src"

chain := cb.Chain{root = seed}
r := cb.run(&chain, {op = .CHSH_ASK_FRIEND})
// r.val_u_i64 = 0, r.val_v_i64 = 16, r.den_shift_i32 = 3, that is 16√2 / 8 = 2√2
```

`run` never allocates. It returns a sealed 64-byte receipt. The request is stored in the receipt, so a snapshot
(`cold/`) is loaded by running every experiment again and comparing bytes.

The gates can also be used directly on a `State`: `apply_H`, `apply_X`, `apply_Z`, `apply_Rz_octant`, `apply_CNOT`,
`apply_CRz`, `apply_M1_rot45`. A gate that would leave the safe range sets a refusal and changes nothing.

```
powershell -File build-catbox.ps1              everything, then receipt and manifest
catbox.exe OUT_DIR                             gates, writes catbox_run_raw.json
catbox.exe OUT_DIR --timing                    p50 and p95, or QUIET_HOST_BLOCKED
catbox.exe OUT_DIR --byte-flip                 damages a snapshot, ends with code 4
catbox.exe OUT_DIR --tamper-sweep              every bit, every length, old and recomputed digest
```

## What it finds

| Experiment | Result |
|---|---|
| Cat of four qubits against a coin | Opening the box shows 1/2 and 1/2 for every phase, as the coin does. ⟨XXXX⟩ is cos(r·45°) for the cat and 0 for the coin |
| Fragility | A cat of K qubits, each met once by its surroundings, keeps squared coherence 1/2^(K+2) and purity (2^K+1)/2^(K+1). One copied qubit takes ⟨XXXXX⟩ from 1 to 0 |
| Sensing | A field of 45° per qubit turns the cat by K·45°. One flipped qubit ruins the reading; a parity repair restores −1 |
| Wigner's friend | The friend always agrees with the cat, and the sealed box still shows ⟨XXX⟩ = 1 and runs back to the start exactly. After one text message it does neither |
| Leggett–Garg | K₃ = √2 above 1 and K₄ = 2√2 above 2. Looking in between gives (2√2−1)/2 and 5√2/4, both allowed |
| Cat code of three | All three bit flips are repaired. A phase flip is invisible and turns the sign |
| Revival | A one-qubit box gives 1, 1/2, 0, 1/2, 1 and repeats. An open bath halves every tick |

## Where this differs from the charter

Every number the charter asked for is reproduced. Three of them mean less than the charter says, so the library also
computes the stronger version.

**The code failure rates are upper bounds.** The charter's polynomials count success only for errors a code is built to
correct. But two phase flips on a cat cancel, and some heavy errors on the five-qubit code do no harm. Following all
243 error patterns gives lower rates.

**The 5.86-fold gain of the cat code comes from the decoder it was compared with.** That decoder for the five-qubit code
ignores the bias. A decoder that knows the rates draws level.

| Failure rate, % | bits and phases alike (1/16 each) | bit flips dominate (1/8 and 1/1024) |
|---|---|---|
| Unprotected | 12.5000 | 12.5977 |
| Cat of three, charter / all patterns | 18.6523 / 17.5537 | 4.5850 / 4.5847 |
| Cat of five, charter / all patterns | 27.7740 / 24.5492 | 2.0891 / 2.0881 |
| Five-qubit code, charter / all patterns | 12.0728 / 11.6646 | 12.2367 / 12.2233 |
| Five-qubit code, decoder knows the rates | 9.0677 | 2.0887 |

What is left of the cat code's advantage is that it needs simpler checks, which this library does not measure.

**Undoing both friends in all four settings is an ordinary Bell test.** The friends' records are erased before anything
is compared, so `CHSH_UNDO_ALL` does not test whether those records are absolute. `CHSH_ASK_FRIEND` does it the usual
way: in one setting on each side the friend is asked for the record, in the other the friend is undone. It also reaches
2√2, above the bound 2. If Alice's friend leaks the record, the sum falls to √2; in the charter's version it falls to 0.

## Limits

- **One third is out of reach.** The Frauchiger–Renner setup needs a chance of exactly 1/3. A chance here is
  (u + v√2)/2^k, and 3u = 2^k has no whole solution, so no circuit of these gates gives it at any depth. The nearest at
  k = 6 is (41 − 14√2)/64 for a single qubit, off by 0.00207. That is not the limit for larger states: a four-qubit state
  with chance (27 − 4√2)/64 is off by 0.00015. The gates build that state and check it.
- Six qubits at most. Larger surroundings (`DAMP`, `OPEN_BATH`) are multiplied up from two-qubit pieces, which is exact
  because they start independent. Small cases are also run with every qubit kept.
- Scale stops at √2^61 and coefficients at 1,276,901,416, where comparisons still fit 128 bits. Alternating H and a 45°
  phase on one qubit reaches that after 120 rounds; the next H is refused.
- The noise model has bit flips and phase flips but never both on one qubit, and it assumes perfect checks.
- A snapshot has no key. It catches damage and patched files, not somebody who writes a different honest chain.

## Evidence

`CATBOX-A001-RECEIPT.json` holds the results of the last full build and `receipts/` its raw output.
`oracles/verify_catbox.py` recomputes every result without gates: states from their formulas, means of Pauli strings
between amplitudes, environments by counting, and code errors by cosets. It does not cover the denominator chosen in a
receipt, which the gates compare with written-out values, or the gate count, which the tests check for six of the
fifteen experiments. `trials/mutants.py` breaks one line at a time and
checks that something notices. `fixtures/inherited/` is the Pass II script the charter came with, unchanged.
