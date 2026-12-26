# BOUNDARY · `boundary-omega-v2` Results

- **Campaign:** `boundary-omega-v2` (ORRÆNIX R02 campaign `ginger-kitsune-odin-lab-v01`)
- **Parent:** `boundary-a001` (preserved untouched)
- **Authority:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

## Hygiene & Reproducibility

- Static hygiene: `BND_V2_HYGIENE float_hits=0 do_hits=0 bright_eye_hits=0`.
- Binary (rebuilt after `KECCAK_PIL` FIPS-202 repair in `bnd_io2_hdc.odin`): `443,904` B, SHA-256 `30e3baacbfc75e5c17a683d49d7379f8e4bdc609bee2129ea4628a65eba0a4a6`.
- Dual-pass determinism: `BND_V2_DET_OK`, `BND-V2-RECEIPT.json` SHA-256 `165ab6bfbbe10802a0d995e90080a0a5d616fa9f848d9335311a7a73389e8a7f` identical across both passes.

## Verified `Ω01`–`Ω08` Outcomes

- **`Ω01` Sparse Kerdock mixtures (128-atom sub-dict, `10` trials each):** exact greedy correlation-peeling recovery `k4=10/10`, `k8=10/10`, `k12=10/10`, `k16=10/10`, `k20=10/10` (note: `k=20` exceeded the worst-case coherence bound `k < 16.5` yet recovered on these sparse random draws — not a worst-case recovery guarantee).
- **`Ω02` Algebraic semantic acquisition (`16` concepts, 4 shared families):** fixed single-address family hits `0/16` vs acquired 2-atom sparse mixture `16/16` (no dense `V×D` table).
- **`Ω03` Adaptive probability precision (`m=65,536`, `1 bp`):** selected `BLOCK_MASS (2)` for `d=17` and `d=25`, `Q32_RESCUE (1)` for `d=30`.
- **`Ω04` Relational `RADIX-CROWN` (`500` tests, 8 disjoint 128-coord blocks):** `0` failures vs exact descending-weight greedy; `411/500` strictly tighter than global `RADIX-CROWN`, mean slack removed `732.1`. (Overlapping nonlaminar constraints remain out of scope for greedy.)
- **`Ω05` Economic certificate controller (`64` queries, metadata-only):** `0` mismatches, `direct_c3=1,024`, `pruned=1,179`, `scored=869`.
- **`Ω06` Joint IO3+IO4 cluster mass skip (`n_c=32`, gap `>= 22` octaves):** `u_q16=1`, `admit_1bp=true`.
- **`Ω07` Compositional circuit fusion (`50,000` iters):** `eq=true`; pass 1 `1.74 → 1.03 ms` (`1.68×`), pass 2 `1.33 → 0.57 ms` (`2.32×`).
- **`Ω08` Hillclimb — REJECTED candidate (`radix_crown_fast` vs `bnd_radix_crown`, `2,000` tests):** `0` mismatches, but **rejected** because manual bit-scanning (`6.15–6.68 ms`) ran **`4.5×–5.9×` slower** than flat 16-word `bnd_radix_crown` (`1.14–1.38 ms`). `bnd_radix_crown` retained as winner; rejected candidate preserved for lineage.

## Non-Claims & Scope Limits

- AI-only self-audit (`ai_only_self_audit`); no independent human adjudication or production promotion.
- Single-host timings; `Ω01/Ω02/Ω03/Ω06` are scoped synthetic witnesses.
