# LAYER-AND-HOOK-MAP · `LiquidAI/LFM3-1.7B-Base` (`fpi-00-frozen-plastic-interface-v02`)

- **Model Snapshot:** [ff-lfm3-00/model](file:///C:/code%20land/clean-rust/experiments/ff-lfm3-00/model) (`1,728,801,536` backbone parameters, `hidden_size = 2048`, `num_hidden_layers = 24`, `intermediate_size = 7680`, `conv_L_cache = 7`, `sliding_window = 256`, `vocab_size = 128000`)
- **Precision Separation:**
  - **Stored weights (`model.safetensors`, `3,457,635,448 B`):** `bfloat16` (`sha256: 61a3f541d65b03a2180d08964bf0d55e349463a2706032814d455ae046bc8b59`)
  - **Actual forward-pass precision:** `torch.bfloat16` (`eval()`, `requires_grad = False`, `use_cache = False`, `batch_size = 1`, zero padding)
  - **Exported feature cache precision:** `float32` (`lfm3_unique_features_f32.npz`, `44,245,968 B`, `sha256: bca26c6a3720dc5d576e9acd6263c017ac0c06b43b2ba91edbaf9d1be891442c`)
- **Transformers 5.17 Shim:** `configuration_lfm3.Lfm3Config` RoPE key normalization shim + restoring explicit `config.json` `layer_types` (`"conv"`, `"full_attention"`, `"sliding_attention"`) and native PyTorch `nn.Conv1d` (`triton_forced_disabled = true`, no `tcc.exe`).

---

## 1. Full 24-Layer Architecture & Hook Coordinates (`modeling_lfm3.py:748-765`)

In `Lfm3Model.forward`:
- `layers[0..23]` run sequentially, where `layers[13]` (`1`-based Layer `14`) is `"conv"`, `layers[14]` (`1`-based Layer `15`) is `"full_attention"`, and `layers[23]` (`1`-based Layer `24`) is `"conv"`.
- **Crucial post-Layer-24 distinction (`modeling_lfm3.py:760`):** `self.embedding_norm(hidden_states)` applies final RMSNorm *after* `layers[23]` to produce `BaseModelOutputWithPast.last_hidden_state`.

| Logical Hook Name | 1-Based Index | 0-Based / Module Path | Layer Type | Hook Parity vs `output_hidden_states=True` | Extracted Vectors (`2048`-dim) |
|---|---|---|---|---|---|
| `L14_conv` | Layer 14 | `model.layers[13]` | `conv` | `max_diff = 0.0` (`hidden_states[14]`) | `L14F` (last token), `L14Q` (query-span mean) |
| `L15_global` | Layer 15 | `model.layers[14]` | `full_attention` | `max_diff = 0.0` (`hidden_states[15]`) | `L15F` (last token), `L15Q` (query-span mean) |
| `final_norm` | Post-Layer 24 | `model.embedding_norm` | `RMSNorm` | `max_diff = 0.0` (`last_hidden_state`) | `M_final` (sequence mean), `F_final` (last token) |

---

## 2. Public Span Boundary Rules (`No Oracle Spans`)

For every formatted public string:
- Visible: `Observation: {observation}\nQuery: {query}\nCandidates: {c0}, {c1}, {c2}.`
- Unobserved / Query-only: `Observation: None.\nQuery: {query}\nCandidates: {c0}, {c1}, {c2}.`
- Query-span boolean mask `q_mask` selects non-special tokens with non-empty `(offset_start, offset_end)` overlapping strictly `[qry_char_start, qry_char_end]`, excluding special tokens (`BOS`) and candidate enumerations. Verified deterministic dual-pass reproducibility `max_abs_diff = 0.0` across all 6 extracted tensors (`32` pilot events × `2` passes).
