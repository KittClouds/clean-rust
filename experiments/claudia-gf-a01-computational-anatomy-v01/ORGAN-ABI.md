# ORGAN-ABI · `CLAUDIA-GF-A01`

**Generated UTC:** 2026-12-02T01:26:01.162229+00:00  
**Implementation Module:** [extracted_organ.py](file:///C:/code%20land/clean-rust/experiments/claudia-gf-a01-computational-anatomy-v01/src/extracted_organ.py)

---

## 1. Extracted `E1_TPToRGCN` Organ Boundaries

- **Parent Checkpoint Parameters:** `1,079,347`
- **Disjoint Extracted Partition:** `ORG-01 = 4,901` (`0.5%`) + `ORG-02 = 407,489` (`37.8%`) + `ORG-03 = 666,957` (`61.8%`) -> Sum = `1,079,347` (`overlap = 0`, `missing = 0`)

### Typed Interfaces (`A01` Native Contracts)

| Organ ID | Class | Input ABI | Output ABI | Params | Status |
|---|---|---|---|---:|---|
| `ORG-01` | `ExtractedTPTransitiveOrgan` | Collated world batch `b`, orthonormal `ids [B, 64, 64]`, optional graph `g` | `TPSeamOutput(tp_node [B, N, 67], tp_edge [B, N, N, 26])` | 4,901 | `EXTRACTED_EXACT` |
| `ORG-02` | `ExtractedRGCNReasoningOrgan` | Epistemic graph `g` + `TPSeamOutput` + optional `rounds: int` | `ReasoningState(h [B, N+G, 136], E [B, N, N, 48], E_gate [B, N, N, 48])` | 407,489 | `EXTRACTED_EXACT` |
| `ORG-03` | `ExtractedReadoutHeadsOrgan` | Batch `b`, graph `g`, `ReasoningState` | Typed logits `{clause, perm, fq, q_conflict, c_conflict}` | 666,957 | `EXTRACTED_EXACT` |

### Tensor Contract Invariants

1. **Stateless Pure Function:** Organs retain zero hidden batch/branch caches between calls.
2. **Ephemeral ID Binding (`ORG-01`):** Random orthonormal `ids` define a shared per-call entity frame; `TPSeamOutput` itself is invariant to candidate ordering and entity relabeling.
3. **Normalized Edge Coupling:** `ORG-02` validates trailing dimensions `(67, 26)` on `TPSeamOutput` before concatenating onto `(g['nf'], g['e_ep'])`.

---

## 2. Native Round-Trip Fidelity & Ablations

| Stage / Variant | `DEV_IN fq` | `DEV_IN root` | `DEPTH fq` | `DEPTH root` | `SIZE fq` | `SIZE root` | `Max Logit Δ` | `ms/root` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `Stage 1 Original E1` | 0.9993 | 0.9922 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 0.000000 | 7.928 |
| `Stage 4 Extracted ORG-01->02->03` | 0.9993 | 0.9922 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 0.000000 | 7.645 |
| `Stage 5 Ablation: Zero TP Seam` | 0.9078 | 0.3584 | 0.9060 | 0.7070 | 0.9046 | 0.6406 | — | 5.476 |
| `Stage 5 Ablation: Random ORG-01` | 0.9959 | 0.9580 | 0.9919 | 0.9688 | 0.9918 | 0.9648 | — | 7.461 |
| `Stage 5 Deterministic Oracle` | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | — | 1.454 |

> **Blocked Extraction Boundary (`ORG-05` `E4_CoupledRecurrent` Coupled Loop):** Retained as `LIMITED_TIGHTLY_COUPLED`. Exp 03 proved `E4`'s `q_tp` readout carries `0.0000` counterfactual causal control despite `0.9783` linear/MLP probe accuracy, and Exp 04 proved an `R=2` intervention loses `31.2%` of its effect by `R=6` (`1.0000 -> 0.6884`) due to bidirectional re-anchoring on unmodified `w0`.
