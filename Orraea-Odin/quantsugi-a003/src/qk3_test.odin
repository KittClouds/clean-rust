package quantsugi_a003

import "core:testing"
import qk1 "../../quantsugi-a001/src"
import qk2 "../../quantsugi-a002/src"

@(test)
test_mds_early_exit_bit_exact_parity :: proc(t: ^testing.T) {
	code := new(qk1.Gf16_Code)
	defer free(code)
	qk1.gf16_code_init(code)

	rng := u64(0x93A3_0001)
	for trial in 0 ..< 256 {
		msg: [qk1.COLOURS]u8
		for c in 0 ..< qk1.COLOURS {
			msg[c] = u8(qk1.qk_rand(&rng))
		}
		v := qk1.gf16_encode_bytes(code, msg[0], msg[1], msg[2])
		gone := u8(0)
		// Inject 0..3 errors and 0..2 erasures
		n_err := trial & 3
		for e in 0 ..< n_err {
			v[(trial + e * 2) & 6] ~= u8(0x37 + e * 19)
		}
		if (trial & 4) != 0 { gone |= u8(1) << uint(trial & 6) }
		if (trial & 8) != 0 { gone |= u8(1) << uint((trial + 3) & 6) }

		m_fast, m_full: Qk3_Metrics
		c1, u1, cw1, am1, ag1 := qk3_decode_byte_family(code, v, gone, true, &m_fast)
		c2, u2, cw2, am2, ag2 := qk3_decode_byte_family(code, v, gone, false, &m_full)
		testing.expect(t, c1 == c2 && u1 == u2 && ag1 == ag2, "early-exit parity mismatch on cert/uniq/agree")
		if u1 {
			testing.expect(t, cw1 == cw2 && am1 == am2, "early-exit codeword/mask mismatch")
		}
	}
}

@(test)
test_sha256_catches_weight5_codeword_forgery :: proc(t: ^testing.T) {
	code := new(qk1.Gf16_Code)
	sched := new(qk2.Fano_Chromatic_Schedule)
	inc := new(Qk3_Cell_Incidence)
	pic := new(qk1.Qk_Fano_Picture)
	s := new(qk1.Qk_Fano_Sheet)
	defer { free(code); free(sched); free(inc); free(pic); free(s) }

	qk1.gf16_code_init(code)
	qk2.qk2_build_fano_chromatic_schedule(sched)
	qk3_build_incidence(inc)

	rng := u64(0xCAFE_BEEF)
	for i in 0 ..< qk1.CELLS {
		z := qk1.qk_rand(&rng)
		pic[i] = {u8(z), u8(z >> 8), u8(z >> 16)}
	}
	qk1.qk_fano_draw(code, pic, s)
	seal := qk3_fano_seal(s)

	// Forge a weight-5 legal codeword swap in family 0 (changes 5 bytes cleanly -> MDS says WHOLE!)
	delta_lo := qk1.gf16_encode_nibbles(code, 1, 0, 0)
	for m in 0 ..< qk1.MEMBERS {
		if delta_lo[m] != 0 {
			s[qk1.fano_cell_of(0, m)].v[m] ~= delta_lo[m]
		}
	}
	testing.expect(t, qk1.qk_fano_sound(code, s), "forged weight-5 swap must fool raw MDS")

	m3: Qk3_Metrics
	end, _ := qk3_fano_heal_verified(code, sched, inc, s, seal, QK3_FANO_DEFAULT, &m3)
	testing.expect_value(t, end, Qk3_Fano_End.WHOLE_FORGED_REFUSED)
}

@(test)
test_21x21_full_cell_and_cryo_parity :: proc(t: ^testing.T) {
	code := new(qk1.Gf16_Code)
	sched := new(qk2.Fano_Chromatic_Schedule)
	inc := new(Qk3_Cell_Incidence)
	pic := new(qk1.Qk_Fano_Picture)
	s1 := new(qk1.Qk_Fano_Sheet)
	s2 := new(qk1.Qk_Fano_Sheet)
	defer { free(code); free(sched); free(inc); free(pic); free(s1); free(s2) }

	qk1.gf16_code_init(code)
	qk2.qk2_build_fano_chromatic_schedule(sched)
	qk3_build_incidence(inc)

	rng := u64(0x2121_0001)
	for i in 0 ..< qk1.CELLS {
		z := qk1.qk_rand(&rng)
		pic[i] = {u8(z), u8(z >> 8), u8(z >> 16)}
	}
	qk1.qk_fano_draw(code, pic, s1)
	seal := qk3_fano_seal(s1)
	s2^ = s1^

	// 18x18 SCRIBBLE cryo vs eager parity check
	for dy in 0 ..< 18 {
		for dx in 0 ..< 18 {
			c := qk1.cell_index(7 + dx, 7 + dy)
			for m in 0 ..< qk1.MEMBERS { s1[c].v[m] ~= u8(0x5A + m * 17) }
		}
	}
	s2^ = s1^
	cfg_e := QK3_FANO_DEFAULT; cfg_e.cryo_skip = false
	m_c, m_e: Qk3_Metrics
	e1, r1 := qk3_fano_heal_verified(code, sched, inc, s1, seal, QK3_FANO_DEFAULT, &m_c)
	e2, r2 := qk3_fano_heal_verified(code, sched, inc, s2, seal, cfg_e, &m_e)
	testing.expectf(t, e1 == .WHOLE_VERIFIED, "e1=%v r1=%v whole=%v mem=%v col=%v guard=%v", e1, r1, m_c.whole_cell_erases, m_c.member_erases, m_c.base.collapse_count, m_c.capacity_guards)
	testing.expectf(t, e2 == .WHOLE_VERIFIED, "e2=%v r2=%v", e2, r2)
	testing.expect(t, s1^ == s2^, "cryo vs eager must be bit-identical")
	testing.expect(t, m_c.early_exits > 0, "MDS early exits must fire")
}
