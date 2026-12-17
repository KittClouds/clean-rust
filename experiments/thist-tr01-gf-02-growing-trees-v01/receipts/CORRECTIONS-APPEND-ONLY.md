# Corrections after registration (append-only)

The registered deliverables and the registered Library record are **not edited**. Corrections are recorded here.

1. `TR01-R01-RESCUED-HYBRID-V01.md` says the public pairwise call "agrees with the bulk evaluator to 4.4e-07 edge units". The check covers 500 sampled pairs, not all pairs. See the scientific closeout receipt, section 4.
2. `TR01-R01-REAL-HIERARCHY-EVALUATION-V01.md` lists the DAG refusal as `MultipleParents("3")`. That is the recorded run. The first pass reported `DuplicateNode("null")`; see the closeout receipt, section 5.
3. The campaign's `manifests/SOURCE-AND-RESULTS-MANIFEST.json` lists script hashes from the run that generated it. `scripts/write_deliverables.py` was edited after its first run and before the final run; the final manifest is the one registered.
