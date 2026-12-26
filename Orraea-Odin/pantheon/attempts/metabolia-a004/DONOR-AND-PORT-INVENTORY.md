# DONOR-AND-PORT-INVENTORY · `PANTHEON-METABOLIA-a004` (`VIVARIUM`)

## Admitted Live Native Donor Types (12 / 12 — Zero Local Analogues)

| ID | Donor | Native Package | Live Procs Bound | Declared Output Ports | Query Mode |
| --- | --- | --- | --- | --- | --- |
| `0` | `LST` | `liquid_transducer-a003/src` | `lst_cell_init`, `lst_tick` | `BIT\|WORD\|MAG\|GAIN\|GATE` | Read `cell.lut` at `ea` |
| `1` | `QST3` | `qst-v3/src` | `parity_step`, `walsh_code` | `BIT\|WORD\|MAG\|GAIN\|GATE` | Read `code[0]` at `ea` |
| `2` | `QST2` | `qst/v2` | `parity_step`, `walsh_code` | `BIT\|WORD\|MAG\|GAIN\|GATE` | Read `code[0]` at `ea` |
| `3` | `SG2` | `synaptogenesis-a002/src` | `sg2_sp_find`, `sg2_sp_upsert`, `sg2_sp_evict_smallest_and_insert`, `sg2_sp_predict` | `BIT\|MAG\|GAIN\|GATE` | `sg2_sp_predict(ea, ctx)` |
| `4` | `ACT` | `act/src` | `act_make_pwl_from_knots`, `act_pwl_q8` | `BIT\|MAG\|GAIN\|GATE` | `act_pwl_q8(in_mag)` |
| `5` | `XBAR` | `crossbar/src` | `cb_sfwht_sign_u64` | `BIT\|WORD\|MAG\|GATE` | Read `mem_word` at `ea` |
| `6` | `CHR` | `chronocyte/src` | `chr_add_bk` | `BIT\|WORD\|MAG\|GAIN\|GATE` | Read `mem_word` at `ea` |
| `7` | `HM` | `homeostasis/src` | `hm_rsqrt_exact_q` | `BIT\|MAG\|GAIN\|GATE` | Read `last_gain`/`last_mag` |
| `8` | `CRD` | `credit/src` | `crd_rmsnorm_unit_q6` | `BIT\|MAG\|GAIN\|GATE` | Read `hist[0]` |
| `9` | `HOLO` | `holo/src` | `holo_bind_gf2`, `holo_rot_left_16`, `holo_xnor_dot_prefix` | `BIT\|WORD\|MAG\|GAIN\|GATE` | Read ctx-bound `mem_word` |
| `10` | `PAL` | `palindromia/src` | `encode_origin` | `BIT\|WORD\|MAG\|GATE` | Read `mem_word` at `ea` |
| `11` | `WV` | `walshveil/src` | `fwht_column` | `BIT\|MAG\|GAIN\|GATE` | Read `prev_bit`/`last_mag` |

## Port Validity Semantics
- Every `Mb4_Port_Val` carries `valid_mask: u8` (`PORT_MASK_BIT`, `WORD`, `MAG`, `GAIN`, `GATE`), explicitly distinguishing an **absent signal** (`valid_mask` bit `0`) from a legitimate **zero-valued signal**.
- `mb4_validate_graph` checks every edge's `port_kind` against `mb4_tile_out_ports(src.tile_kind)` before execution.

## Excluded / Deferred Candidate Donors (Exact Reason)
- `attention`, `prism`, `symphonia`, `vitalis`, `axon_tile`, `dendrite_axon`, `synapse`, `prismatic`, `apate`, `nemesis`, `broodmother`, `copywheel`: Present on disk; deferred past the 12-donor `VIVARIUM` tranche to keep per-slot Cold-H state compact (`37,188 B`) and throughput high (`565.8K ticks/s`).
