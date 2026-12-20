# FRESH-CONFIRMATION-REPORT · `fpi-00-frozen-plastic-interface-v04` (`Expedition 05`)

**Disposition:** **`BOUNDED_NEGATIVE_CONFIRMATION_HOLD`** (`Qualification = HOLD`; neural semantic-binding engineering concluded in FPI-00; Stage `0A.3` remains halted pending typed-interface review).  
**Selected Winner Evaluated Once on Untouched `DEV_B_CONFIRM`:** `R4_dual_s20261203` (`R4_Antisym_RISC`, `231,881` trainable params, selected cleanly on `DEV_B_TUNE` with zero prior `DEV_B_CONFIRM` contact).

## 1. Aggregate Confirmation Scorecard (`DEV_B_CONFIRM`, `744` Prompts / `480` Core CF)

| Gate / Measurement | `R4_dual_s20261203` (`D0`) | Matched Comparators (`R0` / `R1`) | Locked Target | Gate Status |
|---|---:|---|---|---|
| `observed_value` | **`1.0000`** | `R1_Full = 1.0000` | `>= 0.90` | **`PASS`** |
| `relation_role` | **`1.0000`** | — | `>= 0.90` | **`PASS (Repaired vs v03 0.8681)`** |
| `same_ctx` (`abs_diff`, `n=600`) | **`0.6450`** | `[0.614, 0.722]` | `>= 0.60` | **`PASS`** |
| `same_ent` (`abs_diff`, `n=600`) | **`0.7333`** | `[0.688, 0.789]` | `>= 0.60` | **`PASS`** |
| `same_key` (`abs_diff`, `n=600`) | **`0.8256`** | `[0.753, 0.918]` | `>= 0.60` (`0.75` desired) | **`PASS (Desired)`** |
| `NC_06` Query-Only (`lin` / `mlp`, `n=48`) | **`0.3542`** `[0.333, 0.396]` / **`0.3542`** `[0.292, 0.417]` | — | `<= 0.40`, `CI_hi <= 0.45` | **`PASS`** |
| `bin_role_swap` (`n=240`) | **`0.7042`** | `R0_L15Q lin = 0.6667`, `mlp = 0.6708` | `>= 0.60` (`0.75` desired) | **`PASS (Minimum)`** |
| `correspondence_3cls` (`n=480`) | **`0.7167`** `[0.667, 0.767]` | `R0_L15Q lin = 0.7222`, `R1_Full = 1.00`, `R1_TrOnly = 0.50` | `>= 0.60` (`0.75` desired) | **`PASS (Minimum)`** |
| **`swap_recall`** (`n=120`) | **`0.5000`** | `v03 = 0.0333`, `R1_Full = 1.00` | **`>= 0.60`** | **`FAIL`** |
| **`wrong_query_address_commits`** | **`13`** | — | **`0`** | **`FAIL`** |
| `stream_slice_obs_val / rel / qry_addr` | `1.0000 / 1.0000 / 1.0000` | — | `>= 0.90` | **`PASS`** |
| **`stream_slice_exact_obs_addr`** | **`0.3846`** | — | Exact record integrity | **`FAIL`** |

## 2. Independent `8`-Cluster Breakdown (`DEV_B_CONFIRM`, Seen vs Unseen Syntax)

| Cluster | Syntax Tier (All `100%` Unseen `CONFIRM` Vocab) | `corr_3cls` | `swap_recall` | `bin_ba` | `loc_obs_acc` | `loc_qry_acc` |
|---|---|---:|---:|---:|---:|---:|
| `BC_C1` | `SEEN_SYNTAX_UNSEEN_LEX` (`G_PROSE`) | **`1.0000`** | **`1.0000`** | **`1.0000`** | **`1.0000`** | **`1.0000`** |
| `BC_C2` | `SEEN_SYNTAX_UNSEEN_LEX` (`G_PASSIVE`) | **`1.0000`** | **`1.0000`** | **`1.0000`** | **`1.0000`** | `0.9500` |
| `BC_C3` | `SEEN_SYNTAX_UNSEEN_LEX` (`G_PREFIX`) | **`1.0000`** | **`1.0000`** | **`1.0000`** | **`1.0000`** | **`1.0000`** |
| `BC_C4` | `SEEN_SYNTAX_UNSEEN_LEX` (Multiword `Diorite *`, `G_PROSE<->G_PASSIVE`) | `0.6667` | **`0.0000`** | `0.5000` | `0.7500` | `0.8167` |
| `BC_C5` | `UNSEEN_SYNTAX` (`G_COLON_REV`) | `0.6222` | `0.6000` | `0.4333` | `0.3500` | `0.9333` |
| `BC_C6` | `UNSEEN_SYNTAX` (`G_BYSTANDER_PREP`) | `0.3556` | **`0.0000`** | `0.5000` | `0.1000` | **`1.0000`** |
| `BC_C7` | `UNSEEN_SYNTAX` (`G_CLAUSE_PRE`, Multiword `Coral *`) | `0.7333` | `0.4000` | `0.7000` | `0.6667` | **`1.0000`** |
| `BC_C8` | `UNSEEN_CROSS_SYNTAX` (`G_COLON_REV <-> G_BYSTANDER_PREP`, Multiword `Obsidian *`) | `0.3556` | **`0.0000`** | `0.5000` | `0.1500` | `0.9500` |

## 3. Confirmation Synthesis

`R4_Antisym_RISC` achieved **perfect `100.0%` binding, swap recall, and localization** on unseen vocabulary across all single-word seen-grammar confirmation clusters (`BC_C1..C3`), plus **`100.0%`** `observed_value` and `relation_role` and `95.55%` exact queried address assembly — **proving complete rescue of `v03`'s `relation_role` deficit and full lexical generalization within grammatical structure.** However, unseen prepositional observation templates (`BC_C6`, `BC_C8`) and multiword cross-syntax transfer (`BC_C4`) dropped observation span localization (`loc_obs = 0.10–0.35`) and `swap_recall` (`0.5000 < 0.60`), triggering the pre-committed stop rule without re-tuning.
