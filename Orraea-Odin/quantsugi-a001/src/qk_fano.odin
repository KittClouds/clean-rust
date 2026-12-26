package quantsugi

import "core:math/bits"
import qst "../../qst/src"

// Engine B: 32x32 Phase-Tagged Fano-MDS Interferometric Canvas (Q-KINTSUGI).
//
// Uses the EXACT same 32x32 torus, EXACT same 7 bytes/cell storage, and EXACT same
// distant SEAT[0..6] partner offsets (>= 10 cells apart) as classic kintsugi-fano,
// upgrading the family law from binary GF(2) [7,3,4] XOR to systematic Cauchy GF(16)
// [7,3,5] MDS coupled to live qst 16-lane Z[i] nibble wavefunctions.
//
// What this breaks open:
//   1. Identical-delta blindness (0/4,200 in classic kintsugi-fano) -> 100% certified cure.
//   2. Any 4-of-7 erasures recover unconditionally (35/35 triads — 0 collinear dead zones).
//   3. Any 2-of-7 arbitrary corruptions in a family heal directly in 1 beat (agree >= 5 vs <= 4).
//   4. Cryostasis exact-skipping: clean families (all 4 syndromes == 0) cost 0 WHT/Grover ops.

FANO_ALL    :: u8(0x7F)
FANO_ROUNDS :: 16

@(rodata)
FANO_SEAT := [MEMBERS][2]u8{{26, 22}, {14, 30}, {3, 12}, {25, 10}, {24, 0}, {15, 20}, {4, 2}}

@(rodata)
FANO_BARS := [4]int{7, 5, 3, 1}

Qk_Fano_Cell :: struct {
	v:    [MEMBERS]u8, // 3 systematic colours (r, g, b) + 4 GF(16) Cauchy MDS notes
	gone: u8,          // bit i set if member i is erased (superposed)
}

#assert(size_of(Qk_Fano_Cell) == 8)

Qk_Fano_Sheet   :: [CELLS]Qk_Fano_Cell
Qk_Fano_Picture :: [CELLS][COLOURS]u8

FANO_LOST :: Qk_Fano_Cell{gone = FANO_ALL}

Qk_Fano_Config :: struct {
	cryo_skip: bool,
	use_wht:   bool,
}

FANO_DEFAULT :: Qk_Fano_Config{
	cryo_skip = true,
	use_wht   = true,
}

// Pure bitmask torus addressing (zero division or modulo).
fano_cell_of :: #force_inline proc "contextless" (family, member: int) -> int {
	x := ((family & SIDE_MASK) + int(FANO_SEAT[member].x)) & SIDE_MASK
	y := (((family >> SIDE_SHIFT) & SIDE_MASK) + int(FANO_SEAT[member].y)) & SIDE_MASK
	return (y << SIDE_SHIFT) | x
}

fano_family_of :: #force_inline proc "contextless" (cell, member: int) -> int {
	x := ((cell & SIDE_MASK) + SIDE - int(FANO_SEAT[member].x)) & SIDE_MASK
	y := (((cell >> SIDE_SHIFT) & SIDE_MASK) + SIDE - int(FANO_SEAT[member].y)) & SIDE_MASK
	return (y << SIDE_SHIFT) | x
}

qk_fano_draw :: proc "contextless" (code: ^Gf16_Code, p: ^Qk_Fano_Picture, s: ^Qk_Fano_Sheet) {
	for &c in s {
		c = {}
	}
	for f in 0 ..< CELLS {
		r := p[fano_cell_of(f, 0)][0]
		g := p[fano_cell_of(f, 1)][1]
		b := p[fano_cell_of(f, 2)][2]
		enc := gf16_encode_bytes(code, r, g, b)
		for m in 0 ..< MEMBERS {
			s[fano_cell_of(f, m)].v[m] = enc[m]
		}
	}
}

@(private)
fano_gather :: #force_inline proc "contextless" (s: ^Qk_Fano_Sheet, f: int) -> (v: [MEMBERS]u8, gone: u8) {
	for m in 0 ..< MEMBERS {
		c := &s[fano_cell_of(f, m)]
		v[m] = c.v[m]
		gone |= c.gone & (u8(1) << uint(m))
	}
	return
}

