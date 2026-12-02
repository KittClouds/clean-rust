# V01 64-Document Adjudication — Count and Witness Correction

This versioned correction reconciles the aggregate summary against the raw adjudication and one-primary-class supplement. The original summary, raw ledger, and primary-class files remain unchanged.

## Reviewed units

- **64** v01 DEV document rows were reviewed.
- **276** prior issue IDs and **2** carried-forward modal ambiguity cases were adjudicated, for **278** discrepancy rows.
- A separate supplement assigns exactly one primary class to each of those 278 rows. Primary counts are: annotation-policy ambiguity 96; generator defect 64; validator error 72; renderer defect 8; scoring/alignment defect 32; genuine linguistic ambiguity 6; schema limitation 0. Schema limitations remain present as secondary contributors.
- The original category tags are multi-label causal annotations and overlap; they are not mutually exclusive counts.
- The raw issue rows contain **44 distinct `minimal_causal_rule` code values**. The witness index has 46 rows: one locator for each of those 44 codes plus two separately preserved negative-modal ambiguity witnesses. Thus “46” is a witness-row count, not 46 distinct causal-rule codes.
- **160** discrepancy rows retain an explicit unresolved-ambiguity note across 42 documents. The review records four same-name signer cases, four generic route references, and two unresolved negative-modal readings; these remain explicit rather than forced into hidden truth.

## Evidentiary limits

The adjudicator read the visible English first and treated both generated gold and prior blind annotations as comparison evidence, not truth authority. The 64 reviewed documents do not characterize the remaining v01 corpus. The line-and-span witness register gives a minimal reproducible locator without copying full source prose. This review is agent validation, not human semantic adjudication.

## R2 repair relevance

The findings support shared mechanism repairs to the renderer, annotation policy/schema, and alignment procedure. R2 release 01 and release 02 are preserved as superseded preblind pilots. Release 03 is the active candidate; its fresh blind review remains pending. No Phase C training or QUAL generation has occurred.
