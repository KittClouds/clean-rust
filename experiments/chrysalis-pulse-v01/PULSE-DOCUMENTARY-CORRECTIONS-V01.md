# PULSE-DOCUMENTARY-CORRECTIONS-V01

Campaign: `LEXICON-CHRYSALIS-PULSE-V01` · Date: 2026-12-06
Purpose: every change made to a campaign document after it was first written. Each entry records the file, the prior wording, the new wording and the reason. Measurement receipts, raw records and pre-registered decision rules are not changed. Only prose that described a proxy or an instrument limit is corrected.

Trigger: interim scientific review of 2026-12-06 (owner GO). The review asked that the span-move proxy not be described as directly measured physical movement or total computation, that the peak working set be described as a sampled maximum, and that encoding defects be corrected only through an identified correction or derivative.

## 1. Encoding audit

- **Scope:** 78 text files in `experiments/chrysalis-pulse-v01` (`.md`, `.json`, `.csv`, `.jsonl`, `.ps1`, `.txt`, `.log`), excluding `harness/target`.
- **Method:** each file was decoded strictly as UTF-8 (`UTF8Encoding` with exception on invalid bytes), and each file was checked for a byte-order mark.
- **Result:** 0 strict-decoding failures. 0 files with a byte-order mark.
- **Observation:** one read of `PULSE-PRODUCTION-ENVELOPE-V01.md` displayed sequences such as `Â·` and `â€“`. The stored bytes are valid UTF-8 (for example, the middle dot is `C2 B7`). The display was wrong, not the file. The byte scan found no double-encoded sequence in any campaign file (no `C3 82`, no `C3 A2 E2 82 AC`).
- **Action:** no encoding correction was made, and no derivative file was created.

## 2. Wording corrections

| # | File | Prior wording | New wording | Reason |
|---|---|---|---|---|
| W-01 | `PULSE-CANCELLATION-HORIZON-V01.md`, section 3 | "P2's total (4,054 million)" and "P0's (4,219 million)" | "P2's summed work proxy" and "P0's" | Review: do not call the summed proxy total computation. |
| W-02 | same, section 3 | "The best total comes from a smaller buffer" and "Its total (994 million)" | "The lowest summed work proxy" and "Its summed proxy" | Same. |
| W-03 | same, section 3 | "does reduce lifetime merge computation to zero ... Whether that reduces total computation depends on the buffer cost" | "reduce the merged-key proxy to zero ... Whether the summed work proxy falls depends on the span-move proxy ... Neither is a measured physical movement or a measure of total computation." | Same. |
| W-04 | `PULSE-INSTRUMENT-CONTRACT-V01.md`, section 9 | "It is an upper bound on the container's memory." | "It is a sampled maximum of the process working set ... It is not a guaranteed upper bound on the container's memory." | Review: describe peak working set as a sampled maximum. |
| W-05 | `PULSE-INHERITED-POLICY-BASELINE-V01.md`, section 2 | "Buffer movement is the other large term. Span moves reach 11.4 billion records" | "The span-move proxy is the other large term. The proxy counts 11.4 billion buffer records ... not measured physical movement." | Review: span-move proxy is a count. |
| W-06 | `PULSE-PRODUCTION-ENVELOPE-V01.md`, section 5 | "winning on total work" | "winning on the summed work proxy" | Review. The envelope's status line is unchanged. |
| W-07 | `PULSE-POLICY-SCREENING-ATLAS-V01.md`, section 4 | "span moves are one to two orders of magnitude larger than merged keys, so the sum follows span movement" | "the span-move proxy values are ... larger than the merged-key proxy values ... Both are deterministic instrument counts, not measured physical movement or total computation." Adds that A-02 was fixed after the screening proxy values were observed. | Review: proxy language and A-02 disclosure. |
| W-08 | `PULSE-NEGATIVE-DATA-LEDGER-V01.md`, row N-09 | "about 4% of total work" and "does not materially reduce total computation" | "the summed work proxy falls by only about 4% against P0" and "a statement about deterministic proxies, not about total computation or physical cost" | Review. This entry was drafted in this campaign, so it is corrected in place and recorded here. |

## 3. Disclosures (not edits)

- **A-02 timing.** The scalar work measure (merged keys plus span-move proxy, equal weight) was fixed after the P1–P3 screening had produced its proxy values, and before any selection, confirmation or gate decision. It was not fixed before those observations existed.
- **A-03 timing.** Amendment A-03 (selection set, eligibility and confirmation bound) was recorded after both PU-03 deletion-ratio arms and four of the five PU-04 compaction arms had been observed. The fifth compaction arm (floor 16384, ratio 3:4) was still running: its record file held 42 of 72 lines (21 of 36 cells) when A-03 was written, and it completed afterwards. A-03 was recorded before any seed 101–103 measurement, and no confirmation result was used to write it.
- **No edits to measurements.** Raw records, peak files, lifecycle files, control receipts, the execution manifest text and amendments A-01 and A-02 are unchanged.
- **Proxy-language audit.** Phrases such as "span cost", "buffer cost" and "span movement" remain in the PU-00 design documents (`PULSE-CONSOLIDATION-ANATOMY-V01.md`, `PULSE-RECONSTRUCTION-ECONOMICS-V01.md`). They describe the design or the proxy and are not measurements of physical movement. They are not edited. The owner review's phrases ("total computation", "total work", "physical movement", "upper bound") were searched for across all campaign markdown, and the matches were corrected as listed above.

## 4. Provenance of the pre-correction text

The campaign directory was not yet committed when these corrections were made, so no git revision holds the prior text. The prior wording for each correction is quoted in section 2. The commit that records these corrections will carry the corrected text, and this register is the record of what was replaced.
