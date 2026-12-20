# CHANNEL-DEPENDENCY-MAP · `CLAUDIA-GF-A02-CS`

**Expedition / Gate:** `claudia-gf-a02-first-transplant-v01` / `Gate CS-00`  
**Verification Status:** `STATIC_SOURCE_AUDIT_ONLY` (**Runtime Verification: `UNEXECUTED — AWAITING OWNER:GO`**)  
**Audited Source Files:**
- `C:\code land\clean-rust\experiments\claudia-gf-v01\src\models\tp_lineage.py` (`45-107`, `315-455`, `540-670`, `720-1055`, `1126-1460`)
- `C:\code land\clean-rust\experiments\claudia-gf-v01\src\models\hybrid_lineage.py` (`43-286`)

---

## 1. Executive Static Determination (`G <= S4 x S4`)

Line-by-line inspection of `_TPCore`, `TPv2`, `TPv3`, and `E1_TPToRGCN` establishes the **static source-level hypothesis** that the exact channel-reparameterization symmetry group of the shared `4,901`-parameter TP composer is the full direct product:

$$G_{\text{static}} = S_4^{(r)} \times S_4^{(c)}, \quad |G_{\text{static}}| = 24 \times 24 = 576$$

Subject to mandatory `Gate CS-00` runtime parity verification upon `OWNER:GO`:
1. **Reachability (`r`, `C_TRANS = 4`) and Containment (`c`, `C_TRANS = 4`) are statically independent:** Despite sharing the downstream MLP `upstream_net` (`34 -> 48 -> 3`), `upstream_net[0]` (`nn.Linear(34, 48)`) receives reachability channels exclusively on input columns `0:16` (`sr_u * kr`, `sr_u_sat * kr`, `open_r * kr`, `open_r_sat * kr`) and containment channels exclusively on disjoint input columns `16:32` (`sc_u * kc`, `sc_u_sat * kc`, `open_c * kc`, `open_c_sat * kc`), with `32:34` receiving invariant `gu_kind`.
2. **Upstream memory `M1_up [B, 12, D]` is strictly fixed (`I`) across all `576` transformations:** Because `upstream_net` outputs semantic slots `(up_S, up_P, up_Pnc)` into fixed entity-state positions consumed identically by `_gate_edge_features(w, M1_up)` (`tp_lineage.py:850-879`) and `E1_TPToRGCN._unbind_tp_onto_graph` (`hybrid_lineage.py:216-225`), permuting the input columns of `upstream_net[0]` coherently leaves `up_scores` and `M1_up` bitwise invariant (up to float summation order).
3. **Scalar Frobenius caps (`raw_cap_step`, `raw_cap_total`) and saturated edge maxes (`tp_edge[..., 24:26]`) are strictly invariant (`I`):** `_frobenius_cap` (`tp_lineage.py:98-106`) reduces strictly per channel `dim=(-2, -1)` with a shared scalar multiplier `cap_mult`; `s_r_sat` and `s_c_sat` (`hybrid_lineage.py:229-230`) reduce via `.max(dim=-1)` over `c = 0..3`, which is permutation-symmetric.
4. **Entity-frame conjugation (`O(D_ID)`) is strictly orthogonal to `S4 x S4`:** Ephemeral basis rotation `U' = U Q` conjugates `M' = Q^T M Q` and `T' = Q^T T Q` while leaving inner products (`U M U^T`, `u_x T u_y`) invariant independently of channel indexing `c in {0,1,2,3}`.

---

## 2. Channel-by-Channel & Parameter-by-Parameter Dependency Graph

### 2.1 TP Composer Internals (`4,901` Parameters across `E1._TPCore`, `TPv2`, `TPv3`)

