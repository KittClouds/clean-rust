# GR-02 · Erratum 01

Date: 2026-12-08. Authorization: `OWNER DECISION · GR-02 ERRATUM`.

This erratum is append-only. `RESULTS.md`, `RESULTS-H5-SUPPLEMENT.md`, `GR02-SUCCESSOR-CLOSEOUT.md`, the frozen manifests and the existing receipts are unchanged. No experiment was run for it.

SHA-256 of the two documents it comments on, at the time of writing:

- `RESULTS.md`: `eff568325b63d2e91701cd1a21589e19837fc6a453e24ad8f8f7f40522bd309d`
- `GR02-SUCCESSOR-CLOSEOUT.md`: `cc5a2149a7f35f88e87c454c8a5a903f451eb3f01d8e5ef22f038d55b4ee7733`

## 1. Transfer territory not exercised

`GR02-EXPERIMENTAL-CONTRACT.md` §3 lists, among the transfer conditions, **unseen construction combinations** and **ambiguous recognition**. Neither was exercised, in A001 or in the H5 supplement. Neither the results nor the successor closeout says so.

What was exercised:

- A001 transfer: five sentence templates (passive, negation, quantifier, ASK, FIND), each over one entity pair not used in acquisition, scored by comparing programs. Each template tests one construction. No sentence combines two of the listed features, for example a negated passive. Result: 600 / 600.
- H5 supplement: active, passive and negation sentences, scored by four-valued status on fresh worlds. Result: 978 / 1,008.

Both territories are **unverified**. By owner decision they are deferred experimental obligations. They are not passed tests.

Consequences for how earlier statements should be read:

- The H5 transfer row ("≥95% exact programs on supported unseen transfer, 600 / 600") covers the five templates above only.
- The contract's control table says D10 is detected by unseen-combination transfer. It was in fact detected by the five-template transfer count.

A further narrowing, noted while preparing this erratum: the contract also lists unseen entities and unseen worlds. In A001 transfer the entity *pair* was unused in acquisition, but the individual entities come from the same fixed universe (8 persons, 6 things) and may have appeared. A001 transfer compared programs, so no world entered that score. Fresh worlds were exercised only by the H5 supplement, for its three sentence forms.

## 2. Restoration-receipt citation

`RESULTS.md` §6 says the defect-injection sources were patched and then restored, and cites `receipts/restoration-2026-12-08/` with `receipts/controls/GR02-DEFECT-INJECTION.json`.

The first citation is **wrong**. `receipts/restoration-2026-12-08/` records an earlier, unrelated restoration of GR-02 design documents (source commit `0a38e3be`). It says nothing about defect injection. `receipts/controls/GR02-DEFECT-INJECTION.json` is the correct record of the defect results, but it does not record restoration.

**No dedicated restoration receipt for the defect run was written, so there is none to cite.** The evidence that does exist:

| Evidence | What it shows | What it does not show |
|---|---|---|
| `scripts/defect_inject.py` | originals are held in memory and written back in a `finally` block, after which it prints `RESTORED` (the function named `restore` in the script is an unused stub) | that a given run did so |
| `receipts/erratum-01/GR02-DEFECT-RUN.log` (SHA-256 `7a8c27491d6fab4fd1f27c1509ec920a452c9facb1a8ad2a8ee09a370c25b374`) | the run's console output, ending in `RESTORED` | it was held only in session scratch storage until this erratum, so it is retained late; the file time there was 2026-12-08 14:58:09 -0500 |
| Terminal freeze, 14:58:44 -0500 | the frozen source was hashed after that run ended | that it equals the source before the run |
| Check made for this erratum | all 39 files still match the terminal manifest; for each of the 12 patches, the original text is present once in `src/learner.rs` and the inserted text is absent | byte equality with the source before the run |

No hash of the source before injection was recorded. Byte-for-byte restoration is therefore supported by the evidence above but not proven by a receipt.

## 3. Effect on disposition

By owner decision, `GR02_CORRESPONDENCE_LEARNER_QUALIFIED` is retained **within its demonstrated experimental scope**. A001 keeps its historical `CHARACTERIZED` disposition. GR-02 implementation is not reopened and no new qualification cycle is introduced. GR-03 entry authorization remains valid.
