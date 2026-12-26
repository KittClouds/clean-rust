package morphogen

// ============================================================================
// PANTHEON · MORPHOGEN-A001 (Residual-Directed Organogenesis)
//   "What if the organism's residual doesn't merely tell it what to learn,
//    but tells it what kind of computational organ it needs to grow?"
//
// Core invariant:  C = sum_i G_i + E   with exact P_Omega(G' + E') == P_Omega(G + E)
//
// 4 Heterogeneous Organ Species (zero world IDs, zero oracle, live donors!):
//   0 = RANK1        (cap-frozen/src: Cap_Factor, 10 B packed)
//   1 = XOR_DYADIC   (walshveil/src: wv.fwht_column spectrum, 16 B packed)
//   2 = CIRCULANT    (Z/16Z cyclic shift (a-b)&15, 16 B packed)
//   3 = ULTRA_2ADIC  (yggdrasil/src: ygg.depth_bin(a,b,4), 5 B packed!)
//
// Zero floats, zero gradients, zero `do`, zero `/` or `%` inside src/*.odin.
// Zero edits to any frozen or donor package.
// ============================================================================

import "base:runtime"
import "core:math/bits"
import cap "../../cap-frozen/src"
import wv  "../../walshveil/src"
import ygg "../../yggdrasil/src"
import crd "../../credit/src"

// Wrap live yggdrasil depth_bin so callers stay strictly contextless (zero edits to yggdrasil!).
mg_ygg_depth :: #force_inline proc "contextless" (a, b: int) -> int {
	context = runtime.default_context()
	return ygg.depth_bin(u64(a), u64(b), 4)
}

MG_N       :: 16
MG_MAX_ORG :: 6
MG_SEEDS   :: 16
MG_MAGIC   :: u32(0x4D47_0001) // "MG\x00\x01"

Mg_Kind :: enum u8 {
	NONE        = 0,
	RANK1       = 1, // cap-frozen: s * u(a) * v(b), 10 B packed
	XOR_DYADIC  = 2, // walshveil: g(a ^ b), 16 B packed
	CIRCULANT   = 3, // Z/16Z: g((a - b) & 15), 16 B packed
	ULTRA_2ADIC = 4, // yggdrasil: h(depth_bin(a, b, 4)), 5 B packed
}

Mg_World_Id :: enum u8 {
	W0_PURE_NOISE      = 0,
	W1_RANK1           = 1,
	W2_XOR_DYADIC      = 2,
	W3_CIRCULANT       = 3,
	W4_2ADIC_ULTRA     = 4,
	W5_TRIPLE_COMPOUND = 5, // RANK1 + XOR_DYADIC + ULTRA_2ADIC + 6 EXC simultaneously!
	W6_METAMORPHOSIS   = 6, // Phase 1: RANK1 -> Phase 2: XOR_DYADIC -> Phase 3: CIRCULANT!
}

Mg_Arm_Id :: enum u8 {
	DIRECT_SPARSE  = 0,
	MONO_RANK1     = 1,
	MONO_XOR       = 2,
	MONO_CIRC      = 3,
	MONO_2ADIC     = 4,
	MORPH_RANDOM   = 5,
	MORPH_BLIND_OM = 6,
	MORPH_FULL     = 7,
}

MG_NUM_WORLDS :: 7
MG_NUM_ARMS   :: 8

Mg_Organ :: struct {
	kind:     Mg_Kind,
	active:   bool,
	pack_b:   u8,     // exact packed payload bytes (10, 16, 16, 5)
	spec_nz:  u8,     // non-zero FWHT spectral modes (recorded for XOR_DYADIC via wv.fwht_column!)
	fac:      cap.Cap_Factor,
	lut:      [16]i8, // used by XOR_DYADIC (16), CIRCULANT (16), ULTRA_2ADIC (5)
	born_seq: u16,
}

