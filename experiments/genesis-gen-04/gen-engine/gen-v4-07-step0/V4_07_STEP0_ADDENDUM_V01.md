# V4-07 Step 0 — qualification addendum (V01)

**Status:** append-only qualification of `V4_07_STEP0_FINDINGS_V01.md`. The original file is kept unchanged except for a pointer header. This addendum narrows three statements and corrects one label. No new retrieval, no engine run, no new analysis of relevance.

## 1. Zero lexical overlap does not establish that distinguishing information is unavailable

**Original (Step 0 §2.4, table row "Distinguishing information unavailable", recommendation item 2):** the eight frozen-unreachable pairs were said to have distinguishing information "effectively unavailable to any surface channel", and the trigram overlap was described as "generic overlap, not evidence of relevance".

**Qualified:**
- Zero query-token overlap establishes only that the **token route** of the frozen engine cannot reach these pairs. It does not establish that useful distinguishing information is absent from the document.
- The character channel was **not evaluated**. The trigram overlap (14 to 32 shared trigrams per pair) was a descriptive count. It does not establish that a character channel would recover these pairs only by chance.
- Recovery by a character channel is therefore **NOT_TESTED**, not excluded.

## 2. The projected index size is an engineering estimate

**Original (Step 0 §3, "Index construction and memory"):** a sparse index of "about 1.1 MB" and a "19-times expansion", with NEON's dense form about 20 MB.

**Qualified:**
- **Measured (counts from the S01 corpus, character 3- to 5-grams as NEON's composition script defines them):** vocabulary 33,921 grams; 108,035 postings; 720 unique grams per document on average; corpus text 59,975 bytes. The packet corpus (472 passages, 1,057,951 bytes) gives vocabulary 6,730 and 72,987 postings.
- **Estimated, not measured:** the byte sizes (1.1 MB sparse, 20 MB dense) rest on an assumed layout (u32 index plus f32 weight per posting, plus 8 bytes per vocabulary entry). No GEN index implementation was built, so the byte sizes are not a GEN measurement.
- **Not measured:** build time, memory residency and query latency for a GEN character index. The 0.50 ms figure is NEON's own reported CPU latency on its corpus, not a GEN measurement.

## 3. The R23 denominator is 59 accepted queries and 101 strong pairs

**Original (Step 0 §2.2 heading and §7):** "R23 (60 answered questions, 101 strong pairs)"; and recommendation item 1, "0 strong pairs are posting-unreachable on R23 (101/101 touched)".

**Qualified:**
- The historical R23 engine denominator is **59** historically accepted (answered) questions and **101** strong pairs. This is the denominator of the V02 residual ledger and of the visibility oracle.
- Q43 was refused by every historical engine profile for capacity. Its four strong pairs (DOC-033 to 036) are outside the historical denominator, so the R23 strong total is **105** (101 plus 4).
- The statement "0 posting-unreachable on R23" therefore applies to the **101** historical-denominator pairs only. The four Q43 pairs were **not run** under the historical engine, so their posting reach is not measured there.
- For Q43 under the V4 capacity: V3-A and V3-AB deliver 4 of 4 strong pairs (V4-01A). Frozen GEN and GEN-ACQ v02 were not re-run for Q43 at V4 capacity.

## 4. Labelling correction

**Original (Step 0 §2.1):** the frozen engine "reaches all six through the lexical tokens `v2` and `01` (MEASURED: shared tokens `['01','v2']` in each)".

**Corrected:** the shared-token result is **RECONSTRUCTED** (static token overlap on the S01 corpus strings). It is not an engine readout. The frozen posting set is not exported. The count of eight frozen-untouched relevant pairs (V02 aggregate) matches the reconstruction. The identities were not validated one by one against the engine.

## 5. What is unchanged

- The GEN-ACQ v02 posting classes are ledger-exact and remain MEASURED.
- The nine frozen R23 strong losses (seven coverage-floor, two menu) are exact from the V02 residual ledger and remain MEASURED.
- The attribution rule (visible losses are not discovery failures) stands.
- The recommendation against implementing the discovery channel stands. The qualifications above weaken the evidence for a channel, and do not add evidence for one.

## 6. Consequence for the discovery question

The qualifications leave the recommendation intact but change the strength of two claims:
- "Negligible frontier" is now stated as "no measured strong frontier on the historical denominator, and an unmeasured character-channel reach". The channel was not evaluated, so the frontier is bounded by the evidence available, not proven absent.
- The index-cost argument rests on an assumed layout. A cost comparison needs a measured implementation before any authorization.
