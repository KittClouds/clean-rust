# OPHIONE-R1 (`ophione-r1-a001`) — Exact `16,384 B` Byte Ledger

Compile-time `#assert`s verified (`4 x 4,096 B = 16,384 B`, `256` cache lines, `#align(64)`, `0` dead B):
- **Page 0 (`4,096 B`):** `mother_anchor_64`(64), `mother_sha_pre`(32), `mother_sha_post`(32), `omega_spine_w0`(512), `omega_brood_w1`(128), `axon_3vc_rings`(1536), `axon_lineage`(256), `syzygy_seam_ctx`(512), `syzygy_rollback`(448), `golden_ledger`(128), `cross_page_ctl`(448).
- **Page 1 (`4,096 B`):** `jester_v2_state`(512), `jester_v2_probes`(1024), `metanoia_qseeds`(256), `jester_echo_v2_ctx`(512), `je2_law_leases`(512), `isonomia_refractory`(512), `crown_dockets`(512), `spec_echo_rollback`(256).
- **Page 2 (`4,096 B`):** `warper_w4_clock`(512), `warper_leases`(256), `folded_childhoods`(1536), `regime_signatures`(512), `skill_catalyst_bank`(768), `long_life_trace`(512).
- **Page 3 (`4,096 B`):** `indexed_atlas`(2048), `piton_commons`(512), `daughter_caps`(512), `cold_h_stage`(512), `prism_ro_hooks`(256), `dev_reach_ledger`(256).

External read-only deps (outside 16 KiB core): `cbwa-v2`, `mnemosyne-bc01` (`Cold-H 0x00020500`), `uni/backplane`, `mallabor/src` (`P0` controls).