Mg_Organism :: struct {
	organs:          [MG_MAX_ORG]Mg_Organ,
	e:               cap.Cap_Sparse_E,
	omega:           cap.Cap_Omega,
	next_seq:        u16,
	births:          u32,
	reversals:       u32,
	conserve_checks: u32,
	conserve_drifts: u32,
	// Histogram of species ever born (indices 1..4)
	born_by_kind:    [5]u32,
	// Histogram of currently active species
	active_by_kind:  [5]u32,
	// Sequence of first 4 organ kinds born (for interpretability!)
	birth_order:     [4]u8,
	birth_order_len: u8,
	// Count of non-zero FWHT modes reported by live wv.fwht_column across XOR organs
	xor_spec_nz_sum: u32,
}

Mg_Receipt_64 :: struct #align(64) {
	magic_ver:   u32,
	world_id:    u8,
	arm_id:      u8,
	births_u8:   u8,
	rev_u8:      u8,
	trials:      u32,
	un_ne_ok:    u32,
	un_ne_tot:   u32,
	drifts:      u32,
	packed_sum:  u64,
	un_ne_ae:    u64,
	origin_root: u64,
}
#assert(size_of(Mg_Receipt_64) == 64 && align_of(Mg_Receipt_64) == 64)

Mg_Row :: struct {
	world:           Mg_World_Id,
	arm:             Mg_Arm_Id,
	trials:          u32,
	un_all_ok:       u64,
	un_all_tot:      u64,
	un_ne_ok:        u64,
	un_ne_tot:       u64,
	un_all_ae:       u64,
	un_ne_ae:        u64,
	// Phase-specific non-exception unseen MAE/exact (for W6_METAMORPHOSIS!)
	p1_ne_ok:        u64,
	p1_ne_tot:       u64,
	p2_ne_ok:        u64,
	p2_ne_tot:       u64,
	p3_ne_ok:        u64,
	p3_ne_tot:       u64,
	packed_b_sum:    u64,
	births_sum:      u64,
	reversals_sum:   u64,
	drifts_sum:      u64,
	born_by_kind:    [5]u64,
	active_by_kind:  [5]u64,
	xor_spec_nz_sum: u64,
	origin_root:     u64,
}

mg_sm64 :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

mg_chain :: #force_inline proc "contextless" (prev, a, b, c: u64) -> u64 {
	h := prev ~ 0xCBF2_9CE4_8422_2325
	h = (h ~ a) * 0x1000_0000_1B3
	h = (h ~ b) * 0x1000_0000_1B3
	h = (h ~ c) * 0x1000_0000_1B3
	h = (h ~ (h >> 33)) * 0xFF51_AFD7_ED55_8CCD
	h = (h ~ (h >> 33)) * 0xC4CE_B9FE_1A85_EC53
	return h ~ (h >> 33)
}

mg_abs_i64 :: #force_inline proc "contextless" (x: i64) -> i64 {
	return -x if x < 0 else x
}

// Balanced avalanche-clean 2-way split of Omega (fixes cap-frozen's 1-multiply split-hash aliasing!).
// Strictly operates on (a, b) indices inside Omega — zero test leakage!
mg_split_half :: #force_inline proc "contextless" (a, b: int) -> int {
	h := u64((a << 4) | b) + 0x9E37_79B9_7F4A_7C15
	h = (h ~ (h >> 30)) * 0xBF58_476D_1CE4_E5B9
	h = (h ~ (h >> 27)) * 0x94D0_49BB_1331_11EB
	return int((h ~ (h >> 31)) & 1)
}

// Exact packed byte cost per organ species (fair Occam Byte-MDL currency!).
mg_species_bytes :: #force_inline proc "contextless" (k: Mg_Kind) -> u8 {
	switch k {
	case .NONE:        return 0
	case .RANK1:       return 10 // cap-frozen CAP_FAC_PACK_B
	case .XOR_DYADIC:  return 16 // 16-entry signed i8 table
	case .CIRCULANT:   return 16 // 16-entry signed i8 table
	case .ULTRA_2ADIC: return 5  // 5 depth buckets (0..4) via ygg.depth_bin!
	}
	return 0
}