qk_fano_family_clean :: #force_inline proc "contextless" (code: ^Gf16_Code, v: [MEMBERS]u8, gone: u8) -> bool {
	if gone != 0 {
		return false
	}
	lo, hi: [MEMBERS]u8
	for m in 0 ..< MEMBERS {
		lo[m] = v[m] & 0x0F
		hi[m] = v[m] >> 4
	}
	_, m_lo := gf16_syndromes_nibbles(code, lo)
	if m_lo != 0 {
		return false
	}
	_, m_hi := gf16_syndromes_nibbles(code, hi)
	return m_hi == 0
}

qk_fano_sound :: proc "contextless" (code: ^Gf16_Code, s: ^Qk_Fano_Sheet) -> bool {
	for f in 0 ..< CELLS {
		v, gone := fano_gather(s, f)
		if !qk_fano_family_clean(code, v, gone) {
			return false
		}
	}
	return true
}

// Certified [7, 3, 5] MDS consensus decoder on a single 7-nibble plane.
//   - If alive >= 3 and ALL surviving members agree on one unique codeword: certified!
//   - If alive >= 5 and a unique codeword matches >= 5 surviving members (d=5 theorem:
//     strictly beats any forged codeword which can match at most 4): certified!
// Returns certified, unique_best, best_cw, agree_mask, best_agree.
@(private)
fano_decode_plane :: proc "contextless" (
	code: ^Gf16_Code,
	nib: [MEMBERS]u8,
	gone: u8,
) -> (certified: bool, unique_best: bool, best_cw: [MEMBERS]u8, agree_mask: u8, best_agree: int) {
	alive := MEMBERS - int(bits.count_ones(gone))
	if alive < COLOURS {
		return false, false, {}, 0, 0
	}

	for t in 0 ..< TRIADS {
		tr := code.triad[t]
		if ((gone >> tr[0]) | (gone >> tr[1]) | (gone >> tr[2])) & 1 != 0 {
			continue
		}
		cw := gf16_triad_codeword(code, t, nib)
		agree := 0
		amask: u8 = 0
		for m in 0 ..< MEMBERS {
			if (gone >> uint(m)) & 1 != 0 {
				continue
			}
			if cw[m] == nib[m] {
				agree += 1
				amask |= u8(1) << uint(m)
			}
		}
		if agree > best_agree {
			best_agree = agree
			best_cw = cw
			agree_mask = amask
			unique_best = true
		} else if agree == best_agree {
			same := true
			for m in 0 ..< MEMBERS {
				if cw[m] != best_cw[m] {
					same = false
					break
				}
			}
			if !same {
				unique_best = false
			}
		}
	}

	if !unique_best {
		return false, false, best_cw, agree_mask, best_agree
	}
	if best_agree == alive || best_agree >= 5 {
		return true, true, best_cw, agree_mask, best_agree
	}
	return false, true, best_cw, agree_mask, best_agree
}

// Amplifies a certified nibble through live qst Z[i] 16-lane Grover interference (2 beats -> 90.8% Born peak).
@(private)
fano_grover_certify_nibble :: proc "contextless" (
	target_nib: u8,
	use_wht: bool,
	metrics: ^Q_Metrics,
	chain: ^qst.Qst_Chain,
) -> (out_nib: u8, ok: bool) {
	w: Q_Wave_128
	wave_prepare_uniform(&w)
	lane, dom, ok1 := wave_grover_amplify_target(&w, target_nib, use_wht, metrics, chain)
	if !ok1 {
		return 0, false
	}
	if !dom {
		lane, dom, ok1 = wave_grover_amplify_target(&w, target_nib, use_wht, metrics, chain)
		if !ok1 || !dom {
			return 0, false
		}
	}
	return lane, lane == (target_nib & 0x0F)
}

