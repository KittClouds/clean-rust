# State Serialization & Lifecycle Resource Frontier (`Gates 10 & 12`)

## 1. Explicit Canonical Serialization & Continuation Parity (`Gate 10`, `24` Episodes at Step 4)
State at support boundary `4` (`S_4 = (e_4, d_4)`) was serialized via `serialize_seam_state`, the in-memory organ reference destroyed (`del m_orig`), a fresh organ instantiated and loaded strictly from on-disk checkpoint bytes, `deserialize_seam_state` invoked with header checksum verification (`expected_op_sha256`), and subsequent steps `5..8` executed and compared against an uninterrupted run:

| Arm | Dormant Packet (`Bytes`) | Active RAM (`Bytes`) | `max |e4_rest - e4|` | `max |d4_rest - d4|` | `max step-4 Q diff` | `max step-8 Q diff` | `max step-8 e diff` | Ser / Deser (`ms/ep`) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `F16` | `126` | `104` | `0.0` | `0.0` | `0.0` | `0.0` | `0.0` | `0.00318 / 0.00560` |
| `F0` | `62` | `40` | `0.0` | `0.0` | `0.0` | `0.0` | `0.0` | `0.00397 / 0.00639` |
| `J16` | `1054` | `1032` | `0.0` | `0.0` | `0.0` | `0.0` | `0.0` | `0.00489 / 0.00603` |
| `J0` | `990` | `968` | `0.0` | `0.0` | `0.0` | `0.0` | `0.0` | `0.00421 / 0.00590` |

## 2. Complete Lifecycle Footprint vs Exact Mathematical Baselines (`Gate 12`)
Every byte of frozen operator weights, dormant packet, active working memory, and deterministic external validator (`192 B` after `8` public observations) is billed explicitly alongside two-seed `Fresh_Canon_Full_108` accuracy and exact posterior KL regret:

| Architecture | Params | Operator Ckpt (`B`) | Dormant Pkt (`B`) | Active Tensor (`B`) | Ext Validator (`8 ev`) | `8-step + 16-qry` (`ms/ep`) | `Canon_108` Step-8 Acc | Step-8 KL Regret |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `F16` | `48459` | `196825` | `126` | `104` | `192` | `0.5753` | `0.337963` | `1.100048` |
| `F0` | `48451` | `196749` | `62` | `40` | `192` | `0.5370` | `0.334491` | `1.099560` |
| `J16` | `48150` | `195673` | `1054` | `1032` | `192` | `0.3984` | `0.305845` | `1.107675` |
| `J0` | `48294` | `196237` | `990` | `968` | `192` | `0.3336` | `0.298611` | `1.110067` |
| `Matched_M11` | `48272` | `201077` | `1280` | `1664` | `192` | `1.2621` | `0.338831` | `1.104162` |
| `Exact_GF3_30B` | `0` | `0` | `30` | `30` | `0` | `—` | `1.000000` | `0.000000` |
| `Exact_Joint_Bayes_972B` | `0` | `0` | `972` | `972` | `0` | `—` | `1.000000` | `0.000000` |

## 3. All-Attempt Persistent Resource Ledger Summary
- **Total Billed Attempts:** `11` (`5` succeeded, `6` failed schema/preflight/verifier script invocations — every attempt billed into `cumulative_all_attempts_ledger.jsonl`, `RESOURCE-LEDGER.json`, and `RESOURCE-LEDGER.jsonl`).
- **Cumulative CPU Time:** **`328.4062 s`** / `1,800.0 s` ceiling (**`1,471.5938 s`** headroom remaining).
- **10-Fit Neural Training Cost:** `283.6407 s` (fit loop only; `287.1406 s` process attempt total vs `559.38 s` preflight projection).
- **Memory & Threadpool Compliance:** Min host available RAM across all `11` attempts = `7,901.38 MiB` (`>= 2,048 MiB` floor); max incremental RSS = `144.4102 MiB` (`<= 2,048 MiB` cap); `all_win32_dll_threadpools_le_2 = true` across every attempt.