// Pure integer evaluation of one organ at (a, b).
mg_organ_eval :: #force_inline proc "contextless" (o: ^Mg_Organ, a, b: int) -> i32 {
	if !o.active { return 0 }
	switch o.kind {
	case .NONE:
		return 0
	case .RANK1:
		return cap.cap_factor_eval(&o.fac, a, b)
	case .XOR_DYADIC:
		return i32(o.lut[(a ~ b) & 15])
	case .CIRCULANT:
		return i32(o.lut[(a - b) & 15])
	case .ULTRA_2ADIC:
		d := mg_ygg_depth(a, b) // LIVE yggdrasil call!
		return i32(o.lut[d])
	}
	return 0
}

// Total prediction C(a, b) = sum_i G_i(a, b) + E(a, b).
mg_pred :: proc "contextless" (org: ^Mg_Organism, a, b: int) -> i32 {
	s := i32(cap.cap_e_get(&org.e, a, b))
	for i in 0..<MG_MAX_ORG {
		if org.organs[i].active {
			s += mg_organ_eval(&org.organs[i], a, b)
		}
	}
	return s
}

mg_snapshot_omega :: proc "contextless" (org: ^Mg_Organism, out: ^[MG_N][MG_N]i32) {
	for a in 0..<MG_N {
		for b in 0..<MG_N {
			if cap.cap_omega_has(&org.omega, a, b) {
				out[a][b] = mg_pred(org, a, b)
			} else {
				out[a][b] = 0
			}
		}
	}
}

mg_verify_omega :: proc "contextless" (org: ^Mg_Organism, snap: ^[MG_N][MG_N]i32) -> u32 {
	drifts: u32 = 0
	for a in 0..<MG_N {
		for b in 0..<MG_N {
			if cap.cap_omega_has(&org.omega, a, b) && mg_pred(org, a, b) != snap[a][b] {
				drifts += 1
			}
		}
	}
	org.conserve_checks += 1
	org.conserve_drifts += drifts
	return drifts
}

mg_packed_bytes :: proc "contextless" (org: ^Mg_Organism) -> u64 {
	b: u64 = 32 // 32 B Cap_Omega mask
	b += u64(org.e.count) * 3
	for i in 0..<MG_MAX_ORG {
		if org.organs[i].active {
			b += u64(org.organs[i].pack_b)
		}
	}
	return b
}

// Observe one lawful entry (a, b, target) strictly updating residual E on Omega.
mg_observe :: proc "contextless" (org: ^Mg_Organism, a, b: int, target: i32) {
	cap.cap_omega_set(&org.omega, a, b)
	err := target - mg_pred(org, a, b)
	if err != 0 {
		_ = cap.cap_e_add_checked(&org.e, a, b, crd.crd_clamp(err, -256, 256))
	}
}

// Exact conservation transform: absorb candidate organ into G and subtract from E on Omega!
mg_absorb_organ :: proc "contextless" (org: ^Mg_Organism, cand: ^Mg_Organ) -> bool {
	slot := -1
	for i in 0..<MG_MAX_ORG {
		if !org.organs[i].active { slot = i; break }
	}
	if slot < 0 { return false }

	snap: [MG_N][MG_N]i32
	mg_snapshot_omega(org, &snap)

	o := cand^
	o.active = true
	o.pack_b = mg_species_bytes(o.kind)
	o.born_seq = org.next_seq
	org.next_seq += 1
	org.organs[slot] = o

	for a in 0..<MG_N {
		for b in 0..<MG_N {
			if !cap.cap_omega_has(&org.omega, a, b) { continue }
			d := mg_organ_eval(&org.organs[slot], a, b)
			if d != 0 {
				if !cap.cap_e_add_checked(&org.e, a, b, -d) {
					// Roll back cleanly on overflow!
					org.organs[slot] = {}
					return false
				}
			}
		}
	}
	if mg_verify_omega(org, &snap) != 0 { return false }
	org.births += 1
	org.born_by_kind[u8(o.kind)] += 1
	org.active_by_kind[u8(o.kind)] += 1
	org.xor_spec_nz_sum += u32(o.spec_nz)
	if int(org.birth_order_len) < 4 {
		org.birth_order[org.birth_order_len] = u8(o.kind)
		org.birth_order_len += 1
	}
	return true
}

