# FPI-00 · Sakana Caveat Synthesis & Next-Expedition Audit (DESIGN_ONLY)

> **STOP BOUNDARY / AUTHORIZATION STATUS:** `DESIGN_ONLY — EXECUTION_NOT_AUTHORIZED`  
> **Date:** `2026-12-01`  
> **Scope:** Cross-scientist readiness audit (`Scientist 1` §5/§6 proposal, `Scientist 2` Sakana caveat audit, and disk-verified `c:\code land\clean-rust` reconciliation). Confers no execution authority, no model contact, and no promotion.

---

## 1. Sakana Release Caveats Mapped to Lab Failure Modes

Two Sakana AI mechanisms motivate the **Frozen Plastic Interface (FPI)** line while narrowing where plasticity and dual-store memory actually pay off:

1. **Continuous Memory Machines (CMM, *arXiv:2610.07907v1*, NeurIPS 2026 PALM Workshop):** Splits CTM state into a sliding-window short-term memory ($A_t$) and a matrix-valued persistent long-term memory ($B_t$) jointly updated by a shared Transformer with a sink token.
   - *Algorithmic gains are not uniformly LTM-driven:* CMM beats CTM across copy, recall, sort, and parity (`72%` vs. RMT `68%` / DNC `56%` on length-50 sorting extrapolation), yet attention inspection showed STM reads LTM on copy, each store self-attends on sort, and **on 39×39 mazes (`61.6%` vs. CTM `37.4%`, high cross-run variance) STM attends primarily to the sink token and largely bypasses both memory stores.**
   - *Frozen-substrate lift is not automatic:* On ImageNet-100 over frozen ViT features, CMM lands around `~90%`, matching rather than beating strong baselines.
2. **Differentiable Plastic Recurrent Neural Networks (*OpenReview: 8z0trg6tku*, TMLR):** A 15-architecture, 5,700+ run parameter-matched evaluation introducing **Plastic CTM** (synchronization-driven fast weights $P^t$ over SGD-trained slow weights with Frobenius normalization).
   - *Optimizer indifference:* Adding plasticity helped LSTM on sequence copy, barely moved CTM there, and left Plastic RNN and Plastic LSTM roughly tied with non-plastic versions on several tasks; some nominally plastic checkpoints barely moved fast weights.
   - *Causal adherence & scope:* Inference-time **$P^t = 0$ ablation** sharply degraded Plastic CTM, STPN, and plastic RNNs on Sequential Split-MNIST while barely affecting LSTM variants, against a matched non-plastic CTM control with identical synapse parameterization and Frobenius normalization. Crucially, Split-MNIST evaluates **episodic in-context continual learning**, *not* persistent cross-task parameter retention.

---

## 2. Lab Branch Grounding & Disk-Verified Audit

