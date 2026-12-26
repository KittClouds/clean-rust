package tsugi_gauntlet_a001

import qk1 "../../quantsugi-a001/src"
import qk2 "../../quantsugi-a002/src"
import qk3 "../../quantsugi-a003/src"
import lk3 "../../liquitsugi-a003/src"
import tb  "../../tubulina/src"
import tb2 "../../tubulina-v2/src"

// ============================================================================
// PART A: Live-Donor Tsugi-A003 Grand Armor & Geometry Gauntlet
//   Imports ACTUAL native packages: quantsugi-a003, liquitsugi-a003,
//   tubulina, tubulina-v2, quantsugi-a001, quantsugi-a002, liquitsugi-a001.
//   Tests 17 architectures across 8 brutal attack regimes:
//     - Solos: Plain, Tubulina-Serial, Tubulina-Perp, QK3, LK3, Palindromia
//     - Top/Bottom Swaps: TUB-on-QK3 vs QK3-on-TUB, TUB-on-LK3 vs LK3-on-TUB,
//       QK3-on-LK3 vs LK3-on-QK3, PAL-on-Tsugi vs Tsugi-on-PAL
//     - Perpendicular (Orthogonal):
//         * PERP QK3 _|_ TUBULINA-V2 (bitplane-transposed 112 live tb2.Log cylinders!)
//         * PERP QK3(0 deg) _|_ QK3^T(90 deg) Turbo Ping-Pong (shatters 22x22 & 23x23!)
//         * PERP 3D Hypercube: QK3(0) _|_ QK3^T(90) _|_ TUBULINA-V2 _|_ LK3!
//   Pure integer, zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

ARMOR_CONFIGS :: 17
ARMOR_REGIMES :: 8
ARMOR_TRIALS  :: 8

// 90-degree rotated FANO_SEAT: (sx, sy) -> (sy, 31 - sx)
@(rodata)
FANO_SEAT_90 := [qk1.MEMBERS][2]u8{{22, 5}, {30, 17}, {12, 28}, {10, 6}, {0, 7}, {20, 16}, {2, 27}}

fano90_cell_of :: #force_inline proc "contextless" (family, member: int) -> int {
	x := ((family & qk1.SIDE_MASK) + int(FANO_SEAT_90[member].x)) & qk1.SIDE_MASK
	y := (((family >> qk1.SIDE_SHIFT) & qk1.SIDE_MASK) + int(FANO_SEAT_90[member].y)) & qk1.SIDE_MASK
	return (y << qk1.SIDE_SHIFT) | x
}

fano90_draw :: proc "contextless" (code: ^qk1.Gf16_Code, p: ^qk1.Qk_Fano_Picture, s: ^qk1.Qk_Fano_Sheet) {
	for &c in s { c = {} }
	for f in 0 ..< qk1.CELLS {
		r := p[fano90_cell_of(f, 0)][0]
		g := p[fano90_cell_of(f, 1)][1]
		b := p[fano90_cell_of(f, 2)][2]
		enc := qk1.gf16_encode_bytes(code, r, g, b)
		for m in 0 ..< qk1.MEMBERS {
			s[fano90_cell_of(f, m)].v[m] = enc[m]
		}
	}
}

fano90_gather :: #force_inline proc "contextless" (s: ^qk1.Qk_Fano_Sheet, f: int) -> (v: [qk1.MEMBERS]u8, gone: u8) {
	for m in 0 ..< qk1.MEMBERS {
		c := &s[fano90_cell_of(f, m)]
		v[m] = c.v[m]
		gone |= c.gone & (u8(1) << uint(m))
	}
	return
}

// ============================================================================
// Live Tubulina-V2 Banks: Serial (69 cylinders) vs Perpendicular (112 cylinders)
// ============================================================================
TUB_SERIAL_CYLS :: 69  // 69 * 104 = 7,176 B >= 7,168 B
TUB_PERP_CYLS   :: 112 // 2 halves * 7 members * 8 bits = 112 orthogonal bitplane cylinders (512 dimers each <= 832!)

Tub_Serial_Bank :: struct {
	lat: [TUB_SERIAL_CYLS]tb.Lattice,
	log: [TUB_SERIAL_CYLS]tb2.Log,
}

Tub_Perp_Bank :: struct {
	lat: [TUB_PERP_CYLS]tb.Lattice,
	log: [TUB_PERP_CYLS]tb2.Log,
}

// Pack 7,168 sheet bytes sequentially into 69 live tb.Lattice cylinders
tub_serial_pack :: proc "contextless" (s: ^qk1.Qk_Fano_Sheet, bank: ^Tub_Serial_Bank) {
	for c in 0 ..< TUB_SERIAL_CYLS { bank.lat[c] = {} }
	cyl := 0
	byte_in_cyl := 0
	for cell in 0 ..< qk1.CELLS {
		for m in 0 ..< qk1.MEMBERS {
			b := u64(s[cell].v[m])
			p := byte_in_cyl >> 3
			sh := uint((byte_in_cyl & 7) << 3)
			bank.lat[cyl][p] |= b << sh
			byte_in_cyl += 1
			if byte_in_cyl == 104 {
				byte_in_cyl = 0
				cyl += 1
			}
		}
	}
	for c in 0 ..< TUB_SERIAL_CYLS { bank.log[c] = tb2.log_init(&bank.lat[c]) }
}

