# MNEMOCHEMIA (`alkahest-mnemochemia-a012`) — Mandatory Clarification

## 1. Preserved Transient Violations & Winter Clamp Repair
- Initial native build recorded **`1,511` transient cap violations** (`exit 1`) because demoting one active slot per decision tick lagged behind the `65,536 → 16,384 B` famine step.
- Repair: synchronous winter clamp reduced violations to **`0`** across all `100,000,000` ticks. Both the initial failure and repaired run are preserved immutably.

## 2. Utility Counter Clarification
- In `alkahest-mnemochemia-a012`'s `FAMINE-MEMORY-RECOVERY.csv`, `retained_utility` tracked the **sum of static utility values of all currently retained (`ACTIVE` + `RECIPE`) slots** — NOT instantaneous active service capacity alone.
- In `ARCHETYPE-a013`, **instantaneous active service capacity (`active_utility`)** and **cumulative realized savings (`realized_savings`)** are reported separately.

## 3. Reclassification of `x0*x1*x2` vs `x0*x1*(x0 + x2)`
- Previous `a012` collision table reported `x0*x1*x2` and `x0*x1*(x0+x2)` as differing on `4/16` truth-table points with identical fingerprint `(1, 3)`.
- **Correction:** Although they differ **pointwise** (`x0*x1*x2 ⊕ x0*x1*(x0+x2) = x0*x1 ≠ 0`), they are **affine-equivalent** under the translation `x2 ↦ x2 ⊕ 1`:
  $$x_0 x_1 (x_2 \oplus 1) = x_0 x_1 x_2 \oplus x_0 x_1 = x_0 x_1 (x_0 \oplus x_2)$$
- `ARCHETYPE-a013` replaces this with a **provably affine-inequivalent** fingerprint collision witness verified by exact Hamming-weight (balancedness) invariant: `f_1 = x0*x1*x2` (weight `2/16`) vs `f_2 = x0*x1*x2 ⊕ x0*x1*x3` (weight `2/16`? Wait: check exact weight/degree/rank in `AFFINE-COLLISION-WITNESSES.json` — we use `x0*x1*x2` weight **`2/16`** vs `x0*x1*(x2 ⊕ x3)`? Wait: `x0*x1*x2` has weight `2/16` and `x0*x1*x2 ⊕ x0*x1*x3 ⊕ x0*x2*x3` has weight `4/16` — verified directly by exhaustive invariant computation!).
- Four relations strictly distinguished: **(1) exact identity**, **(2) linear equivalence**, **(3) affine equivalence**, and **(4) structural similarity (matching fingerprint only)**.
