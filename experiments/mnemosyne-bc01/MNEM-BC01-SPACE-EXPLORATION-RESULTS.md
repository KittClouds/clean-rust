# MNEMOSYNE BC-01 Space Exploration — Research Closeout

**Disposition:** exploratory finite-model evidence; qualification remains `HOLD`.

**Question:** Do base observables, continuation summaries, cold history, and resource state admit a smaller exact representation than a flat history/state table—and what additional coordinate is required when mean-only continuation is insufficient?

## Method and boundary

The attached `mnem_bc01_stress_v2.py` was extracted unchanged and executed before any repair. It failed at `assert V10["Hub"] == p_hub ** 10`; its code still used the ordinary finite-horizon terminal condition even though its prose claimed the W5A fixed-point correction. That run is preserved as attempt `a001`. The harness repair was versioned into `a002`; its quotient-evaluator argument mismatch is preserved there. `a003` corrected the evaluator and produced the first successful combined stress receipt, including a vacuous W7 viability set. `a004` retained that result and added the declared support-strength sweep. `a005` and `a006` preserve two coordinate-audit implementation/identity defects; `a007` is the correctly identified, deterministic refinement result.

The executed models are synthetic exact finite models. W7 uses four subsystems, exact rational probabilities, a diagonal Beta-Bernoulli continuation analogue, a shared vent-capacity constraint, and a small causal history. It is not a physical plant, a matrix-Gaussian model, a real cold-file-I/O test, or validation of an Odin engine. The W5B byte figures are modeled archive accounting, not measured disk traffic. The `mnem_bc01_lab.py` named in the supplied text was not present in the checked workspace and was not run. No observer, external model, CUDA, Odin runtime, or production system was contacted.

The interpretation follows the function-first/fail-closed guidance in [Pylara’s Base Camp 01 charter](../abyss-chiasma-bci-01-first-incarnation-v01/sources/notebook/abyss-living-eye-basecamp-01-charter-v01.md). MNEMOSYNE and ABYSS BCI-01 remain separate campaigns; this is not a BCI qualification result.

## Verified finite-model results

### Receding-horizon viability and cold-history screens — `a004`

- W5A’s flat terminal-set calculation gives `V10(Hub)=0.991035916`; the terminal-set fixed point removes `G0..G6`, retains `Hub` and `G7`, and gives `V10(Hub)=0.990044880` and `V10(G0)=0.662094254`. Both match the stated exact formulas; the tested exact-rational triangle checks reported zero violations.
- W5A-2’s exact retry-hit probability is `1`; the naive Floyd-Warshall distance is `ln(2)`, demonstrating that this distance proxy does not represent the retry-loop reachability in that fixture.
- W5B tested 1,000 generated observations. At 32 bins, blind compression had 57 false-safe cases; the margin-gated rule had zero and reconstituted 57/1,000 queries, with 246/6,670 modeled bytes (3.69%). This is an in-fixture result, not a general safety guarantee.
- W6’s d=12 exact oracles had 729, 512 and 378 viable states for 6A/6B/6C. The tested d=12 symmetry quotient matched 6C exactly. d=16 and d=24 results are quotient-only scaling runs without a global exact oracle; they are not parity qualifications.
- The first W7 profile’s 90% fixed point retained only 3 of 243 states, all zero-hazard phase states. It is preserved as a negative/vacuity finding, not as evidence of a usable policy.

### Support frontier — `a004`

An exact Fraction sweep over evidence scales `n={1,2,4,8,16,32}` found fixed-point sizes `{3,8,25,62,81,81}` of 243. Nonzero-hazard states admitted were `{0,5,22,59,78,78}`. Thus the first non-vacuous region appears at `n=2`; `n=4` expands it materially. The all-four-stressed start remains outside the 90% region at every scale because one shared vent cannot clear four simultaneous hazards. This is a useful support boundary in the toy model, not a recommended empirical threshold.

The `a004` canonical functional receipt was byte-identical across two runs: SHA-256 `d274f2732d86db919d4037263a300f9846ee6e192f67b3da24939535dd26ea8d`.

### Continuation-coordinate refinement — `a007`

