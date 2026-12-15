# Expedition KESTREL — Phase I: The Perception Slope

**Campaign:** `kestrel-phase-i-perception-slope-v01`  
**Mode:** `GREENFIELD_ITERATIVE_DEVELOPMENT`  
**Owner direction:** `OWNER:GO`  
**Start:** 2026-12-02  
**Parent:** FF-KESTREL-00N R13 / Phase 0 capability anatomy  
**Mountain charter:** `note_379b0b30162a4ca0`

## Mission

Develop and characterize reliable local semantic observation from the frozen UltraBERT Phase A representation across I-A entity existence, I-B teaching and curriculum, I-C representation accessibility, I-D contextual/relational refinement, and I-E computational economy.

Qualification and exploration keep separate dispositions. A developmental win does not authorize canonical promotion, deployment, or protected evaluation. Negative and superseded results remain preserved.

## Fixed boundaries

- Frozen `dmis-lab/UltraBERT-150M`, revision `f821af159246ab4ac84669d42533281366bc55ab`.
- Phase A's `R-RTX3080-FP32-SINGLETON-5.16.1-v1` remains the reference. Do not revise its tokenizer, Transformers 5.16.1 contract, FP32 behavior, or span alignment.
- Use R13 v06's accepted development scorer v04 and preserve every historical scorer, checkpoint, feature cache, prediction lock, and receipt unchanged.
- No QUAL or protected-data contact; no backbone updates; no external teacher; no Phoenix, ALEX, QPS, GLiNER, OverGraph, or sibling-lab execution/transplantation; no production integration.
- Reuse frozen representations where possible. Any later feature extraction must first establish Phase A parity and run under its pinned environment.
- Developmental TRAIN-side validation/calibration and DEV-guided iteration are allowed; no model parameters are fitted directly to DEV targets. Repeated DEV results remain developmental exposure.

## Evidence recovered

See `receipts/SOURCE_RECOVERY_MANIFEST.json`. The Phase 0 report identifies mention decisions as the earliest end-to-end cap. The corrected v04 rescore reports K2 span/type F1 near 0.586 and complete-record F1 near 0.004 on 640 DEV documents. On one 16-root K2 seed-101 diagnostic subset, 180/360 gold mentions were selected; missed mentions clustered nearer the argmax boundary than sampled non-gold candidates. This supports a bounded I-A/I-B teaching intervention, not a threshold deployment or qualification claim.

## First developmental comparison

`protocols/IA01_MENTION_NEGATIVE_SAMPLING.md` prospectively specifies a matched 600-update comparison of uniform span-negative sampling against fixed partial-overlap hard-negative sampling. The V04 connected-component-disjoint TRAIN fit/calibration/validation split is generated without reading targets. It uses the existing K2 cache only after the cache file hash is independently checked against its receipt. Both arms have three paired seeds; no DEV target is used in training.

**Current status:** source tree and heavy-artifact directories created; local anchor hashes, checkpoint SHA, and the 10.34 GB pretrained feature-cache SHA match their receipts. The first V01–V03 allocations are preserved as preparation attempts. V04 is the current split because it allocates by connected source-root component, not raw root-ID count: 706 components become 494 fit, 106 calibration, and 106 validation components. B1 has only six components total (4/1/1), covering 12/3/3 documents; family-specific B1 results are therefore descriptive. B2–B8 each have 100 components (70/15/15). The train-only pack was rebuilt from V04 with 1,957 fit documents; semantic target reconstruction found zero alignment errors and every fit document has at least 64 partial-overlap negatives. No model fitting or DEV scoring has begun. GPU use remains serialized; CPU-side preparation may continue.

## Storage

- Source and small receipts: `experiments/kestrel-phase-i-perception-slope-v01/`
- Heavy artifacts: `D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01\`
- Historical source/data/checkpoint paths are references only; nothing under `experiments/ff-kestrel-00n/` is modified by this campaign.

## Current disposition

Phase I is active. The first task is to seal the TRAIN-only root partition and verify the frozen cache and source identities. Proceed to the matched fit only when these checks pass and GPU execution can be serialized. Phase II, qualification, canonical promotion, protected evaluation, and production remain closed.