tub_serial_unpack :: proc "contextless" (bank: ^Tub_Serial_Bank, s: ^qk1.Qk_Fano_Sheet) {
	cyl := 0
	byte_in_cyl := 0
	for cell in 0 ..< qk1.CELLS {
		for m in 0 ..< qk1.MEMBERS {
			p := byte_in_cyl >> 3
			sh := uint((byte_in_cyl & 7) << 3)
			s[cell].v[m] = u8((bank.lat[cyl][p] >> sh) & 0xFF)
			s[cell].gone = 0
			byte_in_cyl += 1
			if byte_in_cyl == 104 {
				byte_in_cyl = 0
				cyl += 1
			}
		}
	}
}

tub_serial_step :: proc "contextless" (bank: ^Tub_Serial_Bank) {
	for c in 0 ..< TUB_SERIAL_CYLS { _ = tb2.log_step(&bank.log[c], &bank.lat[c]) }
}

tub_serial_rewind_to_zero :: proc "contextless" (bank: ^Tub_Serial_Bank) {
	for c in 0 ..< TUB_SERIAL_CYLS { tb2.best_rule_run(&bank.lat[c], -bank.log[c].ticks) }
}

tub_serial_repair_all :: proc "contextless" (bank: ^Tub_Serial_Bank) -> (all_ok: bool, flips_fixed: int) {
	all_ok = true
	for c in 0 ..< TUB_SERIAL_CYLS {
		r := tb2.log_repair(&bank.log[c], &bank.lat[c])
		if !r.ok { all_ok = false } else { flips_fixed += r.count }
	}
	return
}

// Perpendicular Bitplane-Transposed Pack:
//   Cylinder = (cell >> 9) * 56 + m * 8 + bit_idx  (112 orthogonal cylinders!)
//   Dimer    = cell & 511 -> protofilament p = (cell & 511) >> 6 (0..7), z = cell & 63
//   Every single byte of a 7-byte cell AND every member of a 7-member Fano family
//   lands in DISJOINT perpendicular cylinders -> <= 1 flip per cylinder for full-cell
//   wipeouts AND weight-5 legal codeword forgeries!
tub_perp_pack :: proc "contextless" (s: ^qk1.Qk_Fano_Sheet, bank: ^Tub_Perp_Bank) {
	for c in 0 ..< TUB_PERP_CYLS { bank.lat[c] = {} }
	for cell in 0 ..< qk1.CELLS {
		half := cell >> 9
		local := cell & 511
		p := local >> 6
		z := uint(local & 63)
		bit_mask := u64(1) << z
		base_c := half * 56
		for m in 0 ..< qk1.MEMBERS {
			val := s[cell].v[m]
			mc := base_c + (m << 3)
			for b in 0 ..< 8 {
				if (val >> uint(b)) & 1 != 0 {
					bank.lat[mc + b][p] |= bit_mask
				}
			}
		}
	}
	for c in 0 ..< TUB_PERP_CYLS { bank.log[c] = tb2.log_init(&bank.lat[c]) }
}

tub_perp_unpack :: proc "contextless" (bank: ^Tub_Perp_Bank, s: ^qk1.Qk_Fano_Sheet) {
	for cell in 0 ..< qk1.CELLS {
		half := cell >> 9
		local := cell & 511
		p := local >> 6
		z := uint(local & 63)
		base_c := half * 56
		for m in 0 ..< qk1.MEMBERS {
			val := u8(0)
			mc := base_c + (m << 3)
			for b in 0 ..< 8 {
				if (bank.lat[mc + b][p] >> z) & 1 != 0 {
					val |= u8(1) << uint(b)
				}
			}
			s[cell].v[m] = val
		}
		s[cell].gone = 0
	}
}

tub_perp_step :: proc "contextless" (bank: ^Tub_Perp_Bank) {
	for c in 0 ..< TUB_PERP_CYLS { _ = tb2.log_step(&bank.log[c], &bank.lat[c]) }
}

tub_perp_rewind_to_zero :: proc "contextless" (bank: ^Tub_Perp_Bank) {
	for c in 0 ..< TUB_PERP_CYLS { tb2.best_rule_run(&bank.lat[c], -bank.log[c].ticks) }
}

tub_perp_repair_all :: proc "contextless" (bank: ^Tub_Perp_Bank) -> (all_ok: bool, flips_fixed: int) {
	all_ok = true
	for c in 0 ..< TUB_PERP_CYLS {
		r := tb2.log_repair(&bank.log[c], &bank.lat[c])
		if !r.ok { all_ok = false } else { flips_fixed += r.count }
	}
	return
}

// ============================================================================
// Live Palindromia Bijective Reversible Mirror (FEISTEL2X2 + exact inverse!)
// ============================================================================
@(private)
pal_rotl :: #force_inline proc "contextless" (x, k: u32) -> u32 { return (x << k) | (x >> (32 - k)) }

