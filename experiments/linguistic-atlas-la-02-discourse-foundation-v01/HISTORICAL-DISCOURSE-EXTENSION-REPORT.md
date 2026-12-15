# LA-02 · Historical Discourse Extension Report (`DA-REG`)

**Sources:** `GUM V12.2.0` (`226` strict-admitted / `227` total normalized) + `LitBank v1` (`100` docs). All `326` admitted documents are permanently **EXPOSED** (`DA-REG` regression & diagnostic evaluation only; `0` fresh eligibility).

## Exact Coordinate Alignment & Recovered Layers
- **GUM V12.2.0:**
  - Verified **1-to-1 sequential token alignment (`227/227` docs)** between upstream `coref/gum/tsv/*.tsv` (`1d999e5a0327ecb83015007774f6a9be23ecbc41`) and local `sources/raw/gum/dep/*/*.conllu` mapped to `normalized/documents/documents.parquet` UTF-8 bytes (`0` unaligned tokens).
  - Extracted `Entity=(...)` coreference clusters, `coref/ana/cata`, explicit `appos`, and `bridge:*` discourse edges (`0` quarantined GUM relations).
  - Note on `LA-01R` admission: `226` GUM docs are strict-admitted in `DA-REG`; the `1` partition-closure-excluded GUM doc from `LA-01R` remains tracked cleanly in `regression/` and excluded from `DA-REG` consumer metrics.
- **LitBank v1:**
  - Verified **`100/100` exact SHA-256 byte-for-byte identity** between `coref/brat/*_brat.txt` (`3e50db0ffc033d7ccbb94f4d88f6b99210328ed8`) and Atlas `documents.parquet`.
  - Aligned all `coref/brat/*_brat.ann` coreference clusters (`<ClusterName>-<id>`), `cop` (copular), `appos` (apposition), and `PROP_*/NOM_*/PRON_*` tags (`1` discontinuous span quarantined cleanly in `MENTION-ALIGNMENT-RECEIPT.json`).

## `DA-REG` Relationship Inventory (`167,649` Edges Across `326` Docs)
| Normalized Edge Type | Total `DA-REG` | `GUM V12.2.0` (`226`) | `LitBank v1` (`100`) |
|---|---:|---:|---:|
| `IDENTITY` | `121790` | `81602` | `40188` |
| `BRIDGING` | `4843` | `4843` | `0` |
| `APPOSITION` | `1037` | `811` | `226` |
| `COPULAR` | `466` | `0` | `466` |
| `CONTAINMENT` | `38059` | `33464` | `4595` |
| `UNMAPPED_DISCOURSE` | `1454` | `1454` | `0` |
