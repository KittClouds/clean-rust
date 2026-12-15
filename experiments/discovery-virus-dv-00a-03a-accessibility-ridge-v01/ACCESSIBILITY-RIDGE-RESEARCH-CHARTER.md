# DV-00A.3a Research Charter — Camp III-B.1: The Accessibility Ridge

**Campaign:** `discovery-virus-dv-00a-03a-accessibility-ridge-v01`  
**Parent Run:** `research:run:discovery-virus-dv-00a-02r:dv-00a-02r-v01:a002` (`DV-00A.2R`)  
**Authority:** `proposed` exploratory research only (`Qualification: HOLD`)  
**Notebook Lineage:** `note_c457545eb4924861`, `note_095971e408a0489e`, `note_388c00fb51ce401c`, `note_b992f46b7adb48a9`

## 1. Scientific Mission

Determine whether Discovery Virus can achieve generalized candidate accessibility beyond its compiled `A0` lexical and `A1` contextual patterns without requiring a previously recognized contextual construction, while preserving full-path computational economy (`<= 50 ms` Shortrun design target) and keeping downstream discrimination competence cleanly separated from observation delivery.

## 2. Six Explicitly Separated Measurements

This expedition strictly isolates six quantities and forbids conflating proposal recall with recognition quality:

1. **Information accessibility (`P(A)`):** Exact gold span presence inside the candidate lattice (reported separately for `1..=6` supported-length entities and overall all-length entities).
2. **Candidate boundary quality:** Exact boundary precision, partial-span access, start/end compatibility, and boundary collision behavior.
3. **Entity-existence discrimination (`P(D | A)`):** Separation of gold entities from gold non-entities and proposal background spans.
4. **Conditional type discrimination (`P(T | D, A)`):** Conditional typing accuracy given correct span admission (measured honestly; type-shift resolution remains outside this camp's gate).
5. **Computational expenditure:** Full-path UTF-8 in through materialized lexical + entity output latency, allocations, peak working set, and retained learned state bytes.
6. **Acquired vs. fixed capabilities:** Deterministic/structural baselines (`P1.0`, `BF0`, `G1_SHAPE`, `P5`) vs. statistical learned proposers (`BF1..BF5`, `P3_BILOU`, `G2_ASSOCIATION`) vs. frequency-matched sham controls (`G_SHAM`) and frozen vs. retrained `A3_LOGISTIC` factorial arms (`T00/T01/T10/T11`).

## 3. Binding Containment

- Standalone CPU-only single-threaded Rust workspace with `[dependencies]` empty (`0` external crates).
- Zero pretrained weights, embeddings, external inference, model-generated supervision, or protected evaluation contact.
- Zero modifications to parent DV workspaces (`dv-00a-v01`, `dv-00a-02-contextual-field-v01`, `dv-00a-02r-anatomy-of-admission-v01`) or production organs.
- Stops strictly at the boundary of Camp III-B.1 (`DV-00A.3a`).
