# Adaptive continuity and pending feedback (AE-03F)
Covers the commissioned ADAPTIVE-CONTINUITY-REPORT and PENDING-FEEDBACK-INTEGRITY-REPORT.
Receipts: `manifests/COLD-RESTORATION-RECEIPTS.json`, `f_gru_restore_summary.json`.

## Three clocks
External experience (observations offered), developmental generation (evidence actually applied), internal computation. Only the first two are stored. Internal computation adds no evidence: planning reads the belief and never writes it.

## Method
Change-point learner with capture dedup. Killed after step 20 and restored in a **new process**; 120 tasks; three stream conditions; feedback delays 0, 1, 2, 4, 8 with real pending outcomes.

- CR0 uninterrupted · CR1 execution state (point estimate) · CR2 execution + belief + captures + clocks · CR3 = CR2 + pending queue.
- Named controls: reset, corrupted belief, stale belief.

## Results
| Arm | trajectory mismatches against CR0 (change condition, D=0 → 8) |
|---|---|
| CR3 | 0 at every delay and condition; belief bit-equal |
| CR2 | 0, 25, 42, 60, 70 — loses exactly the pending outcomes |
| CR1 | 46–62 |
| reset / corrupted | ~200–290 (up to 590 under replay) |

**Final accuracy is the same for every arm** (0.979–1.0): twenty further observations repair almost any damage. Comparing final answers alone would have reported all arms equivalent. Retained competence and future learning behaviour are different properties.

Learned edge GRU (3 seeds): the complete hidden state restores with 0 of 2,400 mismatched steps and zero numerical difference; zeroed hidden state mismatches on 271–339.

## Integrity
16/16 refused: header, tag, each of six sections flipped, truncation (two), appended byte, wrong key, and — validly signed — wrong generation, dropped pending queue, shortened queue, unknown pending entry. An implementation that skips authentication is caught by the verifier.

The signed body covers every stored section (1.9 KB). The key is a per-run test key; key custody is not addressed.

## Duplicates
Replaying five old captures after restore: CR3 belief unchanged; CR1 (no capture set) moves.

## Retraction
Dividing out one observation's likelihood is exact only without a change model (TV 3e-17). With hazard 0.025 it is badly wrong: mean TV 0.43, maximum 0.98, mode differs in 28/120. **Exact retraction under a change model needs the observation history**, which therefore belongs in developmental state if retraction is a requirement.

## Not done
No irreversible consolidation. No multi-writer or concurrent restore. Authorized revision is modelled only as a reset flag.
