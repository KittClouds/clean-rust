# ABI-ADAPTER-CONTRACT · PANTHEON-PROMETHEUS-a001-R2

**Campaign:** `prometheus-a001-r2` (Layer I · The Living Wire)  
**Authority:** `proposed` · **Scientific qualification:** `HOLD`

---

## 1. Why Explicit Field-Level Conversion Is Mandatory

Both `axon_tile.Axon_Event_64` and `dendrite_axon.Axon_Event_64` are `64` bytes with `#align(64)`, **but their memory layouts, field widths, opcode encodings, and lineage flag bit positions are incompatible.** Reinterpreting one as the other via `transmute` corrupts every field silently.

### Side-by-Side Verified Field Offsets (Enforced by Compile-Time `#assert`)

| Byte Offset | `axon_tile.Axon_Event_64` | `dendrite_axon.Axon_Event_64` |
|---:|---|---|
| `0..4` | `seq: u32` | `magic_ver: u32` (`DA_BUS_MAGIC = 0x4353_0001`) |
| `4..8` | `epoch: u32` | `signal: u8` (4), `vc_and_flags: u8` (5), `src_tile: u8` (6), `belnap: u8` (7) |
| `8..12` | `root_mask: u64` (8..16) | `seq_u32: u32` |
| `12..16` | *(cont. `root_mask`)* | `src_gen_u32: u32` |
| `16..24` | `payload[0]: i64` | `tick_t: u64` |
| `24..32` | `payload[1]: i64` | `payload_a: u64` |
| `32..40` | `src_id: u16` (32), `dst_id: u16` (34), `vc: u8` (36), `op: Axon_Op_Kind` (37), `belnap: u8` (38), `hops: u8` (39) | `payload_b: u64` |
| `40..44` | `flags: u16` (40), `reserved0: u16` (42) | `lineage_mask: u64` (40..48) |
| `44..48` | `crc32: u32` | *(cont. `lineage_mask`)* |
| `48..56` | `tag_u64: u64` | `lineage_epoch: u32` (48), `lineage_flags: u16` (52), `ref_count: u16` (54) |
| `56..64` | `lin_epoch: u32` (56), `lin_flags: u16` (60), `reserved1: u16` (62) | `custody_tag: u64` |

---

## 2. Exact Field-Level Conversion Mapping

### 2.1 Operation Kind Mapping (Bijective on All 6 Supported Kinds)

| `axon_tile.Axon_Op_Kind` | `dendrite_axon` Signal Constant |
|---|---|
| `.Data` (`0`) | `DA_SIG_PULSE` (`0x00`) |
| `.Graft` (`1`) | `DA_SIG_GRAFT` (`0x03`) |
| `.Detach` (`2`) | `DA_SIG_DETACH` (`0x12`) |
| `.Quiesce` (`3`) | `DA_SIG_QUIESCE` (`0x04`) |
| `.Wake` (`4`) | `DA_SIG_WAKE` (`0x05`) |
| `.Fence` (`5`) | `DA_SIG_FENCE` (`0x15`) |

Any other `dendrite_axon` signal constant (`DA_SIG_RESIDUAL`, `DA_SIG_GRAFT_P`, `DA_SIG_WITNESS`, `DA_SIG_QUERY`, `DA_SIG_RETRACT`, `DA_SIG_CREDIT`, `DA_SIG_ACK`, or unknown bytes) is explicitly rejected by `abi_da_to_axt` with `ok = false` (no silent fallback to `.Data`).

### 2.2 Lineage Flag Bit Remapping (Preflight Defect Caught & Prevented!)

The two donors assign **different bit indices** to `CYCLE_HIT` and `RETRACTED`:

| Semantic Bit | `axon_tile` Constant | `dendrite_axon` Constant | Adapter Rule |
|---|---|---|---|
| Ambiguous cross-epoch | `AXT_LF_AMBIGUOUS` (`1 << 0`) | `DA_LF_AMBIGUOUS` (`1 << 0`) | Direct 1-to-1 |
| Cycle / echo hit | `AXT_LF_CYCLE_HIT` (`1 << 1`) | `DA_LF_CYCLE_HIT` (`1 << 2`) | **Explicit bit 1 ↔ bit 2 translation** |
| Retracted lineage | *(adapter bit `1 << 4` in `lin_flags`)* | `DA_LF_RETRACTED` (`1 << 1`) | **Explicit bit 4 ↔ bit 1 translation** |
| Quiesced / Fenced | `AXT_LF_QUIESCED` (`1 << 2`), `AXT_LF_FENCED` (`1 << 3`) | Preserved in `vc_and_flags` bits `2..3` | Explicit lossless sideband |

