# CAUSAL-INTERVENTION-CONTRACT · `fpi-00-plastic-interface-0b-v01`

**Posture:** `DESIGN_ONLY` (`execution_authorized: false`, `Qualification: HOLD`)

---

## 1. Mandatory Causal Interventions (Stage `0B.1`)

To establish whether $P_t$ causally improves computation beyond retained content $M_t$, parameter budget, or distribution shift, every candidate `PlasticCTM` checkpoint undergoes ten mandatory matched interventions on `DEV_CONFIRM` without modifying slow parameters $\theta, \phi$:

| ID | Intervention | Operational Protocol | Falsification / Success Criterion |
|---|---|---|---|
| `CI-01` | **Identical-Init Zero-Plasticity Parity** | Run trained `PlasticCTM` checkpoint with $\eta_t \equiv 0$ alongside identical-weight `CMM_Ctrl` baseline. | Max logit/probability difference $\le 10^{-5}$ (`NC_08` enhanced); confirms $P_t$ introduces zero hidden side channels. |
| `CI-02` | **Mid-Episode Freeze-$P$** | Halt $\Delta P$ updates cleanly at regime switch step $t_{\text{freeze}}$ (`step = 24` / pre-switch) while letting $M_t$ & $h_\tau$ evolve normally afterward. | Quantifies marginal accuracy & clipped log-loss contribution of post-switch operator adaptation vs frozen $P_{t_{\text{freeze}}}$. |
| `CI-03` | **Mid-Episode Reset-$P$** | Zero $P_t \leftarrow 0$ at $t_{\text{reset}}$ while **preserving $M_t$ & $h_\tau$ intact**. | Isolates performance loss attributable specifically to wiping the experience-modified transformation $P_t$. |
| `CI-04` | **Mid-Episode Reset-$M$** | Zero $M_t \leftarrow 0$ at $t_{\text{reset}}$ while **preserving $P_t$ intact**. | Dissociates cached key content ($M_t$) from transformed operator rules ($P_t$). |
| `CI-05` | **Matched-Energy Sham** | Inject random orthogonal noise / mismatched-key step update $\Delta P_{\text{sham}}$ matching exact step Frobenius norm $\|\Delta P_{\text{sham}}\|_F = \|\Delta P\|_F$ & cumulative energy. | Proves benefit arises from structured source-linked error direction rather than generic weight noise / perturbation regularization. |
| `CI-06` | **Matched Fixed-Transformation Retraining** | Independently train `CMM_MatchedFixedP` (`46,941` fixed params, $P_{\text{init}}$ static after `DEV_TRAIN`, $\Delta P = 0$) with identical seed, epochs (`<= 12`), and optimizer steps (`<= 1,000`). | Rules out raw `theta` capacity (`512` extra parameters) as explanation for `PlasticCTM` gain. |
| `CI-07` | **Paired Delayed-Feedback Delivery Counterfactual** | At `due_step = s + 8`, fork identical world prefixes into three branches holding step `t` prediction locked: **(a) genuine feedback delivery**, **(b) withhold feedback**, **(c) sham-label feedback**, evaluating fixed subsequent probe horizon `t+1..t+8` on `source_key`, `current_key`, and protected `Context 1`. | Replaces Stage `0A.3-T` cohort averages with **true paired within-world causal delivery credit** without leaking step clocks or degrading `Context 1`. |
| `CI-08` | **Isolated Schedule-Shift & Correspondence Controls** | Evaluate independently across factorial shifts: `split_offset in {0, 8, 16, 24}` with `G4` correspondence held fixed, AND `MATCH`-only vs `G4` `2:3:3` with `split_offset=16` held fixed. | Cleanly separates temporal schedule overfitting (`B7_GRU`'s `-10.7 pp` collapse) from observation-correspondence shifts (unconfounding old `G0_LEGACY`). |
| `CI-09` | **Address Recoding & Selective-Context Preservation** | Permute world-local vocabulary tokens & opaque handles (`NC_09`) and verify immutable `Context 1` delta (`32..63` minus `0..15`) under `CONTEXT_BOUND`. | Zero recoding prob drift ($\le 10^{-12}$); targets `>= 0.98` protected `Context 1` stability aspiration cleanly separated from autonomous promotion. |
| `CI-10` | **Matched First-Encounter vs. Return-Encounter** | Evaluate twin prefixes comparing equal state-exposure duration `k` on **first Phase-1 transition** (`SINGLE_SWITCH`) vs **equal-history return transition to Phase 0** (`RETURN` matched against first-exposure `STABLE`/`SWITCH` depths). | Eliminates Stage `0A.3-T`'s transition-history confound in `Return Delta`. |

---

## 2. Explicit Scope Deferral (`Stage 0B.2` Reserve)

- **Cross-world $P$ transfer** (transferring $P_t$ across distinct worlds sharing compatible coordinate gauges vs disjoint rule identities) and **independently sampled novel-rule episodes $f_\omega$ with disjoint support/query identities** are explicitly **reserved for a separately authorized Stage `0B.2`** conditioned on Stage `0B.1` passing `CI-01..CI-10` cleanly. Stage `0B.1` makes zero universal rule-transfer claims.
