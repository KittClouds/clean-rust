# Atlas Storage Economics Report (`ATLAS-STORAGE-ECONOMICS`)

**Canonical Root:** `D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\`  
**Drive D: Capacity:** `2,000,363,188,224` bytes (`2.00 TB`), Free before: `333,135,122,432` bytes (`310.26 GiB`), Free after: `332,960,112,640` bytes (`310.09 GiB`).

## 1. Physical Footprint Breakdown (`RESOURCE-FRONTIER.json`)

| Directory / Layer | Physical Bytes | Share of Total | Notes |
|---|---|---|---|
| `sources/raw/` (`553` files) | `54,565,829` (`52.04 MiB`) | `36.40%` | Immutable pinned archives & CoNLL/Parquet splits |
| `normalized/` (`documents`, `observations`, `structural_layers` Parquet) | `67,159,812` (`64.05 MiB`) | `44.80%` | `175,791` docs + `513,564` obs + structural flags (Snappy Parquet) |
| `partitions/` (`acquisition`, `calibration`, `dev-eval` ref tables) | `14,699,542` (`14.02 MiB`) | `9.81%` | Reference IDs + hashes (zero duplicated document text) |
| `populations/` (`Atlas-A/B/C/Q`, `teaching_records.jsonl`) | `11,675,831` (`11.13 MiB`) | `7.79%` | `9,500` structured teaching records + `3,500` GUM negatives |
| `views/discovery-virus/` (`S8`..`S512` + pools) | `1,495,361` (`1.43 MiB`) | `1.00%` | Reference-only selection manifests (`2.23%` of normalized size) |
| Governance, audits, receipts, tooling, logs | `~308,154` (`0.29 MiB`) | `0.21%` | Metadata & scientific reports |
| **Total Atlas Footprint** | **`149,904,529` (`142.96 MiB`)** | **`100.00%`** | **`6.98%` of `2.0 GiB` ceiling; `0.045%` of Drive D: free space** |

## 2. Storage Efficiency & Duplication Avoidance

- **Raw-to-normalized ratio:** `1.2308x` (includes full UTF-8 byte coordinates, `text_sha256`, `norm_text_sha256`, `parent_observation_ids`, and DV dispositions for `513,564` spans).
- **View overhead (`views/discovery-virus/`):** `1.43 MiB` (`0.0223x` normalized Parquet), confirming shared immutable documents can serve multiple organs without duplicating corpus bytes.
- **Parquet vs. JSONL compression:** A `10,000`-document JSONL sample measured `12,397,411` bytes (`~1,240 B/doc`), whereas full-Atlas `documents.parquet` (`175,791` docs) occupies `48,401,330` bytes (`~275 B/doc` — **`4.5x` more compact**).
