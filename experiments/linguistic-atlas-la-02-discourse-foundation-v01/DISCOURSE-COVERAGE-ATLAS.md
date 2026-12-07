# LA-02 · Discourse Coverage Atlas

**Receipt:** `DISCOURSE-PARTITION-MANIFEST.json` · Zero unexposed `LA-01R` contamination (`CROSS-ATLAS-EXPOSURE-FIREWALL.json`).

## Partition Comparison (Section 15 Required Coverage Dimensions)
| Metric | `DA-REG` (`326`) | `DA-ACQ` (`491`) | `DA-CAL` (`164`) | `DA-SELECT` (`164`) | `DA-FRESH` (`150`) |
|---|---:|---:|---:|---:|---:|
| Independent Sources | `GUM` (`226`) + `LitBank` (`100`) | `CRAFT` (`31`) + `Re-DocRED` (`460`) | `CRAFT` (`10`) + `Re-DocRED` (`154`) | `CRAFT` (`10`) + `Re-DocRED` (`154`) | `CRAFT` (`16`) + `Re-DocRED` (`134`) |
| Total Occurrences | `94157` | `65277` | `20900` | `18910` | `29995` |
| Entity-Supervised Occs (`M_entity`) | `20417` | `33146` | `10610` | `10038` | `16255` |
| Typed `K=4` Occs (`M_type`) | `15478` | `7785` | `2735` | `2754` | `2382` |
| Out-of-Ontology (`OOO`) Entities | `4939` | `25361` | `7875` | `7284` | `13873` |
| Exact Entity Repetition Rate | `41.46%` | `75.45%` | `74.17%` | `74.21%` | **`82.31%`** |
| Docs with Entity Repetition | `91.41%` | `96.74%` | `97.56%` | `98.17%` | **`97.33%`** |
| Nested Occurrences | `26856` | `18428` | `5339` | `5202` | `8903` |
| Multi-Mention Identity Clusters | `11278` | `9047` | `2800` | `2356` | `3856` |
| Alias-Diverse Clusters (`>=2` surfs) | `9301` (`82.47%`) | `5351` (`59.15%`) | `1582` (`56.5%`) | `1373` (`58.28%`) | **`2347` (`60.87%`)** |
| Contradictory Same-Surface Clusters | `3215` (`322` docs) | `507` (`91` docs) | `151` (`32` docs) | `161` (`42` docs) | **`213` (`27` docs)** |

## Contrast Against `LA-01R` Short-Doc Fresh Populations
In `DV-00A.3b-R` (`AG_NATURAL_FRESH`), `Few-NERD` / `CrossNER` / `WNUT17` exhibited only `4.0%–5.2%` surface repetition and `0.0%` nesting. In **`DA-FRESH`**, **`97.33%` of documents** exhibit entity repetition (`82.31%` entity occurrence repetition; `38.36%` in Wikipedia `Re-DocRED` alone and `91.89%` in `CRAFT` biomedical full-text articles).
