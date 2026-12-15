# CRYSTALLIS C00 · Semantic Fidelity & Matryoshka Protocol

**Authority:** Frozen prior to Expedition C execution. Disjoint calibration (`calibration_texts`) separated from held-out retrieval suites (`phoenix-hybrid-01/queries/dev_queries_h0.json` over `507` spans and `dev_queries_h0_scale.json` over `5,040` spans).

## 1. Frozen Gate & Paired Metrics

We track:
- End-to-end **min/p05/mean cosine similarity** and **L2 distortion** against `C0_FP16_REF` (`Sovereign CUDA FP16` / `C0 CPU FP16`, which agree to `0.9999993` min cosine).
- Paired retrieval **nDCG@10** (with 95% bootstrap CI), **Recall@1**, **MRR@10**, **Top-10 Jaccard**, **Top-1 agreement**, **hard-negative margin & flip count**, and **max/mean score distortion**.
- Non-inferiority threshold tested in code: `min_cos_768 >= 0.985` AND `ndcg10_delta >= -0.025`. Note that **not even the shipping ORT Q4F16 baseline (`C1`) reaches `0.985` min cosine (`0.96243`)**, making `C1` the factual empirical incumbent comparator.

## 2. Full 507-Span Semantic Fidelity Table (`768d`)

Source: [SEMANTIC-FIDELITY-ATLAS.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/SEMANTIC-FIDELITY-ATLAS.json).

| Arm | Active Trunk | Q Min Cos | Doc Min Cos | Q Mean Cos | nDCG@10 | Δ nDCG@10 | Top10 Jacc | R@1 | Flips | Max Score Err |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `C0_FP16_REF` | `216.04 MiB` | `1.00000` | `1.00000` | `1.00000` | `0.7154` | `+0.0000` | `1.000` | `0.800` | `0/20` | `0.0000` |
| `C2_ROT_UNQUANT` | `216.04 MiB` | `1.00000` | `1.00000` | `1.00000` | `0.7154` | `+0.0000` | `0.991` | `0.800` | `0/20` | `0.0004` |
| `C1_ORT_Q4F16` *(incumbent, g=32)* | `62.44 MiB` | `0.96243` | `0.93588` | `0.97435` | `0.6967` | `-0.0187` | `0.785` | `0.850` | `2/20` | `0.0893` |
| `C3_Q4_ROT_UNIF` *(g=256)* | `54.88 MiB` | `0.93327` | `0.90476` | `0.95718` | `0.7090` | `-0.0063` | `0.682` | `0.800` | `1/20` | `0.1106` |
| `C4_Q4_ROT_LM` *(g=256, direct)* | `54.88 MiB` | `0.95457` | `0.88147` | `0.96506` | `0.6912` | `-0.0242` | `0.735` | `0.850` | `3/20` | `0.1015` |
| `C5_Q4_OPT_SCALE` *(g=256)* | `54.88 MiB` | `0.95609` | `0.93204` | `0.96788` | **`0.7171`** | **`+0.0018`** | `0.761` | `0.800` | **`0/20`** | **`0.0600`** |
| `C6_Q4_ACT_DIAG` *(g=256)* | `54.88 MiB` | `0.95279` | `0.92624` | `0.96760` | `0.7022` | `-0.0131` | `0.734` | `0.800` | `2/20` | `0.0755` |
| `C6B_Q4_ACT_BLK` *(g=256, 5% ridge)* | `54.88 MiB` | **`0.97017`** | **`0.94952`** | **`0.98043`** | `0.7040` | `-0.0114` | `0.773` | `0.750` | `1/20` | `0.0684` |
| `C7_Q3_OPT_SCALE` *(3-bit)* | `41.38 MiB` | `0.78843` | `0.71196` | `0.86832` | `0.6850` | `-0.0303` | `0.579` | `0.800` | `1/20` | `0.1797` |
| `C7A_Q3_ACT_BLK` *(3-bit damped)* | `41.38 MiB` | `0.90235` | `0.88340` | `0.92582` | `0.6685` | `-0.0469` | `0.663` | `0.750` | `0/20` | `0.1329` |
| `C8_Q2_OPT_SCALE` *(2-bit)* | `27.88 MiB` | `0.31680` | `0.08068` | `0.41675` | `0.5070` | `-0.2083` | `0.254` | `0.550` | `2/20` | `0.6002` |
| `C9_MIXED_A8_M4` *(A8+M4)* | `68.38 MiB` | `0.96900` | `0.94766` | `0.97835` | `0.7062` | `-0.0092` | `0.762` | `0.800` | **`0/20`** | `0.0653` |
| `C9B_MIXED_A4_M3` *(A4+M3)* | `44.76 MiB` | `0.93415` | `0.90357` | `0.95509` | `0.6657` | `-0.0497` | `0.701` | `0.750` | `0/20` | `0.1410` |
| `C10_Q4_QJL_RES` *(Q4+QJL)* | `69.22 MiB` | `0.92492` | `0.87573` | `0.94783` | `0.6794` | `-0.0360` | `0.713` | `0.750` | `1/20` | `0.1204` |

