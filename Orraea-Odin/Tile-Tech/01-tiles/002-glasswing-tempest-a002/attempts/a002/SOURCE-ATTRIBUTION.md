# `glasswing-tempest-a002` — Source Attribution & Frozen Predecessor Custody

- **Tag:** `Tempest` · **Campaign:** `ginger-kitsune-odin-lab-v01` · **Attempt:** `a002`
- All predecessor trees remained **strictly read-only** during `glasswing-tempest-a002`.

## 1. Pinned Predecessor Manifests & ABI Contracts

| Asset | Bytes | SHA-256 | Role |
| --- | --- | --- | --- |
| `Orraea-Odin/glasswing-tempest/attempts/a001/GLASSWING-TEMPEST-A001-SOURCE-MANIFEST.json` | `3048` | `1b5bf7ec60febf9ef67c81bccb029fdd7a3ade93bbc2550f1045e46d66b9a819` | Pinned `a001` source manifest (verified in `build-a002.ps1`) |
| `Orraea-Odin/glasswing-tempest/attempts/a001/GLASSWING-TEMPEST-A001-ARTIFACT-MANIFEST.json` | `3301` | `3ee304f43b9d6c25a4b6901a5810828a922d2ee8d060236a52d330beaaf6ef2d` | Pinned `a001` artifact manifest (verified in `build-a002.ps1`) |
| `Orraea-Odin/mallabor-a002/attempts/a002/MALLABOR-A002-ARTIFACT-MANIFEST.json` | `3869` | `5addc58656a20942029a45cd66479fa4d3d6a2f02722a1a47d21c320be07a110` | Frozen sibling custody check |
| `Orraea-Odin/orraea-eyes/ocellus_abi_v2/ocellus_abi_v2.odin` | `9804` | `fee121b877d7f5dea735858fe8303313a1f6251904c1ca7935792c421ec2da89` | Frozen Ocellus ABI v2 contract (`64 B`, `#align(64)`) |
| `Orraea-Odin/mnemosyne-bc01/src/wal_frontier.odin` | `10239` | `afadc2eeb2ebf902e845fa2fccb0b2534f241bf97072db3225a13abce1f1423d` | Read-only dependency (uses `do`; explains static `do_hits=0` scan on `src/`) |
| `Orraea-Odin/cbwa-v2/src/types.odin` | `5064` | `64523cd143916d1648606c6a9898e909566f3b7d35fe4a1264b41139568d7c08` | Read-only `CBWA_ABI_V2_5` (`0x00020500`) types |
| `Orraea-Odin/mnemosyne-bc01/src/cold_h_writer.odin` | `8085` | `1cb8b55f9358c6fed42dda0e2d43aaa7238a56ad5c39601d3296ba2443752f4d` | Read-only `Cold-H` writer |
| `Orraea-Odin/mnemosyne-bc01/src/cold_h_reader.odin` | `13310` | `4e8d470bdb3fd36fd978375c207da85af781987c9936129359e174eb0d19abc8` | Read-only `Cold-H` reader |

## 2. Copied-Forward & Extended `a001` Source Lineage

| Frozen `a001` Origin | `a001` Bytes | `a001` SHA-256 | `a002` Sibling File | Modification Scope |
| --- | --- | --- | --- | --- |
| `glasswing-tempest/src/gw_types.odin` | `14247` | `3d426f3a4f3df022aea8bc41ce3024fe5166af46ba9884267e1eb2058d81efd9` | `src/gw_types.odin` | Package rename only (`glasswing_tempest_a002`) |
| `glasswing-tempest/src/gw_learners.odin` | `47607` | `52f966295cac05e2983a463336d68c5f139c600ab6c7dbc88723d59688a8eaee` | `src/gw_learners.odin` | Package rename only (unmodified `a001` comparator!) |
| `glasswing-tempest/src/gw_cold_h.odin` | `9371` | `6804b271ab9a41773ed61a04438f109915932c08f3144015930603af4473fe21` | `src/gw_cold_h.odin` | Package rename only (`0x00020500`) |
| `glasswing-tempest/src/gw_cocrystal_v2.odin` | `19567` | `ca255e16f0a3a4e3b4b1c91b23a9f130020f612074bbefe6a436e8f853c0fbb8` | `src/gw_cocrystal_v2.odin` | Package rename only |
| `glasswing-tempest/src/gw_tensors.odin` | `16865` | `9572e0c33808ac423eaf50d3f7d64d1b472b57d6b6a05980ac7b4b8aa1086a36` | `src/gw_tensors.odin` | Extended with `gw_discover_3xor_dual` + `GW_T3Bank10_I8` (`20,240 B`) |
| `glasswing-tempest/src/gw_ocellus.odin` | `15252` | `6bc094554d1053ee2837b257d105cc29242a9ce020148e652140799855106551` | `src/gw_ocellus.odin` | Extended with `gw_ocellus_emit_cusum_settling` + `gw_ocellus_emit_lut6_escalated` |
| `glasswing-tempest/ocellus_bridge/glasswing_ocellus_bridge.odin` | `2971` | `e554b6c1fb0efea452c6da4e364cfdf8dabc6de309e7835bfc469406505400e7` | `ocellus_bridge/glasswing_ocellus_bridge.odin` | Identical copy |
| `glasswing-tempest/ocellus_bridge/bridge_test.odin` | `1511` | `d80b20d080247a2c1b9b55f7734d1888b2d1865830d0a103733eb2249857aea6` | `ocellus_bridge/bridge_test.odin` | Identical copy |

## 3. New `a002` Modules

- `src/gw_cusum.odin` (`4,840 B`) — Frontier 1: `GW_Cusum_Gate` (`16 B`), `GW_Two_Speed_Cusum` (`32 B`), `GW_Settle_Gate` (`win64` ring).
- `src/gw_lut6_escalate.odin` (`6,504 B`) — Frontier 3: `GW_Lut6_Pool` (`12 × 202 B`), `GW_Ltf_Escalator`, Residual-`M1` weak-bit booster.
- `src/gw_tinywing_v5.odin` (`22,512 B`) — Integrated `GW_TinyWingV5` (`47,788 B <= 53,248 B`).
- `src/gw_metawing_v5.odin` (`9,084 B`) — Stretch shot `GW_MetaWingV5` (parked).
- `src/gw_v5_suites.odin` (`44,565 B`) — `V5-1..V5-5` + `MetaWingV4` vs `V5` + `9/9` Ocellus checks.
- `src/gw_v5_test.odin` (`4,605 B`) — `4` unit tests (`ABI`, `1.5M`-tick `0` FA, `9` Ocellus checks, `5,000` leakage + `256`-ep `0` warm allocs).
- `cli_a002/main.odin` (`10,252 B`) — Deterministic CLI & child-process `Cold-H` driver.
- `build-a002.ps1` (`7,850 B`) — Custody, static scan, unit/bridge tests, build, dual-pass determinism, and `Cold-H` tamper verification.
