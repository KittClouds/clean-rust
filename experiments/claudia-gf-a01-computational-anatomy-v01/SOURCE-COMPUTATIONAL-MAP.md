# SOURCE-COMPUTATIONAL-MAP · `CLAUDIA-GF-A01`

Direct source-level anatomical map grounded strictly in local Python files (`C:\code land\clean-rust\experiments\claudia-gf-v01\src\`). Source SHA-256 digests are cross-recorded in `CHECKPOINT-GENEALOGY.json`.

---

## 1. Unified Curriculum ABI (`src/curriculum/gf_abi.py`)
- **Entity / Pointer Contract:** Up to `MAX_ENT = 64` entities per root, assigned fresh per-batch random orthonormal embeddings `ids: [B, MAX_ENT, D_ID=64]` (`make_ids`), entering neural models ONLY through `U = ids / sqrt(D_ID)`.
- **Public Tokens:** `[B, T, 9]` carrying `(kind, label, aux, polarity, ptr0, ptr1, ptr2, unused, unused)` covering `FACT`, `COMPLETE_SLOT`, `OUT_SLOT`, `GATE`, and semantic rule polarity tags (`POL_POS=1`, `POL_NEG=2`).
- **Targets (Scorer-Only):** `y_clause [B, C, 34]`, `y_perm [B, C]`, `y_fq [B, Q]`, `y_q_conflict [B, Q]`, `y_c_conflict [B, C]` — stripped when `include_targets=False`.
- **Output Heads (`GFHeads`):** Linear projections over `cand [B, C, d]` (`clause: 34x4`, `perm: 2`, `c_conflict: 2`) and `qrep [B, Q, d]` (`fq: 3`, `q_conflict: 2`).

---

## 2. Tensor-Product Lineage (`src/models/tp_lineage.py`)
1. **`TPv0` & `TPv0Wide` (width `d=128` -> `208`):** Unseparated `M1`, `M2` write + learned bilinear role selectors (`sel [N_ACTIONS, H, 2, N_ROLES+1]`). No declared-completeness (`slot`) vs fact separation and no transitive matrix squaring.
2. **`_extract_epistemic_world` (shared `TPv1..TPv3` front-end):** Writes explicit disjoint memories over `U`:
   - `M1_pos`, `M1_neg`, `M1_slot`, `M1_goal`, plus `M2_pos`, `M2_neg`, `M2_slot`, `M2_goal` via `torch.einsum` outer products over valid entity pairs.
   - `_unary_conflict_and_comp_abs` explicitly contrasts fact positivity/negativity against slot declaration (`COMPLETE_ABSENT`, conflicting claims).
3. **`TPv1`:** Reads epistemic unary/binary memories via learned `sel` role selectors without transitive multi-hop composition (`d=1` exact, `d>=2` stalled).
4. **`TPv2`:** Adds `_prepare_world` (building blocked-edge matrices `M2_conn_blk`, `M2_cont_blk`, open-frontier masks `D_open_*`, base matrices `E_reach_base`, `E_cont`, and upstream gate specs `gu_*`, `ge_*`) and `_compose_rounds` (recurrent matrix multiplication `T <- _frobenius_cap(E_k + gamma * _frobenius_cap(T @ E_k, cap_step), cap_total)` with `C_TRANS=4` channels and dynamic upstream `M1_up`). Known defects: 1x-logit gate nets leak `~0.08`, `cap_total = 1.0 + softplus(1.5)` shrinks `d=6`/`R=7..8` cycles.
5. **`TPv3` (`tp_lineage.py:1126-1546`):**
   - Uses `2.0 *` logit scaling in `edge_net`, `gate_edge_net`, and `upstream_net` (`:1264, :1343, :1375`).
   - Raises smooth Frobenius caps to `cap_step = 1.5 + softplus(raw_cap_step)` (`~2.81`) and `cap_total = 4.0 + softplus(raw_cap_total)` (`~6.13`) (`:1331-1332`).
   - Replaces raw/single saturation readout with multi-scale saturation (`raw`, `s/(0.25+|s|)`, `s/(0.04+|s|)`) (`_read_v3`, `:1380-1449`), crisp temperature `sel_temp = 0.30` (`:1466`), canonical `J<=4` 6-pair bilinear readout (`:1481-1507`), and `c_feat_gate` / `c_film` / `q_feat_gate` / `q_film` (`:1511-1533`).
   - **Invariant State Ownership:** `T_reach [B, 4, D, D]`, `T_cont [B, 4, D, D]`, and `M1_up [B, 12, D]` scale strictly in `D=64`, independent of `N` entities (`928.1 KiB` constant at `B=32`).

---

## 3. Relational Graph Lineage (`src/models/rgcn_lineage.py`)
1. **`RGCNv0` / `RecurrentGraphv0` / `RecurrentCondv0`:** Pre-epistemic node/relation graph (`rel [B, M, M, T_REL]`). `RecurrentCondv0` (`:420-470`) fixes `archs2.py:186` duplicate-entity scatter overwrite via additive role accumulation, but re-runs the R-GCN core per candidate chunk (`supports_encode_once=False`).
2. **`build_epistemic_graph(b)` (`:492-533`):** Dynamic node budget `M = n_cur + G_MAX`, `nf [B, M, 34]` (26 entity + 8 gate features, *no `ids` needed*), `rel [B, M, M, 32]`, and explicit 39-channel pairwise epistemic skip tensor `e_ep [B, N, N, 39]` (`positive/negative/slot/conflict/gate`, `out_slot`, `slot_any`, `ge_edge`, `gur_pair`, `guc_pair`, `eye`).
3. **`EpistemicRGCNLayer` (`RGCNv1`, `RGCNv2`, `:536-620`):** Basis-decomposed directed+inverse node updates + sigmoid edge-to-node aggregation (`g_e = sigmoid(e_node_gate(E))`, sums scaling as `sum / sqrt(1 + sum(g_e))`) + GRU edge updates with soft-gated 2-hop composition (`N=24..48` dilution failure).
4. **`EpistemicRGCNLayerV3` (`RGCNv3`, `:690-805`):**
   - Replaces sigmoid edge-to-node aggregation with exact `max`-pool (`e_max_out/in`) + sparse `ReLU`-clamped normalization (`g_e = relu(e_node_gate(E)).clamp_max(1.0)`, normalized by `g_e.sum().clamp_min(1.0)`) (`:742-753`).
   - Combines sparse `ReLU`-clamped 2-hop composition (`:779-786`) with bounded `softmax`-attention 2-hop composition (`:789-796`, strict bounded weights on `tanh` values) + step-conditioned `1/(1+step_idx)` GRU updates (`:765, :800`).
5. **`CrossRoleAttentionReadout` (`:915-1035`) & `EpistemicQueryReadout` (`:808-912`):** Encode-once candidate readout building `J=4` role tokens and `16` pair tokens from converged `(h, E, E_gate, e_ep)` with self-attention + cross-attention.

---

## 4. Hybrid Lineage (`src/models/hybrid_lineage.py`)
1. **`_TPCore` (`:43-147`):** Wraps **`TPv2`'s** `_prepare_world`, `_gate_edge_features`, `_open_frontier_pair`, `step_compose` (`1x`-logit gates, `cap_step=0.5+softplus`, `cap_total=1.0+softplus`), `_read_v2`, and `_read_role_v2`. *(Critical note: uses `TPv2` internals, NOT `TPv3`!)*
2. **`E1_TPToRGCN` (`:166-286`):**
   - Seam Stage 1 (TP front-end): `self.tp_core.prepare_world(b, ids)` + `compose_rounds(w, tp_rounds=2)` -> `_unbind_tp_onto_graph(w, T_reach, T_cont, M1_up, g)` projects unary (`67` ch -> `tp_node [B, N, 67]`) and pairwise (`26` ch -> `tp_edge [B, N, N, 26]`) TP states onto `N` entity nodes & `N x N` entity pairs.
   - Seam Stage 2 (R-GCN back-end): `node_in` (`F_NODE_EP + 67 -> d=136`) and `edge_in` (`D_EDGE_EP + 26 -> d_e=48`) initialize `h0`, `E`, iterated `n_rounds=6` times through `EpistemicRGCNLayerV3`, followed by `CrossRoleAttentionReadout`, `EpistemicQueryReadout`, and `GFHeads`.
3. **`E2_RGCNToTP` (`:291-420`):** Runs `EpistemicRGCNLayerV3` first, lifts converged `(h, E)` via `ids`-projected `M1_rgcn`/`M2_rgcn`, and feeds a `TPv2` unbinding readout (`[u_pos..]` + lifted TP memories).
4. **`E3_ParallelFusion` (`:421-543`):** Runs parallel `_TPCore` (`n_rounds`) + `EpistemicRGCNLayerV3` (`n_rounds`) branches from raw input, merging candidate & query representations via learned gating (`cand_gate`, `q_gate`).
5. **`E4_CoupledRecurrent` (`:548-733`):** Per-step coupled loop (`n_rounds=6`): `(1)` R-GCN `E` modulates TP edge weights via bounded `0.5*tanh` on existing base edges; `(2)` one `tp_core.step_compose`; `(3)` TP `T_reach/T_cont/M1_up` inject gated residual updates back into R-GCN `(h, E)` via `h_couple_gate` / `e_couple_gate`; `(4)` one `EpistemicRGCNLayerV3` step. Candidate/query outputs gate-fuse R-GCN and TP readouts.

---

## 5. Curriculum vs `BANK-v4/v5` Implementations (`BankUnifiedModel`, `:1041-1386` & `bank_abi.py`)
**CRITICAL ARCHITECTURAL DISTINCTION:** `BankUnifiedModel` does **NOT** instantiate curriculum `TPv3`, `RGCNv3`, or `E1_TPToRGCN` classes! Instead:
- **`BANK` Input ABI (`src/bank_adapters/bank_abi.py`):** Maps multi-domain actions (`act_clauses`, `act_bind_*`), offered candidates (`cand_act_idx`, preconditions/permissions), requests (`req_kind`, `req_tuples`), slots, goals, and entity/value tables onto dynamic `bank_ids` (`ent_ids`, etc.). Diagnostic gold channels (`cand_diag_ground`, `cand_diag_conseq`) exist strictly behind `has_diag_*` flags and are zeroed/blocked unless `allow_diagnostic=True`.
- **Bank Backbones (`d=96, d_e=32, train_rounds=(2,4), eval_rounds=3`):**
  - `_tp_compose` (`:1175-1193`) implements a single bilinear matrix composition loop (`c_trans=4`) over entity edges *without* `TPv3`'s 2x-logit gates, without `M1_up` upstream rule tensors, and without `TPv3` canonical argument-pair FiLM readouts.
  - `_BankRGCNLayer` operates on heterogeneous entity-action state (`h_ent`, `E_ent`, `h_act`), enabling 2-hop edge composition for `rgcn_v3`/`e1..e4` and disabling it for `rgcn_v2` (`enable_edge_comp=(backbone != "rgcn_v2")`).
  - Downstream pooling & heads (`world_pool`, `cand_attn`, `cand_upd`, `BankReadoutHeads`) are shared uniformly across all 10 `BANK_BACKBONES`.
  - Consequently, `BANK` comparisons test **structural inductive biases under matched `BankUnifiedModel` readouts**, whereas `gf_curriculum_v01` evaluates the full standalone and `E1–E4` curriculum architectures directly.
