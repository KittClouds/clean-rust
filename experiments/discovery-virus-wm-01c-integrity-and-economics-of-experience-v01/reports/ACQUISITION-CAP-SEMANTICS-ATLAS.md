# Stage C0.2 Acquisition Cap Semantics Atlas (`CAP0` vs `CAP1`)

- **Campaign:** `discovery-virus-wm-01c-integrity-and-economics-of-experience-v01`
- **Frozen Sensing Generation:** `DVRVGEN2` (`877,755` B, SHA-256 `91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb`)
- **Natural Corpus:** `486` authorized docs (`326 DA-REG` + `160` clean `DA-SELECT`; `4` tainted CRAFT excluded; `1,285` Re2 M1 edges stripped)
- **Definitions:**
  - **`CAP0` (`UNRESTRICTED_ALL_PAIRS_EXACT_REFERENCE`):** Streaming/bucketed O(N)-RAM exact reference removing Phase B's `all_pairs_limit = 48` (`AQ0`/`AQ1`) and `576`-pair (`AQ2b`/`AQ2c`) truncations, with full `AQ7` conflict closure over unrestricted `AQ0..AQ3`.
  - **`CAP1` (`PHASE_B_BOUNDED_CAP48_CAP576`):** Phase B `acquire_witness_relationships_fast` switching to `+/-12` neighbor + top-6 `q` when `idxs.len() > 48` (`AQ0`/`AQ1`), and `+/-12` + first-4 when `|A|*|L| > 576` (`AQ2b`/`AQ2c`).
- **Semantic Disposition:** **`DECISION_LOSSLESS_ON_ALL_486_NATURAL_DOCS_WITH_EDGE_OR_SCORE_DRIFT_AND_POLICY_DIVERGENCE_AT_ADVERSARIAL_CAP_BOUNDARIES`**

## 1. Authorized Natural Corpus (`486` Docs: `326 DA-REG` + `160 DA-SELECT`)

| Slice / Comparator | Docs | Max AQ0 / AQ1 / AQ2b / AQ2c | Docs >Cap (`AQ0`/`AQ1`/`AQ2b`/`AQ2c`) | Docs w/ Edge Diff | Missing CAP1 Edges | Witness Bundle Diffs | Competing Hyp Diffs | AQ7 / Abstained Diffs | Correction Val Diffs (max `|Δz_t|`) | Decision Diffs (`ΔJ_F1`) |
|---|---:|---|---:|---:|---:|---:|---:|---:|---|---:|
| `DA-REG (326) · DR7_SP7_RG3_OFFLINE` | 326 | `27` / `27` / `8` / `77` | `0/0/0/0` | 0 | 0 | 0 (0 docs) | 0 | 0 / 0 | 0 (`0.000e0`) | 0 (`0.00 pp`) |
| `DA-SELECT (160) · DR7_SP7_RG3_OFFLINE` | 160 | `66` / `91` / `1` / `11` | `2/3/0/0` | 3 | 7475 | 71 (3 docs) | 0 | 8 / 0 | 0 (`0.000e0`) | 0 (`0.00 pp`) |
| `ALL 486 · DR7_SP7_RG3_CAUSAL` | 486 | `66` / `91` / `8` / `77` | `2/3/0/0` | 3 | 7475 | 106 (3 docs) | 0 | 7 / 0 | 0 (`0.000e0`) | 0 (`0.00 pp`) |
| `ALL 486 · DR_UNRESTRICTED_REF_OFFLINE` | 486 | `66` / `91` / `8` / `77` | `2/3/0/0` | 3 | 7475 | 206 (3 docs) | 0 | 8 / 0 | 0 (`0.000e0`) | 0 (`0.00 pp`) |

### Missing `CAP1` Edges by Rule on Natural Corpus (`DR7_SP7_RG3_OFFLINE`, 486 Docs)
- Total missing edges in `CAP1` vs `CAP0`: **`7475`** (`DA-REG`: `0` docs / `0` edges [AQ0=0, AQ1=0, AQ2=0, AQ7=0]; `DA-SELECT`: `3` docs / `7475` edges [AQ0=4554, AQ1=2890, AQ2=0, AQ7=31]). Extra edges in `CAP1`: **`0`**.
- Exact natural docs exceeding `CAP1` cap-48 (`3` docs, all `CRAFT_clean_6`): `atlas:document:craft-v5:14609438`, `atlas:document:craft-v5:16103912`, `atlas:document:craft-v5:16121255`.
- Additional non-all-pairs heuristic cap telemetry on 486 natural docs (`AQ5 raw_head_counts > 24` docs: `DA-REG = 82`, `DA-SELECT = 17`; `AQ6 cand_ctx >= 128` docs: `DA-REG = 296`, `DA-SELECT = 56`).

## 2. Synthetic Near-Cap Adversarial Boundary Suite (`47/48/49/64` & `575/576/577/600`)

