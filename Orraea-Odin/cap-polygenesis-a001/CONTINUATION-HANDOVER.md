# CAP-POLYGENESIS-a001 · Continuation Handover

**Campaign:** `cap-polygenesis-a001`  
**Standing:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Frozen Roster Digest:** `51d7f67c4fe3f999` (8 DEV-selected configs)

## 1. Frozen Champion Configuration (Zero False Births)

- **Role:** `Polygenesis_Generalist_ZeroFalseBirth` (`idx = 0`, `P3_Hillclimb_42`, `cid = 91ef7bd6...`)
- **Objective:** `Clipped_Huber` (with `CAP-POLY` pairs + `CAP-TOPO` morphogenesis + `CAP-CUSTOS` lifecycle + live `cbwa-v2` continuation)
- **Blind Holdout Performance (`900e9..949e9`, 27 habitats):** `1.038` MAE (`79` exact recoveries, **`0` false noise births**, **`0` conservation drifts**), beating all 6 paired ablations (`369W/39T/15L` vs `Direct_Sparse`, `411W/0T/12L` vs `Joint_LR_Sparse`, `202W/126T/94L` vs `Coop_No_Lifecycle`, `165W/138T/119L` vs `Lifecycle_No_Coop`, `169W/136T/118L` vs `Greedy_Single`, `164W/139T/120L` vs `Multistart_Greedy`).
- **Lowest Holdout MAE Specimen (`idx = 7`, `P2_Explore_46`, `Trimmed_L2`):** `1.019` MAE (`72` exact, `0` false noise births).

## 2. Live `cbwa-v2` Continuation Envelope Contract

- Serializer: `poly_serialize_state` / `poly_deserialize_state` (explicit little-endian, magic `0x504F4C59`, zero struct padding).
- Live Envelope: `cbwa.seal_generation_envelope` -> `cbwa.verify_gen_chain_handoff` -> `cbwa.reconstitute_from_sealed_generation` (`Revision_Capable_Crystal`, `capability_loss_mask = 0`, SHA-256 `cold_history_digest`).
- Verified **`8/8`** bit-exact continuation parity in Phase IV + Preflight **G08** (`2,256 B`–`2,490 B` at $N=16$, `8,434 B` at $N=128$).

## 3. Recommended Next Scientific Steps (Require Fresh OWNER GO)

1. **Out-of-Sample $\Omega_B$ Tournament Between `CAP-POLY` Pairs and `CAP-TOPO` Local Singletons:** Resolve NR-03 (`H19`, `H07`, `H16`) by comparing cooperative global pairs against local-morphed singletons on $\Omega_B$ MDL rather than allowing global pairs to preempt local singletons.
2. **Uncertainty-Gated Extrapolation for Unidentifiable Equivalence Classes (`H26`, NR-01):** Abstain (predict `0`) on off-diagonal blocks whose cross-quadrant observation density is zero.
3. **Bridge to Open Multi-Grammar Ecology (`CAP-HILDI-EX-NIHILO-a001`):** Combine `CAP-POLYGENESIS`'s atomic lifecycle/susceptibility infrastructure with Ex-Nihilo's non-rank-1 grammars (`G1` Additive, `G2` Full-Rank Walsh GF(2), `G3` Toeplitz/Hankel, `G5` Modulated Gate).
4. **Qualification:** Remains **`HOLD`** pending independent human/external review; zero production integration or commits performed.
