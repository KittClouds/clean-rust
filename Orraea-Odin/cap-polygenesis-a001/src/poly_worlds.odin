package cap_polygenesis

// ============================================================================
// CAP-POLYGENESIS-a001 · Immutable Expanded World Generator & Shared Fixtures
//
// Preserves original S1..S6 CAP reference populations bit-for-bit AND expands
// across N in {16, 32, 64, 128}, ranks 1..8, all support geometries, 10..90%
// observability, 4 corruption ecologies, 4 temporal behaviors, irregular
// scales, plus ALL 11 difficult populations (Section 4)!
//
// Strictly bit-exact with `oracles/world_gen.py` (verified in Preflight Gate 1).
// ZERO scenario IDs or ground truth ever passed to the learner!
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"

Habitat_Kind :: enum u8 {
	// Original 6 exact CAP reference populations (N=16)
	H00_S1_SHARED_LAW_EXC    = 0,
	H01_S2_PURE_NOISE_REFUSE = 1,
	H02_S3_OVERLAPPING_RANK3 = 2,
	H03_S4_MIGRATING_EXC     = 3,
	H04_S5_FACTOR_CHANGE_REV = 4,
	H05_S6_RECURRING_WAKE    = 5,
	// Expanded dimension & rank populations (N=32, 64, 128; ranks 1..8)
	H06_N32_RANK4_MIXED      = 6,
	H07_N64_RANK6_LOCAL_GLOB = 7,
	H08_N128_RANK4_SPARSE25  = 8,
	H09_LOW_OBS_10PCT        = 9,
	H10_HIGH_OBS_90PCT       = 10,
	// Corruption ecologies & temporal transitions
	H11_CLUSTERED_CORRUPT    = 11,
	H12_ADVERSARIAL_CORRUPT  = 12,
	H13_GRADUAL_DRIFT        = 13,
	H14_IRREGULAR_SCALES     = 14,
	H15_NONCONTIG_SUPPORT    = 15,
	// Dedicated 11 Difficult Populations (Section 4)
	H16_EQUAL_STRENGTH_COMP  = 16,
	H17_STRONGLY_CORRELATED  = 17,
	H18_WEAK_LOCAL_UNDER_DOM = 18,
	H19_OPPOSING_CANCEL      = 19, // Cooperative pair beats greedy!
	H20_MULTI_VALID_AMBIG    = 20, // Multiple valid decompositions / equivalence class
	H21_MISSING_ROWS_COLS    = 21,
	H22_NONRANDOM_MASK       = 22,
	H23_STRUCTURED_NOISE     = 23, // Law-like structured noise
	H24_OVER_CAPACITY_SLOTS  = 24, // More laws (8) than budget slots (4)
	H25_EXTENDED_ABSENCE_REC = 25, // Recurrence after 2 intervening regimes
	H26_UNIDENTIFIABLE_EQUIV = 26, // Unidentifiable equivalence class
}

NUM_HABITATS :: 27

HABITAT_NAMES := [NUM_HABITATS]string{
	"H00_S1_Shared_Law_Exc",
	"H01_S2_Pure_Noise_Refuse",
	"H02_S3_Overlapping_Rank3",
	"H03_S4_Migrating_Exc",
	"H04_S5_Factor_Change_Rev",
	"H05_S6_Recurring_Wake",
	"H06_N32_Rank4_Mixed",
	"H07_N64_Rank6_Local_Glob",
	"H08_N128_Rank4_Sparse25",
	"H09_Low_Obs_10pct",
	"H10_High_Obs_90pct",
	"H11_Clustered_Corrupt",
	"H12_Adversarial_Corrupt",
	"H13_Gradual_Drift",
	"H14_Irregular_Scales",
	"H15_Noncontig_Support",
	"H16_Equal_Strength_Comp",
	"H17_Strongly_Correlated",
	"H18_Weak_Local_Under_Dom",
	"H19_Opposing_Cancel_Coop",
	"H20_Multi_Valid_Ambig",
	"H21_Missing_Rows_Cols",
	"H22_Nonrandom_Mask",
	"H23_Structured_Noise",
	"H24_Over_Capacity_Slots",
	"H25_Extended_Absence_Rec",
	"H26_Unidentifiable_Equiv",
}

// Ground-truth planted factor record (Evaluator ONLY — NEVER passed to learner!)
Planted_Factor :: struct {
	u_mask: Mask128,
	u_bits: Mask128,
	v_mask: Mask128,
	v_bits: Mask128,
	scale:  i32,
}

