# DONOR-ABI-MAP · `CLAUDIA-GF-A02`

**Source Inspection Scope:** `hybrid_lineage.py` (`43-280`), `tp_lineage.py` (`62-107`, `290-445`, `650-1055`, `1145-1546`), `rgcn_lineage.py` (`492-533`).  
**Authorization Posture:** Static source audit only (`DESIGN_PENDING_REVIEW`).

---

## 1. Exact Native `E1` Seam Specification (`TPSeamOutput`)

The frozen `ORG-02` recipient receives `TPSeamOutput(tp_node [B, N, 67], tp_edge [B, N, N, 26])` concatenated onto public graph tensors `g["nf"] [B, M, 34]` and `g["e_ep"] [B, N, N, 39]` (`hybrid_lineage.py:257-263`). Notice `ORG-02` retains direct access to `g` across all paths.

### 1.1 `tp_node [B, N, 67]` Channel Map (`hybrid_lineage.py:211-244`)
Every channel is masked by `ent_mask [B, N]` and computed strictly under ephemeral orthonormal basis `U = ids[:, :N] / sqrt(64)`:

| Channels | Symbol | Source Operation | Semantic Meaning | Normalization / Range | Requires Trained Net? |
|---|---|---|---|---|---|
| `0..4` | `u_pos` | `einsum(U, M1_pos)` | Positive unary `STATE(0..3)`, `AT_LOC(4)` | `~{0, 1}` exact on ONB | No (public `w`) |
| `5..9` | `u_neg` | `einsum(U, M1_neg)` | Negated unary `STATE(0..3)`, `AT_LOC(4)` | `~{0, 1}` | No (public `w`) |
| `10..17` | `u_slot` | `einsum(U, M1_slot)` | Slot open/act/atloc + `OUT_AT..OUT_CONTAINS` | `~{0, 1}` | No (public `w`) |
| `18..22` | `u_goal` | `einsum(U, M1_goal)` | Goal unary presence | `~{0, 1}` | No (public `w`) |
| `23..29` | `u_conf` | `tl._unary_conflict_and_comp_abs` | Same-val (`5`) + opposite-`STATE` (`2`) conflict | `[0, 1]` | No |
| `30..34` | `u_comp_abs` | `tl._unary_conflict_and_comp_abs` | Declared-complete absence indicators | `[0, 1]` | No |
| `35..50` | `u_up` | `einsum(U, [M1_up_has_rule, M1_up])` | Upstream rule presence (`0..3`), `up_S` (`4..7`), `up_P` (`8..11`), `up_Pnc` (`12..15`) | `[0, 1]` (sigmoid `upstream_net` inside `M1_up`) | `35..38` No; **`39..50` Yes (`upstream_net`)** |
| `51..54` | `up_dir` | Derived from `u_pos/u_neg` & `u_up` | Directional upstream state trigger | `[0, 1]` | Depends on `M1_up` |
| `55..56` | `up_opp` | `up_S * up_S_opp` | Upstream contradictory polarity pairs | `[0, 1]` | Depends on `M1_up` |
| `57..58` | `up_pnc` | `max(up_P * (1 - up_Pnc))` | Uncontradicted positive upstream indicator | `[0, 1]` | Depends on `M1_up` |
| `59..62` | `r_max_out` | `(s_r * pm).max(dim=2)` | Per-entity max outgoing `T_reach` channel weight (`C_TRANS=4`) | **Bounded by Frobenius cap (`TPv2 ~2.7x`, `TPv3 ~6.1x`)** | **Yes (`reach_edge_net`, `gate_edge_net`, `gamma_r`, caps)** |
| `63..66` | `c_max_out` | `(s_c * pm).max(dim=2)` | Per-entity max outgoing `T_cont` channel weight (`C_TRANS=4`) | **Bounded by Frobenius cap** | **Yes (`cont_edge_net`, `gamma_c`, caps)** |

> **Pre-Flight Insight (`Q1` Random `ORG-01` Hypothesis):** Look closely at channels **`0..38`**! `39` of the `67` `tp_node` channels (`58%`) require **zero trained parameters** — they are exact deterministic orthonormal projections of public facts, slots, goals, conflicts, completeness-absence, and upstream rule attachment. Meanwhile channels `59..66` (`r_max_out`, `c_max_out`) carry positive initial weights (`bias=0.5`) even at random initialization!

### 1.2 `tp_edge [B, N, N, 26]` Channel Map (`hybrid_lineage.py:227-247`)
Every channel is masked by `pair_mask [B, N, N]`:

