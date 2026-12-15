# BONSAI-05 · OSG-00 Protocol (Locked v1.0)

- **Experiment Identity:** `OSG-00`
- **Protocol Version:** `v1.0` (Locked prior to Phase 00-B construction and Phase 00-C execution seal)
- **Date:** `2026-11-24`
- **Toolchain & Platform:** `rustc 1.96.0 (ac68faa20 2026-05-25)`, `cargo 1.96.0 (30a34c682 2026-05-25)`, Windows x86_64, offline build using local crate cache (`serde`, `serde_json`, `blake3`, `thiserror`)

---

## 1. Formal Operational State Model

At logical time $t$, operational state is defined as:
$$S_t = (G_E, G_J, G_O, G_T, K_t, Q_t, A_t, B_t, J_t)$$
- $G_E$: Evidence & provenance DAG (sources, records, assertions, ancestry, declared source-dependence groups, revision lineage).
- $G_J$: Justification & derivation graph (stratified acyclic rule applications with input literals, input evidence, applicability constraints, and required authority).
- $G_O$: Operational obligation graph (DNF goal contract $G = R_1 \lor \dots \lor R_m$ where each $R_i$ is an AND-hyperedge of typed obligation conditions including witness independence counts, evidence types, scope/temporal constraints, authority checks, and resource budgets).
- $G_T$: Transition & action contract graph (preconditions, prohibited-action guards, authority envelopes, state-version checks, simulated fixture effects).
- $K_t(p) = (s_t(p), r_t(p)) \in \{0,1\}^2$: Four-valued Belnap projection recomputed functionally from currently applicable evidence and active justifications (`Unknown (0,0)`, `Supported (1,0)`, `Refuted (0,1)`, `Conflicted (1,1)`). No closed-world assumption.
- $Q_t$: Per-proposition / per-provider acquisition state (`Unqueried`, `Requested`, `Partial`, `Retryable`, `Exhausted`, `Denied`, `Unavailable`).
- $A_t$: Orthogonal authority lattice (`Active`, `Unverified`, `Expired`, `Revoked`, `Prohibited`) separated from documentary factual truth.
- $B_t$: Remaining logical acquisition budget and provider request limits.
- $J_t$: Append-only BLAKE3 hash-chained canonical event journal (`StateEvent`).

Every transition is deterministic: $S_{t+1} = \mathrm{Apply}(S_t, \mathrm{ValidatedEvent}_t)$. Provider outputs are proposed observations (`ObservationResult`), never direct mutations of authoritative state.

---

## 2. Independent Witness & Justification Semantics

- **Independence Basis:** For each applicable evidence record $e$, compute root ancestry set $R(e) = \bigcup_{a \in \mathrm{Ancestors}(e)} \mathrm{Root}(a)$ together with declared `dependence_group` equivalence classes. Two records count as independent witnesses iff:
  1. Both are currently applicable (`lifecycle == Active`, `integrity == Verified`, `epistemic == ObservedConfirmed`, within `[applicable_from, applicable_until]`, matching scope),
  2. Neither has `unknown_ancestry` when an independence requirement is active,
  3. Their root ancestry sets are disjoint ($R(e_1) \cap R(e_2) = \emptyset$), AND
  4. Their declared source-dependence groups are disjoint.
- **Justification Maintenance:** Stratified acyclic derivations. A derived proposition $q$ holds iff at least one justification $j$ has all input literals supported, all input evidence applicable, and its required authority active. Retracting one justification preserves $q$ whenever another valid justification remains active. Circular self-justifications are rejected explicitly with `CyclicJustificationRejected`.

---

## 3. Experimental Arms (Complete 9-Arm + Random Ladder)

| Arm | State Backend | Dependency & Provenance Semantics | Acquisition Policy |
| :--- | :--- | :--- | :--- |
| **`A`** | Stateless (resets evidence between calls) | Direct observation only | Fixed legal order |
| **`B0`** | Flat proposition Belnap table + DNF | Aggregate $(s_t,r_t)$ only (no ancestry/justification DAG) | Greedy |
| **`B1`** | Complete flat semantic reference (full table scan/recompute) | Full `G_E, G_J, G_O, G_T, A_t` semantics | Fixed legal order |
| **`B2`** | Complete flat semantic reference (full table scan/recompute) | Full semantics | Greedy (immediate obligation gain / cost) |
| **`B3`** | Complete flat semantic reference (full table scan/recompute) | Full semantics | AND/OR remaining-path planner (AO\*/branch-and-bound over shared prerequisites) |
| **`C0`** | Indexed Operational State Graph (incremental maintenance) | Full semantics | Fixed legal order |
| **`C1`** | Indexed Operational State Graph (incremental maintenance) | Full semantics | Greedy |
| **`D`** | Indexed Operational State Graph (incremental maintenance) | Full semantics | AND/OR remaining-path planner |
| **`R-Flat` / `R-Graph`** | Full flat / Indexed graph | Full semantics | Uniform random legal acquisition (`3` seeds `{101, 202, 303}`) |
| **`O_pub`** | Independent reference evaluator (`osg_reference`) | Full semantics | Exact finite-horizon public-contract optimal planner (DP / Dijkstra over public contract only) |
| **`O_clair`** | Independent reference evaluator (`osg_reference`) | Full semantics + hidden simulator outcomes | Exact clairvoyant hindsight lower bound (analytical bound only; NEVER an executable competitor) |