| Operation / State | Source Line(s) | Channel Sector | Parameter Coherent Action `(pi_r, pi_c)` | Shared / Fixed Inputs & Dependencies |
|---|---|---|---|---|
| `reach_edge_net` (`18 -> 48 -> 4`) | `hybrid:49-51`, `tp:665, 1158, 1264` | **`pi_r`** | Permute output rows of `reach_edge_net[2].weight` (`[4, 48]`) and `bias` (`[4]`) by `pi_r` | Reads invariant 18-ch `_read_local_edge_bundle(ux, uy, w)` (`tp:631-642`) |
| `cont_edge_net` (`18 -> 48 -> 4`) | `hybrid:50-52`, `tp:670, 1159, 1268` | **`pi_c`** | Permute output rows of `cont_edge_net[2].weight` (`[4, 48]`) and `bias` (`[4]`) by `pi_c` | Reads invariant 18-ch `_read_local_edge_bundle` |
| `gate_edge_net` (`10 -> 32 -> 4`) | `hybrid:54, 100`, `tp:935, 1163, 1343` | **`pi_r`** ONLY | Permute output rows of `gate_edge_net[2].weight` (`[4, 32]`) and `bias` (`[4]`) by `pi_r` | Reads invariant 10-ch `_gate_edge_features(w, M1_up)`; modulates ONLY `E_reach_base` (`sub_w`, `ge_base_w`) |
| `E_reach_base`, `E_reach_k`, `T_reach` | `hybrid:95, 104-109`, `tp:940-947` | **`pi_r`** | Tensor slice `[:, pi_r, :, :]` | Diagonal channel-wise composition `einsum("bcde,bcef->bcdf")` |
| `E_cont`, `T_cont` | `hybrid:96, 111-112`, `tp:949-951` | **`pi_c`** | Tensor slice `[:, pi_c, :, :]` | Diagonal channel-wise composition `einsum("bcde,bcef->bcdf")` |
| `raw_gamma_r` (`(1, 4, 1, 1)`) | `hybrid:61`, `tp:1171` | **`pi_r`** | Tensor slice `[:, pi_r, :, :]` | None across channels |
| `raw_gamma_c` (`(1, 4, 1, 1)`) | `hybrid:62`, `tp:1172` | **`pi_c`** | Tensor slice `[:, pi_c, :, :]` | None across channels |
| `raw_cap_step`, `raw_cap_total` (`()`) | `hybrid:63-64`, `tp:98-106, 1173-1174` | **Invariant (`I`)** | **Unchanged** (scalar shared across `T_reach`, `T_cont`) | `_frobenius_cap` computes `sum(dim=(-2,-1))` per channel `c` |
| `_open_frontier_pair` | `hybrid:118-119`, `tp:881-908` | **`pi_r`** (conn) / **`pi_c`** (cont) | Output `[..., pi_r]` or `[..., pi_c]` | `I_ent.unsqueeze(1) + T` acts channel-by-channel |
| `upstream_net[0]` (`nn.Linear(34, 48)`) | `hybrid:58, 121-128`, `tp:963-970` | **Split Input: `pi_r` (`0:16`) + `pi_c` (`16:32`) + `I` (`32:34`)** | Permute `weight[:, 0:16]` in `4` blocks of `4` by `pi_r`; permute `weight[:, 16:32]` in `4` blocks of `4` by `pi_c`; `weight[:, 32:34]` and `bias` **unchanged** | Output (`48 -> GELU -> 3`) is strictly **`I`**; hence `up_scores` and `M1_up [B, 12, D]` stay **invariant** |
| `gate_summary_net` (`10 -> 24 -> 4`, standalone `TPv2`/`TPv3` only) | `tp:1024, 1165, 1434` | **Invariant (`I`)** | **Unchanged** | Unused by `_TPCore`; reads invariant `gf = _gate_edge_features(w, M1_up)` |

### 2.2 Uniform Gather Convention & Downstream Recipient Projections (`node_in`, `edge_in`)

**Locked Algebraic Index Identity (Gather Convention):**
For a permutation list `perm = [p_0, p_1, p_2, p_3]` acting by **tensor gather** `z_new = z[..., perm]` (so `z_new[..., i] = z[..., perm[i]]`, equivalently matrix action `z_new = P z` with `(P)_{i,j} = delta_{j, perm[i]}`):
- Output rows of channel-producing linear layers transform as `V_new = V[perm, :]`, `c_new = c[perm]`.
- Input columns of any downstream linear layer `y = W z + b` compensate as `W P^T`, whose `i`-th column is `W[:, perm[i]]` — i.e., **`W_new = W[:, perm]` using the exact same gather array `perm`** (NOT `inv_perm`). Thus `(W_new @ z_new)[r] = sum_i W[r, perm[i]] * z[perm[i]] = (W @ z)[r]` identically. *(For standalone seam-only inversion without modifying composer weights: undo `z_new = z[perm]` via `z_restored = z_new[inv_perm]`, since `perm[inv_perm[k]] == k`.)*

Under internal composer reparameterization `(pi_r, pi_c)` (`M1_up` invariant):

