# CHIASMA BCI-01 · Explicit Eye Atlas

**Attempt:** `stage-b-a001`  
**Qualification:** HOLD  
**Frozen population SHA-256:** `523c546dd196bdac3522d9963d5b95bd09fc2f9627788d94a8f4a9f7da1e1ea7`

## Functional result

The native quotient compiler and binary runtime matched the direct finite-set evaluator on **16,384 cells and 65,536 transitions**. The independent Python set-semantics oracle matched the quotient equivalence partition, readouts, transitions, witness chains, cover, Hull laws and coordinate-factor acquisition results with **zero mismatches**.

The compiled runtime body executed all 65,536 admitted transitions directly. The binary bodies bind the frozen model contract, task contract, observation labels, initialization rule, arithmetic model and representation version. No exact-reference runtime fallback was used.

## Quotient and acquisition frontier

- Strict quotient reduction occurred in **29/64** models; **35/64** retained all 256 cells.
- Structured strata: 11/32 reduced; median quotient size 256.0.
- Random strata: 18/32 reduced; median quotient size 224.0.
- None of the **512** menus over the three binary world-index factors preserved the complete language on the full powerset. Every menu packet includes excluded-world counts and an obstruction with a distinguishing continuation where applicable. This is a scoped negative result for the declared factor family.

## Inherited controls

The four-world compatible cover remains correct for valid-history verdicts under its closure contract but loses exact receipt legality: `AC --b/1--> C --b/1--> EMPTY`, while both maximal cover regions that contain C admit the second `b/1`. The candidate quotient distinguishes all 16 full-powerset cells.

The Rotating Eye native test passed for n=2 through 8: all **508** subsets across those seven fixtures have distinct receipt languages despite the constant current task.

The Ocular Hull passed 16384 extensivity, 16384 idempotence, 419904 monotonicity and 65536 forward-completeness checks. Compatible cover closure and maximal-family coverage passed on all models.

## Complete measured packet costs

- Runtime body binaries: **151,753 bytes**.
- Distinguishing-witness evidence: **11,926,376 bytes**.
- Candidate packets plus runtime and witness artifacts: **13,671,359 bytes**.
- Per-model complete-run median: **11.368 ms**; p95 **13.565 ms** (one synthetic in-memory pass).
- Sampled Cargo-run process-tree working set peak: **121,597,952 bytes**; the monitor sampled once because this run finished quickly.

These figures describe the Ryzen 7 5800X3D host and frozen synthetic workload. They do not establish cold-storage economics or general performance superiority. Witness evidence is much larger than the compact runtime bodies.

## Evidence and boundaries

- Candidate receipt: `results/stage-b-a001/STAGE-B-CANDIDATE-RECEIPT-V01.json`
- Independent oracle: `results/stage-b-a001/STAGE-B-INDEPENDENT-ORACLE-RECEIPT-V01.json`
- Source manifest: `results/STAGE-B-SOURCE-MANIFEST-V01.json`
- Native test log and guard: `results/stage-b-cargo-a004.stdout.txt`, `results/STAGE-B-CARGO-GUARD-RECEIPT-002-V01.json`
- All 69 frozen Stage A manifest entries still match. Failed setup, compiler and test attempts remain separately recorded.

The scope is eight-world exact finite systems. Local hashes identify artifacts but do not provide external authentication. Scientific qualification remains **HOLD**.
