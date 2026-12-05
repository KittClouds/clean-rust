# FF-KESTREL-00N R13 — Developmental Frozen-Encoder Pilot

**Run:** `FF-KESTREL-00N-R13-DEV-PILOT-20261129-06`  
**State:** Prospective candidate freeze; developmental only  
**QUAL / protected data:** closed and unused  
**Model:** Phase A UltraBERT, revision `f821af159246ab4ac84669d42533281366bc55ab`

## Scope

This pilot measures whether a small learned extractor can use the frozen Phase A encoder on the provisional R13 teaching subset. It is not independent semantic qualification. The only model-facing content is raw English, token IDs and attention masks. Hidden generator state, family identity, targets, renderer metadata and candidate entities are excluded from encoder inputs. Targets are used only for training or scoring.

R13 v10/v6/v8 is a bounded, single-reviewer-audited provisional instrument. It is not exhaustively validated gold. B1 has only 18 unique TRAIN strings after exact deduplication; it is exploratory only and cannot support a stable family-level learning claim. B6 has repeated exact strings; TRAIN repetitions are collapsed only after target equivalence, while all DEV rows remain and are treated as correlated. B2–B5 and B7–B8 are eligible for developmental measurements, not formal qualification.

## Frozen split and input execution

TRAIN contains 2,793 unique exact UTF-8 texts representing all 800 source roots. DEV contains all 640 documents from 160 roots, 635 unique texts, with five repeated rows retained. No exact TRAIN/DEV text overlap was found. The frozen data receipt binds all inputs, targets, source maps, contracts and audit receipts.

Use the exact Phase A tokenizer and pinned Transformers 5.16.1 implementation. Encoder execution is FP32, deterministic algorithms on, TF32 off, eval/inference mode, singleton packet, no padding and no truncation; reject inputs beyond 2,048 tokens. Preserve the Phase A model checkpoint identity and output stream (`last_hidden_state`). Record every feature cache hash and provenance. Batch-shape execution is not part of the primary comparison.

## Comparison conditions

* **K0-Lex:** hashed word/character n-gram, token-position and candidate-length features with a fixed-budget trained linear readout. It receives the same tokenization and candidate enumeration but no contextual encoder states.
* **K0-Prior:** TRAIN majority/task-prior baseline; no fitting beyond counts.
* **K1-Random:** same encoder architecture and extraction heads, initialized from the pinned config with each declared seed, frozen before head fitting.
* **K2-Pretrained:** exact pinned Phase A weights, frozen, with the matched heads.
* **K3-LayerMix:** exact pinned weights, frozen; one trainable softmax over the embedding output plus transformer layer outputs, feeding the identical matched heads. It is a separately reported candidate; no encoder weight changes.

K1, K2 and K3 use the same head architecture, tokenization, candidate construction, loss terms, seeds and updates. Total added trainable parameters, including all task heads and K3's layer weights, must be below 10,000,000. Report actual counts. At least three seeds are mandatory: 101, 202 and 303.

## Fixed optimization budget

Use AdamW, learning rate `2e-4`, weight decay `0.01`, batch size 8 documents, gradient clipping at 1.0, no scheduler and exactly 600 optimizer updates per seed and learned condition. Use deterministic per-seed shuffles and a fixed negative-candidate sampler. No early stopping, checkpoint selection, DEV-driven hyperparameter changes, threshold tuning or candidate redesign. Preserve the final-step checkpoint. DEV is scoring-only. K0-Lex receives exactly 600 fixed minibatch SGD updates per seed; K0-Prior is fit from TRAIN counts only. All model/task losses and weights are fixed in the executable config before any model forward.

For span candidates enumerate every token-aligned contiguous span up to the frozen maximum width (32 tokens); do not truncate gold spans. Use exhaustive mention candidates and a fixed deterministic negative sampler for training. Coreference, semantic-record, attribute and evidence heads use the same shared token features and their registered candidate generators. No gold entities, gold spans or gold upstream records enter end-to-end inference. Gold-upstream scoring is a separately labeled diagnostic.

## Required measurements

Report per capability and per family, with TRAIN/DEV units and paired-root aggregation: exact span/type precision, recall and F1; mention-kind and unresolved-reference accuracy; coreference pair/partition accuracy and false-merge rate; directed/symmetric/reciprocal relation F1 and role reversals; multiargument event participant-role accuracy; polarity, modality, attribution and temporal-state accuracy; abstention/UNKNOWN; meaning-preserving and meaning-changing counterfactual consistency; evidence-span performance; complete-record exact accuracy. Report both gold-upstream diagnostics and predicted end-to-end extraction. Do not score unlabeled relations as negatives unless the R13 completeness policy explicitly permits it.

