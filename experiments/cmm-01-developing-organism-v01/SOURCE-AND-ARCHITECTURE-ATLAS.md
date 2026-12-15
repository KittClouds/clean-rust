# Source and architecture atlas · Stage A in progress

**Scope:** source-faithful Sakana CTM/CMM/Plastic CTM specimens. This atlas describes source inspection only; it is not a parity or performance result.

## Pinned sources

Complete Git commit IDs and the previously reported source-blob cross-checks are recorded in [SOURCE-PIN-MANIFEST.json](SOURCE-PIN-MANIFEST.json). The source repositories are detached at those commits under `references/`. CMM source blobs exactly match the hashes recorded in the prior CMM audit. The original CTM source is separately pinned; it must not be conflated with the CMM repository’s CTM comparator.

## Directly observed source structure

### CMM

`models/cells/cmm.py` carries recurrent state as post-activation, raw rolling STM, persistent LTM, synchronization accumulators and prior synchronization. Each step builds pre-activation from input plus prior activated state; shifts raw STM; gives the STM/LTM concatenation to a memory transformer; consumes transformed STM through per-neuron `SuperLinear → GLU → LayerNorm`; then updates synchronization. The transformed STM is not returned as the next raw STM. The transformer includes a zero-valued sink value, residual attention and FFN paths; zero sink value alone is not an identity bypass.

In CMM `models/cells/ctm.py`, selected neuron-pair products update `alpha` and `beta` with learned exponential decay. The pre-normalized statistic is `alpha / beta`, followed by RMSNorm. Synchronization dimensionality is a selected subset of ordered pairs.

### Plastic CTM

`plastic-rnns/models/cells/ctm.py` uses a dense ordered-pair synchronization state when plasticity is enabled (`d_model²`), normalizes `alpha` by `sqrt(beta)`, then applies RMSNorm. The prior synchronization reshaped as a matrix is fed into PlasticLinear for the current recurrent transformation. PlasticLinear combines fixed and plastic weights, uses learned beta bounded in `(0,2)`, applies Frobenius normalization with epsilon and LayerNorm. The current synchronization then continues as recurrent/plastic state. These are separate readout and plastic-feedback responsibilities even though the same stored tensor supports both.

### Original CTM

The original CTM is separately pinned at `references/continuous-thought-machines`. Its source and cell-state behavior still require a targeted architecture reconciliation and numerical parity. Do not infer identity with either repository’s later CTM implementation from shared naming.

## Stage A smoke completed; parity remains open

The CPU-only cell smoke covers the original CTM, CMM-repository CTM, CMM, Plastic CTM and its nonplastic comparator. All five completed deterministic replay and finite-state checks. Independently coded synchronization recurrence checks returned zero max absolute error in float32 for these tiny source fixtures. The full receipt is [REFERENCE-PARITY-RECEIPTS.json](REFERENCE-PARITY-RECEIPTS.json).

The harness uses isolated namespace imports to load the exact source modules without executing broad upstream package initializers that import unrelated model families. It leaves the source files unchanged. This narrow harness is appropriate for cell smoke but does not validate each full repository package setup. It is not cross-implementation parity and not a paper benchmark reproduction.

## Required before architectural claims

- Reconcile source equations, tensor shapes, initialization, reset, update order, normalization, selected pairs and returned recurrent state for all three references.
- Establish fixed-seed stepwise forward and state parity, including reset/restoration and finite-difference or gradient checks where applicable.
- Preserve each source-faithful specimen separately from harmonized variants.
- Record dependency locks and any environment deviation; the official CMM lock resolves Torch 2.6.0, whereas Plastic RNNs resolves Torch 2.9.0. The active machine currently has Torch 2.11.0+cu128, which is not either pinned project environment.
- No benchmark, training, or numerical parity claim is yet recorded.
