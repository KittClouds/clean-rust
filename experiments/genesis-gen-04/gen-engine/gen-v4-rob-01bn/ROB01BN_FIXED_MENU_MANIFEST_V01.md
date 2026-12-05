# ROB-01B-N Fixed Menu Manifest v01

## Transfer packets (`inputs/rob01bn_transfer_packets.json`, sha256 `93be829f7e450029e0aa9aa66b5b208c7bac11b8fd86a1f502daee207a4eb4fd`)

- 28 roots, one per decision. 231 passages in total.
- Each passage is one verbatim source line (family A) or one verbatim JIRA sentence (family B) that contains at least one of the decision's two identifiers.
- Root size: minimum 63 bytes, median 749 bytes, maximum 8,696 bytes.
- No passage carries the `Identifier specification` title, so no grammar authority can be read from natural text.
- Scope and time are `None` for every decision.
- One typed-witness passage, `typed:D02` (`KEP-3973 is a fork of KEP-5882`), is supplied only for T, under the frozen template for fork. It is not in the transfer roots that the U, P, V1, V2 and V3 arms read.

Decisions and the candidate sentence for each are listed in `ROB01BN_REFERENCE_LEDGER_V01.md`.

## Supplementary controls (`inputs/rob01bn_controls_packets.json`, sha256 `998e7ff63708d0287bca512853c18bdf98d12c1fa88e6272f52b631e6cb1a4ec`)

- 9 roots, 12 passages, 11 decisions. Synthetic, constructed in the frozen vocabulary, and reported separately.

## Why there is no matched-cost comparator

Packets are not matched to ROB-01B synthetic packets. Their bytes and regions are different (see the resource frontier), so no claim of equal cost is made between the two flights.
