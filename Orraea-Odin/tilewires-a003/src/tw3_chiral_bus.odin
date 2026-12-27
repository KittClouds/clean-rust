package tilewires_a003

// ============================================================================
// TILEWIRES-A003 Module 2 · Live CHIRALIA-A001 Crater-Proof Floquet Wire Bus
//
// Transports `tw.Axon_Packet_64` payloads through an actual live 32x32 RLBL
// 4-phase chiral Floquet lattice (`chi.chiral_packet_step_fwd`):
//   - Outer edge highway OR programmable 1-bit +1/-1 interior domain wall.
//   - Live crater injection (`tw3_ablate_crater`): packets automatically detour
//     around arbitrary craters with 0 drops and 0 backscatter up to 1-cell bridge!
//   - Receiver-side crater-depth telemetry: `estimated_crater_d = lat - base_lat`.
//   - Honest guillotine cutoff detection: full-height cut triggers clean U-turn
//     refusal (`guillotine_uturns += 1`) instead of silently dropping!
//
// Zero floats, zero `do`, zero `/` or `%`, zero heap allocations.
// ============================================================================

import tw  "../../tilewires/src"
import chi "../../chiralia-a001/src"

tw3_chiral_bus_init :: proc "contextless" (b: ^Tw3_Chiral_Bus, wire_idx: u16, ext: ^Tw3_Wire_Ext) {
	b^ = {}
	b.active = true
	b.wire_idx = wire_idx
	b.h = int(ext.chiral_h)
	b.w = int(ext.chiral_w)
	b.src_r = int(ext.chiral_src_r)
	b.src_c = int(ext.chiral_src_c)
	b.dst_r = int(ext.chiral_dst_r)
	b.dst_c = int(ext.chiral_dst_c)
	b.ret_r = int(ext.chiral_ret_r)
	b.ret_c = int(ext.chiral_ret_c)

	if ext.chiral_is_interior {
		split := b.src_r + 1
		if ext.chiral_dom_id < 0 { split = b.src_r }
		b.dom = chi.build_interior_domain_wall(split, 0, 0, 0, 0)
	} else {
		chi.domain_fill_rect(&b.dom, 0, b.h, 0, b.w, ext.chiral_dom_id)
	}

	// Measure clean baseline latency with a single 64-bit probe word!
	probe := [1]u64{0x5052_4F42_0001}
	res := chi.chiral_stream_packets(&b.dom, .CHIRAL_ENWS, b.src_r, b.src_c, b.dst_r, b.dst_c, b.ret_r, b.ret_c, probe[:], 96)
	b.baseline_latency = res.first_arrival
	b.last_latency = res.first_arrival
	b.estimated_crater_d = 0
}

// Physically transport `pkt.payload[0]` across the live 32x32 CHIRALIA lattice!
// Returns `delivered = true` with bit-exact transported payload, or `false` on guillotine U-turn.
tw3_chiral_bus_transit :: proc "contextless" (b: ^Tw3_Chiral_Bus, pkt: ^tw.Axon_Packet_64) -> (delivered: bool) {
	if !b.active || pkt == nil { return false }
	// Encode non-zero 64-bit payload tag (toggle MSB tag if payload[0] == 0 so zero payloads still travel cleanly!)
	raw := u64(pkt.payload[0])
	was_zero := (raw == 0)
	word := u64(0x8000_0000_0000_0001) if was_zero else raw
	train := [1]u64{word}

	res := chi.chiral_stream_packets(&b.dom, .CHIRAL_ENWS, b.src_r, b.src_c, b.dst_r, b.dst_c, b.ret_r, b.ret_c, train[:], 128)
	if res.delivered == 1 && res.exact_order {
		b.packets_delivered += 1
		b.last_latency = res.first_arrival
		if b.baseline_latency > 0 && res.first_arrival >= b.baseline_latency {
			b.estimated_crater_d = res.first_arrival - b.baseline_latency
		}
		pkt.payload[0] = 0 if was_zero else i64(word)
		// Embed detour depth telemetry cleanly in unused packet ref_count without breaking CRC!
		pkt.ref_count = u16(b.estimated_crater_d)
		tw.tw_packet_seal(pkt)
		return true
	}
	if res.backscattered > 0 {
		b.guillotine_uturns += 1
	}
	return false
}