| Channels | Symbol | Source Operation | Semantic Meaning | Range / Sensitivity |
|---|---|---|---|---|
| `0..3` | `s_r` | `einsum(U_i, T_reach, U_j)` | Multi-hop transitive reachability (`C_TRANS=4`) | Linear in `T_reach` magnitude (sensitive to `cap_step`/`cap_total`) |
| `4..7` | `s_c` | `einsum(U_i, T_cont, U_j)` | Multi-hop transitive containment (`C_TRANS=4`) | Linear in `T_cont` magnitude |
| `8..11` | `or_tot` | `_open_frontier_pair(..., T_reach, ...)` | Open-frontier reachability total | Coupled to `T_reach` scale & `D_open_conn` |
| `12..15` | `or_unblk` | `_open_frontier_pair(..., T_reach, ...)` | Open-frontier unblocked reachability | Coupled to `T_reach` scale |
| `16..19` | `oc_tot` | `_open_frontier_pair(..., T_cont, ...)` | Open-frontier containment total | Coupled to `T_cont` scale |
| `20..23` | `oc_unblk` | `_open_frontier_pair(..., T_cont, ...)` | Open-frontier unblocked containment | Coupled to `T_cont` scale |
| `24` | `s_r_sat` | `max_c (s_r / (0.25 + |s_r|))` | Self-normalizing saturated reachability | Bounded `[-1, 1]` |
| `25` | `s_c_sat` | `max_c (s_c / (0.25 + |s_c|))` | Self-normalizing saturated containment | Bounded `[-1, 1]` |

---

## 2. Independent Donor Structural Audit (`TPv2` & `TPv3` vs `E1._TPCore`)

| Property | Native `E1` `ORG-01` (`_TPCore`) | `DONOR_TPV2` (`tp_v2`) | `DONOR_TPV3` (`tp_v3`) | Expected Transplant Consequence |
|---|---|---|---|---|
| **Entity basis `U`** | `ids[:, :N] / sqrt(64)` | Identical | Identical | Exact coordinate compatibility (`CT02`/`CT03`) |
| **Composer parameter schema** | `reach_edge_net`, `cont_edge_net`, `gate_edge_net`, `upstream_net`, `raw_gamma_r/c`, `raw_cap_step/total` (`4,901`) | Identical keys & shapes (`4,901` composer slice; excludes `gate_summary_net`, `sel`, `cmlp/qmlp`, `heads`) | Identical composer keys & shapes (`4,901` slice; excludes `pair_role_emb`, `pair_proj`, `c_film/q_film`, etc.) | Standalone extraction possible without changing donor's original native forward behavior |
| **Gate / Edge Logit Scale** | `1.0 *` net logits | `1.0 *` net logits | **`2.0 *` net logits** (`:1264, :1343, :1375`) | `TPv3` produces sharper gates & edge saturators |
| **Frobenius Cap Envelope** | `0.5 + sp(raw)` / `1.0 + sp(raw)` (`~1.47 / 2.70` at init) | `0.5 + sp(raw)` / `1.0 + sp(raw)` | **`1.5 + sp(raw)` / `4.0 + sp(raw)`** (`~2.81 / 6.13` at init) | **Anticipated `I0` scale/normalization mismatch** on `s_r`, `s_c`, `or_*`, `oc_*`, `r_max_out`, `c_max_out` |
| **Default Recurrence Horizon** | `tp_rounds = 2` | `eval_rounds = 6` (`train 4..6`) | `eval_rounds = 6` (`train 4..6`) | Must evaluate both `R_donor=2` (cost-matched) & `R_donor=6` (native horizon) separately |
| **Channel Permutation Across `C_TRANS=4`** | Learned with `E1` `node_in`/`edge_in` | Learned independently with `TPv2` `cmlp`/`qmlp` | Learned independently with `TPv3` `c_in`/`q_in` | **Symmetric `4`-channel permutation symmetry!** `c=0..3` in independent donors need NOT align by index to `E1`'s `0..3` without permutation/linear alignment (`I1`/`I2`/`I3`)! |

> **Critical Pre-Flight Prediction (`Channel Permutation Symmetry`):** In `TPv2`, `TPv3`, and `E1._TPCore`, the `C_TRANS = 4` channels inside `reach_edge_net`, `cont_edge_net`, `gate_edge_net`, and `raw_gamma_r/c` have symmetric initialization (`bias=0.5`, `gamma=1.4/1.8`). Under independent random seeds (`tp_v2` vs `e1`), channels `0, 1, 2, 3` can permute or rotate in subspace — directly explaining why `I0` direct frozen plug-in may suffer **coordinate/channel-permutation mismatch** even between identical `TPv2` math, testable cleanly via `I1` channel permutation / `I3` linear alignment!
