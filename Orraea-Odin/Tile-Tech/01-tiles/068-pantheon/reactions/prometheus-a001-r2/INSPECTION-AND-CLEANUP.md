# INSPECTION-AND-CLEANUP · PANTHEON-PROMETHEUS-a001-R2

**Mandatory receipt per `AGENTS.md` (Mandatory · Inspect & Clean Up) & Acceptance Gate `R2-G16`**  
**Campaign:** `prometheus-a001-r2` · **Review:** `ai_only_self_audit` · **Qualification:** `HOLD`

---

## 1. What Was Inspected
1. **Preflight source code audit (actual `.odin` files, not READMEs):**
   - `Orraea-Odin/axon_tile/src/{axon_tile_types,axon_tile_kernels,axon_tile_cold_h}.odin`
   - `Orraea-Odin/dendrite_axon/src/{da_types,da_axon,da_dendrite,da_cold_h}.odin`
   - `Orraea-Odin/qst-v3/src/{types,parity,walsh,one_hot}.odin`
   - `Orraea-Odin/walshveil/src/{wv_types,wv_basis,wv_fwht,wv_pinch,wv_prism,wv_parallax,wv_aegis,wv_holo,wv_normlock}.odin`
   - Reference adapters: `pantheon/attempts/lacey-a008/src/c8_donors.odin`, `novelty/src/nov_adapters.odin`.
2. **Post-implementation source & trace audit (`src/*.odin`):**
   - Verified zero floats (`float=0`), zero `do` (`do=0`), zero struct `transmute` between `axon_tile.Axon_Event_64` and `dendrite_axon.Axon_Event_64`, zero ground-truth access by Owners 2–8, strict compile-time `#assert` offsets for every field of both 64 B structs.
   - Executed 18/18 preflight checks + 6/6 fault-injected negative controls + 10/10 independent clean-room Python checks.
3. **Adversarial post-run inspection of Attempt `a001` (600 s) AND Attempt `a002` (600 s):**
   - Cross-checked dev vs. holdout accuracies, per-habitat ablation deltas, `epoch_rejects`, `abi_da_to_axt_calls`, and transport conservation residuals.

## 2. Defects Discovered
1. **Preflight-caught donor ABI defect:** `AXT_LF_CYCLE_HIT` is bit `1` in `axon_tile`, while `DA_LF_CYCLE_HIT` is bit `2` and `DA_LF_RETRACTED` is bit `1` in `dendrite_axon`. Raw copy would silently convert cycle hits into retractions.
2. **Preflight-caught CRC32 coverage gap:** `axt.axt_seal_event` covers bytes `0..44` only, leaving `tag_u64`, `lin_epoch`, and `lin_flags` (48..62) unprotected.
3. **Preflight-caught `axt_xbar_push` return semantics:** Control ops (`op != .Data`) and dormant-node suppressions return `true` without enqueueing; `vc=0` escapes to `vc=1` (cap 128) while `vc=2` holds +64 (total 192).
4. **Preflight-caught sticky `AXT_LF_CYCLE_HIT` bug (initial `PF07` fail):** Saving `AXT_LF_CYCLE_HIT` permanently inside `rx.lin_axt` caused subsequent distinct roots to inherit the cycle flag (`sup = 1→1→1` instead of `1→1→2`).
5. **Adversarial post-run defect in Attempt `a001` (CRITICAL — triggered Section 20 invalidation & repair run `a002`):**
   - `worker_eval_loop` stride-aliased Phase I (`span=48`) and Phase II (`span=160`) to 4/16 habitats (`gcd(span, 16) = 16`), causing `dev=98.30%` vs `holdout=93.53%` selection bias.
   - `H07` slow-switch (32/24 ticks) allowed 1-tick causal feedback to track the missing bit without the second observer; `H09` outages lacked in-outage regime shifts; `H08` corrupted only Observer B; synchronous `Fence` sync yielded `0` live reactor `epoch_rejects`.
   - `worker_eval_loop` initial `100,000` worker seed stride would have overlapped over 180 s (caught before `a001` launch and widened to `10,000,000,000`).

## 3. What Was Repaired, Removed, or Consolidated
- Built explicit bit-by-bit lineage flag remapper (`abi_lin_flags_axt_to_da` / `da_to_axt`) + full-frame SplitMix64 adapter integrity digest (`adapter_seal_full` / `adapter_verify_full`, explicitly labeled non-cryptographic).
- Cleared transient `CYCLE_HIT` after cycle detection while preserving `root_mask` and `AMBIGUOUS` (`PF07` fixed `1→1→2`).
- Preserved invalidated Attempt `a001` immutably under `attempts/attempt1-invalid/` and registered it as `failed` in ORRÆNIX R02.
- Fixed `worker_eval_loop` to `cycle := round / u64(span); hab_i := int((cycle + w*3) & 15)` + enforced 16/16 habitat coverage in `PF16` (`cov16=true`) and `select_retained_specimens`.
- Repaired `H07` (8-tick independent random blocks offset +4 + unowned decoys), `H08` (symmetric Window-1 B / Window-2 A conflict), `H09` (in-outage regime shifts in both windows), `Owner_Dendrite` 12-bit admitted feature redundancy for `Maj3`, and 1-tick remote `Fence` epoch sync (`6,075,511` live `epoch_rejects`).
- Removed disposable 5-second smoke scratch directories after verification; preserved both `prometheus_r2_a001.exe` and `prometheus_r2_a002.exe` and all Attempt `a001` + `a002` evidence.

## 4. What Mathematics or Interfaces Changed
- Zero modifications to any frozen donor (`117/117` files unchanged, `0/0/0`).
- Campaign-local adapter contract updated with explicit `AXT_LF ↔ DA_LF` flag translation and non-cryptographic full-frame integrity digest.
- `H07`/`H08`/`H09` environmental history generators tightened between `a001` (preserved as `INVALID`) and `a002` (completed).

## 5. Which Experiments Were Rerun
- Recompiled `prometheus_r2_a002.exe` (`-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`, 0 warnings).
- Reran full mandatory preflight (`18/18 PASS`, `6/6` negative controls, `cov16=true`).
- Executed the one authorized 600-second repair run (`a002`, `600,059 ms`, `14,899,685` trials, `0` conservation violations, `dev == holdout` within `0.02%` across all 12 specimens).
- Reran deterministic fixed-count replay (`all_exact_match = true`, digest `cdc204d5031f10f2`) and independent Python verification (`10/10 PASS`).

## 6. What Remains Unresolved (Openly Classified — Never Silently Closed)
1. **Naive `R05` `QUIESCE` Misclassification on Complementary Tasks (`NR01`):** Raw inter-observer class mismatch cannot distinguish complementary observers (`H07`: `-17.41%`) from conflicting observers (`H08`). Requires error- and orthogonality-gated topology control in a future campaign.
2. **Lineage Accuracy Payoff Requires Poisoned-Label Habitats (`NR04`):** Current `H12` recycled/retracted roots carried truthful class payloads, yielding `0.00%` aggregate accuracy delta despite `883 M` cycle hits and `7.37 M` ambiguities.
3. **Unidirectional Reactor ABI Dataflow (`NR06`):** `abi_da_to_axt` is exercised in `PF00` (`6/6` ops) and calibration (`100K` round-trips) but not in the reactor's forward sensor→dendrite path (`0` reactor calls vs `1.819 B` `abi_axt_to_da` calls).
4. **Scientific Qualification Remains `HOLD`:** All results are `proposed` under `ai_only_self_audit`.