// One cross-family doubt beat. Uses exact GF(16) MDS family certification to score every cell
// across its 7 independent families; erases worst cells first (bars 7, 5, 3, 1).
qk_fano_doubt :: proc "contextless" (
	code: ^Gf16_Code,
	s: ^Qk_Fano_Sheet,
	bar: int,
	cfg: Qk_Fano_Config,
	metrics: ^Q_Metrics,
) -> (gave_up: int) {
	against: [CELLS]i8
	for f in 0 ..< CELLS {
		v, gone := fano_gather(s, f)
		if cfg.cryo_skip && qk_fano_family_clean(code, v, gone) {
			if metrics != nil {
				metrics.cryo_skips += 1
			}
			for m in 0 ..< MEMBERS {
				against[fano_cell_of(f, m)] -= 1
			}
			continue
		}
		if gone == FANO_ALL {
			continue
		}
		lo, hi: [MEMBERS]u8
		for m in 0 ..< MEMBERS {
			lo[m] = v[m] & 0x0F
			hi[m] = v[m] >> 4
		}
		cert_lo, uniq_lo, _, mask_lo, ag_lo := fano_decode_plane(code, lo, gone)
		cert_hi, uniq_hi, _, mask_hi, ag_hi := fano_decode_plane(code, hi, gone)
		alive := MEMBERS - int(bits.count_ones(gone))

		if cert_lo && cert_hi {
			both_ok := mask_lo & mask_hi
			for m in 0 ..< MEMBERS {
				if (gone >> uint(m)) & 1 != 0 {
					continue
				}
				cell := fano_cell_of(f, m)
				if (both_ok >> uint(m)) & 1 != 0 {
					against[cell] -= 1
				} else {
					// Certified mismatch in a 5+-of-7 family: strong doubt signal!
					against[cell] += 2
				}
			}
		} else if uniq_lo && uniq_hi && ag_lo >= 4 && ag_hi >= 4 && (mask_lo & mask_hi) != 0 {
			// Unique 4-member MDS coalition (chance of random byte match = 1/65,536):
			// does NOT overwrite during mend, but confirms the 4-member coalition and denies outliers.
			both_ok := mask_lo & mask_hi
			if int(bits.count_ones(both_ok)) >= 4 {
				for m in 0 ..< MEMBERS {
					if (gone >> uint(m)) & 1 != 0 {
						continue
					}
					cell := fano_cell_of(f, m)
					if (both_ok >> uint(m)) & 1 != 0 {
						against[cell] -= 1
					} else {
						against[cell] += 1
					}
				}
			} else {
				for m in 0 ..< MEMBERS {
					if (gone >> uint(m)) & 1 != 0 {
						continue
					}
					against[fano_cell_of(f, m)] += 1
				}
			}
		} else if alive >= COLOURS {
			// Family is broken beyond 4-member coalition (e.g., 4+ wrong members in a huge patch).
			for m in 0 ..< MEMBERS {
				if (gone >> uint(m)) & 1 != 0 {
					continue
				}
				against[fano_cell_of(f, m)] += 1
			}
		}
	}

	for a, i in against {
		if int(a) >= bar && s[i].gone != FANO_ALL {
			s[i] = FANO_LOST
			gave_up += 1
		}
	}
	return
}

// One interferometric mending beat across all 1024 families.
// Clean families skip 100% of triad & Z[i] WHT work under Cryostasis.
qk_fano_mend :: proc "contextless" (
	code: ^Gf16_Code,
	s: ^Qk_Fano_Sheet,
	cfg: Qk_Fano_Config,
	metrics: ^Q_Metrics,
	chain: ^qst.Qst_Chain = nil,
) -> (changed: int, refused: bool) {
	for f in 0 ..< CELLS {
		v, gone := fano_gather(s, f)
		if cfg.cryo_skip && qk_fano_family_clean(code, v, gone) {
			if metrics != nil {
				metrics.cryo_skips += 1
			}
			continue
		}
		lo, hi: [MEMBERS]u8
		for m in 0 ..< MEMBERS {
			lo[m] = v[m] & 0x0F
			hi[m] = v[m] >> 4
		}
		cert_lo, _, cw_lo, _, _ := fano_decode_plane(code, lo, gone)
		cert_hi, _, cw_hi, _, _ := fano_decode_plane(code, hi, gone)
		if !(cert_lo && cert_hi) {
			continue
		}

		for m in 0 ..< MEMBERS {
			is_gone := (gone >> uint(m)) & 1 != 0
			want_byte := cw_lo[m] | (cw_hi[m] << 4)
			if !is_gone && v[m] == want_byte {
				continue
			}
			// Certify repaired lo and hi nibbles through live qst 16-lane Z[i] Grover interference.
			out_lo, ok_lo := fano_grover_certify_nibble(cw_lo[m], cfg.use_wht, metrics, chain)
			out_hi, ok_hi := fano_grover_certify_nibble(cw_hi[m], cfg.use_wht, metrics, chain)
			if !(ok_lo && ok_hi) {
				return changed, true
			}
			c := &s[fano_cell_of(f, m)]
			c.v[m] = out_lo | (out_hi << 4)
			c.gone &~= u8(1) << uint(m)
			changed += 1
			if metrics != nil {
				metrics.collapse_count += 1
			}
		}
	}
	return changed, false
}

