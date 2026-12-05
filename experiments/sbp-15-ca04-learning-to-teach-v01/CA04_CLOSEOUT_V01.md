# FIREFLY XVII · CA-4 Research Closeout (`sbp-15-ca04-learning-to-teach-v01`)

**Campaign:** `sbp-15-ca04-learning-to-teach-v01` | **Qualification:** `HOLD` | **Review:** `ai_only`

## Answers to the 10 Mandatory Closeout Questions

1. **What did the teacher actually acquire?**  
   The teacher acquired the recipient's normalized linear-response signature matrix `G_hat` (`g_i = P e_i / (e_i^T P e_i)` for canonical actions, and scaled symmetric `P_hat_scaled` / eigenframe `Q_hat` only under expanded mixed calibration), serialized alongside compatible action-domain/context metadata and validation thresholds inside `ca04_teaching_artifact_v1`.
2. **What information made that acquisition possible?**  
   Strictly lawful public interactions: zero-mean calibration state resets, public training examples `(x, y)` (specifically `f(e_i)=1` or mixed pairs `f((e_0+e_j)/sqrt(2))=1`), and noisy/noiseless public scalar predictions `x_j^T w`, plus trajectory-level public read residuals in Phase P4 and target labels `(x, theta_k)` when lawful conditional planning (`T5`) was authorized. Zero access to recipient `P`, internal weights `w`, or hidden modes `d` occurred (`G2 = PASS`).
3. **What did the acquired capability enable?**  
   On ill-conditioned noncommuting sequential learners (`kappa=30`), acquired signatures enabled both unconditional permutation selection (`T4`: `47.03%` MSE reduction vs fixed `T0`) and label-conditioned planning (`T5`: `44.38%` reduction vs strong cold label-aware `T2`), as well as equation-equivalent experience frame preparation (`P3`: `97.30%` reduction) across fresh independent future targets.
4. **How independently could it execute?**  
   Completely independently of the calibrating teacher: serialized `TeachingArtifact` JSON executed inside isolated `AdmittedTeachingExecutor` runtimes and OS `--ipc-worker` subprocesses (`6/6`) with original teacher state destroyed (`0.0` decision parity diff).
5. **Where did its competence cease to be valid?**  
   Competence disappeared across four sharp boundaries observed empirically: **(i)** isotropic recipients (`kappa=1`: zero gain), **(ii)** batch linear solving (`T10`: `0.0` order effect), **(iii)** canonical action-space blindness to diagonal anisotropy (`diag(1,1,1,1)` vs `diag(1,3,10,30)` indistinguishable under `{e_i}`), and **(iv)** unfamiliar recipients, abrupt unrefreshed developmental shifts, or corrupted/mismatched domains (where safety relied on explicit probe invalidation/deferral rather than blind reuse).
6. **Did teaching preserve existing responsibilities?**  
   Yes, strictly within the constrained `P_perp = P - P C^T (C P C^T)^-1 C P` mechanism: all `60` 4D multi-obligation trials preserved `C w = b` (`<= 1e-12`), reproduced exact witness `(0, 1)` vs unrestricted `(1, 1)`, deferred zero-direction contradictions cleanly without silent corruption unless explicit `auth_revision=True` was provided, and retained prior admitted `TeachingArtifact`s intact (`G8 = PASS`).
7. **Did reciprocal acquisition genuinely enable further acquisition?**  
   `P6-A` established mutual acquired teaching (`A->B` `47.72%`, `B->A` `45.48%`). In `P6-B` (`90` matched collectives), `A`'s acquired teaching substantially improved `B`'s Task-1 MSE (`0.9714` vs `2.4635` `R1`, `2.1532` `R3`, `4.1456` `R7`) and reduced `B`'s Stage-2 `G_A` calibration MSE (`0.0331` vs `0.0475` `R1`, `0.0749` `R7`), yielding significant `B->A` target-MSE reduction over `R3_sham` (`+0.1273`, `CI95 [+0.0165, +0.2426]`), while downstream target-MSE reductions over `R1` (`+0.0237`, `CI95 [-0.0989, +0.1507]`) and `R7` (`+0.0521`, `CI95 [-0.0575, +0.1590]`) remained within sampling noise; **moreover**, independent `R5` (`1.4460`) and direct transfer `R6` (`1.3842`) exceeded `R2` (`1.5428`), proving enablement acts through acquired state competence/freed budget rather than exclusive provenance. Note also that frozen gate `G7` recorded `false` solely on its chained check `R2 < R1 < R3` (`2.4635 > 2.1532` between two uninformed baselines), preserved verbatim without post-EVAL modification.
8. **Did the capability earn its complete costs?**  
   Context-dependently: when amortizing over static ill-conditioned regimes (`Regime A`: `N* = 16`, `Regime B`: `N* = 32`), cumulative MSE reduction exceeded complete 12-component calibration/reset/serialization/maintenance costs. Under isotropic (`kappa=1`), noisy, or rapidly scrambling developmental drift (`neg_econ_rapid`), teaching never broke even (`N* = None`).
9. **Which ordinary mechanisms explain or reproduce the findings?**  
   **(a)** `T3` ordinary public-response linear system identification + 24-perm planner is mathematically identical to `T4` (`diff = 0.00e+00`). **(b)** `P3` frame prep is ordinary input-covariance whitening/diagonalization in the expanded action space; batch least squares `T10` eliminates order sensitivity completely (`0.0` error). **(c)** `P7.1` `P_perp` is standard linearly constrained Newton/orthogonal-projection updating.
10. **What remains unresolved?**  
    Optimal adaptive calibration experimental design in `d >> 4` where full `d!` permutation enumeration is intractable; unknown non-linear / non-quadratic learner geometries where finite-step normalized dynamics have no closed-form step matrix; and multi-agent co-evolution beyond pairwise two-participant collectives.

## Telemetry Summary
- Wall time: `49.231`s | CPU time: `45.188`s | Peak Tree RSS: `53.5` MiB | Min Host Free: `8.842` GiB
