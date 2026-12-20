# Linguistic Atlas Rendezvous Requirements (`DV-00A.3b-L` Preconditions)

**Parallel Binding:** [PARALLEL-EXPEDITION-BINDING.md](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/PARALLEL-EXPEDITION-BINDING.md) (`LA-00–LA-01`)  
**Sibling Design Reference (Indexed Summary Only):** `art_aca5818e8fbf450b` (`linguistic-atlas-la-00-foundation-v01/SUPERVISION-GAP-ATLAS.md`)

## 1. Required Deliverables from Branch A (Linguistic Atlas)

Before opening `DV-00A.3b-L` natural-language rendezvous experiments, the Linguistic Atlas branch must supply manifest-backed partitions conforming strictly to **`dv-acquisition-v1`** (`DV-ACQUISITION-INTERFACE-SCHEMA.json`):
1. Grounded human-adjudicated `acquisition` and `calibration` streams (`partition: "acquisition" | "calibration"`), zero `eval`/protected exposure, verified SHA-256 and `root_id` firewalls.
2. Honest `type_supervision_available = false` masks on out-of-ontology spans (`dv-ont-k4-v1` unmapped labels) so masked type loss stays `0.0` without suppressing valid entity admission (`q(x)`).
3. Explicit nested annotation preservation in `boundary_relations` (matching Atlas-B multi-word & nested density noted in `art_aca5818e8fbf450b`), plus explicit common-noun negative spans (`entity_target = false`) to counter capitalization priors.

## 2. Mechanism Gaps to Pair With First Rendezvous Factorial

1. **Ordinary uncapitalized phrases (`GM02` gap):** Because `P6_B02` captured `0/36` lowercase non-capitalized ordinary names (`GM02`), natural-language rendezvous must measure how much of real text falls outside `P6_B02` lexical/capitalization triggers before assuming admission alone closes recall.
2. **Known-source vs shifted calibration (`GA-G7`):** Test joint `DEV + Atlas-CAL` mixture calibration so unfamiliar gain does not regress known-source precision/recall (`0.9405 < 0.9605`).
3. **Public-twin type abstention (`GA-H10`):** Evaluate tighter `tau_type` / entropy-margin deferral (`0/72` on `GM10`) on naturally ambiguous Wiki/GUM contexts.
4. **Quiet-host latency verification (`GA-G9`):** Re-benchmark `W1_shortrun` and `dv-00a-03b-l` streams at `< 10%` host CPU load (`47.61%` background load in `M10`).
