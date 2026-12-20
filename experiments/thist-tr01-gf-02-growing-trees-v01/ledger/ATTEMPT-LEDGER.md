# TR01 GF02 · Attempt ledger

Every attempt that failed, was superseded or was corrected. Authority proposed, HOLD.

| # | attempt | outcome | what changed |
|---|---|---|---|
| 1 | R00 harness, first build | build error: `phoenix_hyperbolic::ann` is private | import `PoincareMetric` from the crate root |
| 2 | `product_manifold.rs` probe, first run | panic: `invalid config field radius_scale: 0` at depth 0 | probe clamps depth to 0.01; the refusal is kept as a finding (`depth_zero_projection`) |
| 3 | local-frame distance, first version | could overflow on deep paths | rescaled composition and log-domain polar distance; control tests re-run |
| 4 | first full pass (`results/first-run/`) | DAG refusal row wrong: node ids read as null, so it reported `DuplicateNode("null")` | read `graph_id`; now `MultipleParents("3")` |
| 5 | recorded run (`results/`) | completed, all steps exit 0 | equals the first pass outside timing fields, except the DAG rows (`receipts/DETERMINISM-CHECK.json`) |
| 6 | report generation, first try | failed: inheritance pins looked up in the fresh data folder | pins copied to `manifests/INHERITANCE-PINS.json` |
| 7 | report prose, first draft | statements the data did not support: leaf weighting "no clear win"; star distortion explained by a regular simplex; the hybrid coordinate called "fixed-width"; planar stability limited to low degree without the caterpillar; extra commit ids for the adapter | corrected in `scripts/write_deliverables.py` before registration |

Not attempted: degree-adaptive edges, learned or embedding-informed placement, published-algorithm reproductions, relocation, cones, multiple hierarchies, warps, GPU/SIMD, ANN indexing over the product metric.
