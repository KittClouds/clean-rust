# xbar-law-a002: inspection and cleanup

Review: the author's own (AI). No human and no second agent has looked.

## Inspected before building

- All of a001's library, gates, tests, checker, attack and build script. a001 was rebuilt in a scratch folder first and gave
  byte-identical results. Its files still match its own manifest; the build checks this.
- Cause of the 394 wrong answers: `holdout_diff_upgrade_ok` needs six differing observations in half B, whatever is saved there.

## Changed

- `worth_the_price` is a second way for a dearer composition to replace a cheaper one. The old way stays: without it, 42
  instead of 17 of 57,600 exploration cases were spoiled.
- The search stops early only when both halves are within the tolerance. On its own this changed no exploration case.
- The receipt chain starts from its own seed. `trials/versus.odin` compares both versions on the same draws.

Nothing else in the library differs from a001. No code was left unused by the change.

## How the threshold was chosen

Tried 2, 4, 6, 8, 12, 16 and 24 on seeds 20000 to 22001. More than 6 repairs less; 2 made single laws worse than in a001; 4 repaired
more and spoiled 32 instead of 17 of 57,600. Six was fixed before the gate draws and before seeds 31 to 34 were run with this version.
The a001 gate results were known, so the gate draws are not fresh evidence; seeds 31 to 34 are.

## Attempts to break it

- Strangers: targets using a law the bank does not hold. An easier rule could have fitted nonsense there. It did not; see `README.md`.
- 32, 64 and 256 observations, after the rule was fixed. No size got worse. At 32 and 64 the pass mark "99 in 100 right without
  noise" is not met, by either version, because too few observations speak to let anything in first.
- Twelve new planted faults for the changed rule. One was missed at first: nothing needed the old way of being let in. A test
  with wild values in half A was added, and it is caught.
- Test a001 had for the defect (`the_truth_or_six_differences`) was replaced by its opposite, `exact_without_noise`.

## Unresolved

- The limits in `README.md`. The noise is a reconstruction of the crucible's, and only one size (128) is gated and timed.
- Departures from the specification are those of a001, plus the changed upgrade rule, which the specification had fixed.
- Budget: the work the specification asks for fits (about 58 CPU seconds). With the attacks, the comparison with a001 and 64
  planted faults the whole script takes about 490 CPU seconds, over the 300 the specification allows. It stays under 600 s of wall time.
- The first sealing run found the host busy (70 to 85 % load), so its timing did not count. The last run
  passed the quiet check on its second try. After it, only the timing sentences here and in `README.md` were corrected, and the
  manifest was written again.
- `crossbar` and `attn-law-a001` were not touched, but are not checked by the build.

Removed: the trial thresholds in the source, and the copies made for exploration and planted faults.
