# GMN-A001 · GOO Mesh Network
### Fault-Tolerant, Autoscaling 2D/3D Hybrid Goo Mesh with Embedded Live `CAP Ex-Nihilo` & `TileWires`-Style Custom Wiring API

- **Campaign:** `physis-mycelium-v01` · **Attempt:** `gmn-a001`
- **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Live Frozen Donors (Zero Edits):**
  - `cap-hildi-ex-nihilo-a001/src` (live `G0..G5`, `C = G + E`, `0` drift, counterfactual `reversals` + `wakes`)
  - `tilewires/src` (live `Axon_Packet_64`, CRC seal/verify, Belnap lineage, `TW_FANO_LINES` PG(2,2))

## Custom Wiring API (`TileWires`-Compatible)

```odin
gmn_init(&mesh, "MY_GMN")
p2 := gmn_add_pool(&mesh, .DIM_2D, .PHYSIS, 8, 8, 1) // autoscales 8x8 -> 12x12 -> 16x16 or 3D 4x4x4!
n0 := gmn_add_node(&mesh, p2, 2, 4, 0)
n1 := gmn_add_node(&mesh, p2, 8, 4, 0)
w0 := gmn_connect(&mesh, n0, n1, .GOO_CLAD_LANE, .STEALTH_FLAT, width=1, amp_cap=252, backup=true)
ok := gmn_compile(&mesh) // static DRC + automatic K=2 cladding + hot-standby backup + pool autoscale!
_  = gmn_cap_snapshot_2d_pool(&mesh, p2) // 100% own-pool C=G+E snapshot
res := gmn_transmit_packet(&mesh, w0, &pkt, 2048, auto_heal=true)
```

Also provides `gmn_wire_chain`, `gmn_wire_fano` (`PG(2,2)` 7-node mesh), `gmn_pool_autoscale_2d`, `gmn_pool_promote_2d_to_3d`, `.GOO_RELAY_TRUNK`, `.CAP_Z_BRIDGE`, `.AXON_CRC_DIRECT`, and fault injectors (`gmn_inject_edge_cut_2d`, `gmn_inject_relay_kill`, `gmn_inject_sleep_famine`).
