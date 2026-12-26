package tilewires_a002

// ============================================================================
// TILEWIRES-A002 · Functional Ports, Phase Validation & Measurement Boundary DRC
//
// Strictly INHERITS frozen `tilewires` (a001) transport, routing, netlist DSL,
// Axon_Fabric, Tubulina_Core, and DRC — zero duplication!
//
// Compatible extensions:
//   1. Typed functional ports (`Port_Kind` / `Port_Set`) stored in `Tw2_Ep_Head`
//      (offset 0 of every typed endpoint struct) without altering `Axon_Endpoint`.
//   2. `Axon_Packet_64.flags` bits (zero ABI break, still 64 B #align(64)):
//        - `TW2_PF_QUANT_PHASE` (bit 0): validated Z[zeta_8, 1/sqrt(2)] 2-port state.
//        - `TW2_PF_MEASURED`    (bit 1): crossed explicit measurement boundary.
//        - bits 4..6: octant phase `r in 0..7`; bits 8..15: `sde in 0..255`.
//   3. `tw2_compile` delegates to frozen `tw.tw_compile`, then adds:
//        - Explicit measurement-boundary DRC (pure `.QUANT` cannot leak onto
//          classical wires without a `.QUANT_BRIDGE`).
//        - Functional port-contract DRC (`src.emit_port in dst.accept_ports`).
//
// Zero floats, zero `do`, zero `/` or `%`, zero heap allocations.
// ============================================================================

import tw  "../../tilewires/src"
import phy "../../physis/src"

TW2_PF_QUANT_PHASE :: u16(1 << 0)
TW2_PF_MEASURED    :: u16(1 << 1)

TW2_EP_MAGIC :: u32(0x5457_3245) // "TW2E"

TW2_OCT_MAX_I16 :: i64(32767)
TW2_OCT_MIN_I16 :: i64(-32768)

// Semantic mathematical object carried by a functional port.
Port_Kind :: enum u8 {
	SCALAR_PRED       = 0, // Point prediction / scalar value
	FACTOR_LAW        = 1, // Crystallized algebraic factor (e.g. CAP rank-1 u (x) v)
	RESIDUAL_ERR      = 2, // Unexplained residual L1 / error magnitude
	SPECTRUM_COEFF    = 3, // Walsh-Hadamard spectral coefficient
	ASSOC_CLASS       = 4, // Holographic associative recall class
	SYMBOL_TRACK      = 5, // QST tracked hidden symbol
	SELF_MENDING_BYTE = 6, // Holotsugi verified/healed byte
	REVERSIBLE_DIGEST = 7, // Palindromia reversible state digest
	QUANT_PHASE       = 8, // Exact Z[zeta_8, 1/sqrt(2)] phase-bearing state
	MEASURED_ROUTE    = 9, // Explicitly measured classical route/outcome from a quantum bridge
}

Port_Set :: bit_set[Port_Kind; u16]

// Default classical scalar-compatible input ports (excludes raw unmeasured QUANT_PHASE & raw FACTOR_LAW).
TW2_PORTS_CLASSICAL :: Port_Set{
	.SCALAR_PRED, .RESIDUAL_ERR, .SPECTRUM_COEFF, .ASSOC_CLASS,
	.SYMBOL_TRACK, .SELF_MENDING_BYTE, .REVERSIBLE_DIGEST, .MEASURED_ROUTE,
}

// Shared minimal base header (32 B exact) embedded at offset 0 of every lean endpoint struct.
Tw2_Ep_Head :: struct {
	magic:           u32,            // 0..4 (TW2_EP_MAGIC identifies functional Tw2 endpoints)
	id:              u16,            // 4..6
	accept_ports:    Port_Set,       // 6..8
	emit_port:       Port_Kind,      // 8
	quiesced:        bool,           // 9
	plastic_frozen:  bool,           // 10 (ablation: freeze learning, keep pure query)
	repair_disabled: bool,           // 11 (ablation: disable autonomous repair)
	epoch:           u32,            // 12..16
	recv_count:      u32,            // 16..20
	emit_count:      u32,            // 20..24
	recv_refused:    u32,            // 24..28
	last_status:     tw.Axon_Status, // 28
	_pad0:           [3]u8,          // 29..32
}
#assert(size_of(Tw2_Ep_Head) == 32)

tw2_ep_head :: #force_inline proc "contextless" (ep: ^tw.Axon_Endpoint) -> ^Tw2_Ep_Head {
	if ep == nil || ep.user == nil { return nil }
	h := (^Tw2_Ep_Head)(ep.user)
	if h.magic != TW2_EP_MAGIC { return nil }
	return h
}

