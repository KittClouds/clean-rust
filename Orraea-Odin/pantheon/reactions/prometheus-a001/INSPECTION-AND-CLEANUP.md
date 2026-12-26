# PROMETHEUS-a001 · Inspection & Cleanup Receipt

Per `AGENTS.md` **Mandatory · Inspect & Clean Up**:

## 1. What Was Inspected
- Preflight source inspection of actual on-disk donor files:
  - `axon_tile/src/axon_tile_types.odin`
  - `dendrite_axon/src/da_types.odin`
  - `qst/src/types.odin`
  - `nemesis/src/types.odin`
  - Directory inventories for `walshveil/` and `prismatic/`
- Post-run inspection of `prometheus-a001/src/main.odin`, `prometheus_verify.py`, `REACTION-POPULATION.csv`, `FUNCTIONAL-FRONTIERS.csv`, `RUNTIME-ACCOUNTING.json`, and `RETAINED-SPECIMENS.json`.

## 2. Defects & Weaknesses Discovered (Adversarial Self-Review)
1. **Single-trial `best_prog` selection bias:** `if p == 2 && fam == 5 && c > best_prog_score` selects a program (`0x573`) that hit `256/256` on a single trial (likely a clean stable `hab=0` habitat), NOT a multi-habitat cross-validated mean. **Status: UNRESOLVED (documented honestly in `DISCOVERY-LEDGER.md` and `FAILURE-LEDGER.md`).**
2. **Synchronous zero-delay `AXON` ring in `run_trial`:** pushing and popping in the same tick masks message-delay and reordering effects, producing identical `161/256` topology means and `169/256` ablation means. **Status: UNRESOLVED (documented honestly in `EMERGENCE-REPORT.md`).**
3. **Integer-truncated averages:** `avg_correct_per_256 = fam_correct / fam_trials` truncates fractional differences smaller than `1/256`. **Status: UNRESOLVED (noted; raw `correct_ticks` and `trials` are preserved in CSVs).**
4. **Local ABI-matched reimplementations vs direct donor package imports:** `main.odin` reimplements `AxonEvent64`, `dendrite_merge_belnap`, and `nemesis_run_prog` locally with exact `#assert` layout checks rather than importing the donor packages directly. **Status: UNRESOLVED (documented in `DONOR-INTERFACE-MAP.md` and `FAILURE-LEDGER.md`).**

## 3. What Was Verified
- Hygiene: `float=0`, `do=0`, zero hardware division in computational kernels.
- Independent Python verification (`prometheus_verify.py`): Belnap algebra (`commutative`, `idempotent`, `identity`, `associative`) and `AXON` 64-entry ring FIFO/overflow exact.
- Full 600-second monotonic runtime completed cleanly (`600,008 ms`, exit `0`, `143,282,176` trials, `36,680,237,056` ticks).
- Donor custody: zero edits to any frozen donor tree (`CUSTODY-RECEIPT.json`).

## 4. What Remains Unresolved
- Functional emergence under asymmetric observer outage, genuine multi-tick `AXON` delivery delay/reordering, and multi-habitat cross-validated program selection remain open for a future Layer I-R2 / Layer II commission.
- No unresolved defect is silently classified as closed.