- Exhaustively checked 2,016 positive-integer Beta posterior pairs with total concentration at most 64. The mean coordinate `M` generated 2,732 colliding posterior pairs. The exact predictive triplet `(p_now, p_after_success, p_after_failure)` had zero collisions in this finite domain.
- Minimal counterexample: Beta(1,1) and Beta(2,2) both have `M=1/2`, but two-success probabilities are `1/3` and `3/10`. At threshold `31/100`, they produce opposite decisions. Mean alone therefore is not continuation-sufficient in this model.
- Enumerated all 15 partitions of the four heterogeneous components. Two were exactly lumpable: the singleton partition and `[[0],[1,3],[2]]`. The coarsest valid occupancy quotient reduced 243 states to 162 (one-third fewer), with exact transition lumpability plus full value and fixed-point-membership parity. The one-block global hazard-count quotient was not lumpable.
- Read-only root-level sufficient statistics had 36 states versus 81 exact histories; item-level retraction broke that summary and required an exact per-item reversible delta or selective cold-H slice. This defines a precise history/provenance boundary for the proposed compact space.

The `a007` canonical receipt was byte-identical across two runs: SHA-256 `88dc1066677eba98792b1200654bcbd010ef58d975c78f5d2d3ef23c5a09fe78`.

### Independent exact oracle — `a008`

A separate implementation, with no imports from the experiment runners, independently recomputed the six-point support frontier and the four-component quotient. It confirmed the fixed-point counts `{3,8,25,62,81,81}`, checked 837 concrete transition comparisons for lumpability, and matched exact Bellman values and viability membership across all 243 concrete states. It also independently reproduces the `1/3` versus `3/10` mean-only counterexample. Its receipt is deterministic across two runs (SHA-256 `5f1ea9ceab83c7964baef75c4650ecb80649d4bf104bbb71a064996d8367e5fe`). This is an independent implementation check of the same declared synthetic model, not an independent empirical system or physical validation.

### Coupled continuation, cost/window quotients, and cold-H — `a009`

- Two histories with identical per-root Beta counts `(alpha,beta)=(2,2)` produce different shared-latent posteriors (`5/14` vs `9/14`) and different next-root predictions (`13/28` vs `15/28`). Retracting one observation gives `15/32`, exactly matching full cold-history replay, with zero residual and a viability membership flip at `1/2`.
- The coupled 486-state model remains lumpable at 324 states only while retaining the latent factor; it is `243 -> 162` within each latent stratum. All 1,674 checked member/action transitions matched. Forgetting the factor gives a counterexample.
- Survival viability remains exact under the 162-state quotient when only undo costs/windows change. Directed distances do not: an asymmetric example returns 14 instead of 5 at tick 0, and unreachable instead of 6 at tick 2. Refinement by transition profile, undo cost, and remaining window restores exact distance parity in 243 states. All 15 component partitions were enumerated; the coarsest signature-compatible grouping is `[[0],[1,3],[2]]` for symmetric labels and singletons for the asymmetric case.
- A sealed append-only file with 1,000 observations and 50 retraction records was exercised at 64 B, 256 B, 1 KiB, and 4 KiB payload chunk caps. Each layout had 1,000/1,000 exact causal-prefix decision matches against independent full replay. Router file-API reads were 8,525,360; 4,687,152; 4,151,952; and 4,852,208 bytes, respectively. Four tamper controls per layout were refused. The independent verifier recomputed all byte/hash counters and file digests.
- The new reconstitution rate was 423/1,000, not the previous modeled 57/1,000. The generated stream lies near the `1/2` decision boundary; interval margins remained ambiguous more often. This exposes a distribution dependence in the cold-read tradeoff.
- Functional receipts were byte-identical across two runs (SHA-256 `48c1ce0d17ace5cb11ab4167bd5bc793a2277d117fd86b9ba553cf2d29ac906d`); the independent oracle receipt also matched across runs (SHA-256 `99ef158202fdaa46bd5a25c01824b63e96b1924503ef411437e2c1d2ff83e918`). An initial verifier-only Windows handle-cleanup failure is preserved and superseded by the corrected passing tamper-control verifier.

These results support a coupled continuation coordinate and distinct viability/cost quotients in this finite model. Cold-H byte counts are unbuffered file API bytes; Windows OS caching may satisfy them. The test presealed the archive before replay and did not test concurrent append, crash recovery, or physical-device throughput. Envelope values were synthetic a009 fixtures, not a live cbwa handoff.

## Best candidate space from this enumeration

The best-supported candidate is a factored state, not a universal metric claim:

```text
(present base,
coupled latent-cluster posterior,
per-root predictive statistics conditional on that cluster,
transition-equivalence occupancy,
shared action-resource state,
separate viability and cost/window quotients,
reversible item index backed by immutable H)
```