// Exact conservation transform: reverse obsolete organ losslessly back into E on Omega!
mg_reverse_organ :: proc "contextless" (org: ^Mg_Organism, slot: int) -> bool {
	if slot < 0 || slot >= MG_MAX_ORG || !org.organs[slot].active { return false }
	snap: [MG_N][MG_N]i32
	mg_snapshot_omega(org, &snap)

	old := org.organs[slot]
	for a in 0..<MG_N {
		for b in 0..<MG_N {
			if !cap.cap_omega_has(&org.omega, a, b) { continue }
			d := mg_organ_eval(&old, a, b)
			if d != 0 {
				_ = cap.cap_e_add_checked(&org.e, a, b, d)
			}
		}
	}
	org.organs[slot] = {}
	if mg_verify_omega(org, &snap) != 0 { return false }
	org.reversals += 1
	if org.active_by_kind[u8(old.kind)] > 0 { org.active_by_kind[u8(old.kind)] -= 1 }
	return true
}

// Trimmed integer mean (drops top & bottom outlier values when n >= 6 to stay immune to +/-9 spikes,
// while averaging bimodal compound sums like X(d) +/- R(a,b) -> X(d) instead of hijacking one mode!).
// Uses exact integer multiply/shift? No `/` allowed in src/*.odin -> exact reciprocal loop / subtraction!
mg_div_round_i64 :: #force_inline proc "contextless" (num, den: i64) -> i64 {
	if den <= 0 { return 0 }
	neg := num < 0
	an := -num if neg else num
	// Integer division rounded to nearest using pure subtraction (den <= 64, tiny bounded loop!).
	half := den >> 1
	an += half
	q: i64 = 0
	for an >= den {
		an -= den
		q += 1
	}
	return -q if neg else q
}

mg_trimmed_mean_i8 :: proc "contextless" (vals: []i16) -> i8 {
	n := len(vals)
	if n == 0 { return 0 }
	tmp: [64]i16
	cnt := min(n, 64)
	for i in 0..<cnt { tmp[i] = vals[i] }
	for i := 1; i < cnt; i += 1 {
		key := tmp[i]
		j := i - 1
		for j >= 0 && tmp[j] > key {
			tmp[j + 1] = tmp[j]
			j -= 1
		}
		tmp[j + 1] = key
	}
	// Trim extreme 12.5% (cnt >> 3) from each tail (immune to +/-9 exceptions without bimodal hijack!).
	trim := cnt >> 3
	if trim == 0 && cnt >= 5 { trim = 1 }
	lo := trim
	hi := cnt - trim
	if hi <= lo { lo = 0; hi = cnt }
	sum: i64 = 0
	for i in lo..<hi { sum += i64(tmp[i]) }
	m := mg_div_round_i64(sum, i64(hi - lo))
	return i8(crd.crd_clamp(i32(m), -12, 12))
}