Record checkpoint and added parameter counts, optimizer updates, encoder forward passes, training wall time, inference latency (median/p95), CPU RAM, peak VRAM, feature-cache bytes, exact repeat stability, and singleton-versus-batched decision drift. All prediction files are sealed before DEV target scoring. DEV is development data, not a protected qualification set.

## Stop and interpretation rules

Any contract/hash mismatch, tokenizer alignment failure, non-finite output, parameter budget violation, leaked target/metadata in model input, or inability to reproduce the Phase A reference probe stops the affected lane. Preserve the failed receipt; do not repair against DEV. No QUAL generation, protected access, external teacher, auxiliary system, production integration or automatic formal qualification is permitted.

All conclusions are developmental. A K2 advantage over K1/K0 is evidence for a bounded pretrained-feature contribution on this provisional teaching distribution, not proof of broad linguistic extraction or operational suitability. K3 performance is not substrate attribution unless its matched controls support that claim.


## V02 pre-forward alignment correction

The first prospective config (v1) stopped at its tokenizer-only preflight: gold mentions aligned under the 32-token cap, but evidence alternatives reached 42 tokens. It made no encoder calls. Preserve that failed preflight. The v2 run keeps the 32-token mention candidate width and freezes evidence candidate width at 48 tokens, covering the measured maximum with six tokens of headroom. Training budgets, task inventory, data, seeds, optimization, thresholds, and model interface are unchanged. V2 is a new prospective run identity; no model output or DEV score informed this correction.


## V03 implementation and optimizer freeze

The executable comparison uses the same multi-task extraction heads for K0-Lex/K1/K2/K3. K0-Lex supplies fixed signed-hash BPE token-identity vectors and deterministic sinusoidal position features, with no contextual mixing or pretrained weights; it receives the same AdamW, batch size, seeds and 600 updates. The earlier v2 prose described a sparse logistic lexical classifier; that candidate was superseded before any encoder forward and is preserved as a planning artifact. V03 is the active run identity. The 12 public-schema predicate labels and TRAIN-derived role label vocabulary, task loss weights, candidate sampling limits, and fixed inference thresholds are frozen in the v3 JSON config.


## V04 exact-span freeze

The tokenizer-only alignment audit established exact token alignment for all 21,520 mention spans and 8,840 evidence spans across TRAIN/DEV when allowing only a one-character leading-whitespace boundary adjustment. Maximum mention width is 13 tokens and maximum evidence width is 42. V04 therefore fixes the mention span width at 32 and evidence width at 48, and gives evidence candidates two exact boundary variants (raw or trim one leading whitespace). No punctuation or other whitespace normalization is permitted. This was frozen before any encoder forward. V04 is the active run identity.


## V05 multi-record target support

A pre-model target census found a maximum multiplicity of two semantic records for one identical participant set and predicate (480 B7 TRAIN/DEV documents contain paired operational claims). A single tuple-predicate scorer with one attribute output cannot represent both records. V05 adds two learned instance slots with a training-only canonical ordering by evidence-start byte; the head predicts whether one or two slots are present and assigns each slot its own attributes and evidence. Maximum arity, candidate universe, tokenization, optimizer budget, seeds, thresholds, model weights and no-QUAL boundary are unchanged. The extra parameters remain below the declared 10M ceiling. This correction was made before any encoder forward.


## V06 implementation correction and freeze

The V05 implementation failed during pretrained feature-cache construction after the Phase A reference probe reproduced exactly. The pinned UltraBERT configuration declares 24 transformer blocks, and its `output_hidden_states` stream contains 25 tensors (embedding output plus all 24 blocks). V05 incorrectly expected 13 and committed no feature rows. That failed receipt and the partial cache are retained.

V06 implements the already-declared K3 method literally: the learned softmax mixes all 25 frozen states; K2 continues to use only the final hidden state. The matched extractor has 1,609,082 trainable parameters per lane; K3 adds 25 scalar weights (1,609,107 total), below the 10,000,000 ceiling. The data, seeds, optimizer, 600-update budget, thresholds, scoring contract, candidate construction, and no-QUAL boundary are unchanged. This is a prospective implementation correction before candidate training and scoring, informed by the pinned model configuration and the deterministic V05 shape failure.

One TRAIN text packet and the Phase A reference probe were forwarded in the failed V05 attempt. No targets were read by that attempt, no feature row was committed, and no optimizer update or candidate prediction occurred. V06 results remain developmental and the prior contact is retained in the exposure ledger. V06 is the active run identity.
