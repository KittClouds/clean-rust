# GF-06 Cooperative Authority and Task Contract V01

**Campaign:** abyss-our-space-gf-06-v01  
**Authorization:** owner GO for camps VI-00 through VI-05  
**Scientific qualification:** HOLD  
**Execution boundary:** synthetic, CPU-first, standalone; stop after VI-05  
**Operational authority:** ORRÆNIX Workbench R02

## Admitted authority model

This campaign uses a finite synthetic source snapshot with stable 64-bit object identities, typed directed relationships, fixed-width signed integer vectors, consumer-specific visibility masks, and explicit generation IDs. A synthetic cooperative service is authorized to acquire the union snapshot for the declared task group. Each consumer receives only its own filtered result and witness receipt. The finite permission model tests fail-closed behavior; it does not establish production ACL or concurrent disclosure safety.

Authority to acquire, derive, retain, and deliver are separate contract fields. Equal numerical values do not establish object identity, source authority, generation compatibility, or permission equivalence. Mixed generations, unknown scopes, incomplete mutations, stale consumer state, and unauthorized delivery are refusals.

## Canonical integrated task

For consumer i, given source generation g, root r_i, authorized relation mask R_i, visibility bit v_i, integer query q_i, and k_i:

1. Traverse only directed edges whose type is in R_i, with both endpoints visible to i.
2. Use non-empty-path reachability; the root is not a result merely by reflexivity.
3. Return the exact top min(k_i, |A_i|) reachable visible objects under integer dot score q_i · x, descending, then object ID ascending.
4. Include one deterministic shortest positive-path witness for every returned object, containing exact source edge identities, relation types, generation and scope.
5. Bind output and evidence to the source snapshot, generation, task and consumer.

The admitted vector width is 32; fixture/query elements lie in [-16,16]. Scores are exact mathematical integer dot products accumulated in checked i128; no floating point or unstated rounding is permitted. SIMD candidates use validated i8 inputs in bounded i32 lanes and are checked against the scalar oracle. Arithmetic outside the candidate envelope falls back to checked scalar evaluation or refuses.

## Cooperative obligations

Compare independent exact acquisition and execution, a single common acquisition with direct per-consumer scoring, a shared common score factor plus consumer-local residual factors, and exact full reconstruction after admitted mutations. Reuse counts only when one immutable acquisition/intermediate identity is actually consumed by multiple authorized consumers. Source acquisition, arithmetic work, communication-symbol model, representation construction, retained bytes, live memory, planning, verification, evidence delivery and maintenance are reported separately.

The common factor is an exact decomposition q_i = q_0 + r_i, validated elementwise before use. It must preserve each complete score. Consumers with disjoint candidate populations, cached local inputs, no residual overlap or changed task state remain adverse controls. No metric or progressive certificate is admitted into this task unless its scope, score, units, generation, full-population coverage and evidence contract match. The integrated reference remains full exact traversal, scalar score and full top-k sort.

## Mathematical-control domains

- Linear algebra and side information use explicit prime fields and small bounded matrices. Exact rank and decoder parity are compared with independent elimination/enumeration.
- Finite-world common messages use exact conflict graphs. Exhaustive coloring is admitted only under an explicit world/edge cap. Authority quotients use the transitive closure of forced view-equivalence classes; a conflict within a forced class is infeasible.
- Shared residual certificates bind the same residual identity and units. Norm/interval operations use exact integer or rational bounds. Distinct residual identities are never combined as shared.
- Seam transport is a finite-field section/transport experiment. Rank leakage is a dimension statistic, not an error magnitude or semantic guarantee.
- Routing uses positive integer symbol costs, authorized copying, undirected links and no congestion. It reports modeled transfer cost, never physical latency.
- Placement convexity applies only to fixed topology, norm-based continuous cost; alternative-topology lower envelopes are tested separately.
- Matrix-chain and closed pairwise tensor-network planners are exact only within declared caps. Logical work and live-element counts are not native runtime or memory.
- Mutable conflict support counts are checked against full reconstruction. No incremental optimal-coloring or deletion-connectivity claim is admitted.
- Generation-one integrated outputs are independently recomputed from the complete mutated snapshot. Reuse is invalidated across generation, permission, query, relation or target changes unless a specific checked contract proves it safe.

## Frozen evaluation discipline

Fresh deterministic DEV, SELECT and STRESS fixtures and the finite mathematical control suite are generated by a pinned script and frozen with hashes before candidate evaluation. No fitted thresholds, learned bases, or selector training are used. Any exploratory policy settings are fixed in this contract or learned on DEV only; SELECT and STRESS identities remain sealed from calibration. Exhaustive controls fail closed above their own caps.

## Resource admission

- Maximum integrated population: 16,384 objects, 131,072 edges, 4 consumers, dimension 32.
- Maximum mapped source fixture: 64 MiB; maximum modeled admission working set: 512 MiB.
- All size arithmetic is checked; vectors/maps use fallible reserve before scale-dependent allocation. Exponential coloring, routing, and tensor controls have smaller independent caps recorded in their receipts.
- Build output is directed to D:. G: is reserved by another campaign and will not be used.
- These are program-level admission ceilings, not operating-system memory caps. Observed process memory and device I/O are reported separately when available. Resource refusal is an explicit unavailable result.

## Scientific qualification

Execution GO does not lift HOLD. Mathematical possibility, native correctness, complete economic advantage, authority qualification and production qualification are distinct. No production integration, real archive qualification, sealed holdout, full Dynamic Eye, GF-07, or Kammi V3 route is in scope.
