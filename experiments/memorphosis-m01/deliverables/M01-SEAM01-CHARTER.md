# MEMORPHOSIS M01 · Seam I · MONOID Attention

**Campaign:** `memorphosis-m01-seam01-monoid-attention-v01`
**Qualification:** **`HOLD`**
**Predecessor:** MEMORPHOSIS M00 (immutable)
**Organism:** `D:\models\bonsai-2.5-heretic\Ternary-Bonsai-2.5-27B-Uncensored-Heretic-PTQ1_0-mtp.gguf` (`6,232,818,944 B`, SHA-256 `9b27a5d65c38ab6e2d0f8a16e04468ac1713176ee779d270dff33e4282d8c97f`)
**Hardware:** AMD Ryzen 7 5800X3D + NVIDIA RTX 3080 12 GiB (`70 SMs`, `912.1 GB/s` peak DRAM BW)

## Hypotheses & Disposition
- **MS-H01:** Breaking M00's 24-CTA context serialization repairs 16-layer attention latency across `64..8192`.
- **MS-H02:** Grouping 6 GQA query heads over 16 KiB shared-memory KV subtiles (`r=6`) strictly outperforms `r=1` and `r=3` once SM coverage saturates.
- **MS-H03:** Stage B monoid merge introduces linear `P` overhead, creating an empirical interior optimum (`C=64` up to `4096`, `C=128` at `8192`).
- **MS-H04:** Context-bucketed immutable CUDA Graphs preserve M00's graph replay advantage across arbitrary `L`.
- **MS-H05:** Multi-row causal `A6` (`b=2,4`) tested against register spills and negative-controlled honestly.
- **MS-H06:** A physical cost model fitted solely on `L in {128,512,2048} x C in {64,256,1024}` generalizes to held-out lengths and tiles.