### 2.3 Sequence, Epoch, Payload, Node ID, Belnap & Asymmetric Fields
- **Sequence:** `axt.seq (u32)` ↔ `da.seq_u32 (u32)`. RFC 1982 wraparound arithmetic preserved identically.
- **Epoch:** `axt.epoch (u32)` ↔ `da.src_gen_u32 (u32)`.
- **Root mask & lineage epoch:** `axt.root_mask (u64)` ↔ `da.lineage_mask (u64)`; `axt.lin_epoch (u32)` ↔ `da.lineage_epoch (u32)`.
- **Belnap 4-valued tag:** Identical numeric encoding in both donors (`0=UNKNOWN`, `1=TRUE`, `2=FALSE`, `3=CONTESTED`); range-checked `<= 3`.
- **Source ID:** `axt.src_id (u16)` ↔ `da.src_tile (u8)`. Range-checked `src_id <= 255`; values `> 255` fail conversion with `ok = false`.
- **Virtual Channel:** `axt.vc (u8)` ↔ `da.vc_and_flags & 0x03`. Range-checked `vc < 3`; invalid VCs fail with `ok = false`.
- **Payload words:** `u64(axt.payload[0])` ↔ `da.payload_a`, `u64(axt.payload[1])` ↔ `da.payload_b` (explicit integer bit-preserving conversion, zero struct transmute).
  - `payload[0]` semantic layout (for `Data` frames):
    - bits `0..7`: `key` (QST-V3 key `0..255` or WALSHVEIL isolated class `0..3`)
    - bit `8`: `is_turned` (QST-V3 sign flip)
    - bit `9`: `obs_valid` (`1` = live observer, `0` = outage/invalid)
    - bit `10`: `obs_changed` (QST-V3 answer changed or WV regime changed)
    - bits `11..12`: `obs_kind` (`0 = QST-V3`, `1 = WALSHVEIL`, `2 = DIRECT_FUSED_CTRL`)
    - bits `16..31`: `evidence_top` (`i16` QST-V3 `top` or WALSHVEIL diagonal margin)
    - bits `32..47`: `noise_level_q16` (`u16` QST-V3 `level` or WALSHVEIL interference ratio)
    - bits `48..63`: `need_or_blocks` (`u16` QST-V3 `need` or packed 4-block WALSHVEIL signs + Parseval bit)
  - `payload[1]` semantic layout:
    - bits `0..31`: `emit_tick` (`u32`, local sender clock tick at emission — for age computation only; never ground truth)
    - bits `32..47`: `packed_profile_16` (`u16`, 16-bit bipolar `±1` evidence signature fed into DENDRITE `DA_GS_Basis`)
    - bits `48..55`: `ev_flags` (`u8`, e.g., heartbeat bit, event-triggered bit)
    - bits `56..63`: `schema_ver` (`u8 = 1`)
- **Asymmetric fields:**
  - `dst_id (u16)`, `hops (u8)`, `flags (u16)` exist in `axt.Axon_Event_64` only → stored explicitly in `ABI_Sidecar` during conversion (`da.Axon_Route_8` carries `dst_tile` and `flags` when routing).
  - `magic_ver (u32)`, `tick_t (u64)`, `ref_count (u16)` exist in `da.Axon_Event_64` only → `magic_ver` is validated `== DA_BUS_MAGIC` on `da -> axt`, and `tick_t` / `ref_count` are supplied/recovered explicitly via `ABI_Sidecar`.

---

## 3. Adapter Integrity Contract (Explicitly Non-Cryptographic)

- `axon_tile.axt_seal_event` computes an unkeyed CRC32 over bytes `0..44` only, leaving `tag_u64` (48..56), `lin_epoch` (56..60), and `lin_flags` (60..62) uncovered.
- Therefore this adapter defines a separate **Adapter Full-Frame Integrity Check** (`adapter_seal_full` / `adapter_verify_full`):
  1. Calls native `axt.axt_seal_event(&ev)` (bytes `0..44` CRC32).
  2. Computes an explicit unkeyed SplitMix64 64-bit integrity digest over ALL semantic fields (including `seq`, `epoch`, `root_mask`, `payload[0..1]`, `src_id`, `dst_id`, `vc`, `op`, `belnap`, `hops`, `flags`, `lin_epoch`, `lin_flags`, `crc32`) and stores it in `ev.tag_u64` (mapped to `da.custody_tag`).
  3. On reception, verifies BOTH native `axt.axt_verify_event(&ev)` AND `adapter_verify_tag(&ev)` BEFORE admitting the frame to `axt_win_put` or `abi_axt_to_da`.
- **Honesty boundary:** Neither CRC32 nor SplitMix64 is a keyed MAC or cryptographic signature. They detect accidental or fault-injected wire corruption; they do NOT provide cryptographic authentication.

---

## 4. Round-Trip Verification & Overhead Accounting
- Every supported message kind (`Data`, `Graft`, `Detach`, `Quiesce`, `Wake`, `Fence`) is tested round-trip (`axt -> da -> axt`) in preflight (`PF00`/`PF08`/`PF17`), verifying bit-exact equality of all mapped fields plus rejection of unsupported opcodes, out-of-range `src_id > 255`, invalid `vc >= 3`, and intentional ABI swap defects (`PF17`).
- Adapter conversion counts (`abi_axt_to_da_calls`, `abi_da_to_axt_calls`, `integrity_checks`, `integrity_rejects`) and wall-clock adapter overhead are metered separately in `DONOR-INVOCATION-ACCOUNTING.json`.
