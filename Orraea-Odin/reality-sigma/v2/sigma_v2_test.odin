package reality_sigma_v2

import "core:fmt"
import "core:mem"
import "core:testing"
import rs "../src"

@(test)
v2_prime_stride_zero_sync_and_conservation :: proc(t: ^testing.T) {
	res: [rs.SIGMA_WIRES]u16
	v2_init_prime_stride_res(&res)
	// Verify all 32 wires occupy distinct initial mod-32 phases (bijection!).
	seen: u32 = 0
	for w in 0 ..< rs.SIGMA_WIRES {
		seen |= u32(1) << uint(res[w])
	}
	testing.expect_value(t, seen, u32(0xFFFF_FFFF))

	// Zero full-sync ticks on constant weak excitation (p = 13/32)!
	sync_ticks := 0
	sum_p: u64 = 0
	spikes: u64 = 0
	r0 := u64(0)
	for w in 0 ..< rs.SIGMA_WIRES { r0 += u64(res[w]) }
	for _ in 0 ..< 4096 {
		out := rs.sigma_sense_carry_mod32(0, true, &res)
		pop := rs.sigma_pop32(out)
		spikes += u64(pop)
		sum_p += 32 * 13
		if pop == 0 || pop == 32 { sync_ticks += 1 }
	}
	r_end := u64(0)
	for w in 0 ..< rs.SIGMA_WIRES { r_end += u64(res[w]) }
	testing.expect_value(t, spikes * 32 + r_end, sum_p + r0)
	testing.expect_value(t, sync_ticks, 0)
	fmt.printf("V2-I Prime-Stride Carry: 32-wire bijection OK, sync_ticks=%d/4096, exact_mod32_cons=true\n", sync_ticks)
}

@(test)
v2_inflight_shield_zero_alloc :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	blk: rs.Sigma_Block
	rs.sigma_block_init(&blk, .Cap, .Grow, 8, 9001, 9001, true)
	meta: V2_Dual_Meta
	q_slot: [9]u8
	qh := 0; qt := 0; qlen := 0
	rng: u32 = 0x5555_1234
	for _ in 0 ..< 5000 {
		s, _, _ := v2_dual_observe(&blk.core, &meta, rs.sigma_rng_next(&rng), 10, &blk.counters)
		q_slot[qt] = s; qt = (qt + 1) % 9; qlen += 1
		if qlen > 8 {
			v2_dual_release_pin(&meta, q_slot[qh])
			qh = (qh + 1) % 9; qlen -= 1
		}
	}
	// Every slot still pinned must sum to exact qlen (8)!
	pin_sum := 0
	for i in 0 ..< rs.SIGMA_BANK_CAP { pin_sum += int(meta.in_flight[i]) }
	testing.expect_value(t, pin_sum, qlen)
	testing.expect_value(t, blk.counters.stale_rejected, u32(0))
	testing.expect_value(t, track.total_allocation_count, 0)
	fmt.printf("V2-II In-Flight Shield: 5000 steps, pin_sum=%d==qlen, stale=0, repl=%d, allocs=0\n", pin_sum, blk.counters.replacements)
}

@(test)
v2_voi_and_bus_arbiter_composition :: proc(t: ^testing.T) {
	v: V2_VOI_Learner
	v2_voi_init(&v, 9, 4242)
	for i in 0 ..< 200 {
		d := 3 if (i & 1) == 0 else 12
		n := v2_voi_choose(&v, d)
		v2_voi_record(&v, d, n)
		testing.expect(t, v.credit >= 0)
		corr := (n == 16) || (d <= 5)
		v2_voi_feedback(&v, corr, 0)
	}
	testing.expect(t, v.credit >= 0)

	// V2-V: Two completely isolated Sigma_Blocks linked strictly via 64 B Sigma_Block_Bus_64!
	c0: rs.Sigma_Block
	rs.sigma_block_init(&c0, .Cap, .Wide, 8, 707)
	arb: V2_Bus_Arbiter
	rng: u32 = 808
	overridden := 0
	for _ in 0 ..< 64 {
		_, _, _, _ = rs.sigma_block_step_native(&c0, 0xAAAA_5555, true, false, 0, &rng, rs.sigma_rng_next(&rng))
		fr := rs.sigma_block_emit_bus_frame(&c0, 99, 0)
		fr.disagreement = 10
		pred := v2_arbiter_decide(&arb, &fr)
		// Suppose true world flips cell 0's prediction on high disagreement!
		v2_arbiter_teach(&arb, &fr, fr.pred_bit ~ 1)
		if pred != fr.pred_bit { overridden += 1 }
	}
	testing.expect(t, overridden > 40)
	fmt.printf("V2-III/V VOI credit=%d tau_q4=%d | Bus Arbiter overrides=%d/64\n", v.credit, v.tau_q4, overridden)
}
