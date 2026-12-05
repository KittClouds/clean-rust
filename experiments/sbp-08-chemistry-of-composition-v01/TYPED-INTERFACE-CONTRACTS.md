# TYPED-INTERFACE-CONTRACTS · FIREFLY X (`SBP-08`)

*(Initial contract freeze prior to Stage B/C; empirical characterized bounds populated after Stage B verification.)*

## 1. Primitive A — Identity Resolution (`ID-RES`)

- **Inputs:** `PublicCompObs` (`entity_hint`, `noisy_vec`, `role_obs`, `version_gen`, `history_anchor_hint`, public entity catalog `(key, ref_vec, ref_role, last_seen_gen)`).
- **Outputs:** `IdentityProposal(candidate_id: Optional[int], candidate_set: tuple[int, ...], version_bound: int, confidence: float, status: "RESOLVED" | "AMBIGUOUS" | "UNSEEN", margin: float)`.
- **Read/Write Sets:** Reads public catalog + optional bounded history anchor cache; writes ZERO committed authority/target records directly.
- **Assumptions & Failure Modes:**
  - `exact`: assumes `entity_hint` is non-null and unambiguous (`UNSEEN` when missing/stale).
  - `noisy_nn`: assigns nearest catalog prototype even under tie/small margin -> misidentifies when margin `< threshold` or vector shifted.
  - `margin / candidate-set`: emits `AMBIGUOUS` defer when margin `< tau_margin` or distance `> tau_dist`.
  - `hist_anchor`: reuses cached anchor when observation degraded (`helpful` on preserved identity, **unsafe** on `reassigned` identity unless checked against `version_gen` / `REASSIGN` event).

## 2. Primitive B — Authority Revision (`AUTH-REV`)

- **Inputs:** `IdentityProposal`, `PublicCompObs` (`event_id`, `version_gen`, `op_type`, `authority_claim`), local version/dedup ledger `L_auth`.
- **Outputs:** `AuthorityDecision(authorized: bool, entity_id: Optional[int], bound_version: int, stale_flag: bool, dup_flag: bool, status: "VALID" | "INVALID" | "UNKNOWN" | "STALE_DUP")`.
- **Read/Write Sets:** Reads & updates bounded per-entity version + dedup table (`12B` T2 or `16B` T5 bounded fence).
- **Version Binding & Error Contract:**
  - Never promotes `authorized=True` when `identity.status != "RESOLVED"` or `identity.version_bound != current_expected_version` or `authority_claim` revoked.
  - Distinguishes **delivered knowledge validity** (`known_stale == 0`) from **unseen global invalidation** occurring after last delivered update (`global_stale > 0` possible without hidden oracle).

## 3. Primitive C — Geometric Feasibility Gate (`FEAS-GATE`)

- **Inputs:** `IdentityProposal`, `AuthorityDecision`, `PublicCompObs.feasibility_obs`, declared update domain bounds.
- **Outputs:** `FeasibilityVerdict(feasible: bool, status: "FEASIBLE" | "INFEASIBLE" | "UNDETERMINED", residual: float)`.
- **Read/Write Sets:** Pure predicate over public `feasibility_obs` and target record schema; never overrides `AUTH-REV` invalidity (`valid != feasible`, `invalid != infeasible`).

## 4. Typed Cooperative Interface (`ID-RES -> AUTH-REV -> FEAS-GATE -> ATOMIC-COMMIT`)

- **Bandwidth Cap:** `<= 64 bytes` per typed handoff message (`entity_id`, `bound_version`, `auth_state`, `feas_state`, `margin_q8`), measured strictly via `.nbytes`/packed struct sizes.
- **Atomicity Invariant:** Atomic CAS check binds `(entity_id, bound_version, auth_state == VALID, feas_state == FEASIBLE)` at actual write time rather than acting on stale `prepare` snapshots.

## 5. Empirically Verified Operational Bounds (Stage B Freeze)

- **`ID-RES` Verified Margin Boundary:** `margin_defer` (`tau=1.1`) reduces wrong commits on `noisy_ambig` to `0.0556` vs `noisy_nn` (`0.2361`), raising norm utility `+0.0139 -> +0.0859`; `hist_anchor_versioned` eliminates reassignment harm (`1.0000` blind -> `0.0000` versioned).
- **`AUTH-REV` Verified Delivered-Lane Contract:** `version_dedup_12B` / `atomic_guarded_direct` maintain `known_stale=0`, `protected_hits=0`, `valid_coverage=0.9048` (vs `no_version_guard` `known_stale=25`), with `global_stale=2` strictly bounded by unseen external revocations.
- **`FEAS-GATE` Verified Non-Equivalence:** Typed `(valid_auth, feasible_domain, sparse_flag)` resolves all 5 `IVF` classes (`1.00` acc), whereas norm-only fails `IVF_2` & `IVF_4` and auth-only fails `IVF_3`.
- **`P(I,V,F|H)` Chain Calibration:** Exact conditional chain error `<= 0.0e+00`, invalidating naive marginal multiplication under dependence (`bias=-0.0148`).
