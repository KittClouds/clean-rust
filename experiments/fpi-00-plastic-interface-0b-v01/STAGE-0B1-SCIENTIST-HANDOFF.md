# Stage 0B.1 Scientist Handoff

- **Campaign:** `fpi-00-plastic-interface-0b-v01`
- **Authorization Executed:** `FULL_DEVELOPMENTAL_EXPERIMENT` (Stage `0B.1` only)
- **Qualification:** `HOLD`
- **Total Campaign CPU Used:** `8,670.845 s` / `10,800.0 s` cap (including `119.875 s` pilot, `18.219 s` Gate 00, `7,229.40 s` Gate 01–02 trains, `344.453 s` Gate 03 tune, `305.0 s` aborted Gate 04 telemetry attempt, and `653.875 s` clean Gate 04 confirm + CI + anatomy; `2,129.155 s` remaining unused; `host_avail_end_mib = 9,526.86 MiB`).
- **Pilot Preservation Notice:** All Stage `0B.1` TRAIN-only Pilot files — including the Pilot handoff [SCIENTIST-HANDOFF.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-plastic-interface-0b-v01/SCIENTIST-HANDOFF.md) (SHA-256 `ae032beac7dc6730b20abdd0bab5ff36936ca2515546f4af1988099a095b6d6c`) — remain byte-identical and unmodified.

---

## 1. Headline Scientific Verdict

**`PlasticCTM_FastP_T4` establishes a reproducible, causally attributed improvement from experience-dependent intermediate fast weights (`P_t`) beyond ordinary associative memory (`CMM_Ctrl_T4`), matched-capacity fixed transforms (`CMM_MatchedFixedP_T4`), fixed addressable recurrence (`R1`), and conventional online/Bayesian references (`B6`, `B6b`, `B8`) across both seeds and both widths (`W64`, `W32`).**

Key quantitative highlights on single-shot `DEV_CONFIRM` (`1,152` worlds = `73,728` events, `12` clusters):
- **`PlasticCTM_FastP_T4_W64`:** `0.90097` acc / `0.28342` clipped NLL (`s20261204`) and `0.89697` acc / `0.29340` clipped NLL (`s20261205`).
- **vs `CMM_MatchedFixedP_T4_W64`:** `+0.013400 [+0.011976, +0.014676]` (`s0`) and `+0.014187 [+0.012098, +0.016154]` (`s1`) acc; **`-0.038704`** (`s0`) and **`-0.036613`** (`s1`) nats clipped NLL.
- **vs `CMM_Ctrl_T4_W64`:** `+0.013726` (`s0`) and `+0.009399` (`s1`) acc; **`-0.041509`** (`s0`) and **`-0.034334`** (`s1`) nats clipped NLL.
- **vs `CMM_Ctrl_T4_W32`:** `+0.020440` (`s0`) and `+0.010376` (`s1`) acc; **`-0.051210`** (`s0`) and **`-0.036084`** (`s1`) nats clipped NLL (`PlasticCTM_W32`: `0.88505 / 0.88097` acc, `0.32574 / 0.32872` NLL).
- **vs `B8_PublicBayesFilter` (`0.82808` acc, `0.47949` NLL):** `+7.29` / `+6.89 pp` (`W64`) and `-0.196` / `-0.186` nats (`W64`).
- **Strongest Mechanism Gains:** Concentrated in non-stationary recurring regimes (`CYCLIC`: `0.8129 / 0.8005` vs `CMM_Ctrl 0.7762 / 0.7737`; `RETURN` steps `8..15` `CI-10`: `PlasticCTM` gains `+3.56 pp` from `0.8776 -> 0.9132` while `CMM_Ctrl` loses `-2.17 pp` from `0.8576 -> 0.8359`) and `CONTRADICTORY_NOISE` (`0.9190 / 0.9204` vs `0.8964 / 0.9060`).
- **Strict Honest Limitations (`NEGATIVE-DATA-LEDGER.md`):** Accuracy delta vs `CMM` at `W64` (`+0.94 to +1.42 pp`) falls short of the `+2.0 pp` stretch benchmark even while log-loss (`-0.034 to -0.042 nats`) clearly exceeds `-0.020 nats`; delayed `7-of-8` recovery (`0.6519`) remains below `PublicHistorySolver_Diag` (`0.8915`) and does not improve over `CMM_Ctrl` (`0.6667 / 0.6554`); and sham feedback (`CI-05`) degrades accuracy sharply (`-10.52 / -10.86 pp`), underscoring the need for feedback integrity.

