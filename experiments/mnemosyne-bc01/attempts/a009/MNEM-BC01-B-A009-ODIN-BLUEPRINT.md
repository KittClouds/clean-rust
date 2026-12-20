# MNEMOSYNE × KAIROS — a009 Odin Organ Blueprint Candidate

**State:** proposed schema for implementation review; no Odin code has been written.  
**Evidence:** a009 finite exact models and a separate raw-file oracle.  
**Qualification:** `HOLD`.

## 1. State coordinates

The a009 counterexamples rule out treating a collection of per-root marginal counts as the whole continuation state. A first Odin organ should keep these coordinates distinct:

```text
Continuation_State = {
    base: Present_Observables,
    fiber: {
        latent_clusters: [Cluster_Posterior],
        roots: [Root_Predictive_State],
        resource: Shared_Action_Resource,
    },
    viability: Viability_Certificate,
    cost_partition: Cost_Window_Quotient,
    provenance: Cold_H_Index + Active_Retraction_Overlay,
}
```

Candidate records:

- `Cluster_Posterior`: cluster identity, latent-model version, exact or outward-bounded posterior over the cluster's shared latent state, and the event cursor that produced it.
- `Root_Predictive_State`: root identity, cluster link, local sufficient statistics, and any state needed to derive its transition law conditional on the cluster posterior. Local counts remain useful inputs; they are not a substitute for the coupling coordinate.
- `Viability_Certificate`: model/generation identity, delta, horizon/fixed-point version, state-class identity, lower survival bound, and the exact action/resource assumptions under which the certificate holds.
- `Cost_Window_Quotient`: a partition refined by transition behavior, undo cost, and remaining undo-window class. Do not reuse a survival-only quotient as a distance quotient.
- `Active_Retraction_Overlay`: item IDs currently retracted, represented as append-only correction events linked to their source observation IDs. Retraction changes the live projection; it never edits cold history.

## 2. Cold-H wire candidate

The a009 prototype exercised this layout:

```text
File_Header (144 B)
Canonical_Sealed_Gen_Envelope (160 B)
Chunk_0: Chunk_Header (64 B) + payload
...
Chunk_n: Chunk_Header (64 B) + payload
Index_Header (64 B) + SHA256 digest table (32 B per chunk)
```

The canonical envelope commits the chunk-root digest in `cold_archive_digest`. Each chunk digest covers its canonical header prefix and payload. The file header binds the envelope digest, and the index digest table is checked against the root committed by both the header and envelope. IDs in the index address observations and retraction targets; replay uses a strict sequence cursor and ignores records at or beyond the cursor.

Start Odin experiments with **1 KiB payload chunks** as the byte-efficient candidate: it returned the lowest total router read count in a009 (4,151,952 bytes across the fixed 1,000-query workload). Keep **4 KiB** as the competing candidate: it used the fewest SHA checks (1,177) and had the fastest single observed cached-run time. Freeze neither choice until repeated cold and warm measurements include the actual target storage device, query locality, and crash-recovery behavior.

The envelope fixture in a009 used synthetic parent identifiers and digests. Odin must bind real immutable generation ancestry and the exact cold archive digest; it must never accept the fixture identity as a project generation.

## 3. Required transition rules

1. Apply each observation to its linked latent cluster posterior and root-local state.
2. For ambiguous viability or a stale continuation certificate, replay the minimum causal suffix from immutable H and replace the affected cluster/root projection atomically.
3. On retraction, append a correction event, resolve its source item through the cold index, and recompute the affected causal suffix. Keep unrelated clusters unchanged only when a verified factorization proves independence.
4. Compute survival viability on its own exact quotient. Compute directed reachability/cost on a quotient additionally preserving edge-cost and undo-window labels.
5. If a posterior interval, quotient relation, envelope chain, or item reference is unresolved, refuse the compact answer and reconstruct from H or return unresolved.

## 4. First Odin gates

- Exact rational two-state latent posterior parity for success/failure order variants.
- Item retraction matches full replay for posterior, predictive probabilities, and viability membership.
- Coupled four-root transition quotient preserves all 1,674 a009 member/action checks; z-blind quotient returns the known counterexample.
- Survival quotient and directed-cost quotient tested separately; symmetric distance parity and asymmetric 14-versus-5 / unreachable-versus-6 controls retained.
- Canonical envelope byte-for-byte serialization, generation-chain verification, chunk-root validation, and one-bit corruption refusal.
- Append-only observation/retraction history with cursor-bounded replay; no future event contributes to a prior query.
- Read-amplification and timing benchmark over 1 KiB and 4 KiB layouts on actual cold storage, with operating-system cache state identified.

## 5. Scope boundary

This is a minimal first organ candidate, not the full `(M,P,G,H)` architecture. It does not yet define generic latent-model inference, cross-agent disclosure, concurrency, crash-consistent live append, compression error bounds, or a general Lawvere quasimetric. Add those only when a concrete exact test forces the coordinate or mechanism.
