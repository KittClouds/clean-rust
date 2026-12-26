# AXON · `axon-living-bus-a001` Baseline Fairness Audit

Authority: `proposed` · Qualification: `HOLD` · Review: `ai_only`.

- **Identical deterministic streams:** Every arm within each pass receives identical `SplitMix64` (or verbatim draft `random.Random` for exact Pass 1/2 reproduction) event streams, seeds (`0..31`), and topology schedules.
- **Full control-plane & read-plane billing:**
  - Pass 1 reports **both** write+ctrl (`9.26×` / `3.13×`) and total Read+Write+Ctrl (`4.09×` / `1.38×`), charging `16 B` per `FENCE`/route delta and `(64 + 8) B` per consumer read.
  - Pass 5 charges `16 B` per `WAKE`/`GRAFT`/`DETACH`/`FENCE` delta including duplicate-`GRAFT` idempotence checks.
  - Pass 6 charges `16 B` per `GRAFT`/`DETACH` and `80 B` (`64 B` fallback unicast + `16 B` miss notice) per demand miss; compares both unbilled `static_sub` (`25.00%` hit) and fair `static_sub_fallback` (`6,553,600 B`). `direct_oracle_upper` is explicitly labeled a non-deployable ceiling.
- **No silent oracle or hidden credit:** `axon_vc_credit_rr` operates strictly under finite bounded VC pools (`CAP_DATA=4, CAP_CTRL=2, CAP_ESC=2`) with per-tick conservation invariant checks (`0` violations across `32` seeds). `Cold-H` spawns a fresh child OS process with zero shared memory.
- **Non-claim:** This campaign is a zero-float Python cost-and-correctness model. It does **not** establish native hardware throughput, CPU cache latency, or lock-free multi-core scaling.
