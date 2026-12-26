# Inspection and cleanup, act-law-a002

One AI (Claude, Opus 5.6 in Claude Code) built and reviewed this. No human and no second reviewer.

## Inspected first

- a001's sources and its open item "pairwise or restarted refitting was not tried".
- 26 failures among 120 newly drawn pairs. In nearly all, the first law was found with the wrong slope, bias or threshold
  because of the second. In two, no first law passed the gate at all, so trying several gate-passing firsts could not help.
- Restarts from the best few whole-data laws were tried first and solved almost nothing extra (54 of 60 pairs against 53).
  Fitting where the other law is silent solved 59 of 60. Plain restarts were dropped.

## Found and repaired

1. The search recomputes the residual from the observations. That would have silently repaired a residual that was already
   wrong and hidden it from the conservation check. It is now refused, with a test.
2. The first version let noise buy laws: one more law always fits a little better. Laws now have to pay a price.
3. My test of a bent pair used observations on which a001 succeeds, so it tested nothing. It now uses ones where it fails.
4. My ramp attack measured the distance from zero, not from the ramp, and made a fair approximation look like damage.
5. A trial with four laws crashed: a world holds three. It was dropped, and the limit is in the README.
6. An unused option of the search and an unused return value were removed.
7. The first two sealing builds passed every gate and then stopped at the attacks, through faults in my tooling: a trial that
   did not compile under the strict flags, and an empty argument list in the build script. Both are registered as failed.

## Checked

- Settings were chosen on seeds 77, 78, 91–93, 178, 191, 192 and 278. The source was then fixed and hashed before the
  original 400 cases and 400 fresh ones were run, each once. The "one at a time" column gives a001's 161 and 86 again.
- The one-at-a-time search against the sealed a001: same laws, same order, same residual, 160 of 160.
- The search receives observations only. The hidden laws are compared afterwards, by the program and by the Python checker.
- The checker recomputes every drawn case of the new gate with its own evaluator: conservation, the gate for each kept
  law, and the difference on all 16,384 inputs.
- 61 planted faults, 18 of them new. The first run missed four and two did not compile: nothing showed that the search for
  a second law, the pass that keeps one law, or two acceptance checks were needed. Tests were added, on cases found by
  taking each step out over 80 drawn triples. All steps earn their place, but not equally: 76 of 80 solved with all, 74
  without the second search, 71 without the keep-one pass, 75 without the parity scopes.

## Removed

- a001's `attack`, `control` and `sweep` trials, which measure parts that did not change. They are in `../act_law`.
- Two scratch programs (failure list, comparison of strategies).

## Not settled

- One noisy pair in 60 went from exact to wrong. This was seen after the source was fixed and was not tuned away.
- 1 to 13 of 200 noise-free cases still fail.
- 0.5 s per bent pair, several seconds with noise.
- What is said under "Not settled" in a001 about the holdout half, the screening claims and the build budget still holds.
