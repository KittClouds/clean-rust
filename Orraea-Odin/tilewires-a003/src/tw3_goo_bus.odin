package tilewires_a003

// ============================================================================
// TILEWIRES-A003 Module 4 · Live GOOnomics Wire Substrate
//   Imports frozen `gmn-a001/src` directly (exact `gmn_lerr == 0` energy ledger!)
//   and operationalizes all verified laws from MYCELIUM-SIGNAL-A001, GMN-A001,
//   and STEM-CELL-A003:
//     1. `.GOO_CLAD_LANE`: 2D 12x12 w=1 K=104 core flanked by K=2 cladding,
//        ceiling-packed STEALTH_FLAT (<= 252, 0 scars on PHYSIS!) or IMPULSE_CEIL.
//     2. `.GOO_SELECTIVE_PORE`: 2D 8x8 tissue split by an acquired K=2 membrane
//        (row 3 <-> row 4); blocks sub-threshold noise (|u[a]-u[b]| < theta_pore),
//        transiently opens conserved K_eff = 64 pore for supra-threshold signals
//        (`lerr == 0`, exact conservation!).
//     3. `.GOO_RELAY_TRUNK`: 1D 32-cell (d=31) trunk using `gmn.pool_step_1d` with
//        cold carving (r=6, thr=1) -> warm inversion (r=3, thr=2) + dead-relay bypass!
//
// Zero floats, zero `do`, zero `/` or `%`, zero heap allocations.
// ============================================================================

import tw  "../../tilewires/src"
import gmn "../../gmn-a001/src"

@(private)
abs_i64 :: #force_inline proc "contextless" (x: i64) -> i64 {
	return -x if x < 0 else x
}

@(private)
tw3_update_lerr :: #force_inline proc "contextless" (b: ^Tw3_Goo_Bus) {
	gmn.pool_sync_resid(&b.pool)
	le := abs_i64(gmn.gmn_lerr(&b.pool.ledger))
	if le > b.max_abs_lerr { b.max_abs_lerr = le }
}

tw3_goo_bus_init :: proc "contextless" (b: ^Tw3_Goo_Bus, wire_idx: u16, ext: ^Tw3_Wire_Ext) {
	b^ = {}
	b.active = true
	b.wire_idx = wire_idx
	b.medium = ext.medium
	b.drive = ext.goo_drive
	b.drive_amp = ext.goo_drive_amp
	b.pore_theta = ext.goo_pore_theta if ext.goo_pore_theta > 0 else TW3_PORE_THETA_DEF

	p := &b.pool
	p.id = wire_idx
	p.active = true
	p.chem = ext.goo_chem
	p.k_min = 2
	p.k_max = 112
	p.relax_mask = 63
	p.theta_write = gmn.GMN_THETA_STEALTH
	p.theta_q = ext.goo_theta_q if ext.goo_theta_q > 0 else 2
	p.k_hybrid = 24

	switch ext.medium {
	case .GOO_CLAD_LANE:
		// 2D 12x12 w=1 K=104 core at row 5, flanked by K=2 cladding everywhere else!
		p.dim = .DIM_2D
		p.nx = 12; p.ny = 12; p.nz = 1
		p.s_u = 7
		gmn.pool_init_edges(p, ext.goo_clad_k)
		// Carve w=1 horizontal fiber-optic lane on row 5 (c = 2 .. 7 -> d = 6 hops!)
		for c in 2 ..< 8 {
			p.kh[5 * 11 + c] = 104
		}

	case .GOO_SELECTIVE_PORE:
		// 2D 8x8 sheet with acquired K=2 membrane across row 3 <-> row 4 seam!
		p.dim = .DIM_2D
		p.nx = 8; p.ny = 8; p.nz = 1
		p.s_u = 7
		gmn.pool_init_edges(p, 48)
		b.membrane_row = 3
		// Paint K=2 acquired membrane along vertical seam row 3 <-> row 4
		for c in 0 ..< 8 {
			p.kv[3 * 8 + c] = 2
		}

	case .GOO_RELAY_TRUNK:
		// 1D 32-cell (d=31) trunk starting in cold carving mode (r=6, thr=1)
		p.dim = .DIM_1D_TRUNK
		p.nx = 32; p.ny = 1; p.nz = 1
		p.s_u = 7
		p.k_min = 4
		p.theta_write = 64
		p.theta_q = 4
		p.relay_spacing = ext.goo_relay_spacing
		p.relay_thr = ext.goo_relay_thr
		p.relay_cool_cfg = ext.goo_relay_cool
		p.relay_warm_mode = false
		gmn.pool_init_edges(p, 4)
	case .AXON_V2, .CHIRAL_FLOQUET, .HOLONOMIA_GAUGE:
	}
}