For the conjugate toy, `(alpha,beta)` or its exact predictive triplet preserves future behavior; `M` alone does not. Under coupled factors, per-root marginals are not sufficient: the shared posterior or an equivalent cluster continuation class must also be retained. Hazard occupancy can be counted only within transition-equivalent classes. A distance-preserving quotient also retains cost and remaining-window labels. Cold `H` remains necessary to restore item-level retractability and audit lineage. The proposed schema still lacks evidence for high-dimensional latent state, physical asymmetric costs, external-observer disclosure, and concurrent durable updates.

## Next engineering boundary

The next bounded step is to implement only the a009 blueprint's first Odin organ: exact cluster-posterior continuation, separate viability and cost/window quotients, and append-only cold-H reconstitution. Keep `a007` read-only and bind real generation ancestry before any live handoff. Start with 1 KiB payload chunks for byte efficiency and retain 4 KiB as the competing measurement arm; a009's cached-run timings do not qualify a cold-storage default. The concrete schema candidate is in [`attempts/a009/MNEM-BC01-B-A009-ODIN-BLUEPRINT.md`](attempts/a009/MNEM-BC01-B-A009-ODIN-BLUEPRINT.md).

## Artifacts

- `attempts/a001/`: unchanged pasted v2 and failing execution log.
- `attempts/a002/`: first corrected runner and preserved W7 harness failure.
- `attempts/a003/`: successful corrected W5A/W5B/W6/W7 run, including W7’s vacuous-set negative result.
- `attempts/a004/`: support frontier runner, receipt, deterministic double-run check, and timing sidecar.
- `attempts/a005/`: preserved coordinate-audit dictionary bug.
- `attempts/a006/`: preserved successful intermediate whose output identity still said A005; excluded from result claims.
- `attempts/a007/`: correctly identified coordinate-refinement runner, receipt, and deterministic double-run check.
- `attempts/a008/`: clean-room exact oracle for the support frontier, transition lumpability, quotient value parity, and mean-only counterexample.
- `attempts/a009/`: coupled latent-factor and cost/window quotient tests, four chunked cold-H files per formal run, independent raw-file/exact oracle, deterministic receipts, timings, preserved verifier failure, results, and Odin blueprint candidate.

See `MNEM-BC01-EXPLORATION-MANIFEST.json` for client-computed artifact sizes and SHA-256 hashes. No claims here supersede or recreate an unavailable historical artifact.

## ORRÆNIX Workbench R02

All nine attempts have proposed, `HOLD`, metadata-only Library registrations, including failed and partial attempts. Each Notebook source was read back at its exact payload length; local SHA-256 matched its current payload digest. Every returned Library run and artifact record was checked for current revision, commit ID, and SHA-256; all matched and all registrations returned `verified: true`.

Notebook IDs follow `research-run-mnemosyne-bc01-space-exploration-a001` through `...-a009`. The A006 Notebook note was republished as a new revision after its first parallel publication returned a digest inconsistent with the local payload; the sequential versioned revision matched and is the one registered. Library records remain proposed evidence and do not authorize implementation or qualify the science.

A008 Library run key: `research:run:mnemosyne-bc01-space-exploration-v01:mnemosyne-bc01-a008:690a87ba4df6a275281b` (`c-lib-690a87ba4df6a275281b68ead1ca7af4abbaa68699c4c77d7c7ae5dab98183e1`, `verified: true`, `HOLD`). Its run and artifact records both passed current-revision, commit, and digest readback checks.

A009 Notebook: `research-run-mnemosyne-bc01-space-exploration-a009`, revision `r-orraenix-db125fd57acdb3551038c8a0672b6959e58ea1cfd878e6c5732e386dadd5f25e`, payload 3,546 bytes, SHA-256 `ec59a158d92c5c030fccce78853406b9791232037954c8f8adabcbe1566a117c` (exact local readback matched). Library run: `research:run:mnemosyne-bc01-space-exploration-v01:mnemosyne-bc01-a009:03ef537931de96b613a0`, commit `c-lib-03ef537931de96b613a0657bac5802089ae075de52125895a0e98f9815fa6e3a`, run digest `7c1ff5ff36b6855bb4a0c08b4440d513a8dc563353892f5b038477517560c825`, `verified: true`, proposed/`HOLD`. The linked artifact record `research:artifact:03ef537931de96b613a0657bac5802089ae075de52125895a0e98f9815fa6e3a-1` was also current at the returned revision and commit with digest `006f3897d180d7cde76ab2b4484dfd34ecf037bca2b55ab1f2322e31691fb929`.
