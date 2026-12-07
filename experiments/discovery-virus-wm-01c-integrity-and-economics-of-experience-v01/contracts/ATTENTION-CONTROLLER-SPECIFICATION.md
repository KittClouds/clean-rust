# Attention Controller Specification (`DV-WM-01C` · Stage C3)

- **Contract ID:** `wm01c.attention-controller-spec/v1`
- **Module Owner:** `src/attention/mod.rs` (zero gold/source-label firewall)
- **Pinned Generation:** `DVRVGEN2` (`877,755` B, SHA-256 `91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb`)
- **Binding Refinements Enforced:** Refinements 2, 3, 4, and 5.

## 1. Four Independent Attention Gates (`G1..G4`)
| Gate | Struct / Enum | Responsibility | Runtime Inputs (Target-Blind Only) | Traced Counters |
|---|---|---|---|---|
| `G1_WriteGate` | `WriteGateConfig` | Decides whether frozen Pass-1 witness `w` enters retained memory | `admitted_post_bc1`, `q >= 0.24`, frozen `c_w`, observable regime `write_min_typed_cw` (OOO always retained for conflict safety) | `g1_considered`, `g1_admitted`, `g1_rejected_unreliable`, `g1_rejected_regime_write` |
| `G2_RetrievalGate` | `RetrievalGatePolicy` | Decides whether retained state is queried for target `x` | Frozen Pass-1 `disposition`, `best_type_prob`, `type_margin`, bucket emptiness (`AT1`), exact `SP7` eligibility (`AT2`), ambiguity thresholds (`AT3`), contradiction trigger (`AT5`), doc lookup budget (`AT6`), observable regime read gate | `g2_targets_considered`, `g2_at2_exact_exits`, `g2_at1_empty_exits`, `g2_policy_ambiguity_skips`, `g2_regime_read_skips`, `g2_budget_skips`, `g2_at5_highconf_probes`, `g2_queries_executed` |
| `G3_ComputeAllocationGate` | `ComputeAllocationConfig` | Controls acquisition stages (`AQ0 -> AQ2+AQ7 -> full AQ0..AQ7` or narrow `DD4`), posting caps (`AT6`), and bounded C4 families (`<=2`) | Enabled rule mask, per-cand posting budget, stage-1 unanimous check (`AT4`), `C4_F1`/`C4_F2` flags | `g3_stage1_aq0_exits`, `g3_stage2_alias_exits`, `g3_stage3_full_escalations`, `g3_postings_examined`, `g3_budget_truncations`, `g3_rels_derived`, `g3_c4_f1_edges`, `g3_c4_f2_edges` |
| `G4_InterventionGate` | `InterventionGateConfig` | Decides whether acquired evidence justifies modifying frozen Pass-1 logits | `EvidenceDependencyGraph` (`PhysicalOccurrenceGroup`, unit-weight `<= 1.0`), `SP7` preservation, observable regime modulation (`RG-C*`), `AT5` high-conf override guard | `g4_bundles_evaluated`, `g4_preserved_frozen`, `g4_abstained_conflict`, `g4_abstained_corroboration`, `g4_interventions_applied`, `g4_at5_contradiction_overrides`, `g4_dispositions_changed` |

## 2. Strict Separation of Exact Stopping vs Changed-Policy Stopping (Binding Refinement 2)
- **Exact Lossless Stopping (`AT0`, `AT1_EMPTY_BUCKET_EXIT`, `AT2_EXACT_ELIGIBILITY_EXIT`):** Provably produces `0` disposition diffs and `0` probability diffs `> 1e-11` against contracted Phase B `DR7_SP7_RG3` across ALL `486` authorized documents (`326 DA-REG + 160 DA-SELECT`) in BOTH `OfflineSymmetric` and `CausalPrefixOnly` modes.
- **Changed-Policy Stopping (`AT3`, `AT4`, `AT5`, `AT6`, `AT7`):** Explicitly evaluated on `DA-REG (326)` first; any promoted finalist run on `DA-SELECT (160)` is labeled `EXPOSED_DEVELOPMENTAL_SELECT` with its own damage `D`, `r/l/a/f`, and `B=2,000` grouped-component CI.
- **`AT5_CONTRADICTION_OVERRIDE` (`WC-NC38`):** Strictly isolated from lossless `AT2`. Probes high-confidence frozen `EntityTyped` spans (`best_tp >= 0.68 || margin >= 0.35`) and overrides ONLY when `PhysicalOccurrenceGroup` confirms `>= 2` independent uncontested physical groups with `mean c_w >= 0.72`, `>= 85%` consensus against the local class, exact/alias relation support, and zero cross-class conflict.

## 3. Safety & Firewall Invariants
1. **Zero-Evidence Invariance:** Whenever `E_entity == empty`, `g_entity == 0.0` and `Delta_entity == 0` across all `AT0..AT7` and `RG-C0..C7`.
2. **Anti-Self-Reinforcement:** `G1_WriteGate` admits strictly immutable frozen Pass-1 `OperationalCandidate` observations; Pass-2 outputs never re-enter memory.
3. **Strict Causal Prefix Telemetry:** In `CausalPrefixOnly` mode, `PrefixRegimeAccumulator` advances strictly through tokens with `end_byte <= target.start_byte` and candidates observed prior to `target` (zero lookahead; verified by unit test).
4. **Fail-Closed Generation Binding:** Mismatched `generation_id` or `generation_sha256` immediately returns `Err(LifecycleViolation::GenerationMismatch)`.
5. **Prospectively Frozen `AT7_COMPOSITE_CONTROLLER`:** `DD4` narrow `AQ0+AQ2+AQ7` + `AT1` + `AT2` + `PhysicalOccurrenceGroup` + `RG_C2_W0_R1_I0` + `C4_F2_STRUCTURAL_HEAD_ALIAS` (selected strictly on `DA-REG`).
