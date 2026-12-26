# DONOR-INTERFACE-MAP · PANTHEON-PROMETHEUS-a001-R2

**Campaign:** `prometheus-a001-r2` (Layer I · The Living Wire)  
**Authority:** `proposed` · **Scientific qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Custody policy:** Read-only Odin `-collection:root` imports against frozen donor directories. Zero donor edits.

---

## 1. Imported Donor Packages & Frozen Source Paths

| Organ | Odin Import Path | Package | Frozen Source Directory | Integration Status |
|---|---|---|---|---|
| **AXON** | `root:axon_tile/src` | `axon_tile` | `C:\code land\clean-rust\Orraea-Odin\axon_tile\src\` | Active (native SPSC, 3-VC XBar, window, lineage, CRC32) |
| **DENDRITE** | `root:dendrite_axon/src` | `dendrite_axon` | `C:\code land\clean-rust\Orraea-Odin\dendrite_axon\src\` | Active (native GS i128 orthogonalizer, Dendrite_Slot_32 M1/sleep/prune, window, lineage) |
| **QST-V3** | `root:qst-v3/src` | `qst_v3` | `C:\code land\clean-rust\Orraea-Odin\qst-v3\src\` | Active (native `Parity(16,1)`, `Parity(64,1)`, `Parity(256,4)`, `parity_step`, `One_Hot`) |
| **WALSHVEIL** | `root:walshveil/src` | `walshveil` | `C:\code land\clean-rust\Orraea-Odin\walshveil\src\` | Active (native streaming Walsh pinch isolation, FWHT spectrum, Parseval check) |

All 117 donor and `prometheus-a001` predecessor files are pre-hashed in `CUSTODY-BASELINE.json` and re-verified post-run in `CUSTODY-RECEIPT.json`.

---

## 2. Exact Invoked Symbols, Domains & Causal Downstream Consumers

### 2.1 AXON (`axon_tile`)
- **State structures:** `Axon_Event_64` (`64 B`, `#align(64)`), `Axon_Window_16` (`16 B`), `Axon_Lineage_16` (`16 B`), `AXT_SPSC_Ring` (cap 64, usable 63), `AXT_3VC_XBar` (3 VCs × 64 credits, `active_mask`, `quiesced_mask`, `live_epoch`, `fence_rejects`).
- **Invoked procedures:**
  - `axt_spsc_push`, `axt_spsc_pop` — SPSC transport arm.
  - `axt_xbar_init`, `axt_xbar_push`, `axt_xbar_pop_rr`, `axt_xbar_apply_ctl` — 3-VC crossbar transport arm and live topology control (`Graft`, `Detach`, `Quiesce`, `Wake`, `Fence`).
  - `axt_win_put`, `axt_win_tick_gap` — RFC 1982 u32-wrap-safe sequence acceptance, duplicate suppression, out-of-window retry, and TTL gap skip on receiver ingress.
  - `axt_lin_from_root`, `axt_lin_merge`, `axt_lin_effective_count` — bounded lineage root tracking, cycle/echo detection (`AXT_LF_CYCLE_HIT`), cross-epoch ambiguity (`AXT_LF_AMBIGUOUS` → `AXT_BELNAP_CONTESTED`), and retraction masking.
  - `axt_seal_event`, `axt_verify_event` — unkeyed 44-byte CRC32 frame check (paired with separate full-frame adapter integrity digest).
- **Subtle donor contract observed during preflight inspection:**
  - `axt_xbar_push` returns `true` for control operations (`op != .Data`) and for dormant/detached suppression (`(active_mask & bit) == 0 || (quiesced_mask & bit) != 0`) WITHOUT enqueueing into `xb.rings`. Our transport wrapper inspects `xb.counts[0]+xb.counts[1]+xb.counts[2]` before and after `axt_xbar_push` so control ops and dormant suppressions are NEVER miscounted as enqueued data messages.
- **Downstream consumer:** `Owner_Receiver` (delivery, sequence admission, lineage certification, Belnap status) and `Owner_Transport` (topology gating and epoch fencing).