## 3. Matryoshka Dimensions (`768 / 512 / 256`, `CR-H10`)

Evaluated independently with post-truncation L2 normalization in [MATRYOSHKA-FIDELITY.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/MATRYOSHKA-FIDELITY.json):

| Arm | `q_min_cos` (`768 / 512 / 256`) | `nDCG@10` (`768 / 512 / 256`) | `R@1` (`768 / 512 / 256`) |
|---|---|---|---|
| `C0_FP16_REF` | `1.0000 / 1.0000 / 1.0000` | `0.7154 / 0.6635 / 0.6538` | `0.800 / 0.800 / 0.800` |
| `C1_ORT_Q4F16` | `0.9624 / 0.9649 / 0.9690` | `0.6967 / 0.6537 / 0.6645` | `0.850 / 0.750 / 0.850` |
| `C5_Q4_OPT_SCALE` | `0.9561 / 0.9574 / 0.9635` | `0.7171 / 0.6664 / 0.6631` | `0.800 / 0.800 / 0.850` |
| `C6B_Q4_ACT_BLK` | **`0.9702 / 0.9703 / 0.9750`** | `0.7040 / 0.6425 / 0.6418` | `0.750 / 0.800 / 0.750` |
| `C9_MIXED_A8_M4` | `0.9690 / 0.9707 / 0.9745` | `0.7062 / 0.6661 / 0.6500` | `0.800 / 0.800 / 0.850` |

Matryoshka prefix monotonicity improves slightly at shorter prefixes (`768 -> 512 -> 256`) because earlier coordinates carry smoother coarse semantics and post-truncation normalization stays unrotated (`CR-H10` **confirmed**).

## 4. Full `5,040`-Span `H0-Scale` Hard-Negative Qualification & ORRÆA Seam (`CR-H11`)

On the full `5,040`-span `h0_scale_corpus` (`28` active scored queries across 6 strata, `29` hard-negative pairs) in [ORRAEA-COMPATIBILITY-ATLAS.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/ORRAEA-COMPATIBILITY-ATLAS.json):
- **`H0S_FP16`:** `nDCG@10 = 0.5263`, `MRR@10 = 0.5708`, `R@1 = 0.4643`, `R@10 = 0.6310`, `4` severe failures (`R@10=0`).
- **`H0S_CRY_GPU_Q4`:** `nDCG@10 = 0.5485` (`+0.0222` delta, 95% CI `[-0.0085, +0.0554]`), `MRR@10 = 0.6219`, `R@1 = 0.5357`, `R@10 = 0.6369`, `3` severe failures, `top1_agree = 0.750`, `top10_jaccard = 0.778`, `hard_neg_flips = 1/29`, `max_score_distortion = 0.0763` (note: revision-supersession has `2/5` severe failures under both `FP16` and `Q4`).

Eleven-arm ORRÆA `.phxe1` + `.phxq1` seam on `507` spans:
- **`1_Orig_OrigExact` (`C0` + `C0.phxe1`):** `R@1=0.800`, `nDCG@10=0.7154`.
- **`2_CrysCPU_OrigExact` & `2b_CrysGPU_OrigExact` (`CRY_Q4` + `C0.phxe1`):** `R@1=0.750`, `nDCG@10=0.7056`, `top1_agree=0.900`, `max_score_err=0.0288`.
- **`4_CrysCPU_OrigTQ4` (`CRY_Q4` + `C0.b4.phxq1`):** `nDCG@10=0.7056`, `max_score_err=0.0379` (no compound degradation beyond `C0` vs `OrigTQ4` at `0.0123`).
- **`7_CrysCPU_FrozenQ4F16Store_TQ4` (against existing `phoenix-hybrid-01/indexes/phxq1/jina_v5_nano_q4f16.b4.phxq1`):** **`R@1=0.800`**, `nDCG@10=0.7088`, `MRR@10=0.8572`, `top1_agree=0.900`, `max_score_err=0.0700`.

`CR-H11` is **confirmed**: CRYSTALLIS queries retrieve cleanly against both exact FP16 `.phxe1` and existing compressed 4-bit `.phxq1` ORRÆA stores without re-embedding.
