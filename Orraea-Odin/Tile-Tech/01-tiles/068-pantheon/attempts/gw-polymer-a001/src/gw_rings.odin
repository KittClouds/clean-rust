package pantheon_gw_polymer

// ============================================================================
// Topology 4: Temporal Delay-Series & Recurrent Feedback Rings
//   RING_DELAY_24B : [u_t, u_{t-1}, u_{t-2}] -> u_t[a] ^ u_{t-2}[b] (100%)
//   RING_RAW_FB    : naive y_t = s_t from [u_t, s_{t-1}] (symmetry kill control)
//   RING_DELTA_FB  : latch s_{t-1} + learn flip_t = y_t ^ s_{t-1} (100% 4,096-tick autonomous!)
// ============================================================================

import gw "../../../../glasswing-tempest-a002/src"

gwp_fsm_flip :: #force_inline proc "contextless" (u: u32, is_fsm2: bool) -> u32 {
	b1 := (u >> 1) & 1
	b4 := (u >> 4) & 1
	if !is_fsm2 { return b1 & b4 }
	b6 := (u >> 6) & 1
	return (b1 ~ b4) & b6
}

// Temporal delay-series [u_t, u_{t-1}, u_{t-2}] packed into one 24-bit GW_BoolTensor12
gwp_run_ring_delay_24b :: proc "contextless" (bit_a, bit_b: u8, seed: u64) -> (exact: bool, acc_pm: u32, stateless_pm: u32, work: u64) {
	bt_d, bt_s: gw.GW_BoolTensor12
	rng := Gw_Rng{seed}
	u1, u2: u32
	for t in 0 ..< 2048 {
		u0 := u32(gwp_rng_next(&rng)) & 0xFF
		if t >= 2 {
			bus := u0 | (u1 << 8) | (u2 << 16)
			y := 1 if (((u0 >> uint(bit_a)) ~ (u2 >> uint(bit_b))) & 1) == 1 else -1
			gw.gw_bt12_add(&bt_d, bus, y)
			gw.gw_bt12_add(&bt_s, u0, y)
			work += 48
		}
		u2 = u1; u1 = u0
	}
	_, _, da, db := gwp_best_m1_c2(&bt_d)
	sd := gw.gw_bt12_get_c2_off(&bt_d, int(da), int(db))
	_, _, sa, sb := gwp_best_m1_c2(&bt_s)
	ss := gw.gw_bt12_get_c2_off(&bt_s, int(sa), int(sb))

	rng_t := Gw_Rng{seed ~ 0xDE1A_7E57}
	ok_d: u64 = 0; ok_s: u64 = 0
	u1 = 0; u2 = 0
	for t in 0 ..< 1026 {
		u0 := u32(gwp_rng_next(&rng_t)) & 0xFF
		if t >= 2 {
			bus := u0 | (u1 << 8) | (u2 << 16)
			y := 1 if (((u0 >> uint(bit_a)) ~ (u2 >> uint(bit_b))) & 1) == 1 else -1
			pd := gwp_pair_bit(bus, da, db) * (1 if sd >= 0 else -1)
			ps := gwp_pair_bit(u0, sa, sb) * (1 if ss >= 0 else -1)
			if pd == y { ok_d += 1 }
			if ps == y { ok_s += 1 }
		}
		u2 = u1; u1 = u0
	}
	return ok_d == 1024, gwp_permille(ok_d, 1024), gwp_permille(ok_s, 1024), work
}

