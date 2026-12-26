package quantsugi

import "core:testing"
import qst "../../qst/src"

@(test)
test_wave_layout_and_overflow_refusal :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Q_Wave_128), 128)
	testing.expect_value(t, align_of(Q_Wave_128), 64)
	testing.expect_value(t, size_of(Qk_Fano_Cell), 8)

	// Overflow guard: amplitude above GROVER_AMP_CEIL must fail closed.
	w: Q_Wave_128
	w.re[0] = i32(GROVER_AMP_CEIL + 1)
	m: Q_Metrics
	_, _, ok := wave_grover_amplify_target(&w, 3, true, &m, nil)
	testing.expect(t, !ok, "amplitude above GROVER_AMP_CEIL must refuse")
	testing.expect_value(t, m.refusals, u32(1))

	// Zero-norm guard.
	z: Q_Wave_128
	_, _, ok_z := wave_grover_amplify_target(&z, 3, true, &m, nil)
	testing.expect(t, !ok_z, "zero-norm wave must refuse")
	testing.expect_value(t, m.refusals, u32(2))

	// Valid uniform start reaches Born dominance in 2 Grover beats (3721/4096 = 90.8%).
	u: Q_Wave_128
	wave_prepare_uniform(&u)
	chain: qst.Qst_Chain
	lane1, dom1, ok1 := wave_grover_amplify_target(&u, 7, true, &m, &chain)
	testing.expect(t, ok1)
	testing.expect_value(t, lane1, u8(7))
	testing.expect(t, !dom1)
	lane2, dom2, ok2 := wave_grover_amplify_target(&u, 7, true, &m, &chain)
	testing.expect(t, ok2)
	testing.expect_value(t, lane2, u8(7))
	testing.expect(t, dom2)
	testing.expect_value(t, chain.epoch, u64(2))
}

@(test)
test_gf16_cauchy_mds_d5_exhaustive :: proc(t: ^testing.T) {
	code: Gf16_Code
	gf16_code_init(&code)

	// Verify GF(16) multiplicative inverse for every nonzero element.
	for x in u8(1) ..< 16 {
		testing.expect_value(t, code.mul[x][code.inv[x]], u8(1))
	}

	// Exhaustive 4,096-codeword check: exact minimum distance d == 5 and 35/35 triads invertible.
	min_d, triads_valid := gf16_verify_min_distance(&code)
	testing.expect_value(t, min_d, 5)
	testing.expect_value(t, triads_valid, 35)

	// Verify H * cw == 0 for sample codewords and EVERY identical-delta pair is detected by H.
	cw := gf16_encode_nibbles(&code, 5, 11, 14)
	_, sm := gf16_syndromes_nibbles(&code, cw)
	testing.expect_value(t, sm, u8(0))

	for i in 0 ..< MEMBERS {
		for j in i + 1 ..< MEMBERS {
			for delta in u8(1) ..< 16 {
				bad := cw
				bad[i] ~= delta
				bad[j] ~= delta
				_, bad_mask := gf16_syndromes_nibbles(&code, bad)
				testing.expect(t, bad_mask != 0, "identical-delta pair must never cancel syndromes")
				cert, _, rec, _, agree := fano_decode_plane(&code, bad, 0)
				testing.expect(t, cert, "identical-delta pair must certify uniquely under d=5")
				testing.expect_value(t, agree, 5)
				testing.expect(t, rec == cw, "identical-delta pair must recover exact original codeword")
			}
		}
	}
}

// Helper: builds 4 distinct 32x32 worlds sharing an identical 8x8 central motif (12..19, 12..19).
// Outer tapestry uses deterministic pseudorandom states in 0..11 (12^3 = 1,728 > 1,024),
// while states 12, 13, 14, 15 are reserved strictly as the 4 unique single-cell world beacons at (2, 2).
@(private)
make_schrodinger_worlds :: proc "contextless" () -> (worlds: [4]Q_Morph_Picture) {
	for w in 0 ..< 4 {
		rng := u64(0x517C_C1B7_2722_0A95) ~ (u64(w + 1) * 0x9E37_79B9_7F4A_7C15)
		for y in 0 ..< SIDE {
			for x in 0 ..< SIDE {
				idx := cell_index(x, y)
				if x >= 12 && x < 20 && y >= 12 && y < 20 {
					// Shared central motif across all 4 worlds (states 1..4).
					worlds[w].cells[idx] = u8(1 + (((x - 12) + (y - 12) * 3) & 3))
				} else {
					// Pseudorandom state in 0..11 (zero division: map 4-bit nibble into 0..11).
					z := qk_rand(&rng)
					n := u8(z & 15)
					if n >= 12 {
						n -= 12
					}
					worlds[w].cells[idx] = n
				}
			}
		}
		// Unique single-cell world beacon at (2, 2): state 12 + w appears nowhere else in any world.
		worlds[w].cells[cell_index(2, 2)] = u8(12 + w)
	}
	return
}

