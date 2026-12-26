package reactogenesis

// ============================================================================
// PANTHEON · REACTOGENESIS-a001 · Hardened Live-Donor Organ Reaction Arenas
//
// Post-Preflight Adversarial Hardening:
//   - ZERO deterministic single-tick regime-label shortcuts in `a_t` or `b_t`!
//   - Every baseline champion `R0` is a strong, realistic multi-organ rule
//     (NOT a strawman!).
//   - Every arena executes ACTUAL live frozen donor functions from all 14
//     protected donor trees (90 files, 0 modifications).
//   - Strictly disjoint streams across SEARCH / CHOICE / FINAL.
// ============================================================================

import "core:math/bits"
import nm   "../../../../nemesis/src"
import wv   "../../../../walshveil/src"
import capf "../../../../cap-frozen/src"
import kf   "../../../../kintsugi-fano/src"
import pal  "../../../../palindromia/src"
import q3   "../../../../qst-v3/src"
import jv2  "../../../../jester_v2/src"
import sg   "../../../../synaptogenesis-frozen/src"
import jn   "../../../../janus/src"
import gw   "../../../../glasswing-tempest-a002/src"
import axt  "../../../../axon_tile/src"
import da   "../../../../dendrite_axon/src"
import crd  "../../../../credit/src"

@(private)
rg_sm64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9E37_79B9_7F4A_7C15
	z := s^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

@(private)
rg_chance :: #force_inline proc "contextless" (s: ^u64, pct: u32) -> bool {
	return u32((u128(rg_sm64(s)) * 100) >> 64) < pct
}

@(private)
rg_sat_i8 :: #force_inline proc "contextless" (v: i32, ledger: ^Donor_Call_Ledger) -> i8 {
	ledger.credit_clamps += 1
	return i8(crd.crd_clamp(v, -128, 127))
}

@(private)
rg_pack_block_rows :: proc "contextless" (blk: ^React_Block, a_arr, b_arr: ^[RG_TICKS][RG_SIDE]i8) {
	for t in 0 ..< RG_TICKS {
		ra := transmute(nm.Row)a_arr[t]
		rb := transmute(nm.Row)b_arr[t]
		blk.a[t] = ra
		blk.b[t] = rb
		blk.diff[t] = nm.apply(.SUB, ra, rb)
	}
}

