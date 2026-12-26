package mirrorveil_v2

// ============================================================================
// R4 · TRANSMUTATIO
//   JANUS places two distinct mathematical grammars at opposite ends of its
//   reversible timeline:
//     Start (Grammar A) -> Organ F_A -> [MISSING BRIDGE M] -> Organ F_B -> End (Grammar B)
//   Uses live JANUS bidirectional meet-in-the-middle (J_Mitm_Table + pal.reverse_planes)
//   to discover the exact missing (F_A, M, F_B) bridge from 2 observed pairs,
//   then validates strictly on 8 UNSEEN held-out pairs!
//   Also includes an UNBRIDGEABLE negative control (must refuse with 0 false hits!).
// ============================================================================

import pal "../../palindromia/src"
import jn  "../../janus/src"

Trn_Bridge :: enum u8 {
	M0_IDENTITY   = 0,
	M1_BYTE_SWAP  = 1,
	M2_ROL17      = 2,
	M3_XOR_GOLDEN = 3,
	M4_PLANE_ROT  = 4,
	M5_BIT_REV8   = 5,
	COUNT         = 6,
}

TRN_BRIDGE_NAMES := [6]string{
	"M0_IDENTITY", "M1_BYTE_SWAP", "M2_ROL17", "M3_XOR_GOLDEN", "M4_PLANE_ROT", "M5_BIT_REV8",
}

// Forward reversible bridge transform across 256-bit Palindromia planes.
trn_bridge_fwd :: proc "contextless" (b: Trn_Bridge, p: pal.Planes) -> (q: pal.Planes) {
	switch b {
	case .M0_IDENTITY, .COUNT:
		return p
	case .M1_BYTE_SWAP:
		for i in 0..<4 {
			w := p[i]
			w = ((w & 0x00FF_00FF_00FF_00FF) << 8) | ((w & 0xFF00_FF00_FF00_FF00) >> 8)
			q[i] = w
		}
		return
	case .M2_ROL17:
		for i in 0..<4 { q[i] = (p[i] << 17) | (p[i] >> 47) }
		return
	case .M3_XOR_GOLDEN:
		q[0] = p[0] ~ 0x9E37_79B9_7F4A_7C15
		q[1] = p[1] ~ 0xBF58_476D_1CE4_E5B9
		q[2] = p[2] ~ 0x94D0_49BB_1331_11EB
		q[3] = p[3] ~ 0xD6E8_FEB8_6659_FD93
		return
	case .M4_PLANE_ROT:
		return {p[1], p[2], p[3], p[0]}
	case .M5_BIT_REV8:
		for i in 0..<4 {
			w := p[i]
			w = ((w & 0x5555_5555_5555_5555) << 1) | ((w & 0xAAAA_AAAA_AAAA_AAAA) >> 1)
			w = ((w & 0x3333_3333_3333_3333) << 2) | ((w & 0xCCCC_CCCC_CCCC_CCCC) >> 2)
			q[i] = w
		}
		return
	}
	return p
}

// Exact inverse of every bridge (M_inv(M_fwd(p)) == p!).
trn_bridge_inv :: proc "contextless" (b: Trn_Bridge, p: pal.Planes) -> (q: pal.Planes) {
	switch b {
	case .M0_IDENTITY, .COUNT, .M1_BYTE_SWAP, .M3_XOR_GOLDEN, .M5_BIT_REV8:
		return trn_bridge_fwd(b, p) // all involutions!
	case .M2_ROL17:
		for i in 0..<4 { q[i] = (p[i] >> 17) | (p[i] << 47) }
		return
	case .M4_PLANE_ROT:
		return {p[3], p[0], p[1], p[2]}
	}
	return p
}

// Small organ alphabet of 16 organs (subset of live JANUS's 80) so search stays super snappy!
TRN_ORG_N :: 16
trn_organ_at :: #force_inline proc "contextless" (idx: int) -> jn.J_Organ {
	return jn.j_organ_from_id((idx & 15) * 5) // spreads across all 5 Palindromia Margolus rules!
}

Trn_Row :: struct {
	arm_id:          u8,
	is_unbridgeable: u8,
	trials:          u32,
	solved:          u32,
	heldout_ok:      u32,
	heldout_tot:     u32,
	false_accepts:   u32, // non-zero on unbridgeable control = failure!
	evals_sum:       u64,
	origin_root:     u64,
}

TRN_ARM_NAMES := [3]string{"TRN_NO_BRIDGE", "TRN_FWD_ONLY_CAP", "TRN_JANUS_BIDIR"}

// Use package-level static MITM table so we keep zero stack overflow & zero heap alloc!
@(private)
g_trn_mitm: jn.J_Mitm_Table

