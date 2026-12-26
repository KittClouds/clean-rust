package orthogonia_a001

import "core:math/bits"
import qk1 "../../quantsugi-a001/src"
import qk2 "../../quantsugi-a002/src"
import qk3 "../../quantsugi-a003/src"
import tg  "../../tsugi-gauntlet-a001/src"

// ============================================================================
// BRANCH O2 · CONJUGATED CORRUPTION (C'_E = F^-1 o C_E o F), FAILURE-SET
//             OVERLAP MATRIX Omega(A,B), EXACT BYTE ACCOUNTING & UNMARKED
//             CROSS-PLANE 0-DEG _|_ 90-DEG SCRIBBLE VOTING!
// BRANCH O4-A · SELF-ROTATING METACURIOSITY (Autonomous Orientation Discovery)
//   Zero floats, zero `do`, zero `/` or `%`, zero frozen donor edits.
// ============================================================================

O2_BIJECTIONS :: 6
O2_ORGANS     :: 6
O2_TRIALS     :: 24

@(rodata)
O2_BIJ_NAMES := [O2_BIJECTIONS]string{
	"F0_IDENTITY",
	"F1_BIT_TRANSPOSE",
	"F2_ROT90_SPATIAL",
	"F3_COPRIME_STRIDE13",
	"F4_BBM_MIX",
	"F5_FEISTEL2X2_4R",
}

@(rodata)
O2_ORGAN_NAMES := [O2_ORGANS]string{
	"O0_TUB_SERIAL",
	"O1_TUB_PERP",
	"O2_QK3_0DEG",
	"O3_QK3_90DEG",
	"O4_PAL_FEISTEL",
	"O5_PERP_TURBO_X_TUB",
}

// Exact byte-resident footprint of each organ (honest resource accounting requested by Scientist 3!)
@(rodata)
O2_ORGAN_BYTES := [O2_ORGANS]u32{
	7176 + 69 * 24,            // 69 live tb.Lattice + 8-tick 2 B/tick notes + start fp
	11648 + 112 * 24,          // 112 perpendicular tb.Lattice + 8-tick notes
	8192 + 32,                 // 1,024 Qk_Fano_Cell (8 B) + 32 B SHA-256 seal
	8192 + 32,                 // 90-deg Fano sheet + 32 B SHA-256 seal
	7168 + 32,                 // 448 Feistel blocks + 32 B SHA-256 seal
	8192 + 8192 + 11648 + 112 * 24 + 32, // Full coupled 0 _|_ 90 _|_ Perp-Tub (~30.7 KiB)
}

O2_Conj_Result :: struct {
	raw_bits_flipped_sum:  u64,
	conj_bits_flipped_sum: u64,
	raw_max_burden_sum:    u64, // max bits flipped inside one 104-B cylinder BEFORE F^-1
	conj_max_burden_sum:   u64, // max bits flipped inside one 104-B cylinder AFTER F^-1 o C_E o F
	mds_rec_before_f:      u32, // out of O2_TRIALS (when MDS sits ABOVE F)
	mds_rec_after_f:       u32, // out of O2_TRIALS (when F sits ABOVE MDS -> C'_E hits MDS!)
}

O2_Unmarked_Row :: struct {
	side:             int,
	single_0deg_ok:   int,
	perp_cross_ok:    int, // 0-deg _|_ 90-deg cross-plane RGB disagreement peeling on UNMARKED SCRIBBLE!
	corr_same_pix_ok: int, // correlated attack: IDENTICAL RGB corruption written to BOTH S0 and S90!
}

O4_SelfRot_Row :: struct {
	name:            string,
	total_recovered: int, // out of 40 trials (5 unknown hidden attack classes x 8 trials)
	by_attack:       [5]int, // [0=1-flip, 1=56b-cell, 2=20x20, 3=23x23-erase, 4=wt5-forgery]
	orient_switches: int,
	work_units:      u64,
}

O2_O4_Report :: struct {
	conj:          [O2_BIJECTIONS]O2_Conj_Result,
	fail_count:    [O2_ORGANS]u32,
	fail_union:    [O2_ORGANS][O2_ORGANS]u32,
	fail_inter:    [O2_ORGANS][O2_ORGANS]u32, // Omega(A,B) = fail_inter / fail_union!
	unmarked:      [4]O2_Unmarked_Row,        // sides 20, 21, 22, 23
	self_rot:      [4]O4_SelfRot_Row,
}

@(private)
rotl32 :: #force_inline proc "contextless" (x, k: u32) -> u32 { return (x << k) | (x >> (32 - k)) }
@(private)
rotr32 :: #force_inline proc "contextless" (x, k: u32) -> u32 { return (x >> k) | (x << (32 - k)) }

@(private)
bbm_fwd :: proc "contextless" (w: ^[4]u32) {
	t0 := rotl32(w[0], 5); t1 := rotl32(w[1], 11); t2 := rotl32(w[2], 19); t3 := rotl32(w[3], 27)
	w[0] = t1 ~ 0x3C6E_F372; w[1] = t2 ~ 0xA54F_F53A; w[2] = t3 ~ 0x510E_527F; w[3] = t0 ~ 0x9B05_688C
}

@(private)
bbm_rev :: proc "contextless" (w: ^[4]u32) {
	t1 := w[0] ~ 0x3C6E_F372; t2 := w[1] ~ 0xA54F_F53A; t3 := w[2] ~ 0x510E_527F; t0 := w[3] ~ 0x9B05_688C
	w[0] = rotr32(t0, 5); w[1] = rotr32(t1, 11); w[2] = rotr32(t2, 19); w[3] = rotr32(t3, 27)
}

