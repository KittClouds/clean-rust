# Project Nullarbor `NB-a04` (Camp 5 · First Light)

- **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` / `nullarbor-nb-a04`
- **Parent Attempt:** `nullarbor-nb-a03` (manifest `c13890d99f9bfc9c8a6f1ef8d0ef973950add73c09bc0fe40e0923f171a1c5ca`, untouched)
- **Status / Authority / Qualification:** `completed` / `proposed` / `HOLD`
- **Frozen `ocellus_abi.odin` SHA-256:** `7b82d1728c725ad6e62cedcd62208454f14d751a07af3cc8766099a192a492c7` (read-only, unchanged)

## Lead Tightenings Verified

1. **Bit-Exact Outward `f64 → Q` Intake Gate (`ocellus_ingest_exact`):**
   - Frozen 64-byte cache-line `Ocellus_Receipt` ABI (`size_of == 64`, `align_of == 64`).
   - Raw IEEE-754 `u64` bit inspection (`transmute(u64)f64`, zero floating-point logic): `NaN`, `+Inf`, `-Inf`, subnormals, inverted intervals, and reserved flags all refused fail-closed.
   - Outward-rounded exact integer scaling into checked `i128` intervals (`1 + 2^-40` in Q.16 → `[65536, 65537]`, adjacent `[65537, 65538]` NOT separated).
   - Fixed-stack `Proposition_Contract_Table` enforces `source_epoch <= available_epoch`, blocks unwitnessed `Confirmed_Distinct`, and binds `24 B Tripartite_Footprint` so Camp 3 dirty-cone invalidation drops visual receipts on empty-cell baffle insertion (`void_6`).
2. **Adaptive Gaze-Tree Stealth (`stealth_admit_gaze_tree`):**
   - Extends Camp 4's Secret-Blind dual-cap (`V_g`, `V_g^max`) to full `(consult_mask, gaze_dur)` transcripts.
   - Blocks post-XOR adaptive branching and optical expected-average masking trap (`Eye 2` only on `S = 01`: expected `1/2`, pointwise `1/1`).
   - Joint tactile+optical gate catches combined leaks; **`0` Optical Secret-Swap divergences**, **`0` `S_256` mismatches**.

## Verification Summary

- **Tests:** `16/16` Odin tests passed (Camp I–V full regression), `0` leaks, `0` bad frees, `0` warm allocations across 256 hot cycles.
- **Determinism (`RUN-01 == RUN-02`):** Receipt `f801c48a04553b29e65f73ca533187007d3363480336a30e5b3ceb56b05dfaaf` | Bets `4583361b71781117f0eab86c586400b85932cdbafa3cfb056618004c254ec964` | CLI `ee24f3ad7ae69d596d94388de36fa7fcfebd4bfd2fdb333a1ccb4459bd2191af` (`506880` B).
- **Timing Sidecar (isolated):** `intake=19300` ns, `gaze=12100` ns, `crucible+Cold-H=902863100` ns (`total=902894500` ns).
- **Cold-H Continuity:** `reopen_payload_bytes = 0`, `reopen_payload_sha_checks = 0`, `replay_exact = true`, `refused_persisted = 0`, `dreamed_persisted = 0`.

## Honest 8-Bet Adjudication (`NB-A04-BETS-LEDGER.json`)

| Bet | Name | Verdict | Evidence |
|---|---|---|---|
| `NB5-Bet-01` | Frozen 64 B Ocellus ABI | **`SUPPORTED`** | size_of==64, align_of==64; NaN/+Inf/-Inf/subnormal/inverted/reserved flags all refused fail-closed via raw u64 bit inspection. |
| `NB5-Bet-02` | Outward-Rounded Q Conversion | **`SUPPORTED`** | 1 + 2^-40 in Q.16 widened strictly to [65536, 65537]; adjacent [65537, 65538] reported NOT separated. |
| `NB5-Bet-03` | Causal Contract Resolution | **`SUPPORTED`** | Missing contract, source_epoch=12>10 causal violation, and zero-witness Confirmed_Distinct all refused fail-closed. |
| `NB5-Bet-04` | Cross-Modal Baffle Invalidation | **`SUPPORTED`** | All 3 Ocelli kinds ingested; void_6 baffle dropped Folded_Motion while preserving unrelated Horizon_Scale & Wavefront_Art receipts. |
| `NB5-Bet-05` | Adaptive Gaze-Tree Dual-Cap Stealth | **`SUPPORTED`** | Eye1_Only & Constant_Shape admitted; Adaptive_Branch_Correl blocked post-XOR; MaskTrap passed expected (1/2) but refused pointwise (1/1). |
| `NB5-Bet-06` | Joint Tactile-Optical Stealth & Swap Invariance | **`SUPPORTED`** | Probe_XOR + Adaptive_Branch_Correl blocked; Probe_XOR + Constant_Shape admitted; optical_swap_divergences=0; perm_s256_mismatches=0. |
| `NB5-Bet-07` | Cold-H First Light Continuity | **`SUPPORTED`** | reopen_payload_bytes=0, reopen_payload_sha_checks=0, replay_exact=true, refused_persisted=0, dreamed_persisted=0. |
| `NB5-Bet-08` | Constant-Shape Gaze Earns Its Cost | **`BOUNDED_MIXED`** | Adversarial strata 5/6: D_First_Light WON (+16 vs +2; +15 vs +1, 0 leaks). Open no-Spider-#2 stratum 1: D paid +3 optical masking tax vs C (+11 vs +13). Honest BOUNDED_MIXED. |