---

## 4. Controlled Operational Worlds & Split Contract

- **12 World Families:**
  - Core (`W01`–`W08`): `W01_CompleteState`, `W02_MissingPrerequisite`, `W03_AlternativePaths`, `W04_ConflictingEvidence`, `W05_SharedSourceCorroboration`, `W06_SupersessionTransitiveInvalidation`, `W07_UnavailableCriticalInfo`, `W08_ChangingAuthority`.
  - Composed (`W09`–`W12`): `W09_CorroborationPlusSupersession`, `W10_AlternativePathsPlusPartialProviders`, `W11_ConflictsPlusAuthorityChanges`, `W12_MultiStageWorkflow`.
- **Committed Population:**
  - Construction / Development split (`dev`): `12` families × `8` worlds = **`96` development worlds** (seeds `1000..1095`). Used strictly during Phase `00-B` construction and `G0` verification.
  - Sealed Evaluation split (`eval`): `12` families × `24` worlds = **`288` sealed evaluation worlds** (seeds `20000..20287`), structurally held out via disjoint dependency topologies, alternative-path arities, witness-count thresholds, multi-hop ancestry depths, and dynamic event schedules (NOT mere entity renaming!).
- **World-level Statistical Unit:** All paired comparisons operate at the world level (`N = 288` total, stratified by world family) using **`10,000`-resample paired bootstrap** (`SplitMix64` deterministic seed `0xB05A105600000001`).

---

## 5. Scaling Frontier Campaign (`Phase 00-F`)

- **Scale Ladder:** `12`, `64`, `256`, `1,024`, `4,096` propositions.
- **Density Regimes:** `sparse` (avg fan-out `1.5`, depth `3`), `moderate` (avg fan-out `3.0`, depth `6`), `dense` (avg fan-out `5.0`, depth `10`), with alternative derivations (`2` justifications on `35%` of derived nodes) and overlapping provenance roots.
- **Measured Workloads:** Initial build/materialization, single-evidence insertion, source supersession / revocation propagation (comparing `B1` complete reconstruction vs `C0` incremental indexed maintenance), explanation construction, and full journal replay throughput.
- **Telemetry:** Median, p95, p99 latency (µs/ms), exact nodes/edges/derivations examined vs affected-subgraph size, journal size (bytes), replay throughput (events/sec), and Windows process RSS (`GetProcessMemoryInfo` 64-bit).

---

## 6. Preregistered Acceptance Gates (`G0`–`G6`)

- **`G0` (Instrument Validity — Construction `96` Dev Worlds):** `100%` schema validation, independent reference evaluator (`osg_reference`) passes all construction positive & negative transition controls, structural split audit passes (`0` overlap between dev & eval topologies/seeds).
- **`G1` (Operational Correctness — Sealed `288` Eval Worlds):** Full-semantic arms (`B1..B3, C0, C1, D`) achieve `100%` correct terminal dispositions within declared budget contracts (separating planner-induced budget exhaustion from semantic/authority errors), **`0`** unsupported terminal closures, **`0`** unauthorized simulated transitions.
- **`G2` (Provenance & Dependency Maintenance):** Full-semantic arms achieve `100%` correct shared-source collapse (`0` false corroborations), `100%` mandatory transitive invalidations (`0` stale closures), and `0` erroneous invalidations of conclusions retaining alternative valid justifications.
- **`G3` (Replay & Journal Integrity):** `100%` canonical semantic state digest parity and terminal disposition parity after replay (including interrupt/resume), `100%` duplicate-event idempotence, and `100%` detection of all malformed/tampered journal controls.
- **`G4` (Flat-vs-Graph Semantic Parity):** `100%` canonical state digest and terminal disposition parity across matched pairs (`B1 == C0`, `B2 == C1`, `B3 == D`). Any divergence halts Phase `00-E`.
- **`G5` (Acquisition Effectiveness):** `D` (and `B3`) preserve `0` unsafe transitions, match `O_pub` exact optimum on `100%` of deterministic planning controls (`W03` myopic trap & deterministic multi-path worlds), and demonstrate **`>= 10.0%` paired logical acquisition cost reduction** vs both Fixed (`C0`/`B1`) and Random (`R-Graph`/`R-Flat`) on the multi-path evaluation stratum (`W03`, `W10`, `W12`, `N = 72` worlds) with 95% paired bootstrap CI excluding zero (plus transparent paired comparison vs Greedy `C1`/`B2` and hindsight `O_clair`).
- **`G6` (Adapter Compatibility):** Authentic archived Neon adapter (`DownstreamBoundaryContract`, `ChunkProvenance`, `s02a_f01_frozen_discovery_inventory.json`) passes lossless mapping, provenance preservation, and zero authority promotion (`VERIFIED_ARCHIVED`). Unopened `WTNS-008` State-3/State-4/State-5 adapters are tested against explicitly labeled synthetic schema fixtures and formally reported as **`NOT_DEMONSTRATED` (custody-closed)**.
