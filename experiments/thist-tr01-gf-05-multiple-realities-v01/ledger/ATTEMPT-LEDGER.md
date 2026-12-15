# GF05 attempt, failure and repair ledger

Append only. Dates are 2026-12-13.

| id | what happened | what was done | effect on claims |
|---|---|---|---|
| A01 | The GO's reference archives `thist_r04_reference.zip` and `thist_r04_pass_ii.zip` were not found on this machine. | Every fixture was reconstructed with this campaign's own seeds. | Nothing here is a replay of the scientist's runs. |
| A02 | A recursive file search over the USB drive ran for more than ten minutes. | Stopped; record recovery was rerun alone with bounded searches. | None. |
| A03 | Build failures: borrow errors in the recogniser; the vendored legacy error type needed `bincode`; a type-name clash (`Atlas`) and a wrong field type in the first control file. | Fixed; the chain atlas type is now `SourceMaps`. | None: no measurements came from failing builds. |
| A04 | The first membership design copied a whole reality on any change. | Split into shared structure and chunked coordinates before the first run. | Structural edits still copy the structure; reported as a limit. |
| A05 | The byte model for chain-tight maps omitted the chain id. | Added `2n`. | The corrected model shows no storage advantage. |
| A06 | Applying the exact reflection construction to noisy FP64 data failed (matrix error near 1). | Result preserved as `results/r04d.before-pivoted-reflections.json`; added pivoted, noise-floor reflections. That earlier file also drew its true transforms from a narrower mirror count. | The repair works but stays behind centroid Procrustes. |
| A07 | The first real-relation export counted all unresolved path dependencies together and did not count paths folded by duplicate objects. | Classified the former, counted the latter, added the graph without `experiments/`. | Export digests changed; no claim had been made from the first version. |
| A08 | Two interim statements were too broad: "unconstrained least squares degrades like 1/separation²" and "FP64 reflections fail". | Checked against the full table and with `diag_reflections` (added after the lock, changes no locked file). | Corrected: the 1/separation² behaviour appears at noise 1e-12 only; the reflection failure occurs with an odd number of landmarks against a proper true transform. |
| A09 | The first reproduction run reported `r04a.json` and `r04b.json` as different: the comparator did not treat `*_us_median` and `ns` as timing fields. | Comparator fixed; first receipt kept as `receipts/RESOURCE-RECEIPTS-a001-comparator-defect.json`. | Every non-timing value had matched. |
