# Identity Resolution v05 · Resolver v03

**Campaign:** `ff-ub-greenfield-ii-chimera-v01`  
**Classification:** nonblind developmental engineering  
**Qualification:** HOLD  
**Execution:** CPU-only synthetic regressions and read-only replay of a preserved model output; no new model, tokenizer, truth, or CUDA contact.

## Purpose

Repair a demonstrated unsafe selection path: an admitted same-sentence graph proposal could resolve an identity even when public wording did not establish that relation. Bind graph claims to exact source occurrences and require local text corroboration for same-sentence relations.

## Decision contract

1. Preserve the existing union-start computation and candidate-conditioned raw G-reasoner score vectors.
2. Retain every identity candidate in both `SELECTED` and `DEFERRED` receipts.
3. A same-sentence claim supports selection only when an exact direction- and predicate-compatible public relation cue matches the same `(predicate, target)` pair.
4. A graph-only cross-sentence bridge is eligible only when both endpoint nodes resolve to exact byte spans in the same source revision and the claim evidence contains both exact endpoint `(source, revision, span)` tuples.
5. Reject claims whose endpoint evidence is missing, points to another source/revision, or points to another occurrence. Source-ID agreement alone is insufficient.
6. A unique candidate-target support must also agree with that candidate's G-reasoner target ranking. These are raw within-request ranks, never probabilities.
7. Conflicts, same-sentence graph-only support, missing support, or rank disagreement defer. No truth label selects a candidate.

## Work performed

- Versioned the Python resolver output as `CHIMERA_IDENTITY_RESOLUTION_V03`.
- Added eight targeted behavior checks, replayed the preserved 15-case synthetic suite, and re-ran the preserved v02 model output read-only.
- Independently audited the replay against the stored document bytes, endpoint spans, candidate set, and union-start score-vector shape.
- Replaced eager `psutil` import failure with a lazy optional psutil path and a Windows-native metrics fallback using `GetProcessMemoryInfo`, `GetProcessTimes`, and `GlobalMemoryStatusEx`. No dependency was installed.
- Ran First Light's pure adapter self-test through the corrected module entrypoint. Model assets were not opened, and `torch.cuda.is_initialized()` remained false.

## Boundaries and stop state

The stored v02 model output is an already generated public synthetic artifact, used only as a replay input. The replay changes no historical file and creates no fresh model output. No correctness label was opened. No optimizer, model, tokenizer, encoder, or CUDA work occurred.

The latest observed host available memory was below the 8 GiB model preflight floor. Further model execution remains stopped until that floor passes. This contract does not authorize GPU use, protected evaluation, or qualification.