// Propose the best candidate organ of a given species STRICTLY from residual E on split_filter!
// split_filter: -1 = full Omega (BLIND_OM), 0 = Omega_A (prequential!)
mg_propose_species :: proc "contextless" (org: ^Mg_Organism, kind: Mg_Kind, split_filter: int) -> (cand: Mg_Organ, ok: bool) {
	cand.kind = kind
	cand.pack_b = mg_species_bytes(kind)
	if org.e.count == 0 { return }

	switch kind {
	case .NONE:
		return
	case .RANK1:
		// Multi-regime sign-outer-product discovery on E (clean avalanche split!).
		res: [MG_N][MG_N]i16
		for i in 0..<int(org.e.count) {
			k := int(org.e.idx[i])
			res[k >> 4][k & 15] = org.e.val[i]
		}
		best_l2: i64 = 0
		for reg in 0..<4 {
			for seed_row in 0..<MG_N {
				vb_init: u16 = 0
				has_any := false
				for b in 0..<MG_N {
					if !cap.cap_omega_has(&org.omega, seed_row, b) { continue }
					if split_filter >= 0 && mg_split_half(seed_row, b) != split_filter { continue }
					ev := res[seed_row][b]
					if reg == 1 && (ev == 0 || ev > 3 || ev < -3) { continue }
					if reg == 2 && (ev == 0 || ev > 6 || ev < -6) { continue }
					if reg == 3 && ev == 0 { continue } // full-range sign vote (handles +/-11 compound sums!)
					if ev != 0 { has_any = true }
					if ev >= 0 { vb_init |= u16(1) << uint(b) }
				}
				if !has_any { continue }
				ub: u16 = 0
				vb := vb_init
				for _ in 0..<5 {
					nub: u16 = 0
					for a in 0..<MG_N {
						dot: i64 = 0
						for b in 0..<MG_N {
							if !cap.cap_omega_has(&org.omega, a, b) { continue }
							if split_filter >= 0 && mg_split_half(a, b) != split_filter { continue }
							ev := i32(res[a][b])
							w: i64 = 0
							if reg == 0 { w = i64(crd.crd_clamp(ev, -4, 4)) }
							else if reg == 1 { if ev != 0 && ev >= -3 && ev <= 3 { w = 1 if ev > 0 else -1 } }
							else if reg == 2 { if ev != 0 && ev >= -6 && ev <= 6 { w = 1 if ev > 0 else -1 } }
							else { w = i64(crd.crd_clamp(ev, -8, 8)) }
							dot += w * (1 if (vb & (u16(1) << uint(b))) != 0 else -1)
						}
						if dot >= 0 { nub |= u16(1) << uint(a) }
					}
					ub = nub
					nvb: u16 = 0
					for b in 0..<MG_N {
						dot: i64 = 0
						for a in 0..<MG_N {
							if !cap.cap_omega_has(&org.omega, a, b) { continue }
							if split_filter >= 0 && mg_split_half(a, b) != split_filter { continue }
							ev := i32(res[a][b])
							w: i64 = 0
							if reg == 0 { w = i64(crd.crd_clamp(ev, -4, 4)) }
							else if reg == 1 { if ev != 0 && ev >= -3 && ev <= 3 { w = 1 if ev > 0 else -1 } }
							else if reg == 2 { if ev != 0 && ev >= -6 && ev <= 6 { w = 1 if ev > 0 else -1 } }
							else { w = i64(crd.crd_clamp(ev, -8, 8)) }
							dot += w * (1 if (ub & (u16(1) << uint(a))) != 0 else -1)
						}
						if dot >= 0 { nvb |= u16(1) << uint(b) }
					}
					vb = nvb
				}
				for sc in i16(1)..=6 {
					f := cap.Cap_Factor{u_bits = ub, v_bits = vb, u_mask = 0xFFFF, v_mask = 0xFFFF, scale = sc}
					// Score by robust Huber/trimmed L2 drop (use |e| <= 12 on regime 3 for compound sums!).
					clip_thr: i64 = 12 if reg == 3 else 7
					drop: i64 = 0
					for a in 0..<MG_N {
						for b in 0..<MG_N {
							if !cap.cap_omega_has(&org.omega, a, b) { continue }
							if split_filter >= 0 && mg_split_half(a, b) != split_filter { continue }
							ev := i64(res[a][b])
							if ev > clip_thr || ev < -clip_thr { continue }
							fv := i64(cap.cap_factor_eval(&f, a, b))
							drop += ev * ev - (ev - fv) * (ev - fv)
						}
					}
					if drop > best_l2 {
						best_l2 = drop
						cand.fac = f
						ok = true
					}
				}
			}
		}
		return

	case .XOR_DYADIC:
		vals: [16][64]i16
		cnts: [16]int
		for a in 0..<MG_N {
			for b in 0..<MG_N {
				if !cap.cap_omega_has(&org.omega, a, b) { continue }
				if split_filter >= 0 && mg_split_half(a, b) != split_filter { continue }
				bi := (a ~ b) & 15
				if cnts[bi] < 64 {
					vals[bi][cnts[bi]] = cap.cap_e_get(&org.e, a, b)
					cnts[bi] += 1
				}
			}
		}
		nz := 0
		spec: [16]i64
		for bi in 0..<16 {
			if cnts[bi] >= 2 {
				cand.lut[bi] = mg_trimmed_mean_i8(vals[bi][:cnts[bi]])
				if cand.lut[bi] != 0 { nz += 1 }
			}
			spec[bi] = i64(cand.lut[bi])
		}
		// Compute exact Walsh-Hadamard spectrum using LIVE walshveil/src.fwht_column!
		wv.fwht_column(spec[:])
		snz: u8 = 0
		for v in spec { if v != 0 { snz += 1 } }
		cand.spec_nz = snz
		ok = (nz > 0)
		return

	case .CIRCULANT:
		vals: [16][64]i16
		cnts: [16]int
		for a in 0..<MG_N {
			for b in 0..<MG_N {
				if !cap.cap_omega_has(&org.omega, a, b) { continue }
				if split_filter >= 0 && mg_split_half(a, b) != split_filter { continue }
				bi := (a - b) & 15
				if cnts[bi] < 64 {
					vals[bi][cnts[bi]] = cap.cap_e_get(&org.e, a, b)
					cnts[bi] += 1
				}
			}
		}
		nz := 0
		for bi in 0..<16 {
			if cnts[bi] >= 2 {
				cand.lut[bi] = mg_trimmed_mean_i8(vals[bi][:cnts[bi]])
				if cand.lut[bi] != 0 { nz += 1 }
			}
		}
		ok = (nz > 0)
		return

	case .ULTRA_2ADIC:
		vals: [5][64]i16
		cnts: [5]int
		for a in 0..<MG_N {
			for b in 0..<MG_N {
				if !cap.cap_omega_has(&org.omega, a, b) { continue }
				if split_filter >= 0 && mg_split_half(a, b) != split_filter { continue }
				d := mg_ygg_depth(a, b) // LIVE yggdrasil call!
				if cnts[d] < 64 {
					vals[d][cnts[d]] = cap.cap_e_get(&org.e, a, b)
					cnts[d] += 1
				}
			}
		}
		nz := 0
		for d in 0..<5 {
			if cnts[d] >= 2 {
				cand.lut[d] = mg_trimmed_mean_i8(vals[d][:cnts[d]])
				if cand.lut[d] != 0 { nz += 1 }
			}
		}
		ok = (nz > 0)
		return
	}
	return
}