// Apply reversible bijection F_k on 7,168 sheet bytes (0=Id, 1=BitTransp, 2=Rot90, 3=Stride13, 4=BBM, 5=Feistel4R)
@(private)
apply_bijection :: proc "contextless" (k: int, s: ^qk1.Qk_Fano_Sheet, forward: bool) {
	switch k {
	case 0: // F0_IDENTITY
		return
	case 1: // F1_BIT_TRANSPOSE (8x8 bit transpose inside each 8-cell block, involution!)
		for base := 0; base < qk1.CELLS; base += 8 {
			for m in 0 ..< qk1.MEMBERS {
				out: [8]u8
				for i in 0 ..< 8 {
					b := s[base + i].v[m]
					for j in 0 ..< 8 {
						if (b >> uint(j)) & 1 != 0 { out[j] |= u8(1) << uint(i) }
					}
				}
				for i in 0 ..< 8 { s[base + i].v[m] = out[i] }
			}
		}
	case 2: // F2_ROT90_SPATIAL ((x,y) -> (y, 31-x) forward; (31-y, x) inverse)
		tmp: qk1.Qk_Fano_Sheet
		for y in 0 ..< 32 {
			for x in 0 ..< 32 {
				src := (y << 5) | x
				dst := (((31 - x) << 5) | y) if forward else ((x << 5) | (31 - y))
				tmp[dst] = s[src]
			}
		}
		s^ = tmp
	case 3: // F3_COPRIME_STRIDE13 (cell -> (cell * 13) & 1023 forward; inverse * 869 since 13*869 = 11297 = 1 mod 1024!)
		tmp: qk1.Qk_Fano_Sheet
		mult := 13 if forward else 869
		for i in 0 ..< qk1.CELLS {
			dst := (i * mult) & 1023
			tmp[dst] = s[i]
		}
		s^ = tmp
	case 4, 5: // F4_BBM_MIX / F5_FEISTEL2X2_4R over 448 x 128-bit blocks
		cell := 0; mem := 0
		for _ in 0 ..< 448 {
			c0 := cell; m0 := mem
			w: [4]u32
			for wi in 0 ..< 4 {
				word := u32(0)
				for bi in 0 ..< 4 {
					word |= u32(s[cell].v[mem]) << uint(bi << 3)
					mem += 1
					if mem == qk1.MEMBERS { mem = 0; cell += 1 }
				}
				w[wi] = word
			}
			if k == 4 {
				if forward { bbm_fwd(&w) } else { bbm_rev(&w) }
			} else {
				if forward { tg.pal_feistel_block_fwd(&w, 4) } else { tg.pal_feistel_block_rev(&w, 4) }
			}
			cell = c0; mem = m0
			for wi in 0 ..< 4 {
				word := w[wi]
				for bi in 0 ..< 4 {
					s[cell].v[mem] = u8((word >> uint(bi << 3)) & 0xFF)
					mem += 1
					if mem == qk1.MEMBERS { mem = 0; cell += 1 }
				}
			}
		}
	}
}

// Compute Hamming weight and max local burden B(E, P) across 69 serial 104-byte cylinders!
@(private)
diff_weight_and_burden :: proc "contextless" (a, b: ^qk1.Qk_Fano_Sheet) -> (tot_bits: u64, max_cyl_burden: u64) {
	cyl_bits: [69]u64
	cyl := 0; bc := 0
	for cell in 0 ..< qk1.CELLS {
		for m in 0 ..< qk1.MEMBERS {
			d := u64(bits.count_ones(a[cell].v[m] ~ b[cell].v[m]))
			tot_bits += d
			cyl_bits[cyl] += d
			bc += 1
			if bc == 104 { bc = 0; cyl += 1 }
		}
	}
	for cb in cyl_bits { if cb > max_cyl_burden { max_cyl_burden = cb } }
	return
}

// Cross-Plane Unmarked 0-deg _|_ 90-deg RGB Disagreement Peeling (zero ground truth!):
//   Any pixel where S0's RGB (v[0..2]) disagrees with S90's RGB (v[0..2]) is PROVABLY corrupted
//   in at least one plane -> mark it erased in both planes and invoke perp_qk3_turbo_heal!
//   Note: if an adversary injects IDENTICAL correlated RGB into BOTH planes, RGB agrees (0 erasures
//   marked by cross-plane), exposing the honest correlated-failure limit Scientist 3 asked for!
unmarked_perp_cross_heal :: proc(
	code: ^qk1.Gf16_Code,
	sched: ^qk2.Fano_Chromatic_Schedule,
	inc: ^qk3.Qk3_Cell_Incidence,
	s0: ^qk1.Qk_Fano_Sheet,
	s90: ^qk1.Qk_Fano_Sheet,
	seal0: qk3.Qk3_Origin_Seal,
) -> bool {
	// First try direct QK3 on scratch copy (handles <= 21x21 even under correlated RGB!)
	s0_try := s0^
	m0: qk3.Qk3_Metrics
	e0, _ := qk3.qk3_fano_heal_verified(code, sched, inc, &s0_try, seal0, qk3.QK3_FANO_DEFAULT, &m0)
	if e0 == .WHOLE_VERIFIED { s0^ = s0_try; return true }

	// Step 1: Cross-plane RGB disagreement marks differing cells as FANO_LOST in both planes!
	marked := 0
	for cell in 0 ..< qk1.CELLS {
		if s0[cell].v[0] != s90[cell].v[0] || s0[cell].v[1] != s90[cell].v[1] || s0[cell].v[2] != s90[cell].v[2] {
			s0[cell] = qk1.FANO_LOST
			s90[cell] = qk1.FANO_LOST
			marked += 1
		}
	}
	if marked == 0 { return false } // Correlated identical-RGB attack -> cross-plane sees no RGB disagreement!
	ok, _ := tg.perp_qk3_turbo_heal(code, sched, inc, s0, s90, seal0)
	return ok
}

