# ASSAYER-TERMINAL-DISPOSITION-V01

Commission: GENESIS-FOUNDRY-I-B-ASSAYER-RETURN-V01
Predecessor: GENESIS FOUNDRY I Casting (CASTING_PARTIAL)

## Disposition

**CASTING_ASSAYER_PARTIAL**

The return work is complete for what the evidence supports. Mandatory responsibilities remain open, so the disposition is partial. It is recommended for independent engineering review, and it is not a promotion, a production authorisation, or a claim that the predecessor succeeded.

## Basis

The following mandatory items are open at closure. Each is stated in `reports/ENGINEERING-CLOSEOUT-V01.md` section 8.

1. **AR-G1, lineage.** The candidate delta inventory document (claimed sha256 `2e32d069…4f6b`) is not located locally. Source correspondence is verified independently, but the document-level lineage is not reconstructed. C-G0 remains PARTIAL pending owner adjudication.
2. **SCALE100K regeneration (CR-04C).** The successor writer has not regenerated SCALE100K. The verifier result (`pass`) is for the predecessor's pinned artifacts.
3. **SCALE100K controls (CR-01).** Negative controls were run only on small fixtures (32/32 on S01 and LONGPROSE). SCALE100K controls are `not_run`.
4. **SCALE100K admission (CR-02).** SCALE100K has not been admitted through the native path. The golden tool's 512 MiB decoded-state limit is unchecked against it.
5. **Casting release discrepancy (CR-00).** Two predecessor report files differ from the Casting release manifest. They predate this closure and are reported, not corrected.
6. **Unexplained count.** The "98 versus 95" count recorded in the working summary has no identified cause.

## Why not the other permitted dispositions

- **CASTING_BINARY_OWNED_CANDIDATE.** Not available. Items 1 to 4 are open, and item 2 is a mandatory regeneration that has not been done.
- **CASTING_BINARY_OWNED_SCOPE_LIMITED.** Not chosen. It requires the owner to narrow the scope explicitly. If that narrowing is made, the disposition could change to SCOPE_LIMITED, provided the open safety and integrity items (AR-G1, SCALE100K controls, the Casting release discrepancy) are stated in that disposition and not concealed. This review does not narrow scope on the owner's behalf.
- **CASTING_ASSAYER_BLOCKED.** Not applicable. No failure blocks closure. Every item that could be run was run.
- **CASTING_V1_RETAINED.** Not applicable. The successor v2 writer passes every test it was given: byte identity with the Casting pins on dense golden, the independent verifier pass on SCALE100K, and no slowdown observed. The evidence does not indicate v2 should be dropped. GNRF v1 remains the canonical format, as it was in the predecessor, because nothing here promotes v2.

## What this disposition does not establish

- It is not a promotion of GNRF v2 to canonical.
- It is not production authorisation, deployment, or GE-05 / SCALE1M results.
- It does not claim query latency, serving performance, or release-profile runtime.
- It does not claim the successor writer's output is byte-identical to the predecessor at SCALE100K.

## Evidence status

- Review label: **AI-only** (Claude Code, Haiku 5.5). Not independently verified. Not human-adjudicated.
- Retention: **metadata-only** registration in the Kammi Library, per `AGENTS.md`.
- Ordinary results are **proposed evidence**. Registering this run does not verify it, promote it, grant execution authority, or authorise production use.

## Reference

- `reports/ENGINEERING-CLOSEOUT-V01.md`
- `receipts/ASSAYER-RELEASE-MANIFEST-FINAL-V01.json`
- `reports/NEGATIVE-AND-RESIDUAL-LEDGER-V01.md`
