# ORRÆNIX Consolidation — Phase A Exit Disposition & Complete Matched Baseline (V03)

- **Commission:** `OWNER-GO-ORRAENIX-CONSOLIDATION-ABC-V01`
- **Status:** **PHASE A COMPLETE — GATE A PASSED**
- **Date:** 2026-12-12
- **Live Services Untouched:** Port `4196` (`KammiLinkGatewayV01`, PID `35044`), `KammiCloudflareTunnelV01`, live store, and live credentials remain untouched.

## 1. Gate A Verification Summary

| Requirement | Disposition | Primary Receipt |
|---|---|---|
| R0 Disk & diagnostic reconciliation | **PASS** (`18.127 GiB` / `32 GiB` cap; `16.8 KiB` logs / `2 GiB` cap) | `receipts/R0-RESUMPTION-PREFLIGHT-V01.json` |
| A1 Source provenance binding | **PASS** (`SOURCE-REPRO-BUILD-V02` built `8c9d994e...`, matched deployed `bd9ee4b6242a` **11/11** queries bit-for-bit + **3/3** security controls) | `receipts/SOURCE-PROVENANCE-BINDING-V01.json`, `receipts/PARITY-SOURCE-REPRO-VS-INCUMBENT-V02.json` |
| A2 Exit-code ambiguity fix | **PASS** (resolved Windows `TerminateProcess(1)` on healthy running child via `gateway_control.py`; `alive_before_stop=true`, `unexpected_exit=false`) | `harness/gateway_control.py`, `receipts/PARITY-GOLDEN-INCUMBENT-V02.json` |
| A3 Route, MCP, auth & task census | **PASS** (`16 UNIQUE`, `15 DUPLICATED`, `3 UNUSED`, `0 UNKNOWN` across all HTTP/MCP/background tasks vs 36 ORRÆNIX Workbench R02 tools) | `reports/RESPONSIBILITY-CENSUS-V01.md`, `receipts/RESPONSIBILITY-CENSUS-V01.json` |
| A4 Exact parity suite + actual-output negative controls | **PASS** (`11/11` multi-mode queries + `401` auth + revocation redaction `7` + `6/6` actual-output bit-flip/swap/missing-row/malformed controls) | `receipts/PARITY-GOLDEN-INCUMBENT-V02.json`, `receipts/PARITY-CHECKER-ACTUAL-CONTROLS-V01.json` |
| A5 Matched incumbent baseline (idle, warm 1c/4c, peak WS, publication) | **PASS** (see scorecard below) | `receipts/IDLE-BASELINE-INCUMBENT-V01.json`, `receipts/WARM-BASELINE-INCUMBENT-V02.json`, `PUB-V02-phase-a-one-span-corrected-01.json` |
| A6 Component memory anatomy & model floor | **PASS** (exact per-component private/WS breakdown + 1-miss `35.0 ms` / 4-miss `137.9 ms` embedding floor) | `receipts/MEMORY-ANATOMY-BASELINE-V01.json` |

## 2. Matched Incumbent Baseline vs Targets (`bd9ee4b6242a`, `36,204` spans)

