# FPI-00 Stage 0B.2B-II-S — Functional Interface Compatibility Declaration (`Gate 10`)

Declares exact architectural, interface, metadata, and operational requirements for every separated representation. **`P-only` (`R-P`) sufficiency is strictly relative to the contracted frozen `K_M11` reader and public `G1` frame — NOT a standalone context-free operator.**

| Layer / Requirement | `R-P` (`S001` `P-only`, `1,024 B`) | `R-Soft` (`60 B`) | `R-Hard` (`5 B`) |
|---|---|---|---|
| **Frozen Neural Weights Required** | **`C_omega: Linear(320, 15)` (`4,815` params = `19,260 B`)**; `core` unused at query time once `P` exists, though required if further plastic updates run (`43,457` params = `173,828 B`) | **`0 B` neural weights** | **`0 B` neural weights** |
| **Coefficient / Query Decoder** | `C_omega([0_64, vec(P_ctx0)]) -> softmax(5,3) -> compose_modular_probs` | Deterministic `compose_modular_probs` (`conv3`) | Deterministic `eval_affine` or `compose_modular_probs` |
| **Public Coordinate Interface** | Required on `Pop_G`: fixed `G1_lex_canonical` (`t, B_inv`, `36 B/ep`) mapping raw `x -> u` | Same `36 B` frame (or `243`-pushforward / inverse transport) | Exact inverse map `(w', b') -> (w, b)` (`36 B` frame) |
| **Operation Context Selector** | `ctx = 0` (`P_blocks[:, 0]`; inactive `ctx = 1` stays `0.0`) | N/A (single operation distribution) | N/A |
| **Contracted Initial State Reset** | `h=0`, `M_payload=0`, `M_meta=-1.0`, `P_ctx1=0`, `tick=0`, `handle_ledger={}`, `omega_cache=None` | Stateless per query | Stateless per query |
| **Omitted / Lost Information** | Support trajectory (`h_end, M_end`), future acquisition history provenance | All `P`-space plasticity/revision, support history, cross-coeff joint correlations | Same + all probability calibration (causes `>10` nats CLL on errors) |

## Autonomy Boundary

- `S001` (`R-P`) proves that **all episode-specific query-time computational identity needed by `C_omega` is carried inside `P_ctx0`** (`16 × 16` FP32 = `1,024 B`).
- `P_ctx0` does **not** operate independently of: (a) a weight-compatible frozen `C_omega` decoder (`19,260 B`), (b) the matching active context slot `ctx=0`, and (c) the compatible public `G1` canonical basis on arbitrary-basis inputs (`Pop_G`).
- Because `h` is zeroed cleanly in `S001`, Stage III same-checkpoint transplantation (`T0–T5`) can test transferring `P_ctx0` directly into a clean recipient state under matched `G1` frames — without needing to transplant `h` or `M`!
