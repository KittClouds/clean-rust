# Fang of Victory — Frozen Snapshot of Seeker

- **Snapshot Name:** `Fang of Victory`
- **Status:** `FROZEN_SNAPSHOT` (read-only archival copy; `proposed` / `HOLD`, not modified, not production-promoted)
- **Lineage:** Seeker Jingleton (`MALLABOR-a001` & `MALLABOR-a002`)
- **Immutable Mother SHA-256:** `e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8`
- **Matured `D_ESH` `Cold-H` Capsule SHA-256 (`0x00020500`):** `c09e55a550b36ca6a2792b0af1eda0909c23fed1f4ced63fa47dc3fd55be58a5`

## Verified Workbench R02 Provenance

- `MALLABOR-a001`: Notebook `research-run-ginger-kitsune-odin-lab-v01-mallabor-a001-a001` (`r-orraenix-0ba6df940427ef021c3cc85a0f99401dd33f1ad048906bc96b2ab641925ea2b2`) · Library `c-lib-f6143366da80b0a4c3c88a9135dd724f47900c98d325a4b6a05a94ad155e6b1e`
- `MALLABOR-a002`: Notebook `research-run-ginger-kitsune-odin-lab-v01-mallabor-a002-a001` (`r-orraenix-68129596f44872024583dd4c77b0309f933905ca2cc32ffb7834d8275ce222e5`) · Library `c-lib-fc048b2c022570b875f3b5bd164060bbe54818e44b96e5c432db550da9dfdc42`

## Contents

- `seeker-a002/` — Latest `MALLABOR-a002` Seeker types, runner, childhood shaping, and `Cold-H` persistence (`ml2_types.odin`, `ml2_childhood.odin`).
- `seeker-a001/` — Original `MALLABOR-a001` Seeker decision loop, types, and opaque socket boundary (`ml_seeker.odin`, `ml_types.odin`, `ml_embodiment.odin`).
- `cold-h-capsule/` — Verified sealed `0x00020500` capsule image (`gen_0000.cold_H.bin`, `MANIFEST.active`) holding the `64` B `Childhood_Capsule_64` + `64` B `Mother_Constitutional_State`.
- `manifests/` — Verbatim source/artifact manifests, `Cold-H` receipts, and `SOURCE-ATTRIBUTION-A002.md`.
- `FANG-OF-VICTORY-MANIFEST.json` — Byte-for-byte SHA-256 lock for every file in this snapshot.

Do **not** edit files inside this directory. Any future evolution belongs in a new sibling package under a separate `OWNER GO`.
