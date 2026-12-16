# AD-DF-03 · freeze a002 (amendment to the a001 contract)

Owner approval 2026-12-16: "Amend and re-freeze", stopping before any fresh seed. **The fresh stage has not been run and no fresh seed
has been generated.** Proposed local development evidence, AI-only review. Local commits only; Environment C withheld.

`PREDICTIONS-FROZEN-AD3.md` (a001, sha256 `bed41781...`, commit `faa16d7a`) is kept unedited. It still governs the question, scoring,
comparator, populations, arms, decision criterion and the prediction ledger. Where this file differs, this file governs.

## 1. Unchanged
- Predictions F1-F16, their thresholds, δ_main = 0.05 and δ_res = 0.25. `analysis3/check_predictions3.py` and `analysis3/aggregate.py`
  are byte-identical to a001.
- Replication: 20 histories per (ambient 4/10/12 × natural/gap-rich), 20 contrast seeds per vocabulary, 10 renaming seeds, 5 resume
  seeds per vocabulary, horizon 480.
- Fresh seed bases 5100, 5400, 5800, 5900. The calibration seed 5000 was already in the a001 runbook but missing from its seed ledger and
  from the owner GO's list; it is now listed (`receipts3/seed-ledger-a002.json`, no same-role collision).

## 2. Why a001 could not run
Pre-launch verification under the owner GO failed (`GR05-AD-DF-03-PRELAUNCH-HALT.md`): `rename_control.py` crashed on its second seed,
and the committed local-comparator validation receipt had stale cost counters.

## 3. Changes
1. `sidecar/ad3/rename_control.py`: the inner variable that overwrote the seed base is renamed.
2. `sidecar/ad3/screen3.py`: resumable learner snapshots for the experience learner at 30/60/120/240/480 and final states of the offline,
   diagnostic and gap-without-learned learners, in `<receipt>.snapshots/` (local; not committed). a001 took snapshots only at 120 and
   480, against its own section 5. The arms still use 120 and 480.
3. `screen3.py` and `contrast3.py` (contrast also saves K_A, K_B, K_O): each finished history or seed is appended and synced to
   `<receipt>.partial.jsonl`; both refuse to overwrite an earlier attempt.
4. `sidecar/ad3/run3.py`: the append helper.
5. `RUNBOOK-AD3-FRESH.ps1`: requires `-Fresh` or `-Rehearse <folder>`; stops at the first failing step (a001 would have continued past a
   failed Python step); refuses to overwrite receipts.
6. `analysis3/seed_ledger.py`: calibration seeds, 10-atom exposed contrast, exposed resume seeds.
7. Exposed receipts regenerated: `local-comparator-validation-exposed-a002.json`, `rename-control-exposed-a002.json`. a001 receipts kept.
8. The manifest now includes `sidecar/ad/*.py`, which the run loads.

## 4. Verification before this freeze (exposed seeds only)
- The whole runbook ran in `-Rehearse` mode, all six steps, exit 0 (`receipts3/rehearsal-a002/`): 2 histories per screen group and 2
  contrast seeds per vocabulary.
- The 12 rehearsal histories are identical to the a001 exposed receipts in every non-timing field.
- 132 screen snapshot files load; all 60 experience snapshots resume to 480 with the same digest, laws, gaps and counters.
- The runbook refused: no switch, both switches, and a repeat into a used folder.
- Exposed dry run with a002 receipts: 16 of 16 (`receipts3/prediction-dryrun-exposed-a002.json`).
- The rehearsal's own check scored 15 of 16: F11 failed because a 95 % t interval on 2 seeds is very wide (t = 12.7). Thresholds are not
  changed.
- **Not rehearsed:** full scale (120 histories, 60 contrast seeds, 10 renaming seeds).

## 5. New exposure
The history-exchange contrast had not been exposed at 10 atoms. The rehearsal ran it on 2 seeds: D = 2.10 and 2.43, against generic
offline -0.67 and +0.33. F11 covers 10 atoms; its thresholds were set before this and are unchanged.

## 6. Limits, interruption and record corrections
- 300 s per history and 2 GB are scored afterwards (F15), not enforced. The 3 h total is enforced by the launcher's process timeout.
- A killed or failed run leaves the partial rows, snapshots and log. There is no automatic resume of the screen: it is reported censored.
- The support control ran over 5 ambient atoms (maximum tree size 10).
- a001 section 10's claim about learner snapshots becomes true for the screen and contrast only from a002.
- AD-DF-02's exposed stage used history seeds 9100-9130 (families abs, dist, dem, mixed). AD-DF-03 fresh 4-atom natural histories use
  integers 9100-9119 with a different family rotation, so no generator-and-seed pair repeats.

## 7. Projected fresh runtime
From the rehearsal: screen ≈ 26 min, contrast ≈ 17 min, controls ≈ 3 min; **about 45 min**, allowing up to the a001 figure of 85 min on a
loaded machine. Peak RSS 354 MB; snapshots ≈ 50 MB on disk.

## 8. To run (needs a new owner GO naming the a002 commit)
`& .\RUNBOOK-AD3-FRESH.ps1 -Fresh`
