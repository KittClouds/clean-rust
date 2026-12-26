# INFORMATION-FLOW-CONTRACT · PANTHEON-PROMETHEUS-a001-R2

**Campaign:** `prometheus-a001-r2` (Layer I · The Living Wire)  
**Authority:** `proposed` · **Scientific qualification:** `HOLD`

---

## 1. Strict Eight-Owner State Separation

Every experimental reaction enforces compile-time and structural ownership boundaries across eight distinct state structs. No downstream owner holds a pointer to an upstream owner or to ground truth.

| # | State Owner Struct | Permitted Read Access | Prohibited Access |
|---|---|---|---|
| 1 | `Owner_Env_Eval` | Immutable `Env_History` (ground truth, schedule, noise realizations) | Never passed to Owners 2–8 |
| 2 | `Owner_Obs_A_QST` | Current tick's admitted Walsh sign mask `qst_mask[W]` + `obs_a_outage` + own `qst.Parity(K,W)` / `qst.One_Hot` state | Ground truth, future ticks, habitat ID, Observer B, Receiver |
| 3 | `Owner_Obs_B_WV` | Current tick's admitted linear block operator `(wv_diag, wv_cross_off, wv_x)` + `obs_b_outage` + own `wv.*` buffers | Ground truth, future ticks, habitat ID, Observer A, Receiver |
| 4 | `Owner_Sender` | Current tick's `Obs_A_Packet` / `Obs_B_Packet` (only for enabled observers), own send policy state (`C0/C1/C2`, last sent packet, heartbeat counter, local `seq`, `epoch`) | Ground truth, Receiver state, Transport queue internals |
| 5 | `Owner_Transport` | Frames submitted by `Owner_Sender`, control frames from `Owner_Adaptive_Response`, current tick's link impairment parameters (`delay`, `reorder`, `dup`, `link_down`, `corrupt`), native `AXT_SPSC_Ring` / `AXT_3VC_XBar` + `InFlight_Pipe` | Ground truth, Sender private observations not submitted |
| 6 | `Owner_Receiver` | Own prior state, frames actually delivered by `Owner_Transport` at tick `t`, local clock `t`, authorized retraction notices, native `axt.Axon_Window_16`, `da.Axon_Window_16`, `axt.Axon_Lineage_16`, `da.Axon_Lineage_16` | Sender observations, Observer A/B state, undelivered in-flight frames, ground truth |
| 7 | `Owner_Dendrite` | Receiver's delivered/admitted evidence view (`Rx_Evidence_View`), delayed 1-tick causal feedback (`prev_pred_ok` strictly for `t-1` AFTER `t-1` was scored, only when feedback is enabled), native `da.DA_GS_Basis` & `da.Dendrite_Slot_32[4]` | Ground truth for tick `t`, future ticks, Sender state |
| 8 | `Owner_Adaptive_Response` | Receiver & Dendrite observable telemetry (`rx_age`, `belnap`, `dup_rate`, `recent_err`, `gs_orth_energy`, `conflict_streak`) | Ground truth, habitat labels, future link schedule |

### Explicitly Prohibited Anti-Pattern
`delivered := current_sender_observation` when no message has been delivered is **structurally impossible** in the transport arm because `Owner_Receiver` has no reference to `Owner_Sender`, `Owner_Obs_A_QST`, or `Owner_Obs_B_WV`. The direct-call baseline (`ARM_DIRECT_CALL`) is a separate, explicitly labeled execution arm that never claims AXON transport delivery.

---

## 2. Communication Policies (`C0`, `C1`, `C2`) & Evidence Provenance Tags

Every tick at `Owner_Receiver` tags each observer channel with an explicit `Evidence_State` enum:
- `EVID_NONE`: no valid message has ever arrived on this channel.
- `EVID_NEW`: a freshly delivered, integrity-verified, window-accepted, non-retracted, non-ambiguous event arrived on tick `t`.
- `EVID_HELD`: no new event arrived on tick `t`; prior delivered value is retained (`C1` sample-and-hold, age `<= expire_ttl`).
- `EVID_REPEATED`: a duplicate sequence or recycled lineage root arrived (`axt_win_put == .Duplicate` or `AXT_LF_CYCLE_HIT`); rejected from incrementing independent support.
- `EVID_DELAYED`: delivered message has `local_tick - emit_tick > 1`.
- `EVID_EXPIRED`: held observation age exceeded `expire_ttl`; cleared to uninformative/unknown.
- `EVID_RETRACTED`: lineage root was retracted (`ret_mask` clears all active roots → `BELNAP_UNKNOWN`).
- `EVID_CONTESTED`: cross-epoch lineage ambiguity (`AXT_LF_AMBIGUOUS` → `BELNAP_CONTESTED`) or unresolvable contradiction.

| Policy | Sender Rule | Receiver Rule on Arrival Tick | Receiver Rule on Silent Tick |
|---|---|---|---|
| **C0 · Continuous** | Transmit every tick where observer is live | Admitted reception update (`EVID_NEW` / `EVID_DELAYED`) | Wait (no fresh data; prior ages toward `EVID_EXPIRED`) |
| **C1 · Event-triggered, sample-and-hold** | Transmit only when observed answer/class changes OR heartbeat interval elapses | Admitted reception update (`EVID_NEW`) | Retain last delivered observation tagged `EVID_HELD` (until `expire_ttl`); never counted as fresh independent evidence |
| **C2 · Event-triggered, event-only** | Same event trigger as `C1` | Admitted reception update (`EVID_NEW`) | **No dendritic reception update performed**; local prior prediction persists without re-ingesting held evidence |

---

## 3. Transport Conservation Invariant

At every tick and at trial termination:
```
actual_enqueues == delivered_primary + currently_in_axon_ring + currently_in_wire_flight + explicitly_discarded_queued
```
- Control operations (`Graft`, `Detach`, `Quiesce`, `Wake`, `Fence`) are counted in `accepted_ctrl_ops` (or `epoch_rejects`), never in `actual_enqueues`.
- Dormant/detached node suppressions inside `axt_xbar_push` are counted in `dormant_suppressed`, never in `actual_enqueues`.
- Wire-injected duplicate copies (`H12_DUPLICATE_DELIVERY`) are counted separately in `wire_dups_injected` so primary queue conservation remains exact (`0` residual).
- Any items remaining in `AXT_SPSC_Ring`, `AXT_3VC_XBar`, or `InFlight_Pipe` at trial end are accounted in `pending_at_termination`.
