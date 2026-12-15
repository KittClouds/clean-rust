# FF-ULTRABERT-OPPORTUNITIES

2026-10-14. Release inspection and engineering recommendation. No UltraBERT
weight download, remote-code import, GPU extraction, fitting, or benchmark execution.
The proposed FF-UB-00 screen remains a proposal, as in the supplied roadmap.

## Recommended first question

Can frozen UltraBERT-150M expose entity/relation binding, signed observable state,
and UNKNOWN from text through a small observer, where the existing LFM interface
needs structured facts and explicit identity coordinates?

Combine UB-01 and a small part of UB-02 into one screen. Keep 380M, the embedding
descendant, corruption, 32K context, multi-hop composition and evidence-provider
integration as conditional follow-ups. None is a current execution branch.

## What is verified about the release

All revisions below were resolved from Hub metadata and their configuration/code
files downloaded with `hf download --revision`. Weight tensors were not downloaded.

| Repository | Pinned revision | Encoder parameters | Shipped checkpoint parameters |
|---|---|---:|---:|
| dmis-lab/UltraBERT-150M | f821af159246ab4ac84669d42533281366bc55ab | 151,032,576 | 189,960,960 |
| dmis-lab/UltraBERT-380M | 7789071ca161cb99e03ec1006655d24ad8c1b0e1 | 377,537,536 | 429,966,336 |
| dmis-lab/UltraBERT-Embed-150M | 367d5343b5a0164d57b810cedf5de4b8983d5984 | 151,032,576 | 151,032,576 |

These encoder counts were calculated from the pinned configuration and reviewed
module definitions, then checked against Hub safetensors totals after adding the
MLM head where present. They are not counts measured by loading tensors. The paper's
152M/380M labels are approximate backbone sizes; the shipped MLM wrappers contain
additional untied prediction weights. Extraction should record download size,
wrapper peak loading memory and resident encoder size separately.

The release contains the low-mask MLM head; the high-mask head is absent. Reported
downstream encoder benchmarks use task-specific fine-tuning, so they do not establish
frozen-observer performance. The paper studies masking/head decoupling during
pretraining; corrupting a released model's inputs does not reproduce that intervention.

The embedding release is a contrastively trained descendant with checkpoint
averaging. Its packaged pooler is **CLS**, and its interface has task instructions.
Changing that model to mean pooling would be an additional interface intervention,
not a faithful comparison to its native embedding interface.

Primary sources:

