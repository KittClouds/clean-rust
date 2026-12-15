# NEON-STANDALONE — Research Charter & S00 Reference Execution Record

**System Identity:** `NEON-STANDALONE`  
**Phase Status:** `NEON_STANDALONE_S00_GO` (Complete) / `NEON_STANDALONE_S01_DESIGN_ONLY` / `FRESH_QUALIFICATION_HOLD`  
**Phoenix Integration Boundary:** `PHOENIX_REVC_INTEGRATION_CLOSED` / `PHOENIX_GATE_C_NOT_AUTHORIZED` / `PHOENIX_INCUMBENT_UNCHANGED` (`loopus-qwen35-08b-2026-10-02` at commit `4daf48d04c9930255f2df05139f97343cc0c0f04`; [PRE_CANARY_GATE_RECEIPT_v1_4.md](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/PRE_CANARY_GATE_RECEIPT_v1_4.md))

---

## 1. Scientific Mission & Problem Formulation

> **Mission:** Discover, characterize, and exploit the relationships between queries and information objects that make those objects useful for a specified retrieval operation, including cases with little or no lexical overlap.

$$\text{Semantic proximity} \neq \text{Semantic equivalence} \neq \text{Task relevance}$$

Rather than reducing retrieval to scalar token-bag similarity or an uncontextualized synonym lookup $S(a, b) \to [0, 1]$, `NEON-STANDALONE` studies a typed contextual transport and compatibility operator:

$$\mathcal{T}(a, b \mid q, c, r, o) \to [p_{\text{equivalence}},\, p_{\text{specialization}},\, p_{\text{generalization}},\, p_{\text{alias}},\, p_{\text{operational}},\, p_{\text{association}},\, p_{\text{contradiction}},\, p_{\text{unrelated}}]^\top$$

and operator compositions over independently characterized channels:

$$R_E \circ (R_L \cup R_T \cup R_S \cup R_G)$$

explicitly tracking marginal utility $\Delta_i(S) = U(S \cup \{i\}) - U(S)$, Pareto resource efficiency $\mathcal{F} = \{(\text{Quality}, \text{Latency}, \text{Memory}, \text{Compute})\}$, and future set-valued multi-evidence selection ($S^* = \arg\max_{S \subseteq D,\, \sum \text{Cost}(d) \le B} U(q, S)$).

---

## 2. Program Boundaries

- **Phoenix Boundary:** `phoenix-native/` is frozen relative to Neon (`phoenix-lexical-qps` V2.01 unchanged; `QpsRevCStagingConfig::default()` disabled OFF; zero continuous shadow or user-visible canary).
- **Experimental System Boundaries (Independent Separation Preserved):**
  - `Neon`: Discover and select potentially useful information.
  - `Frizz`: Ground proposed interpretations in documentary evidence.
  - `Kammi`: Maintain workflow, knowledge state, and authority boundaries.
- **WITNESS / Protected Evaluation Boundary:** Zero WITNESS or `held_out` / retired `BEIR HELD_OUT` evaluation partitions may be accessed or reused.

---

## 3. Standalone Extraction & Frozen-Reference Parity (`NEON-S00`)

