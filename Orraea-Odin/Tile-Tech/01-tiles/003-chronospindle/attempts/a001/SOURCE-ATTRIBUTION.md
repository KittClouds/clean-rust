# CHRONOSPINDLE Source Attribution & Frozen Predecessor Anchors

Strictly greenfield sibling under `C:\code land\clean-rust\Orraea-Odin\chronospindle\`. Zero edits to any frozen predecessor or `G:`.

## Pinned Read-Only Frozen Anchors (Verified in `build-a001.ps1` & Manifest Sealing)

| Anchor | Path / Reference | SHA-256 |
| --- | --- | --- |
| `glasswing-tempest-a001` source manifest | `Orraea-Odin/glasswing-tempest/attempts/a001/GLASSWING-TEMPEST-A001-SOURCE-MANIFEST.json` | `1b5bf7ec60febf9ef67c81bccb029fdd7a3ade93bbc2550f1045e46d66b9a819` |
| `glasswing-tempest-a001` artifact manifest | `Orraea-Odin/glasswing-tempest/attempts/a001/GLASSWING-TEMPEST-A001-ARTIFACT-MANIFEST.json` | `3ee304f43b9d6c25a4b6901a5810828a922d2ee8d060236a52d330beaaf6ef2d` |
| `glasswing-tempest-a002` source manifest | `Orraea-Odin/glasswing-tempest-a002/attempts/a002/GLASSWING-TEMPEST-A002-SOURCE-MANIFEST.json` | `213e8635476c988874a3bd3c21f7bc037ec2a0d70fad48c419bf2b00608189f5` |
| `glasswing-tempest-a002` artifact manifest | `Orraea-Odin/glasswing-tempest-a002/attempts/a002/GLASSWING-TEMPEST-A002-ARTIFACT-MANIFEST.json` | `09218705140b37bda667cbe97aa852ba6e044fc662b33f6eab94d868f201c16d` |
| `mallabor-a002` artifact manifest | `Orraea-Odin/mallabor-a002/attempts/a002/MALLABOR-A002-ARTIFACT-MANIFEST.json` | `5addc58656a20942029a45cd66479fa4d3d6a2f02722a1a47d21c320be07a110` |
| `fang-of-victory` manifest | `Orraea-Odin/fang-of-victory/FANG-OF-VICTORY-MANIFEST.json` | `5a9b988d11d1d0b8f313452a3148d41a3e0a1721eb1efa0b2e7c7ba61f8f976a` |
| `ocellus_abi_v2.odin` | `Orraea-Odin/orraea-eyes/ocellus_abi_v2/ocellus_abi_v2.odin` | `fee121b877d7f5dea735858fe8303313a1f6251904c1ca7935792c421ec2da89` |
| `wal_frontier.odin` | `Orraea-Odin/mnemosyne-bc01/src/wal_frontier.odin` | `afadc2eeb2ebf902e845fa2fccb0b2534f241bf97072db3225a13abce1f1423d` |

## Adopted Patterns (No Code Copied from Quarantined Roots)
- `cbwa-v2/src` & `mnemosyne-bc01/src`: read-only imports in `src/cs_cold_h.odin` for `Cold-H` `0x00020500` (`4B-per-u64` integer framing).
- `orraea-eyes/ocellus_abi_v2`: read-only compile-time `#assert` parity in `ocellus_bridge/cs_ocellus_bridge.odin` (additive sibling slots `15..18`).
- `glasswing-tempest/src`: read-only `GW_TinyWing` import in `src/cs_suites.odin` (Trial 3 non-interference) and `v2/main.odin` (live `Twin_Tile_Bus_64` handshake).
- `quantum_mind_ocellus/src/f2_dual_core.odin`: algebraic pattern reference for standalone `cs_f2_solve_or_dual` (`w^T M=0, w^T b=1`, 3-liar `w=0b111`).
- `lacey-plastic-scientist-1-lifeboat` & `lacey-fourth-wing-protected-edits-20261221-v01`: conceptual inheritance for Two-Front Plasticity, `SEAM-02` quiet-dwell immunity, and Track-B `shadow_margin` anti-ping-pong contract.
