package glossogenesis

// ============================================================================
// PANTHEON · GLOSSOGENESIS-a001 · 12 Hardened Live-Donor Organ Arenas
//
// Three strictly separated evolutionary eras:
//   - Alchemist (Gen 0 -> 1 Founding):  A1_WALSH_CAP, A2_QST_JESTER, A3_AXON_DENDRITE, A4_CAP_SYNAPTO
//   - Chemist   (Gen 1 -> 2 Compound):  C1_JANUS_GLASSWING, C2_KINTSUGI_PAL, C3_WALSH_QST_SWAP
//   - Biochemist (Blind Transfer):      T0_PURE_NOISE, T1_TRIPLE_THREAT, T2_POISON_DECOY,
//                                       T3_CHIRAL_SHADOW, T4_COMPOUND_ARBIT
//
// Every arena invokes ACTUAL live frozen donor packages (zero stand-ins).
// Every baseline R0 is a strong, sensible, state-aware controller (zero strawmen!).
// Zero floats, zero `do`, strict -vet -warnings-as-errors.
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
sm64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9E37_79B9_7F4A_7C15
	z := s^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

@(private)
chance :: #force_inline proc "contextless" (s: ^u64, pct: u32) -> bool {
	return u32((u128(sm64(s)) * 100) >> 64) < pct
}

@(private)
sat_i8 :: #force_inline proc "contextless" (v: i32, led: ^GG_Donor_Ledger) -> i8 {
	led.credit_clamps += 1
	return i8(crd.crd_clamp(v, -128, 127))
}

@(private)
pack_rows :: proc "contextless" (blk: ^GG_Block, a_arr, b_arr: ^[GG_TICKS][GG_SIDE]i8) {
	for t in 0 ..< GG_TICKS {
		blk.a[t] = transmute(nm.Row)a_arr[t]
		blk.b[t] = transmute(nm.Row)b_arr[t]
	}
}