`experiments/neon-standalone/` is a self-contained Rust workspace with **zero Cargo or runtime path dependencies on `phoenix-native/`**:
- [crates/neon_lexical_substrate](file:///c:/code%20land/clean-rust/experiments/neon-standalone/crates/neon_lexical_substrate/Cargo.toml): Byte-identical copy of the `14` pure Rust modules from `phoenix-lexical-qps/src/*.rs` (verified in [NEON-ARTIFACT-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-ARTIFACT-MANIFEST.json)).
- [crates/neon_revc_reference](file:///c:/code%20land/clean-rust/experiments/neon-standalone/crates/neon_revc_reference/Cargo.toml): Standalone reconstruction of frozen `A123_Combined_CPU`, `T4` (`l0_len < 10 || top1_idf_cov < 0.85`), `RevC` guard (`rev_c_safety`), `FastDocGuardIndex`, `FastQueryGuardPlan`, and `merge_m1_indexed_bounded_lazy` (`k_lock=8, scale=0.50`), plus [neon_revc_parity.rs](file:///c:/code%20land/clean-rust/experiments/neon-standalone/crates/neon_revc_reference/src/bin/neon_revc_parity.rs).

### Verified S00 Parity Results ([s00_frozen_revc_parity.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s00_frozen_revc_parity.json), SHA-256 `3eddd67b0334d527257c18e03a19b2ae4f3809e0d8ea7981627e32a943982c32`)
- **Exposure guard:** Strictly opened material only (`zero_protected_access: true`); refuses any `validation`, `held_out`, `heldout`, or `witness` path.
- **Standalone unit suites:** `31 / 31` passed (`neon_lexical_substrate`) + `11 / 11` passed (`neon_revc_reference`).
- **Diagnostic suites (`neon_revc_parity`):**
  - `20`-case `RevC` compound-identifier suite: **`20 / 20` pass**, `0` fast-vs-naive mismatches.
  - `48`-case opened `It3` safety suite: **`0` unauthorized**, `10` positive retrieved, `0` fast-vs-naive mismatches.
  - `36`-case opened `It0` adversarial suite: **`0` unauthorized**, `8` positive retrieved, `0` fast-vs-naive mismatches.
- **Full `10,363`-query Opened BEIR DEV Bit-Exact Parity (`arguana` `831`, `quora` `8,884`, `trec-covid` `30`, `scidocs` `618`):**
  - `0` fast-vs-naive mismatches (`eager`, `lazy100`, `lazy10`) across all `10,363` queries.
  - Standalone `L0_literal`: `rel@10 = 9,586`, `rel@100 = 13,489`, `Hit@10 = 0.754801`.
  - Standalone `It3_RevC`: `triggered = 6,145` (`59.30%`), `rel@10 = 9,819` (`+233` net, `+245 / -12`), `rel@100 = 13,811` (`+322` net, `+346 / -24`), `QNP@10 = 686`, `QNP@100 = 8,736`, `Hit@10 = 0.773811`.
  - Non-Quora combined (`1,479` q): `565` triggered (`38.20%`), `rel@10 = 1,054` (`+3` net), `rel@100 = 2,829` (`+35` net), `ArguAna` = `+0` net (`831` q).

### Exact Standalone Replay Commands (PowerShell, `--offline`)
```powershell
$env:CARGO_TARGET_DIR = "D:\cargo-targets\phoenix-contextual-retrieval-00-probe"
cargo test --manifest-path "c:\code land\clean-rust\experiments\neon-standalone\Cargo.toml" --offline
cargo run --release --manifest-path "c:\code land\clean-rust\experiments\neon-standalone\Cargo.toml" --bin neon_revc_parity --offline
```

---

## 4. Document Index & Stage Roadmap

1. [NEON-RESEARCH-ANCESTRY.md](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-RESEARCH-ANCESTRY.md) — Artifact-first history from universal synonym seeds & `FF-UB-26..53` through `It0`–`It3` & Phoenix `v1.4`.
2. [NEON-NEGATIVE-DATA-LEDGER.md](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-NEGATIVE-DATA-LEDGER.md) — Complete preserved register of negative results & evaluator confounds (`NEG-01`..`NEG-12`).
3. [NEON-CONSTRAINT-PROVENANCE.md](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-CONSTRAINT-PROVENANCE.md) — Separation of removable Phoenix product constraints vs. intrinsic mechanistic limits.
4. [NEON-S01-EXPERIMENTAL-DESIGN.md](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S01-EXPERIMENTAL-DESIGN.md) — Proposed `S01` (`Arms A–G`) ceiling & constraint-release protocol (**design only, awaiting review**).
5. [NEON-ARTIFACT-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-ARTIFACT-MANIFEST.json) — SHA-256 hashes, source provenance mappings, and parity verification receipts.

**Conditional Future Horizons (All Strictly Blocked Pending Gate Triggers):** `S01` -> one justified branch from `S02-A` (Discovery), `S02-B` (Selection), `S02-C` (Structure), or `S02-D` (Discrimination) -> `S03` (Channel Composition) -> `S04` (Resource Atlas) -> `S05` (Multi-Evidence) -> `S06` (Independent Fresh Qualification).
