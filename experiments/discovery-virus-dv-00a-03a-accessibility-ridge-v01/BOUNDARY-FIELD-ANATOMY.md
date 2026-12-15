# Boundary Field Anatomy (`P1` Exhaustive & `P2` `DV-BF`)

**Campaign:** `discovery-virus-dv-00a-03a-accessibility-ridge-v01`  
**Receipts:** `artifacts/receipts/STAGE-B-PROPOSAL-ARMS.json`, `RESOURCE-FRONTIER.json`

## 1. Architecture & Prefix Reuse Math

- For document length $N$ tokens and max length $L = 6$, theoretical sentence-unclipped interval count is $M = LN - \frac{L(L-1)}{2}$ (`157,059` for Shortrun `N = 26,179`). With sentence boundaries enforced, Shortrun emits **`125,664`** valid intervals (`P1.0` enumeration = **`6.58 ms` p50**, `8.37 ms` p95).
- `DV-BF` precomputes token observation vectors $\psi(i)$ and cumulative prefix sums $P(i)$ in $O(N)$ (`65,584 B` flat model weight tables, `8,192`-dim start + end direct-indexed arrays), scoring intervals via $S(i, j) = a_i + b_j + \ell(j - i + 1) + h(i, j)$ where internal segment features use $F(i, j) = P(j+1) - P(i)$ in $O(1)$ per span.
- Zero capitalization or OOV exclusions: lowercase, rare, OOV, and ordinary-word spans remain eligible.

## 2. `BF0..BF5` Ablation (`AR_FRESH`, `960` Supported `1..=6` Entities / `1,040` Total)

| Arm | Mechanism | `AR_FRESH` Supported `1..=6` Acc | `AR_FRESH` Overall Acc | Cands / Doc | `P0` Lost | Lowercase `AR03` Acc | Nested `AR06` Acc |
|---|---|---:|---:|---:|---:|---:|---:|
| `BF0_STRUCTURAL_B02` | Deterministic shape/delim heuristic | `0.8333` (`800/960`) | `0.7692` (`800/1040`) | `11.58` | `80` | `0.0000` | `1.0000` |
| `BF1_START_END_0` | Learned `a_i + b_j` only (`tau=0`) | `0.1250` (`120/960`) | `0.1154` | `0.13` | `140` | `0.0000` | `0.0000` |
| `BF2_PLUS_LEN_0` | `BF1 + l(j-i+1)` (`tau=0`) | `0.2813` (`270/960`) | `0.2596` | `0.28` | `120` | `0.0000` | `0.0000` |
| `BF3_COHESION_0` | `BF2 + prefix h(i,j)` (`tau=0`) | `0.2813` (`270/960`) | `0.2596` | `0.28` | `120` | `0.0000` | `0.0000` |
| **`BF4_GATED_JOIN_B02`** | Gated endpoints `(a_i, b_j >= -2.6)` + `cal_B02` | **`0.6667` (`640/960`)** | `0.6154` | **`1.88`** | `80` | `0.0000` | `0.5000` |
| **`BF5_EXHAUSTIVE_CHEAP_B02`** | **Prefix-scored exhaustive `1..=6` + `cal_B02`** | **`0.9167` (`880/960`)** | **`0.8462`** | **`7.49`** | **`0`** | **`0.5000`** | **`1.0000`** |

## 3. Gated Joining (`BF4`) vs. Cheap Exhaustive Scoring (`BF5`)

Using **identical** `a_i`, `b_j`, `l`, and `h(i,j)` scores:
- On `R5_EXPOSED` (`320` entities), `BF4` recovers `320/320` (`100%`) at only `884` evaluated intervals (`668` cands, `1.39` cands/doc) vs `BF5` at `40,128` intervals (`3,528` cands).
- On the much harder `AR_FRESH` challenge (`AR01..AR12`), **`BF5` significantly outperforms `BF4`**: `BF5_B02` reaches **`91.67%`** (`960`-denom; `0.5000` lowercase, `1.0000` nested, `0` lost `P0`) vs `BF4_B02` at **`66.67%`** (`0.0000` lowercase, `0.5000` nested, `80` missed `P0`), because hard boundary gating prunes low-scoring lowercase starts before length/cohesion terms can rescue them. Meanwhile **`BF4` wins on pure latency (`22.86 ms` vs `34.74 ms` combined Shortrun p50; `19.05 ms` vs `35.59 ms` on `W8` high OOV)**.
