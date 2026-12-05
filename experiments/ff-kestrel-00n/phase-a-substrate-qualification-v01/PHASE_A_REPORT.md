# FF-KESTREL-00N — Phase A — Substrate Qualification

**Record status:** Proposed research evidence; registered separately in Kammi V3. This record is not a semantic capability qualification.
**Execution date:** 2026-11-28
**Execution identity:** local Codex / Lexi

## Scope and disposition

This phase checked the pinned UltraBERT substrate, its loader compatibility, deterministic FP32 inference, token-offset conversion, padding behavior, and the 2,048-token boundary. No semantic families or hidden labels were generated. No extraction head was trained. Phases B–D remain unstarted.

## Model and load

- Repository: `dmis-lab/UltraBERT-150M`
- Revision: `f821af159246ab4ac84669d42533281366bc55ab`
- Configuration declares Transformers `5.16.1`. Loading with the environment's `5.17.0` emitted a model-type compatibility warning. Pinning the declared `5.16.1` resolved it: `AutoModel` selected `UltrabertConfig` and `UltrabertModel`, `model_type=ultrabert`.
- Checkpoint contains 189,960,960 parameters. The loaded encoder has 151,032,576 parameters; the 38,928,384-parameter MLM head is excluded.
- Load report: zero missing encoder keys; no load errors; the only unexpected keys are `cls.weight`, `head.linear1.weight`, and `head.linear2.weight`, the expected unused MLM head.
- All encoder parameters were set `requires_grad=False` for the recorded inference reference.
- A fresh local hash audit caught a transcription error in the first draft of the `configuration_ultrabert.py` digest. The digest was corrected before Library registration; final verification matches all six pinned snapshot file identities. No checkpoint, model output, or scientific result changed.

## Frozen numerical reference

Canonical reference **R** is one pointwise packet per forward pass, no padding and no truncation, recording the FP32 `last_hidden_state` before pooling. Runtime: Transformers 5.16.1, PyTorch 2.11.0+cu128, NVIDIA GeForce RTX 3080, deterministic algorithms enabled, FP32 matmul precision `highest`, TF32 disabled, cuDNN benchmarking disabled, model in `eval()` and `inference_mode()`. Maximum accepted input is 2,048 tokens; future callers must reject longer inputs rather than silently truncate.

The same-shape repeat was bit-identical in-process. A fresh process reproduced the first reference output hash exactly. Two variable-length packets right-padded into one batch changed valid-token hidden values by a maximum absolute difference of `1.52587890625e-05` and `1.33514404296875e-05`, respectively. Separate CPU probing also found shape-dependent drift up to `2.1576881408691406e-05`.

This establishes numerical feature drift, not a decision change. Decision propagation cannot be measured until an extraction head exists. Before any operator qualification, hold a head and its scaler fixed, compare raw features, pooled features, logits, margins, argmax decisions, and complete-record outcomes under R versus each proposed batch shape.

## Interface checks

- Tokenizer: `GPT2Tokenizer`, right padding, pad ID `0`.
- UTF-8 byte-offset round trips passed on four probes covering accented letters, a currency symbol, a ZWJ emoji, and a combining mark. Preserve the tokenizer's repeated/overlapping offsets for combining marks; do not deduplicate them as a renderer shortcut.
- A 2,048-token FP32 input returned finite `[1, 2048, 768]` output.

## Limits

No semantic extraction capability, learned relation, entity-boundary quality, coreference behavior, attribution behavior, or end-to-end semantic record accuracy is established. The large upstream checkpoint remains identified by pinned revision and digest rather than copied into the indexed research folder. No training configuration or trained checkpoint exists yet.

The IDE-side registration uses Kammi V3 `namespace=research`, `authority_status=proposed`, with hash-bearing nodes and indexed local evidence paths. This is research artifact registration and Library indexing, not custody promotion. The 760 MB public checkpoint is represented by its pinned revision and digest, not duplicated in the indexed artifact folder.
