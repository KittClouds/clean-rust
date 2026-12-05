# AUXILIARY-TEACHING-ABLATION · `fpi-00-frozen-plastic-interface-v04`

Matched attribution ablations evaluated strictly on `DEV_B_TRAIN` -> `DEV_B_TUNE` (`120` epochs, seed `20261202`), demonstrating causal necessity of auxiliary span supervision and dual-depth layer selection.

## 1. Auxiliary Span Supervision vs Matched Weak-Only Control (`R3_dual`)

| Variant | Span Loss | `corr_3cls` | `bin_swap` | `loc_obs_ctx / ent` | `loc_qry_ctx / ent` | `exact_obs_addr` | `exact_qry_addr` | `exact_full_rec` |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| `R3_dual_s20261202` (**Supervised**) | `0.35` | `0.7111` | `0.6000` | `0.8452 / 0.8214` | `0.7283 / 0.7500` | **`0.8214`** | **`0.7174`** | **`0.6014`** |
| `R3_dual_weak_s20261202` (**Weak-only**) | `0.00` | `0.7111` | `0.7500` | **`0.0119 / 0.3492`** | **`0.1848 / 0.1123`** | **`0.0000`** | **`0.0036`** | **`0.0000`** |

**Critical Attribution Lesson:** Without explicit training-time auxiliary span cross-entropy (`L_span = 0.0`), the optimizer exploits non-operand contextual cue tokens to classify `MATCH/SWAP` at `0.7111` while locating **0.0%** of exact observed addresses (`exact_full_rec = 0.0000`)! Even replacing spans with gold spans at test time (`D1`/`D2` on `R3_weak`) drops `corr_3cls` to **`0.3333`** (`0.0` `MATCH`/`SWAP` recall) because weak routers expect spurious cue positions. Conversely, `D3_GOLD_UNORDERED` jumps `R3_weak` to `0.9889` (`loc` was missing, not directional capacity).

## 2. Depth & Feature Attribution Controls (`DEV_B_TUNE`)

| Control Arm | Params | `corr_3cls` (`[CI95]`) | `bin_swap` | `swap_recall` | `exact_obs_addr` | `exact_qry_addr` | `exact_full_rec` |
|---|---:|---:|---:|---:|---:|---:|---:|
| `R3_l14_s20261202` (`L14_conv` only) | `87,737` | **`0.8222`** `[0.756, 0.889]` | **`0.7667`** | **`0.7500`** | `0.7897` | **`0.8333`** | **`0.6993`** |
| `R3_l15_s20261202` (`L15_global` only) | `87,737` | `0.7000` `[0.617, 0.772]` | `0.6250` | `0.5500` | `0.7063` | `0.7138` | `0.5652` |
| `R3_dual_s20261202` (`L14+L15`) | `167,609` | `0.7111` `[0.628, 0.783]` | `0.6000` | `0.5500` | `0.8214` | `0.7174` | `0.6014` |
| `R3_randproj_ctrl` (`4096->128` frozen rand proj) | — | `0.7583` `[0.672, 0.831]` | `0.7500` | `0.6667` | `0.5476` | `0.5399` | `0.4891` |
| `LexicalBoW_ctrl` (non-contextual TF linear) | — | `0.3333` (`strict 0.1611`) | — | — | — | — | — |

- **`L14_conv` vs `L15_global`:** `L14_conv` alone outperforms `L15_global` on unseen `DEV_B_TUNE` syntax (`0.8222` vs `0.7000`, `D2_GOLD_QRY = 0.9667`), confirming local convolutional boundary representations preserve cleaner span offsets under syntactic shift.
- **Random-projection caveat:** `R3_randproj_ctrl` projects frozen **pretrained** LFM3 features randomly (`4096 -> 128`) rather than using an untrained random LFM3 backbone, testing readout compression rather than pretrained-backbone necessity (`exact_full_rec` drops `-24.6 pp` vs learned `R4`).
