package cap_ex_nihilo

// ============================================================================
// CAP-HILDI-EX-NIHILO-a001 · Shared CAP + Beyond-CAP Counterexample Habitats
//
// Evaluates EX-NIHILO on BOTH:
//   - Common CAP Reference Habitats (E00..E09: S1..S6, H15, H18, H19, H23)
//   - Beyond-CAP Non-Rank-1 Counterexample Habitats (E10..E17):
//       E10_EX1_Additive_Potential   : r[a] + c[b] separable gauge (rank-2/N to outer products)
//       E11_EX2_Walsh_XOR_Spectral   : Full-rank N Walsh-Hadamard GF(2) parity (-1)^pop((a&ma)^(b&mb))
//       E12_EX3_Toeplitz_Shift_Band  : Full-rank N circulant Toeplitz band f((a-b)%N)
//       E13_EX4_Hankel_Antidiag      : Full-rank N Hankel anti-diagonal f((a+b)%N)
//       E14_EX5_Coupled_Antagonistic : Atomic cancelling rank-2 pair with shifting interference
//       E15_EX6_Hierarchical_ModGate : Carrier u*v^T gated by GF(2) parity modulator!
//       E16_EX7_Mixed_Multi_Grammar  : Simultaneous Rank-1 + Walsh + Toeplitz + Exceptions!
//       E17_EX8_Adversarial_Noise    : Structured multi-grammar adversarial noise (0 births required!)
//
// Bit-exact with `oracles/verify_ex_nihilo.py`! ZERO habitat IDs ever passed to learner!
// ============================================================================

import "core:fmt"
import "core:math/bits"
import "core:os"
import "core:strings"

Ex_Habitat :: enum u8 {
	// Common CAP comparison habitats (10)
	E00_S1_SHARED_LAW_EXC    = 0,
	E01_S2_PURE_NOISE_REFUSE = 1,
	E02_S3_OVERLAPPING_RANK3 = 2,
	E03_S4_MIGRATING_EXC     = 3,
	E04_S5_FACTOR_CHANGE_REV = 4,
	E05_S6_RECURRING_WAKE    = 5,
	E06_H15_NONCONTIG        = 6,
	E07_H18_WEAK_LOCAL       = 7,
	E08_H19_OPPOSING_CANCEL  = 8,
	E09_H23_STRUCT_NOISE     = 9,
	// Beyond-CAP non-rank-1 counterexample habitats (8)
	E10_EX1_ADDITIVE_POT     = 10,
	E11_EX2_WALSH_SPECTRAL   = 11,
	E12_EX3_TOEPLITZ_SHIFT   = 12,
	E13_EX4_HANKEL_ANTIDIAG  = 13,
	E14_EX5_COUPLED_SWITCH   = 14,
	E15_EX6_MODULATED_GATE   = 15,
	E16_EX7_MIXED_MULTIGRAM  = 16,
	E17_EX8_ADV_MULTINOISE   = 17,
}

EX_NUM_HABITATS :: 18

EX_HABITAT_NAMES := [EX_NUM_HABITATS]string{
	"E00_S1_Shared_Law_Exc",
	"E01_S2_Pure_Noise_Refuse",
	"E02_S3_Overlapping_Rank3",
	"E03_S4_Migrating_Exc",
	"E04_S5_Factor_Change_Rev",
	"E05_S6_Recurring_Wake",
	"E06_H15_Noncontig_Support",
	"E07_H18_Weak_Local",
	"E08_H19_Opposing_Cancel",
	"E09_H23_Structured_Noise",
	"E10_EX1_Additive_Potential",
	"E11_EX2_Walsh_GF2_Spectral",
	"E12_EX3_Toeplitz_Shift_Band",
	"E13_EX4_Hankel_Antidiag",
	"E14_EX5_Coupled_Switch",
	"E15_EX6_Modulated_Gate",
	"E16_EX7_Mixed_MultiGrammar",
	"E17_EX8_Adv_MultiNoise",
}

