# PULSE-POST-N9-CORRESPONDENCE-V01

Campaign: `LEXICON-CHRYSALIS-PULSE-V01` · Work package: PU-02 · Date: 2026-12-05
Question: do the campaign's baseline measurements and instrument controls agree with the post-N9 behaviour that the V02 closeout pinned?

## 1. What N9 pinned

N9 repaired rollback for failed calls. The behaviour the campaign relies on:

1. A rebuild that fails leaves the base FST and the mutation buffer as they were before the call (`core.rs`, `rebuild_if_due` `Err` arm; `rebuild` writes its result only after every fallible step).
2. A single mutation that fails its rebuild is undone (`mutate`, `Err` arm calls `buffer.undo`).
3. A rebuild that fails leaves `rebuild_overdue` set, so later writes retry it and fail until one succeeds. Reads are unaffected. This is fail-closed for writes.
4. `failed_rebuilds` counts each failed rebuild.

N1, pinned separately, fixes bulk-finish semantics per call. The campaign does not exercise bulk calls, so N1 is outside this correspondence.

## 2. Correspondence

| N9 behaviour | Where the campaign checks it | Result |
|---|---|---|
| Failed rebuild leaves base and buffer unchanged | control `C-FAIL-1`: the first injected failure leaves length 9,999 and the victim key absent | pass |
| Later write also fails while overdue (fail-closed) | control `C-FAIL-2`: second write fails, length still 9,999 | pass |
| Recovery on a successful retry | control `C-FAIL-RECOVER`: third write succeeds; counters show 3 attempts, 2 failures, 1 rebuild | pass |
| Failed rebuilds are counted | same control: `failed_rebuilds == 2`, and `rebuild_attempts == num_rebuilds + failed_rebuilds` (checked by `counters_consistent`) | pass |
| No failures in normal operation | baseline: 0 failed rebuilds, 0 overdue triggers in 36 verify cells | pass |

## 3. What is not shown

- **The baseline does not exercise the N9 path.** No baseline cell injects a failure, so the baseline numbers show that the repaired code is not perturbing normal operation. They do not show recovery.
- **Failure injection is single-threaded and thread-local.** The controls inject failures on the calling thread only. Concurrent writers are not measured.
- **Failure during a bulk call is not tested here.** It is the N1 surface. A campaign-level test would need a bulk workload, which the directive's scope does not add.

## 4. Source identity

The N9 candidate source manifest (`experiments/chrysalis-v02-20261205/receipts/v02-n9-arena-fix-source-manifest.sha256.txt`) is verified against the starting commit's blobs in `PULSE-PROTECTED-SOURCE-RECEIPT-V01.json`: 22 of 23 entries match, and the one mismatch is a line-ending difference in an unchanged test file. The campaign's working-tree changes are confined to the instrumented files, which are reported there. Under the production build (feature off), the instrumented files compile to the same behaviour as the starting commit, as recorded in `PULSE-TRIGGER-SEMANTICS-V01.md` section 7.

## 5. Conclusion

Within the campaign's scope, the post-N9 behaviour holds on the instrument: the controls reproduce the rollback, fail-closed and recovery sequence, and the baseline shows no spurious failures. The bulk and concurrent surfaces remain outside the campaign and are recorded as residuals in PU-06.
