# Parent Workspaces Reconciliation (`DV-00A` Series Provenance)

**Campaign:** `discovery-virus-dv-00a-03a-accessibility-ridge-v01`  
**Guarantee:** All three parent experimental directories remain completely unmodified on disk.

## 1. Frozen Parent Identities

| Workspace | Executable / Contract Identity | Key Pinned Digests |
|---|---|---|
| `discovery-virus-dv-00a-v01` | `dv00a.exe` (`V02` native floor) | `sha256: 8c78035e5bdc7d01fc2c520a0386a0d4a6244f9c77b19f0f233780d0f8b0fcfd` |
| `discovery-virus-dv-00a-02-contextual-field-v01` | `DV00A2-EXECUTION-CONTRACT-V01` (`24` files) | `src_tree: 807b26699390cc5004b89df894a456c63d654466b67fec5c6cbe8da75f8e0675`, `exe: bb667b54cb6a712815608fc33472837d39c04a60d831695f1a1ba91bbaf025ff` |
| `discovery-virus-dv-00a-02r-anatomy-of-admission-v01` | `DV00A2R-EXECUTION-CONTRACT-V01` (`26` files) | `src_tree: 363b9cd06eb39c634b90de17e6dd1044634da203709c9076b5ceeb4283be5a69`, `exe: f5a415654e5e9d8010eb860ab0984fc3591c02dbd536c2590a9c0e68b29b3e90` |

## 2. Shared Corpus & Fixture Provenance

- `source_shortrun` (`159,398 B`, `26,179` tokens): `sha256: 46e0435a6946baa60b00ba15ea30d222e78c04078cab02095477695bdb3fa7e3`
- `r05_registry` (`14,704 B`, `1,364` preserved lexical items in combined output): `sha256: d8f8fde2f019a98d34646cd9954015091db2fdf4df4bf08e60d130735ef0c9b7`
- `DEV_ORIGINAL` population manifest (`3,840` docs, `seed = 101`): `sha256: b718de066aa674cea2874d9e2a37305e64d370ea7eceb7b6cd51cd9b1a561e56`
- `R5_EXPOSED` panel (`480` docs = `320` gold entities + `160` gold non-entities, `seed = 777`): `sha256: 7d8f1ceec24af501e0cc205ff21588e78683eb1a57cfc1510227ed89b6826c1b` (retained strictly as an exposed developmental challenge population, never an untouched evaluation surface)
- Parent `DV-00A.2R` V3 Run Key: `research:run:discovery-virus-dv-00a-02r:dv-00a-02r-v01:a002` (preserving `PROVISIONAL_PARTIAL_ISOLATION` timing status on `28.10 ms` p50 / `36.99 ms` p95 `shortrun` combined path).