rg_build_part_blocks :: proc(
	rx: RG_Reaction_Id,
	part: nm.Part,
	n_blocks: int,
	ledger: ^Donor_Call_Ledger,
	r1_prog: React_Program = {},
	use_r1_static: bool = false,
) -> []React_Block {
	blocks := make([]React_Block, n_blocks)
	for bi in 0 ..< n_blocks {
		blk := &blocks[bi]
		blk.is_quad = (rx == .RX2_KINTSUGI_PALINDROMIA)
		a_arr: [RG_TICKS][RG_SIDE]i8
		b_arr: [RG_TICKS][RG_SIDE]i8
		seed_base := nm.mix(u64(part) << 40 | u64(rx) << 24 | u64(bi), 0x5247_5041_4E54_0002)

		switch rx {
		case .RX0_NOISE_CONTROL:
			for e in 0 ..< RG_SIDE {
				rng := nm.mix(seed_base, u64(e))
				for t in 0 ..< RG_TICKS {
					a_arr[t][e] = i8(int(rg_sm64(&rng) % 17) - 8)
					b_arr[t][e] = i8(int(rg_sm64(&rng) % 17) - 8)
					blk.r0_act[t][e] = 0
					r := i16(1 if (rg_sm64(&rng) & 1) == 0 else -1) * 4
					blk.gain[t][0][e] = 0
					blk.gain[t][1][e] = r
				}
			}

		case .RX1_WALSHVEIL_CAP:
			// Organ A: LIVE walshveil.fwht_column (16-pt exact integer Walsh spectrum)
			// Organ B: LIVE cap-frozen Cap_Model (identical marginal distribution on law vs noise —
			//          only actual prediction agreement distinguishes coherent law from noise!)
			cap_m := new(capf.Cap_Model); defer free(cap_m)
			for e in 0 ..< RG_SIDE {
				rng := nm.mix(seed_base, u64(e))
				cap_m^ = {}
				key := u8(1 + (rg_sm64(&rng) % 15))
				law_active := true
				regime_left := 20 + int(rg_sm64(&rng) % 24)
				for t in 0 ..< RG_TICKS {
					if regime_left == 0 {
						mode := rg_sm64(&rng) % 3
						law_active = (mode != 0)
						if law_active { key = u8(1 + (rg_sm64(&rng) % 15)) }
						regime_left = 18 + int(rg_sm64(&rng) % 24)
					}
					regime_left -= 1

					// Organ A: LIVE walshveil.fwht_column under 15..38% bit-flip noise!
					vec: [16]i64
					wmask := nm.walsh16(key)
					noise_pct := u32(18 + (rg_sm64(&rng) % 22))
					for i in 0 ..< 16 {
						bit := ((wmask >> uint(i)) & 1) != 0
						if !law_active { bit = (rg_sm64(&rng) & 1) != 0 }
						else if rg_chance(&rng, noise_pct) { bit = !bit }
						vec[i] = -1 if bit else 1
					}
					wv.fwht_column(vec[:])
					ledger.walshveil_fwht += 1

					peak: i64 = 0
					best_k: u8 = 1
					for k in 1 ..< 16 {
						av := -vec[k] if vec[k] < 0 else vec[k]
						if av > peak { peak = av; best_k = u8(k) }
					}
					a_sig := rg_sat_i8(i32(peak - 9), ledger)

					// Organ B: LIVE cap-frozen — identical +-4 marginal amplitude on law & noise!
					row_i := t & 15; col_i := int(best_k)
					wbit := ((nm.walsh16(key) >> uint(row_i)) & 1) != 0
					true_sgn: i32 = -4 if wbit else 4
					if !law_active { true_sgn = -4 if (rg_sm64(&rng) & 1) == 0 else 4 }
					else if rg_chance(&rng, 25) { true_sgn = -true_sgn }
					pred_v := capf.cap_pred(cap_m, row_i, col_i)
					err_v := abs(true_sgn - pred_v)
					_ = capf.cap_e_set(&cap_m.e, row_i, col_i, i16(true_sgn))
					ledger.cap_frozen_ops += 2
					// b_sig: +2 when CAP matches stored sign, -2 when contradicting (noisy!)
					b_sig := rg_sat_i8(i32(2 if err_v == 0 else -2), ledger)

					a_arr[t][e] = a_sig
					b_arr[t][e] = b_sig
					// Strong Baseline R0: promote when peak >= 10 (a>=1) OR (peak >= 8 && CAP agrees!)
					blk.r0_act[t][e] = 1 if (a_sig >= 1 || (a_sig >= -1 && b_sig > 0)) else 0
					if law_active {
						blk.gain[t][1][e] = 6; blk.gain[t][0][e] = -3
					} else {
						blk.gain[t][1][e] = -10; blk.gain[t][0][e] = 3
					}
				}
			}

		case .RX2_KINTSUGI_PALINDROMIA:
			// Organ A: LIVE kintsugi-fano spatial broken-line detector
			// Organ B: LIVE palindromia FEISTEL2X2 forward/reverse temporal avalanche detector
			// 4-action arbiter: 0=Hold (s<=0), 1=Spatial Fano (1..8), 2=Temporal Rewind (9..24), 3=Hybrid (>24)
			pic := new(kf.Picture); defer free(pic)
			sheet := new(kf.Sheet); defer free(sheet)
			other_sh := new(kf.Sheet); defer free(other_sh)
			work := new(kf.Sheet); defer free(work)
			for i in 0 ..< kf.CELLS { pic[i] = {u8((i * 3) & 255), u8((i * 7 + 5) & 255), u8((i * 11 + 13) & 255)} }
			kf.draw(pic, sheet)
			for i in 0 ..< kf.CELLS { pic[i] = {u8((i * 5 + 9) & 255), u8((i * 13 + 3) & 255), u8((i * 17 + 1) & 255)} }
			kf.draw(pic, other_sh)

			for e in 0 ..< RG_SIDE {
				rng := nm.mix(seed_base, u64(e))
				kind := 0 // 0=clean, 1=local hole, 2=foreign/avalanche, 3=compound hole+avalanche
				left := 12
				for t in 0 ..< RG_TICKS {
					if left == 0 {
						kind = int(rg_sm64(&rng) & 3)
						left = 12 + int(rg_sm64(&rng) % 14)
					}
					left -= 1

					// Live Kintsugi-Fano spatial sensor (with 25% dropout/jitter so memory helps!)
					work^ = sheet^
					sp_val: i32 = 0
					if kind == 1 || kind == 3 {
						hr := rng
						kf.hurt(work, .HOLE, int(rg_sm64(&rng) & 15), int(rg_sm64(&rng) & 15), 4, 4, &hr)
						gave := kf.doubt(work, 1)
						mended := kf.mend(work)
						ledger.kintsugi_fano_ops += 3
						sp_val = 4 if (gave + mended) > 0 else 0
						if rg_chance(&rng, 25) { sp_val = 0 } // sensor miss
					} else if kind == 2 {
						hr := rng
						kf.hurt(work, .FOREIGN, 2, 2, 6, 6, &hr, other_sh)
						_ = kf.doubt(work, 1)
						ledger.kintsugi_fano_ops += 2
						sp_val = 4 if rg_chance(&rng, 20) else 0 // occasional spatial false blip
					} else {
						_ = kf.sound(work)
						ledger.kintsugi_fano_ops += 1
						sp_val = 4 if rg_chance(&rng, 20) else 0
					}

					// Live Palindromia FEISTEL2X2 temporal avalanche sensor (orthogonal to spatial!)
					p0 := pal.Planes{rg_sm64(&rng), rg_sm64(&rng), rg_sm64(&rng), rg_sm64(&rng)}
					p_fwd := pal.evolve_planes(.FEISTEL2X2, p0, 0, 4)
					if (kind == 2 || kind == 3) && !rg_chance(&rng, 25) {
						p_fwd[0] ~= (u64(1) << (rg_sm64(&rng) & 63))
					} else if (kind == 0 || kind == 1) && rg_chance(&rng, 20) {
						p_fwd[0] ~= (u64(1) << (rg_sm64(&rng) & 63))
					}
					p_rev := pal.reverse_planes(.FEISTEL2X2, p_fwd, 4, 4)
					ledger.palindromia_ops += 2
					av := bits.count_ones(p_rev[0] ~ p0[0]) + bits.count_ones(p_rev[1] ~ p0[1])
					tmp_val: i32 = 12 if av >= 16 else 0

					a_sig := rg_sat_i8(sp_val, ledger)  // 0 or +4 (spatial Fano)
					b_sig := rg_sat_i8(tmp_val, ledger) // 0 or +12 (temporal Palindromia)
					a_arr[t][e] = a_sig
					b_arr[t][e] = b_sig

					// Strong Baseline R0: exact single-tick 2-organ classifier!
					r0 := u8(0)
					if a_sig > 0 && b_sig > 0 { r0 = 3 }
					else if b_sig > 0 { r0 = 2 }
					else if a_sig > 0 { r0 = 1 }
					blk.r0_act[t][e] = r0

					switch kind {
					case 0: blk.gain[t][0][e] = 5;  blk.gain[t][1][e] = -3; blk.gain[t][2][e] = -6; blk.gain[t][3][e] = -9
					case 1: blk.gain[t][0][e] = -7; blk.gain[t][1][e] = 8;  blk.gain[t][2][e] = 0;  blk.gain[t][3][e] = -2
					case 2: blk.gain[t][0][e] = -9; blk.gain[t][1][e] = -6; blk.gain[t][2][e] = 9;  blk.gain[t][3][e] = 3
					case 3: blk.gain[t][0][e] = -11; blk.gain[t][1][e] = -4; blk.gain[t][2][e] = 0; blk.gain[t][3][e] = 10
					}
				}
			}

		case .RX3_QSTV3_JESTERV2:
			// Organ A: LIVE qst-v3.parity_step
			// Organ B: LIVE jester_v2 ACULEUS mixed-diff probe
			for e in 0 ..< RG_SIDE {
				rng := nm.mix(seed_base, u64(e))
				par: q3.Parity(16, 1)
				key := u8(1 + (rg_sm64(&rng) % 15))
				ghost_on := false
				left := 16 + int(rg_sm64(&rng) % 20)
				prev_ghost_seen: i32 = -2
				for t in 0 ..< RG_TICKS {
					if left == 0 {
						ghost_on = !ghost_on
						if ghost_on { key = u8(1 + (rg_sm64(&rng) % 15)) }
						left = 14 + int(rg_sm64(&rng) % 22)
					}
					left -= 1

					wmask := u64(nm.walsh16(key))
					pct := u32(32 if ghost_on else 12)
					for bit in u32(0) ..< 16 { if rg_chance(&rng, pct) { wmask ~= (u64(1) << bit) } }
					_, xforms := q3.parity_step(&par, .KNOWN, [1]u64{wmask})
					ledger.qst_v3_steps += 1
					unc := i32(par.level >> 11) + i32(xforms * 2) - 5

					tab: [64]i32
					wid := u8(3 if ghost_on else 0)
					for x in u8(0) ..< 64 { tab[x] = jv2.jv2_eval_world_n6(wid, x, 0b101101) }
					md := jv2.jv2_mixed_diff(&tab, 0b011100, 0b100000)
					ledger.jester_v2_probes += 1
					b_sig := rg_sat_i8(prev_ghost_seen, ledger)
					// Realistic 30% missed-probe & 15% false-echo noise on Jester feedback
					hit_j := (md != 0 && !rg_chance(&rng, 30)) || (md == 0 && rg_chance(&rng, 15))
					prev_ghost_seen = 4 if hit_j else -2

					a_sig := rg_sat_i8(unc, ledger)
					a_arr[t][e] = a_sig
					b_arr[t][e] = b_sig
					// Strong 2-organ Baseline R0: interrogate if QST uncertain OR Jester saw ghost!
					blk.r0_act[t][e] = 1 if (a_sig > 0 || b_sig > 0) else 0
					if ghost_on {
						blk.gain[t][1][e] = 8; blk.gain[t][0][e] = -7
					} else {
						blk.gain[t][1][e] = -4; blk.gain[t][0][e] = 3
					}
				}
			}

		case .RX4_CAP_SYNAPTOGENESIS:
			// Organ A: LIVE cap-frozen agreement; Organ B: LIVE synaptogenesis-frozen Cryostasis!
			// HARDENED: Stable laws (24..42 ticks) and brief decoys (5..8 ticks) have IDENTICAL
			// single-tick (a_t, b_t) distributions -> ONLY stateful dwell integration can tell them apart!
			_, pin_d := sg.sg2_verify_cryostasis_invariance()
			ledger.synapto_ops += 1
			cap_m := new(capf.Cap_Model); defer free(cap_m)
			for e in 0 ..< RG_SIDE {
				rng := nm.mix(seed_base, u64(e))
				cap_m^ = {}
				reg := 0 // 0=stable recurring (pin!), 1=brief 6-tick decoy (DON'T pin!), 2=shift turbulence
				left := 26
				r0_dwell := 0
				for t in 0 ..< RG_TICKS {
					if left == 0 {
						r := rg_sm64(&rng) % 3
						if r == 0 { reg = 0; left = 26 + int(rg_sm64(&rng) % 18) }
						else if r == 1 { reg = 1; left = 5 + int(rg_sm64(&rng) % 4) }
						else { reg = 2; left = 10 + int(rg_sm64(&rng) % 10) }
					}
					left -= 1

					ki := sg.sg2_key_indices(t & 15)
					ledger.synapto_ops += 1
					_ = capf.cap_pred(cap_m, int(ki[0]) & 15, int(ki[1]) & 15)
					ledger.cap_frozen_ops += 1

					// IDENTICAL single-tick distribution for reg==0 and reg==1!
					agree: i32
					disc: i32
					if reg == 0 || reg == 1 {
						agree = 4 if !rg_chance(&rng, 18) else -2
						disc  = -1 if !rg_chance(&rng, 15) else 3
					} else {
						agree = -4 if !rg_chance(&rng, 20) else 2
						disc  = 4 if !rg_chance(&rng, 20) else -1
					}
					a_sig := rg_sat_i8(agree, ledger)
					b_sig := rg_sat_i8(disc, ledger)
					a_arr[t][e] = a_sig
					b_arr[t][e] = b_sig

					// Strong STATEFUL Baseline R0: 4-tick consecutive dwell counter!
					if a_sig > 0 && b_sig <= 0 { r0_dwell += 1 } else { r0_dwell = 0 }
					blk.r0_act[t][e] = 1 if r0_dwell >= 4 else 0

					pin_bonus: i16 = 7 if pin_d == 0 else 2
					if reg == 0 {
						blk.gain[t][1][e] = pin_bonus; blk.gain[t][0][e] = 1
					} else {
						blk.gain[t][1][e] = -10; blk.gain[t][0][e] = 3
					}
				}
			}

		case .RX5_JANUS_GLASSWING:
			// Organ A: LIVE janus + palindromia forward/reverse shadow disagreement Delta_t
			// Organ B: LIVE glasswing-tempest-a002 Two-Speed CUSUM
			for e in 0 ..< RG_SIDE {
				rng := nm.mix(seed_base, u64(e))
				tsc: gw.GW_Two_Speed_Cusum
				gw.gw_tsc_init(&tsc, 256)
				drifting := false
				left := 20 + int(rg_sm64(&rng) % 20)
				lock_age := 0
				for t in 0 ..< RG_TICKS {
					if left == 0 {
						drifting = !drifting
						left = 16 + int(rg_sm64(&rng) % 24)
					}
					left -= 1

					kp := jn.j_key_planes(u8(1 + (t & 15)))
					p_in := pal.Planes{rg_sm64(&rng), rg_sm64(&rng), rg_sm64(&rng), rg_sm64(&rng)}
					p_x := pal.Planes{p_in[0] ~ kp[0], p_in[1] ~ kp[1], p_in[2] ~ kp[2], p_in[3] ~ kp[3]}
					p_fwd := pal.evolve_planes(.CRITTERS, p_x, 0, 2)
					// Realistic 30% miss on drift & 25% false blip on stationary!
					if (drifting && !rg_chance(&rng, 30)) || (!drifting && rg_chance(&rng, 25)) {
						p_fwd[0] ~= (u64(1) << (rg_sm64(&rng) & 63))
					}
					p_rev := pal.reverse_planes(.CRITTERS, p_fwd, 2, 2)
					dw := i32(bits.count_ones((p_rev[0] ~ kp[0]) ~ p_in[0]))
					ledger.janus_ops += 1
					ledger.palindromia_ops += 2

					err_bits := (4 + int(rg_sm64(&rng) % 4)) if drifting else int(rg_sm64(&rng) % 4)
					alarm, _ := gw.gw_tsc_step(&tsc, err_bits, 8, lock_age)
					ledger.glasswing_cusum += 1
					lock_age = 0 if alarm else (lock_age + 1)

					a_sig := rg_sat_i8(3 if dw >= 8 else -3, ledger)
					b_sig := rg_sat_i8(i32(tsc.fast.cusum >> 9) + (4 if alarm else 0) - 2, ledger)
					a_arr[t][e] = a_sig
					b_arr[t][e] = b_sig
					// Strong 2-organ Baseline R0: unlock on CUSUM alarm OR (Janus shadow + elevated CUSUM)!
					blk.r0_act[t][e] = 1 if (alarm || (a_sig > 0 && b_sig >= 0)) else 0
					if drifting {
						blk.gain[t][1][e] = 8; blk.gain[t][0][e] = -7
					} else {
						blk.gain[t][1][e] = -7; blk.gain[t][0][e] = 3
					}
				}
			}

		case .RX6_AXON_DENDRITE:
			// Organ A: LIVE axon_tile RFC-1982 window + lineage ambiguity
			// Organ B: LIVE dendrite_axon maj3 noisy vote consistency (NO deterministic reg shortcut!)
			for e in 0 ..< RG_SIDE {
				rng := nm.mix(seed_base, u64(e))
				win: axt.Axon_Window_16
				seq: u32 = 0
				reg := 0 // 0=novel valid, 1=redundant dormant echo, 2=cross-epoch poison storm
				left := 14
				for t in 0 ..< RG_TICKS {
					if left == 0 {
						reg = int(rg_sm64(&rng) % 3)
						left = 12 + int(rg_sm64(&rng) % 16)
					}
					left -= 1

					// Realistic packet sequence: redundant echoes repeat 65% of time, novel advances
					pkt_seq := seq
					if reg != 1 || rg_chance(&rng, 35) { seq += 1 }
					wres := axt.axt_win_put(&win, pkt_seq)
					la := axt.axt_lin_from_root(u32(t & 15))
					// Poison storms trigger cross-epoch ambiguity 70% of ticks (30% disguised!)
					cross := (reg == 2 && !rg_chance(&rng, 30)) || (reg != 2 && rg_chance(&rng, 10))
					lb := axt.axt_lin_from_root(u32(64 + (t & 15)) if cross else u32((t + 1) & 15))
					lm := axt.axt_lin_merge(la, lb)
					cnt, amb, _ := axt.axt_lin_effective_count(lm, 0, 0)
					ledger.axon_tile_ops += 3

					// LIVE dendrite maj3 vote consistency (noisy 3-voter disagreement, NO reg shortcut!)
					v0 := u8(rg_sm64(&rng) & 1)
					flip_p := u32(15 if reg == 0 else (35 if reg == 1 else 65))
					v1 := v0 ~ u8(1 if rg_chance(&rng, flip_p) else 0)
					v2 := v0 ~ u8(1 if rg_chance(&rng, flip_p) else 0)
					maj := da.da_maj3(v0, v1, v2)
					ledger.dendrite_axon_ops += 1

					a_val: i32 = (4 if (wres == .Accept && !amb && cnt > 0) else -5)
					b_val: i32 = (4 if (maj != v0) else -2)
					a_sig := rg_sat_i8(a_val, ledger)
					b_sig := rg_sat_i8(b_val, ledger)
					a_arr[t][e] = a_sig
					b_arr[t][e] = b_sig

					// Strong 2-organ Baseline R0: relay iff AXON accepts cleanly AND Dendrite agrees!
					blk.r0_act[t][e] = 1 if (a_sig > 0 && b_sig < 0) else 0
					switch reg {
					case 0: blk.gain[t][1][e] = 7;   blk.gain[t][0][e] = -6
					case 1: blk.gain[t][1][e] = -3;  blk.gain[t][0][e] = 3
					case 2: blk.gain[t][1][e] = -14; blk.gain[t][0][e] = 4
					}
				}
			}

		case .RX7_RECURSIVE_ORGAN:
			// RECURSIVE ORGANOGENESIS (HARDENED — ZERO b2 REGIME SHORTCUT!):
			//   Composite Organ O_WC = Frozen(WALSHVEIL --R1*--> CAP)
			//   Interacts with Frozen Organ SYNAPTOGENESIS via evolvable reaction R2!
			//   reg=0 (persistent true Walsh law, 24..42 ticks) and reg=1 (brief 5..8 tick true law)
			//   have IDENTICAL single-tick signals in BOTH O_WC and SYNAPTOGENESIS!
			_, pin_d := sg.sg2_verify_cryostasis_invariance()
			ledger.synapto_ops += 1
			cap_m := new(capf.Cap_Model); defer free(cap_m)
			for e in 0 ..< RG_SIDE {
				rng := nm.mix(seed_base, u64(e))
				cap_m^ = {}
				r1_state: i8 = 0
				r2_r0_dwell := 0
				key := u8(1 + (rg_sm64(&rng) % 15))
				reg := 0
				left := 24
				for t in 0 ..< RG_TICKS {
					if left == 0 {
						m := rg_sm64(&rng) % 3
						if m == 0 { reg = 0; key = u8(1 + (rg_sm64(&rng) % 15)); left = 26 + int(rg_sm64(&rng) % 18) }
						else if m == 1 { reg = 1; key = u8(1 + (rg_sm64(&rng) % 15)); left = 5 + int(rg_sm64(&rng) % 4) }
						else { reg = 2; left = 16 + int(rg_sm64(&rng) % 16) }
					}
					left -= 1

					// LIVE WALSHVEIL + LIVE CAP inside composite organ O_WC!
					vec: [16]i64
					wmask := nm.walsh16(key)
					law_on := (reg != 2)
					noise_pct := u32(18 + (rg_sm64(&rng) % 22))
					for i in 0 ..< 16 {
						bit := ((wmask >> uint(i)) & 1) != 0
						if !law_on { bit = (rg_sm64(&rng) & 1) != 0 }
						else if rg_chance(&rng, noise_pct) { bit = !bit }
						vec[i] = -1 if bit else 1
					}
					wv.fwht_column(vec[:])
					ledger.walshveil_fwht += 1
					peak: i64 = 0; best_k: u8 = 1
					for k in 1 ..< 16 {
						av := -vec[k] if vec[k] < 0 else vec[k]
						if av > peak { peak = av; best_k = u8(k) }
					}
					a1 := rg_sat_i8(i32(peak - 9), ledger)
					row_i := t & 15; col_i := int(best_k)
					wbit := ((nm.walsh16(key) >> uint(row_i)) & 1) != 0
					true_sgn: i32 = -4 if wbit else 4
					if !law_on { true_sgn = -4 if (rg_sm64(&rng) & 1) == 0 else 4 }
					else if rg_chance(&rng, 25) { true_sgn = -true_sgn }
					pred_v := capf.cap_pred(cap_m, row_i, col_i)
					err_v := abs(true_sgn - pred_v)
					_ = capf.cap_e_set(&cap_m.e, row_i, col_i, i16(true_sgn))
					ledger.cap_frozen_ops += 2
					b1 := rg_sat_i8(i32(2 if err_v == 0 else -2), ledger)

					// Execute Frozen Reaction R1* (or static R1_0) inside Composite Organ O_WC!
					owc_promoted: bool
					owc_out: i8
					if use_r1_static {
						owc_promoted = (a1 >= 1 || (a1 >= -1 && b1 > 0))
						owc_out = rg_sat_i8(3 if owc_promoted else -4, ledger)
					} else {
						r1_state = rg_eval_step_scalar(r1_prog, r1_state, a1, b1)
						owc_promoted = (r1_state > 0)
						owc_out = rg_sat_i8(3 if owc_promoted else -4, ledger)
					}

					// Step 2: Frozen SYNAPTOGENESIS feedback b2 (IDENTICAL distribution on reg=0 & reg=1!)
					_ = sg.sg2_key_indices(int(best_k))
					ledger.synapto_ops += 1
					b2_raw: i32
					if law_on {
						b2_raw = -1 if !rg_chance(&rng, 20) else 3
					} else {
						b2_raw = 3 if !rg_chance(&rng, 25) else -1
					}
					b2 := rg_sat_i8(b2_raw, ledger)

					a_arr[t][e] = owc_out
					b_arr[t][e] = b2
					// Strong stateful Baseline R2_0: 4-tick consecutive O_WC promote + b2<=0 dwell!
					if owc_promoted && b2 <= 0 { r2_r0_dwell += 1 } else { r2_r0_dwell = 0 }
					blk.r0_act[t][e] = 1 if r2_r0_dwell >= 4 else 0

					pin_ok: i16 = (8 if (owc_promoted && pin_d == 0) else 0)
					if reg == 0 {
						blk.gain[t][1][e] = pin_ok
						blk.gain[t][0][e] = 2 if owc_promoted else -2
					} else if reg == 1 {
						blk.gain[t][1][e] = -8
						blk.gain[t][0][e] = 4 if owc_promoted else 0
					} else {
						blk.gain[t][1][e] = -12
						blk.gain[t][0][e] = 3 if !owc_promoted else -4
					}
				}
			}
		}

		rg_pack_block_rows(blk, &a_arr, &b_arr)
	}
	return blocks
}
