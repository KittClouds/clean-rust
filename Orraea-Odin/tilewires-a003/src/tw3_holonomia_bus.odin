package tilewires_a003

// ============================================================================
// TILEWIRES-A003 Module 3 · Live HOLONOMIA-A001 Zero-Key Camouflaged Gauge Bus
//
// Transports `tw.Axon_Packet_64` through an actual live 32x32 HOLONOMIA
// discrete lattice gauge field (`hol.Gauge_Z256` + `hol.Gauge_Q8`):
//   1. Plants all 8 bytes of `pkt.payload[0]` as interior Z_256 plaquette fluxes
//      plus packet header integrity in the 2 zero-curvature torus homology cycles.
//   2. Applies full-grid random vertex gauge camouflage (`99.6%` RAM mutation/hop!)
//      on BOTH Z_256 and Q_8 grids (`zero decryption key`!).
//   3. If a Byzantine single-edge forgery hits mid-flight, local 2x2 curvature
//      syndrome (`hol.z256_localize_single_edge_forgery`) pinpoints the exact
//      corrupted edge (r, c, orientation, delta) and auto-heals it before readout!
//   4. If an interior crater is wiped mid-flight, Discrete Stokes' Theorem
//      (`hol.z256_perimeter_wilson_loop`) verifies aggregate flux strictly from
//      the intact outer rim!
//
// Zero floats, zero `do`, zero `/` or `%`, zero heap allocations.
// ============================================================================

import tw  "../../tilewires/src"
import hol "../../holonomia-a001/src"

tw3_gauge_bus_init :: proc "contextless" (b: ^Tw3_Gauge_Bus, wire_idx: u16, ext: ^Tw3_Wire_Ext) {
	b^ = {}
	b.active = true
	b.wire_idx = wire_idx
	b.camouflage = ext.gauge_camouflage
	b.auto_heal = ext.gauge_auto_heal
	b.use_q8 = ext.gauge_use_q8
	b.rng_seed = u64(0x484F_4C4F_0001) ~ (u64(wire_idx + 1) * 0x9E37_79B9_7F4A_7C15)
}

tw3_gauge_bus_transit :: proc "contextless" (b: ^Tw3_Gauge_Bus, pkt: ^tw.Axon_Packet_64) -> (delivered: bool) {
	if !b.active || pkt == nil { return false }

	// 1. Fresh flat gauge field for this packet hop + plant all 8 payload[0] bytes at plaquettes (11..14, 11..12)
	//    (inside the 6x6 box [10, 16) x [10, 16) with anti-flux sinks parked safely at col 30!)
	b.gz = {}
	b.expected_flux = {}
	raw := u64(pkt.payload[0])
	crater_sum: u8 = 0
	for bi in u32(0) ..< 8 {
		byte_v := u8((raw >> (bi * 8)) & 0xFF)
		pr := 11 + int(bi & 3)
		pc := 11 + int((bi >> 2) & 1)
		hol.z256_plant_flux(&b.gz, pr, pc, 30, byte_v)
		b.expected_flux[pr][pc] += byte_v
		b.expected_flux[pr][30] -= byte_v
		crater_sum += byte_v
	}
	// Plant src_id & dst_id integrity bytes into the 2 zero-curvature global torus homology cycles!
	sx := u8(pkt.src_id & 0xFF)
	sy := u8(pkt.dst_id & 0xFF)
	hol.z256_plant_torus_homology(&b.gz, sx, sy)

	if b.use_q8 {
		b.gq = {}
		hol.q8_plant_flux(&b.gq, 12, 12, 28, hol.Q8_PI)
	}

	// 2. Apply full-grid zero-key vertex gauge camouflage (~99.6% of 2,048 B mutates into random noise!)
	if b.camouflage {
		before := b.gz
		hol.z256_camouflage_tick(&b.gz, &b.rng_seed)
		b.last_ram_mutated = u32(hol.z256_count_changed_edges(&before, &b.gz))
		b.camouflage_ticks += 1
		if b.use_q8 {
			hol.q8_camouflage_tick(&b.gq, &b.rng_seed)
		}
	}

	// 3. Apply any pending mid-flight Byzantine single-edge forgery (live ablation test!)
	if b.pending_forge {
		if b.forge_is_vert {
			b.gz.vy[b.forge_r & hol.HOLO_MASK][b.forge_c & hol.HOLO_MASK] += b.forge_delta
		} else {
			b.gz.hx[b.forge_r & hol.HOLO_MASK][b.forge_c & hol.HOLO_MASK] += b.forge_delta
		}
		b.pending_forge = false

		// Local 2x2 curvature syndrome localization!
		loc := hol.z256_localize_single_edge_forgery(&b.gz, &b.expected_flux)
		if loc.found {
			if b.auto_heal {
				if loc.is_vert {
					b.gz.vy[loc.r][loc.c] -= loc.delta
				} else {
					b.gz.hx[loc.r][loc.c] -= loc.delta
				}
				b.forgeries_healed += 1
			} else {
				b.forgeries_refused += 1
				return false
			}
		} else if loc.nonzero_plaquettes > 0 {
			b.forgeries_refused += 1
			return false
		}
	}

	// 4. Optional dead-crater interior wipe test: prove Discrete Stokes' Theorem recovers exact crater sum!
	if b.pending_crater_wipe {
		_ = hol.z256_wipe_crater_interior(&b.gz, b.crater_r0, b.crater_r1, b.crater_c0, b.crater_c1, 0xA5)
		stokes_got := hol.z256_perimeter_wilson_loop(&b.gz, b.crater_r0, b.crater_r1, b.crater_c0, b.crater_c1)
		b.pending_crater_wipe = false
		if stokes_got != crater_sum {
			b.forgeries_refused += 1
			return false
		}
		b.stokes_crater_reads += 1
		// Aggregate crater flux verified intact strictly from outer perimeter!
		b.packets_delivered += 1
		return true
	}

	// 5. Read back all 8 payload bytes & both torus homology bytes strictly via gauge-invariant closed loops!
	rec: u64 = 0
	for bi in u32(0) ..< 8 {
		pr := 11 + int(bi & 3)
		pc := 11 + int((bi >> 2) & 1)
		v := hol.z256_plaquette(&b.gz, pr, pc)
		rec |= u64(v) << (bi * 8)
	}
	rx_sx := hol.z256_torus_cycle_x(&b.gz, 0)
	rx_sy := hol.z256_torus_cycle_y(&b.gz, 0)
	if rx_sx != sx || rx_sy != sy {
		b.forgeries_refused += 1
		return false
	}
	if b.use_q8 {
		// Verify non-Abelian conjugacy class survived camouflage!
		wq := hol.q8_plaquette(&b.gq, 12, 12)
		if hol.q8_conj_class(wq) != hol.q8_conj_class(hol.Q8_PI) {
			b.forgeries_refused += 1
			return false
		}
	}

	pkt.payload[0] = i64(rec)
	tw.tw_packet_seal(pkt)
	b.packets_delivered += 1
	return true
}