| Metric | Incumbent Baseline (Isolated Copy) | Target | Gap / Root Cause |
|---|---:|---:|---|
| **Idle private memory** (600 s idle + 60 s max) | **1,116.67 MiB** (live w/ refresh: `~2.15–2.54 GiB`) | `≤ 150 MiB` | `7.4×` over; `release_idle_embedder` refuses whenever serving engine is loaded, and `hybrid_loop` requires `last_finished > 0` |
| **Warm private memory** (3 runs, 1c & 4c) | **1,236.03 MiB** | `≤ 750 MiB` | `486 MiB` over; `Wild02RuntimeState` consumes **577.91 MiB** (53.6%), `corpus_snapshot` `97.13 MiB`, `qps_index` `101.14 MiB`, `C2MetadataCache` `~120.8 MiB`, ONNX model `180.93 MiB` |
| **Peak working set** (query-only / pub build / swap overlap) | **1,301.70 MiB** (query) / **1,948.86 MiB** (1-span pub) / **2,298.51 MiB** (open overlap) | `≤ 1,280 MiB` (`1.25 GiB`) | Exceeded on query-only, pub build, and reload overlap due to non-mmap WILD-02, full-file `fs::read` hashing, and redundant serialization |
| **Small update publication (1 span)** | **615.95 MB** / **39.81 s** wall (`23.20 s` build) | `≤ 10 MB` / `≤ 3.0 s` | `61.6×` size, `13.3×` time; rewrites entire 36,205-span generation (`wild02_graph.phxw2` alone = `292.47 MB`), re-reads/re-parses all 3,764 files from disk |
| **Warm hybrid TQ4 latency / throughput (1-client)** | p95 max **210.58 ms** / min **6.078 req/s** | `≤ +5%` p95 (`≤ 221.11 ms`) / `≥ 5.774 req/s` | Baseline guardrail anchored |
| **Warm hybrid TQ4 latency / throughput (4-client)** | p95 max **234.35 ms** / min **21.210 req/s** | `≤ +5%` p95 (`≤ 246.07 ms`) / `≥ 20.150 req/s` | Baseline guardrail anchored |
| **Warm hybrid Exact latency / throughput (1-client)** | p95 max **196.24 ms** / min **6.437 req/s** | `≤ +5%` p95 (`≤ 206.05 ms`) / `≥ 6.115 req/s` | Baseline guardrail anchored |
| **Warm hybrid Exact latency / throughput (4-client)** | p95 max **207.60 ms** / min **22.886 req/s** | `≤ +5%` p95 (`≤ 217.98 ms`) / `≥ 21.742 req/s` | Baseline guardrail anchored |

## 3. A6 Component Memory Anatomy & Physical Floors (`MEMORY-ANATOMY-BASELINE-V01.json`)

| Stage / Component | Cumulative Private (MiB) | Delta Private (MiB) | Cumulative WS (MiB) | Peak WS (MiB) |
|---|---:|---:|---:|---:|
| `00_process_start` | `0.76` | `+0.76` | `4.08` | `4.08` |
| `01_after_onnx_model_load` (EmbeddingGemma 300M Q4) | `177.49` | `+176.73` | `198.73` | `359.82` *(182 MiB spike from `fs::read` hashing ONNX!)* |
| `02_after_onnx_first_inference` | `181.69` | `+4.20` | `204.49` | `359.82` |
| `03_after_corpus_snapshot_load` | `278.82` | `+97.13` | `287.30` | `359.82` |
| `04_after_phxe1_tq4_tq2_mmap` | `279.08` | **`+0.26`** | `417.48` | `417.48` |
| `05_after_qps_index_build` | `380.22` | `+101.14` | `515.79` | `748.14` |
| `06_after_wild02_load` | `958.13` | **`+577.91`** | `1,045.23` | `1,288.23` |
| `08_steady_single_loaded_gen_plus_embedder` | `1,078.96` | `+120.83` (`C2MetadataCache` + maps) | `1,155.28` | `2,298.51` *(after 2-gen overlap)* |

- **Physical Model-Only Floor:** `181.69 MiB` private (warm, ONNX session resident).
- **Physical Embedding Inference Floor:** `35.04 ms` (1 span), `137.87 ms` (4 spans) — confirms `≤ 3 s` small-update build target is completely achievable with **> 20×** margin!
- **Single-Channel Latency Anatomy:** `qps_l0` = `4.05 ms`, `exact_gemma300_q4` = `43.53 ms`, `wild02` = **`134.67 ms`** (WILD-02 is both the #1 memory owner AND the #1 query latency bottleneck!).

## 4. Phase B Authorization

Gate A is satisfied. Proceeding autonomously through Phase B treatments (B1 → B2 → B3 → B4/B5 → B6) inside the isolated `D:\orraenix-consolidation-phase-a-20261212-v01\candidate-src` workspace.