| Interface Slice | Count | Symbol(s) | Transformation Under `z[perm]` | Recipient Coherent Compensation (`W[:, perm]`) |
|---|---|---|---|---|
| `tp_node[..., 0:39]` | `39` | `u_pos` (`0..4`), `u_neg` (`5..9`), `u_slot` (`10..17`), `u_goal` (`18..22`), `u_conf` (`23..29`), `u_comp_abs` (`30..34`), `has_r` (`35..38`) | **Strictly Fixed (`I`)** (pure public projections; DO NOT permute) | `E1.node_in.weight[:, 34+0 : 34+39]` unchanged |
| `tp_node[..., 39:59]` | `20` | `up_S` (`39..42`), `up_P` (`43..46`), `up_Pnc` (`47..50`), `up_dir` (`51..54`), `up_opp` (`55..56`), `up_pnc` (`57..58`) | **Invariant (`I`)** whenever `upstream_net[0]` is coherently reparameterized | `E1.node_in.weight[:, 34+39 : 34+59]` unchanged |
| `tp_node[..., 59:63]` | `4` | `r_max_out = (s_r * pm).max(dim=2).values` | Gather by **`pi_r`** (`[pi_r]`) | Compensate `E1.node_in.weight[:, 34+59 : 34+63]` by **`[:, pi_r]`** |
| `tp_node[..., 63:67]` | `4` | `c_max_out = (s_c * pm).max(dim=2).values` | Gather by **`pi_c`** (`[pi_c]`) | Compensate `E1.node_in.weight[:, 34+63 : 34+67]` by **`[:, pi_c]`** |
| `tp_edge[..., 0:4]` | `4` | `s_r` | Gather by **`pi_r`** (`[pi_r]`) | Compensate `E1.edge_in.weight[:, 39+0 : 39+4]` by **`[:, pi_r]`** |
| `tp_edge[..., 4:8]` | `4` | `s_c` | Gather by **`pi_c`** (`[pi_c]`) | Compensate `E1.edge_in.weight[:, 39+4 : 39+8]` by **`[:, pi_c]`** |
| `tp_edge[..., 8:12]` | `4` | `or_tot` | Gather by **`pi_r`** (`[pi_r]`) | Compensate `E1.edge_in.weight[:, 39+8 : 39+12]` by **`[:, pi_r]`** |
| `tp_edge[..., 12:16]` | `4` | `or_unblk` | Gather by **`pi_r`** (`[pi_r]`) | Compensate `E1.edge_in.weight[:, 39+12 : 39+16]` by **`[:, pi_r]`** |
| `tp_edge[..., 16:20]` | `4` | `oc_tot` | Gather by **`pi_c`** (`[pi_c]`) | Compensate `E1.edge_in.weight[:, 39+16 : 39+20]` by **`[:, pi_c]`** |
| `tp_edge[..., 20:24]` | `4` | `oc_unblk` | Gather by **`pi_c`** (`[pi_c]`) | Compensate `E1.edge_in.weight[:, 39+20 : 39+24]` by **`[:, pi_c]`** |
| `tp_edge[..., 24]` | `1` | `s_r_sat = (s_r/(0.25+\|s_r\|)).max(-1)` | **Strictly Invariant (`I`)** | `E1.edge_in.weight[:, 39+24]` unchanged |
| `tp_edge[..., 25]` | `1` | `s_c_sat = (s_c/(0.25+\|s_c\|)).max(-1)` | **Strictly Invariant (`I`)** | `E1.edge_in.weight[:, 39+25]` unchanged |

> **Standalone Donor Note (`TPv2` `_read_v2` & `TPv3` `_read_v3`):** If internal reparameterization (`§5.3`) is also applied to standalone `TPv2` (`cmlp`/`qmlp` input slices) or `TPv3` (`c_in`/`c_feat_gate`/`q_in`/`q_feat_gate`/`pair_proj[0]` input slices), those donor-side linear layers also consume `(s_r, s_r_sat, sr_r, sr_r_sat, s_c, s_c_sat, sr_c, sr_c_sat, or_*, oc_*)` (and `_sharp` in `TPv3`, `tp:1380-1449`), plus note `E1`'s `tp_node` & `tp_edge` omit raw `or_blk`, `oc_blk`, `sr_r`, `sr_c`, and `_sharp` features.

---

## 3. Mathematical Obstructions to Larger Symmetry Claims (`NOT_A_SYMMETRY`)