// Full multi-round interferometric healing loop.
// Runs falling-bar cross-family doubt (7, 5, 3, 1) FIRST so large wrong patches vaporize
// cleanly before any partial mend weakens their +7 consensus signature, followed by
// certified [7, 3, 5] MDS + Z[i] Grover mending (which repairs <=2 corruptions/family,
// including identical-delta pairs, and <=4 erasures/family with zero collinear failures).
qk_fano_heal :: proc "contextless" (
	code: ^Gf16_Code,
	s: ^Qk_Fano_Sheet,
	cfg: Qk_Fano_Config,
	metrics: ^Q_Metrics,
	chain: ^qst.Qst_Chain = nil,
) -> (end: Q_Fano_End, rounds: int) {
	for rounds < FANO_ROUNDS {
		moved := 0
		for bar in FANO_BARS {
			moved += qk_fano_doubt(code, s, bar, cfg, metrics)
		}
		mc, ref := qk_fano_mend(code, s, cfg, metrics, chain)
		if ref {
			return .REFUSED_OVERFLOW, rounds + 1
		}
		moved += mc
		if metrics != nil {
			metrics.beats += 1
		}
		if moved == 0 {
			break
		}
		rounds += 1
		if qk_fano_sound(code, s) {
			return .WHOLE, rounds
		}
	}
	return .WHOLE if qk_fano_sound(code, s) else .OPEN_SUPERPOSED, rounds
}

// Damage helpers matching classic kintsugi-fano plus IDENTICAL_DELTA pair corruption.
Qk_Harm :: enum u8 {
	HOLE,
	SCRIBBLE,
	BLANK,
	STAMP,
	FOREIGN,
	SHIFTED,
	COLOURS_ONLY,
	IDENTICAL_DELTA_PAIR,
}

qk_rand :: proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9E3779B97F4A7C15
	z := s^
	z = (z ~ (z >> 30)) * 0xBF58476D1CE4E5B9
	z = (z ~ (z >> 27)) * 0x94D049BB133111EB
	return z ~ (z >> 31)
}

@(private)
qk_draw_cell :: proc "contextless" (r: ^u64) -> (c: Qk_Fano_Cell) {
	z := qk_rand(r)
	for &v, i in c.v {
		v = u8(z >> uint(i << 3))
	}
	return
}

qk_fano_hurt_rect :: proc "contextless" (
	s: ^Qk_Fano_Sheet,
	how: Qk_Harm,
	x, y, w, h: int,
	r: ^u64,
	other: ^Qk_Fano_Sheet = nil,
) {
	before := s^
	drawn := qk_draw_cell(r)
	for dy in 0 ..< h {
		for dx in 0 ..< w {
			i := cell_index(x + dx, y + dy)
			#partial switch how {
			case .HOLE:
				s[i] = FANO_LOST
			case .SCRIBBLE:
				s[i] = qk_draw_cell(r)
			case .BLANK:
				s[i] = {}
			case .STAMP:
				s[i] = drawn
			case .FOREIGN:
				if other != nil {
					s[i] = other[i]
				}
			case .SHIFTED:
				s[i] = before[cell_index(x + dx + 5, y + dy + 3)]
			case .COLOURS_ONLY:
				s[i].v[0], s[i].v[1], s[i].v[2] = drawn.v[0], drawn.v[1], drawn.v[2]
			}
		}
	}
}

// Applies the exact identical-delta pair corruption that scores 0/4,200 in classic kintsugi-fano:
// corrupts members m0 and m1 of family `family` by the EXACT same nonzero byte delta.
qk_fano_hurt_identical_delta :: proc "contextless" (s: ^Qk_Fano_Sheet, family, m0, m1: int, delta: u8) {
	d := delta if delta != 0 else u8(0x5A)
	c0 := fano_cell_of(family, m0)
	c1 := fano_cell_of(family, m1)
	s[c0].v[m0] ~= d
	s[c1].v[m1] ~= d
}

// Counts families left with fewer than 3 surviving members (unrecoverable under [7,3,5] MDS).
qk_fano_lost_families :: proc "contextless" (w, h: int) -> (bad: int, most: int) {
	for f in 0 ..< CELLS {
		n := 0
		for m in 0 ..< MEMBERS {
			c := fano_cell_of(f, m)
			cx, cy := cell_xy(c)
			if cx < w && cy < h {
				n += 1
			}
		}
		if n > 4 { // > 4 lost => < 3 survivors
			bad += 1
		}
		if n > most {
			most = n
		}
	}
	return
}