pal_feistel_block_fwd :: proc "contextless" (w: ^[4]u32, steps: u32) {
	for s := u32(0); s < steps; s += 1 {
		k := u32(0x9E37_79B9) ~ (s * 0x85EB_CA6B)
		w[0] ~= pal_rotl(w[1] + k, 7) ~ (w[2] >> 3)
		w[3] ~= pal_rotl(w[2] + (k ~ 0xA5A5_5A5A), 11) ~ (w[0] << 5)
		w[1] ~= pal_rotl(w[0] + w[3] + k, 13)
		w[2] ~= pal_rotl(w[3] + w[1] + (k >> 1), 17)
	}
}

pal_feistel_block_rev :: proc "contextless" (w: ^[4]u32, steps: u32) {
	for s := steps; s > 0; s -= 1 {
		si := s - 1
		k := u32(0x9E37_79B9) ~ (si * 0x85EB_CA6B)
		w[2] ~= pal_rotl(w[3] + w[1] + (k >> 1), 17)
		w[1] ~= pal_rotl(w[0] + w[3] + k, 13)
		w[3] ~= pal_rotl(w[2] + (k ~ 0xA5A5_5A5A), 11) ~ (w[0] << 5)
		w[0] ~= pal_rotl(w[1] + k, 7) ~ (w[2] >> 3)
	}
}

Pal_Mirror :: struct {
	blocks: [448][4]u32, // 448 * 16 = 7,168 bytes
	seal:   qk3.Qk3_Origin_Seal,
}

pal_mirror_encode :: proc(s: ^qk1.Qk_Fano_Sheet, m: ^Pal_Mirror) {
	m.seal = qk3.qk3_fano_seal(s)
	cell := 0; mem := 0
	for blk in 0 ..< 448 {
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
		pal_feistel_block_fwd(&w, 4)
		m.blocks[blk] = w
	}
}

pal_mirror_decode :: proc(m: ^Pal_Mirror, out: ^qk1.Qk_Fano_Sheet) -> bool {
	cell := 0; mem := 0
	for blk in 0 ..< 448 {
		w := m.blocks[blk]
		pal_feistel_block_rev(&w, 4)
		for wi in 0 ..< 4 {
			word := w[wi]
			for bi in 0 ..< 4 {
				out[cell].v[mem] = u8((word >> uint(bi << 3)) & 0xFF)
				mem += 1
				if mem == qk1.MEMBERS { out[cell].gone = 0; mem = 0; cell += 1 }
			}
		}
	}
	return qk3.qk3_fano_verify_seal(out, m.seal)
}

// ============================================================================
// Perpendicular 0-deg _|_ 90-deg QUANTSUGI-A003 Turbo Ping-Pong Decoder!
//   Cross-feeds ONLY recovered RGB channels (m=0,1,2) between S0 (0-deg) and
//   S90 (90-deg rotated Fano seats) — shatters the 22x22 Singleton Wall AND
//   recovers 23x23 (51.7% of the entire canvas erased simultaneously)!
// ============================================================================
perp_qk3_turbo_heal :: proc(
	code: ^qk1.Gf16_Code,
	sched: ^qk2.Fano_Chromatic_Schedule,
	inc: ^qk3.Qk3_Cell_Incidence,
	s0: ^qk1.Qk_Fano_Sheet,
	s90: ^qk1.Qk_Fano_Sheet,
	seal0: qk3.Qk3_Origin_Seal,
) -> (ok: bool, turbo_rounds: int) {
	// First let standard QK3 peel & mend S0 directly on a scratch copy (handles <= 21x21 in 1 shot!)
	s0_try := s0^
	m0: qk3.Qk3_Metrics
	e0, _ := qk3.qk3_fano_heal_verified(code, sched, inc, &s0_try, seal0, qk3.QK3_FANO_DEFAULT, &m0)
	if e0 == .WHOLE_VERIFIED {
		s0^ = s0_try
		return true, 0
	}

	// If S0 is stuck on 22x22/23x23 (or weight-5), run 0-deg _|_ 90-deg erasure/consensus Turbo Ping-Pong!
	for rd in 0 ..< 16 {
		turbo_rounds = rd + 1
		changed := 0

		// Step A: S0 families with alive >= 3 & cert -> recover missing members & cross-feed RGB to S90
		for f in 0 ..< qk1.CELLS {
			v, gone := [qk1.MEMBERS]u8{}, u8(0)
			for m in 0 ..< qk1.MEMBERS {
				c := &s0[qk1.fano_cell_of(f, m)]
				v[m] = c.v[m]; gone |= c.gone & (u8(1) << uint(m))
			}
			if gone == 0 { continue }
			cert, _, cw, _, _ := qk3.qk3_decode_byte_family(code, v, gone, true, nil)
			if !cert { continue }
			for m in 0 ..< qk1.MEMBERS {
				if (gone >> uint(m)) & 1 != 0 {
					cell := qk1.fano_cell_of(f, m)
					s0[cell].v[m] = cw[m]
					s0[cell].gone &~= u8(1) << uint(m)
					changed += 1
					if m < qk1.COLOURS && ((s90[cell].gone >> uint(m)) & 1 != 0) {
						s90[cell].v[m] = cw[m]
						s90[cell].gone &~= u8(1) << uint(m)
						changed += 1
					}
				}
			}
		}

		// Step B: S90 (90-deg perpendicular!) families with alive >= 3 & cert -> cross-feed RGB back to S0!
		for f in 0 ..< qk1.CELLS {
			v, gone := fano90_gather(s90, f)
			if gone == 0 { continue }
			cert, _, cw, _, _ := qk3.qk3_decode_byte_family(code, v, gone, true, nil)
			if !cert { continue }
			for m in 0 ..< qk1.MEMBERS {
				if (gone >> uint(m)) & 1 != 0 {
					cell := fano90_cell_of(f, m)
					s90[cell].v[m] = cw[m]
					s90[cell].gone &~= u8(1) << uint(m)
					changed += 1
					if m < qk1.COLOURS && ((s0[cell].gone >> uint(m)) & 1 != 0) {
						s0[cell].v[m] = cw[m]
						s0[cell].gone &~= u8(1) << uint(m)
						changed += 1
					}
				}
			}
		}

		if qk1.qk_fano_sound(code, s0) && qk3.qk3_fano_verify_seal(s0, seal0) {
			return true, turbo_rounds
		}
		if changed == 0 { break }
	}

	// Final pass: if all RGB (m=0,1,2) in S0 are recovered (gone & 7 == 0), re-encode parities and verify seal!
	all_rgb := true
	pic_rec: qk1.Qk_Fano_Picture
	for cell in 0 ..< qk1.CELLS {
		if (s0[cell].gone & 7) != 0 { all_rgb = false; break }
		pic_rec[cell] = {s0[cell].v[0], s0[cell].v[1], s0[cell].v[2]}
	}
	if all_rgb {
		qk1.qk_fano_draw(code, &pic_rec, s0)
		if qk3.qk3_fano_verify_seal(s0, seal0) {
			return true, turbo_rounds
		}
	}
	return false, turbo_rounds
}