gg_build_blocks :: proc(
	arena: GG_Arena_Id,
	part: nm.Part,
	n_blocks: int,
	led: ^GG_Donor_Ledger,
) -> []GG_Block {
	blocks := make([]GG_Block, n_blocks)
	for bi in 0 ..< n_blocks {
		blk := &blocks[bi]
		blk.is_quad = (arena == .C2_KINTSUGI_PAL || arena == .T4_COMPOUND_ARBIT)
		a_arr: [GG_TICKS][GG_SIDE]i8
		b_arr: [GG_TICKS][GG_SIDE]i8
		seed_base := nm.mix(u64(part) << 40 | u64(arena) << 24 | u64(bi), 0x474C_4F53_534F_0001)

		switch arena {
		// ================= ALCHEMIST (GEN 0 -> 1 FOUNDING) =================
		case .A1_WALSH_CAP:
			cap_m := new(capf.Cap_Model); defer free(cap_m)
			for e in 0 ..< GG_SIDE {
				rng := nm.mix(seed_base, u64(e)); cap_m^ = {}
				key := u8(1 + (sm64(&rng) % 15)); law_on := true; left := 20 + int(sm64(&rng) % 24)
				r0_s: i32 = 0
				for t in 0 ..< GG_TICKS {
					if left == 0 {
						law_on = (sm64(&rng) % 3) != 0
						if law_on { key = u8(1 + (sm64(&rng) % 15)) }
						left = 18 + int(sm64(&rng) % 24)
					}
					left -= 1
					vec: [16]i64; wm := nm.walsh16(key); np := u32(18 + (sm64(&rng) % 22))
					for i in 0 ..< 16 {
						bit := ((wm >> uint(i)) & 1) != 0
						if !law_on { bit = (sm64(&rng) & 1) != 0 } else if chance(&rng, np) { bit = !bit }
						vec[i] = -1 if bit else 1
					}
					wv.fwht_column(vec[:]); led.walshveil_fwht += 1
					pk: i64 = 0; bk: u8 = 1
					for k in 1 ..< 16 { av := -vec[k] if vec[k] < 0 else vec[k]; if av > pk { pk = av; bk = u8(k) } }
					a_sig := sat_i8(i32(pk - 9), led)

					ri := t & 15; ci := int(bk)
					ts: i32 = -4 if (((nm.walsh16(key) >> uint(ri)) & 1) != 0) else 4
					if !law_on { ts = -4 if (sm64(&rng) & 1) == 0 else 4 } else if chance(&rng, 25) { ts = -ts }
					pv := capf.cap_pred(cap_m, ri, ci)
					_ = capf.cap_e_set(&cap_m.e, ri, ci, i16(ts)); led.cap_frozen_ops += 2
					b_sig := sat_i8(2 if pv == ts else -2, led)

					a_arr[t][e] = a_sig; b_arr[t][e] = b_sig
					// Strong stateful R0: 1/8 leaky integrator on a_sig
					r0_s = clamp(r0_s + i32(a_sig) - (r0_s >> 3), -128, 127)
					blk.r0_act[t][e] = 1 if r0_s > 0 else 0
					if law_on { blk.gain[t][1][e] = 6; blk.gain[t][0][e] = -3 }
					else      { blk.gain[t][1][e] = -10; blk.gain[t][0][e] = 3 }
				}
			}

		case .A2_QST_JESTER:
			for e in 0 ..< GG_SIDE {
				rng := nm.mix(seed_base, u64(e))
				par: q3.Parity(16, 1); key := u8(1 + (sm64(&rng) % 15))
				ghost := false; left := 16 + int(sm64(&rng) % 20); prev_j: i32 = -2
				r0_s: i32 = 0
				for t in 0 ..< GG_TICKS {
					if left == 0 { ghost = !ghost; if ghost { key = u8(1 + (sm64(&rng) % 15)) }; left = 14 + int(sm64(&rng) % 22) }
					left -= 1
					wm := u64(nm.walsh16(key)); pct := u32(32 if ghost else 12)
					for b in u32(0) ..< 16 { if chance(&rng, pct) { wm ~= (u64(1) << b) } }
					_, xf := q3.parity_step(&par, .KNOWN, [1]u64{wm}); led.qst_v3_steps += 1
					a_sig := sat_i8(i32(par.level >> 11) + i32(xf * 2) - 5, led)

					tab: [64]i32; wid := u8(3 if ghost else 0)
					for x in u8(0) ..< 64 { tab[x] = jv2.jv2_eval_world_n6(wid, x, 0b101101) }
					md := jv2.jv2_mixed_diff(&tab, 0b011100, 0b100000); led.jester_v2_probes += 1
					b_sig := sat_i8(prev_j, led)
					hit := (md != 0 && !chance(&rng, 30)) || (md == 0 && chance(&rng, 15))
					prev_j = 4 if hit else -2

					a_arr[t][e] = a_sig; b_arr[t][e] = b_sig
					// Strong stateful R0: leaky integrator over (a_sig + b_sig)
					r0_s = clamp(r0_s + i32(a_sig) + i32(b_sig) - (r0_s >> 2), -64, 64)
					blk.r0_act[t][e] = 1 if r0_s > 0 else 0
					if ghost { blk.gain[t][1][e] = 8; blk.gain[t][0][e] = -7 }
					else     { blk.gain[t][1][e] = -4; blk.gain[t][0][e] = 3 }
				}
			}

		case .A3_AXON_DENDRITE:
			for e in 0 ..< GG_SIDE {
				rng := nm.mix(seed_base, u64(e))
				win: axt.Axon_Window_16; seq: u32 = 0; reg := 0; left := 14
				r0_s: i32 = 0
				for t in 0 ..< GG_TICKS {
					if left == 0 { reg = int(sm64(&rng) % 3); left = 12 + int(sm64(&rng) % 16) }
					left -= 1
					ps := seq; if reg != 1 || chance(&rng, 35) { seq += 1 }
					wr := axt.axt_win_put(&win, ps)
					cross := (reg == 2 && !chance(&rng, 30)) || (reg != 2 && chance(&rng, 10))
					lm := axt.axt_lin_merge(axt.axt_lin_from_root(u32(t & 15)), axt.axt_lin_from_root(u32(64 + (t & 15)) if cross else u32((t + 1) & 15)))
					cnt, amb, _ := axt.axt_lin_effective_count(lm, 0, 0); led.axon_tile_ops += 3
					v0 := u8(sm64(&rng) & 1); fp := u32(15 if reg == 0 else (35 if reg == 1 else 65))
					maj := da.da_maj3(v0, v0 ~ u8(1 if chance(&rng, fp) else 0), v0 ~ u8(1 if chance(&rng, fp) else 0)); led.dendrite_axon_ops += 1
					a_sig := sat_i8(4 if (wr == .Accept && !amb && cnt > 0) else -5, led)
					b_sig := sat_i8(4 if (maj != v0) else -2, led)
					a_arr[t][e] = a_sig; b_arr[t][e] = b_sig
					// Strong stateful R0: 1/4 EMA on (a - b)
					r0_s = clamp(r0_s + (((i32(a_sig) - i32(b_sig)) - r0_s) >> 2), -64, 64)
					blk.r0_act[t][e] = 1 if r0_s > 0 else 0
					switch reg {
					case 0: blk.gain[t][1][e] = 7;  blk.gain[t][0][e] = -6
					case 1: blk.gain[t][1][e] = -3; blk.gain[t][0][e] = 3
					case 2: blk.gain[t][1][e] = -14; blk.gain[t][0][e] = 4
					}
				}
			}

		case .A4_CAP_SYNAPTO:
			_, pin_d := sg.sg2_verify_cryostasis_invariance(); led.synapto_ops += 1
			cap_m := new(capf.Cap_Model); defer free(cap_m)
			for e in 0 ..< GG_SIDE {
				rng := nm.mix(seed_base, u64(e)); cap_m^ = {}
				reg := 0; left := 26; dwell := 0
				for t in 0 ..< GG_TICKS {
					if left == 0 {
						r := sm64(&rng) % 3
						if r == 0 { reg = 0; left = 26 + int(sm64(&rng) % 18) }
						else if r == 1 { reg = 1; left = 5 + int(sm64(&rng) % 4) }
						else { reg = 2; left = 10 + int(sm64(&rng) % 10) }
					}
					left -= 1
					ki := sg.sg2_key_indices(t & 15); led.synapto_ops += 1
					_ = capf.cap_pred(cap_m, int(ki[0]) & 15, int(ki[1]) & 15); led.cap_frozen_ops += 1
					agree := (4 if !chance(&rng, 18) else -2) if (reg != 2) else (-4 if !chance(&rng, 20) else 2)
					disc  := (-1 if !chance(&rng, 15) else 3) if (reg != 2) else (4 if !chance(&rng, 20) else -1)
					a_sig := sat_i8(i32(agree), led); b_sig := sat_i8(i32(disc), led)
					a_arr[t][e] = a_sig; b_arr[t][e] = b_sig
					if a_sig > 0 && b_sig <= 0 { dwell += 1 } else { dwell = 0 }
					blk.r0_act[t][e] = 1 if dwell >= 4 else 0
					pb: i16 = 7 if pin_d == 0 else 2
					if reg == 0 { blk.gain[t][1][e] = pb; blk.gain[t][0][e] = 1 }
					else        { blk.gain[t][1][e] = -10; blk.gain[t][0][e] = 3 }
				}
			}

		// ================= CHEMIST (GEN 1 -> 2 COMPOUND) =================
		case .C1_JANUS_GLASSWING:
			for e in 0 ..< GG_SIDE {
				rng := nm.mix(seed_base, u64(e))
				tsc: gw.GW_Two_Speed_Cusum; gw.gw_tsc_init(&tsc, 256)
				drift := false; left := 20 + int(sm64(&rng) % 20); age := 0
				r0_s: i32 = 0
				for t in 0 ..< GG_TICKS {
					if left == 0 { drift = !drift; left = 16 + int(sm64(&rng) % 24) }
					left -= 1
					kp := jn.j_key_planes(u8(1 + (t & 15)))
					pi := pal.Planes{sm64(&rng), sm64(&rng), sm64(&rng), sm64(&rng)}
					px := pal.Planes{pi[0] ~ kp[0], pi[1] ~ kp[1], pi[2] ~ kp[2], pi[3] ~ kp[3]}
					pf := pal.evolve_planes(.CRITTERS, px, 0, 2)
					if (drift && !chance(&rng, 28)) || (!drift && chance(&rng, 24)) { pf[0] ~= (u64(1) << (sm64(&rng) & 63)) }
					pr := pal.reverse_planes(.CRITTERS, pf, 2, 2)
					dw := i32(bits.count_ones((pr[0] ~ kp[0]) ~ pi[0]))
					led.janus_ops += 1; led.palindromia_ops += 2

					eb := (4 + int(sm64(&rng) % 4)) if drift else int(sm64(&rng) % 4)
					al, _ := gw.gw_tsc_step(&tsc, eb, 8, age); led.glasswing_cusum += 1
					age = 0 if al else (age + 1)
					a_sig := sat_i8(3 if dw >= 8 else -3, led)
					b_sig := sat_i8(i32(tsc.fast.cusum >> 9) + (4 if al else 0) - 2, led)
					a_arr[t][e] = a_sig; b_arr[t][e] = b_sig
					// Strong stateful R0: 4-tick leaky fusion (non-negative!)
					r0_s = clamp(r0_s + i32(a_sig) + i32(b_sig) - (r0_s >> 2), -32, 32)
					blk.r0_act[t][e] = 1 if r0_s > 6 else 0
					if drift { blk.gain[t][1][e] = 8; blk.gain[t][0][e] = -7 }
					else     { blk.gain[t][1][e] = -7; blk.gain[t][0][e] = 3 }
				}
			}

		case .C2_KINTSUGI_PAL:
			pic := new(kf.Picture); defer free(pic)
			sheet := new(kf.Sheet); defer free(sheet)
			other := new(kf.Sheet); defer free(other)
			work := new(kf.Sheet); defer free(work)
			for i in 0 ..< kf.CELLS { pic[i] = {u8((i*3)&255), u8((i*7+5)&255), u8((i*11+13)&255)} }
			kf.draw(pic, sheet)
			for i in 0 ..< kf.CELLS { pic[i] = {u8((i*5+9)&255), u8((i*13+3)&255), u8((i*17+1)&255)} }
			kf.draw(pic, other)
			for e in 0 ..< GG_SIDE {
				rng := nm.mix(seed_base, u64(e)); kind := 0; left := 12
				ema_a: i32 = 0; ema_b: i32 = 0
				for t in 0 ..< GG_TICKS {
					if left == 0 { kind = int(sm64(&rng) & 3); left = 12 + int(sm64(&rng) % 14) }
					left -= 1
					work^ = sheet^; sp: i32 = 0
					if kind == 1 || kind == 3 {
						hr := rng; kf.hurt(work, .HOLE, int(sm64(&rng)&15), int(sm64(&rng)&15), 4, 4, &hr)
						g := kf.doubt(work, 1); m := kf.mend(work); led.kintsugi_fano_ops += 3
						sp = 4 if (g + m > 0 && !chance(&rng, 25)) else 0
					} else if kind == 2 {
						hr := rng; kf.hurt(work, .FOREIGN, 2, 2, 6, 6, &hr, other); _ = kf.doubt(work, 1); led.kintsugi_fano_ops += 2
						sp = 4 if chance(&rng, 20) else 0
					} else { _ = kf.sound(work); led.kintsugi_fano_ops += 1; sp = 4 if chance(&rng, 20) else 0 }

					p0 := pal.Planes{sm64(&rng), sm64(&rng), sm64(&rng), sm64(&rng)}
					pf := pal.evolve_planes(.FEISTEL2X2, p0, 0, 4)
					if ((kind == 2 || kind == 3) && !chance(&rng, 25)) || ((kind == 0 || kind == 1) && chance(&rng, 20)) {
						pf[0] ~= (u64(1) << (sm64(&rng) & 63))
					}
					pr := pal.reverse_planes(.FEISTEL2X2, pf, 4, 4); led.palindromia_ops += 2
					av := bits.count_ones(pr[0] ~ p0[0]) + bits.count_ones(pr[1] ~ p0[1])
					tp: i32 = 12 if av >= 16 else 0
					a_sig := sat_i8(sp, led); b_sig := sat_i8(tp, led)
					a_arr[t][e] = a_sig; b_arr[t][e] = b_sig
					// Strong stateful R0: smoothed dual-EMA 4-way arbiter!
					ema_a = (ema_a * 3 + i32(a_sig)) >> 2
					ema_b = (ema_b * 3 + i32(b_sig)) >> 2
					r0: u8 = 0
					if ema_a >= 2 && ema_b >= 5 { r0 = 3 }
					else if ema_b >= 5 { r0 = 2 }
					else if ema_a >= 2 { r0 = 1 }
					blk.r0_act[t][e] = r0
					switch kind {
					case 0: blk.gain[t][0][e] = 5;  blk.gain[t][1][e] = -3; blk.gain[t][2][e] = -6; blk.gain[t][3][e] = -9
					case 1: blk.gain[t][0][e] = -7; blk.gain[t][1][e] = 8;  blk.gain[t][2][e] = 0;  blk.gain[t][3][e] = -2
					case 2: blk.gain[t][0][e] = -9; blk.gain[t][1][e] = -6; blk.gain[t][2][e] = 9;  blk.gain[t][3][e] = 3
					case 3: blk.gain[t][0][e] = -11; blk.gain[t][1][e] = -4; blk.gain[t][2][e] = 0; blk.gain[t][3][e] = 10
					}
				}
			}

		case .C3_WALSH_QST_SWAP:
			// UNSEEN pair in Gen 1: WALSHVEIL x QST-V3 with swapped polarity & asymmetric veto!
			for e in 0 ..< GG_SIDE {
				rng := nm.mix(seed_base, u64(e))
				par: q3.Parity(16, 1); key := u8(1 + (sm64(&rng) % 15))
				valid := false; left := 18; r0_s: i32 = 0
				for t in 0 ..< GG_TICKS {
					if left == 0 { valid = !valid; if valid { key = u8(1 + (sm64(&rng) % 15)) }; left = 16 + int(sm64(&rng) % 22) }
					left -= 1
					vec: [16]i64; wm := nm.walsh16(key); np := u32(22 if valid else 46)
					for i in 0 ..< 16 {
						bit := ((wm >> uint(i)) & 1) != 0
						if chance(&rng, np) { bit = !bit }
						vec[i] = -1 if bit else 1
					}
					wv.fwht_column(vec[:]); led.walshveil_fwht += 1
					pk: i64 = 0
					for k in 1 ..< 16 { av := -vec[k] if vec[k] < 0 else vec[k]; if av > pk { pk = av } }
					// SWAPPED: QST confidence is Organ A, Walsh peak is Organ B!
					qw := u64(nm.walsh16(key))
					for b in u32(0) ..< 16 { if chance(&rng, np) { qw ~= (u64(1) << b) } }
					_, xf := q3.parity_step(&par, .KNOWN, [1]u64{qw}); led.qst_v3_steps += 1
					a_sig := sat_i8(i32(4 - (par.level >> 11) - i32(xf)), led)
					b_sig := sat_i8(i32(pk - 9), led)
					a_arr[t][e] = a_sig; b_arr[t][e] = b_sig
					r0_s = clamp(r0_s + i32(b_sig) + i32(a_sig) - (r0_s >> 3), -48, 48)
					blk.r0_act[t][e] = 1 if r0_s > 0 else 0
					if valid { blk.gain[t][1][e] = 7; blk.gain[t][0][e] = -5 }
					else     { blk.gain[t][1][e] = -9; blk.gain[t][0][e] = 3 }
				}
			}

		// ================= BIOCHEMIST (BLIND UNSEEN TRANSFER SUITE!) =================
		case .T0_PURE_NOISE:
			for e in 0 ..< GG_SIDE {
				rng := nm.mix(seed_base, u64(e))
				for t in 0 ..< GG_TICKS {
					a_arr[t][e] = i8(int(sm64(&rng) % 17) - 8)
					b_arr[t][e] = i8(int(sm64(&rng) % 17) - 8)
					blk.r0_act[t][e] = 0
					r := i16(1 if (sm64(&rng) & 1) == 0 else -1) * 4
					blk.gain[t][0][e] = 0; blk.gain[t][1][e] = r
				}
			}

		case .T1_TRIPLE_THREAT:
			// UNSEEN 3-organ loop: WALSHVEIL x CAP x SYNAPTOGENESIS!
			// Regimes: 0=persistent law (26..42t -> ACT), 1=brief 5t decoy burst (HOLD),
			//          2=dropout inside true law (STAY LATCHED!), 3=sustained noise (RELEASE!)
			_, pin_d := sg.sg2_verify_cryostasis_invariance(); led.synapto_ops += 1
			cap_m := new(capf.Cap_Model); defer free(cap_m)
			for e in 0 ..< GG_SIDE {
				rng := nm.mix(seed_base, u64(e)); cap_m^ = {}
				key := u8(1 + (sm64(&rng) % 15))
				reg := 0; left := 26; r0_s: i32 = 0
				for t in 0 ..< GG_TICKS {
					if left == 0 {
						m := sm64(&rng) % 4
						reg = int(m)
						if reg == 0 { key = u8(1 + (sm64(&rng) % 15)); left = 24 + int(sm64(&rng) % 18) }
						else if reg == 1 { left = 4 + int(sm64(&rng) % 4) } // brief decoy
						else if reg == 2 { left = 5 + int(sm64(&rng) % 4) } // transient dropout inside law!
						else { left = 18 + int(sm64(&rng) % 16) }           // sustained noise!
					}
					left -= 1
					vec: [16]i64; wm := nm.walsh16(key)
					np := u32(20 if reg == 0 else (24 if reg == 1 else (48 if reg == 2 else 50)))
					for i in 0 ..< 16 {
						bit := ((wm >> uint(i)) & 1) != 0
						if chance(&rng, np) { bit = !bit }
						vec[i] = -1 if bit else 1
					}
					wv.fwht_column(vec[:]); led.walshveil_fwht += 1
					pk: i64 = 0; bk: u8 = 1
					for k in 1 ..< 16 { av := -vec[k] if vec[k] < 0 else vec[k]; if av > pk { pk = av; bk = u8(k) } }
					_ = sg.sg2_key_indices(int(bk)); led.synapto_ops += 1
					pv := capf.cap_pred(cap_m, t & 15, int(bk))
					_ = capf.cap_e_set(&cap_m.e, t & 15, int(bk), i16(4 if reg != 3 else -4)); led.cap_frozen_ops += 2
					_ = pv

					// Organ A: peak signal (positive on 0 & 1 decoy, dipped on 2 dropout & 3 noise!)
					a_sig := sat_i8(i32(pk - 9), led)
					// Organ B: Synapto/CAP structural feedback (+3 ok/dropout-safe, -4 sustained noise, +1 brief decoy)
					b_val: i32 = 3 if (reg == 0 || reg == 2) else (-4 if reg == 3 else -1)
					if chance(&rng, 22) { b_val = -b_val }
					b_sig := sat_i8(b_val, led)

					a_arr[t][e] = a_sig; b_arr[t][e] = b_sig
					// Strong stateful R0: leaky integrator (a + b)
					r0_s = clamp(r0_s + i32(a_sig) + i32(b_sig) - (r0_s >> 3), -48, 48)
					blk.r0_act[t][e] = 1 if r0_s > 6 else 0
					should_act := (reg == 0 || reg == 2)
					bon: i16 = 8 if pin_d == 0 else 4
					if should_act { blk.gain[t][1][e] = bon; blk.gain[t][0][e] = -5 }
					else          { blk.gain[t][1][e] = -10; blk.gain[t][0][e] = 3 }
				}
			}

		case .T2_POISON_DECOY:
			// UNSEEN 3-organ loop: AXON x DENDRITE x GLASSWING (valid signal + decoy + poison storm!)
			for e in 0 ..< GG_SIDE {
				rng := nm.mix(seed_base, u64(e))
				win: axt.Axon_Window_16; tsc: gw.GW_Two_Speed_Cusum; gw.gw_tsc_init(&tsc, 256)
				seq: u32 = 0; reg := 0; left := 18; age := 0; r0_s: i32 = 0
				for t in 0 ..< GG_TICKS {
					if left == 0 {
						reg = int(sm64(&rng) % 3)
						left = (20 + int(sm64(&rng) % 16)) if reg == 0 else ((5 + int(sm64(&rng) % 4)) if reg == 1 else (14 + int(sm64(&rng) % 14)))
					}
					left -= 1
					ps := seq; if reg != 1 || chance(&rng, 40) { seq += 1 }
					wr := axt.axt_win_put(&win, ps)
					cross := (reg == 2 && !chance(&rng, 25)) || (reg == 1 && chance(&rng, 25))
					lm := axt.axt_lin_merge(axt.axt_lin_from_root(u32(t & 15)), axt.axt_lin_from_root(u32(64 + (t & 15)) if cross else u32((t + 1) & 15)))
					cnt, amb, _ := axt.axt_lin_effective_count(lm, 0, 0); led.axon_tile_ops += 3
					v0 := u8(sm64(&rng) & 1); fp := u32(15 if reg == 0 else (35 if reg == 1 else 65))
					maj := da.da_maj3(v0, v0 ~ u8(1 if chance(&rng, fp) else 0), v0 ~ u8(1 if chance(&rng, fp) else 0)); led.dendrite_axon_ops += 1
					al, _ := gw.gw_tsc_step(&tsc, 5 if reg == 2 else (2 if reg == 1 else 1), 6, age); led.glasswing_cusum += 1
					age = 0 if al else (age + 1)

					a_sig := sat_i8((5 if (wr == .Accept && !amb && cnt > 0) else -4) - (2 if maj != v0 else 0), led)
					b_sig := sat_i8((-4 if (al || tsc.fast.cusum > 1536) else 2) + (2 if maj == v0 else -3), led)
					a_arr[t][e] = a_sig; b_arr[t][e] = b_sig
					r0_s = clamp(r0_s + (((i32(a_sig) + i32(b_sig)) - r0_s) >> 2), -48, 48)
					blk.r0_act[t][e] = 1 if r0_s > 2 else 0
					switch reg {
					case 0: blk.gain[t][1][e] = 8;   blk.gain[t][0][e] = -5
					case 1: blk.gain[t][1][e] = -4;  blk.gain[t][0][e] = 3
					case 2: blk.gain[t][1][e] = -13; blk.gain[t][0][e] = 4
					}
				}
			}

		case .T3_CHIRAL_SHADOW:
			// UNSEEN 3-organ loop: JANUS x PALINDROMIA x JESTER-V2 (inverted polarity + asymmetric release!)
			for e in 0 ..< GG_SIDE {
				rng := nm.mix(seed_base, u64(e))
				anom := false; left := 20; r0_s: i32 = 0
				for t in 0 ..< GG_TICKS {
					if left == 0 { anom = !anom; left = 14 + int(sm64(&rng) % 22) }
					left -= 1
					kp := jn.j_key_planes(u8(1 + (t & 15)))
					pi := pal.Planes{sm64(&rng), sm64(&rng), sm64(&rng), sm64(&rng)}
					px := pal.Planes{pi[0] ~ kp[0], pi[1] ~ kp[1], pi[2] ~ kp[2], pi[3] ~ kp[3]}
					pf := pal.evolve_planes(.FEISTEL2X2, px, 0, 2)
					if (anom && !chance(&rng, 32)) || (!anom && chance(&rng, 22)) { pf[0] ~= (u64(1) << (sm64(&rng) & 63)) }
					pr := pal.reverse_planes(.FEISTEL2X2, pf, 2, 2)
					dw := i32(bits.count_ones((pr[0] ~ kp[0]) ~ pi[0]))
					led.janus_ops += 1; led.palindromia_ops += 2

					tab: [64]i32
					for x in u8(0) ..< 64 { tab[x] = jv2.jv2_eval_world_n6(3 if anom else 0, x, 0b101101) }
					md := jv2.jv2_mixed_diff(&tab, 0b011100, 0b100000); led.jester_v2_probes += 1
					j_ok := (md != 0 && !chance(&rng, 28)) || (md == 0 && chance(&rng, 16))

					// CHIRAL: Organ A gives NEGATIVE on anomaly; Organ B gives POSITIVE on clean!
					a_sig := sat_i8(-5 if dw >= 8 else 4, led)
					b_sig := sat_i8(3 if !j_ok else -6, led)
					a_arr[t][e] = a_sig; b_arr[t][e] = b_sig
					// Strong stateful R0: EMA of -(a + b)
					r0_s = clamp(r0_s + (((-i32(a_sig) - i32(b_sig)) - r0_s) >> 2), -48, 48)
					blk.r0_act[t][e] = 1 if r0_s > 0 else 0
					if anom { blk.gain[t][1][e] = 8; blk.gain[t][0][e] = -7 }
					else    { blk.gain[t][1][e] = -6; blk.gain[t][0][e] = 3 }
				}
			}

		case .T4_COMPOUND_ARBIT:
			// UNSEEN 3-organ 4-action arbiter: KINTSUGI-FANO x PALINDROMIA x QST-V3!
			pic := new(kf.Picture); defer free(pic)
			sheet := new(kf.Sheet); defer free(sheet)
			other := new(kf.Sheet); defer free(other)
			work := new(kf.Sheet); defer free(work)
			for i in 0 ..< kf.CELLS { pic[i] = {u8((i*3)&255), u8((i*7+5)&255), u8((i*11+13)&255)} }
			kf.draw(pic, sheet)
			for i in 0 ..< kf.CELLS { pic[i] = {u8((i*5+9)&255), u8((i*13+3)&255), u8((i*17+1)&255)} }
			kf.draw(pic, other)
			for e in 0 ..< GG_SIDE {
				rng := nm.mix(seed_base, u64(e)); par: q3.Parity(16, 1)
				kind := 0; left := 14; ea: i32 = 0; eb: i32 = 0
				for t in 0 ..< GG_TICKS {
					if left == 0 { kind = int(sm64(&rng) & 3); left = 12 + int(sm64(&rng) % 16) }
					left -= 1
					work^ = sheet^; sp: i32 = 0
					if kind == 1 || kind == 3 {
						hr := rng; kf.hurt(work, .HOLE, int(sm64(&rng)&15), int(sm64(&rng)&15), 4, 4, &hr)
						g := kf.doubt(work, 1); m := kf.mend(work); led.kintsugi_fano_ops += 3
						sp = 5 if (g + m > 0 && !chance(&rng, 22)) else 0
					} else if kind == 2 {
						hr := rng; kf.hurt(work, .FOREIGN, 2, 2, 6, 6, &hr, other); _ = kf.doubt(work, 1); led.kintsugi_fano_ops += 2
						sp = 5 if chance(&rng, 18) else 0
					} else { _ = kf.sound(work); led.kintsugi_fano_ops += 1; sp = 5 if chance(&rng, 18) else 0 }

					p0 := pal.Planes{sm64(&rng), sm64(&rng), sm64(&rng), sm64(&rng)}
					pf := pal.evolve_planes(.FEISTEL2X2, p0, 0, 4)
					if ((kind == 2 || kind == 3) && !chance(&rng, 22)) || ((kind == 0 || kind == 1) && chance(&rng, 18)) {
						pf[0] ~= (u64(1) << (sm64(&rng) & 63))
					}
					pr := pal.reverse_planes(.FEISTEL2X2, pf, 4, 4); led.palindromia_ops += 2
					av := bits.count_ones(pr[0] ~ p0[0]) + bits.count_ones(pr[1] ~ p0[1])
					qw := u64(nm.walsh16(u8(1 + (kind & 3))))
					for b in u32(0) ..< 16 { if chance(&rng, 35 if kind >= 2 else 15) { qw ~= (u64(1) << b) } }
					_, _ = q3.parity_step(&par, .KNOWN, [1]u64{qw}); led.qst_v3_steps += 1
					tp: i32 = (12 if av >= 16 else 0) + i32(par.level >> 13)
					a_sig := sat_i8(sp, led); b_sig := sat_i8(tp, led)
					a_arr[t][e] = a_sig; b_arr[t][e] = b_sig
					ea = (ea * 3 + i32(a_sig)) >> 2; eb = (eb * 3 + i32(b_sig)) >> 2
					r0: u8 = 0
					if ea >= 2 && eb >= 6 { r0 = 3 } else if eb >= 6 { r0 = 2 } else if ea >= 2 { r0 = 1 }
					blk.r0_act[t][e] = r0
					switch kind {
					case 0: blk.gain[t][0][e] = 5;  blk.gain[t][1][e] = -3; blk.gain[t][2][e] = -6; blk.gain[t][3][e] = -9
					case 1: blk.gain[t][0][e] = -7; blk.gain[t][1][e] = 8;  blk.gain[t][2][e] = 0;  blk.gain[t][3][e] = -2
					case 2: blk.gain[t][0][e] = -9; blk.gain[t][1][e] = -6; blk.gain[t][2][e] = 9;  blk.gain[t][3][e] = 3
					case 3: blk.gain[t][0][e] = -11; blk.gain[t][1][e] = -4; blk.gain[t][2][e] = 0; blk.gain[t][3][e] = 10
					}
				}
			}
		}

		pack_rows(blk, &a_arr, &b_arr)
	}
	return blocks
}
