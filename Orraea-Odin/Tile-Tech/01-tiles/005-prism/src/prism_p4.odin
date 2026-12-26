package prism

// ============================================================================
// Chamber P4 · Horizons — Exhaustive 256 -> 148 2-State 1b->1b Mealy Hierarchy
//   Tier 0  : Combinational 0-state (Glasswing alone)     =   4
//   Tier 1a : 1-tick startup transient -> 0-state         =  12
//   Tier 1b : True 1-lag Echo FIR (y_t = F(x_t, x_{t-1})) =  24
//   Tier 2  : Infinite-memory IIR Hinge (non-FIR)         = 108
// Verified 108/108 non-FIR via >=4-tick suffix collisions (exact u64 sig!).
// Note: 2 + 4 + 8 + 16 + 32 = 62 words (fits in ONE u64 bitmask!)
// Zero floats, zero heap allocs.
// ============================================================================

PRISM_P4_Report :: struct {
	raw_machines:     int,
	distinct_cnt:     int,
	tier0_comb:       int,
	tier1a_transient: int,
	tier1b_echo_fir:  int,
	tier2_iir_hinge:  int,
	non_fir_verified: int,
	all_ok:           bool,
}

@(private)
pr_mealy_sig62 :: proc "contextless" (tb, ob: u8) -> u64 {
	// Words of length L = 1..5 in lex order: total 62 bits!
	// nxt(q, x) = (tb >> (2*q + x)) & 1; out(q, x) = (ob >> (2*q + x)) & 1
	sig: u64 = 0
	bit_pos: uint = 0
	for L in 1..=5 {
		cnt := 1 << uint(L)
		for w in 0..<cnt {
			q: u8 = 0
			last_y: u8 = 0
			for p := L - 1; p >= 0; p -= 1 {
				x := u8((w >> uint(p)) & 1)
				idx := uint(2 * q + x)
				last_y = (ob >> idx) & 1
				q = (tb >> idx) & 1
			}
			if last_y != 0 {
				sig |= u64(1) << bit_pos
			}
			bit_pos += 1
		}
	}
	return sig
}

pr_run_p4 :: proc "contextless" (core: ^PRISM_Observatory_Core) -> (rep: PRISM_P4_Report) {
	rep.raw_machines = 256
	n_uniq := 0
	for tb in 0..<16 {
		for ob in 0..<16 {
			sig := pr_mealy_sig62(u8(tb), u8(ob))
			dup := false
			for i in 0..<n_uniq {
				if core.p4_sigs[i] == sig { dup = true; break }
			}
			if !dup {
				core.p4_sigs[n_uniq] = sig
				core.p4_nxt[n_uniq]  = u8(tb)
				core.p4_out[n_uniq]  = u8(ob)
				n_uniq += 1
			}
		}
	}
	rep.distinct_cnt = n_uniq

	for i in 0..<n_uniq {
		sig := core.p4_sigs[i]
		tb  := core.p4_nxt[i]
		// Check combinational: across all 62 words, output depends ONLY on w[-1] (x_t)
		seen_y: [2]u8
		bit_pos: uint = 0
		for L in 1..=5 {
			cnt := 1 << uint(L)
			for w in 0..<cnt {
				last_x := w & 1
				y := u8((sig >> bit_pos) & 1)
				seen_y[last_x] |= u8(1) << y
				bit_pos += 1
			}
		}
		if seen_y[0] != 3 && seen_y[1] != 3 {
			core.p4_tier[i] = 0
			rep.tier0_comb += 1
			continue
		}
		n00 := (tb >> 0) & 1
		n01 := (tb >> 1) & 1
		n10 := (tb >> 2) & 1
		n11 := (tb >> 3) & 1
		if n00 == n10 && n01 == n11 {
			if n00 == n01 {
				core.p4_tier[i] = 1
				rep.tier1a_transient += 1
			} else {
				core.p4_tier[i] = 2
				rep.tier1b_echo_fir += 1
			}
		} else {
			core.p4_tier[i] = 3
			rep.tier2_iir_hinge += 1
			// Verify non-FIR via >=4-tick 3-bit suffix collision (words of length 4 & 5: offsets 14..61)
			suf3_mask: [8]u8
			bp: uint = 0
			for L in 1..=5 {
				cnt := 1 << uint(L)
				for w in 0..<cnt {
					if L >= 4 {
						s3 := w & 7
						y := u8((sig >> bp) & 1)
						suf3_mask[s3] |= u8(1) << y
					}
					bp += 1
				}
			}
			coll := false
			for s3 in 0..<8 {
				if suf3_mask[s3] == 3 { coll = true; break }
			}
			if coll { rep.non_fir_verified += 1 }
		}
	}

	rep.all_ok = (rep.distinct_cnt == 148 &&
		rep.tier0_comb == 4 &&
		rep.tier1a_transient == 12 &&
		rep.tier1b_echo_fir == 24 &&
		rep.tier2_iir_hinge == 108 &&
		rep.non_fir_verified == 108)

	dig: u64 = 0x5034_0001
	for i in 0..<n_uniq { dig = pr_mix64(dig, core.p4_sigs[i] ~ u64(core.p4_tier[i])) }
	pr_emit_profile(core, PRISM_Profile_Receipt_64{
		magic_ver        = PRISM_MAGIC,
		chamber_id       = PRISM_CH_P4,
		specimen_kind    = PRISM_SK_GW_CS,
		dim_n            = 2,
		belnap_status    = 1 if rep.all_ok else 2,
		pop_total        = u32(rep.distinct_cnt),
		finite_reachable = u32(rep.tier0_comb + rep.tier1a_transient + rep.tier1b_echo_fir + rep.tier2_iir_hinge),
		vol_b_low        = u32(rep.tier0_comb + rep.tier1a_transient + rep.tier1b_echo_fir),
		vol_b_high       = u32(rep.distinct_cnt),
		horizon_align    = i16(rep.tier2_iir_hinge),
		custody_digest   = dig,
	})
	return rep
}
