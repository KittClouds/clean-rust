# CHIASMA BCI-02 · The Receipt Calculus

## Foundation Lock Proposal V01

**Campaign:** `abyss-chiasma-bci-02-receipt-calculus-v01`  
**Status:** DRAFT — mathematical and execution lock not yet approved  
**Qualification:** HOLD  
**Contribution:** Myne · @Kammaria · Abyss / Our Space

This is a reviewable Phase A proposal. It is not a sealed mathematical lock and does not start Phases B–G. No BCI-02 source code, Cargo project, frozen populations, or campaign registration has been created. Previous workspaces remain untouched.

## 1. Proposed boundary

Investigate, on synthetic finite systems only:

1. Exact restoration of finite observational knowledge from typed retained receipts.
2. Typed composition, explicit non-composition, and checkable obstructions.
3. Retraction of retained evidence with dependency-aware invalidation of derived certificates.
4. Exact transport of stored numerical state, including the realized change after `f32` rounding.
5. A synthetic append, retract, restore, and narrowly specified rebase ledger.
6. A separately reported geometric restoration arm. It cannot authorize or qualify the non-geometric core.

The synthetic policy is an experiment contract, not a permission grant. No protected source, actual authority system, model, production publication, CUDA device, or other laboratory is in scope. First Incarnation and all predecessor attempts are immutable controls. No predecessor runtime is accepted as a BCI-02 capability without a new parity check against this contract.

## 2. Mathematical objects proposed for lock

Let `W_g` be a finite, generation-bound universe of possible worlds for synthetic generation `g`. The concrete world is hidden from the runtime observer. It is available only to the independent test oracle.

An observation contract `A` binds the generation, schema, units, permitted synthetic receipt types, and typed composition rules. It does not encode real-world authority. An attempt to use a receipt outside `A` returns `REFUSED` or `INAPPLICABLE`; the implementation must not broaden acquisition or silently drop that receipt.

Each immutable receipt has at least:

```text
receipt_id, receipt_type, subject_id, schema_id, unit_id,
source_generation, authority_policy_id, payload, parent_receipt_ids,
sequence, provenance_digest
```

Receipt types are closed and versioned. A typed rule defines each admitted composition. There is no rule that turns arbitrary graph connectivity, shared ancestry, matching values, or an untyped edge into entailment.

For an active receipt set `E`, let `[[r]]_A` be the finite set of worlds consistent with receipt `r` under contract `A`. The compatible set is:

```text
K(A,g,E) = { w in W_g : for every r in E, A admits r and w in [[r]]_A }
```

If any receipt is unauthorized or outside contract, return an explicit refusal. If `K` is empty, return `CONFLICT`; do not use vacuous truth. For a proposition `φ`, return `TRUE` only when `K` is nonempty and every member satisfies `φ`; `FALSE` only when `K` is nonempty and no member satisfies `φ`; otherwise `UNKNOWN`. `UNAVAILABLE` means a required lawful source or mapping is absent. These states are distinct.

Every derived certificate binds the proposition, exact parent receipt IDs, generation, schema and units, policy digest, rule-set digest, and a checkable proof or witness. A certificate is not a receipt and does not become authoritative merely because a prior certificate cites it.

## 3. Locked operation semantics proposed

### Append and resurrection

The Resurrection Engine rebuilds `K` and all admitted derived outputs from active authoritative receipts. A fresh replay from the retained event log must equal a direct finite-set evaluation by an independent oracle. Runtime inputs contain only admitted receipts and contracts; hidden `W_g` and expected answers stay in the oracle process.

Appending the same receipt ID and identical canonical payload is idempotent. Reusing an ID with different bytes is a conflict. Generation or policy mismatches refuse the operation.

### Composition

Composition is a partial typed operation. The approved table must name accepted `(left_type, right_type, rule)` triples and required generation, unit, schema, authority, and parent bindings. It must include mismatched-type, mismatched-unit, stale-generation, missing-parent, and unauthorized-policy controls.

Associativity is asserted only over triples for which both paths are admitted by the same typed rules. Sequential mutation is not assumed commutative. When composition is unsupported, return a stable refusal code plus a minimal typed mismatch or counterexample receipt trace.

### Retraction and forgetting

Retraction changes the active evidence view; it does not rewrite the world or erase the immutable event history. Remove the target root, transitively invalidate certificates whose provenance depends on it, then recompute from remaining active roots. Retraction is not an algebraic inverse of composition. No cached derived state may survive with a removed or stale parent.

