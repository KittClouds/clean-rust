# Exact Relationship Factorization & Lazy Parity Report (`Stage C1`)

## 1. Exact Factorization of `AQ0..AQ7` Without All-Pairs Materialization
| Rule | Phase B Eager Formulation | Stage C1 Demand-Driven Factorization | Complexity per Eligible Target |
|---|---|---|---|
| `AQ0` | Eager `BTreeMap<&str, Vec<usize>>` + all-pairs emit | Interned `exact_surf_id` -> `CsrPostings` (`Offline`) / `SlabPostings` (`Causal`) | O(postings for key) |
| `AQ1` | Eager `BTreeMap<String, Vec<usize>>` + all-pairs emit | Interned `lower_surf_id` -> `CsrPostings` / `SlabPostings`, skip exact surface match | O(postings for lower key) |
| `AQ2a` | O(N^2) sentence pair scan | Position-sorted local neighbor scan within `+-6 B` in same sentence | O(1) local neighbors |
| `AQ2b` | `BTreeMap<String, Vec>` acronym x multi-cap product | Compact unique witness acronym / multi-cap key tables + CSR postings | O(unique matching alias keys) |
| `AQ2c` | `BTreeMap<String, Vec>` surname x single-cap product | Interned `surname_id` -> `surname_full_csr` / `single_cap_csr` | O(postings for surname) |
| `AQ3` | O(N^2) sentence pair scan | Position-sorted local neighbor scan within `+-24 B` in same sentence | O(1) local neighbors |
| `AQ4` | O(N log N) containment (always skipped in register) | Pruned identically (`0` edges materialized) | O(0) |
| `AQ5` | `BTreeMap<String, Vec>` + `BTreeSet<&str>` per pair | Interned `head_first_id`/`head_last_id` CSR + zero-alloc stack subphrase check | O(head postings) |
| `AQ6` | O(128^2) with `BTreeSet<u32>` per candidate | Factorized by `head_norm: u32` (exact identity `hi == hj`) + `[u32; 4]` stack window | O(log W + same-head entries) |
| `AQ7` | Second eager pass over all `AQ0..AQ3` edges | Computed inline on-the-fly during enabled `AQ0..AQ3` probes; **needs ZERO excluded channels** | O(0) extra lookups |

## 2. Exact 486-Document Parity Verification (`DA-REG 326` + `DA-SELECT 160`)
| Verification Pair | Docs | Candidates Checked | Disposition Diffs | Prob Diffs (`>1e-11`) | Verdict |
|---|---:|---:|---:|---:|---|
| `DD3_CAP3_AT1_AT2_OFFLINE_vs_PHASEB_DR7_SP7_RG3_OFFLINE` | 486 | 245935 | 0 | 0 | ZERO_DIFF |
| `DD3_CAP3_AT1_AT2_CAUSAL_vs_PHASEB_DR7_SP7_RG3_CAUSAL` | 486 | 245935 | 0 | 0 | ZERO_DIFF |
| `DD3_CAP3_NO_STOP_OFFLINE_vs_PHASEB_DR7_SP7_RG3_OFFLINE` | 486 | 245935 | 0 | 0 | ZERO_DIFF |
| `DD3_CAP2_UNCAPPED_OFFLINE_vs_PHASEB_DR7_SP7_RG3_OFFLINE` | 486 | 245935 | 26 | 150 | DIFF_DETECTED |
| `DD3_CAP2_UNCAPPED_CAUSAL_vs_PHASEB_DR7_SP7_RG3_CAUSAL` | 486 | 245935 | 11 | 87 | DIFF_DETECTED |
- End-to-end zero-copy `ExactRecognitionEngine` -> `DD3_CAP3 + AT1 + AT2` on `W1_shortrun`: **0 decision diffs**.

## 3. Exact Stopping Expenditure Reduction (`486` Docs, `DD3_CAP3` Offline)
| Metric | `DD3_CAP3` (No Stop) | `DD3_CAP3 + AT1 + AT2` | Reduction |
|---|---:|---:|---:|
| Total P6 candidates | 245935 | 245935 | — |
| Admitted lookup attempts | 17786 | 17786 | — |
| `AT2_EXACT_ELIGIBILITY_EXIT` skips | 0 | 9100 (51.16% of admitted) | Lossless 0-diff |
| `AT1_EMPTY_BUCKET_EXIT` skips | 0 | 4516 | Lossless 0-diff |
| Postings entries examined | 151255 | 60626 | 2.49x fewer |
| Relationships derived on demand | 51084 | 18383 | 2.78x fewer |
| Lookup fanout (mean / p50 / p95 / p99 / max) | 8.83 / 5 / 32 / 60 / 76 | 7.36 / 5 / 22 / 38 / 63 | — |
| Corrections applied / Dispositions changed | 2191 / 409 | 2191 / 409 | Identical |

## 4. Verification of `AQ7` Channel Dependency (`DD4` = `AQ0 + AQ2 + AQ7`)
- In `acquisition/mod.rs` (lines 1463-1498), `AQ7` inspects only links already produced by active rules within `{AQ0, AQ1, AQ2, AQ3}` and flags conflicting frozen Pass-1 dispositions.
- Therefore, `DD4` (`AQ0 + AQ2 + AQ7`) derives `AQ7` strictly inline on `AQ0` and `AQ2` links with **zero dependence on excluded channels (`AQ1`, `AQ3`, `AQ4`, `AQ5`, `AQ6`)**.
- Note also: under `SP7`, `has_aq7_conflict` is only consulted as an extra abstention trigger under `SP4`; under `SP7`, competing hypotheses are enforced via the target's bucket `competing_hypotheses` and read-bundle `second_sup / best_sup >= conflict_ratio`.