| Fixture | Rule | Size / Product | Regime | Missing CAP1 Edges | Witness Bundle Diffs (`DR7`) | AQ7 / Abstained Diffs (`DR7`) | Correction Val Diffs (`DR7`, max `|Δz_t|`) | Decision Diffs (`DR7`) | Decision Diffs (`DR_UNRESTRICTED`) |
|---|---|---:|---|---:|---:|---:|---|---:|---:|
| `SYN_AQ0_M47` | `AQ0` | `M=47` | `AT_OR_BELOW_CAP` | 0 | 0 | 0 / 0 | 0 (`0.0000`) | **0** | **0** |
| `SYN_AQ0_M48` | `AQ0` | `M=48` | `AT_OR_BELOW_CAP` | 0 | 0 | 0 / 0 | 0 (`0.0000`) | **0** | **0** |
| `SYN_AQ0_M49` | `AQ0` | `M=49` | `ABOVE_CAP_TRUNCATED` | 1203 | 37 | 36 / 1 | 23 (`0.1387`) | **0** | **0** |
| `SYN_AQ0_M64` | `AQ0` | `M=64` | `ABOVE_CAP_TRUNCATED` | 2463 | 52 | 51 / 2 | 30 (`0.1241`) | **0** | **0** |
| `SYN_AQ1_M47` | `AQ1` | `M=47` | `AT_OR_BELOW_CAP` | 0 | 0 | 0 / 0 | 0 (`0.0000`) | **0** | **0** |
| `SYN_AQ1_M48` | `AQ1` | `M=48` | `AT_OR_BELOW_CAP` | 0 | 0 | 0 / 0 | 0 (`0.0000`) | **0** | **0** |
| `SYN_AQ1_M49` | `AQ1` | `M=49` | `ABOVE_CAP_TRUNCATED` | 131 | 37 | 36 / 0 | 23 (`0.0028`) | **0** | **0** |
| `SYN_AQ1_M64` | `AQ1` | `M=64` | `ABOVE_CAP_TRUNCATED` | 2463 | 52 | 51 / 0 | 30 (`0.0025`) | **0** | **0** |
| `SYN_AQ2B_23x25_575` | `AQ2b` | `23x25=575` | `AT_OR_BELOW_CAP` | 0 | 0 | 0 / 0 | 0 (`0.0000`) | **0** | **0** |
| `SYN_AQ2B_24x24_576` | `AQ2b` | `24x24=576` | `AT_OR_BELOW_CAP` | 0 | 0 | 0 / 0 | 0 (`0.0000`) | **0** | **0** |
| `SYN_AQ2B_1x577_577` | `AQ2b` | `1x577=577` | `ABOVE_CAP_TRUNCATED` | 1 | 1 | 0 / 0 | 1 (`0.0516`) | **0** | **1** |
| `SYN_AQ2B_24x25_600` | `AQ2b` | `24x25=600` | `ABOVE_CAP_TRUNCATED` | 24 | 24 | 0 / 0 | 24 (`0.6853`) | **24** | **24** |
| `SYN_AQ2C_23x25_575` | `AQ2c` | `23x25=575` | `AT_OR_BELOW_CAP` | 0 | 0 | 0 / 0 | 0 (`0.0000`) | **0** | **0** |
| `SYN_AQ2C_24x24_576` | `AQ2c` | `24x24=576` | `AT_OR_BELOW_CAP` | 0 | 0 | 0 / 0 | 0 (`0.0000`) | **0** | **0** |
| `SYN_AQ2C_1x577_577` | `AQ2c` | `1x577=577` | `ABOVE_CAP_TRUNCATED` | 1 | 1 | 0 / 0 | 1 (`0.0499`) | **0** | **1** |
| `SYN_AQ2C_24x25_600` | `AQ2c` | `24x25=600` | `ABOVE_CAP_TRUNCATED` | 24 | 24 | 0 / 0 | 24 (`0.6619`) | **24** | **24** |

## 3. Mechanism of Divergence & Phase C Contract

1. **Exact Parity At/Below Cap:** For every synthetic fixture at or below the cap (`M <= 48` for `AQ0`/`AQ1`, `|A|*|L| <= 576` for `AQ2b`/`AQ2c`), `CAP0` and `CAP1` produce **0** edge diffs, **0** witness diffs, **0** correction value diffs, and **0** decision diffs.
2. **AQ0/AQ1 Divergence Above `M = 48` (`M = 49, 64`):** `CAP1` truncates candidate links to `+/-12` neighbors plus top-6 by admission `q` (NOT by typing reliability `c_w` or competing hypothesis class). When a distant high-`c_w` minority-class witness sits outside both windows, `CAP1` drops its `AQ0`/`AQ1` edge (and its `AQ7` conflict edge). Although `ExactWitnessRegister`'s `BUCKET_DIRECT_SURFACE_MATCH` fallback recovers bucket-retained surface witnesses, it assigns strength `0.95` instead of `1.0` (`AQ0`) or `0.94` (`AQ1`), shifting witness scores/ordering and causing exact correction value and decision diffs.
3. **AQ2b/AQ2c Divergence Above `|A|*|L| = 576` (`577, 600`):** Because acronyms/surnames and their long forms live in *different* `surface_key` buckets, `BUCKET_DIRECT_SURFACE_MATCH` cannot recover pruned `AQ2` edges at all. When authoritative typed long-form witnesses occur outside the `+/-12` and first-4 windows (and deferred `EntityTypeUnknown` spans occupy `l_srcs`/`f_srcs` because `CAP1` filters only `admitted_post_bc1 && q >= 0.24`), `CAP1` drops the witness completely, producing `48` total adversarial decision diffs across the above-cap synthetic suite.
4. **Phase C Semantic Contract:** Phase C (`C1` `DD1..DD4`) MUST explicitly declare whether an exact-parity arm targets `CAP0` (streaming all-pairs) or `CAP1` (Phase B operational cap-48/576) — they are distinct policies above adversarial cap boundaries even where natural 486-doc decision diffs are `0`.