// Immutable World Fixture shared identically across ALL arms & Python oracle!
Poly_World :: struct {
	habitat:         Habitat_Kind,
	seed:            u64,
	n_dim:           u16,
	n_phases:        u8,
	planted_rank:    u8,
	is_noise_only:   bool,
	is_ambiguous:    bool,
	world_digest:    u64,
	// Up to 3 phases (C_p1, C_p2, C_p3) — Evaluator ONLY!
	c_p:             [3][POLY_MAX_N][POLY_MAX_N]i32,
	is_exc:          [2][POLY_MAX_N][POLY_MAX_N]bool,
	is_test:         [POLY_MAX_N][POLY_MAX_N]bool,
	// Planted ground-truth factors for canonical recovery & ambiguity auditing (Evaluator ONLY!)
	planted:         [8]Planted_Factor,
	// Immutable pre-shuffled observation stream per phase (identical across all arms!)
	obs_len:         u32,
	obs_order:       [3][POLY_MAX_E]u16, // packed (a << 7) | b
}

@(private)
w_rand_sign :: #force_inline proc "contextless" (rng: ^u64) -> i32 {
	return 1 if (poly_sm64(rng) & 1) == 0 else -1
}

@(private)
w_rand_range :: #force_inline proc "contextless" (rng: ^u64, bound: int) -> int {
	if bound <= 1 { return 0 }
	// Bitmask rejection (zero hardware division, bit-exact with Python!)
	m := 1
	for m < bound { m <<= 1 }
	mask := u64(m - 1)
	for {
		r := int(poly_sm64(rng) & mask)
		if r < bound { return r }
	}
}

@(private)
w_add_factor :: proc "contextless" (
	mat: ^[POLY_MAX_N][POLY_MAX_N]i32,
	n: int,
	pf: Planted_Factor,
) {
	for a in 0 ..< n {
		if !mask_get(pf.u_mask, a) { continue }
		ua: i32 = 1 if mask_get(pf.u_bits, a) else -1
		for b in 0 ..< n {
			if !mask_get(pf.v_mask, b) { continue }
			vb: i32 = 1 if mask_get(pf.v_bits, b) else -1
			mat[a][b] += pf.scale * ua * vb
		}
	}
}

@(private)
w_make_rand_factor :: proc "contextless" (
	rng: ^u64,
	n: int,
	um, vm: Mask128,
	scale: i32,
) -> (pf: Planted_Factor) {
	pf.u_mask = um
	pf.v_mask = vm
	pf.scale = scale
	for i in 0 ..< n {
		if w_rand_sign(rng) > 0 { mask_set(&pf.u_bits, i) }
		if w_rand_sign(rng) > 0 { mask_set(&pf.v_bits, i) }
	}
	return pf
}

@(private)
w_place_exc :: proc "contextless" (
	mat: ^[POLY_MAX_N][POLY_MAX_N]i32,
	emask: ^[POLY_MAX_N][POLY_MAX_N]bool,
	n: int,
	rng: ^u64,
	count: int,
	mag: i32,
) {
	placed := 0
	for placed < count {
		a := w_rand_range(rng, n)
		b := w_rand_range(rng, n)
		if emask[a][b] { continue }
		emask[a][b] = true
		mat[a][b] += mag * w_rand_sign(rng)
		placed += 1
	}
}

@(private)
w_mask_range :: proc "contextless" (lo, hi: int) -> (m: Mask128) {
	for i in lo ..< hi { mask_set(&m, i) }
	return m
}

@(private)
w_mask_stride :: proc "contextless" (n, phase, step: int) -> (m: Mask128) {
	for i := phase; i < n; i += step { mask_set(&m, i) }
	return m
}

