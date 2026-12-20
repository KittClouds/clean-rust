# GF07 · attempts

Every attempt keeps its own identity and output. Nothing was overwritten to make a later run look clean.

| attempt | status | what happened | evidence |
|---|---|---|---|
| a001 development | succeeded | S0 reconciliation; S2-1 census; S2-2 portfolio; S2-3 First Breath and scopes; S2-4 typed and real tasks; S2-5 persistence (development seeds) | `results/s0`, `results/s2`, `results/s3`, `results/s4`, `results/s5` |
| a002 First Breath bound | failed | first audit: 2 of 40,320 row checks outside the interval, both a query's own span with s = 1.00000004; FOX live-payload scores matched on 46,613 of 63,728 rows because normalised vectors were encoded instead of the raw admitted vectors | `results/attempts/s3-fb-quick-a001-bound-violation.json` |
| a003 motion slack | failed | query-motion reuse used a 4e-8 angle slack; a test found a floor violation; computed angles of non-unit f32 vectors are not a metric | `results/attempts/motion-slack-a003.txt` |
| a004 planner probe | superseded | first planner: map-based probe and an a-priori 25 % cap; median regret 1.14, max 3.23 on the quick set; replaced by a vector probe and a cap chosen on development cells | `results/s2/search-quick-planner.json` |
| a005 companion replay | succeeded | Search Study II companion archive (hash verified) replayed in a separate folder: work counters and controls identical; U differs by at most 7 ulp in 27 of 320 rows | `results/s0/companion-replay/` |
| a006 confirmation | succeeded | criteria K1–K7 frozen before the run, fresh seeds | `docs/CONFIRMATION-CONTRACT.md`, `receipts/CONFIRMATION-FREEZE.json`, `results/confirm/` |
| a007 reproduction | succeeded | clean rebuild and rerun of the quick sets | `results/reproduction.json` |
| a008 motion follow-up | succeeded (post-hoc) | after confirmation: move-kind counts and zero slack for an unchanged query; no real move kept the certificate except 47 of 5,713 semantic moves; the confirmation's motion reuses were all null moves | `results/posthoc/motion-a008.json`, `native/frozen-confirmation/` |
| a009 closeout | — | preservation and closeout (not an experiment) | `docs/REPORT.md`, manifests, receipts |