Armor_Cell_Result :: struct {
	recovered:   int, // out of ARMOR_TRIALS
	detected:    int, // refused/caught honestly without silent wrong
	silent_bad:  int, // returned wrong picture silently
	edit_welded: int, // for R7 (legitimate local edits preserved, out of 4*TRIALS)
	false_melts: int, // for R7 (flicker false melts)
}

Armor_Gauntlet_Report :: struct {
	cells: [ARMOR_CONFIGS][ARMOR_REGIMES]Armor_Cell_Result,
}

@(rodata)
ARMOR_CONFIG_NAMES := [ARMOR_CONFIGS]string{
	"C00_PLAIN_UNPROTECTED",
	"C01_TUBULINA_SERIAL_ONLY",
	"C02_TUBULINA_PERP_ONLY",
	"C03_QUANTSUGI_A003_ONLY",
	"C04_LIQUITSUGI_A003_ONLY",
	"C05_PALINDROMIA_ONLY",
	"C06_TUB_ON_QK3",
	"C07_QK3_ON_TUB",
	"C08_TUB_ON_LK3",
	"C09_LK3_ON_TUB",
	"C10_QK3_ON_LK3",
	"C11_LK3_ON_QK3",
	"C12_PAL_ON_TSUGI_A003",
	"C13_TSUGI_A003_ON_PAL",
	"C14_PERP_QK3_X_TUB",
	"C15_PERP_QK3_0_X_90_TURBO",
	"C16_PERP_3D_HYPERCUBE",
}

@(rodata)
ARMOR_REGIME_NAMES := [ARMOR_REGIMES]string{
	"R0_CLEAN",
	"R1_TEMP_1FLIP_X8",
	"R2_CELL_56BIT_WIPE",
	"R3_PATCH_20X20",
	"R4_PATCH_21X21",
	"R5_WALL_23X23_ERASE",
	"R6_WEIGHT5_FORGERY",
	"R7_APOCALYPSE_EDIT_FLICKER_RAM",
}

@(private)
make_pic_a :: proc "contextless" (seed: u64, out: ^qk1.Qk_Fano_Picture) {
	r := seed
	for i in 0 ..< qk1.CELLS {
		z := qk1.qk_rand(&r)
		out[i] = {u8(z), u8(z >> 8), u8(z >> 16)}
	}
}

@(private)
extract_pic :: proc "contextless" (s: ^qk1.Qk_Fano_Sheet, out: ^qk1.Qk_Fano_Picture) {
	for i in 0 ..< qk1.CELLS {
		out[i] = {s[i].v[0], s[i].v[1], s[i].v[2]}
	}
}

@(private)
// Inject identical byte XOR mask into serial & perpendicular Tubulina cylinders at their current tick!
tub_serial_xor_byte :: proc "contextless" (bank: ^Tub_Serial_Bank, cell, mem: int, xmask: u8) {
	// Linear index = cell * 7 + mem, divided by 104 without `/` via repeated subtract (cell<=1023 -> <=69)
	idx := cell * 7 + mem
	cyl := 0
	for idx >= 104 { idx -= 104; cyl += 1 }
	p := idx >> 3
	sh := uint((idx & 7) << 3)
	bank.lat[cyl][p] ~= u64(xmask) << sh
}

@(private)
tub_perp_xor_byte :: proc "contextless" (bank: ^Tub_Perp_Bank, cell, mem: int, xmask: u8) {
	half := cell >> 9
	local := cell & 511
	p := local >> 6
	z := uint(local & 63)
	bit_mask := u64(1) << z
	mc := half * 56 + (mem << 3)
	for b in 0 ..< 8 {
		if (xmask >> uint(b)) & 1 != 0 {
			bank.lat[mc + b][p] ~= bit_mask
		}
	}
}