Ex_World :: struct {
	habitat:       Ex_Habitat,
	seed:          u64,
	n_dim:         u16,
	n_phases:      u8,
	is_noise_only: bool,
	is_beyond_cap: bool,
	world_digest:  u64,
	c_p:           [3][EX_MAX_N][EX_MAX_N]i32,
	is_exc:        [2][EX_MAX_N][EX_MAX_N]bool,
	is_test:       [EX_MAX_N][EX_MAX_N]bool,
	obs_len:       u32,
	obs_order:     [3][EX_MAX_E]u16, // packed (a << 6) | b
}

@(private)
ex_rand_sign :: #force_inline proc "contextless" (rng: ^u64) -> i32 {
	return 1 if (ex_sm64(rng) & 1) == 0 else -1
}

@(private)
ex_rand_range :: #force_inline proc "contextless" (rng: ^u64, bound: int) -> int {
	if bound <= 1 { return 0 }
	m := 1
	for m < bound { m <<= 1 }
	mask := u64(m - 1)
	for {
		r := int(ex_sm64(rng) & mask)
		if r < bound { return r }
	}
}

@(private)
ex_add_rank1 :: proc "contextless" (mat: ^[EX_MAX_N][EX_MAX_N]i32, n: int, um, ub, vm, vb: u64, scale: i32) {
	for a in 0 ..< n {
		if ((um >> uint(a)) & 1) == 0 { continue }
		ua: i32 = 1 if ((ub >> uint(a)) & 1) != 0 else -1
		for b in 0 ..< n {
			if ((vm >> uint(b)) & 1) == 0 { continue }
			vv: i32 = 1 if ((vb >> uint(b)) & 1) != 0 else -1
			mat[a][b] += scale * ua * vv
		}
	}
}

@(private)
ex_place_exc :: proc "contextless" (mat: ^[EX_MAX_N][EX_MAX_N]i32, em: ^[EX_MAX_N][EX_MAX_N]bool, n: int, rng: ^u64, cnt: int, mag: i32) {
	p := 0
	for p < cnt {
		a := ex_rand_range(rng, n); b := ex_rand_range(rng, n)
		if em[a][b] { continue }
		em[a][b] = true
		mat[a][b] += mag * ex_rand_sign(rng)
		p += 1
	}
}

@(private)
ex_rand_bits :: proc "contextless" (rng: ^u64, n: int) -> (b: u64) {
	for i in 0 ..< n { if ex_rand_sign(rng) > 0 { b |= (u64(1) << uint(i)) } }
	return
}

