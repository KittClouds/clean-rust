# ATLAS-00 · Supervisor V3 qualification and review state

**Commission:** `MONOLITH-IV-ATLAS-I-V01`  
**Scope:** bounded instrument repair and synthetic controls only  
**Status:** V3 synthetic controls passed; independent review and scaled admission pending

## Preserved independent finding

Scientist 1's independent review `ATLAS-00-SUPERVISOR-INDEPENDENT-REVIEW-V01` assessed the V2 source as `INDEPENDENT_SOURCE_REVIEW_COMPLETE__MATERIAL_BLOCKERS_IDENTIFIED` and recommended **WITHHOLD** for scaled admission. It identified failure modes involving T3 output-ceiling qualification, mutable campaign limits, incomplete exit-time resource checks, descendant completion, unknown resource readings and partial execution binding. The original V1–V3 source, receipts, and ledgers remain unchanged.

The review was static over supplied source text. It did not independently recompute the original source hashes, inspect the Windows runtime, or execute the V2 qualification suite. The review is not an admission approval.

## Versioned V3 repair

V3 is an append-only continuation; it does not replace V1 or V2.

- `scripts/atlas_supervisor_v3.py` reuses the preserved V2 ledger and Job Object primitives, adds a digest-pinned campaign policy, refuses policy/limit/root changes, makes directory-accounting errors explicit, waits for the Job Object to reach zero active processes after the root exits, performs final output/disk/time/write checks, and returns a non-success stop code for postflight violations.
- `scripts/atlas_bound_run_v3.py` verifies the policy and its ledger/root/limit bindings, then qualifies from the durable invocation record and requires complete measurements, zero active descendants, and no postflight violations.
- The Windows integration receipts retain the actual synthetic ledgers, supervisor/gate output, hashes and measurements. Temporary control trees were removed only after their exact ledgers and outputs were recorded in those receipts.

## Synthetic qualification

Final bounded test command:

```text
python -B -m unittest
  test_atlas_v3_policy_controls
  test_atlas_supervisor_v3_windows
  test_atlas_gate_v3_windows
  test_atlas_bound_run_v2
```

**Final result: 24/24 tests passed.** The tests include policy digest/limit/ledger-path refusal, explicit unknown-write preservation, descendant draining, and the zero-exit/T3 output-crossing case.

The actual Windows controls produced 16 supervised synthetic child invocations across the append-only receipts:

- Supervisor V3 controls: 4 descendant-drain passes and 4 zero-exit output-breach stops.
- Bound-gate V3 controls: 4 qualified descendant-drain runs and 4 postflight rejections.
- All 8 output-breach children exited `0`; the supervisor returned `124` after recording the 4,096-byte crossing, and the gate returned `5` (unqualified). All recorded Job Objects ended with zero active processes.
- Aggregate measured child supervision time: `4.02601050026715` seconds. Cumulative write transfer from the controls: `65,536` bytes. The two retained append-only qualification receipts total `196,709` bytes at this checkpoint.

Two test-harness defects occurred during development and are retained in the test history: an initial assertion parsed a trailing blank line after a successful gate result; a separate policy-unit test used an undefined digest helper. Both were repaired in the test sources, and the final 24-test run passed. Neither was a supervisor or gate failure. No failed record was rewritten.

## Resource and scientific boundary

These were bounded Python/Job Object synthetic controls, not Rust builds or research workloads. Their temporary output trees were measured and captured in the receipts. The host had approximately `6.96 GB` available physical memory before the controls; the test job limit was `64 MiB`, leaving the required `4 GiB` reserve intact. The tests are not an admission for CV0/CV3 or any population rung.

No 100K bridge or scaling rung has run. No frozen engine, production system, predecessor experiment, or Camp V implementation was changed. The original historical resource offsets retain `21` prior invocations with unknown write-transfer measurements; those remain explicitly unknown rather than zero. Recompute offsets and host availability in the prospective V3 run manifest before any admitted run.

## Disposition and next gate

**Current disposition:** V3 passes its bounded synthetic controls; the scientific bridge remains **NOT ADMITTED**. This does not resolve ATLAS-00 exactness, host-admission, or independent logical-verification responsibilities.

Next, obtain Scientist 1's independent review of the exact V3 supervisor, gate, and receipts. If that review still withholds admission, preserve the finding and correct only concrete blockers. If it recommends admission, refresh the campaign-wide resource ledger, prepare the exact CV0/CV3 source/manifest bindings, verify host reserve and D: capacity, then proceed only within the original envelope.
