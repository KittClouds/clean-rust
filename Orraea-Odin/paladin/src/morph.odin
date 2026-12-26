package paladin

import "core:math/bits"

// PALADIN-MORPH · Morphogenetic Error Correction & Gauge-Promotion Hazard Interlock
// Enforces: SCRUB(C_1) -> MIGRATE(P) -> HAZARD_MASK(G_1 \ G_2) -> DISCHARGE(FORAGE | MNEMOSYNE)

RM16_G1 := [5]u16{
	0xFFFF, // 1
	0xAAAA, // x0  (promoted to logical bit #6 in Stage 2!)
	0xCCCC, // x1
	0xF0F0, // x2
	0xFF00, // x3
}

RM16_L1 := [6]u16{
	0x8888, // x0 & x1
	0xA0A0, // x0 & x2
	0xAA00, // x0 & x3
	0xC0C0, // x1 & x2
	0xCC00, // x1 & x3
	0xF000, // x2 & x3
}

Rm16_Tables :: struct {
	syn_rec:  [32]u16,   // 5-bit RM(2,4) syndrome -> 1-bit error mask
	g1_all:   [32]u16,
	rref_g2:  [4]u16,    // G_2 = span{1, x1, x2, x3}
	pivs_g2:  [4]u8,
	o_duals:  [7]u16,    // Exact dual readout functionals for C_2 / G_2
}

rm16_syndrome :: #force_inline proc "contextless" (v: u16) -> (s: u8) {
	for i in 0..<5 {
		if (bits.count_ones(v & RM16_G1[i]) & 1) != 0 {
			s |= u8(1) << u32(i)
		}
	}
	return s
}

rm16_in_g2 :: #force_inline proc "contextless" (tbl: ^Rm16_Tables, v: u16) -> bool {
	rem := v
	for i in 0..<4 {
		pc := u32(tbl.pivs_g2[i])
		if ((rem >> pc) & 1) != 0 {
			rem ~= tbl.rref_g2[i]
		}
	}
	return rem == 0
}

rm16_tables_init :: proc "contextless" (tbl: ^Rm16_Tables) {
	for i in 0..<32 {
		tbl.syn_rec[i] = 0xFFFF
		v: u16 = 0
		for b in 0..<5 {
			if ((i >> u32(b)) & 1) != 0 {
				v ~= RM16_G1[b]
			}
		}
		tbl.g1_all[i] = v
	}
	tbl.syn_rec[0] = 0
	for q in 0..<16 {
		e := u16(1) << u32(q)
		tbl.syn_rec[rm16_syndrome(e)] = e
	}
	// RREF of G_2 = {1, x1, x2, x3}
	g2 := [4]u16{RM16_G1[0], RM16_G1[2], RM16_G1[3], RM16_G1[4]}
	ri := 0
	for col in 0..<16 {
		p := -1
		for i := ri; i < 4; i += 1 {
			if ((g2[i] >> u32(col)) & 1) != 0 {
				p = i
				break
			}
		}
		if p == -1 {
			continue
		}
		tmp := g2[ri]; g2[ri] = g2[p]; g2[p] = tmp
		for i in 0..<4 {
			if i != ri && ((g2[i] >> u32(col)) & 1) != 0 {
				g2[i] ~= g2[ri]
			}
		}
		tbl.pivs_g2[ri] = u8(col)
		ri += 1
	}
	tbl.rref_g2 = g2

	// Solve exact dual functionals O_0..O_6 for [G_2 (4), L_1 (6), x0 (1)]
	all11: [11]u16
	all11[0] = RM16_G1[0]
	all11[1] = RM16_G1[2]
	all11[2] = RM16_G1[3]
	all11[3] = RM16_G1[4]
	for k in 0..<6 {
		all11[4 + k] = RM16_L1[k]
	}
	all11[10] = RM16_G1[1] // promoted x0!

	for k in 0..<7 {
		mat: [11]u32
		for r in 0..<11 {
			rhs: u32 = (r == 4 + k) ? 1 : 0
			mat[r] = u32(all11[r]) | (rhs << 16)
		}
		pivs: [11]u8
		rr := 0
		for col in 0..<16 {
			p := -1
			for i := rr; i < 11; i += 1 {
				if ((mat[i] >> u32(col)) & 1) != 0 {
					p = i
					break
				}
			}
			if p == -1 {
				continue
			}
			tmp := mat[rr]; mat[rr] = mat[p]; mat[p] = tmp
			for i in 0..<11 {
				if i != rr && ((mat[i] >> u32(col)) & 1) != 0 {
					mat[i] ~= mat[rr]
				}
			}
			pivs[rr] = u8(col)
			rr += 1
		}
		sol: u16 = 0
		for i in 0..<rr {
			if ((mat[i] >> 16) & 1) != 0 {
				sol |= u16(1) << u32(pivs[i])
			}
		}
		tbl.o_duals[k] = sol
	}
}