// Exact prefix-free signed integer code length in bits (Elias-gamma + sign, zero float, zero div!).
//   0 -> 1 bit; nonzero v -> 2 + 2*floor(log2(|v|)) + 8 (sparse index overhead when nonzero? No — keep pure
//   value entropy + 4-bit sparse bonus so peeling ANY layer of a compound sum lowers code length immediately!).
mg_code_bits :: #force_inline proc "contextless" (v: i64) -> i64 {
	if v == 0 { return 1 }
	av := u64(-v) if v < 0 else u64(v)
	lg := i64(63 - bits.count_leading_zeros(av))
	return 6 + (lg << 1)
}

// Universal prequential Bit-MDL score of a candidate organ on score_split (-1=full Omega, 1=disjoint Omega_B)!
// Exact same currency across ALL 4 organ species — zero favoritism, zero world labels!
mg_score_mdl :: proc "contextless" (org: ^Mg_Organism, cand: ^Mg_Organ, score_split: int) -> (mdl_gain: i64, l1_drop: i64) {
	bits_before: i64 = 0
	bits_after: i64 = 0
	l1_before: i64 = 0
	l1_after: i64 = 0
	tmp := cand^
	tmp.active = true
	for a in 0..<MG_N {
		for b in 0..<MG_N {
			if !cap.cap_omega_has(&org.omega, a, b) { continue }
			if score_split >= 0 && mg_split_half(a, b) != score_split { continue }
			ev := i64(cap.cap_e_get(&org.e, a, b))
			fv := i64(mg_organ_eval(&tmp, a, b))
			ev2 := ev - fv
			bits_before += mg_code_bits(ev)
			bits_after += mg_code_bits(ev2)
			l1_before += mg_abs_i64(ev)
			l1_after += mg_abs_i64(ev2)
		}
	}
	l1_drop = l1_before - l1_after
	// Charge full 8*pack_b bits on full Omega, or half (4*pack_b bits) on half-split Omega_B!
	cost_bits := (i64(cand.pack_b) << 3) if score_split < 0 else (i64(cand.pack_b) << 2)
	mdl_gain = (bits_before - bits_after) - cost_bits
	return
}