@(test)
test_morph_schrodinger_superposition_and_cryo_parity :: proc(t: ^testing.T) {
	worlds := make_schrodinger_worlds()
	atlas: Q_Morph_Atlas
	qk_morph_atlas_init(&atlas, true)
	for &w in worlds {
		testing.expect(t, qk_morph_atlas_add_world(&atlas, &w))
	}

	// 1. Seed ONLY the shared 8x8 core -> must NOT hallucinate a single world!
	sheet_ambig: Q_Morph_Sheet
	qk_morph_sheet_superposed(&sheet_ambig, &atlas)
	for y in 12 ..< 20 {
		for x in 12 ..< 20 {
			qk_morph_seed_cell(&sheet_ambig, x, y, worlds[0].cells[cell_index(x, y)])
		}
	}
	m_ambig: Q_Metrics
	end_ambig := qk_morph_heal(&sheet_ambig, &atlas, MORPH_DEFAULT, &m_ambig)
	testing.expect_value(t, end_ambig, Q_Morph_End.OPEN_SUPERPOSED)
	// Beacon cell (2,2) must remain superposed across multiple worlds (zero hallucination).
	testing.expect(t, sheet_ambig.phase[cell_index(2, 2)] == .SUPERPOSED)

	// 2. Drop 1 single cue cell at (2, 2) for each world w in 0..3 -> must collapse 1024/1024 exact!
	for w in 0 ..< 4 {
		s_cryo := sheet_ambig
		s_eager := sheet_ambig
		qk_morph_seed_cell(&s_cryo, 2, 2, worlds[w].cells[cell_index(2, 2)])
		qk_morph_seed_cell(&s_eager, 2, 2, worlds[w].cells[cell_index(2, 2)])
		// Force full dirty on both so initial state matches.
		for i in 0 ..< CELLS {
			s_cryo.dirty[i] = 1
			s_eager.dirty[i] = 1
		}

		cfg_cryo := MORPH_DEFAULT
		cfg_eager := MORPH_DEFAULT
		cfg_eager.cryo_skip = false

		mc, me: Q_Metrics
		ec := qk_morph_heal(&s_cryo, &atlas, cfg_cryo, &mc)
		ee := qk_morph_heal(&s_eager, &atlas, cfg_eager, &me)
		testing.expect_value(t, ec, Q_Morph_End.WHOLE_CRYSTAL)
		testing.expect_value(t, ee, Q_Morph_End.WHOLE_CRYSTAL)

		ok_c, cnt_c := qk_morph_matches(&s_cryo, &worlds[w])
		testing.expect(t, ok_c, "collapsed world must match 1024/1024 cells")
		testing.expect_value(t, cnt_c, CELLS)

		// Bit-exact Cryostasis parity check: state, phase, supp, and wave must be identical!
		testing.expect(t, s_cryo.state == s_eager.state, "cryo state parity")
		testing.expect(t, s_cryo.phase == s_eager.phase, "cryo phase parity")
		testing.expect(t, s_cryo.supp == s_eager.supp, "cryo supp parity")
		testing.expect(t, s_cryo.wave == s_eager.wave, "cryo wave parity")
		testing.expect(t, mc.cryo_skips > 0, "cryo must skip calm cells")
	}
}

@(test)
test_fano_mds_identical_delta_and_cryo_parity :: proc(t: ^testing.T) {
	code: Gf16_Code
	gf16_code_init(&code)

	rng := u64(0x1234_5678_9ABC_DEF0)
	pic: Qk_Fano_Picture
	for i in 0 ..< CELLS {
		z := qk_rand(&rng)
		pic[i] = {u8(z), u8(z >> 8), u8(z >> 16)}
	}
	base: Qk_Fano_Sheet
	qk_fano_draw(&code, &pic, &base)
	testing.expect(t, qk_fano_sound(&code, &base))

	// Test all 21 identical-delta member pairs on 10 families (210 cases in unit test; 4200 in CLI).
	for f in 0 ..< 10 {
		for m0 in 0 ..< MEMBERS {
			for m1 in m0 + 1 ..< MEMBERS {
				s_cryo := base
				s_eager := base
				delta := u8((qk_rand(&rng) & 0xFE) | 1)
				qk_fano_hurt_identical_delta(&s_cryo, f * 97 & SIDE_MASK, m0, m1, delta)
				qk_fano_hurt_identical_delta(&s_eager, f * 97 & SIDE_MASK, m0, m1, delta)

				mc, me: Q_Metrics
				cfg_c := FANO_DEFAULT
				cfg_e := FANO_DEFAULT
				cfg_e.cryo_skip = false
				end_c, _ := qk_fano_heal(&code, &s_cryo, cfg_c, &mc)
				end_e, _ := qk_fano_heal(&code, &s_eager, cfg_e, &me)
				testing.expect_value(t, end_c, Q_Fano_End.WHOLE)
				testing.expect_value(t, end_e, Q_Fano_End.WHOLE)
				testing.expect(t, s_cryo == base, "identical-delta pair must heal byte-identically")
				testing.expect(t, s_cryo == s_eager, "fano cryo parity")
				testing.expect(t, mc.cryo_skips > 0)
			}
		}
	}

	// Verify 21x21 hole heals 100% cleanly and matches base byte-for-byte.
	s_hole := base
	qk_fano_hurt_rect(&s_hole, .HOLE, 3, 5, 21, 21, &rng)
	mh: Q_Metrics
	end_h, _ := qk_fano_heal(&code, &s_hole, FANO_DEFAULT, &mh)
	testing.expect_value(t, end_h, Q_Fano_End.WHOLE)
	testing.expect(t, s_hole == base, "21x21 hole must heal byte-identically")
}