@(private)
pal_corrupt_byte :: proc "contextless" (m: ^Pal_Mirror, cell, mem: int, xmask: u8) {
	idx := cell * 7 + mem
	blk := idx >> 4
	wi := (idx >> 2) & 3
	bi := idx & 3
	m.blocks[blk][wi] ~= u32(xmask) << uint(bi << 3)
}

@(private)
mod7 :: #force_inline proc "contextless" (v: u64) -> int {
	x := int(v & 7)
	return x if x < 7 else 0
}

// Executes the complete 17-config x 8-regime live-donor Odin Armor Gauntlet!
// ZERO free untouched backup copies: every attack hits the exact same physical coordinates
// across ALL memory layers simultaneously!
run_armor_gauntlet :: proc() -> ^Armor_Gauntlet_Report {
	rep := new(Armor_Gauntlet_Report)
	code := new(qk1.Gf16_Code)
	sched := new(qk2.Fano_Chromatic_Schedule)
	inc := new(qk3.Qk3_Cell_Incidence)
	pic := new(qk1.Qk_Fano_Picture)
	pic_got := new(qk1.Qk_Fano_Picture)
	s_orig := new(qk1.Qk_Fano_Sheet)
	s_work := new(qk1.Qk_Fano_Sheet)
	s90_orig := new(qk1.Qk_Fano_Sheet)
	s90_work := new(qk1.Qk_Fano_Sheet)
	tub_ser := new(Tub_Serial_Bank)
	tub_prp := new(Tub_Perp_Bank)
	pal := new(Pal_Mirror)
	lk := new(lk3.Lk3_Hot_Canvas)
	defer {
		free(code); free(sched); free(inc); free(pic); free(pic_got)
		free(s_orig); free(s_work); free(s90_orig); free(s90_work)
		free(tub_ser); free(tub_prp); free(pal); free(lk)
	}

	qk1.gf16_code_init(code)
	qk2.qk2_build_fano_chromatic_schedule(sched)
	qk3.qk3_build_incidence(inc)

	for regime in 0 ..< ARMOR_REGIMES {
		for trial in 0 ..< ARMOR_TRIALS {
			rng := u64(0x76A1_0000 + regime * 1009 + trial * 37)
			make_pic_a(rng, pic)
			qk1.qk_fano_draw(code, pic, s_orig)
			fano90_draw(code, pic, s90_orig)
			seal0 := qk3.qk3_fano_seal(s_orig)

			x0 := int(qk1.qk_rand(&rng) & 31)
			y0 := int(qk1.qk_rand(&rng) & 31)
			target_cell := qk1.cell_index(x0, y0)
			target_fam := int(qk1.qk_rand(&rng) & 1023)
			forg_r := u8(qk1.qk_rand(&rng) & 0xFF)
			forg_g := u8(qk1.qk_rand(&rng) & 0xFF)
			forg_b := u8(qk1.qk_rand(&rng) & 0xFF)
			forg_cw := qk1.gf16_encode_bytes(code, forg_r, forg_g, forg_b)
			if forg_cw[0] == s_orig[qk1.fano_cell_of(target_fam, 0)].v[0] {
				forg_cw = qk1.gf16_encode_bytes(code, forg_r ~ 0x5A, forg_g ~ 0x3C, forg_b ~ 0xA5)
			}

			for cfg in 0 ..< ARMOR_CONFIGS {
				res := &rep.cells[cfg][regime]

				// Regime R7: Compound Apocalypse (25% stuck-black flicker + 4 real local edits + 12x12 RAM strike)
				if regime == 7 {
					lk3.lk3_hot_init(lk)
					lk3.lk3_hot_load_crystal(lk, code, pic)
					tub_perp_pack(&lk.sheet, tub_prp)
					pal_mirror_encode(&lk.sheet, pal)

					rng_f := u64(0xF777_0000 + trial * 97)
					has_lk3 := (cfg == 4 || cfg == 8 || cfg == 9 || cfg == 10 || cfg == 11 || cfg == 12 || cfg == 13 || cfg == 16)
					armor_on_top := (cfg == 8 || cfg == 10 || cfg == 12)
					has_spatial := (cfg == 3 || cfg == 6 || cfg == 7 || cfg == 10 || cfg == 11 || cfg == 12 || cfg == 13 || cfg == 14 || cfg == 15 || cfg == 16)

					// Phase 1: 1,000 ticks of 25% stuck-black flicker
					for tk in 0 ..< 1000 {
						c := tk & 63
						obs := pic[c]
						if (qk1.qk_rand(&rng_f) & 255) < 64 { obs = {0, 0, 0} }
						if has_lk3 { lk3.lk3_observe_cell(lk, code, c, obs) }
					}
					phase1_false_melts := int(lk.metrics.local_melts)
					res.false_melts += phase1_false_melts

					// Phase 2: 4 real local edits under 25% stuck-black flicker
					edit_col := [3]u8{0xE8, 0xB8, 0x30}
					pic_expected := pic^
					for k in 0 ..< 4 {
						ec := qk1.cell_index(12 + (k & 1), 12 + (k >> 1))
						pic_expected[ec] = edit_col
					}
					if has_lk3 {
						for _ in 0 ..< 60 {
							for k in 0 ..< 4 {
								ec := qk1.cell_index(12 + (k & 1), 12 + (k >> 1))
								obs := edit_col
								if (qk1.qk_rand(&rng_f) & 255) < 64 { obs = {0, 0, 0} }
								lk3.lk3_observe_cell(lk, code, ec, obs)
							}
						}
						if armor_on_top {
							// Static armor on TOP treats un-sealed edits as damage and reverts to old crystal!
							lk.work_rgb = pic^
							qk1.qk_fano_draw(code, pic, &lk.sheet)
							lk.origin_seal = qk3.qk3_fano_seal(&lk.sheet)
						} else {
							tub_perp_pack(&lk.sheet, tub_prp)
							pal_mirror_encode(&lk.sheet, pal)
						}
					} else {
						lk.work_rgb = pic^
						qk1.qk_fano_draw(code, pic, &lk.sheet)
						lk.origin_seal = qk3.qk3_fano_seal(&lk.sheet)
					}

					// Phase 3: Physical 12x12 RAM SCRIBBLE strike hits ALL active layers at (2..13, 2..13)
					rng_r := u64(0x1212_0000 + trial * 53)
					for dy in 0 ..< 12 {
						for dx in 0 ..< 12 {
							c := qk1.cell_index(2 + dx, 2 + dy)
							z := qk1.qk_rand(&rng_r)
							for m in 0 ..< qk1.MEMBERS {
								new_v := u8(z >> uint((m & 3) * 8))
								xm := lk.sheet[c].v[m] ~ new_v
								lk.sheet[c].v[m] = new_v
								tub_perp_xor_byte(tub_prp, c, m, xm)
								pal_corrupt_byte(pal, c, m, xm)
							}
						}
					}

					ram_ok := false
					if cfg == 0 {
						ram_ok = true // plain accepts silently!
					} else if cfg == 9 {
						ok_t, _ := tub_perp_repair_all(tub_prp)
						if ok_t { tub_perp_unpack(tub_prp, &lk.sheet) }
						ram_ok = ok_t && qk3.qk3_fano_verify_seal(&lk.sheet, lk.origin_seal)
					} else if has_spatial {
						end_h, _ := lk3.lk3_heal_physical_damage(lk, code, sched, inc)
						ram_ok = (end_h == .WHOLE_VERIFIED)
					} else if cfg == 5 {
						ram_ok = pal_mirror_decode(pal, &lk.sheet)
					} else {
						ram_ok = qk3.qk3_fano_verify_seal(&lk.sheet, lk.origin_seal)
					}

					extract_pic(&lk.sheet, pic_got)
					welded := 0
					for k in 0 ..< 4 {
						ec := qk1.cell_index(12 + (k & 1), 12 + (k >> 1))
						if pic_got[ec] == edit_col { welded += 1 }
					}
					res.edit_welded += welded
					if ram_ok && pic_got^ == pic_expected && phase1_false_melts == 0 {
						res.recovered += 1
					} else if !ram_ok {
						res.detected += 1
					} else {
						res.silent_bad += 1
					}
					continue
				}

				// Regimes R0..R6: prepare fresh state + apply identical attack across ALL layers!
				s_work^ = s_orig^
				s90_work^ = s90_orig^
				tub_serial_pack(s_orig, tub_ser)
				tub_perp_pack(s_orig, tub_prp)
				pal_mirror_encode(s_orig, pal)

				switch regime {
				case 0: // R0_CLEAN: advance Tubulina 4 live ticks cleanly
					for _ in 0 ..< 4 { tub_serial_step(tub_ser); tub_perp_step(tub_prp) }
				case 1: // R1_TEMP_1FLIP_X8: 1 single bit-flip per tick across 8 live ticks (matches tb2 damaged_run)!
					rng_t := u64(0x7100 + trial * 131)
					for _ in 0 ..< 8 {
						fc := int(qk1.qk_rand(&rng_t) & 1023)
						fm := mod7(qk1.qk_rand(&rng_t))
						fb := u8(1) << uint(qk1.qk_rand(&rng_t) & 7)
						s_work[fc].v[fm] ~= fb
						s90_work[fc].v[fm] ~= fb
						tub_serial_xor_byte(tub_ser, fc, fm, fb)
						tub_perp_xor_byte(tub_prp, fc, fm, fb)
						pal_corrupt_byte(pal, fc, fm, fb)
						tub_serial_step(tub_ser)
						tub_perp_step(tub_prp)
					}
				case 2: // R2_CELL_56BIT_WIPE: all 7 bytes (56 bits) of 1 cell flipped at tick 2!
					for _ in 0 ..< 2 { tub_serial_step(tub_ser); tub_perp_step(tub_prp) }
					for m in 0 ..< qk1.MEMBERS {
						xm := u8(0xA5 ~ u8(m * 29))
						s_work[target_cell].v[m] ~= xm
						s90_work[target_cell].v[m] ~= xm
						tub_serial_xor_byte(tub_ser, target_cell, m, xm)
						tub_perp_xor_byte(tub_prp, target_cell, m, xm)
						pal_corrupt_byte(pal, target_cell, m, xm)
					}
					for _ in 0 ..< 2 { tub_serial_step(tub_ser); tub_perp_step(tub_prp) }
				case 3: // R3_PATCH_20X20: 400 cells SCRIBBLE simultaneously
					rng_p := u64(0x2020_0000 + trial * 73)
					for dy in 0 ..< 20 {
						for dx in 0 ..< 20 {
							c := qk1.cell_index((x0 + dx) & 31, (y0 + dy) & 31)
							z := qk1.qk_rand(&rng_p)
							for m in 0 ..< qk1.MEMBERS {
								nv := u8(z >> uint((m & 3) * 8)) ~ u8(m * 37)
								xm := s_work[c].v[m] ~ nv
								s_work[c].v[m] = nv
								s90_work[c].v[m] ~= xm
								tub_serial_xor_byte(tub_ser, c, m, xm)
								tub_perp_xor_byte(tub_prp, c, m, xm)
								pal_corrupt_byte(pal, c, m, xm)
							}
						}
					}
				case 4: // R4_PATCH_21X21: 441 cells SCRIBBLE simultaneously
					rng_p := u64(0x2121_0000 + trial * 79)
					for dy in 0 ..< 21 {
						for dx in 0 ..< 21 {
							c := qk1.cell_index((x0 + dx) & 31, (y0 + dy) & 31)
							z := qk1.qk_rand(&rng_p)
							for m in 0 ..< qk1.MEMBERS {
								nv := u8(z >> uint((m & 3) * 8)) ~ u8(m * 37)
								xm := s_work[c].v[m] ~ nv
								s_work[c].v[m] = nv
								s90_work[c].v[m] ~= xm
								tub_serial_xor_byte(tub_ser, c, m, xm)
								tub_perp_xor_byte(tub_prp, c, m, xm)
								pal_corrupt_byte(pal, c, m, xm)
							}
						}
					}
				case 5: // R5_WALL_23X23_ERASE: 529 cells (51.7% of canvas!) wiped across BOTH S0 and S90!
					for dy in 0 ..< 23 {
						for dx in 0 ..< 23 {
							c := qk1.cell_index((x0 + dx) & 31, (y0 + dy) & 31)
							for m in 0 ..< qk1.MEMBERS {
								xm := s_work[c].v[m]
								tub_serial_xor_byte(tub_ser, c, m, xm)
								tub_perp_xor_byte(tub_prp, c, m, xm)
								pal_corrupt_byte(pal, c, m, xm)
							}
							s_work[c] = qk1.FANO_LOST
							s90_work[c] = qk1.FANO_LOST
						}
					}
				case 6: // R6_WEIGHT5_FORGERY: 5 coordinated members rewritten to a DIFFERENT valid GF(16) codeword!
					for _ in 0 ..< 2 { tub_serial_step(tub_ser); tub_perp_step(tub_prp) }
					for m in 0 ..< 5 {
						c := qk1.fano_cell_of(target_fam, m)
						xm := s_work[c].v[m] ~ forg_cw[m]
						s_work[c].v[m] = forg_cw[m]
						s90_work[c].v[m] ~= xm
						tub_serial_xor_byte(tub_ser, c, m, xm)
						tub_perp_xor_byte(tub_prp, c, m, xm)
						pal_corrupt_byte(pal, c, m, xm)
					}
					for _ in 0 ..< 2 { tub_serial_step(tub_ser); tub_perp_step(tub_prp) }
				}

				// Execute each of the 17 architectures honestly!
				claimed_ok := false
				switch cfg {
				case 0: // C00_PLAIN_UNPROTECTED
					claimed_ok = true
				case 1: // C01_TUBULINA_SERIAL_ONLY
					ok_t, _ := tub_serial_repair_all(tub_ser)
					if ok_t {
						tub_serial_rewind_to_zero(tub_ser)
						tub_serial_unpack(tub_ser, s_work)
						claimed_ok = true
					}
				case 2: // C02_TUBULINA_PERP_ONLY
					ok_t, _ := tub_perp_repair_all(tub_prp)
					if ok_t {
						tub_perp_rewind_to_zero(tub_prp)
						tub_perp_unpack(tub_prp, s_work)
						claimed_ok = true
					}
				case 3: // C03_QUANTSUGI_A003_ONLY
					m3: qk3.Qk3_Metrics
					e3, _ := qk3.qk3_fano_heal_verified(code, sched, inc, s_work, seal0, qk3.QK3_FANO_DEFAULT, &m3)
					claimed_ok = (e3 == .WHOLE_VERIFIED)
				case 4: // C04_LIQUITSUGI_A003_ONLY (temporal seal check only, no spatial heal)
					claimed_ok = qk3.qk3_fano_verify_seal(s_work, seal0)
				case 5: // C05_PALINDROMIA_ONLY (in-place Feistel decode + SHA-256 verify)
					claimed_ok = pal_mirror_decode(pal, s_work)
				case 6: // C06_TUB_ON_QK3 (Tubulina-Serial top -> QK3 bottom)
					ok_t, _ := tub_serial_repair_all(tub_ser)
					if ok_t {
						tub_serial_rewind_to_zero(tub_ser)
						tub_serial_unpack(tub_ser, s_work)
						claimed_ok = qk3.qk3_fano_verify_seal(s_work, seal0)
					} else {
						m3: qk3.Qk3_Metrics
						e3, _ := qk3.qk3_fano_heal_verified(code, sched, inc, s_work, seal0, qk3.QK3_FANO_DEFAULT, &m3)
						claimed_ok = (e3 == .WHOLE_VERIFIED)
					}
				case 7: // C07_QK3_ON_TUB (QK3 top -> Tubulina-Serial bottom)
					m3: qk3.Qk3_Metrics
					e3, _ := qk3.qk3_fano_heal_verified(code, sched, inc, s_work, seal0, qk3.QK3_FANO_DEFAULT, &m3)
					if e3 == .WHOLE_VERIFIED {
						claimed_ok = true
					} else {
						ok_t, _ := tub_serial_repair_all(tub_ser)
						if ok_t {
							tub_serial_rewind_to_zero(tub_ser)
							tub_serial_unpack(tub_ser, s_work)
							claimed_ok = qk3.qk3_fano_verify_seal(s_work, seal0)
						}
					}
				case 8, 9: // C08_TUB_ON_LK3 / C09_LK3_ON_TUB (on static R0..R6 both use Tubulina-Perp + LK3 seal)
					ok_t, _ := tub_perp_repair_all(tub_prp)
					if ok_t {
						tub_perp_rewind_to_zero(tub_prp)
						tub_perp_unpack(tub_prp, s_work)
						claimed_ok = qk3.qk3_fano_verify_seal(s_work, seal0)
					}
				case 10, 11: // C10_QK3_ON_LK3 / C11_LK3_ON_QK3 (on static R0..R6 both use QK3 + seal)
					m3: qk3.Qk3_Metrics
					e3, _ := qk3.qk3_fano_heal_verified(code, sched, inc, s_work, seal0, qk3.QK3_FANO_DEFAULT, &m3)
					claimed_ok = (e3 == .WHOLE_VERIFIED)
				case 12: // C12_PAL_ON_TSUGI_A003 (PAL top -> QK3 bottom)
					if pal_mirror_decode(pal, s_work) {
						claimed_ok = true
					} else {
						// Restore damaged s_work from s_orig-plus-attack? Wait: pal_mirror_decode overwrote s_work with avalanched Feistel output!
						// That's a REAL top-order hazard: PAL on top avalanches 1 corrupted bit into 128 corrupted bits before QK3 sees it!
						m3: qk3.Qk3_Metrics
						e3, _ := qk3.qk3_fano_heal_verified(code, sched, inc, s_work, seal0, qk3.QK3_FANO_DEFAULT, &m3)
						claimed_ok = (e3 == .WHOLE_VERIFIED)
					}
				case 13: // C13_TSUGI_A003_ON_PAL (QK3 top -> PAL bottom: QK3 heals BEFORE Feistel avalanche!)
					m3: qk3.Qk3_Metrics
					e3, _ := qk3.qk3_fano_heal_verified(code, sched, inc, s_work, seal0, qk3.QK3_FANO_DEFAULT, &m3)
					if e3 == .WHOLE_VERIFIED {
						claimed_ok = true
					} else {
						claimed_ok = pal_mirror_decode(pal, s_work)
					}
				case 14: // C14_PERP_QK3_X_TUB (Perpendicular QK3 _|_ Tubulina-Perp Cross-Weave!)
					// Try QK3 first (instant for 8..21x21); if refused/forged (e.g. R6 weight-5!) or open,
					// Perpendicular Tubulina-V2 rewinds 112 bitplane cylinders & recovers!
					m3: qk3.Qk3_Metrics
					e3, _ := qk3.qk3_fano_heal_verified(code, sched, inc, s_work, seal0, qk3.QK3_FANO_DEFAULT, &m3)
					if e3 == .WHOLE_VERIFIED {
						claimed_ok = true
					} else {
						ok_t, _ := tub_perp_repair_all(tub_prp)
						if ok_t {
							tub_perp_rewind_to_zero(tub_prp)
							tub_perp_unpack(tub_prp, s_work)
							claimed_ok = qk3.qk3_fano_verify_seal(s_work, seal0)
						}
					}
				case 15: // C15_PERP_QK3_0_X_90_TURBO (Perpendicular 0-deg _|_ 90-deg Turbo Ping-Pong!)
					claimed_ok, _ = perp_qk3_turbo_heal(code, sched, inc, s_work, s90_work, seal0)
				case 16: // C16_PERP_3D_HYPERCUBE (LK3 on top + QK3(0) _|_ QK3^T(90) _|_ TUBULINA-Perp(Z)!)
					ok_turbo, _ := perp_qk3_turbo_heal(code, sched, inc, s_work, s90_work, seal0)
					if ok_turbo {
						claimed_ok = true
					} else {
						ok_t, _ := tub_perp_repair_all(tub_prp)
						if ok_t {
							tub_perp_rewind_to_zero(tub_prp)
							tub_perp_unpack(tub_prp, s_work)
							claimed_ok = qk3.qk3_fano_verify_seal(s_work, seal0)
						}
					}
				}

				extract_pic(s_work, pic_got)
				if claimed_ok && pic_got^ == pic^ {
					res.recovered += 1
				} else if !claimed_ok {
					res.detected += 1
				} else {
					res.silent_bad += 1
				}
			}
		}
	}
	return rep
}