ex_build_world :: proc "contextless" (w: ^Ex_World, hab: Ex_Habitat, seed: u64) {
	w^ = {}
	w.habitat = hab
	w.seed = seed
	rng := seed
	n := 16
	w.n_phases = 1
	if hab == .E06_H15_NONCONTIG || hab == .E07_H18_WEAK_LOCAL || hab == .E11_EX2_WALSH_SPECTRAL || hab == .E12_EX3_TOEPLITZ_SHIFT || hab == .E16_EX7_MIXED_MULTIGRAM {
		n = 32
	}
	w.n_dim = u16(n)
	w.is_beyond_cap = (hab >= .E10_EX1_ADDITIVE_POT)
	full := ex_mask_full(n)

	switch hab {
	case .E00_S1_SHARED_LAW_EXC:
		u0 := ex_rand_bits(&rng, 16); v0 := ex_rand_bits(&rng, 16)
		u1 := ex_rand_bits(&rng, 16); v1 := ex_rand_bits(&rng, 16)
		ex_add_rank1(&w.c_p[0], 16, full, u0, full, v0, 4)
		ex_add_rank1(&w.c_p[0], 16, full, u1, full, v1, 1)
		ex_place_exc(&w.c_p[0], &w.is_exc[0], 16, &rng, 8, 9)

	case .E01_S2_PURE_NOISE_REFUSE:
		w.is_noise_only = true
		for a in 0 ..< 16 { for b in 0 ..< 16 { w.c_p[0][a][b] = i32(ex_rand_range(&rng, 9)) - 4 } }

	case .E02_S3_OVERLAPPING_RANK3:
		u0 := ex_rand_bits(&rng, 16); v0 := ex_rand_bits(&rng, 16)
		u1 := ex_rand_bits(&rng, 16); v1 := ex_rand_bits(&rng, 16)
		u2 := ex_rand_bits(&rng, 16); v2 := ex_rand_bits(&rng, 16)
		ex_add_rank1(&w.c_p[0], 16, full, u0, full, v0, 2)
		ex_add_rank1(&w.c_p[0], 16, full, u1, full, v1, 1)
		ex_add_rank1(&w.c_p[0], 16, u64(0x00FF), u2, u64(0x0FF0), v2, 3)
		ex_place_exc(&w.c_p[0], &w.is_exc[0], 16, &rng, 6, 9)

	case .E03_S4_MIGRATING_EXC:
		w.n_phases = 2
		u0 := ex_rand_bits(&rng, 16); v0 := ex_rand_bits(&rng, 16)
		u1 := ex_rand_bits(&rng, 16); v1 := ex_rand_bits(&rng, 16)
		ex_add_rank1(&w.c_p[0], 16, full, u0, full, v0, 4); ex_add_rank1(&w.c_p[0], 16, full, u1, full, v1, 1)
		ex_add_rank1(&w.c_p[1], 16, full, u0, full, v0, 4); ex_add_rank1(&w.c_p[1], 16, full, u1, full, v1, 1)
		ex_place_exc(&w.c_p[0], &w.is_exc[0], 16, &rng, 8, 9)
		ex_place_exc(&w.c_p[1], &w.is_exc[1], 16, &rng, 8, 9)

	case .E04_S5_FACTOR_CHANGE_REV:
		w.n_phases = 2
		u0 := ex_rand_bits(&rng, 16); v0 := ex_rand_bits(&rng, 16)
		u1 := ex_rand_bits(&rng, 16); v1 := ex_rand_bits(&rng, 16)
		u2 := ex_rand_bits(&rng, 16); v2 := ex_rand_bits(&rng, 16)
		ex_add_rank1(&w.c_p[0], 16, full, u0, full, v0, 4); ex_add_rank1(&w.c_p[0], 16, full, u1, full, v1, 2)
		ex_add_rank1(&w.c_p[1], 16, full, u0, full, v0, 4); ex_add_rank1(&w.c_p[1], 16, full, u2, full, v2, 2)

	case .E05_S6_RECURRING_WAKE:
		w.n_phases = 3
		u0 := ex_rand_bits(&rng, 16); v0 := ex_rand_bits(&rng, 16)
		u1 := ex_rand_bits(&rng, 16); v1 := ex_rand_bits(&rng, 16)
		u2 := ex_rand_bits(&rng, 16); v2 := ex_rand_bits(&rng, 16)
		ex_add_rank1(&w.c_p[0], 16, full, u0, full, v0, 4); ex_add_rank1(&w.c_p[0], 16, full, u1, full, v1, 2)
		ex_add_rank1(&w.c_p[1], 16, full, u2, full, v2, 4); ex_add_rank1(&w.c_p[1], 16, full, u0, full, v1, 2)
		ex_add_rank1(&w.c_p[2], 16, full, u0, full, v0, 4); ex_add_rank1(&w.c_p[2], 16, full, u1, full, v1, 2)

	case .E06_H15_NONCONTIG:
		even: u64 = 0x5555_5555; odd: u64 = 0xAAAA_AAAA
		u0 := ex_rand_bits(&rng, n); v0 := ex_rand_bits(&rng, n)
		u1 := ex_rand_bits(&rng, n); v1 := ex_rand_bits(&rng, n)
		ex_add_rank1(&w.c_p[0], n, even, u0, even, v0, 5)
		ex_add_rank1(&w.c_p[0], n, odd,  u1, odd,  v1, 4)
		ex_place_exc(&w.c_p[0], &w.is_exc[0], n, &rng, 10, 14)

	case .E07_H18_WEAK_LOCAL:
		u0 := ex_rand_bits(&rng, n); v0 := ex_rand_bits(&rng, n)
		u1 := ex_rand_bits(&rng, n); v1 := ex_rand_bits(&rng, n)
		ex_add_rank1(&w.c_p[0], n, full, u0, full, v0, 12)
		ex_add_rank1(&w.c_p[0], n, u64(0x0000_0FF0), u1, u64(0x000F_F000), v1, 2)

	case .E08_H19_OPPOSING_CANCEL:
		u0 := ex_rand_bits(&rng, 16); v0 := ex_rand_bits(&rng, 16)
		u1 := u0 ~ u64(0x00FF); v1 := v0 ~ u64(0x00FF)
		ex_add_rank1(&w.c_p[0], 16, full, u0, full, v0, 4)
		ex_add_rank1(&w.c_p[0], 16, full, u1, full, v1, 4)

	case .E09_H23_STRUCT_NOISE:
		w.is_noise_only = true
		for a in 0 ..< 16 {
			bias := i32(ex_rand_range(&rng, 3)) - 1
			for b in 0 ..< 16 { w.c_p[0][a][b] = bias + i32(ex_rand_range(&rng, 7)) - 3 }
		}

	// ---- BEYOND-CAP COUNTEREXAMPLE HABITATS (Defeat Rank-1 Outer Products!) ----

	case .E10_EX1_ADDITIVE_POT:
		// Separable additive gauge C[a][b] = r[a] + c[b] (+ sparse exceptions)
		// Non-constant integer potentials r[a], c[b] in [-8..+8] -> NOT expressible as single ternary u*v!
		r_pot, c_pot: [16]i32
		for i in 0 ..< 16 {
			r_pot[i] = i32(ex_rand_range(&rng, 13)) - 6
			c_pot[i] = i32(ex_rand_range(&rng, 13)) - 6
		}
		for a in 0 ..< 16 { for b in 0 ..< 16 { w.c_p[0][a][b] = r_pot[a] + c_pot[b] } }
		ex_place_exc(&w.c_p[0], &w.is_exc[0], 16, &rng, 6, 15)

	case .E11_EX2_WALSH_SPECTRAL:
		// Full-rank N=32 Walsh-Hadamard / GF(2) Spectral Parity law:
		// C[a][b] = s1*(-1)^pop((a&m1a)^(b&m1b)) + s2*(-1)^pop((a&m2a)^(b&m2b)) + sparse exc!
		//Wait: (-1)^pop((a&ma)^(b&mb)) == (-1)^pop(a&ma) * (-1)^pop(b&mb) IS rank-1,
		//WHEREAS (-1)^pop(a & b & m) (INNER PRODUCT BILINEAR GF(2) WALSH KERNEL!) IS **FULL RANK N**!!
		// Let's make EX2 TRUE FULL-RANK GF(2) BILINEAR WALSH: (-1)^pop((a ^ shift) & b)!
		sh1 := u32(ex_rand_range(&rng, n))
		sh2 := u32(ex_rand_range(&rng, n))
		for a in 0 ..< n {
			for b in 0 ..< n {
				p1: i32 = -1 if (bits.count_ones((u32(a) ~ sh1) & u32(b)) & 1) != 0 else 1
				p2: i32 = -1 if (bits.count_ones(u32(a) & (u32(b) ~ sh2)) & 1) != 0 else 1
				w.c_p[0][a][b] = 5 * p1 + 2 * p2
			}
		}
		ex_place_exc(&w.c_p[0], &w.is_exc[0], n, &rng, 10, 14)

	case .E12_EX3_TOEPLITZ_SHIFT:
		// Full-rank N=32 circulant Toeplitz banded convolution f((a - b) mod N)!
		// Exact rank = 32 (full rank to outer products!), compressed into 5 non-zero diagonal bands!
		prof: [32]i32
		d0 := ex_rand_range(&rng, n)
		d1 := (d0 + 3) % n
		d2 := (d0 + 7) % n
		d3 := (d0 + 13) % n
		d4 := (d0 + 19) % n
		prof[d0] = 7 * ex_rand_sign(&rng)
		prof[d1] = 5 * ex_rand_sign(&rng)
		prof[d2] = 4 * ex_rand_sign(&rng)
		prof[d3] = 3 * ex_rand_sign(&rng)
		prof[d4] = 2 * ex_rand_sign(&rng)
		for a in 0 ..< n {
			for b in 0 ..< n {
				w.c_p[0][a][b] = prof[(a - b + n) % n]
			}
		}
		ex_place_exc(&w.c_p[0], &w.is_exc[0], n, &rng, 10, 16)

	case .E13_EX4_HANKEL_ANTIDIAG:
		// Full-rank N=16 Hankel anti-diagonal symmetry f((a + b) mod N)!
		prof: [16]i32
		for k in 0 ..< 4 {
			idx := (k * 4 + ex_rand_range(&rng, 4)) % 16
			prof[idx] = i32(6 - k) * ex_rand_sign(&rng)
		}
		for a in 0 ..< 16 {
			for b in 0 ..< 16 {
				w.c_p[0][a][b] = prof[(a + b) % 16]
			}
		}
		ex_place_exc(&w.c_p[0], &w.is_exc[0], 16, &rng, 6, 12)

	case .E14_EX5_COUPLED_SWITCH:
		// 3-phase recurring coupled opposing-cancellation pair (tests atomic G4 molecule shelter & wake!)
		w.n_phases = 3
		u0 := ex_rand_bits(&rng, 16); v0 := ex_rand_bits(&rng, 16)
		u1 := u0 ~ u64(0x00FF); v1 := v0 ~ u64(0x00FF)
		u2 := ex_rand_bits(&rng, 16); v2 := ex_rand_bits(&rng, 16)
		ex_add_rank1(&w.c_p[0], 16, full, u0, full, v0, 4); ex_add_rank1(&w.c_p[0], 16, full, u1, full, v1, 4)
		ex_add_rank1(&w.c_p[1], 16, full, u2, full, v2, 5)
		ex_add_rank1(&w.c_p[2], 16, full, u0, full, v0, 4); ex_add_rank1(&w.c_p[2], 16, full, u1, full, v1, 4)

	case .E15_EX6_MODULATED_GATE:
		// Hierarchical modulated meta-law: rank-1 carrier 6*u*v gated by GF(2) parity ((a&ma)^(b&mb)) == par!
		u0 := ex_rand_bits(&rng, 16); v0 := ex_rand_bits(&rng, 16)
		ma := u32(1 + ex_rand_range(&rng, 15))
		mb := u32(1 + ex_rand_range(&rng, 15))
		par := u32(ex_sm64(&rng) & 1)
		for a in 0 ..< 16 {
			ua: i32 = 1 if ((u0 >> uint(a)) & 1) != 0 else -1
			for b in 0 ..< 16 {
				vb: i32 = 1 if ((v0 >> uint(b)) & 1) != 0 else -1
				if (bits.count_ones((u32(a) & ma) ~ (u32(b) & mb)) & 1) == par {
					w.c_p[0][a][b] = 6 * ua * vb
				}
			}
		}
		ex_place_exc(&w.c_p[0], &w.is_exc[0], 16, &rng, 4, 14)

	case .E16_EX7_MIXED_MULTIGRAM:
		// Mixed Multi-Grammar Ecology: Rank-1 (scale 5) + Additive Potential + Toeplitz Bands + Sparse Exc!
		u0 := ex_rand_bits(&rng, n); v0 := ex_rand_bits(&rng, n)
		ex_add_rank1(&w.c_p[0], n, full, u0, full, v0, 5)
		d0 := ex_rand_range(&rng, n); d1 := (d0 + 5) % n
		for a in 0 ..< n {
			for b in 0 ..< n {
				diff := (a - b + n) % n
				if diff == d0 { w.c_p[0][a][b] += 6 }
				else if diff == d1 { w.c_p[0][a][b] -= 4 }
			}
		}
		ex_place_exc(&w.c_p[0], &w.is_exc[0], n, &rng, 12, 16)

	case .E17_EX8_ADV_MULTINOISE:
		// Adversarial multi-scale pure noise (heavy-tailed random signs) -> MUST REFUSE ALL 6 GRAMMARS (0 births)!
		w.is_noise_only = true
		for a in 0 ..< 16 {
			for b in 0 ..< 16 {
				v := i32(ex_rand_range(&rng, 11)) - 5
				if (ex_sm64(&rng) & 15) == 0 { v *= 3 } // heavy-tailed spikes!
				w.c_p[0][a][b] = v
			}
		}
	}

	// Held-out mask (25% held-out, excluding exceptions)
	for a in 0 ..< n {
		for b in 0 ..< n {
			exc_any := w.is_exc[0][a][b] || w.is_exc[1][a][b]
			if !exc_any && (ex_sm64(&rng) & 3) == 0 { w.is_test[a][b] = true }
		}
	}

	// Immutable pre-shuffled observation stream per phase
	obs_cnt: u32 = 0
	for a in 0 ..< n {
		for b in 0 ..< n {
			if !w.is_test[a][b] {
				key := u16((a << 6) | b)
				for p in 0 ..< int(w.n_phases) { w.obs_order[p][obs_cnt] = key }
				obs_cnt += 1
			}
		}
	}
	w.obs_len = obs_cnt
	for p in 0 ..< int(w.n_phases) {
		srng := seed ~ (u64(p + 1) * 0x1111_1111_1111_1111)
		for i := int(obs_cnt) - 1; i > 0; i -= 1 {
			j := ex_rand_range(&srng, i + 1)
			w.obs_order[p][i], w.obs_order[p][j] = w.obs_order[p][j], w.obs_order[p][i]
		}
	}

	// Deterministic world digest
	h := u64(0x4558_574F_524C_0001)
	h = ex_mix64(h, u64(hab) | (u64(n) << 8) | (u64(w.n_phases) << 24) | (u64(obs_cnt) << 32))
	h = ex_mix64(h, seed)
	for p in 0 ..< int(w.n_phases) {
		for a in 0 ..< n {
			for b in 0 ..< n {
				h = ex_mix64(h, u64(u32(w.c_p[p][a][b])) | (u64(w.is_test[a][b]) << 32))
			}
		}
	}
	for i in 0 ..< int(obs_cnt) { h = ex_mix64(h, u64(w.obs_order[0][i])) }
	w.world_digest = h
}

ex_export_world_fixture_json :: proc(w: ^Ex_World, path: string) {
	sb: strings.Builder
	strings.builder_init(&sb)
	defer strings.builder_destroy(&sb)
	n := int(w.n_dim)
	fmt.sbprintf(&sb, "{{\n  \"habitat_id\": %d, \"habitat\": \"%s\", \"seed\": %d, \"n_dim\": %d, \"n_phases\": %d, \"obs_len\": %d, \"world_digest\": \"%016x\",\n",
		int(w.habitat), EX_HABITAT_NAMES[int(w.habitat)], w.seed, n, int(w.n_phases), w.obs_len, w.world_digest)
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
