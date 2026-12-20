# Proposed Stage 0B.2 Readiness Assessment

- **Design Status:** `DESIGN_ONLY` (`execution_authorized: false`)
- **Qualification:** `HOLD`
- **Governing Prerequisite:** Completed Stage `0B.1` (`fpi-00-plastic-interface-0b-v01`, total `8,670.845 / 10,800.0 CPU-s`, `34` fresh checkpoints, single-shot `DEV_CONFIRM` on `1,152` worlds)

> [!IMPORTANT]
> Stage `0B.2` is **NOT** executed and **NOT** authorized by this document. No novel-rule transfer, cross-world `P` transplant, `QUAL`/`EVAL` evaluation, GPU contact, parent mutation, or operational authority is permitted without explicit separate Owner review and authorization.

---

## 1. Stage 0B.1 Empirical Foundation Justifying a Stage 0B.2 Proposal

Stage `0B.1` met its core mechanistic criteria across both seeds (`s20261204`, `s20261205`) and both widths (`W64`, `W32`):
1. **Strict superiority over matched fixed transforms (`CMM_Ctrl_T4` and `CMM_MatchedFixedP_T4`) and public Bayesian baseline (`B8`):**
   - `PlasticCTM_FastP_T4_W64` improved proper clipped log-loss by `-0.0343` to `-0.0415 nats` vs `CMM_Ctrl`, `-0.0366` to `-0.0387 nats` vs `CMM_MatchedFixedP`, and `-0.1861` to `-0.1961 nats` vs `B8_PublicBayesFilter` (`12`-cluster paired CIs bounded well away from zero).
   - Paired accuracy also rose consistently across both seeds and widths (`+0.94 to +1.42 pp` at `W64`, `+0.97 to +2.04 pp` at `W32`), though `W64` stayed below the `+2.0 pp` stretch accuracy gap.
2. **Causal mechanism verified (`CI-01`, `CI-02`, `CI-03`, `CI-04`, `CI-05`, `CI-07`, `CI-09`, `CI-10`):**
   - Late `t>=24` plasticity (`CI-02`) and update direction (`CI-05` sham drop `-10.5 to -10.9 pp`) are strictly causal, not generic regularization.
   - Protected `ctx1_late` accuracy is actively strengthened (`0.9965 / 0.9972` vs `ZeroP 0.9093 / 0.9001`), while `P_t` shows structured low-rank growth (`eff_rank 2.56–2.65`, highest in `CYCLIC 3.07–3.10`) and a `+3.56 pp` return-encounter gain at steps `8..15` (`CI-10`).

---

## 2. Open Limitations & Hypotheses Proposed for a Future Stage 0B.2 Commission

Should the Owner and Scientist 1 later commission Stage `0B.2` under a fresh authorization, the design should test only the following bounded questions:

1. **Out-of-Distribution / Novel-Rule Transfer:** Does `PlasticCTM_FastP_T4`'s low-rank (`~2.6`) learned plasticity law transfer to unseen rule transition graphs and novel correspondence schedules without retraining fixed weights?
2. **Cross-World `P_t` Transplant & Reset Hygiene (`CI-11` proposed):** Can a trajectory's adapted `P_t` be cleanly transplanted across matching regimes, and reliably blocked or reset when regimes diverge (testing failure modes exposed by `CI-05` sham sensitivity)?
3. **Closing the Remaining `DELAYED8` & Supersession Gap (`-6.5` to `-7.1 pp` `IMM-D8`; `sup_changed 0.67–0.68` vs ceiling `0.90`):** Investigate whether explicit eligibility-trace or feedback-gating refinement improves `7-of-8` delayed recovery (`0.652` vs `CMM_Ctrl 0.667` / ceiling `0.891`) without eroding `ctx1` protection.
4. **Compute & Calibration Envelope:** Define any Stage `0B.2` CPU/GPU budget explicitly in a new authorization contract before launching training or confirm passes, strictly preserving `Stage 0B.1`'s untouched `34` checkpoints and `DEV_CONFIRM` receipts.