// Generate an immutable world & its exact per-phase observation stream order!
// Identical bit-for-bit to `oracles/world_gen.py:build_world(hab, seed)`.
poly_build_world :: proc "contextless" (w: ^Poly_World, hab: Habitat_Kind, seed: u64) {
	w^ = {}
	w.habitat = hab
	w.seed = seed
	rng := seed
	n := 16
	w.n_phases = 1
	test_thresh: u64 = 64 // default 25% held-out (out of 256)

	switch hab {
	case .H06_N32_RANK4_MIXED:      n = 32
	case .H07_N64_RANK6_LOCAL_GLOB: n = 64
	case .H08_N128_RANK4_SPARSE25:  n = 128; test_thresh = 192 // 75% held-out -> 25% observed
	case .H09_LOW_OBS_10PCT:        n = 32;  test_thresh = 230 // ~90% held-out -> ~10% observed
	case .H10_HIGH_OBS_90PCT:       n = 32;  test_thresh = 26  // ~10% held-out -> ~90% observed
	case .H15_NONCONTIG_SUPPORT:    n = 32
	case .H18_WEAK_LOCAL_UNDER_DOM: n = 32
	case .H24_OVER_CAPACITY_SLOTS:  n = 32
	case .H00_S1_SHARED_LAW_EXC, .H01_S2_PURE_NOISE_REFUSE, .H02_S3_OVERLAPPING_RANK3,
	     .H03_S4_MIGRATING_EXC, .H04_S5_FACTOR_CHANGE_REV, .H05_S6_RECURRING_WAKE,
	     .H11_CLUSTERED_CORRUPT, .H12_ADVERSARIAL_CORRUPT, .H13_GRADUAL_DRIFT,
	     .H14_IRREGULAR_SCALES, .H16_EQUAL_STRENGTH_COMP, .H17_STRONGLY_CORRELATED,
	     .H19_OPPOSING_CANCEL, .H20_MULTI_VALID_AMBIG, .H21_MISSING_ROWS_COLS,
	     .H22_NONRANDOM_MASK, .H23_STRUCTURED_NOISE, .H25_EXTENDED_ABSENCE_REC,
	     .H26_UNIDENTIFIABLE_EQUIV:
		n = 16
	}
	w.n_dim = u16(n)
	full := mask_full(n)

	switch hab {
	case .H00_S1_SHARED_LAW_EXC:
		// Exact bit-for-bit match to cap-frozen S1!
		u0, v0, u1, v1, u2, v2: [16]i32
		for i in 0 ..< 16 {
			u0[i] = w_rand_sign(&rng); v0[i] = w_rand_sign(&rng)
			u1[i] = w_rand_sign(&rng); v1[i] = w_rand_sign(&rng)
			u2[i] = w_rand_sign(&rng); v2[i] = w_rand_sign(&rng)
		}
		_ = u2; _ = v2
		w.planted_rank = 2
		w.planted[0] = Planted_Factor{u_mask = full, v_mask = full, scale = 4}
		w.planted[1] = Planted_Factor{u_mask = full, v_mask = full, scale = 1}
		for i in 0 ..< 16 {
			if u0[i] > 0 { mask_set(&w.planted[0].u_bits, i) }
			if v0[i] > 0 { mask_set(&w.planted[0].v_bits, i) }
			if u1[i] > 0 { mask_set(&w.planted[1].u_bits, i) }
			if v1[i] > 0 { mask_set(&w.planted[1].v_bits, i) }
		}
		w_add_factor(&w.c_p[0], 16, w.planted[0])
		w_add_factor(&w.c_p[0], 16, w.planted[1])
		w_place_exc(&w.c_p[0], &w.is_exc[0], 16, &rng, 8, 9)
		for a in 0 ..< 16 {
			for b in 0 ..< 16 {
				if !w.is_exc[0][a][b] && (poly_sm64(&rng) & 3) == 0 { w.is_test[a][b] = true }
			}
		}

	case .H01_S2_PURE_NOISE_REFUSE:
		w.is_noise_only = true
		for _ in 0 ..< 16 { for _ in 0 ..< 6 { _ = w_rand_sign(&rng) } } // match S1..S6 RNG alignment
		for a in 0 ..< 16 {
			for b in 0 ..< 16 {
				w.c_p[0][a][b] = i32(w_rand_range(&rng, 9)) - 4
				if (poly_sm64(&rng) & 3) == 0 { w.is_test[a][b] = true }
			}
		}

	case .H02_S3_OVERLAPPING_RANK3:
		// Exact cap-frozen S3: full(2) + full(1) + local [0..7]x[4..11](3) + 6 exc
		u0, v0, u1, v1, u2, v2: [16]i32
		for i in 0 ..< 16 {
			u0[i] = w_rand_sign(&rng); v0[i] = w_rand_sign(&rng)
			u1[i] = w_rand_sign(&rng); v1[i] = w_rand_sign(&rng)
			u2[i] = w_rand_sign(&rng); v2[i] = w_rand_sign(&rng)
		}
		w.planted_rank = 3
		w.planted[0] = Planted_Factor{u_mask = full, v_mask = full, scale = 2}
		w.planted[1] = Planted_Factor{u_mask = full, v_mask = full, scale = 1}
		w.planted[2] = Planted_Factor{u_mask = w_mask_range(0, 8), v_mask = w_mask_range(4, 12), scale = 3}
		for i in 0 ..< 16 {
			if u0[i] > 0 { mask_set(&w.planted[0].u_bits, i) }
			if v0[i] > 0 { mask_set(&w.planted[0].v_bits, i) }
			if u1[i] > 0 { mask_set(&w.planted[1].u_bits, i) }
			if v1[i] > 0 { mask_set(&w.planted[1].v_bits, i) }
			if u2[i] > 0 { mask_set(&w.planted[2].u_bits, i) }
			if v2[i] > 0 { mask_set(&w.planted[2].v_bits, i) }
		}
		for r in 0 ..< 3 { w_add_factor(&w.c_p[0], 16, w.planted[r]) }
		w_place_exc(&w.c_p[0], &w.is_exc[0], 16, &rng, 6, 9)
		for a in 0 ..< 16 {
			for b in 0 ..< 16 {
				if !w.is_exc[0][a][b] && (poly_sm64(&rng) & 3) == 0 { w.is_test[a][b] = true }
			}
		}

	case .H03_S4_MIGRATING_EXC:
		w.n_phases = 2; w.planted_rank = 2
		u0, v0, u1, v1: [16]i32
		for i in 0 ..< 16 {
			u0[i] = w_rand_sign(&rng); v0[i] = w_rand_sign(&rng)
			u1[i] = w_rand_sign(&rng); v1[i] = w_rand_sign(&rng)
			_ = w_rand_sign(&rng); _ = w_rand_sign(&rng)
		}
		w.planted[0] = Planted_Factor{u_mask = full, v_mask = full, scale = 4}
		w.planted[1] = Planted_Factor{u_mask = full, v_mask = full, scale = 1}
		for i in 0 ..< 16 {
			if u0[i] > 0 { mask_set(&w.planted[0].u_bits, i) }
			if v0[i] > 0 { mask_set(&w.planted[0].v_bits, i) }
			if u1[i] > 0 { mask_set(&w.planted[1].u_bits, i) }
			if v1[i] > 0 { mask_set(&w.planted[1].v_bits, i) }
		}
		w_add_factor(&w.c_p[0], 16, w.planted[0]); w_add_factor(&w.c_p[0], 16, w.planted[1])
		w_add_factor(&w.c_p[1], 16, w.planted[0]); w_add_factor(&w.c_p[1], 16, w.planted[1])
		w_place_exc(&w.c_p[0], &w.is_exc[0], 16, &rng, 8, 9)
		w_place_exc(&w.c_p[1], &w.is_exc[1], 16, &rng, 8, 9)
		for a in 0 ..< 16 {
			for b in 0 ..< 16 {
				if !w.is_exc[0][a][b] && !w.is_exc[1][a][b] && (poly_sm64(&rng) & 3) == 0 { w.is_test[a][b] = true }
			}
		}

	case .H04_S5_FACTOR_CHANGE_REV:
		w.n_phases = 2; w.planted_rank = 2
		u0, v0, u1, v1, u2, v2: [16]i32
		for i in 0 ..< 16 {
			u0[i] = w_rand_sign(&rng); v0[i] = w_rand_sign(&rng)
			u1[i] = w_rand_sign(&rng); v1[i] = w_rand_sign(&rng)
			u2[i] = w_rand_sign(&rng); v2[i] = w_rand_sign(&rng)
		}
		w.planted[0] = Planted_Factor{u_mask = full, v_mask = full, scale = 4}
		w.planted[1] = Planted_Factor{u_mask = full, v_mask = full, scale = 2}
		f2 := Planted_Factor{u_mask = full, v_mask = full, scale = 2}
		for i in 0 ..< 16 {
			if u0[i] > 0 { mask_set(&w.planted[0].u_bits, i) }
			if v0[i] > 0 { mask_set(&w.planted[0].v_bits, i) }
			if u1[i] > 0 { mask_set(&w.planted[1].u_bits, i) }
			if v1[i] > 0 { mask_set(&w.planted[1].v_bits, i) }
			if u2[i] > 0 { mask_set(&f2.u_bits, i) }
			if v2[i] > 0 { mask_set(&f2.v_bits, i) }
		}
		w_add_factor(&w.c_p[0], 16, w.planted[0]); w_add_factor(&w.c_p[0], 16, w.planted[1])
		w_add_factor(&w.c_p[1], 16, w.planted[0]); w_add_factor(&w.c_p[1], 16, f2)
		for a in 0 ..< 16 { for b in 0 ..< 16 { if (poly_sm64(&rng) & 3) == 0 { w.is_test[a][b] = true } } }

	case .H05_S6_RECURRING_WAKE:
		w.n_phases = 3; w.planted_rank = 2
		u0, v0, u1, v1, u2, v2: [16]i32
		for i in 0 ..< 16 {
			u0[i] = w_rand_sign(&rng); v0[i] = w_rand_sign(&rng)
			u1[i] = w_rand_sign(&rng); v1[i] = w_rand_sign(&rng)
			u2[i] = w_rand_sign(&rng); v2[i] = w_rand_sign(&rng)
		}
		w.planted[0] = Planted_Factor{u_mask = full, v_mask = full, scale = 4}
		w.planted[1] = Planted_Factor{u_mask = full, v_mask = full, scale = 2}
		f2a := Planted_Factor{u_mask = full, v_mask = full, scale = 4}
		f2b := Planted_Factor{u_mask = full, v_mask = full, scale = 2}
		for i in 0 ..< 16 {
			if u0[i] > 0 { mask_set(&w.planted[0].u_bits, i); mask_set(&f2b.u_bits, i) }
			if v0[i] > 0 { mask_set(&w.planted[0].v_bits, i) }
			if u1[i] > 0 { mask_set(&w.planted[1].u_bits, i) }
			if v1[i] > 0 { mask_set(&w.planted[1].v_bits, i); mask_set(&f2b.v_bits, i) }
			if u2[i] > 0 { mask_set(&f2a.u_bits, i) }
			if v2[i] > 0 { mask_set(&f2a.v_bits, i) }
		}
		w_add_factor(&w.c_p[0], 16, w.planted[0]); w_add_factor(&w.c_p[0], 16, w.planted[1])
		w_add_factor(&w.c_p[1], 16, f2a);          w_add_factor(&w.c_p[1], 16, f2b)
		w_add_factor(&w.c_p[2], 16, w.planted[0]); w_add_factor(&w.c_p[2], 16, w.planted[1])
		for a in 0 ..< 16 { for b in 0 ..< 16 { if (poly_sm64(&rng) & 3) == 0 { w.is_test[a][b] = true } } }

	case .H06_N32_RANK4_MIXED:
		w.planted_rank = 4
		w.planted[0] = w_make_rand_factor(&rng, n, full, full, 6)
		w.planted[1] = w_make_rand_factor(&rng, n, full, full, 3)
		w.planted[2] = w_make_rand_factor(&rng, n, w_mask_range(0, 16), w_mask_range(0, 16), 4)
		w.planted[3] = w_make_rand_factor(&rng, n, w_mask_range(16, 32), w_mask_range(16, 32), 2)
		for r in 0 ..< 4 { w_add_factor(&w.c_p[0], n, w.planted[r]) }
		w_place_exc(&w.c_p[0], &w.is_exc[0], n, &rng, 16, 15)

	case .H07_N64_RANK6_LOCAL_GLOB:
		w.planted_rank = 6
		w.planted[0] = w_make_rand_factor(&rng, n, full, full, 8)
		w.planted[1] = w_make_rand_factor(&rng, n, full, full, 4)
		w.planted[2] = w_make_rand_factor(&rng, n, w_mask_range(0, 32), w_mask_range(0, 32), 5)
		w.planted[3] = w_make_rand_factor(&rng, n, w_mask_range(32, 64), w_mask_range(32, 64), 3)
		w.planted[4] = w_make_rand_factor(&rng, n, w_mask_range(8, 24), w_mask_range(40, 56), 4)
		w.planted[5] = w_make_rand_factor(&rng, n, w_mask_range(40, 56), w_mask_range(8, 24), 2)
		for r in 0 ..< 6 { w_add_factor(&w.c_p[0], n, w.planted[r]) }
		w_place_exc(&w.c_p[0], &w.is_exc[0], n, &rng, 32, 20)

	case .H08_N128_RANK4_SPARSE25:
		w.planted_rank = 4
		w.planted[0] = w_make_rand_factor(&rng, n, full, full, 6)
		w.planted[1] = w_make_rand_factor(&rng, n, full, full, 3)
		w.planted[2] = w_make_rand_factor(&rng, n, w_mask_range(0, 64), w_mask_range(0, 64), 4)
		w.planted[3] = w_make_rand_factor(&rng, n, w_mask_range(64, 128), w_mask_range(64, 128), 2)
		for r in 0 ..< 4 { w_add_factor(&w.c_p[0], n, w.planted[r]) }
		w_place_exc(&w.c_p[0], &w.is_exc[0], n, &rng, 48, 18)

	case .H09_LOW_OBS_10PCT, .H10_HIGH_OBS_90PCT:
		w.planted_rank = 2
		w.planted[0] = w_make_rand_factor(&rng, n, full, full, 5)
		w.planted[1] = w_make_rand_factor(&rng, n, full, full, 2)
		w_add_factor(&w.c_p[0], n, w.planted[0])
		w_add_factor(&w.c_p[0], n, w.planted[1])
		w_place_exc(&w.c_p[0], &w.is_exc[0], n, &rng, 10, 12)

	case .H11_CLUSTERED_CORRUPT:
		w.planted_rank = 2
		w.planted[0] = w_make_rand_factor(&rng, n, full, full, 4)
		w.planted[1] = w_make_rand_factor(&rng, n, full, full, 2)
		w_add_factor(&w.c_p[0], n, w.planted[0]); w_add_factor(&w.c_p[0], n, w.planted[1])
		// Clustered 3x3 corruption block
		r0 := w_rand_range(&rng, 12); c0 := w_rand_range(&rng, 12)
		for a in r0 ..< r0 + 3 {
			for b in c0 ..< c0 + 3 {
				w.is_exc[0][a][b] = true
				w.c_p[0][a][b] += 11 * w_rand_sign(&rng)
			}
		}

	case .H12_ADVERSARIAL_CORRUPT:
		w.planted_rank = 2
		w.planted[0] = w_make_rand_factor(&rng, n, full, full, 4)
		w.planted[1] = w_make_rand_factor(&rng, n, full, full, 2)
		w_add_factor(&w.c_p[0], n, w.planted[0]); w_add_factor(&w.c_p[0], n, w.planted[1])
		// Adversarial sign-inverting corruption on 12 cells (flips sign of dominant factor!)
		for _ in 0 ..< 12 {
			a := w_rand_range(&rng, 16); b := w_rand_range(&rng, 16)
			if !w.is_exc[0][a][b] {
				w.is_exc[0][a][b] = true
				w.c_p[0][a][b] = -2 * w.c_p[0][a][b]
			}
		}

	case .H13_GRADUAL_DRIFT:
		w.n_phases = 3; w.planted_rank = 2
		w.planted[0] = w_make_rand_factor(&rng, n, full, full, 4)
		w.planted[1] = w_make_rand_factor(&rng, n, full, full, 3)
		f_mid := w.planted[1]
		// Flip 4 entries of u in Phase 2, and 4 more in Phase 3 (gradual drift!)
		for i in 0 ..< 4 { mask_flip(&f_mid.u_bits, i) }
		f_end := f_mid
		for i in 4 ..< 8 { mask_flip(&f_end.u_bits, i) }
		w_add_factor(&w.c_p[0], n, w.planted[0]); w_add_factor(&w.c_p[0], n, w.planted[1])
		w_add_factor(&w.c_p[1], n, w.planted[0]); w_add_factor(&w.c_p[1], n, f_mid)
		w_add_factor(&w.c_p[2], n, w.planted[0]); w_add_factor(&w.c_p[2], n, f_end)

	case .H14_IRREGULAR_SCALES:
		// Large irregular scales (testing beyond small 1..6 range & ±256 audit!)
		w.planted_rank = 3
		w.planted[0] = w_make_rand_factor(&rng, n, full, full, 37)
		w.planted[1] = w_make_rand_factor(&rng, n, full, full, 13)
		w.planted[2] = w_make_rand_factor(&rng, n, w_mask_range(0, 10), w_mask_range(6, 16), 7)
		for r in 0 ..< 3 { w_add_factor(&w.c_p[0], n, w.planted[r]) }
		w_place_exc(&w.c_p[0], &w.is_exc[0], n, &rng, 6, 95)

	case .H15_NONCONTIG_SUPPORT:
		// Noncontiguous checkerboard/strided supports (defeats contiguous-block assumptions!)
		w.planted_rank = 2
		w.planted[0] = w_make_rand_factor(&rng, n, w_mask_stride(n, 0, 2), w_mask_stride(n, 0, 2), 5)
		w.planted[1] = w_make_rand_factor(&rng, n, w_mask_stride(n, 1, 2), w_mask_stride(n, 1, 2), 4)
		w_add_factor(&w.c_p[0], n, w.planted[0]); w_add_factor(&w.c_p[0], n, w.planted[1])
		w_place_exc(&w.c_p[0], &w.is_exc[0], n, &rng, 10, 14)

	case .H16_EQUAL_STRENGTH_COMP:
		// Equal-strength competing factors (3*u0*v0 + 3*u1*v1) — ties greedy rank-1!
		w.planted_rank = 2
		w.planted[0] = w_make_rand_factor(&rng, n, full, full, 3)
		w.planted[1] = w_make_rand_factor(&rng, n, full, full, 3)
		w_add_factor(&w.c_p[0], n, w.planted[0]); w_add_factor(&w.c_p[0], n, w.planted[1])

	case .H17_STRONGLY_CORRELATED:
		// Two strongly correlated factors (share 12/16 signs in u and v!)
		w.planted_rank = 2
		w.planted[0] = w_make_rand_factor(&rng, n, full, full, 4)
		f1 := w.planted[0]; f1.scale = 3
		for i in 12 ..< 16 { mask_flip(&f1.u_bits, i); mask_flip(&f1.v_bits, i) }
		w.planted[1] = f1
		w_add_factor(&w.c_p[0], n, w.planted[0]); w_add_factor(&w.c_p[0], n, w.planted[1])

	case .H18_WEAK_LOCAL_UNDER_DOM:
		// Dominant global (+/-12) + weak local 8x8 block (+/-2) — tests CAP-TOPO local threshold!
		w.planted_rank = 2
		w.planted[0] = w_make_rand_factor(&rng, n, full, full, 12)
		w.planted[1] = w_make_rand_factor(&rng, n, w_mask_range(4, 12), w_mask_range(12, 20), 2)
		w_add_factor(&w.c_p[0], n, w.planted[0]); w_add_factor(&w.c_p[0], n, w.planted[1])

	case .H19_OPPOSING_CANCEL:
		// True rank-2 cooperative opposing-cancellation pair:
		// f0 = 4*u0*v0^T, f1 = 4*u1*v1^T where u1 flips u0 on rows 0..7 AND v1 flips v0 on cols 0..7!
		// On (0..7)x(8..15) and (8..15)x(0..7) [128 cells]: f0 + f1 == 0 (exact cancellation!).
		// On (0..7)x(0..7) and (8..15)x(8..15) [128 cells]: f0 + f1 == +-8 (constructive reinforcement!).
		// Any single full-support rank-1 factor has EXACT NET L1 DROP == 0 (paralyzing greedy!),
		// while the cooperative pair (f0, f1) explains 100% of C with 0 error!
		w.planted_rank = 2
		f0 := w_make_rand_factor(&rng, n, full, full, 4)
		f1 := f0
		for i in 0 ..< 8 { mask_flip(&f1.u_bits, i); mask_flip(&f1.v_bits, i) }
		w.planted[0] = f0; w.planted[1] = f1
		w_add_factor(&w.c_p[0], n, w.planted[0]); w_add_factor(&w.c_p[0], n, w.planted[1])

	case .H20_MULTI_VALID_AMBIG:
		// Multiple valid decompositions (2x2 block checkerboard expressible in two distinct rank-2 bases!)
		w.planted_rank = 2; w.is_ambiguous = true
		w.planted[0] = Planted_Factor{u_mask = w_mask_range(0, 8),  v_mask = full, scale = 4}
		w.planted[1] = Planted_Factor{u_mask = w_mask_range(8, 16), v_mask = full, scale = 4}
		w.planted[0].u_bits = w_mask_range(0, 8);  w.planted[0].v_bits = w_mask_range(0, 8)
		w.planted[1].u_bits = w_mask_range(8, 16); w.planted[1].v_bits = w_mask_range(8, 16)
		w_add_factor(&w.c_p[0], n, w.planted[0]); w_add_factor(&w.c_p[0], n, w.planted[1])

	case .H21_MISSING_ROWS_COLS:
		w.planted_rank = 2
		w.planted[0] = w_make_rand_factor(&rng, n, full, full, 4)
		w.planted[1] = w_make_rand_factor(&rng, n, full, full, 2)
		w_add_factor(&w.c_p[0], n, w.planted[0]); w_add_factor(&w.c_p[0], n, w.planted[1])
		// Entire rows 14,15 and cols 14,15 completely unobserved!
		for a in 0 ..< 16 {
			for b in 0 ..< 16 {
				if a >= 14 || b >= 14 || (poly_sm64(&rng) & 7) == 0 { w.is_test[a][b] = true }
			}
		}

	case .H22_NONRANDOM_MASK:
		w.planted_rank = 2
		w.planted[0] = w_make_rand_factor(&rng, n, full, full, 4)
		w.planted[1] = w_make_rand_factor(&rng, n, full, full, 2)
		w_add_factor(&w.c_p[0], n, w.planted[0]); w_add_factor(&w.c_p[0], n, w.planted[1])
		// Structured missing bottom-right 8x8 quadrant!
		for a in 0 ..< 16 {
			for b in 0 ..< 16 {
				if a >= 8 && b >= 8 { w.is_test[a][b] = true }
			}
		}

	case .H23_STRUCTURED_NOISE:
		// Row-correlated noise with zero true low-rank cross-column structure (must resist false global birth!)
		w.is_noise_only = true
		for a in 0 ..< 16 {
			bias := i32(w_rand_range(&rng, 3)) - 1
			for b in 0 ..< 16 {
				w.c_p[0][a][b] = bias + i32(w_rand_range(&rng, 7)) - 3
			}
		}

	case .H24_OVER_CAPACITY_SLOTS:
		// 8 disjoint/overlapping planted laws while active slot budget may be <= 4!
		w.planted_rank = 8
		for r in 0 ..< 8 {
			lo_r := (r & 3) * 8; lo_c := ((r >> 2) * 16)
			w.planted[r] = w_make_rand_factor(&rng, n, w_mask_range(lo_r, lo_r + 8), w_mask_range(lo_c, lo_c + 16), i32(8 - r))
			w_add_factor(&w.c_p[0], n, w.planted[r])
		}

	case .H25_EXTENDED_ABSENCE_REC:
		// Phase 1: F1 -> Phase 2: F2 + F3 (long absence) -> Phase 3: F1 returns!
		w.n_phases = 3; w.planted_rank = 2
		w.planted[0] = w_make_rand_factor(&rng, n, full, full, 5)
		w.planted[1] = w_make_rand_factor(&rng, n, full, full, 3)
		f2a := w_make_rand_factor(&rng, n, full, full, 6)
		f2b := w_make_rand_factor(&rng, n, full, full, 2)
		w_add_factor(&w.c_p[0], n, w.planted[0]); w_add_factor(&w.c_p[0], n, w.planted[1])
		w_add_factor(&w.c_p[1], n, f2a);          w_add_factor(&w.c_p[1], n, f2b)
		w_add_factor(&w.c_p[2], n, w.planted[0]); w_add_factor(&w.c_p[2], n, w.planted[1])

	case .H26_UNIDENTIFIABLE_EQUIV:
		// Two distinct rank-1 laws on disjoint observed blocks separated by unobserved gap
		w.planted_rank = 2; w.is_ambiguous = true
		w.planted[0] = w_make_rand_factor(&rng, n, w_mask_range(0, 8), w_mask_range(0, 8), 4)
		w.planted[1] = w_make_rand_factor(&rng, n, w_mask_range(8, 16), w_mask_range(8, 16), 4)
		w_add_factor(&w.c_p[0], n, w.planted[0]); w_add_factor(&w.c_p[0], n, w.planted[1])
		// Cross-quadrants completely unobserved -> global vs block-diagonal unidentifiable!
		for a in 0 ..< 16 {
			for b in 0 ..< 16 {
				if (a < 8 && b >= 8) || (a >= 8 && b < 8) { w.is_test[a][b] = true }
			}
		}
	}

	// Default held-out mask for expanded habitats (H06..H20, H23..H25)
	if hab >= .H06_N32_RANK4_MIXED && hab != .H21_MISSING_ROWS_COLS && hab != .H22_NONRANDOM_MASK && hab != .H26_UNIDENTIFIABLE_EQUIV {
		for a in 0 ..< n {
			for b in 0 ..< n {
				if !w.is_exc[0][a][b] && (poly_sm64(&rng) & 255) < test_thresh {
					w.is_test[a][b] = true
				}
			}
		}
	}

	// Pre-generate immutable shuffled observation stream per phase (identical across ALL arms!)
	obs_cnt: u32 = 0
	for a in 0 ..< n {
		for b in 0 ..< n {
			if !w.is_test[a][b] {
				key := u16((a << 7) | b)
				for p in 0 ..< int(w.n_phases) { w.obs_order[p][obs_cnt] = key }
				obs_cnt += 1
			}
		}
	}
	w.obs_len = obs_cnt
	for p in 0 ..< int(w.n_phases) {
		srng := seed ~ (u64(p + 1) * 0x1111_1111_1111_1111)
		for i := int(obs_cnt) - 1; i > 0; i -= 1 {
			j := w_rand_range(&srng, i + 1)
			w.obs_order[p][i], w.obs_order[p][j] = w.obs_order[p][j], w.obs_order[p][i]
		}
	}

	// Compute deterministic world digest (verified bit-exact against Python world_gen.py!)
	h := u64(0x574F_524C_4450_0001)
	h = poly_mix64(h, u64(hab) | (u64(n) << 8) | (u64(w.n_phases) << 24) | (u64(w.obs_len) << 32))
	h = poly_mix64(h, seed)
	for p in 0 ..< int(w.n_phases) {
		for a in 0 ..< n {
			for b in 0 ..< n {
				h = poly_mix64(h, u64(u32(w.c_p[p][a][b])) | (u64(w.is_test[a][b]) << 32))
			}
		}
	}
	for i in 0 ..< int(w.obs_len) {
		h = poly_mix64(h, u64(w.obs_order[0][i]))
	}
	w.world_digest = h
}

