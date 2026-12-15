# ATLAS-00 status V03

**Stage result: NOT PASSED.** The 100K bridge is **not admitted**. No scaled experiment has run.
Scope of this note: supervisor v2 defect repairs, requalification, source-tree identity manifest.
Synthetic evidence only; nothing here is a scientific result.

## Completed in V03

| Item | Result | Evidence |
|---|---|---|
| Supervisor v1 preserved | archived unchanged, sha256 `a863270a…aa` (matches registered v1 hash) | `scripts/archive/atlas_supervisor_v1.py` |
| Supervisor v2 | sha256 `0dea96db…2692f` | `scripts/atlas_supervisor.py` |
| Defect 1: nested accounting roots | roots canonicalised; identical roots deduplicated; nested roots refused (exit 4); ledger may not lie inside an accounting root | controls T11a–c, T15 |
| Defect 2: write-then-delete between samples | separate job-wide write counter (Job Object class 8) enforced as an optional per-invocation limit; retained output remains a sampled safeguard | controls T12a–c |
| Defect 3: crash without ledger entry | `invocation_start` fsynced before launch; orphans reconciled and charged (upper-bound wall time, write unknown); lock file serialises supervisors | controls T13a–c, T14, T16, T17 |
| Requalification of the original 12 | T1–T10 (T8 as a/b/c) re-run under v2 | `qualification/qualify_atlas_supervisor_v2.py` |
| Synthetic supervisor qualification | **25/25 pass** | `receipts/ATLAS-00-SUPERVISOR-QUALIFICATION-V02.json` (harness sha256 `46ee13ab…cb592`) |
| Source-tree identity manifest | deterministic ATLAS-TREE-V1 digest `a5a746be…6cd34`, 64 files, 1,368,814 bytes, no `target/` present | `receipts/ATLAS-SOURCE-TREE-MANIFEST-V01.json` |
| Predecessor comparison | see below | `receipts/ATLAS-SOURCE-TREE-PREDECESSOR-COMPARE-V01.json` |

### Predecessor comparison (per file, not digest-only)

- `source-convergence-common` (recorded `b7011582…`) and `source-ct1-candidate` have **identical tree digests**, so the b7011582 label denotes this byte-copy. Their differences from the ATLAS source are: `Cargo.toml`, `src/direct_runtime.rs`, `src/pipeline.rs` changed; `src/bin/cv_allocator_controls.rs`, `src/bin/cv_cost_observatory.rs`, `src/bin/cv_native_timing.rs` present only in the ATLAS source.
- `source-cv03-rescue-v01` differs from the ATLAS source in the same three files and contains `src/bin/cv_rescue_observatory.rs`, `src/cv_rescue.rs` only.
- The recorded constant 5040e206… (`source-convergence`) is preserved as unresolved. The new digest `a5a746be…` **identifies the current ATLAS source; it is not evidence that 5040e206… was right or wrong.**

## Corrections made during V03 (disclosed)

The qualification was run three times before the final 25/25 pass. Two failures were harness errors, and I corrected the harness, not the supervisor:

1. **T13c** used a 1 MiB output ceiling after a killed child had left about 2.6 MB retained. The reconciled charge was correct and admission was refused on the output ceiling. Fixed by using a 1 GiB ceiling for post-crash runs.
2. **T12b** asserted retained output < 8 MiB at the moment the write-transfer limit fired. The job was stopped while the 20 MiB file still existed, so the retained sample was legitimate. The assertion was removed; the check now tests the stop reason and the monotonic write counter.

Both corrections were made before the final run, and the receipt is from that run. The harness changes are visible in the file history.

## Limitations that remain (do not overclaim)

- **Retained output ceiling is a sampled safeguard.** It is sampled every 1.0 s. A file written and deleted between samples is invisible to it (T12c demonstrates this). Faster polling does not remove the limitation.
- **Job write counter is job-wide.** It includes build artifacts and any write outside the output root, so it bounds diagnostic writes from above and does not measure them. The optional `--write-transfer-limit` is per invocation and disabled by default.
- **Reconciled invocations are charged upper bounds.** Wall time runs from the start receipt to reconciliation, and write volume is recorded as unknown. A long gap between crash and restart is charged in full.
- **Stale lock needs an operator.** After a supervisor is killed, the lock file blocks admission until a person confirms no supervisor is live and removes it (T13b). A torn ledger line is refused, not repaired (T16).
- **Supervisor v2 is not independently reviewed.** The owner requires an independent review before scaled admission. This session has **not** performed one. The receipt states it as pending.
- **Synthetic qualification is scoped.** 25/25 establishes synthetic supervisor behaviour only. It does not qualify the complete native pipeline.

## Not done in V03 (remaining ATLAS-00 work)

1. **Independent review** of supervisor v2 by a reviewer with fresh context. Pending.
2. **External-identity and channel-boundary exactness tests** in an ATLAS source copy. Not started; the frozen `source-convergence` tree was not modified.
3. **CV0 (`idx_p2`) and CV3 (`ct1_ef,idx_p2_alchemist`) feature-set runs under v2**, through the bound-run gate. Not started.
4. **Independent logical reference comparison** of native posting and occurrence enumeration, and resolution of the P2-header schema question. Not started.
5. **Library registration** of the V03 artifacts. Pending; see the run record for its status.
6. **Host reconfirmation** (memory and commit) before any bridge run. Not performed.

## Owner-level items (unchanged)

- The `idx_p2_quicksilver` compile defect in `direct_runtime.rs` is inherited and **not repaired** during ATLAS.
- The default build route fails; CV arms use `--no-default-features` with explicit feature sets.
- Higher resource tiers (8 GiB, 12 GiB) require explicit owner approval.

## Bridge decision

**Not admitted.** Admission requires, at minimum: the independent review of supervisor v2 (item 1), the exactness tests (item 2), the CV0/CV3 runs under v2 (item 3), the independent logical comparison (item 4), and a host reconfirmation (item 6). None of these is complete.