| Kammi Branch | Scientist 2 Rating | Disk-Verified Grounding & Audit Notes |
| --- | --- | --- |
| **FAS** | Very high (Exact Equation Match) | [FAS-00-PROTOCOL.md](file:///c:/code%20land/clean-rust/experiments/fas-frozen-adaptive-substrate-v00/FAS-00-PROTOCOL.md) pins $\Delta\theta_{\text{LFM}} = 0$ (*new information $\ne$ new representation*) and partitions external adaptive budgets (`B_C`, `B_M`, `B_phi`). [kammi-research-master-handoff-20261121.md](file:///c:/code%20land/clean-rust/docs/kammi-research-master-handoff-20261121.md#L60) records `FAS-R1` template/joint OOD failure at `0.37–0.43` BA (surface-only control exceeded the LFM probe). *(Symbolic form $h_t = F_\theta(x_t),\; y_t = \pi(h_t, C_t, M_t; \phi_t)$ is from Scientist 1's framing.)* |
| **Fly / REACH** | High (Methodological, Not Mechanistic) | [REACH02-RUN1 RESULTS.md](file:///c:/code%20land/clean-rust/experiments/fly-reach-02/artifacts/REACH02-RUN1/RESULTS.md#L30) records `unstable fraction: 87.206%`. [order-frontier1 REPORT.md](file:///c:/code%20land/clean-rust/experiments/drosophila-heresy/q10-gc1-lr1-requal1-csc1-order-frontier1-v1/REPORT.md#L11-L13) records `0` exact endpoints across `1,090,580` geometry-valid Order-3 records. Analogy does not bridge algebraic reachability. |
| **JEV** | Medium-High (Diagnostic Only) | [jev-v08q-r3-selectivity-v03-result.md](file:///c:/code%20land/clean-rust/docs/jev-v08q-r3-selectivity-v03-result.md#L22) records R3 step-80 moderation interval `[−0.21740, +0.51620]`. [ctg-01-audit-report-v01.json](file:///D:/kammi-preservation/ctg-01-bank-07-p0-v01/ctg-01-audit-report-v01.json#L469-L486) confirms `gelu_non_equiv_rel` tracked in `JEV_D3` (`1766/2902`, `60.85%`) vs `JEV_D2` (`0/2696`). Plastic CTM tests episodic trajectory fast weights, not permanent cross-seed weight compilation. |
| **Frozen Fabrique** | Very high (With Regression Guard) | [NEON-NEGATIVE-DATA-LEDGER.md](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-NEGATIVE-DATA-LEDGER.md#L20) confirms `FF-UB-53` `166/4,320` historical regressions. [NEON-S02-D3a-V2-AND-D3b-CLOSEOUT-REPORT.md](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S02-D3a-V2-AND-D3b-CLOSEOUT-REPORT.md#L20-L68) confirms `+6.81 pp [+2.73, +11.62]` over `LFM3-Random`, `372.25 ms` median GPU vs `0.514 ms` CPU (`B3_RRF_3Way`, `~725×`), and `1,024`-token mean-pool dilution (**`41.7%–45.0%`** across `Data-Base` `LFM3-Frozen` `V2-A..D`, of which `42.5%–45.0%` is `V2-B`/`V2-D`). |
| **Adaptive Runtime / System 1.5** | High — Watch `OSG-03-G9` Warning | [OSG-03-G9-NEGATIVE-DATA-LEDGER.md](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/osg-03-g9/OSG-03-G9-NEGATIVE-DATA-LEDGER.md#L18) confirms `ND-G9-06` (`F_PRG_OnlineEvidenceChronological` vs `Ab4`): `0` safety/completion gain and `[+8.0, +8.0]` tok-equiv/family maintenance cost. |
| **Phoenix / QPS / GENESIS** | Keep Strictly Insulated | [SCIENTIST1_DISPOSITION_V4_01B.md](file:///c:/code%20land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-01b/SCIENTIST1_DISPOSITION_V4_01B.md) (2026-12-01) keeps `V4-SCALE` design-only; [FOB_01_KAMMI_HYBRID_RUNTIME_PROPOSAL.md](file:///c:/code%20land/clean-rust/docs/FOB_01_KAMMI_HYBRID_RUNTIME_PROPOSAL.md) isolates retrieval runtime (`IMPLEMENTATION_PROPOSAL__AWAITING_OWNER_GO`). |

---

## 3. Sharpening FPI: Four Non-Negotiable Falsifiers & Audit Tightening

1. **Matched non-plastic control + $P^t = 0$ adherence gate:** Compare Plastic CTM / STPN against an identical synapse-parameterized, Frobenius-normalized non-plastic CTM ($P^t \equiv 0$) trained from scratch, plus inference-time $P^t = 0$ and mid-episode frozen fast-weight ablations.
2. **Bypass / sink-token audit:** Log cross-store attention and fast-weight norms per task stratum to separate true LTM retention from iterative sink-token compute.
3. **Persistent non-regression, not only episodic in-context score:** Track FWT, BWT, unaffected-key retention, and explicit defeater/contradiction reversal (`BBT-G9-01`, `BBT-G9-03`, `BBT-G9-05`).
4. **Disaggregated latency + cheap deterministic baseline:** Separate frozen backbone extraction latency from interface latency, and compare against cheap deterministic baselines (`B_det`: `LAST_OBSERVATION`, `COUNTER`, or `D2_DetRel_PureCues`).

### Readiness Corrections Identified During Disk Audit
- **`BBT-1..9` Gap:** [blackbox-theory-canonical-registry-v01.md](file:///c:/code%20land/clean-rust/docs/blackbox-theory-canonical-registry-v01.md#L26-L35) records `BBT-1..9` as `NOT_ON_DISK` (`PARTIAL_ON_DISK` — only `BBT-G9-01..05` are committed verbatim). Anchor FPI falsifiers to `BBT-G9-01..05` and explicit operational contracts until `BBT-1..9` are populated by their originating author.
- **Missing Deterministic & Sliding-Window Arms:** Add `B_det` (deterministic state tracker) and `A0b` (static readout over sliding-window history) alongside `A0`–`A4`, and match parameter count and internal ticks `T` across `A1`, `A2`, and `A3`.
- **Intra-Document Pooling Boundary:** For long-document length-shift tasks (unlike per-turn `FAS-00` state tracking), do not feed a single mean-pooled document vector $h_t$ to `A1–A3`; expose token-level or chunk-level frozen representations $h_{t,1..m}$ so recurrence can recover localized clauses.
