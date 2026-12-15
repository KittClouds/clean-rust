# Execution–Development ABI Specification (`FPI-SEAM-00`)

> [!IMPORTANT]
> **Status:** `ARCHITECTURE_DESIGN_ONLY` · `execution_authorized: false` · `Qualification: HOLD`.

## 1. Abstract Organ State & Pure Interfaces

An `FPI-SEAM` acquired organ isolates dormant/active representation into two typed sub-states plus immutable schema metadata:
$$S = (e, d, \text{meta}),$$
where:
- `e` (**Execution state**, canonical public coordinate logits/beliefs or compressed execution parameters) is the **sole** runtime input to query readout;
- `d` (**Developmental state**, exploratory dimensions $d_{\dim} \in \{0, 4, 8, 16, 32\}$) carries information needed for ambiguity tracking, future adaptation, preservation guards, and update gain/reachability, and is **never** read by `Q`;
- `meta` binds checkpoint/operator identity, version, frame transform `(B, t)` (with optional `36 B` G1 descriptor), and integrity digests.

### Core Operations

1. **Pure Read-Only Query Interface:**
   $$\widehat{y} = Q(e, x; \text{meta})$$
   - Strictly deterministic and side-effect free: **zero** writes to `e` or `d`, **zero** access to `d`, **zero** hidden host RNN/M carryover across queries (clean isolation unless a versioned stateful mode is separately contracted), **zero** access to ground-truth query labels.
2. **Lawful Experience Event (`xi`):**
   Every update consumes one explicitly typed event record:
   ```text
   ExperienceEvent xi:
     operand_x:       canonical_or_public_x   # public input vector / affine point
     feedback_y:      Optional[int in {0,1,2}]# None / masked when withheld or test-time
     authority:       ENUM {AUTHORIZED_PUBLIC_FB, WITHHELD, CONTRADICTORY, UNTRUSTED}
     context_id:      int                     # task / slot boundary (e.g. ctx0 vs ctx1)
     event_seq_id:    uint64                  # monotonic sequence ID; supports idempotency check
     frame_meta:      PublicFrameDescriptor   # affine B, t mapping between host & canonical coords
     source_pred_p:   Optional[probs(e, x)]   # source-time prediction computed strictly BEFORE seeing feedback_y
   ```
   - **Label Discipline:** During evaluation queries, `feedback_y = None` (`authority = WITHHELD`). If `authority in {WITHHELD, UNTRUSTED}` or `feedback_y is None`, `U` MUST guarantee `(e^+, d^+) == (e, d)` (strict no-op, **no silent decay** unless deterministic decay is explicitly flagged for decaying baselines).
   - **Contradiction & Idempotence Policy:** Exact duplicate `(operand_x, feedback_y, event_seq_id)` replay hits idempotence check cleanly; contradictory labels (`y_new != y_old` for exact deterministic rule consistency under `AUTHORIZED_PUBLIC_FB`) set `d.conflict_flag = True` and defer/reject destabilizing updates rather than opening uncontracted `H2` multi-function revision in `SEAM-01..04`.
3. **Prospective State Update Interface:**
   $$(e^+, d^+) = U(e, d, \xi)$$
   - `source_pred_p` MUST be frozen via `Q(e, xi.operand_x)` **before** inspecting `xi.feedback_y`.
   - Evaluator-only labels (`qry_tgts`, true rule index `orig_rule_idx`) NEVER enter `S`, `Q`, or `U`.

## 2. Host Adapter Seam Contract

For a host environment $H$ (which may inspect surrounding sensory or `G1` transformed frames $x = B u + t$ over $\mathrm{GF}(3)^4$):
- **Pre-Update Adapter (`EncodeEvent`):** Maps host observation `(u, y_u)` + public `(B, t)` cleanly to canonical event `xi` without consulting target model labels.
- **Post-Query / Pre-Readout Frame Map:** Preserves the exact affine transformation law (`w^T x + b = (B^T w)^T u + (b + w^T t)`): canonical parameters `(w, b)` transform cleanly to host frame `(B^T w, b + w^T t)` without neural retraining.
- **Native Compatibility Wrapper (for `SEAM-A` baseline only):** Maps `(e, d)` through a frozen host-specific linear adapter `A_host^+ e + U_host d` strictly for apples-to-apples comparisons against legacy `PlasticCTM` without altering `Q(e, x)` purity.