@(private)
tw2_pack_octava :: #force_inline proc "contextless" (o: phy.Octava) -> (word: i64, ok: bool) {
	for c in o {
		if c < TW2_OCT_MIN_I16 || c > TW2_OCT_MAX_I16 { return 0, false }
	}
	u := u64(u16(i16(o[0]))) |
		(u64(u16(i16(o[1]))) << 16) |
		(u64(u16(i16(o[2]))) << 32) |
		(u64(u16(i16(o[3]))) << 48)
	return i64(u), true
}

@(private)
tw2_unpack_octava :: #force_inline proc "contextless" (word: i64) -> phy.Octava {
	u := u64(word)
	return phy.Octava{
		i64(i16(u16(u & 0xFFFF))),
		i64(i16(u16((u >> 16) & 0xFFFF))),
		i64(i16(u16((u >> 32) & 0xFFFF))),
		i64(i16(u16((u >> 48) & 0xFFFF))),
	}
}

// Pack & certify a 2-port unit-norm Z[zeta_8, 1/sqrt(2)] quantum state into Axon_Packet_64.
tw2_pack_phase :: proc "contextless" (
	v: [2]phy.Octava,
	sde: i32,
	octant_r: u8,
) -> (p0, p1: i64, flags: u16, ok: bool) {
	if sde < 0 || sde > 255 { return 0, 0, 0, false }
	v_loc := v
	st, _, _ := phy.check_state_admissible(v_loc[:], sde)
	if st != .OK_REVERSIBLE { return 0, 0, 0, false }
	w0, ok0 := tw2_pack_octava(v[0])
	w1, ok1 := tw2_pack_octava(v[1])
	if !ok0 || !ok1 { return 0, 0, 0, false }
	f := TW2_PF_QUANT_PHASE | (u16(octant_r & 7) << 4) | (u16(sde & 0xFF) << 8)
	return w0, w1, f, true
}

// Unpack & validate an incoming QUANT_PHASE packet (unit-norm Z[zeta_8, 1/sqrt(2)]).
tw2_unpack_phase :: proc "contextless" (
	pkt: ^tw.Axon_Packet_64,
) -> (v: [2]phy.Octava, sde: i32, octant_r: u8, ok: bool) {
	if pkt == nil { return {}, 0, 0, false }
	if pkt.wire_kind != .QUANT_PHASE { return {}, 0, 0, false }
	if (pkt.flags & TW2_PF_QUANT_PHASE) == 0 { return {}, 0, 0, false }
	if (pkt.flags & TW2_PF_MEASURED) != 0 { return {}, 0, 0, false }
	v[0] = tw2_unpack_octava(pkt.payload[0])
	v[1] = tw2_unpack_octava(pkt.payload[1])
	octant_r = u8((pkt.flags >> 4) & 7)
	sde = i32((pkt.flags >> 8) & 0xFF)
	v_loc := v
	st, _, _ := phy.check_state_admissible(v_loc[:], sde)
	if st != .OK_REVERSIBLE { return {}, 0, 0, false }
	return v, sde, octant_r, true
}

@(private)
tw2_drc_add_err :: proc "contextless" (r: ^tw.Drc_Report, code: tw.Drc_Code) {
	r.errors += 1
	if int(r.code_count) < len(r.codes) {
		r.codes[r.code_count] = code
		r.code_count += 1
	}
	r.ok = false
}

// Compatible non-duplicating DRC extension over frozen `tw.tw_compile`:
// Validates (1) explicit quantum measurement boundaries AND (2) functional port contracts!
tw2_compile :: proc "contextless" (c: ^tw.TileChip) -> bool {
	base_ok := tw.tw_compile(c)
	ext_bad := false
	for i in u16(0) ..< c.n_wires {
		w := &c.wires[i]
		if w.src >= c.n_tiles || w.dst >= c.n_tiles { continue }
		sf := c.tiles[w.src].flags
		df := c.tiles[w.dst].flags
		if w.kind == .QUANT_PHASE {
			if (.QUANT not_in sf) && (.QUANT not_in df) {
				tw2_drc_add_err(&c.drc, .ERR_QUANT_DOMAIN)
				ext_bad = true
			}
		} else {
			if (.QUANT in sf) && (.QUANT_BRIDGE not_in sf) {
				tw2_drc_add_err(&c.drc, .ERR_QUANT_DOMAIN)
				ext_bad = true
			}
		}
		// Functional port-contract check (when both endpoints carry Tw2_Ep_Head)
		sh := tw2_ep_head(&c.tiles[w.src])
		dh := tw2_ep_head(&c.tiles[w.dst])
		if sh != nil && dh != nil {
			if sh.emit_port not_in dh.accept_ports {
				tw2_drc_add_err(&c.drc, .ERR_QUANT_DOMAIN)
				ext_bad = true
			}
		}
	}
	if ext_bad {
		c.compiled = false
		return false
	}
	return base_ok
}
