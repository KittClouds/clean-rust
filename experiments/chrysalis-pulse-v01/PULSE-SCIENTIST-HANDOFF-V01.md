# PULSE-SCIENTIST-HANDOFF-V01

Campaign: `LEXICON-CHRYSALIS-PULSE-V01` · Work package: PU-06 · Date: 2026-12-06
Status: ai-only, exploratory. Not human-adjudicated. Not a production approval.

## 1. What this campaign established

- The inherited policy (P0) is the only candidate in the screened set that passes the pre-registered responsiveness gate in every cell, on both screening seeds (1–3) and confirmation seeds (101–103).
- P0's confirmation maximum regret, 4.248394, is within the unrounded screening bound of 4.2636344. The A-03 confirmation check passes.
- Correctness is clean. Every verify pass in the P0–P3 confirmation matrix is `ok` (144 of 144), with no fault and no failed rebuild. Every sensitivity arm is 36 of 36 `ok`.
- P1 (adds 2,500) is the lowest-regret policy on the work sum, at 1.000000 in every cell. It fails the latency gate at W4, base 50,000, with a rebuild pause of about 82 ms where P0 has none. Under the directive's priority order, latency comes before work, so P1 is not eligible.
- The adaptive gate (P5) stays closed on both screening and confirmation seeds. The result is `P5_NOT_REQUIRED`.
- The sampled peak working set stays below 166 MB in every run. No cell reached the 2 GiB research ceiling.

## 2. What it did not establish

- **Production suitability.** Nothing here approves a policy for production. The envelope is a qualified research envelope (`PULSE-OPERATING-ENVELOPE-QUALIFIED-V01.md`).
- **Bulk operations, concurrency, persistence, and most failure paths** were not run. The directive required them in sections 45 and 46. They are residuals, listed in `PULSE-TERMINAL-DISPOSITION-V01.json`.
- **Absolute latency.** P0 itself has median single-operation maxima of 345 to 1,131 ms at base 200,000 in five of six workloads. The responsiveness gate is relative to P0 and does not bound these.
- **Pending residue.** At ratio 0.30, workload W5 leaves about 80,000 tombstones pending at base 200,000. The rule does not bound this, and the count is not monotone in the deletes ratio.

## 3. Terminal disposition recommended

**`PULSE_PARTIAL`** (directive options: `PULSE_INHERITED_QUALIFIED`, `_FIXED_POLICY_`, `_PROPORTIONAL_`, `_ADAPTIVE_`, `PULSE_PARTIAL`, `PULSE_ENVELOPE_NOT_MET`).

The retained policy is P0, and no alternative is promoted. The disposition is `PULSE_PARTIAL` rather than `PULSE_INHERITED_QUALIFIED` because the directive's operational coverage (bulk boundaries, failure paths, long-key pressure, alternating phases, sustained soak) was not run. `PULSE_INHERITED_QUALIFIED` would be the better reading only after those are covered.

## 4. Decisions for scientific review

1. **Disposition.** Accept `PULSE_PARTIAL` with P0 retained, or require the uncovered operational cases before a qualified disposition.
2. **W2 base-50,000 compaction identity at deletes ratio 0.15.** The compaction counts and bytes equal production, although the extra deletion-triggered rebuild changes the work. The existing records do not explain this. A single lifecycle run of that cell, paired with production, would settle it. It was not run, because the investigation was limited to existing records. Decide whether to run it (`PULSE-W1-W2-COMPACTION-INVESTIGATION-V01.md` section 5). Until then the byte totals in that cell are provisional.
3. **W5 pending residue.** Decide whether about 80,000 pending tombstones at base 200,000 under the production ratio is acceptable, given that no rule bounds it (N-12).
4. **Absolute pauses.** Decide whether the 0.3 to 1.1 s P0 maxima at base 200,000 are acceptable for the envelope. The relative gate does not answer this.
5. **Sub-millisecond gate failures.** P2's failure at W1, base 200,000 is 0.32 ms in absolute terms. Decide whether the gate should be read with its absolute values. It is reported as written under A-02.
6. **Carry-forward.** Propose that bulk operations, concurrency, persistence and the section 46 failure cases move to First Flight qualification (`LEXICON-CHRYSALIS-FIRST-FLIGHT-V01`).

## 5. Limits to keep in view

- All measures are deterministic proxies (merged keys, span moves, arena bytes) and single-machine wall-clock latency. None is a measured physical cost.
- The A-02 sum was fixed after the screening proxy values were observed. This is disclosed in `PULSE-DOCUMENTARY-CORRECTIONS-V01.md` section 3. A-03 was recorded after two deletion arms and four compaction arms had been observed, and before any confirmation measurement.
- Peak working set values are sampled maxima, not exact peaks.
- Where a span-move count is discussed, it is a count of buffer records before each mutation, not a measured physical movement.

## 6. Where to start

- Selection and reasoning: `PULSE-POLICY-SELECTION-V01.md`
- Frontier: `PULSE-PARETO-FRONTIER-V01.md`
- Gate matrix: `PULSE-GATE-MATRIX-V01.md`
- Hypotheses: `PULSE-HYPOTHESIS-LEDGER-V01.md`
- Every negative and withdrawn result: `PULSE-NEGATIVE-DATA-LEDGER-V01.md`
- Confirmation numbers: `PULSE-CONFIRMATION-SUMMARY-V01.json`
- Disposition record: `PULSE-TERMINAL-DISPOSITION-V01.json`
