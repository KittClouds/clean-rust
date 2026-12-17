# Closeout clarification

The statement that only one scale was measured in the timing discussion refers to clean query timing and exact correspondence. Economics were measured at 100K and 250K; the latter was not independently stream-qualified. No execution crossover across scales can be inferred.

The continuation charged 4,965.3772393 seconds plus 261.5293358 inherited seconds. Four continuation write measurements are unknown, including the reconciled interruption, in addition to 21 inherited unknowns. The 4 GiB owner commit ceiling is distinct from the narrower 1.5 GiB job cap. Disk/output high-water snapshots are non-atomic, not cumulative write measurements.

The 250K observation is economics-only. No 500K–3M rung was executed. A bounded independent stream verifier and new resource admission are prerequisites for a qualified continuation; the passport is not execution authorization.
