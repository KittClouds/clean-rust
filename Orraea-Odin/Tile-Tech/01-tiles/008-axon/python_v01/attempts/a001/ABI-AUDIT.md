# AXON · Zero-Padding Wire ABI Audit & `Twin_Tile_Bus_64` Mapping

Verified read-only against [cs_types.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/chronospindle/src/cs_types.odin#L30-L173) and [pw_types.odin](file:///C:/code%20land/clean-rust/Orraea-Odin/phantomwing/src/pw_types.odin#L22-L23). **Zero** Odin files were modified and **zero** `ocellus_abi_v2` slots were allocated.

## 1. Struct Size & Alignment Audit (`ABI_EXIT = 0`, all `zero_padding = true`)

| Struct | Status | Size | Align | Internal/Tail Pad |
| --- | --- | ---: | ---: | ---: |
| `Twin_Tile_Bus_64_REF` | Existing read-only (`0x4353_0001`) | `64 B` | `64 B` | `0 B` |
| `Axon_Event_64_PROPOSED` | Proposed Python ABI | `64 B` | `64 B` | `0 B` |
| `Axon_Route_8_PROPOSED` | Proposed Python ABI | `8 B` | `8 B` | `0 B` |
| `Axon_Window_16_PROPOSED` | Proposed Python ABI | `16 B` | `16 B` | `0 B` |
| `Axon_Credit_8_PROPOSED` | Proposed Python ABI | `8 B` | `8 B` | `0 B` |
| `Axon_Lineage_16_PROPOSED` | Proposed Python ABI | `16 B` | `16 B` | `0 B` |

## 2. Existing Tile IDs (Reserved, Read-Only)

`0 = GLASSWING` · `1 = CHRONOSPINDLE` · `2 = OCELLUS_SEAM` · `3 = REALITY_SIGMA` · `4 = PHANTOMWING`

## 3. Signal Grammar Mapping (Reuses `0..6`, Zero Opcode Collisions)

| AXON Signal | Binding | Code | VC |
| --- | --- | --- | --- |
| `PULSE` | `CS_MSG_PREDICT` | `0x00` | `VC0` (Data) |
| `RESIDUAL` | `CS_MSG_CONTRADICT` | `0x01` | `VC0` (Data) |
| `GRAFT_P` | `CS_MSG_PROPOSE_HINGE` | `0x02` | `VC2` (Escape/Topo) |
| `GRAFT` | `CS_MSG_COMMIT_HINGE` | `0x03` | `VC2` (Escape/Topo) |
| `QUIESCE` | `CS_MSG_SHELTER` | `0x04` | `VC1` (Control) |
| `WAKE` | `CS_MSG_WAKE` | `0x05` | `VC1` (Control) |
| `WITNESS` | `CS_MSG_AUDIT` | `0x06` | `VC0` (Data) |
| `QUERY` | Proposed AXON extension | `0x10` | `VC2` (Escape/Topo) |
| `RETRACT` | Proposed AXON extension | `0x11` | `VC1` (Control) |
| `DETACH` | Proposed AXON extension | `0x12` | `VC2` (Escape/Topo) |
| `CREDIT` | Proposed AXON extension | `0x13` | `VC1` (Control) |
| `ACK` | Proposed AXON extension | `0x14` | `VC1` (Control) |
| `FENCE` | Proposed AXON extension | `0x15` | `VC1` (Control) |