// Serialize a compact immutable world fixture to JSON for shared Native/Python verification!
export_world_fixture_json :: proc(w: ^Poly_World, path: string) {
	sb: strings.Builder
	strings.builder_init(&sb)
	defer strings.builder_destroy(&sb)
	n := int(w.n_dim)
	fmt.sbprintf(&sb, "{{\n  \"habitat_id\": %d, \"habitat\": \"%s\", \"seed\": %d, \"n_dim\": %d, \"n_phases\": %d, \"obs_len\": %d, \"world_digest\": \"%016x\",\n",
		int(w.habitat), HABITAT_NAMES[int(w.habitat)], w.seed, n, int(w.n_phases), w.obs_len, w.world_digest)
	strings.write_string(&sb, "  \"c_p0\": [")
	for a in 0 ..< n {
		if a > 0 { strings.write_string(&sb, ",") }
		strings.write_string(&sb, "[")
		for b in 0 ..< n {
			if b > 0 { strings.write_string(&sb, ",") }
			fmt.sbprintf(&sb, "%d", w.c_p[0][a][b])
		}
		strings.write_string(&sb, "]")
	}
	strings.write_string(&sb, "],\n  \"is_test\": [")
	for a in 0 ..< n {
		if a > 0 { strings.write_string(&sb, ",") }
		strings.write_string(&sb, "[")
		for b in 0 ..< n {
			if b > 0 { strings.write_string(&sb, ",") }
			fmt.sbprintf(&sb, "%d", 1 if w.is_test[a][b] else 0)
		}
		strings.write_string(&sb, "]")
	}
	strings.write_string(&sb, "],\n  \"obs_order_0\": [")
	for i in 0 ..< int(w.obs_len) {
		if i > 0 { strings.write_string(&sb, ",") }
		fmt.sbprintf(&sb, "%d", w.obs_order[0][i])
	}
	strings.write_string(&sb, "]\n}\n")
	_ = os.write_entire_file(path, transmute([]u8)strings.to_string(sb))
}