mv2_run_transmutatio :: proc "contextless" (prev_root: u64) -> (rows: [6]Trn_Row, next_root: u64) {
	next_root = prev_root
	for ctrl in 0..<2 {
		unbridgeable := (ctrl == 1)
		for ai in 0..<3 {
			row := Trn_Row{arm_id = u8(ai), is_unbridgeable = u8(ctrl), trials = MV2_SEEDS}
			for si in 0..<MV2_SEEDS {
				seed := u64(0x72A0_0001) + u64(si) * 0x104729 + u64(ctrl) * 0x5555
				rng := seed
				fa_i := int(mv2_sm64(&rng) & 15)
				fb_i := int(mv2_sm64(&rng) & 15)
				fa := trn_organ_at(fa_i)
				fb := trn_organ_at(fb_i)
				mid_i := 1 + int(((mv2_sm64(&rng) >> 32) * 5) >> 32) // non-identity bridge 1..5!
				mb := Trn_Bridge(mid_i)

				// Build 2 training pairs + 8 strictly held-out test pairs!
				xs: [10]pal.Planes
				ys: [10]pal.Planes
				for k in 0..<10 {
					xs[k] = jn.j_rand_planes(&rng)
					mid := jn.j_fwd(fa, xs[k])
					if unbridgeable {
						// Incompatible hidden extra twist NOT in bridge library!
						mid[0] = (mid[0] << 7) | (mid[0] >> 57)
						mid[2] ~= 0xDEAD_BEEF_CAFE_BABE
					} else {
						mid = trn_bridge_fwd(mb, mid)
					}
					ys[k] = jn.j_fwd(fb, mid)
				}

				found := false
				s_fa, s_fb: jn.J_Organ
				s_mb: Trn_Bridge
				evals: u64 = 0

				switch ai {
				case 0:
					// TRN_NO_BRIDGE: assumes M == M0_IDENTITY -> cannot cross mismatched grammars!
					jn.j_mitm_clear(&g_trn_mitm)
					for a_i in 0..<TRN_ORG_N {
						oa := trn_organ_at(a_i)
						p := jn.j_fwd(oa, xs[0])
						evals += 1
						jn.j_mitm_insert(&g_trn_mitm, jn.j_digest64(p), u16(a_i))
					}
					for b_i in 0..<TRN_ORG_N {
						ob := trn_organ_at(b_i)
						q := jn.j_rev(ob, ys[0])
						evals += 1
						if val, ok := jn.j_mitm_find(&g_trn_mitm, jn.j_digest64(q)); ok {
							cand_a := trn_organ_at(int(val))
							if jn.j_fwd(ob, jn.j_fwd(cand_a, xs[1])) == ys[1] {
								found = true; s_fa = cand_a; s_fb = ob; s_mb = .M0_IDENTITY; break
							}
						}
					}

				case 1:
					// TRN_FWD_ONLY_CAP: budget-capped naive forward search (cap = 256 evals!)
					CAP_BUDGET :: 256
					outer_f: for a_i in 0..<TRN_ORG_N {
						oa := trn_organ_at(a_i)
						pa := jn.j_fwd(oa, xs[0])
						for mi in 0..<int(Trn_Bridge.COUNT) {
							bm := trn_bridge_fwd(Trn_Bridge(mi), pa)
							for b_i in 0..<TRN_ORG_N {
								if evals >= CAP_BUDGET { break outer_f }
								ob := trn_organ_at(b_i)
								evals += 1
								if jn.j_fwd(ob, bm) == ys[0] {
									if jn.j_fwd(ob, trn_bridge_fwd(Trn_Bridge(mi), jn.j_fwd(oa, xs[1]))) == ys[1] {
										found = true; s_fa = oa; s_fb = ob; s_mb = Trn_Bridge(mi); break outer_f
									}
								}
							}
						}
					}

				case 2:
					// TRN_JANUS_BIDIR: exact bidirectional Meet-in-the-Middle using live J_Mitm_Table!
					// Forward half inserts (F_A o M)(xs[0]) -> 16*6 = 96 entries (O(sqrt)).
					// Backward half probes F_B^{-1}(ys[0]) -> 16 probes! Total = 112 evals vs 1,536 naive (13.7x)!
					jn.j_mitm_clear(&g_trn_mitm)
					for a_i in 0..<TRN_ORG_N {
						oa := trn_organ_at(a_i)
						pa := jn.j_fwd(oa, xs[0])
						evals += 1
						for mi in 0..<int(Trn_Bridge.COUNT) {
							bm := trn_bridge_fwd(Trn_Bridge(mi), pa)
							jn.j_mitm_insert(&g_trn_mitm, jn.j_digest64(bm), u16((a_i << 4) | mi))
						}
					}
					for b_i in 0..<TRN_ORG_N {
						ob := trn_organ_at(b_i)
						qb := jn.j_rev(ob, ys[0])
						evals += 1
						if val, ok := jn.j_mitm_find(&g_trn_mitm, jn.j_digest64(qb)); ok {
							ca := trn_organ_at(int(val >> 4))
							cm := Trn_Bridge(val & 15)
							// Double-check exact 256-bit state on pair 0 AND pair 1 (zero hash-collision cheat!).
							if jn.j_fwd(ob, trn_bridge_fwd(cm, jn.j_fwd(ca, xs[0]))) == ys[0] &&
							   jn.j_fwd(ob, trn_bridge_fwd(cm, jn.j_fwd(ca, xs[1]))) == ys[1] {
								found = true; s_fa = ca; s_fb = ob; s_mb = cm; break
							}
						}
					}
				}

				row.evals_sum += evals
				if found {
					row.solved += 1
					if unbridgeable { row.false_accepts += 1 }
					for k in 2..<10 {
						row.heldout_tot += 1
						if jn.j_fwd(s_fb, trn_bridge_fwd(s_mb, jn.j_fwd(s_fa, xs[k]))) == ys[k] {
							row.heldout_ok += 1
						}
					}
				} else {
					row.heldout_tot += 8
				}
			}
			next_root = mv2_chain(next_root, u64(ctrl*3+ai), u64(row.solved), u64(row.heldout_ok))
			row.origin_root = next_root
			rows[ctrl * 3 + ai] = row
		}
	}
	return
}
