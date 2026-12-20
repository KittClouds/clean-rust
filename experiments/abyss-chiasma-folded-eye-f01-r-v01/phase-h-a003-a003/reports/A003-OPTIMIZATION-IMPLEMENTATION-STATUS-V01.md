# F01-R A003 Optimization Status V01

Attempt: `phase-h-a003-a003`  
Campaign: `abyss-chiasma-folded-eye-f01-r-v01`  
Qualification: `HOLD`

## Scope

This is an append-only optimization successor. The A002 workspace, reports, binaries, and registration were not edited. A003 builds are bound to `D:\abyss-chiasma-folded-eye-f01-r-target`; writes to G: are prohibited.

## Implemented source changes (not yet compiled or parity-verified)

1. Added score-only certified transition consumption over shared immutable vectors. The path checks stream, branch, generation, epoch, dimension, old raw bits, and the exact after-score without cloning endpoint vectors or materializing edit vectors. The stateful API remains available as a reference.
2. Replaced the fixed score's 32-bit limbs with native `u64` limbs, added local two-word signed product insertion, carry-save positive/negative recomputation, and word-level RN32 extraction. Signed subtraction now checks overflow directly, including the minimum-value negation boundary.
3. Added a one-pass producer path from the frozen sparse edits. It forms the receipt, exact before/after score, and private certified transition without constructing full endpoint copies or repeating endpoint scans.
4. Added an exact E1 path bound over the sorted union of changed coordinates.
5. Added an incremental boundary fold for rectangular support, retaining the original event replay as an independent reference. A conservative absolute-sum preflight routes extreme cancellation cases to the reference when reordering could alter checked-overflow behavior.
6. Removed per-Eye full-frame copies, temporary identity-map allocation, small fixture collection allocations, and per-Eye JSON formatting. Receipt bytes are shared through an in-process bounded channel using `Arc<[u8]>`. The existing per-Eye wire digest and identity checks remain.

## Explicitly limited arms

- E2 checks the missing latent-anchor condition and refuses the asynchronous certificate, then uses exact direct fallback. No latent-anchor-to-binary32 score mapping has been established.
- E4 still lacks admitted multianchor lineage and falls back to E0.
- E5 retains its prior runtime operation-count selector and direct fallback; it is not evidence of a generally economical adaptive policy.
- The in-process channel is not cross-process evidence transport. No cold or warm timing claim is made in this status report.

## Verification and resource state

No Cargo build or test has started. Four guarded build preflights were refused before process launch because background CPU exceeded the 15% ceiling. Their append-only resource receipts are in `results/A003-USAGE-LEDGER-V01.jsonl`; they remain charged in `results/A003-RESOURCE-LEDGER-V01.json` and the campaign V02 resource ledger.

At the last ledger read, A003 had 474.6 CPU seconds and 1,019.6 wall seconds remaining. Host memory and D: free space passed their floors. The Rust changes and independent Python verifier are therefore implementation work only; they are not accepted scientific results until compiled, tested, and independently checked.