// Conserved 2D step with STEM-CELL-A003 voltage-gated selective pore across `membrane_row` (lerr == 0 exact!).
@(private)
tw3_step_2d_selective_pore :: proc "contextless" (b: ^Tw3_Goo_Bus, rx_idx: int) -> (rx_out: u32, pore_opened: bool) {
	p := &b.pool
	W := int(p.nx); H := int(p.ny); n := H * W
	du: [gmn.GMN_MAX_2D_CELLS]i32

	// Horizontal edges (ordinary conserved flux, s_k = 9)
	for r in 0 ..< H {
		row := r * W; hrow := r * (W - 1)
		for c in 0 ..< W - 1 {
			i0 := row + c; i1 := i0 + 1
			diff := i32(p.u[i0]) - i32(p.u[i1])
			ad := u32(-diff if diff < 0 else diff)
			fm := (p.kh[hrow + c] * ad) >> 9
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
		}
	}
	// Vertical edges: across `membrane_row`, voltage-gated selective pore opens K=2 -> K=64 iff ad >= pore_theta!
	for r in 0 ..< H - 1 {
		row := r * W
		for c in 0 ..< W {
			i0 := row + c; i1 := i0 + W
			diff := i32(p.u[i0]) - i32(p.u[i1])
			ad := u32(-diff if diff < 0 else diff)
			ke := p.kv[row + c]
			if r == b.membrane_row && ad >= b.pore_theta {
				ke = TW3_PORE_K_OPEN
				pore_opened = true
			}
			fm := (ke * ad) >> 9
			if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
		}
	}
	// Node updates + exact energy ledger billing
	for i in 0 ..< n {
		v := i32(p.u[i]) + du[i]
		if v < 0 { p.ledger.neg_clamps += 1; v = 0 }
		uv := u32(v)
		if i == rx_idx {
			rx_out = uv
			p.ledger.e_rx += u64(uv)
			p.u[i] = 0
		} else {
			dm_lin := uv >> p.s_u
			dm_flr := u32(1) if (dm_lin == 0 && uv > 0) else u32(0)
			p.ledger.e_damp_lin += u64(dm_lin)
			p.ledger.e_damp_floor += u64(dm_flr)
			dm := dm_lin + dm_flr
			p.u[i] = uv - dm if uv > dm else 0
		}
	}
	p.ledger.ops += u64(n * 3)
	return rx_out, pore_opened
}

