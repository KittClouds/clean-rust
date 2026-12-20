# SCIENTIST HANDOFF (`28 Required Questions · FIREFLY XVII CA-1`)

## I. Exact Mathematical & Exhaustive `d=2` Answers
- **Q1 (Independent Ref Agreement):** Exact (`0` disagreements across `Ref A`, `Ref B`, `Ref C`; `|GL(2,2)|=6`, `|GL(3,2)|=168`, `60/60` DEV exact).
- **Q2 (All Clean Reciprocal Chains):** Yes — `1,296/1,296` (`d=2`), `120/120` (`d=3 K=4`), and `120/120` (`d=3 K=8`).
- **Q3 (A-to-B Enablement Causal):** Yes — `R0_isolated` obtains `1.00/4`, `R1_oneway` obtains `2.00/4` (`M1` enabled strictly by `A->B` bridge + `B`'s new obs).
- **Q4 (B-to-A Return Enablement Causal):** Yes — `R1_oneway` stalls at `2.00/4`; adding `B->A` (`M1 -> A -> M2`) and `A->B` yields `4.00/4` (`1,296/1,296`).
- **Q5 (Withholding New Target Evidence):** Yes — `R7_withheld_new` leaves `[0, 0, 0]` downstream stages identifiable across all `1,296` chains.
- **Q6 (Centralized Match):** Yes — `R4_centralized` achieves `1,296/1,296` (`d=2`) and `120/120` (`d=3`) cleanly.
- **Q7 (Bridge vs Raw Forwarding Cost):** `R2` serialized `1961.9 B` (`8` obs + `3` bridges = `12` payload bits) vs `R3` `3202.9 B` (`8` obs + `12` forwarded prefix records).
- **Q8 (Donor-Off Independent Execution):** Yes — `1,296/1,296` (`d=2`) and `120/120` (`d=3`) exact with `0` donor calls, `0` refits, `0` hash changes.
- **Q9 (Retention Trajectory):** Exact `0 -> 1 -> 2 -> 3 -> 4` across all `1,296` chains (and `K=8` in `d=3`).
- **Q10 (Distinct Mathematical Functions):** `R2` (`d=2`) acquires `4.0000` obligations vs `3.1065` distinct maps (`6*(1-(5/6)^4)=3.1065`); `d=3` `K=4`: `3.9583/4`, `K=8`: `7.8333/8`.
- **Q11 (Unanchored Ambiguity):** `216` product triples (`6` chains each), `1/6` forced map, `1/3` forced nonzero query, `100%` operational deferral (`2592` defers, `0` commits).
- **Q12 (Partial Anchoring):** Exact `N(d,r)` counts verified (`d=2: 6,2,1`; `d=3: 168,24,4,1`), span `100%` identifiable, out-of-span forced `1/(2^d-2^r)` vs `100%` deferral.
- **Q13 (Missing Relationship):** Disconnecting `P1`, `P2`, or `P3` leaves `6` independent downstream candidates; late lawful anchor restores backward `inv(M_cur) Pi`.
- **Q14 (Singular Predecessor):** `54` rank-1 (`2` compat `B` on `image(A)`) + `6` zero (`6` compat `B`), zero invalid inversions, exact outside-span deferrals.

## II. Inherited Errors, Audits & Correction
- **Q15 (Wrong-Anchor Propagation):** All `6,480/6,480` (`d=2`) and `120/120` (`d=3`) produce incorrect standalone functions at every downstream stage.
- **Q16 (Composite Consistency Under Error):** All `6,480/6,480` (`d=2`) and `120/120` (`d=3`) maintain exact `Mhat_i Mhat_prev == Pi`.
- **Q17 (Transported Audit Rank Prediction):** `d=2` exact: `0` set disagreements across `15,552` singles and `85,536` pairs; `d=3` implementation defect (`audit_sets_ok=2/120` in `stage_p4_dim3.py` lines 108-110 `Ls[-1]` bug, halted & preserved per Section 7).
- **Q18 (Cross-Stage Redundancy):** `23328/69,984` cross-stage pairs (`23,328` redundant leaving `2`, `46,656` independent leaving `1`); within-stage `15,552` all unique.
- **Q19 (Contradiction Source Blame):** No — contradiction yields empty `H(D)` (`216/216`) and blocks commits cleanly without falsely naming the culprit.
- **Q20 (Authorized Correction):** `C3_dep_repair` & `C4_central_refit` & `C2_full_replay` restore `216/216` exact chains; `C1` safely defers `216/216`; `C0` continues serving corrupted maps.
- **Q21 (Missing History Failure):** Deleting `P2` archive restores `M0, M1` (`216/216`) and defers `M2, M3` (`216/216`) until an independent downstream `M3` anchor is introduced.
- **Q22 (Unrelated Function Preservation):** `M_ind = I` stays bit-identical across atomic invalidation and `C3_dep_repair` (`216/216`, pre/post hash identical).
- **Q23 (Duplicate / Stale / Valid NOOP Controls):** `integrity_violations = 0` (duplicates `0` mutation, stale gen-1 `0` resurrection, NOOP receipt with `0` numeric/gen change).
- **Q24 (3D Extension):** Partial pass with preserved transport defect — `120/120` core (`K=4`) and `120/120` depth (`K=8`) reproduced exact reciprocal acquisition, partial ranks `[168,24,4,1]`, wrong-anchor propagation, and correction, while `P4` transported-audit cross-check failed (`2/120`) due to the `Ls[-1]` vs `Ls[i-1]` bug (repair proposed in `DEFECT-AND-REPAIR-PROPOSAL.md`).

## III. Scientific Interpretation & Limitations
- **Q25 (Reciprocal Enablement Results):** `R0 -> R1 -> R2` causal chain separation, `R7` withheld-evidence ambiguity, donor-off isolated execution, and `P3.6` selective repair establish reciprocal enablement along prescribed `P_i` chains.
- **Q26 (Ordinary Algebraic Equivalence):** `R4_centralized` and `R3_raw_fwd` match `R2` exactly on public information; `R2` offers no superiority over pooled exact linear algebra beyond explicit distributed state separation.
- **Q27 (`CA-2` Next Targets):** Extend from deterministic exact invertible `GF(2)` linear maps to partial/noisy/stochastic feedback, endogenous role arbitration, and bounded-capacity multi-agent shared hot arenas.
- **Q28 (Unresolved / Engineering Limits):** Exact `GF(2)` chains here do not establish neural convergence, open-ended curriculum emergence, or hardware physical energy bounds (secondary packed ledger verified `{'peak_persist_bytes': 448, 'peak_total_bytes': 608, 'violations': 0}` strictly as accounting boundary).
