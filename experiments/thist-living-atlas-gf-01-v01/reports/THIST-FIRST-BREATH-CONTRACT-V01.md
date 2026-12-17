# THIST-FIRST-BREATH-CONTRACT-V01 (T00-B)

Campaign `thist-living-atlas-gf-01-v01` · Authority: proposed · Qualification: HOLD · Source inspection only. First Breath was not modified.

Sources read:

- `experiments/memory-ascent-ii-02d-native-vector-organ-v01/` (contract documents, plus crates `memory-ascent-vector` and `phoenix-turboquant-owned`)
- `program-infrastructure/orraenix-library-v01/src/numerical.rs` (host lane)
- `orraea-grand-foundation-v01/.../orraea-recall/src/plug.rs` (query plug)

## Answers to the GO's nine questions

| # | Question | Finding |
|---|---|---|
| 1 | Format, widths, bits | PHXTQ001. Rotation: permute-sign block Hadamard, 2 rounds, SplitMix64 seed, block = 2^trailing_zeros(d) (256 at d=768; 32 at d=96). Then a scalar Lloyd–Max codebook (2 or 4 bits) solved for N(0,1/d) and a per-row f32 scale. Codec dimension: any multiple of 8. Organ admission: 8–768, multiple of 8. |
| 2 | Unit vectors only? | **Codec: no.** `encode_vectors` normalizes each row internally and stores `scale = ‖x‖ / ⟨u, c⟩`, so the reconstructed self-score equals ‖x‖² exactly. **Organ admission: yes.** Rows and queries must be unit-L2 within 1e-4 and are refused otherwise, never silently normalized. |
| 3 | Query preparation / scoring | Query rotated (f32), then an **8-bit quantized lookup table** per 2-coordinate group (`build_lookup` → `quantize_group`, `stable_scale`). Score = `(bias + lut_scale · Σ lut[codes]) · row_scale`. Top-k by score, ties by row. |
| 4 | Reconstruction semantics / error guarantee | Reconstruction x̂ = scale·Rᵀc is deterministic: **not** an unbiased QJL estimator (no QJL in this crate). **No error guarantee is exposed.** The served score also carries the query-LUT quantization error on top of reconstruction error. The codebook approximates the Beta marginal by N(0,1/d), which the source labels an experimental boundary that is "close" only at 768 dimensions. |
| 5 | Exact acquisition / refinement | `refined` profile: exact rescore of a depth-D compressed shortlist, with `top_k ≤ D ≤ min(512, rows)`. The contract says it is **not a global exact top-k**. Exact backing is PHXEM001 f32, and refined activation verifies the full slab digest. |
| 6 | Overheads | Per row: 384 B codes + 4 B scale + 8 B id, plus header and 64-byte section alignment (measured ≈397 B/row). Codebook and rotation are derived from (bits, d) and not stored. Activation budget is 256 MiB (estimate). |
| 7 | SIMD | Scalar and AVX2 kernels with parity tests. Serial or Rayon execution, plus batch and block-local top-k variants. |
| 8 | Physical / logical costs | Activation verifies the whole compressed artifact (and exact slab when refined) before serving. The search scans all codes of the activated generation. |
| 9 | Read-only benchmark interface | `VerifiedQuantizedIndex::open_owned_bytes` accepts the live PHXTQ001 payload verbatim. THIST arm B1 searches the **actual live payload bytes** through the owned kernel. Also available: wire gateway and MCP `first-breath-mcp` (not used, to avoid touching the live host). |

## Can First Breath operate on centered reduced local coordinates?

- **Through the organ: no.** Centered coordinates z = Uᵀ(x−μ) are not unit vectors, so admission refuses them. Normalizing them would change their contribution to the ambient score. The organ's top-k (≤128) and shortlist (≤512) caps also prevent a complete per-chart scan, which merging across charts would need.
- **Through the codec: yes, approximately.** `write_quantized_artifact_new` accepts arbitrary finite rows of any multiple-of-8 width, and searching with p = Uᵀq returns an estimate of pᵀz. THIST arms B3/B5 use this route (per-chart indexes, center term added, results merged).
- **Certificate: not established.** The served estimate combines reconstruction error, LUT quantization error and a non-exact f32 rotation, and none of these is bounded in code. THIST therefore reports B3/B5 as **approximate only**. Certified compressed arms use a separate int8 coordinate codec (B2q8/B7q8) whose error ‖z−ẑ‖ is computed exactly per row.

Nothing in THIST is labelled First Breath unless it runs the live payload bytes (B1) or the unmodified owned codec (B3/B5, labelled "First Breath codec on reduced coordinates").

## Host lane (Workbench numerical_search)

`orraenix-library-v01/src/numerical.rs`:

- caps generations at 4,096 rows and `top_k` ≤ 128;
- filters denied sources before scoring;
- embeds the query through the plug (`EmbedQuery`) and rejects a space mismatch;
- supports `approximate` and `shortlist_exact_refined` (depth 1–512).

For Foxglove, the R03 host searches each of the 8 Hall generations ("depth per partition"). THIST's B1 merges per-generation results the same way.