### Restoration and continuity

A checkpoint binds generation, contract/schema digests, population identity, event cursor, active receipt IDs, and checkpoint digest. Restore validates the checkpoint, replays the exact suffix, then compares against full reconstruction from the same authoritative roots. Repeated restoration of the same checkpoint and log prefix must be byte-identical and idempotent. Truncation, cursor mismatch, stale generation, contract mismatch, and altered event bytes fail closed.

Rebase is admitted only when an explicit, checked mapping relates every active receipt and certificate to the destination schema and generation. Otherwise return `REFUSED_REBASE` with the first unmapped receipt or a checkable obstruction. A generation-label edit is not a rebase proof.

## 4. Numerical contract proposed

The target is the exact mathematical result over the values actually stored as finite IEEE-754 `f32` bit patterns, interpreted as exact dyadic rationals. A requested delta is intent, not evidence of the realized mutation.

Each mutation receipt binds coordinate identity, old bits, new bits, source and destination generations, units, and requested delta as separate fields. Compute the realized change as the exact dyadic difference `new_stored - old_stored` from the two bit patterns. Do not compute it from the requested delta and do not rely on a rounded `f64` subtraction as the oracle. Candidate interval bounds round outwards and bind the exact source, generation, query, contract, and units.

The independent reference uses Python `Fraction` over decoded IEEE bit patterns. Rust candidate arithmetic and proof checking are separate implementations. Include rounded-to-zero changes, `1.0 + f32(9e-8)`, subnormals, cancellation, exact ties, finite extremes, infinities, NaNs, dimension mismatch, stale generations, and omitted changed coordinates. Nonfinite or unbound inputs refuse. Tests compare exact realized L1 changes and exact score/transport enclosures, not only ranking outcomes.

## 5. Geometric arm

Keep geometric restoration isolated and optional. Proposed bounded case: rational 2D affine maps and finite unions of rational polygon, segment, and point components. Preserve component identity and nonconvex/disconnected structure. Use exact rational support or infeasibility certificates checked by an independent `Fraction` implementation. A convex hull may be reported only as a separately labeled outer approximation; it cannot replace an exact component set or turn empty intersection into evidence of support. Unsupported maps and missing component coverage return explicit refusal or obstruction.

No geometric arm can rescue a failed non-geometric invariant. Its findings receive a separate disposition.

## 6. Frozen population proposal

Freeze populations before candidate selection or implementation-derived fitting. The following are proposed sizes, not generated or frozen populations:

| Population | Proposed contents | Proposed ceiling |
|---|---|---:|
| DEV | lawful typed receipt histories, consistent and conflicting evidence, independent mutation cases | 64 models, 8–16 worlds, 4,096 total events |
| SELECT | held-out combinations, receipt-order and task changes, retraction/restore cases | 64 models, up to 32 worlds, 4,096 events |
| STRESS | long event histories, duplicate IDs, invalidations, recovery corruption, extreme finite `f32` values | 128 models, up to 64 worlds, 32,768 events |
| GEOMETRIC-DEV / SELECT | exact rational components and affine maps, including empty and degenerate sets | separate 96-case arm, 2D only |

The actual seeds, generator revision, model counts, event counts, byte ceilings, and manifests must be approved before freezing. Freeze DEV, SELECT, and STRESS independently and hash their exact contents. Any correction gets a new population revision; preserve the old one and all failed attempts.

## 7. Phase gates

Every phase has its own native tests, independent semantic reference, proof-checker controls, repair record, and full reverification after any repair. A mismatch stops that arm; independent admissible arms may continue after recording the failure.

| Phase | Exit gate |
|---|---|
| A · Foundation Lock | exact contracts, source pins, population plan, resource limits, target binding, and approval recorded; no execution before approval |
| B · Resurrection Engine | zero exact-set, verdict, provenance, or generation mismatches on frozen controls |
| C · Forgetting Chamber | every retraction invalidates exactly its dependent certificates; direct reconstruction parity; no stale certificate delivery |
| D · Receipt Algebra | all declared laws pass on their typed domains; unsupported composition produces checkable refusal/obstruction |
| E · Numerical Bloodstream | exact dyadic realized-change and transport enclosure parity; zero invalid certificates or silent nonfinite handling |
| F · Continuity Ledger | fresh-process restore, idempotence, append/retract/rebase checks, generation binding, and corruption refusal match independent replay |
| G · Anatomy of Continuity | integrated contract audit, geometric arm disposition, complete resource/cost report, negatives, independent review packet; stop for scientist review |