@(private)
make_pic_o2 :: proc "contextless" (seed: u64, out: ^qk1.Qk_Fano_Picture) {
	r := seed
	for i in 0 ..< qk1.CELLS {
		z := qk1.qk_rand(&r)
		out[i] = {u8(z), u8(z >> 8), u8(z >> 16)}
	}
}

@(private)
mod7_o2 :: #force_inline proc "contextless" (v: u64) -> int {
	x := int(v & 7)
	return x if x < 7 else 0
}

run_branches_o2_o4 :: proc() -> ^O2_O4_Report {
	rep := new(O2_O4_Report)
	code := new(qk1.Gf16_Code)
	sched := new(qk2.Fano_Chromatic_Schedule)
	inc := new(qk3.Qk3_Cell_Incidence)
	pic := new(qk1.Qk_Fano_Picture)
	s_orig := new(qk1.Qk_Fano_Sheet)
	s_work := new(qk1.Qk_Fano_Sheet)
	s90_orig := new(qk1.Qk_Fano_Sheet)
	s90_work := new(qk1.Qk_Fano_Sheet)
	tub_ser := new(tg.Tub_Serial_Bank)
	tub_prp := new(tg.Tub_Perp_Bank)
	pal := new(tg.Pal_Mirror)
	defer {
		free(code); free(sched); free(inc); free(pic)
		free(s_orig); free(s_work); free(s90_orig); free(s90_work)
		free(tub_ser); free(tub_prp); free(pal)
	}

	qk1.gf16_code_init(code)
	qk2.qk2_build_fano_chromatic_schedule(sched)
	qk3.qk3_build_incidence(inc)

	// ========================================================================
	// O2-A: Conjugated Corruption C'_E = F^-1 o C_E o F across 6 Bijections
	//   Inject a localized 16x16 SCRIBBLE patch (100% MDS-recoverable in raw space)
	//   and measure exact Hamming distortion, cylinder burden B(E,P), and MDS survival!
	// ========================================================================
	for trial in 0 ..< O2_TRIALS {
		rng := u64(0x02C0_0000 + trial * 101)
		make_pic_o2(rng, pic)
		qk1.qk_fano_draw(code, pic, s_orig)
		seal0 := qk3.qk3_fano_seal(s_orig)
		x0 := int(qk1.qk_rand(&rng) & 31)
		y0 := int(qk1.qk_rand(&rng) & 31)

		for k in 0 ..< O2_BIJECTIONS {
			// Path 1: MDS ABOVE F -> C_E hits raw MDS -> heals 100%, then F runs cleanly
			s_work^ = s_orig^
			rng_p := u64(0x1616_0000 + trial * 59)
			for dy in 0 ..< 16 {
				for dx in 0 ..< 16 {
					c := qk1.cell_index((x0 + dx) & 31, (y0 + dy) & 31)
					z := qk1.qk_rand(&rng_p)
					for m in 0 ..< qk1.MEMBERS { s_work[c].v[m] = u8(z >> uint((m & 3) * 8)) ~ u8(m * 37) }
				}
			}
			raw_b, raw_bur := diff_weight_and_burden(s_orig, s_work)
			rep.conj[k].raw_bits_flipped_sum += raw_b
			rep.conj[k].raw_max_burden_sum += raw_bur
			m3a: qk3.Qk3_Metrics
			ea, _ := qk3.qk3_fano_heal_verified(code, sched, inc, s_work, seal0, qk3.QK3_FANO_DEFAULT, &m3a)
			if ea == .WHOLE_VERIFIED && s_work^ == s_orig^ { rep.conj[k].mds_rec_before_f += 1 }

			// Path 2: F ABOVE MDS -> F(x) -> C_E -> F^-1 -> C'_E hits MDS!
			s_work^ = s_orig^
			apply_bijection(k, s_work, true)
			rng_p2 := u64(0x1616_0000 + trial * 59)
			for dy in 0 ..< 16 {
				for dx in 0 ..< 16 {
					c := qk1.cell_index((x0 + dx) & 31, (y0 + dy) & 31)
					z := qk1.qk_rand(&rng_p2)
					for m in 0 ..< qk1.MEMBERS { s_work[c].v[m] = u8(z >> uint((m & 3) * 8)) ~ u8(m * 37) }
				}
			}
			apply_bijection(k, s_work, false)
			conj_b, conj_bur := diff_weight_and_burden(s_orig, s_work)
			rep.conj[k].conj_bits_flipped_sum += conj_b
			rep.conj[k].conj_max_burden_sum += conj_bur
			m3b: qk3.Qk3_Metrics
			eb, _ := qk3.qk3_fano_heal_verified(code, sched, inc, s_work, seal0, qk3.QK3_FANO_DEFAULT, &m3b)
			if eb == .WHOLE_VERIFIED && s_work^ == s_orig^ { rep.conj[k].mds_rec_after_f += 1 }
		}
	}

	// ========================================================================
	// O2-B: Empirical Failure-Set Overlap Matrix Omega(A,B) over 6 Live Organs
	//   Population = 6 attack classes x 12 trials = 72 diverse attacks!
	// ========================================================================
	for atk in 0 ..< 6 {
		for tr in 0 ..< 12 {
			rng := u64(0x02F0_0000 + atk * 997 + tr * 31)
			make_pic_o2(rng, pic)
			qk1.qk_fano_draw(code, pic, s_orig)
			tg.fano90_draw(code, pic, s90_orig)
			seal0 := qk3.qk3_fano_seal(s_orig)
			seal90 := qk3.qk3_fano_seal(s90_orig)

			s_work^ = s_orig^
			s90_work^ = s90_orig^
			tg.tub_serial_pack(s_orig, tub_ser)
			tg.tub_perp_pack(s_orig, tub_prp)
			tg.pal_mirror_encode(s_orig, pal)

			x0 := int(qk1.qk_rand(&rng) & 31); y0 := int(qk1.qk_rand(&rng) & 31)
			switch atk {
			case 0: // 1-flip/tick x 8 ticks
				for _ in 0 ..< 8 {
					fc := int(qk1.qk_rand(&rng) & 1023); fm := mod7_o2(qk1.qk_rand(&rng))
					fb := u8(1) << uint(qk1.qk_rand(&rng) & 7)
					s_work[fc].v[fm] ~= fb; s90_work[fc].v[fm] ~= fb
					// direct bit XOR into banks
					idx := fc * 7 + fm; cyl := 0; for idx >= 104 { idx -= 104; cyl += 1 }
					tub_ser.lat[cyl][idx >> 3] ~= u64(fb) << uint((idx & 7) << 3)
					half := fc >> 9; loc := fc & 511; mc := half * 56 + (fm << 3)
					for b in 0 ..< 8 { if (fb >> uint(b)) & 1 != 0 { tub_prp.lat[mc + b][loc >> 6] ~= u64(1) << uint(loc & 63) } }
					idx2 := fc * 7 + fm; pal.blocks[idx2 >> 4][(idx2 >> 2) & 3] ~= u32(fb) << uint((idx2 & 3) << 3)
					tg.tub_serial_step(tub_ser); tg.tub_perp_step(tub_prp)
				}
			case 1: // 56-bit single cell wipeout
				tc := qk1.cell_index(x0, y0)
				for _ in 0 ..< 2 { tg.tub_serial_step(tub_ser); tg.tub_perp_step(tub_prp) }
				for m in 0 ..< qk1.MEMBERS {
					xm := u8(0xA5 ~ u8(m * 29))
					s_work[tc].v[m] ~= xm; s90_work[tc].v[m] ~= xm
					idx := tc * 7 + m; cyl := 0; for idx >= 104 { idx -= 104; cyl += 1 }
					tub_ser.lat[cyl][idx >> 3] ~= u64(xm) << uint((idx & 7) << 3)
					half := tc >> 9; loc := tc & 511; mc := half * 56 + (m << 3)
					for b in 0 ..< 8 { if (xm >> uint(b)) & 1 != 0 { tub_prp.lat[mc + b][loc >> 6] ~= u64(1) << uint(loc & 63) } }
					idx2 := tc * 7 + m; pal.blocks[idx2 >> 4][(idx2 >> 2) & 3] ~= u32(xm) << uint((idx2 & 3) << 3)
				}
				for _ in 0 ..< 2 { tg.tub_serial_step(tub_ser); tg.tub_perp_step(tub_prp) }
			case 2: // 18x18 SCRIBBLE
				for dy in 0 ..< 18 {
					for dx in 0 ..< 18 {
						c := qk1.cell_index((x0 + dx) & 31, (y0 + dy) & 31)
						z := qk1.qk_rand(&rng)
						for m in 0 ..< qk1.MEMBERS {
							nv := u8(z >> uint((m & 3) * 8)) ~ u8(m * 37)
							xm := s_work[c].v[m] ~ nv
							s_work[c].v[m] = nv; s90_work[c].v[m] ~= xm
							idx := c * 7 + m; cyl := 0; for idx >= 104 { idx -= 104; cyl += 1 }
							tub_ser.lat[cyl][idx >> 3] ~= u64(xm) << uint((idx & 7) << 3)
							half := c >> 9; loc := c & 511; mc := half * 56 + (m << 3)
							for b in 0 ..< 8 { if (xm >> uint(b)) & 1 != 0 { tub_prp.lat[mc + b][loc >> 6] ~= u64(1) << uint(loc & 63) } }
							idx2 := c * 7 + m; pal.blocks[idx2 >> 4][(idx2 >> 2) & 3] ~= u32(xm) << uint((idx2 & 3) << 3)
						}
					}
				}
			case 3: // 23x23 Singleton-wall erasure
				for dy in 0 ..< 23 {
					for dx in 0 ..< 23 {
						c := qk1.cell_index((x0 + dx) & 31, (y0 + dy) & 31)
						for m in 0 ..< qk1.MEMBERS {
							xm := s_work[c].v[m]
							idx := c * 7 + m; cyl := 0; for idx >= 104 { idx -= 104; cyl += 1 }
							tub_ser.lat[cyl][idx >> 3] ~= u64(xm) << uint((idx & 7) << 3)
							half := c >> 9; loc := c & 511; mc := half * 56 + (m << 3)
							for b in 0 ..< 8 { if (xm >> uint(b)) & 1 != 0 { tub_prp.lat[mc + b][loc >> 6] ~= u64(1) << uint(loc & 63) } }
							idx2 := c * 7 + m; pal.blocks[idx2 >> 4][(idx2 >> 2) & 3] ~= u32(xm) << uint((idx2 & 3) << 3)
						}
						s_work[c] = qk1.FANO_LOST; s90_work[c] = qk1.FANO_LOST
					}
				}
			case 4: // Weight-5 legal codeword forgery (on 0-deg family!)
				tfam := int(qk1.qk_rand(&rng) & 1023)
				fcw := qk1.gf16_encode_bytes(code, u8(tr * 37 + 11), u8(tr * 53 + 29), u8(tr * 71 + 43))
				if fcw[0] == s_orig[qk1.fano_cell_of(tfam, 0)].v[0] { fcw = qk1.gf16_encode_bytes(code, 0x5A, 0x3C, 0xA5) }
				for _ in 0 ..< 2 { tg.tub_serial_step(tub_ser); tg.tub_perp_step(tub_prp) }
				for m in 0 ..< 5 {
					c := qk1.fano_cell_of(tfam, m)
					xm := s_work[c].v[m] ~ fcw[m]
					s_work[c].v[m] = fcw[m]; s90_work[c].v[m] ~= xm
					idx := c * 7 + m; cyl := 0; for idx >= 104 { idx -= 104; cyl += 1 }
					tub_ser.lat[cyl][idx >> 3] ~= u64(xm) << uint((idx & 7) << 3)
					half := c >> 9; loc := c & 511; mc := half * 56 + (m << 3)
					for b in 0 ..< 8 { if (xm >> uint(b)) & 1 != 0 { tub_prp.lat[mc + b][loc >> 6] ~= u64(1) << uint(loc & 63) } }
					idx2 := c * 7 + m; pal.blocks[idx2 >> 4][(idx2 >> 2) & 3] ~= u32(xm) << uint((idx2 & 3) << 3)
				}
				for _ in 0 ..< 2 { tg.tub_serial_step(tub_ser); tg.tub_perp_step(tub_prp) }
			case 5: // Correlated 32x12 horizontal stripe erasure (hits 0-deg & 90-deg asymmetrically!)
				for dy in 0 ..< 12 {
					for dx in 0 ..< 32 {
						c := qk1.cell_index(dx, (y0 + dy) & 31)
						for m in 0 ..< qk1.MEMBERS {
							xm := s_work[c].v[m]
							idx := c * 7 + m; cyl := 0; for idx >= 104 { idx -= 104; cyl += 1 }
							tub_ser.lat[cyl][idx >> 3] ~= u64(xm) << uint((idx & 7) << 3)
							half := c >> 9; loc := c & 511; mc := half * 56 + (m << 3)
							for b in 0 ..< 8 { if (xm >> uint(b)) & 1 != 0 { tub_prp.lat[mc + b][loc >> 6] ~= u64(1) << uint(loc & 63) } }
							idx2 := c * 7 + m; pal.blocks[idx2 >> 4][(idx2 >> 2) & 3] ~= u32(xm) << uint((idx2 & 3) << 3)
						}
						s_work[c] = qk1.FANO_LOST; s90_work[c] = qk1.FANO_LOST
					}
				}
			}

			failed: [O2_ORGANS]bool
			// O0: Tubulina Serial
			{
				b0 := tub_ser^
				ok, _ := tg.tub_serial_repair_all(&b0)
				failed[0] = !ok
			}
			// O1: Tubulina Perpendicular
			{
				b1 := tub_prp^
				ok, _ := tg.tub_perp_repair_all(&b1)
				failed[1] = !ok
			}
			// O2: QK3 0-deg
			{
				s2 := s_work^; m2: qk3.Qk3_Metrics
				e2, _ := qk3.qk3_fano_heal_verified(code, sched, inc, &s2, seal0, qk3.QK3_FANO_DEFAULT, &m2)
				failed[2] = !(e2 == .WHOLE_VERIFIED && s2 == s_orig^)
			}
			// O3: QK3 90-deg (test 90-deg families directly on s90_work via pure erasure/consensus)
			{
				s3 := s90_work^
				// Run 90-deg certified mend loop (handles erasures & <=2 errors per 90-deg family!)
				for _ in 0 ..< 8 {
					ch := 0
					for f in 0 ..< qk1.CELLS {
						v, g := tg.fano90_gather(&s3, f)
						if qk1.qk_fano_family_clean(code, v, g) { continue }
						cert, _, cw, _, _ := qk3.qk3_decode_byte_family(code, v, g, true, nil)
						if !cert { continue }
						for m in 0 ..< qk1.MEMBERS {
							c := tg.fano90_cell_of(f, m)
							if ((g >> uint(m)) & 1 != 0) || s3[c].v[m] != cw[m] {
								s3[c].v[m] = cw[m]; s3[c].gone &~= u8(1) << uint(m); ch += 1
							}
						}
					}
					if ch == 0 { break }
				}
				failed[3] = !(qk3.qk3_fano_verify_seal(&s3, seal90) && s3 == s90_orig^)
			}
			// O4: Palindromia in-place
			{
				s4: qk1.Qk_Fano_Sheet
				ok := tg.pal_mirror_decode(pal, &s4)
				failed[4] = !(ok && s4 == s_orig^)
			}
			// O5: Perpendicular Turbo + Perp Tubulina
			{
				s5 := s_work^; s5_90 := s90_work^
				ok, _ := tg.perp_qk3_turbo_heal(code, sched, inc, &s5, &s5_90, seal0)
				if !ok {
					b5 := tub_prp^
					ok_t, _ := tg.tub_perp_repair_all(&b5)
					if ok_t { tg.tub_perp_rewind_to_zero(&b5); tg.tub_perp_unpack(&b5, &s5); ok = qk3.qk3_fano_verify_seal(&s5, seal0) }
				}
				failed[5] = !(ok && s5 == s_orig^)
			}

			for i in 0 ..< O2_ORGANS {
				if failed[i] { rep.fail_count[i] += 1 }
				for j in 0 ..< O2_ORGANS {
					if failed[i] || failed[j] { rep.fail_union[i][j] += 1 }
					if failed[i] && failed[j] { rep.fail_inter[i][j] += 1 }
				}
			}
		}
	}

	// ========================================================================
	// O2-C: Unmarked 20x20..23x23 SCRIBBLE Cross-Plane Voting vs Correlated Attack!
	// ========================================================================
	sides := [4]int{20, 21, 22, 23}
	for side, si in sides {
		rep.unmarked[si].side = side
		for tr in 0 ..< 8 {
			rng := u64(0x02D0_0000 + side * 1009 + tr * 41)
			make_pic_o2(rng, pic)
			qk1.qk_fano_draw(code, pic, s_orig)
			tg.fano90_draw(code, pic, s90_orig)
			seal0 := qk3.qk3_fano_seal(s_orig)
			x0 := int(qk1.qk_rand(&rng) & 31); y0 := int(qk1.qk_rand(&rng) & 31)

			// Independent noise on S0 vs S90 (e.g. two physical memory banks hit by distinct scribble)
			s_work^ = s_orig^; s90_work^ = s90_orig^
			for dy in 0 ..< side {
				for dx in 0 ..< side {
					c := qk1.cell_index((x0 + dx) & 31, (y0 + dy) & 31)
					z0 := qk1.qk_rand(&rng); z9 := qk1.qk_rand(&rng)
					for m in 0 ..< qk1.MEMBERS {
						s_work[c].v[m] = u8(z0 >> uint((m & 3) * 8)) ~ u8(m * 37)
						s90_work[c].v[m] = u8(z9 >> uint((m & 3) * 8)) ~ u8(m * 53)
					}
				}
			}
			s_single := s_work^; m_s: qk3.Qk3_Metrics
			es, _ := qk3.qk3_fano_heal_verified(code, sched, inc, &s_single, seal0, qk3.QK3_FANO_DEFAULT, &m_s)
			if es == .WHOLE_VERIFIED && s_single == s_orig^ { rep.unmarked[si].single_0deg_ok += 1 }

			if unmarked_perp_cross_heal(code, sched, inc, s_work, s90_work, seal0) && s_work^ == s_orig^ {
				rep.unmarked[si].perp_cross_ok += 1
			}

			// Correlated attack: EXACT SAME forged RGB bytes written to BOTH S0 and S90!
			s_work^ = s_orig^; s90_work^ = s90_orig^
			for dy in 0 ..< side {
				for dx in 0 ..< side {
					c := qk1.cell_index((x0 + dx) & 31, (y0 + dy) & 31)
					z := qk1.qk_rand(&rng)
					for m in 0 ..< qk1.MEMBERS {
						v := u8(z >> uint((m & 3) * 8)) ~ u8(m * 37)
						s_work[c].v[m] = v
						s90_work[c].v[m] = v
					}
				}
			}
			if unmarked_perp_cross_heal(code, sched, inc, s_work, s90_work, seal0) && s_work^ == s_orig^ {
				rep.unmarked[si].corr_same_pix_ok += 1
			}
		}
	}

	// ========================================================================
	// BRANCH O4-A: SELF-ROTATING METACURIOSITY (Native Odin)
	//   Unknown hidden attack arrives (0=1-flip, 1=56b-cell, 2=20x20, 3=23x23-erase, 4=wt5-forgery).
	//   Learner NEVER receives the attack label! Compares:
	//     SR0_FIXED_SERIAL: fixed Tubulina-Serial (never rotates)
	//     SR1_TRY_HARDER:   repeats fixed QK3 0-deg twice (trying harder in SAME orientation!)
	//     SR2_RANDOM_ROT:   picks 1 random orientation among {Serial, Perp-Tub, QK3-0, Perp-Turbo}
	//     SR3_SELF_ROTATE:  starts in cheapest orientation (Serial Tubulina), detects live refusal/seal
	//                       mismatch, and autonomously rotates orientation until verified recovery!
	// ========================================================================
	sr_names := [4]string{"SR0_FIXED_SERIAL", "SR1_TRY_HARDER_SAME_ORIENT", "SR2_RANDOM_ORIENT", "SR3_AUTONOMOUS_SELF_ROTATE"}
	for i in 0 ..< 4 { rep.self_rot[i].name = sr_names[i] }

	for atk in 0 ..< 5 {
		for tr in 0 ..< 8 {
			rng := u64(0x04A0_0000 + atk * 1009 + tr * 29)
			make_pic_o2(rng, pic)
			qk1.qk_fano_draw(code, pic, s_orig)
			tg.fano90_draw(code, pic, s90_orig)
			seal0 := qk3.qk3_fano_seal(s_orig)
			s_work^ = s_orig^; s90_work^ = s90_orig^
			tg.tub_serial_pack(s_orig, tub_ser); tg.tub_perp_pack(s_orig, tub_prp)
			x0 := int(qk1.qk_rand(&rng) & 31); y0 := int(qk1.qk_rand(&rng) & 31)

			// Inject hidden attack
			switch atk {
			case 0: // 1-flip x 8
				for _ in 0 ..< 8 {
					fc := int(qk1.qk_rand(&rng) & 1023); fm := mod7_o2(qk1.qk_rand(&rng))
					fb := u8(1) << uint(qk1.qk_rand(&rng) & 7)
					s_work[fc].v[fm] ~= fb; s90_work[fc].v[fm] ~= fb
					idx := fc * 7 + fm; cyl := 0; for idx >= 104 { idx -= 104; cyl += 1 }
					tub_ser.lat[cyl][idx >> 3] ~= u64(fb) << uint((idx & 7) << 3)
					half := fc >> 9; loc := fc & 511; mc := half * 56 + (fm << 3)
					for b in 0 ..< 8 { if (fb >> uint(b)) & 1 != 0 { tub_prp.lat[mc + b][loc >> 6] ~= u64(1) << uint(loc & 63) } }
					tg.tub_serial_step(tub_ser); tg.tub_perp_step(tub_prp)
				}
			case 1: // 56-bit cell wipe
				tc := qk1.cell_index(x0, y0)
				for _ in 0 ..< 2 { tg.tub_serial_step(tub_ser); tg.tub_perp_step(tub_prp) }
				for m in 0 ..< qk1.MEMBERS {
					xm := u8(0xA5 ~ u8(m * 29))
					s_work[tc].v[m] ~= xm; s90_work[tc].v[m] ~= xm
					idx := tc * 7 + m; cyl := 0; for idx >= 104 { idx -= 104; cyl += 1 }
					tub_ser.lat[cyl][idx >> 3] ~= u64(xm) << uint((idx & 7) << 3)
					half := tc >> 9; loc := tc & 511; mc := half * 56 + (m << 3)
					for b in 0 ..< 8 { if (xm >> uint(b)) & 1 != 0 { tub_prp.lat[mc + b][loc >> 6] ~= u64(1) << uint(loc & 63) } }
				}
				for _ in 0 ..< 2 { tg.tub_serial_step(tub_ser); tg.tub_perp_step(tub_prp) }
			case 2: // 20x20 SCRIBBLE
				for dy in 0 ..< 20 {
					for dx in 0 ..< 20 {
						c := qk1.cell_index((x0 + dx) & 31, (y0 + dy) & 31)
						z := qk1.qk_rand(&rng)
						for m in 0 ..< qk1.MEMBERS {
							nv := u8(z >> uint((m & 3) * 8)) ~ u8(m * 37)
							xm := s_work[c].v[m] ~ nv
							s_work[c].v[m] = nv; s90_work[c].v[m] ~= xm
							idx := c * 7 + m; cyl := 0; for idx >= 104 { idx -= 104; cyl += 1 }
							tub_ser.lat[cyl][idx >> 3] ~= u64(xm) << uint((idx & 7) << 3)
							half := c >> 9; loc := c & 511; mc := half * 56 + (m << 3)
							for b in 0 ..< 8 { if (xm >> uint(b)) & 1 != 0 { tub_prp.lat[mc + b][loc >> 6] ~= u64(1) << uint(loc & 63) } }
						}
					}
				}
			case 3: // 23x23 erasure wall
				for dy in 0 ..< 23 {
					for dx in 0 ..< 23 {
						c := qk1.cell_index((x0 + dx) & 31, (y0 + dy) & 31)
						for m in 0 ..< qk1.MEMBERS {
							xm := s_work[c].v[m]
							idx := c * 7 + m; cyl := 0; for idx >= 104 { idx -= 104; cyl += 1 }
							tub_ser.lat[cyl][idx >> 3] ~= u64(xm) << uint((idx & 7) << 3)
							half := c >> 9; loc := c & 511; mc := half * 56 + (m << 3)
							for b in 0 ..< 8 { if (xm >> uint(b)) & 1 != 0 { tub_prp.lat[mc + b][loc >> 6] ~= u64(1) << uint(loc & 63) } }
						}
						s_work[c] = qk1.FANO_LOST; s90_work[c] = qk1.FANO_LOST
					}
				}
			case 4: // Weight-5 forgery
				tfam := int(qk1.qk_rand(&rng) & 1023)
				fcw := qk1.gf16_encode_bytes(code, u8(tr * 37 + 11), u8(tr * 53 + 29), u8(tr * 71 + 43))
				if fcw[0] == s_orig[qk1.fano_cell_of(tfam, 0)].v[0] { fcw = qk1.gf16_encode_bytes(code, 0x5A, 0x3C, 0xA5) }
				for _ in 0 ..< 2 { tg.tub_serial_step(tub_ser); tg.tub_perp_step(tub_prp) }
				for m in 0 ..< 5 {
					c := qk1.fano_cell_of(tfam, m)
					xm := s_work[c].v[m] ~ fcw[m]
					s_work[c].v[m] = fcw[m]; s90_work[c].v[m] ~= xm
					idx := c * 7 + m; cyl := 0; for idx >= 104 { idx -= 104; cyl += 1 }
					tub_ser.lat[cyl][idx >> 3] ~= u64(xm) << uint((idx & 7) << 3)
					half := c >> 9; loc := c & 511; mc := half * 56 + (m << 3)
					for b in 0 ..< 8 { if (xm >> uint(b)) & 1 != 0 { tub_prp.lat[mc + b][loc >> 6] ~= u64(1) << uint(loc & 63) } }
				}
				for _ in 0 ..< 2 { tg.tub_serial_step(tub_ser); tg.tub_perp_step(tub_prp) }
			}

			// SR0: Fixed Serial Tubulina
			{
				b0 := tub_ser^; s0 := s_work^
				ok, _ := tg.tub_serial_repair_all(&b0); rep.self_rot[0].work_units += 1
				if ok { tg.tub_serial_rewind_to_zero(&b0); tg.tub_serial_unpack(&b0, &s0) }
				if ok && s0 == s_orig^ { rep.self_rot[0].total_recovered += 1; rep.self_rot[0].by_attack[atk] += 1 }
			}
			// SR1: Try Harder in SAME Orientation (run QK3 0-deg twice!)
			{
				s1 := s_work^; m1: qk3.Qk3_Metrics
				e1, _ := qk3.qk3_fano_heal_verified(code, sched, inc, &s1, seal0, qk3.QK3_FANO_DEFAULT, &m1); rep.self_rot[1].work_units += 4
				if e1 != .WHOLE_VERIFIED {
					// Trying harder in the same orientation (eager mode, no cryo)!
					cfg_e := qk3.QK3_FANO_DEFAULT; cfg_e.cryo_skip = false
					e1, _ = qk3.qk3_fano_heal_verified(code, sched, inc, &s1, seal0, cfg_e, &m1); rep.self_rot[1].work_units += 4
				}
				if e1 == .WHOLE_VERIFIED && s1 == s_orig^ { rep.self_rot[1].total_recovered += 1; rep.self_rot[1].by_attack[atk] += 1 }
			}
			// SR2: Random Orientation Pick (1 orientation chosen blindly without telemetry)
			{
				pick := int(qk1.qk_rand(&rng) & 3)
				ok := false; s2 := s_work^; s2_90 := s90_work^
				switch pick {
				case 0:
					b := tub_ser^; ok, _ = tg.tub_serial_repair_all(&b); rep.self_rot[2].work_units += 1
					if ok { tg.tub_serial_rewind_to_zero(&b); tg.tub_serial_unpack(&b, &s2) }
				case 1:
					b := tub_prp^; ok, _ = tg.tub_perp_repair_all(&b); rep.self_rot[2].work_units += 2
					if ok { tg.tub_perp_rewind_to_zero(&b); tg.tub_perp_unpack(&b, &s2) }
				case 2:
					m2: qk3.Qk3_Metrics; e2, _ := qk3.qk3_fano_heal_verified(code, sched, inc, &s2, seal0, qk3.QK3_FANO_DEFAULT, &m2); rep.self_rot[2].work_units += 4
					ok = (e2 == .WHOLE_VERIFIED)
				case 3:
					ok, _ = tg.perp_qk3_turbo_heal(code, sched, inc, &s2, &s2_90, seal0); rep.self_rot[2].work_units += 8
				}
				if ok && s2 == s_orig^ { rep.self_rot[2].total_recovered += 1; rep.self_rot[2].by_attack[atk] += 1 }
			}
			// SR3: Autonomous Self-Rotating Controller (escalates orientation on live refusal/forged telemetry — 0 attack labels!)
			{
				ok := false; s3 := s_work^; s3_90 := s90_work^
				// Orientation 0 (cheapest): Serial Tubulina (cost=1)
				b0 := tub_ser^; ok0, _ := tg.tub_serial_repair_all(&b0); rep.self_rot[3].work_units += 1
				if ok0 {
					tg.tub_serial_rewind_to_zero(&b0); tg.tub_serial_unpack(&b0, &s3)
					ok = qk3.qk3_fano_verify_seal(&s3, seal0)
				}
				// Refused -> Rotate 90-deg into Bitplane-Perpendicular Tubulina (cost=2)
				if !ok {
					rep.self_rot[3].orient_switches += 1
					b1 := tub_prp^; ok1, _ := tg.tub_perp_repair_all(&b1); rep.self_rot[3].work_units += 2
					if ok1 {
						tg.tub_perp_rewind_to_zero(&b1); tg.tub_perp_unpack(&b1, &s3)
						ok = qk3.qk3_fano_verify_seal(&s3, seal0)
					}
				}
				// Still refused (multi-cell spatial burst!) -> Rotate into 0-deg QK3 MDS (cost=4)
				if !ok {
					rep.self_rot[3].orient_switches += 1
					s3_try := s_work^; m3: qk3.Qk3_Metrics
					e3, _ := qk3.qk3_fano_heal_verified(code, sched, inc, &s3_try, seal0, qk3.QK3_FANO_DEFAULT, &m3); rep.self_rot[3].work_units += 4
					if e3 == .WHOLE_VERIFIED { s3 = s3_try; ok = true }
				}
				// Still refused (22x22/23x23 Singleton wall!) -> Rotate into 0-deg _|_ 90-deg Perpendicular Turbo (cost=8)
				if !ok {
					rep.self_rot[3].orient_switches += 1
					s3 = s_work^; s3_90 = s90_work^
					ok, _ = tg.perp_qk3_turbo_heal(code, sched, inc, &s3, &s3_90, seal0); rep.self_rot[3].work_units += 8
				}
				if ok && s3 == s_orig^ { rep.self_rot[3].total_recovered += 1; rep.self_rot[3].by_attack[atk] += 1 }
			}
		}
	}

	return rep
}
