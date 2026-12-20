# CBWA v2.3 · A005 Adversarial Hardening

**Attempt:** `cbwa-v2-a005`  
**Parent:** preserved `cbwa-v2-a004`  
**Disposition:** completed synthetic engineering hardening; proposed evidence, scientific qualification HOLD

## Scope

A005 addresses the three white-box seams raised against A004: global contradiction denial of service, duplicate-root/world-count inflation, and unbounded solver/rent/history behavior. A004 artifacts and its source snapshot remain unchanged. A005 changes authorization and counting semantics, so it is a new contract identity rather than a correction to A004.

## Changes

- **Scoped contradiction quarantine:** `cond_safe_action` isolates the connected constraint component touched by the proposed action. An inconsistent relevant component returns `Conflict_Quarantined`; a contradiction in a disconnected component does not poison that action. `cond_safe_action_global` remains available for a whole-state audit.
- **Root identity and world counting:** trusted intake can bind root variables to a shared-origin identity; same-origin roots are constrained equal, and a variable cannot be rebound to a different origin. Variables explicitly declared `Nuisance` constrain satisfiability but are existentially projected when counting worlds, so branch-local nuisance assignments do not multiply a world. Bounded counts return conservative lower/upper intervals. Origin tags require a trusted, collision-safe upstream identity source; A005 does not provide cryptographic attestation.
- **Bounded solver and recursion:** DPLL, formula encoding, model counting and formula-support walks now have explicit work budgets and a maximum recursion depth of 256. Exhaustion returns `Unresolved` / `Budget_Exhausted` or an interval; it does not claim an exact result.
- **Rent hysteresis:** eviction uses consecutive negative recent windows, with a 16-observation post-eviction probe cooldown and a 16-observation minimum active tenure after readmission. Lifetime net remains an accounting ledger, not an eviction shield. A dedicated seven-tick alternating-regime test prevents repeated churn.
- **Cold history reclamation:** complete sealed generations can be freed only after all active anchors are retired. Event IDs may restart only with an incremented generation; queries mixing old and new generations are rejected.

## Verification

- Odin `dev-2026-12`, `-o:speed -microarch:native -vet -vet-packages:cbwa_v2`; bounds checks remain enabled.
- Test seed frozen to `20261218`; **22/22 tests passed**. Runtime reported 98.2664 ms. Memory tracking was enabled and reported no leak or bad-free failures.
- The rent benchmark exited successfully. Exact A005 output:

| Regime | Fixed core | Equal budget | Always-on | Rent-gated | Evictions | Readmissions | Stale active | Truth mismatches |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Stationary | 2,000 | 780 | -43,012 | **13,548** | 40 | 0 | 0 | 0 |
| Shift at task 250 | 2,000 | 780 | -43,012 | **12,884** | 44 | 4 | 0 | 0 |

The shift arm pays for four readmissions and the added cooldown/tenure policy. The local A004 receipt records 44 shift evictions and 4 readmissions; this differs from the circulated claim that both A004 regimes had exactly 40 evictions. A005 preserves the receipt-level A004 account rather than rewriting it.

## Limits

These results are synthetic unit tests and a deterministic rent simulation, not a live inductive-proposer evaluation. Probe savings are scenario supplied. Shared-origin IDs are only as trustworthy as their intake authority. Quarantine is component scoped, not a general-purpose minimal-unsat-core solver. The bounded solver can return broad intervals; a bounded answer is not necessarily useful enough for routing. History reclamation requires a fully sealed, quiescent generation and does not preserve queries across that cold cut. The real `Servois` / `kitsune-trace` proposer path remains untested. Qualification remains **HOLD**.
