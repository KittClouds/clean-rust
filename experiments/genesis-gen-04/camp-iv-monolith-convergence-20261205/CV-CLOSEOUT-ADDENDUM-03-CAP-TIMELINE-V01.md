# CV Closeout Addendum 03 · Output-Ceiling Timeline and Provenance Notes V01

**Campaign:** MONOLITH-IV-G3C-CONVERGENCE
**Classification:** Append-only documentary correction and disclosure
**Corrects:** `CV-RESOURCE-CAP-DEVIATION-V01.md` (timeline statements), `CV-SCIENTIFIC-CLOSEOUT-V02.md` (containment and timing-interpretation statements), `CV-PROTOCOL-HASH-RECONCILIATION-V01.md` (digest description)
**Preserved:** all prior documents, the 134-entry resource ledger, all output artifacts. No experiment was run or repeated to prepare this addendum.

## 1. Why this addendum exists

The V01 deviation record says the diagnostic-output ceiling was discovered at the post-factorial readiness review and that no execution followed discovery. Both statements are accurate. The record does not say that the ceiling was exceeded **during** the principal factorial, and the V02 closeout does not say that the principal timing cells ran while it was exceeded. The resource ledger shows both. This addendum records that.

## 2. Ceiling timeline from the resource ledger

Source: `receipts/CV-RESOURCE-LEDGER-V01.jsonl`, 134 entries. Each entry records `output_bytes_before` for its child invocation. Ceiling: 1,073,741,824 bytes (1 GiB).

| Event | Ledger entry (1-based) | Cumulative output before invocation (bytes) |
|---|---:|---:|
| First invocation starting with cumulative output above 1 GiB | 60 | 1,094,681,232 |
| Last entry (LONGPROSE recovery, CV1, block 6) | 134 | 1,463,056,458 |

Invocations that began above the ceiling: **75**, namely:

- 48 successful timing invocations (the 48 valid principal timing cells, SCALE100K and LONGPROSE recovery);
- 24 failed LONGPROSE startup invocations (exit code 1, entries 87–110), which were retained and later recovered under the same cell identities;
- 2 exact-capacity invocations and 1 allocator-control invocation.

No invocation before entry 60 began above the ceiling. The 8 successful invocations at entries 14–17 and 50–53, whose arguments are Cargo build options naming the `cv-native-timing` binary, began below it. The ledger does not record any invocation starting after the post-factorial review.

The stop-review figure of 1,465,160,773 bytes in the V01 deviation record is consistent with the ledger endpoint.

## 3. Consequence for the timing evidence

- The 48 valid principal timing cells were executed while cumulative diagnostic output exceeded the declared ceiling. The timing observations are therefore recorded as **produced under an exceeded containment envelope**.
- The ledger does not measure whether the surrounding disk state, including approximately 1.4 GB of retained sidecar output, affected the timed sections. No such effect is measured or excluded here. Scientific interpretation of the timing data must carry this qualification.
- The principal exactness evidence (7,120-check golden verification, ordered posting and occurrence streams, matched output parity over 6,120 paired comparisons) was produced in the same over-ceiling period. The same qualification applies to it. The digests were independently recomputed and match the population identities.
- The V02 closeout's wording that the ceiling "had already been exceeded" when the 48 cells were judged not to justify repetition is accurate, but it does not disclose that the cells were produced during the breach. This addendum supplies that disclosure.

Owner-level consequence, not decided here: whether the cap breach invalidates the timing cells, or whether they stand as descriptive observations with this containment deviation disclosed, is for the owner to decide. This addendum does not reclassify them as invalid and does not treat them as clean confirmatory evidence beyond what V02 states.

## 4. Protocol-digest custody note (supports, does not replace, reconciliation)

`CV-PROTOCOL-HASH-RECONCILIATION-V01.md` records the receipt's protocol digest as a 65-character string and the recomputed file digest as 64 characters. Character comparison shows the difference is a single doubled `a` in the receipt string at the position after `…e0164d`:

- receipt field: `a76fece719f909525e0164daaa15c6619768d7f147352007c11467eee2a7c20ce` (65 characters);
- recomputed file SHA-256: `a76fece719f909525e0164daa15c6619768d7f147352007c11467eee2a7c20ce` (64 characters).

The file's modification time (04:14) precedes the first clean-timing build log (04:19). This is file-custody evidence that the protocol file was not changed after timing began. It does not establish that the receipt was produced from those bytes, because the receipt's digest field is malformed. The pre-run cryptographic binding therefore remains **not established**, as the V02 closeout states.

## 5. Unchanged statements

All other findings in `CV-SCIENTIFIC-CLOSEOUT-V02.md`, including the disposition labels, the zero-byte compacted-memory interaction, the non-additive construction-peak interaction, the timing ratios and the unresolved responsibilities (CV0-S, CV-03 rescue, full CV-04 interaction audit, hardware counters), are unchanged by this addendum.