---

## 2. Complete Stage 0B.1 Deliverable Inventory (`15` Files)

1. [STAGE-0B1-EXECUTION-MANIFEST.json](file:///C:/code%20land/clean-rust/experiments/fpi-00-plastic-interface-0b-v01/STAGE-0B1-EXECUTION-MANIFEST.json)
2. [BATCHED-SERIAL-PARITY-RECEIPTS.json](file:///C:/code%20land/clean-rust/experiments/fpi-00-plastic-interface-0b-v01/BATCHED-SERIAL-PARITY-RECEIPTS.json)
3. [FRESH-PLASTICITY-POPULATION-MANIFEST.json](file:///C:/code%20land/clean-rust/experiments/fpi-00-plastic-interface-0b-v01/FRESH-PLASTICITY-POPULATION-MANIFEST.json)
4. [PLASTICITY-SELECTION-LEDGER.jsonl](file:///C:/code%20land/clean-rust/experiments/fpi-00-plastic-interface-0b-v01/PLASTICITY-SELECTION-LEDGER.jsonl)
5. [FULL-LIFECYCLE-RESOURCE-LEDGER.jsonl](file:///C:/code%20land/clean-rust/experiments/fpi-00-plastic-interface-0b-v01/FULL-LIFECYCLE-RESOURCE-LEDGER.jsonl)
6. [REFERENCE-FRONTIER-ATLAS.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-plastic-interface-0b-v01/REFERENCE-FRONTIER-ATLAS.md)
7. [MATCHED-ARCHITECTURE-ATLAS.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-plastic-interface-0b-v01/MATCHED-ARCHITECTURE-ATLAS.md)
8. [PLASTIC-TRANSFORMATION-ANATOMY.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-plastic-interface-0b-v01/PLASTIC-TRANSFORMATION-ANATOMY.md)
9. [SELECTIVE-INFLUENCE-REPORT.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-plastic-interface-0b-v01/SELECTIVE-INFLUENCE-REPORT.md)
10. [CAUSAL-INTERVENTION-ATLAS.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-plastic-interface-0b-v01/CAUSAL-INTERVENTION-ATLAS.md)
11. [DELAYED-CREDIT-AND-RETURN-REPORT.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-plastic-interface-0b-v01/DELAYED-CREDIT-AND-RETURN-REPORT.md)
12. [NEGATIVE-DATA-LEDGER.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-plastic-interface-0b-v01/NEGATIVE-DATA-LEDGER.md)
13. [STAGE-0B1-DISPOSITION.json](file:///C:/code%20land/clean-rust/experiments/fpi-00-plastic-interface-0b-v01/STAGE-0B1-DISPOSITION.json)
14. [PROPOSED-STAGE-0B2-READINESS.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-plastic-interface-0b-v01/PROPOSED-STAGE-0B2-READINESS.md) (`DESIGN_ONLY`)
15. [STAGE-0B1-SCIENTIST-HANDOFF.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-plastic-interface-0b-v01/STAGE-0B1-SCIENTIST-HANDOFF.md) (this file; Pilot [SCIENTIST-HANDOFF.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-plastic-interface-0b-v01/SCIENTIST-HANDOFF.md) preserved unmodified)

---

## 3. Terminal Stop Confirmation

Stage `0B.1` terminates cleanly here. Zero Stage `0B.2` execution, novel-rule transfer, `P` transplant, `QUAL`/`EVAL` evaluation, GPU/LFM3 contact, or autonomous promotion occurred.