// Also check whether backfitting strictly improves over keeping `old` (prevents churn!).
mg_backfit_pass :: proc "contextless" (org: ^Mg_Organism, allowed: []Mg_Kind, use_split: bool) {
	fit_split := 0 if use_split else -1
	score_split := 1 if use_split else -1
	for slot in 0..<MG_MAX_ORG {
		if !org.organs[slot].active { continue }
		old := org.organs[slot]
		if !mg_reverse_organ(org, slot) { continue }
		old_gain, _ := mg_score_mdl(org, &old, score_split)

		best_gain := old_gain
		best_cand: Mg_Organ
		found := false
		for kind in allowed {
			cand, ok := mg_propose_species(org, kind, fit_split)
			if !ok { continue }
			gain, l1_drop := mg_score_mdl(org, &cand, score_split)
			min_l1: i64 = 24 if use_split else 1
			// Require STRICT improvement (+8 bits) over old organ to replace it!
			if gain > best_gain + 8 && l1_drop >= min_l1 {
				best_gain = gain
				best_cand = cand
				found = true
			}
		}
		if found {
			_ = mg_absorb_organ(org, &best_cand)
		} else {
			_ = mg_absorb_organ(org, &old)
			// Don't double-count an unchanged keep as a birth+reversal churn event.
			if org.births > 0 { org.births -= 1 }
			if org.reversals > 0 { org.reversals -= 1 }
			if org.born_by_kind[u8(old.kind)] > 0 { org.born_by_kind[u8(old.kind)] -= 1 }
			if org.xor_spec_nz_sum >= u32(old.spec_nz) { org.xor_spec_nz_sum -= u32(old.spec_nz) }
			if org.birth_order_len > 0 { org.birth_order_len -= 1 }
		}
	}
}

// Re-audit active organs against current Omega (handles unannounced W6 metamorphosis!).
// If removing an organ strictly decreases L1 on Omega AND reduces sparse residual error, reverse it!
mg_audit_reversals :: proc "contextless" (org: ^Mg_Organism) {
	for slot in 0..<MG_MAX_ORG {
		if !org.organs[slot].active { continue }
		o := org.organs[slot]
		l1_with: i64 = 0
		l1_without: i64 = 0
		for a in 0..<MG_N {
			for b in 0..<MG_N {
				if !cap.cap_omega_has(&org.omega, a, b) { continue }
				ev := i64(cap.cap_e_get(&org.e, a, b))
				fv := i64(mg_organ_eval(&o, a, b))
				l1_with += mg_abs_i64(ev)
				l1_without += mg_abs_i64(ev + fv)
			}
		}
		// Reverse iff the organ now actively HURTS residual L1 on Omega!
		if l1_without + 12 < l1_with {
			_ = mg_reverse_organ(org, slot)
		}
	}
}
