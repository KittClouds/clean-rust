# NEON-STANDALONE · S02-D Negative-Data Ledger Additions

**Stage:** `NEON-S02-D` (`S02-D1` & `S02-D2`)  
**Parent Ledgers:** `S00` (`12`) + `S01` (`3`) + `S02-A` (`5`) + `S02-B` (`6`) = `26` historical entries  
**New Entries Added:** `ND-S02D-01` through `ND-S02D-06`

---

## ND-S02D-01 · Frozen `UltraBERT-150M` Native Zero-Shot MLM Cloze Is Anti-Correlated with Relational Compatibility
- **Observation:** On the committed `98`-pair fixed inventory `P_q`, `OBS_UltraBERT_ZeroShot_MLM` achieved `23.47%` (`23/98`, `body_only = 23.47%`) — far below its own matched random-weight control (`46.94%`, `body_only = 52.04%`), with `32.7%–35.7%` presentation flip rates and `0.000363` mean `[CLS]` cosine distance on `P_q` (extreme anisotropy vs `0.6550` random). In `S02-D2`, bounded blending degraded `B3` by **`-6.98 pp [-11.47, -2.81]`** (`71.38%`, worse than random init `73.95%`) at `130.4 ms` GPU/query and `1,080 MiB` VRAM.
- **Consequence:** Close native zero-shot `UltraBERT-150M` MLM prompting as a relational observer.

## ND-S02D-02 · Frozen `LFM3-1.7B-Base` Native Zero-Shot Prompting Fails Random Controls and Exhibits `100%` Pairwise Position Bias
- **Observation:** On `P_q`, `OBS_LFM3_ZeroShot_LLR` scored `35.71%` (`35/98`, below `RandomInit` `40.82%`), flipped `50.0%` of preferences when passage preceded query (`DocFirst`), and exhibited **`100.0%` position flip rate** on pairwise `(A, B)` vs `(B, A)` prompts (`ab = 1.0`, `ba = 0.0`, `order_consistent = 0.0`). In `S02-D2`, it scored `77.96%` (`-0.40 pp [-2.90, +2.16]` vs `B3`, increasing `P_q` inversions `40 -> 44`) at `448.6 ms` GPU/query and `4,794 MiB` VRAM.
- **Nuance Preserved:** Unlike `UltraBERT`, `LFM3-1.7B-Base` beat its matched random control in `S02-D2` by `+6.91 pp [+2.17, +12.15]`, reached `59.18%` order-debiased pairwise `body_only` accuracy, and retained `0.0558` `L15_end` cosine separation — indicating a **readout/calibration failure rather than absent representation signal**.

## ND-S02D-03 · Pure Semantic-Distractor Repair Over `B3` Is Oracle-Capped Below the Initial `+4.80 pp` Proposal
- **Observation:** `Oracle_A2` (perfect zero-cycle pairwise repair of all `98` tagged semantic pairs over `B3`) achieved **`81.57%` (`+3.21 pp [+0.76, +6.67]`)** (`+2.25 pp` body-only resolvable), proving `+4.80 pp` (`83.16%`) cannot be reached over `B3` without ALSO separating compatible evidence from unrelated high-overlap docs (`Oracle_B = 88.65%`, `+10.30 pp`).

## ND-S02D-04 · Open Factual-Direction Queries (`Q16/DOC-114`, `Q18/DOC-118`, `Q20/DOC-122`) Are Underdetermined From Single-Pair `body_only`
- **Observation:** On open `"which direction / does A or B"` queries whose distractors assert opposite factual claims, single-pair `body_only` observation lacks ground-truth direction without fixture title leakage (`"Inverted ..."`) or cross-document corpus corroboration (`FF-UB-30`-analog visibility boundary). Matched `title_plus_body` vs `body_only` controls exposed `17.4%–32.7%` title sensitivity in zero-shot neural observers.

## ND-S02D-05 · Deterministic Relational Rules (`OBS_DetRelRules`) Fall Below Target (`+1.51 pp`) and Repair `0/13` `role_reversal` Inversions
- **Observation:** `D2_DetRel_PureCues_Abstain_Over_B3` (`79.87%`, `+1.51 pp [-0.17, +4.35]`, `77.7%` abstention, `1.45 ms` CPU) reduced `top1` semantic interference `11 -> 4` and full-pool `P_q` inversions `40 -> 35`, but its 95% CI crossed zero, it missed the `+4.80 pp` target, and `role_reversal` inversions remained stuck at **`13/18` (`0` repaired)** across every executable arm (`B3`, `B5`, `DetRel`, `UltraBERT`, `LFM3`).

## ND-S02D-06 · Zero Historical Frozen Fabrique Readouts Have Compatible Open-Text `(query, doc)` Contracts
- **Observation:** `ff-ub-48`, `ff-lfm3-09`, `ff-s15-*` (finite graph/premise-span heads) and `phoenix-contextual-retrieval-01` (single-token substitution heads) are strictly contract-incompatible with open-text document compatibility observation and were not invalidly reused.
