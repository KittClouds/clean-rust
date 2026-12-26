# TENAEA-R1 (`tenaea-r1-a001`) — Exact `16,384 B` Byte Ledger

Compile-time `#assert`s verified (`0` dead padding bytes, `256` cache lines, `#align(64)`):
- `size_of(Tenaea_Page0_4096) == 4096 && align_of(Tenaea_Page0_4096) == 64`
- `size_of(Tenaea_Page1_4096) == 4096 && align_of(Tenaea_Page1_4096) == 64`
- `size_of(Tenaea_Page2_4096) == 4096 && align_of(Tenaea_Page2_4096) == 64`
- `size_of(Tenaea_Page3_4096) == 4096 && align_of(Tenaea_Page3_4096) == 64`
- `size_of(Tenaea_R1_Core_16384) == 16384 && align_of(Tenaea_R1_Core_16384) == 64`
- `size_of(TN1_Episode_Rec_64) == 64 && align_of(TN1_Episode_Rec_64) == 64`
- `size_of(Question_Seed_16) == 16`

| Page | Region | Bytes | Offset |
|---|---|---:|---:|
| 0 | `mother_anchor_64` | 64 | 0 |
| 0 | `mother_sha_pre` | 32 | 64 |
| 0 | `mother_sha_post` | 32 | 96 |
| 0 | `axon_3vc_rings` (`3x8x64`) | 1,536 | 128 |
| 0 | `axon_lineage_16x16` | 256 | 1,664 |
| 0 | `dendrite_gs_i128` (`4x16x16`) | 1,024 | 1,920 |
| 0 | `syzygy_seam_ctx` | 512 | 2,944 |
| 0 | `syzygy_orth_buf` | 448 | 3,456 |
| 0 | `golden_ledger_128` | 128 | 3,904 |
| 0 | `cross_page_ctl_64` | 64 | 4,032 |
| 1 | `jester_echo_slots` (`16x64`) | 1,024 | 0 |
| 1 | `crown_dialectic` (`8x64`) | 512 | 1,024 |
| 1 | `support_cert_table` (`4x64`) | 256 | 1,536 |
| 1 | `ariadne_probe_cache` (`32x32`) | 1,024 | 1,792 |
| 1 | `opchain_factor_ws` | 512 | 2,816 |
| 1 | `hyp_partition_scratch` | 384 | 3,328 |
| 1 | `question_seed_vault` (`16x16`) | 256 | 3,712 |
| 1 | `g4_opchain_cap` | 64 | 3,968 |
| 1 | `g5_active_cap` | 64 | 4,032 |
| 2 | `gf2_bm_state` | 256 | 0 |
| 2 | `gf257_inv_lut` (`[256]u16`) | 512 | 256 |
| 2 | `gf257_bm_state` | 512 | 768 |
| 2 | `hankel_prony_ws` | 1,024 | 1,280 |
| 2 | `residual_cert_ring` | 512 | 2,304 |
| 2 | `curl_witness_ctx` | 512 | 2,816 |
| 2 | `algebraic_scratch_i128` (`32x16`) | 512 | 3,328 |
| 2 | `algebraic_cert_meta` | 128 | 3,840 |
| 2 | `g1_curl_cap` | 64 | 3,968 |
| 2 | `g3_gf257_cap` | 64 | 4,032 |
| 3 | `opt_default_spine` | 256 | 0 |
| 3 | `opt_spec_bank` | 1,024 | 256 |
| 3 | `spec_rollback_buf` | 512 | 1,280 |
| 3 | `hepar_liver` (`16x64`) | 1,024 | 1,792 |
| 3 | `capsule_bank` (`8x64`) | 512 | 2,816 |
| 3 | `cold_h_stage` | 512 | 3,328 |
| 3 | `g2_sel_cap` | 64 | 3,840 |
| 3 | `fg1_opt_cap` | 64 | 3,904 |
| 3 | `fg1_fac_cap` | 64 | 3,968 |
| 3 | `dev_credit_ledger` | 64 | 4,032 |

External read-only dependencies (outside the 16 KiB core): `cbwa-v2`, `mnemosyne-bc01` (used solely by `Cold-H 0x00020500` persistence), `victy/backplane` + `mallabor/src` (used solely by `R0` ancestral controls).
