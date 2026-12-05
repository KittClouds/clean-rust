# Phoenix Forge · Enoch Flight Closeout Decision R1

**Decision date:** 2026-11-28  
**Disposition:** `FLIGHT_CLOSED__CUDA_RETAINED_AS_SEMANTIC_CANDIDATE`  
**Prior immutable ledger:** `FORGE_ENOCH_FOLLOW_ON_LEDGER_R6.json`  
**Prior ledger SHA-256:** `8eafef1e9c2fecacda3382bb3ecad173e5e9033a1ff966facff2deb3f785f21d`

## Decision

1. Retain the exact CPU inference path as the implementation reference for
   output-parity and regression checks. CPU output is **not** semantic ground
   truth.
2. Preserve CUDA as a separate, faster semantic candidate. Its current output
   mismatch remains unresolved; the single cold timing is diagnostic and is
   not accepted as a speed qualification or promotion result.
3. In the next campaign, evaluate CPU and CUDA against independently
   human-adjudicated evidence. Freeze the adjudication protocol and evidence
   before comparing providers; report disagreements rather than selecting
   either provider as truth.
4. Carry forward the qualified transient CPU NER incremental-cache
   architecture for unchanged regions and the tested insertion/deletion cases.
   Its demonstrated correctness is bounded to the recorded F03 parity tests;
   extension through ALEX, meaning frames, and graph assembly remains future
   work.

## Evidence boundary

- F01 R5 diagnostic: `receipts/forge-enoch-f01-gpu-mismatch-diagnostic-r5.json`
  (SHA-256 `3753f83e120ec0ca635470419ef6210ae74c53e20d7eb7923e915763e6b96b99`).
  It reports 4,423 mentions per provider, 4,421 shared identities, two
  provider-only identities on each side, and one shared-coordinate label-set
  disagreement. Neither provider exactly matches frozen B08. Semantic quality
  was not evaluated; operator placement was not proven.
- The reported 10.5918x single-run timing is rejected as a speed claim: it was
  one cold pass, with no warmups or interleaved repeats, and system GPU use
  reached 57%.
- CPU cache edit receipt:
  `receipts/forge-enoch-f03-cpu-cache-edit-benchmark-r1.json` (SHA-256
  `6bf1f58b833690e87c9f02e9ace9177e38aa0feb7d11a52e3db8374d4a7e8d5d`).
  The recorded insertion and deletion candidates matched paired clean rebuilds.
  This qualifies the tested transient CPU NER cache behavior, not a completed
  end-to-end incremental compiler.

## Scope and retention

This closes the current Enoch-only flight. It does not start the next campaign,
promote CUDA, modify production runners, or authorize corpus expansion. Keep
`THE COMPLETE Enoch.txt` as the sole natural-language corpus for the next
pass. Parsed text, mentions, indexes, cache payloads, and intermediate graph
products remain transient; preserve metadata receipts and immutable attempts.
Do not include the Bible, the user's story, research-library documents, or
KESTREL data in this pass. KESTREL work is limited to a future interface and
dependency-identity design until separately scoped.

The versioned next-pass agenda is `NEXT_RESEARCH_PASS_R2.md`. Earlier ledgers,
receipts, logs, and `NEXT_RESEARCH_PASS.md` remain unchanged.