The source code establishes **four exact obstructions** forbidding non-permutation symmetry claims (`§5.1`, `§5.4`):
1. **General Orthogonal / Linear Channel Mixing (`A in O(4)` or `GL(4)` outside signed/unsigned permutations):** Violated by `(i)` per-channel bilinear matrix composition `T_c @ E_c` (`(A T)_c (A E)_c != (A (T E))_c`), `(ii)` nonlinear `torch.sigmoid` elementwise edge/gate activations (`reach_edge_net`, `cont_edge_net`, `gate_edge_net`), `(iii)` channel-wise `_frobenius_cap`, and `(iv)` cross-channel `.max(dim=-1)` in `s_r_sat`/`s_c_sat`.
2. **Positive Channel Scaling (`T'_c = a_c T_c`, `a_c > 0, a_c != 1`):** Violated by `(i)` additive entity identity `_open_frontier_pair` (`I_ent + T`, breaking homogeneity), `(ii)` fixed saturation constant `0.25` in `x / (0.25 + |x|)`, `(iii)` `_frobenius_cap` scaling relative to `||E_base||_F`, and `(iv)` fixed subtraction bound `w["ge_base_w"]` in `(0, 1)`. Therefore positive scale calibration belongs strictly to **`T2`/`T3` functional calibration**, never `CS-H1` exact gauge symmetry.
3. **Partial Block Permutations (`Negative Control`):** Permuting `tp_edge[0:4]` without `tp_edge[8:16]` and `tp_node[59:63]`, or permuting `reach_edge_net` without `gate_edge_net`/`raw_gamma_r`/`upstream_net[0][:, 0:16]`, breaks composer/recipient correspondence.
4. **Permuting Typed Channels `0:39` or `39:59`:** Violates explicit semantic slot/predicate meaning and `M1_up` identity.

---

## 4. Planned `Gate CS-00` Runtime Protocol (Locked Pending `OWNER:GO`)

1. **Pre-Execution Algebraic Identity Verification:** Verify algebraically on linear projections (`W[:, perm] @ z[perm] == W @ z`) and tensor slices before full execution, using **non-involutive 3-cycles** (e.g. `[1, 2, 0, 3]`) and **4-cycles** (e.g. `[1, 2, 3, 0]`, order 4) where `perm != inv_perm`.
2. **Positive Seam Control (`§5.2`):** Apply non-involutive `(pi_r, pi_c) in S4 x S4` by gather `z[perm]` to `tp_node`/`tp_edge` and explicit gather-inverse `z_new[inv_perm]` before recipient -> verify exact seam restoration.
3. **Internal Reparameterization Control (`§5.3`):** Construct isolated copy of `E1.tp_core` + `E1.node_in`/`edge_in`, apply coherent `(pi_r, pi_c)` gather reparameterization (`V[perm, :]` and `W[:, perm]`) across Table 2.1 & Table 2.2 (including non-involutive 3- and 4-cycles generating `S4 x S4`; zero parent checkpoint mutation). Distinguish **algebraic symmetry** from **floating-point parity** by recording per-stage residuals (`E_reach_base`, `E_cont`, `E_reach_k`, `T_reach`, `T_cont`, `M1_up`, `tp_node`, `tp_edge`, logits), declared float32 tolerances (`<= 1e-6`), and generator-level evidence. Note explicitly that `G = S4 x S4` invariance does **not** prove maximality of the full parameter symmetry group.
4. **Negative Controls (`§5.4`) — Retain Insensitive Controls:** Test inconsistent partial block permutation, omitted `gate_edge_net`, omitted `upstream_net`, uncorrected recipient `W`, invalid `U`, and orthogonal `O(4)` rotation. **Retain and report** all outcomes, including cases where channel redundancy (`CS05`) renders an inconsistent permutation functionally insensitive on downstream accuracy while altering intermediate tensors.
5. **State & Allocation Audit:** Record live tensor allocations (`float32`), reconciling carried `(T_reach, T_cont, M1_up)` (`131.0 KiB/root`; `4,192.0 KiB = 4.09 MiB` at `B=32`) vs A01's historical `928.1 KiB` note plus transient `E_base` / `w` / `tp_edge` allocations.
6. **Artifact Output on `OWNER:GO`:** Write `SYMMETRY-REPARAMETERIZATION-RECEIPTS.json` and classify `EXACT_SYMMETRY_VERIFIED` vs `NOT_A_SYMMETRY`.