morph_compute_hazard_mask :: proc "contextless" (tbl: ^Rm16_Tables) -> (pmask: u64) {
	for gi in 0..<5 {
		g := RM16_G1[gi]
		if !rm16_in_g2(tbl, g) {
			for k in 0..<7 {
				if (bits.count_ones(tbl.o_duals[k] & g) & 1) != 0 {
					pmask |= u64(1) << u32(k)
				}
			}
		}
	}
	return pmask
}

// Intra-block morphogenetic migration G_1 -> G_2: refuses silent commitment of promoted bits!
// enforce_prescrub: true repairs a damaged source first, false refuses it. Neither migrates damage.
// The result always waits for a discharge below, because bit 6 was gauge until now and its value is unknown.
morph_migrate_rm16_g1_to_g2 :: proc "contextless" (
	tbl: ^Rm16_Tables,
	state_v: u16,
	enforce_prescrub: bool,
) -> (migrated: u16, rcpt: Paladin_Receipt_64) {
	rcpt = receipt_init(.MORPH, .CERTIFIED_CLEAN, 4)
	rcpt.probe_cost = 5
	s1 := rm16_syndrome(state_v)
	rcpt.syndrome_u64 = u64(s1)
	cur := state_v
	if s1 != 0 {
		if !enforce_prescrub {
			rcpt.status = .REFUSED_UNSCRUBBED_MIGRATION
			return 0, rcpt
		}
		rec := tbl.syn_rec[s1]
		if rec == 0xFFFF {
			rcpt.status = .REJECTED_OUT_OF_RADIUS
			return 0, rcpt
		}
		cur ~= rec
		rcpt.error_witness_u64 = u64(rec)
		rcpt.repaired_weight = 1
	}
	rcpt.flags |= PALADIN_FLAG_SCRUBBED
	pmask := morph_compute_hazard_mask(tbl)
	rcpt.promoted_logical_mask = pmask
	if pmask != 0 {
		rcpt.status = .UNRESOLVED_GAUGE_PROMOTED
		rcpt.flags |= PALADIN_FLAG_DISCHARGE_REQUIRED
	}
	return cur, rcpt
}

// Inter-code morphogenetic migration RM16 -> BCH64 with Mandatory Pre-Migration Scrub Interlock!
morph_migrate_16_to_64 :: proc "contextless" (
	rm_tbl: ^Rm16_Tables,
	p_cols: ^[16]u64,
	state_16: u16,
	enforce_prescrub: bool,
) -> (out_64: u64, rcpt: Paladin_Receipt_64) {
	rcpt = receipt_init(.MORPH, .CERTIFIED_CLEAN, 4)
	rcpt.probe_cost = 5
	s1 := rm16_syndrome(state_16)
	rcpt.syndrome_u64 = u64(s1)
	cur := state_16
	if s1 != 0 {
		if !enforce_prescrub {
			rcpt.status = .REFUSED_UNSCRUBBED_MIGRATION
			return 0, rcpt
		}
		rec := rm_tbl.syn_rec[s1]
		if rec == 0xFFFF {
			rcpt.status = .REJECTED_OUT_OF_RADIUS
			return 0, rcpt
		}
		cur ~= rec
		rcpt.error_witness_u64 = u64(rec)
		rcpt.repaired_weight = 1
		rcpt.status = .REPAIRED_WITHIN_RADIUS
	}
	rcpt.flags |= PALADIN_FLAG_SCRUBBED
	return morph_apply_p(p_cols, cur), rcpt
}

morph_apply_p :: #force_inline proc "contextless" (p_cols: ^[16]u64, v: u16) -> (out: u64) {
	for j in 0..<16 {
		if ((v >> u32(j)) & 1) != 0 {
			out ~= p_cols[j]
		}
	}
	return out
}

// Reads logical bit k (0..6) of a scrubbed RM16 state.
morph_read_bit :: #force_inline proc "contextless" (tbl: ^Rm16_Tables, state: u16, k: int) -> u64 {
	return u64(bits.count_ones(tbl.o_duals[k] & state) & 1)
}

@(private)
morph_settled :: proc "contextless" (r: Paladin_Receipt_64) -> (out: Paladin_Receipt_64) {
	out = r
	out.flags = (r.flags & ~PALADIN_FLAG_DISCHARGE_REQUIRED) | PALADIN_FLAG_DISCHARGED
	out.status = .REPAIRED_WITHIN_RADIUS if r.repaired_weight != 0 else .CERTIFIED_CLEAN
	return out
}

@(private)
morph_awaits_discharge :: proc "contextless" (r: Paladin_Receipt_64) -> bool {
	return r.organ == .MORPH && r.status == .UNRESOLVED_GAUGE_PROMOTED && (r.flags & PALADIN_FLAG_DISCHARGE_REQUIRED) != 0
}