- [Paper v1](https://arxiv.org/html/2610.15028v1)
- [150M card](https://huggingface.co/dmis-lab/UltraBERT-150M/tree/f821af159246ab4ac84669d42533281366bc55ab)
- [380M card](https://huggingface.co/dmis-lab/UltraBERT-380M/tree/7789071ca161cb99e03ec1006655d24ad8c1b0e1)
- [Embedding release](https://huggingface.co/dmis-lab/UltraBERT-Embed-150M/tree/367d5343b5a0164d57b810cedf5de4b8983d5984)

## Why this is the relevant Lexi comparison

The sealed expanded-bank acquisition reached 93.87% exact DEV root status
reconstruction and 98.01% UNKNOWN recall. However, it used typed observable facts,
public-schema clause queries, explicit identity coordinates and frozen LFM encodings
of symbols. It did not encode an entire world through the LFM backbone. Paired text
renderings collapsed to identical typed tensors. Those scores therefore cannot serve
as UltraBERT text-encoder parity numbers or evidence of causal-substrate superiority.

That construction remains useful as a structured-interface engineering reference.
The first UltraBERT question concerns the access step before it: extracting usable
relations from an observation text. It must use contextual world encodings, not
replace the small symbol table and attribute the resulting adapter score to BERT.

Verified reference artifacts:

- `C:/phoenix-target-overgraph/lexi-expanded-acquisition-20261003-v01/REPORT.md`
- `C:/phoenix-target-overgraph/lexi-expanded-acquisition-20261003-v01/ABI.json`
- `C:/phoenix-target-overgraph/lexi-expanded-acquisition-20261003-v01/SEAL-REPLAY.json`
- BANK-v3-expanded release identity:
  `720b5f077c9f72d7eded5b1216c93fb39839c1665de77247972fc658e2644b29`

Existing pinned LFM comparators are the causal 230M local checkpoint and
LiquidAI/LFM2.5-Encoder-230M at `0b649ad0c684378b03d4d8304f7577a662ab89bc`.
Their configuration files are present. Full checkpoint hashes and loading parity
must be revalidated for a new run. The old encoder loader documents an important
trap: load the MLM wrapper and take `.lfm2`, rather than silently accepting
randomly initialized weights from an incompatible AutoModel load.

## Proposed FF-UB-00 engineering shape

1. Start with UltraBERT-150M and the two existing 230M LFM substrates. Use the same
   observation text, public query, labels and family-disjoint training/evaluation
   identities. Frozen weights; generation and fine-tuning are unnecessary.
2. Test a small signed relation/state battery, including explicit absence versus
   UNKNOWN. Use only targets whose required evidence is in the permitted input.
   Do not promote conflict from a constant or diagnostic-only bank field.
3. Freeze one contextual surface: final nonpadding token plus final-layer masked
   mean over the complete observation/query sequence. A TRAIN-independent fixed
   projection to 256 dimensions allows identical linear and 256-to-64-to-output
   MLP observer budgets despite different native widths. Fit scaling on TRAIN only.
   This closes the tested surface on failure; it makes no universal capability claim.
4. Keep lexical/schema cue learners, random-initialized matching-backbone controls,
   and a deterministic observable parser/algebra reference. The deterministic
   reference is an instrument/engineering ceiling, not a learner that a neural
   model must somehow outperform when both reproduce the same decidable target.
5. Report per-operation accuracy/BA/macro-F1, UNKNOWN precision/recall and false
   certainty; renderer/renaming shifts; family-grouped intervals; extraction/readout
   time, cached bytes, peak memory and parameter counts. No composite score.
6. Stop or keep the simplest useful interface based on held-shift value over cheap
   learners and declared engineering cost. A clean parser solving the deployment
   format exactly is a valid result, not a reason to manufacture a neural victory.

### Data choice needs an honest scope

The existing expanded-bank text renderers serialize an explicitly typed observation
dictionary as reversible JSON-based lines. They are not free-form English. A screen
on those inputs would measure serialized-schema processing; the observation can
also be parsed exactly without a neural encoder.

For a useful English-grounding screen, the smallest new artifact would be a
versioned English projection of permitted observations, preserving the existing
semantic machinery and counterfactual families. Verify exposure/completeness and
target replay before contact. No new semantic corpus campaign is needed merely to
start an internal engineering comparison.

Reusing measured BANK TRAIN/DEV roots is engineering reuse, not untouched external
qualification. If the original proposal's fresh, independent world population is
required, generate and pin a separate release before scoring; renaming old worlds
does not supply independence. Existing `e0..e63` identifiers and unseen seed families
also do not automatically establish unseen entities or unseen semantic structures.
Rename/template holdouts must be constructed and recorded explicitly.

Subsequent BANK-v4 public-DSL engine work is present in the repository. This note
does not assume v3 is the program's latest bank or alter that work. The renderer,
observable boundary and semantics must match whichever release is selected.

## Implementation findings before GPU contact

The pinned source parses, has identical custom-code hashes across all three releases,
and shows no direct network/process/disk/eval calls in the simple static call audit.
This is bounded static inspection, not a security guarantee or runtime qualification.
Transformers Hub-kernel decorators are present; do not enable unaudited auxiliary
kernel downloads. Use `use_kernels=False`, pinned model/code revisions and local-only
loading after download. Inspect load diagnostics and reject missing/mismatched
encoder weights. Omitted task-head weights must be distinguished from missing
backbone weights.

The checked local environment has Transformers 5.17.0 and PyTorch 2.11.0+cu128.
It meets the base card's declared Transformers >=5 requirement, but the custom code
has not been imported here. The embedding wrapper additionally requires Sentence
Transformers >=6 and is outside the first run.

For non-FlashAttention execution, the custom code constructs dense local/global
attention masks. SDPA therefore does not make the entire implementation linear in
sequence memory. Start at <=2K tokens with measured batching; qualify 4K later.
Do not infer RTX 3080 32K feasibility from the advertised context limit. No silent
truncation of decisive evidence. Record overlength support before fitting.

Verify right-padding batch/unbatched parity, exclude padding in pooling, and use
the returned final normalized hidden state. A causal final position sees the entire
provided observation; local mention positions see prefixes. Neither native CLS nor
causal first-token behavior should be treated as a universal common control.

## Conditional follow-up order

- A useful 150M result can earn a fixed-surface Embed comparison, with native CLS
  pooling separated from matched pooling and matched prompts.
- A robust operation advantage can earn semantic-role corruption. Removing decisive
  evidence requires an UNKNOWN/unidentifiable target, not the original hidden truth.
- Width scaling to 380M and long context follow only a concrete residual/cost need.
- Four-valued evidence requires actual positive/negative evidence and source custody;
  the current three-valued clause-status bank cannot supply BOTH by relabeling it.

Bidirectional-versus-causal comparisons remain practical substrate/interface
comparisons. Different pretraining, architectures, pruning and capacities prevent
causal attribution to information flow alone. Attention locality is not temporal
availability: future observations stay excluded for online state estimates.

## Artifacts completed here

`C:/phoenix-target-overgraph/ultrabert-inspection-20261014-v01/` contains pinned
configuration/source snapshots, RELEASE-INSPECTION.json and STATIC-REVIEW.json.
All work is on C: NVMe. Historical data/checkpoints are unchanged. Protected truth
was not opened, and no UltraBERT weights or GPU runs were started.
