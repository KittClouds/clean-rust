# AD-DF-03 fresh stage: halted before launch (2026-12-16)

Status: **halted at pre-launch verification. No fresh seed was generated and no fresh receipt exists.** Proposed evidence, AI-only review.
`faa16d7a` is unaltered.

## Authorization
Owner GO for one frozen run from `faa16d7a`, with read-only pre-launch checks and "if anything fails verification, halt before
generating any fresh seed".

## What passed
- `PREDICTIONS-FROZEN-AD3.md` `bed41781...`, `MANIFEST-AD3-FREEZE.sha256` `a0907e35...`, `RUNBOOK-AD3-FRESH.ps1` `2e0ca5ce...`; all
  35 manifest entries match the working tree (34 equal the committed blob, 1 the checkout-filtered blob).
- Exposed dry run re-executed: identical to `receipts3/prediction-dryrun-exposed.json` (16 of 16).
- Exposed contrast re-executed: identical except timing fields, so the 150,000-try cap does not bind there.

## What failed
1. **`sidecar/ad3/rename_control.py` crashes on its second seed** (`TypeError: dict + int`). `b` holds the stage seed base and is
   reassigned to an arm result inside the loop. The defect entered with the post-exposure stage/seed parametrisation, which was made
   after `rename-control-exposed-a001.json` was produced and was never re-run. The frozen script cannot produce any receipt with more
   than one seed. Runbook step 2 (10 fresh seeds) would have consumed a fresh seed and written nothing; PowerShell does not stop on a
   native exit code, so steps 3-5 would have run and consumed their fresh seeds; step 6 would then have failed on the missing receipt
   (F2 unscorable). Log: `receipts3/prelaunch-a001/rename-control-rerun-crash.log`.
2. **`receipts3/local-comparator-validation-a001.json` carries stale cost counters** (`local_sig_nodes` 13,742 recorded, 266,092 now;
   `verify_nodes` 685 recorded, 94,450 now). It predates the change that charges counters per query independently of the cache. All
   other non-timing fields are identical.

## Errata to the freeze documentation and records (the originals are not edited)
- The support control ran over **5 ambient atoms** (maximum tree size 10), as its receipt states. The Library summary of
  `ad3-support-control-a001` says four atoms; that is wrong.
- Contract section 10 says acquired state is preserved "in the learner snapshots". `screen3.py` writes no learner snapshot: it keeps
  snapshot summaries (counts, counters, digest) and writes its receipt only at the end. `profile3.py` deletes its snapshots. An
  interrupted screen would leave only the per-history log lines.
- The 300 s and 2 GB limits are scored afterwards (F15), not enforced by the code.
- The manifest omits `sidecar/ad/*.py`, which the run loads. Those files are unchanged since `faa16d7a`.

## Proposed amendment (not applied; needs owner approval)
1. Rename the inner variable in `rename_control.py`.
2. Regenerate the exposed validation and rename-control receipts as a002.
3. Rehearse every runbook command shape on exposed seeds, into scratch, before re-freezing.
4. Re-freeze as a002 with `sidecar/ad/*.py` in the manifest. F1-F16, margins, replication and fresh seed bases stay unchanged: no
   fresh seed has been touched.
5. Owner choice: also have `screen3.py` persist learner snapshots, or keep the code as is and withdraw the section 10 claim.