// Discharge by witness (FORAGE): someone observed the true value of the promoted bits.
// Every promoted bit must be witnessed, or the state stays unresolved and unchanged.
morph_discharge_witness :: proc "contextless" (
	tbl: ^Rm16_Tables,
	state: u16,
	rcpt: Paladin_Receipt_64,
	witness_mask: u64,
	witness_bits: u64,
) -> (settled: u16, out: Paladin_Receipt_64) {
	if !morph_awaits_discharge(rcpt) || (rcpt.promoted_logical_mask & ~witness_mask) != 0 || rm16_syndrome(state) != 0 {
		return state, rcpt
	}
	settled = state
	if morph_read_bit(tbl, state, 6) != ((witness_bits >> 6) & 1) {
		settled ~= RM16_G1[1] // x0 flips bit 6 and no other logical bit
	}
	return settled, morph_settled(rcpt)
}

// Discharge by ledger (MNEMOSYNE): the gauge drift since encoding was recorded, and is undone here.
// An entry that is not a stage 1 gauge element cannot be drift, and is refused.
morph_discharge_ledger :: proc "contextless" (
	tbl: ^Rm16_Tables,
	state: u16,
	rcpt: Paladin_Receipt_64,
	recorded_drift: u16,
) -> (settled: u16, out: Paladin_Receipt_64) {
	known := false
	for g in tbl.g1_all {
		known ||= g == recorded_drift
	}
	if !morph_awaits_discharge(rcpt) || !known || rm16_syndrome(state) != 0 {
		return state, rcpt
	}
	return state ~ recorded_drift, morph_settled(rcpt)
}

// Builds a lawful RM(2,4) [[16,6,4]] -> Seeker [[64,38,6]] map P: the five stage 1 gauge generators go to
// gauge generators, the six logicals to six independent logicals, and the rest of the space to zero.
morph_p_cols_init :: proc "contextless" (bch: ^Bch64_Tables, p_cols: ^[16]u64) {
	// Six words that satisfy all checks and are independent of each other and of the gauge
	span: [64]u64 // span[b] has b as its lowest bit
	join :: proc "contextless" (span: ^[64]u64, v: u64) -> bool {
		rem := v
		for rem != 0 {
			b := bits.count_trailing_zeros(rem)
			if span[b] == 0 {
				span[b] = rem
				return true
			}
			rem ~= span[b]
		}
		return false
	}
	is_pivot: u64 = 0
	for i in 0..<BCH64_M {
		_ = join(&span, bch.rref_rows[i])
		is_pivot |= u64(1) << u32(bch.rref_pivs[i])
	}
	targets: [16]u64
	for i in 0..<5 {
		targets[i] = BCH64_MASKS[i]
	}
	found := 0
	for fc in 0..<BCH64_N {
		if found == 6 {
			break
		}
		if ((is_pivot >> u32(fc)) & 1) != 0 {
			continue
		}
		v := u64(1) << u32(fc)
		for i in 0..<BCH64_M {
			if ((bch.rref_rows[i] >> u32(fc)) & 1) != 0 {
				v |= u64(1) << u32(bch.rref_pivs[i])
			}
		}
		if join(&span, v) {
			targets[5 + found] = v
			found += 1
		}
	}
	// A basis of all 16-bit words: gauge, logicals, then unit vectors. The high half records the combination.
	rows: [16]u32
	small: [64]u64
	n := 0
	for g in RM16_G1 {
		rows[n] = u32(g)
		n += 1
	}
	for l in RM16_L1 {
		rows[n] = u32(l)
		n += 1
	}
	for i in 0..<n {
		_ = join(&small, u64(rows[i]))
	}
	for j in 0..<16 {
		if n < 16 && join(&small, u64(1) << u32(j)) {
			rows[n] = u32(1) << u32(j)
			n += 1
		}
	}
	for i in 0..<16 {
		rows[i] |= u32(1) << u32(16 + i)
	}
	for col in 0..<16 {
		p := col
		for ((rows[p] >> u32(col)) & 1) == 0 {
			p += 1
		}
		rows[col], rows[p] = rows[p], rows[col]
		for i in 0..<16 {
			if i != col && ((rows[i] >> u32(col)) & 1) != 0 {
				rows[i] ~= rows[col]
			}
		}
	}
	for j in 0..<16 {
		p_cols[j] = 0
		for k in 0..<16 {
			if ((rows[j] >> u32(16 + k)) & 1) != 0 {
				p_cols[j] ~= targets[k]
			}
		}
	}
}

// Baseline for comparison only: majority vote over three copies.
tmr_vote_u64 :: #force_inline proc "contextless" (a: u64, b: u64, c: u64) -> u64 {
	return (a & b) | (b & c) | (a & c)
}
