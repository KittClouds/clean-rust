# 15A-v02 Closeout — Pre-seal HOLD

**Disposition:** `HOLD_OVERLAP_REVIEW_REQUIRED`  
**Scientific qualification:** `HOLD`  
**Population:** 100 documents/items from the pinned v02 acquisition; 57 development, 43 confirmation.  
**Training/model contact:** none.

## Verified gates

- The v02 lock and source-resolution amendment are copied into this attempt with their exact hashes. The full source snapshots and raw corpus slices were hash-checked against the a002 acquisition manifest.
- All 100 items have valid source-byte ranges and hashes. No duplicate complete documents were found. No derivation-family group crosses the split.
- The lexical image was fit on the 57 development documents only and is 4,586,677 bytes (8 MiB ceiling: 8,388,608).
- Tatoeba remains 32 development and 30 confirmation single-sentence fragments; multi-turn dialogue is not represented.
- Three attempts and the bounded overlap review used at most 15.782 CPU seconds by conservative accounting, under the 144-second cap. Observed peak RSS was 202,678,272 bytes; minimum available host RAM was 10,079,113,216 bytes.

## Exact overlap disposition

The exact NFKC/casefold word 8-gram scan found **596 unique cross-split keys across 40 document pairs**: 595 RFC-to-RFC and one OpenStax-to-RFC. The registered source-span ledger contains item IDs, token positions and normalized character offsets, without copied phrases.

A structural review classified 301 keys as confined to RFC legal/status front matter, 154 as confined to reference-list sections, and 4 as confined to RFC requirements/conventions sections. **137 keys remain in numbered technical sections or mixed/nonstandard locations and are not established as unavoidable boilerplate.** This includes a 36-token contiguous match whose recorded spans fall in TCP option-definition and UUID-version sections; the current evidence does not justify dismissing it as generic text. The single OpenStax-to-RFC match also remains unresolved.

Therefore the owner’s residual-overlap gate is **not cleared**. This population is not sealed as a qualification/confirmation release. No split was changed after observing overlap, and no source was reselected. v01 remains audit-exposed and untouched.

## Preserved evidence

- `SOURCE-MANIFEST-V01.json.gz` — v02 acquired source and item byte bindings.
- `governance/` — split lock, source-resolution amendment and redirect capture.
- `results/EXACT-8GRAM-SOURCE-SPAN-LEDGER-V01.jsonl.gz` — exact overlap evidence, no phrases.
- `results/OVERLAP-CLASSIFICATION-LEDGER-V01.jsonl.gz` and `results/OVERLAP-REVIEW-ADDENDUM-V01.json` — content-free structural audit and unresolved-key index.
- `results/15A-V02-PRESEAL-RECEIPT-V01.json` and `results/15A-V02-ATTEMPT-LEDGER-V01.json` — measurements and failed-attempt provenance.

**Next boundary:** stop this population at HOLD. Any revised partition or source composition would be a separately versioned population and requires its own prospective authorization. No 15B confirmation-data use is permitted from this result.