// Physically drive a packet across a live GOOnomics bus (exact lerr == 0 conservation!).
tw3_goo_bus_transit :: proc "contextless" (b: ^Tw3_Goo_Bus, pkt: ^tw.Axon_Packet_64) -> (delivered: bool) {
	if !b.active || pkt == nil { return false }
	p := &b.pool

	switch b.medium {
	case .GOO_CLAD_LANE:
		// Flush residual echo cleanly (active reset law S5a) before new packet pulse!
		gmn.pool_flush_wave(p)
		tx_idx := 5 * 12 + 2
		rx_idx := 5 * 12 + 8 // d = 6 hops along w=1 K=104 lane!
		e_rx_pkt: u64 = 0
		amp := b.drive_amp if b.drive_amp > 0 else gmn.GMN_STEALTH_CAP
		// Ceiling-packed Dirichlet flat-top (STEALTH_FLAT: hold u[tx_idx] == amp <= 252, billing exact delta!) or IMPULSE_CEIL
		for t in u32(0) ..< 28 {
			if b.drive == .STEALTH_FLAT {
				if t < 8 && p.u[tx_idx] < amp {
					delta := amp - p.u[tx_idx]
					p.u[tx_idx] = amp
					p.ledger.e_tx_in += u64(delta)
				}
			} else {
				if t == 0 {
					p.u[tx_idx] += 1024
					p.ledger.e_tx_in += 1024
				}
			}
			e_rx_pkt += u64(gmn.pool_step_2d(p, rx_idx, t))
		}
		gmn.pool_flush_wave(p)
		tw3_update_lerr(b)
		b.total_e_in = p.ledger.e_tx_in + p.ledger.e_relay_in
		b.total_e_rx = p.ledger.e_rx
		b.total_scars = p.ledger.d_meas_write
		if e_rx_pkt > 0 {
			b.packets_delivered += 1
			pkt.ref_count = u16(e_rx_pkt & 0xFFFF)
			tw.tw_packet_seal(pkt)
			return true
		}
		return false

	case .GOO_SELECTIVE_PORE:
		// Map packet signal magnitude: |payload[0]| determines injection amplitude across the row 3<->4 membrane!
		// Sub-threshold noise (< pore_theta) is blocked at K=2; supra-threshold (>= pore_theta) opens K=64 pore!
		gmn.pool_flush_wave(p)
		mag := abs_i64(pkt.payload[0])
		inj := u32(mag) if mag < 252 else u32(252)
		if inj == 0 { inj = 16 }
		tx_idx := 3 * 8 + 4 // directly north of membrane seam
		rx_idx := 4 * 8 + 4 // directly south of membrane seam
		p.u[tx_idx] += inj
		p.ledger.e_tx_in += u64(inj)

		e_rx_pkt: u64 = 0
		opened_any := false
		for _ in 0 ..< 8 {
			rx_step, op := tw3_step_2d_selective_pore(b, rx_idx)
			e_rx_pkt += u64(rx_step)
			if op { opened_any = true }
		}
		gmn.pool_flush_wave(p)
		tw3_update_lerr(b)
		b.total_e_in = p.ledger.e_tx_in
		b.total_e_rx = p.ledger.e_rx
		if opened_any && e_rx_pkt >= 8 {
			b.pore_openings += 1
			b.packets_delivered += 1
			pkt.ref_count = u16(e_rx_pkt & 0xFFFF)
			tw.tw_packet_seal(pkt)
			return true
		}
		b.subthresh_blocked += 1
		return false

	case .GOO_RELAY_TRUNK:
		// Live 31-hop 1D adaptive relay trunk: cold (r=6, thr=1) -> auto-promote warm (r=3, thr=2) + dead-relay bypass!
		gmn.pool_flush_wave(p)
		rx_idx := 31
		e_rx_pkt: u64 = 0
		arr_tick: u32 = 0
		max_t: u32 = 320
		for t in u32(0) ..< max_t {
			// Periodic carving pulses while waiting for arrival
			if (t & 7) == 0 && e_rx_pkt == 0 {
				p.u[0] += 256
				p.ledger.e_tx_in += 256
			}
			r := gmn.pool_step_1d(p, rx_idx, t)
			if r > 0 {
				e_rx_pkt += u64(r)
				if arr_tick == 0 { arr_tick = t + 1 }
				break
			}
		}
		// If a dead relay blocked warm r=3, autonomously fall back / re-enable dense bypass and retry once!
		if e_rx_pkt == 0 && p.relay_spacing == 6 {
			p.relay_spacing = 3
			p.relay_thr = 1
			b.relay_failovers += 1
			for t in u32(0) ..< 256 {
				if (t & 7) == 0 && e_rx_pkt == 0 {
					p.u[0] += 256
					p.ledger.e_tx_in += 256
				}
				r := gmn.pool_step_1d(p, rx_idx, t)
				if r > 0 {
					e_rx_pkt += u64(r)
					if arr_tick == 0 { arr_tick = t + 1 }
					break
				}
			}
		}
		gmn.pool_flush_wave(p)
		tw3_update_lerr(b)
		b.total_e_in = p.ledger.e_tx_in + p.ledger.e_relay_in
		b.total_e_rx = p.ledger.e_rx
		b.total_scars = p.ledger.d_meas_write

		// Law S4 Warm Inversion: once cold trunk carves & arrives, promote r=6 -> r=3, thr=2 for warm efficiency!
		if e_rx_pkt > 0 && !p.relay_warm_mode && p.relay_spacing == 6 {
			p.relay_spacing = 3
			p.relay_thr = 2
			p.relay_warm_mode = true
			p.relay_autoscales += 1
			b.warm_promotions += 1
		}
		if e_rx_pkt > 0 {
			b.packets_delivered += 1
			pkt.ref_count = u16(arr_tick & 0xFFFF)
			tw.tw_packet_seal(pkt)
			return true
		}
		return false

	case .AXON_V2, .CHIRAL_FLOQUET, .HOLONOMIA_GAUGE:
		return false
	}
	return false
}