### 2.2 DENDRITE (`dendrite_axon`)
- **State structures:** `Axon_Event_64` (`64 B`, `#align(64)` — distinct layout from `axon_tile`), `Axon_Window_16`, `Axon_Lineage_16`, `DA_GS_Basis` (exact `i128` 4-vector Gram-Schmidt orthogonal basis), `Dendrite_Slot_32` (`32 B`, `m1: [12]i16`, `pol_flip`, `gen_id`).
- **Invoked procedures:**
  - **Genuine dendritic computational kernels (causally determine downstream predictions & adaptation):**
    - `da_gs_add_i128`, `da_gs_proj_i128` — exact `i128` Gram-Schmidt orthogonal projection separating redundant/recycled observer evidence from genuinely orthogonal novel evidence (`proj_norm_sq`). Zero floating-point error.
    - `da_pred_m1_slot`, `da_slot_learn`, `da_slots_dup`, `da_canonical_sig` — online 12-feature Hebbian-majority dendritic specialist learning, prediction, multi-slot regime memory, and duplicate slot pruning.
  - **Receiving-side provenance & sequence verification (post-ABI conversion):**
    - `da_win_put`, `da_lin_from_root`, `da_lin_merge`, `da_lin_effective_count`.
- **Downstream consumer:** `Owner_Dendrite` emits the reaction's fused prediction `y_pred`, novelty/orthogonality energy `gs_residual_energy`, and error/conflict signals consumed by `Owner_Adaptive_Response` to drive AXON topology controls.

### 2.3 QST-V3 (`qst_v3`)
- **State structures:** `Parity(16, 1)`, `Parity(64, 1)`, `Parity(256, 4)`, `One_Hot` (specialist control).
- **Invoked procedures:**
  - `parity_step` (both `eager = false` transform-skipping and `eager = true` reference modes), `walsh_code`, `need_at`, `one_hot_step`.
- **Input domain:** Noisy K-sign Walsh parity mask `[W]u64` (`K in {16, 64, 256}`, `Sign.EITHER` or `Sign.KNOWN`), generated solely by the environment.
- **Output semantics:** `(key: u16, is_turned: bool, top: i16, level: i32, need: i16, transforms: u32)`.
- **Downstream consumer:** `Owner_Sender` encodes QST-V3's output packet into an `axon_tile.Axon_Event_64` frame for AXON transmission (or direct-call baseline arm).

### 2.4 WALSHVEIL (`walshveil`)
- **State structures:** `Wv_Partition` (`k = 4`, `width = 2`, `dim = 8`), `Wv_Label_Schedule` (`STANDARD`, `m = 2`, `4` probes; or `ODD_PARITY`, `m = 3`, `8` probes), `Wv_Operator`, `Wv_Stream`, `Wv_Thread`, `Wv_Spectral_View`, `Wv_Receipt_64`.
- **Invoked procedures:**
  - `partition_even`, `labels_make`, `stream_begin`, `stream_run`, `stream_finish` — exact integer block-projection interference isolation (`F(x) = A x` with strong cross-block interference `A_ij` for `i != j`, recovering exact diagonal `A_ii x_i` without interference).
  - `spectral_forward`, `channel`, `parseval_holds` — exact integer FWHT decomposition of the `2^m` sign-corrected probe responses and Parseval energy verification (`sum ||channel||^2 == 2^m * sum ||response||^2`).
- **Input domain:** Admitted linear block-interfered observation operator `A_t in Z^{8x8}` and probe vector `x_t in {-2, -1, 1, 2}^8` (fits well inside `MAX_BITS = 58`).
- **Output semantics:** Isolated block diagonal projections `acc[0..7]` (`Wv_Status = CERTIFIED_EXACT`), decoded isolated block class `key_b in 0..3`, off-diagonal interference energy from non-zero Walsh channels, and Parseval certification bit.
- **Downstream consumer:** `Owner_Sender` encodes WALSHVEIL's isolated output into an `axon_tile.Axon_Event_64` frame for AXON transmission to `Owner_Receiver` and `Owner_Dendrite` (or direct-call / WALSHVEIL-alone control arms).

---

## 3. Existing Integration References Inspected
- `Orraea-Odin/pantheon/attempts/lacey-a008/src/c8_donors.odin` — verified clean direct imports of `axon_tile` and `walshveil`.
- `Orraea-Odin/novelty/src/nov_adapters.odin` — verified `-collection:root` pattern and `dendrite_axon` (`da_win_put`, `da_lin_from_root`, `da_lin_merge`, `DA_GS_Basis`, `da_gs_add_i128`) invocation pattern.
- `Orraea-Odin/qst-v3/src/parity.odin`, `walsh.odin`, `types.odin`, `one_hot.odin` — verified `Parity($K, $W)` parametric struct and `parity_step` exact eager/skipping contract.
