package copy_wheel_v2

import "core:fmt"
import "core:math"
import "core:mem"
import "core:testing"
import cw "../src"

@(test)
v2_organ1_coupled_2ch_block_law :: proc(t: ^testing.T) {
	// Coupled (bid_qty, ask_qty) rational dynamical system with denom = 2:
	//   2 * bid[t] = 3 * bid[t-1] - 1 * ask[t-1] + 1 * bid[t-2] + 0 * ask[t-2]
	//   2 * ask[t] = 1 * bid[t-1] + 2 * ask[t-1] - 1 * bid[t-2] + 1 * ask[t-2]
	// Scaled by 2^12 so all 14 terms are exact integers!
	seq: [14][2]i128
	s0 := i128(1 << 12)
	seq[0] = {10 * s0, 7 * s0}
	seq[1] = {13 * s0, 11 * s0}
	for i := 2; i < 14; i += 1 {
		b1, a1 := seq[i - 1][0], seq[i - 1][1]
		b2, a2 := seq[i - 2][0], seq[i - 2][1]
		nb := 3 * b1 - a1 + b2
		na := b1 + 2 * a1 - b2 + a2
		testing.expect_value(t, nb % 2, i128(0))
		testing.expect_value(t, na % 2, i128(0))
		seq[i] = {nb / 2, na / 2}
	}
	law := steal_coupled_2ch_block_law(seq[:10])
	testing.expect(t, law.ok)
	testing.expect_value(t, law.denom, i128(2))
	testing.expect(t, law.m1[0][0] == 3 && law.m1[0][1] == -1 && law.m2[0][0] == 1 && law.m2[0][1] == 0)
	testing.expect(t, law.m1[1][0] == 1 && law.m1[1][1] == 2 && law.m2[1][0] == -1 && law.m2[1][1] == 1)
	// Predict ticks 10..13 bit-exact!
	for i := 10; i < 14; i += 1 {
		pb := (law.m1[0][0] * seq[i - 1][0] + law.m1[0][1] * seq[i - 1][1] + law.m2[0][0] * seq[i - 2][0] + law.m2[0][1] * seq[i - 2][1]) / law.denom
		pa := (law.m1[1][0] * seq[i - 1][0] + law.m1[1][1] * seq[i - 1][1] + law.m2[1][0] * seq[i - 2][0] + law.m2[1][1] * seq[i - 2][1]) / law.denom
		testing.expect_value(t, pb, seq[i][0])
		testing.expect_value(t, pa, seq[i][1])
	}
}

@(test)
v2_organ2_order4_dual_sinusoid_prony :: proc(t: ^testing.T) {
	// Two simultaneous damped sinusoids (liquidity + momentum waves) + small jitter!
	y: [40]f64
	s: u64 = 0x2026_1221_4444
	for i in 0 ..< 40 {
		s = s * 6364136223846793005 + 1
		jit := (f64(s >> 11) / f64(u64(1) << 53) - 0.5) * 0.04
		y[i] = 8.0 * math.pow(0.97, f64(i)) * math.cos(0.45 * f64(i) + 0.3) +
		       6.0 * math.pow(0.95, f64(i)) * math.cos(1.35 * f64(i) + 1.1) + jit
	}
	res := prony_real_order4_theft(y[:], 8, 8.0, 0.15)
	testing.expect(t, res.locked)
	testing.expect(t, res.snr > 20.0)
	testing.expect(t, res.rel_err < 0.05)

	// Pure random noise refused 100/100!
	n_fp := 0
	for _ in 0 ..< 100 {
		yn: [40]f64
		for i in 0 ..< 40 {
			s = s * 6364136223846793005 + 1
			yn[i] = (f64(s >> 11) / f64(u64(1) << 53) - 0.5) * 10.0
		}
		if prony_real_order4_theft(yn[:], 8, 8.0, 0.15).locked {
			n_fp += 1
		}
	}
	testing.expect_value(t, n_fp, 0)
	fmt.printf("V2 Organ II Order-4 Prony (5x5 Jacobi): locked=true snr=%.1f rel_err=%.4f noise_fp=%d/100\n",
		res.snr, res.rel_err, n_fp)
}

@(test)
v2_organ3_resetless_homing_sequence :: proc(t: ^testing.T) {
	thief := cw.make_piton_thief_mealy()
	h := synthesize_homing_sequence(&thief, 6)
	testing.expect(t, h.found)
	// Drop Fang blindly into EVERY unknown starting state q0 in {0,1,2,3} with ZERO reset!
	// Verify observed signature uniquely identifies exact ending state q_end!
	sigs: [4]u64
	ends: [4]u8
	for q0 in 0 ..< 4 {
		q := u8(q0)
		sig: u64 = 0
		for i in 0 ..< int(h.len) {
			a := h.word[i]
			sig = sig * 17 + u64(thief.out[q][a] + 1)
			q = thief.trans[q][a]
		}
		sigs[q0] = sig
		ends[q0] = q
	}
	for i in 0 ..< 4 {
		for j := i + 1; j < 4; j += 1 {
			if sigs[i] == sigs[j] {
				testing.expect_value(t, ends[i], ends[j])
			}
		}
	}
	fmt.printf("V2 Organ III Resetless Homing (Piton Thief): found=true len=%d word=%v\n", h.len, h.word[:h.len])
}

@(test)
v2_organ4_minimax_feint_budget_dp :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	thief := cw.make_piton_thief_mealy()
	m0, ok0 := solve_minimax_feint_dp(&thief, 12, 0, cw.fang_piton_reward)
	m1, ok1 := solve_minimax_feint_dp(&thief, 12, 1, cw.fang_piton_reward)
	m2, ok2 := solve_minimax_feint_dp(&thief, 12, 2, cw.fang_piton_reward)
	testing.expect(t, ok0 && ok1 && ok2)
	testing.expect_value(t, m0.opt_val, i64(36)) // Matches standard DP exactly!
	testing.expect(t, m1.opt_val < m0.opt_val)
	testing.expect(t, m2.opt_val <= m1.opt_val)
	testing.expect_value(t, track.total_allocation_count, 0)
	fmt.printf("V2 Organ IV Minimax Feint DP (H=12): F0=%d F1=%d F2=%d allocs=0\n",
		m0.opt_val, m1.opt_val, m2.opt_val)
}
