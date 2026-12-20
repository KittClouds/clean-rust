# FPI-00 · Frozen Plastic Interface Stage 0A Readiness Design (`DESIGN_ONLY`)

> **STOP BOUNDARY / AUTHORIZATION STATUS:** `DESIGN_ONLY — EXECUTION_NOT_AUTHORIZED`  
> **Experiment Identity:** `fpi-00-frozen-plastic-interface-v01`  
> **Date:** `2026-12-01`  
> **Model Contact:** `false` (`Δθ_LFM = 0` invariant; no model loading or forward passes authorized by this package)  
> **Scope:** Independent sibling design pack uniting the `FAS-00` nonstationary world mechanics, the `FAS-S05–S11` observer-geometry synthesis, and the Sakana CMM (`arXiv:2610.07907v1`) / Differentiable Plastic RNN (`OpenReview: 8z0trg6tku`) falsification program.

---

## 1. Scientific Question & Research Object

`FPI-00` studies the three-way interaction:

$$\text{Representation Surface} \times \text{Observer Readout} \times \text{Adaptive State}$$

over a **strictly frozen** `LiquidAI/LFM2.5-1.2B-Base` substrate ($\Delta\theta_{\text{LFM}} = 0$). Specifically:

> *On a 64-event nonstationary world stream with partial observations, delayed feedback, distractor/schedule controls, and unseen lexical terms, does an adaptive dual-store (CMM) or synchronization-driven fast-weight (Plastic CTM) interface over frozen LFM representations outperform matched non-plastic recurrence, explicit online supervised readouts, and cheap deterministic state trackers—and does its gain survive inference-time plasticity ablation ($P^t = 0$), sink-bypass audits, and unaffected-key non-regression checks?*

## 2. Package Contents (10-File Stage 0A Readiness Spec)

| File | Responsibility |
|---|---|
| [FPI-00-DESIGN.md](file:///c:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v01/FPI-00-DESIGN.md) | Scientific question, lineage, arm taxonomy, ladder, and exclusions |
| [parent-binding-v01.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v01/parent-binding-v01.json) | Immutable SHA-256 & byte bindings to `FAS-00`, `FAS-S05–S11`, `BBT`, and `FPI-00` readiness audits |
| [stream-contract-v01.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v01/stream-contract-v01.json) | `64`-event minimum, 8-key topology (`B_min = 13` bits), 8 families, and `G0–G4` generator strata |
| [exposure-abi-v01.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v01/exposure-abi-v01.json) | `E0`/`E1`/`E2` observation tiers, `U_obs`/`R_phi`/`U_fb` firewall, and `DELAYED8` buffer accounting |
| [split-and-collision-v01.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v01/split-and-collision-v01.json) | Fresh `FPI-00` `DEV`/`QUAL`/`EVAL` partitions, dependency clustering, and `FAS-00` / `BANK-06` firewalls |
| [sensor-selection-v01.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v01/sensor-selection-v01.json) | `M` / `F` / `MF` sensor qualification, `[M;M]`/`[F;F]` width+regularization controls, factor-stratified gates |
| [metric-contract-v01.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v01/metric-contract-v01.json) | Regime-pure `Criterion(t)`, short-segment metrics, `ΔL_return`, `P^t=0` adherence, sink audit, `R0–R2` FWT/BWT |
| [resource-contract-v01.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v01/resource-contract-v01.json) | `B_C` / `B_M` / `B_phi` byte accounting, matched parameter & tick `T` rules, disaggregated ms/query & VRAM |
| [scorer-negative-controls-v01.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v01/scorer-negative-controls-v01.json) | Pre-execution failure-injection checks for leakage, window bleed, unbilled feedback features, and scaling |
| [authorization-boundary-v01.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v01/authorization-boundary-v01.json) | Hard `DESIGN_ONLY` stop boundary and staged 0A.1 → 0A.2 → 0A.3 → 0B → Stage 1 gates |

## 3. Comparator & Mechanism Taxonomy (Locked Before Stage 0B)

- **Deterministic Floor (`E2`):** `LAST_OBSERVATION`, `COUNTER`, `LATEST_AUTHORITATIVE_FEEDBACK` (source-time ordered).
- **Static & Windowed Baselines (`E0` / `E1`):** `A0` (`STATIC` frozen linear readout), `A0b` (static readout over sliding-window concatenated features).
- **FAS-00 Inherited Supervised / Episodic Arms:** `ONLINE_READOUT`, `EPISODIC`, `HYBRID` (plus scorer-only `SNAPSHOT` / `ORACLE_CURRENT_STATE` ceilings).
- **Recurrent & Plastic Falsifiers (Stage 0B, parameter- & tick-matched):** `A1` (matched non-plastic CTM, `P^t ≡ 0`, identical NLMs/sync/Frobenius norm + ordinary GRU/SSM control), `A2` (CMM dual-store STM/LTM + sink-bypass audit), `A3` (Plastic CTM / STPN fast-weight interface), `A4` (`A3` evaluated with `P^t = 0` at inference and with fast weights frozen mid-episode).

## 4. Execution Ladder & Non-Negotiable Exclusions

1. **Stage 0A.1:** CPU-only generator, `G0–G4` stress strata, `E0/E1/E2` firewall, and negative-control validation.
2. **Stage 0A.2:** Frozen observation qualification (`M`, `F`, `MF`, `[M;M]`, `[F;F]`) under separate model-contact authorization.
3. **Stage 0A.3:** Deterministic, static (`A0`/`A0b`), `ONLINE_READOUT`, `EPISODIC`, and ordinary recurrent baseline characterization.
4. **Stage 0B:** Matched CTM (`A1`), CMM (`A2`), Plastic CTM (`A3`), and causal adherence ablations (`A4`).
5. **Stage 1:** Conditional transfer to chunk-level / token-level documentary observations (`NEON`/`FF-UB-53` template & length shift).

**Explicit Exclusions:** No edits to sealed `fas-frozen-adaptive-substrate-v00`, no reuse of `FAS-00` `phase1-v03` tensors as `FPI-00` training/eval splits, no `BANK-06` or sealed JEV/R3/H1 panel contact, no backbone LoRA/fine-tuning, no composite scalar score, and no execution under this document.
