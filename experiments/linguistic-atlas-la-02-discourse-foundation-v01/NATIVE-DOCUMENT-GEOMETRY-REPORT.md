# LA-02 · Native Document Geometry Report

**Principle (Section 10):** Preserve genuine paragraph boundaries where present in source text; NEVER fabricate paragraph breaks or concatenate unrelated sentences (`LA2-NC17`).

| Partition / Source | Docs | `ORIGINAL_SOURCE_BYTES` & `original_paragraph_geometry` | `RECONSTRUCTED_TOKEN_BYTES` & `reconstructed_sentence_sequence` | Mean Pars / Doc | Mean Sents / Doc | Mean Tokens / Doc |
|---|---:|---:|---:|---:|---:|---:|
| **`DA-REG` (`GUM + LitBank`)** | `326` | **`326` (`100%`)** | `0` | `41.4` | `65.7` | `1343.0` |
| **`DA-ACQ`** | `491` | `31` (`CRAFT`) | `460` (`Re-DocRED`) | `7.5` | `30.6` | `605.9` |
| **`DA-CAL`** | `164` | `10` (`CRAFT`) | `154` (`Re-DocRED`) | `7.7` | `29.2` | `596.6` |
| **`DA-SELECT`** | `164` | `10` (`CRAFT`) | `154` (`Re-DocRED`) | `7.0` | `27.9` | `567.5` |
| **`DA-FRESH` (`CRAFT + Re-DocRED`)** | `150` | **`16` (`CRAFT`: mean `102.3` pars, `6,685` tok)** | `134` (`Re-DocRED`: `1` block, `8.7` sents) | `11.8` | `43.6` | `902.6` |

- Every byte offset (`[start_byte, end_byte)`) across all `229239` occurrences verified exact UTF-8 decoding and verbatim surface equality (`utf8_interval_failures: 0`).
