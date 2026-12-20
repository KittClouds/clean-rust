# FPI-IMPLICATIONS · `CLAUDIA-GF-A01`

**Scope:** Design implications for **FPI-00 Stage 0A (`observation geometry, retained state, adaptive computation`)** derived strictly from CLAUDIA-GF-A01 anatomy findings. FPI remains **`DESIGN_ONLY`**; zero FPI execution performed.

---

## 1. Direct Mechanistic Implications for FPI Stage 0A v02

1. **Observation Geometry vs Retained State Must Be Separated Causally (`CA03 != CA04`):**
   - `Exp 03` proved in `E4_CoupledRecurrent` that high linear/MLP probe accuracy (`q_tp`: `0.9229` linear / `0.9783` MLP) can coexist with **zero (`0.0000`) counterfactual causal control** when a gating fusion layer (`q_gate`) routes decisions entirely through another pathway (`q_rg`: `1.0000` causal flip).
   - **FPI-00 Implication:** Linear sensor probes (`Sensor M` vs `Sensor F` vs `Sensor MF`) establish *geometric accessibility*, NOT *causal usage* inside downstream recurrent adaptation. FPI Stage 0A controls must pair probe observability with counterfactual readout/intervention controls before attributing retained state to a candidate sensor surface.

2. **Hierarchical Feed-Forward Interfaces Survive Extraction Better Than Bidirectional Coupled Loops (`CA06` vs `ORG-05`):**
   - `E1`'s staged handoff (`ORG-01 -> ORG-02 -> ORG-03` via typed `TPSeamOutput`) separated cleanly at `0.000000` logit parity (`4,901` params `ORG-01` driving `63.4 pp` of root accuracy), whereas `E4`'s bidirectional feedback re-anchored on `w0` and washed out `31.2%` of `R=2` interventions by `R=6`.
   - **FPI-00 Implication:** When designing auxiliary relational or tensor-product side-organs attached to an adaptive observer/state pipeline (`Sensor MF -> Relational Organ -> Policy`), prefer clean typed bottleneck handoffs over unconstrained per-step re-injection into frozen state anchors.

3. **Unresolved Action/Inquiry Mode Calibration Under Zero-Unresolved Constraints (`PZU` Finding):**
   - On `BANK-v5` `PZU` (`512` partial roots with `0` unresolved action legalities), top models reach `1.0000` candidate legality and `0.9718` True-`ACT` mode accuracy, yet over-predict `ACT` (`364/512` predicted vs `284/512` true; `0.6170` True-`ASK` mode).
   - **FPI-00 Implication:** Even when local feasibility (`cand_legality`) is 100% resolved, optimal adaptive inquiry vs execution requires tracking state-value sufficiency and missing-slot relevance rather than feasibility thresholds alone.

4. **Protect Multi-Facet Scorers Against All-Zero Argmax Ties (`NC-A04`) & Disconnected-Distractor Sensitivity (`CE-04-02`):**
   - FPI evaluation harnesses must include deterministic tie/zero-logit guards (`NC-A04`: prevented `0.3125` `gf_fq` / `0.5625` `bank_mode` hallucination) and test disconnected-distractor invariance (`TPv3` `1e-5` vs graph global pooling `0.05–0.10` logit drift).

5. **Preserve Algebraic Reference Comparators Without Treating Economy as Ceiling (`§2.1`):**
   - Pure `TPv3` (`4.441 ms/root`, `RelΔ=0.0062` fixed point, `1e-5` distractor invariance) and `gf_oracle` (`1.454 ms/root`, `1.0000`) establish exact behavioral anchors; `FPI` can proceed cleanly without blocking on cross-host `A02` transplantation.
