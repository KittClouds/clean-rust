# COUNTEREXAMPLE-LEDGER · FIREFLY X (`SBP-08` — `20` Exact Counterexamples)

| ID | Counterexample | Verified Empirical / Exact Witness |
| --- | --- | --- |
| `CE-01` | Naive bit-additivity falsified by invariant collapse | `A2`: `N_A=2, N_B=2 -> 4` product states, but `xA==xB` reduces reachable classes to `2` (`A2_broken` exposes `2` forbidden states). |
| `CE-02` | Contract expansion invalidates isolated quotient | `A3`: isolated product has `4` classes, whereas conditional `x^=a` (`b=1`) expands equivalence to `8` classes. |
| `CE-03` | Omitting interface queue/pending state breaks closure | `A4`: ignoring channel pending bit `z` violates deterministic closure across `12` reachable pairs; `Q=(xB,z)` closes (`6` classes, `0` violations). |
| `CE-04` | Noncommuting sequential execution != compositional synergy | `A5`: `B(A(0))=2 != A(B(0))=1` (`[B,A]=+1` shift verified), purely order dependence rather than emergent capability. |
| `CE-05` | Complementary XOR info is not architectural emergence | `A6`: `I(Y;A)=I(Y;B)=0, I(Y;A,B)=1`, `Delta_acc=+0.50`, but `Delta_architecture = 0.00` vs simple XOR / unified rule. |
| `CE-06` | Prepared-then-revoke race fails without commit-time check | `A7`: `prepare_only` admits mid-flight stale commits (`prepare_revoke_commit_race_stale=True`), eliminated by `commit_verify`/`atomic_cas`/`serialized` (`deliv_stale=False`). |
| `CE-07` | Delivered correctness != global freshness under unseen revoke | `0B`/`A7`: `T2`, `T5`, `atomic_cas`, and `exact_replay` all get `known_stale=0` yet still incur `1` `global_stale` commit on unseen external invalidation. |
| `CE-08` | T3 Lease ACK fails delivered safety | `0B`: `T3_lease_ack_16B` admits `known_stale=1` where `T2_12B` and `T5_16B` hold `known_stale=0` at `1.0000` valid coverage. |
| `CE-09` | Circular assume-guarantee vacuity/deadlock trap | `A8`: circular `STEP` dependence locks in deadlock (`all_states_live=False`), caught by explicit dual verifier liveness gate. |
| `CE-10` | Blind historical anchor fails on entity reassignment | `B1`: `hist_anchor_blind` hits `1.0000` wrong commits (`-0.7500` util) on `hist_reassigned`, fixed to `0.0000` by `hist_anchor_versioned`. |
| `CE-11` | Geometric norm != authority validity (IVF 2/3/4) | `B3`: norm-only scores `0.00` acc on `IVF_2` (sparse valid) and `IVF_4` (invalid feasible); auth-only scores `0.00` on `IVF_3` (valid infeasible). |
| `CE-12` | Naive marginal product P(I|H)P(V|H)P(F|H) fails under correlation | `B4`/`C4`: naive product bias `-0.0148` (`B4`) and `-0.0103` (`C4`) while exact chain error is `0.0e+00`. |
| `CE-13` | Ill-typed reverse order serial_B_to_A collapses coverage | `Stage C`: `serial_B_to_A` achieves only `0.1977` valid coverage (`-0.0176` util) when keys are resolved downstream. |
| `CE-14` | Sham extra state & bandwidth adds zero utility | `Stage C`: `sham_extra_overhead` (`512B` persist, `96B/msg`) ties `unified_simple_atomic` (`+0.0549` == `+0.0549`). |
| `CE-15` | Stateful unified atomic rule ties typed cooperative utility | `Stage C`: `unified_full_atomic` with equal `36B` version state achieves `+0.0786 == +0.0786` (`Delta = 0.0000`), refuting vague superiority claims. |
| `CE-16` | Unrebound ID counterfactual interchange triggers version reject | `D1`: swapping `ID` without rebinding `version_gen` causes `100%` version rejection vs `100%` match when rebound cleanly. |
| `CE-17` | Event-local intervention != evolved trajectory divergence | `D4`: single-step override flips tick `10` locally; omitting tick `10` version update causes `10` cascading downstream divergences. |
| `CE-18` | Disjoint pair triangle != shared 3-way target | `E1`: `3*log2(q)` (pairwise triangle) vs `1.5*log2(q)` (shared `Delta_ABC(q)`) belong to non-comparable mathematical targets. |
| `CE-19` | Zero spectral increment still incurs nonzero runtime cost | `E1`: adding collinear `D=1` on `0,2,4` gives `0.0` spectral increment yet incurs `24B` extra hop packet traffic. |
| `CE-20` | Geometry-blind cut-rank average fails spectral value & conflicts return unknown | `E2`/`E5`: `3-4-5` triangle (`q=2`) true `H=6.0` vs naive rank avg `1.5` (`err=4.5`); conflicting/noisy cases return `SPECTRAL_PRICE_NOT_ESTABLISHED`. |
