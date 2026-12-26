# METABOLE (`alkahest-metabole-a008`) — Evidence & Readback Clarification

## 1. Separate Verdicts

- **Mathematical correctness:** `PASS` — `0` violations for contraction-rank perturbation (`G03`), exact small-space exterior-strength perturbation (`G04`), separator-survival classification (`G05`), coefficient reconstruction (`G06`), independent evaluation (`G07`), and lower-degree residual maintenance (`G08`) across `1,020,064` Python events and `11,400,000` native Odin events.
- **Engineering & bounded safety:** `PASS` — zero-float, zero-`do`, zero hardware division in computational kernels; `249/249` inherited files unchanged (`0/0/0`); bounded `M07` kept live debt `≤ 32` across `1,000,000` mutations (vs. `1,000,000` unbounded `C03`).
- **Economic verdict:** **`FAIL` (`0/6` ecologies won)** — on small active blade banks (`n = 64`), `M06` lost to `C00` direct packed evaluation across all 6 tested ecologies (`1.45×` to `160.5×` slower). This `0/6` result is retained immutably as the primary motivating negative result for `ENERGEIA-a009`.

## 2. ORRÆNIX R02 Notebook Readback Reconciliation

`alkahest-metabole-a008`'s earlier closeout script reported `readback_match: false` because it:
1. Passed a string `revision_id` instead of the required `reference` object (`{"key": {"domain_id": "notebook", "local_id": ...}, "revision_id": ...}`) to `orraenix_source_read`.
2. Checked `.text`/`.content` instead of the actual payload field `.data`.

Re-reading the **existing** immutable record (`research-run-ginger-kitsune-odin-lab-v01-metabole-a008` @ `r-orraenix-57098103eb8cf9a4ad2ddd701da73c19d18b4413330d9a1f8767d08d30ccede3`) with the correct schema returns keys `['data', 'length', 'offset', 'reference']`:
- `len(data) = 1137`
- `SHA-256(data) = da775495f199c8a6410fa49c41a16fcf84cd10842b91d220ddf2d3c38271936c`
- **Matches `payload_digest`: `true`**

## 3. Library Attempt Identity Clarification

Reading the existing immutable Library record `research:run:ginger-kitsune-odin-lab-v01:a001:36b0224bbdda1629ee82` (`r-lib-36b0224bbdda1629ee82051563ac389d6ddea2d6bccc63a711dc74f598559c2f-0`) confirms:
- `"campaign": "ginger-kitsune-odin-lab-v01"`
- `"attempt": "a001"`
- `"request": {"key": {"domain_id": "notebook", "local_id": "library-request-op-metabole-a008-lib-20261224"}, ...}`

No duplicate Library or Notebook registrations were created.