// Killed control: RING_RAW_FB predicts y_t = s_t directly from [u_t, s_{t-1}] (no delta latch).
gwp_run_ring_raw_fb :: proc "contextless" (is_fsm2: bool, seed: u64) -> (acc_pm: u32, work: u64) {
	bt: gw.GW_BoolTensor12
	lut: gw.GW_SupportLut6
	rng := Gw_Rng{seed}
	s_prev: u32 = 0
	for _ in 0 ..< 2048 {
		u := u32(gwp_rng_next(&rng)) & 0xFF
		s_cur := s_prev ~ gwp_fsm_flip(u, is_fsm2)
		bus := u | (s_prev << 8)
		gw.gw_bt12_add(&bt, bus, 1 if s_cur == 1 else -1)
		s_prev = s_cur
		work += 24
	}
	// Propose 6-var support from M1+C2 over active bits 0..8 (symmetry cancellation hides s_{t-1}!)
	vars: [6]u8
	gwp_propose_support_masked(&bt, 9, 6, &vars)
	gw.gw_lut6_init_support(&lut, vars[:], 6)
	rng2 := Gw_Rng{seed ~ 0xF800_0001}
	s_prev = 0
	for _ in 0 ..< 2048 {
		u := u32(gwp_rng_next(&rng2)) & 0xFF
		s_cur := s_prev ~ gwp_fsm_flip(u, is_fsm2)
		bus := u | (s_prev << 8)
		gw.gw_lut6_observe(&lut, bus, 1 if s_cur == 1 else -1)
		s_prev = s_cur
		work += 2
	}
	// Autonomous 4,096-tick closed-loop rollout (NO teacher forcing!)
	rng_t := Gw_Rng{seed ~ 0xF800_7E57}
	s_true: u32 = 0
	s_pred: u32 = 0
	ok_cnt: u64 = 0
	for _ in 0 ..< 4096 {
		u := u32(gwp_rng_next(&rng_t)) & 0xFF
		s_true = s_true ~ gwp_fsm_flip(u, is_fsm2)
		bus := u | (s_pred << 8)
		p := gw.gw_lut6_eval_pm1(&lut, bus)
		s_pred = 1 if p > 0 else 0
		if s_pred == s_true { ok_cnt += 1 }
		work += 1
	}
	return gwp_permille(ok_cnt, 4096), work
}

// Emergent winner: RING_DELTA_FB latches s_{t-1} and learns flip_t = y_t ^ s_{t-1} via M1+C2+SupportLut6.
gwp_run_ring_delta_fb :: proc "contextless" (
	is_fsm2: bool,
	perturb_tick: int, // -1 for clean, >= 0 injects a single 1-bit flip into the latch!
	seed: u64,
) -> (exact: bool, acc_pm: u32, ok_ticks: u32, work: u64) {
	bt: gw.GW_BoolTensor12
	lut: gw.GW_SupportLut6
	rng := Gw_Rng{seed}
	s_prev: u32 = 0
	for _ in 0 ..< 4096 {
		u := u32(gwp_rng_next(&rng)) & 0xFF
		flip := gwp_fsm_flip(u, is_fsm2)
		s_cur := s_prev ~ flip
		gw.gw_bt12_add(&bt, u, 1 if (s_cur ~ s_prev) == 1 else -1)
		s_prev = s_cur
		work += 24
	}
	vars: [6]u8
	gwp_propose_support_masked(&bt, 8, 6, &vars)
	gw.gw_lut6_init_support(&lut, vars[:], 6)
	rng2 := Gw_Rng{seed ~ 0xDE17_0001}
	s_prev = 0
	for _ in 0 ..< 4096 {
		u := u32(gwp_rng_next(&rng2)) & 0xFF
		flip := gwp_fsm_flip(u, is_fsm2)
		s_cur := s_prev ~ flip
		gw.gw_lut6_observe(&lut, u, 1 if (s_cur ~ s_prev) == 1 else -1)
		s_prev = s_cur
		work += 2
	}
	// Autonomous 4,096-tick closed-loop rollout (ZERO teacher forcing!)
	rng_t := Gw_Rng{seed ~ 0xDE17_7E57}
	s_true: u32 = 0
	s_pred: u32 = 0
	ok_cnt: u64 = 0
	for t in 0 ..< 4096 {
		if perturb_tick >= 0 && t == perturb_tick {
			s_pred ~= 1 // 1-bit flip in parity latch without external resync
		}
		u := u32(gwp_rng_next(&rng_t)) & 0xFF
		s_true = s_true ~ gwp_fsm_flip(u, is_fsm2)
		pf := u32(1 if gw.gw_lut6_eval_pm1(&lut, u) > 0 else 0)
		s_pred = s_pred ~ pf
		if s_pred == s_true { ok_cnt += 1 }
		work += 1
	}
	return ok_cnt == 4096, gwp_permille(ok_cnt, 4096), u32(ok_cnt), work
}