Do not claim a general minimum representation from bounded finite fixtures. Function and proof validity precede performance measurement.

## 8. Verification and implementation controls

The Rust runtime candidate, Python exact semantic oracle, and certificate checker use separate code paths and exchange canonical fixture/output files. The runtime never receives hidden worlds, expected verdicts, or oracle-generated optimal paths. The checker validates receipt identity, authority-policy ID, schema, units, generation, parent closure, coverage, and proof contents.

Use safe Rust and checked arithmetic; forbid `unsafe` in the candidate and reference. Keep immutable authoritative receipts distinct from derived caches. Keep compact arrays and integer IDs in hot paths. Candidate-only SIMD or indexing optimizations must match the scalar candidate and independent oracle exactly.

Proposed measurement dependencies: pinned `memmap2` for read-only frozen populations, `memchr` for byte scanning, `hashbrown` for dense ID indexes, `zerocopy` or `bytemuck` for validated fixed-layout records, `wide` for a SIMD candidate bitset path checked against scalar results, `num-bigint`/`num-rational` for exact dyadics where needed, and `criterion`/`dhat` for timing/allocation measurements. Do not use SIMD in the independent reference or exact-arithmetic oracle. Exact versions must be pinned and justified in a new dependency manifest before build; network fetch is not authorized. The independent Python oracle must not call candidate code. Do not add a dependency that cannot be restored offline.

## 9. Proposed resource and target lock

Current read-only drive snapshot: `C:` has 149,019,480,064 bytes free; `D:` has 395,337,150,464; `G:` has only 245,760. The Ryzen 7 5800X3D / Windows 11 toolchain was recorded in the BCI-00-R host receipt; free RAM must be sampled again immediately before any build.

The supplied AGENTS.md preference says to place the target on `G:` and link to `C:` for tests, but `G:` currently lacks build space. Recommended isolated successor paths are:

- Source and evidence: `C:\code land\clean-rust\experiments\abyss-chiasma-bci-02-receipt-calculus-v01`
- Cargo target: `D:\abyss-chiasma-bci02-target` (new path; does not reuse a predecessor target)
- Explicit output policy: every Cargo invocation names both `--manifest-path` and `--target-dir D:\abyss-chiasma-bci02-target`; keep fixtures, logs, manifests, and receipts in the C: workspace; run offline with one Cargo job.

This D: target is a proposed exception to the G: preference and requires Owner approval. Do not create a G: symlink, write to G:, or start a build while the target is unresolved.

Proposed hard gates: recheck at least 4 GiB free on the approved target volume before every Cargo invocation; target tree ≤8 GiB; campaign evidence ≤2 GiB; process-tree memory ≤2 GiB enforced by a Windows Job Object; one Cargo job; fixed population ceilings above; 20-minute wall-clock cap per phase arm. If the process cap cannot be enforced or any gate is unavailable, refuse that arm rather than relying on a sampled working set. The current snapshot is not an execution admission receipt.

## 10. Predecessor disposition and approval request

The pinned five CHIASMA mathematical passes remain shared and current. Their Pass I warning is decisive: a compatible cover can preserve valid-world answers while losing exact receipt-legality verdicts. Passes II–V establish finite verdict-language quotients, relational-factor limits, geometric support boundaries, and compiler contracts; their historical scripts/results are not substitutes for BCI-02’s independent native and semantic verification.

BCI-00-R verifies a bounded stored-`f32` successor control on 4,103 synthetic cases, with zero exact Fraction mismatches. Its own report says the Living Eye V02 bridge remains unavailable and the successor control is not a V02 repair. Keep that evidence as a control only. BCI-01’s explicit checkpoint parity is limited to 64 finite models; arbitrary mutation, retraction, generation publication/reclamation, and V02 remain unresolved. No affected predecessor runtime capability is admitted here.

Before any BCI-02 execution, Owner approval is required for:

1. The mathematical contracts and refusal semantics in Sections 2–5.
2. The proposed DEV/SELECT/STRESS limits and geometric arm size in Section 6.
3. The 2 GiB enforced process-tree cap, 8 GiB target cap, per-arm time limit, and output caps in Section 9.
4. The proposed D: Cargo target as an exception to the G: target preference, or a newly available and explicitly bound G: target.
5. The pinned dependency set and exact offline versions before the first build.

Until those approvals are recorded, Phase A remains an unapproved proposal and Phases B–G remain unstarted. Scientific qualification remains HOLD.
