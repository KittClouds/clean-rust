package reality_sigma

import "core:mem"
import "core:testing"

@(test)
test_zero_alloc_and_block_isolation :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	a, b: Sigma_Block
	sigma_block_init(&a, .Cap, .Wide, 8, 1001, 0xAAAA)
	sigma_block_init(&b, .Bounded, .Wide, 8, 2002, 0xBBBB)

	sa: u32 = 0x1234_5678
	sb: u32 = 0x8765_4321
	for i in 0 ..< 10000 {
		x := u32(i * 2654435761)
		_, _, _, _ = sigma_block_step_native(&a, x, (i & 1) != 0, (i % 5) == 0, u8(i & 1), &sa, sigma_rng_next(&sa))
		if i < 500 {
			_, _, _, _ = sigma_block_step_native(&b, x ~ 0xFFFF_0000, (i & 3) == 0, false, u8((i + 1) & 1), &sb, sigma_rng_next(&sb))
		}
	}
	testing.expect_value(t, a.counters.budget_viols, u32(0))
	testing.expect_value(t, b.counters.budget_viols, u32(0))
	testing.expect(t, a.core.credit >= 0)
	testing.expect(t, b.core.credit >= 0)
	testing.expect(t, a.core.tick == 10000 && b.core.tick == 500)
	testing.expect(t, sigma_block_state_digest64(&a.core) != sigma_block_state_digest64(&b.core))
	testing.expect_value(t, track.total_allocation_count, 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)

	// Reset leaves policy/mode/delay intact and bumps epoch!
	sigma_block_reset(&b, 3003)
	testing.expect_value(t, b.core.epoch, u32(1))
	testing.expect_value(t, b.core.tick, u32(0))
	testing.expect_value(t, b.core.n_slots, u8(0))
	testing.expect_value(t, b.core.policy, u8(Obs_Policy.Bounded))
}

@(test)
test_q8_conservation_and_edge_excitations :: proc(t: ^testing.T) {
	// Zero excitation: never fires, residual stays 0!
	r: u32 = 0
	for _ in 0 ..< 1000 {
		testing.expect_value(t, sigma_pulse_q8(&r, 0, 0), u32(0))
		testing.expect_value(t, r, u32(0))
	}
	// Max inherited excitation p=255 with dither j in [0..255]: exact conservation every tick!
	rng: u32 = 1009 + 255
	r = 0
	spikes: u64 = 0
	sum_p: u64 = 0
	for _ in 0 ..< 65536 {
		j := sigma_rng_next(&rng) & 255
		spikes += u64(sigma_pulse_q8(&r, 255, j))
		sum_p += 255
		testing.expect(t, sigma_verify_q8_conservation(spikes, sum_p, 0, r, true))
	}
	// Dithered residual can exceed 255 (up to 510) but never > 510.
	r = 510
	bit := sigma_pulse_q8(&r, 255, 255)
	testing.expect_value(t, bit, u32(1))
	testing.expect_value(t, r, u32(509))
	// Non-zero initial residual conservation!
	r = 123
	spikes = 0
	sum_p = 0
	for _ in 0 ..< 4096 {
		spikes += u64(sigma_pulse_q8(&r, 137, 0))
		sum_p += 137
		testing.expect(t, sigma_verify_q8_conservation(spikes, sum_p, 123, r, false))
	}
}

@(test)
test_adversarial_ties_saturation_and_budget :: proc(t: ^testing.T) {
	blk: Sigma_Block
	sigma_block_init(&blk, .Cap, .Grow, 8, 42)
	// Force two slots equidistant from query z = 0b1100 (both dist = 2): lowest slot (0) must win!
	blk.core.keys[0] = 0b0000
	blk.core.keys[1] = 0b1111
	blk.core.slot_gen[0] = 1
	blk.core.slot_gen[1] = 2
	blk.core.n_slots = 2
	blk.core.next_gen = 3
	s, rec := sigma_bank_observe(&blk.core, 0b1100, .Grow)
	testing.expect_value(t, s, u8(0))
	testing.expect(t, !rec)

	// Counter saturation at +7 and -7! (Query near slot 0's key, or fill/check returned slot.)
	k_sat, _ := sigma_bank_observe(&blk.core, 0xFFFF_FFFF, .Grow)
	testing.expect(t, k_sat == 2)
	for _ in 0 ..< 20 {
		ks, _ := sigma_bank_observe(&blk.core, 0xFFFF_FFFF, .Grow)
		testing.expect_value(t, ks, k_sat)
		_ = sigma_apply_association(&blk.core, k_sat, 1, .Grow)
	}
	testing.expect_value(t, blk.core.votes[k_sat], i8(7))
	testing.expect_value(t, blk.core.traces[k_sat][31], i8(7))
	for _ in 0 ..< 20 {
		_ = sigma_apply_association(&blk.core, k_sat, 0, .Grow)
	}
	testing.expect_value(t, blk.core.votes[k_sat], i8(-7))

	// Exhausted credit forces N=2 even when disagreement == 32!
	w_max := [2]u32{0x0000_0000, 0xFFFF_FFFF}
	_, _, n, d, ok := sigma_block_observe_words(&blk, w_max[:], 0, true)
	testing.expect_value(t, d, u8(32))
	testing.expect_value(t, n, u8(2))
	testing.expect(t, ok)
	testing.expect_value(t, blk.core.credit, i32(7)) // 0 + (9 - 2) = 7!
	// Now credit == 7 allows exactly one N=16 burst!
	w16 := [16]u32{0, 0xFFFF_FFFF, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}
	_, _, n2, _, ok2 := sigma_block_observe_words(&blk, w16[:], 0, true)
	testing.expect_value(t, n2, u8(16))
	testing.expect(t, ok2)
	testing.expect_value(t, blk.core.credit, i32(0))

	// Exhausted prototype capacity: recruit 16 slots, 17th unfamiliar word must NOT overflow!
	blk2: Sigma_Block
	sigma_block_init(&blk2, .Fixed_9, .Grow, 8, 99)
	for i in 0 ..< 16 {
		// Distinct 32-bit patterns spaced by >= 16 bits using Walsh/bit blocks
		pat := u32(i * 0x0F0F_0F0F) ~ u32((i & 1) * 0xFFFF_0000)
		_, _ = sigma_bank_observe(&blk2.core, pat, .Grow)
	}
	testing.expect(t, blk2.core.n_slots <= SIGMA_BANK_CAP)
	s17, rec17 := sigma_bank_observe(&blk2.core, 0x5555_AAAA, .Grow)
	testing.expect(t, s17 < SIGMA_BANK_CAP)
	testing.expect(t, !rec17 || blk2.core.n_slots <= SIGMA_BANK_CAP)
}

@(test)
test_delayed_gen_stale_dup_and_checkpoint_replay :: proc(t: ^testing.T) {
	blk: Sigma_Block
	sigma_block_init(&blk, .Cap, .Wide, 8, 777, 0xCAFE, true)

	// Recruit slot 0 (gen 1) and enqueue pending feedback while recruiting slot 1!
	k0, rec0 := sigma_bank_observe(&blk.core, 0x0000_0000, .Wide)
	testing.expect(t, rec0 && k0 == 0 && blk.core.slot_gen[0] == 1)
	gen0 := blk.core.slot_gen[0]
	testing.expect(t, sigma_queue_push(&blk.core, 0, 1))
	k1, rec1 := sigma_bank_observe(&blk.core, 0xFFFF_FFFF, .Wide)
	testing.expect(t, rec1 && k1 == 1 && blk.core.slot_gen[1] == 2)

	// Checkpoint mid-queue!
	buf: [SIGMA_CKPT_BYTES]u8
	testing.expect(t, sigma_checkpoint(&blk, buf[:]))

	// Corrupt 1 byte -> restore MUST fail cleanly!
	bad := buf
	bad[100] ~= 0x01
	dummy: Sigma_Block
	testing.expect(t, !sigma_restore(&dummy, bad[:]))
	testing.expect(t, !sigma_restore(&dummy, buf[:100]))

	// Repeated restore gives exact identical state!
	r1, r2: Sigma_Block
	testing.expect(t, sigma_restore(&r1, buf[:]))
	testing.expect(t, sigma_restore(&r2, buf[:]))
	testing.expect_value(t, sigma_block_state_digest64(&r1.core), sigma_block_state_digest64(&r2.core))

	// Replace slot 0 -> queued feedback with old gen0 MUST be rejected as STALE!
	sigma_bank_replace_slot(&r1.core, 0, 0xAAAA_5555, &r1.counters)
	testing.expect(t, r1.core.slot_gen[0] != gen0)
	e, ok := sigma_queue_pop(&r1.core)
	testing.expect(t, ok)
	st := sigma_apply_delayed_entry(&r1.core, e, .Wide, &r1.counters)
	testing.expect_value(t, st, TEACH_STATUS_STALE)
	testing.expect_value(t, r1.core.votes[0], i8(0))
	testing.expect_value(t, r1.counters.stale_rejected, u32(1))

	// Duplicate feedback rejection via sigma_teach_tagged!
	cur_g := r1.core.slot_gen[0]
	testing.expect_value(t, sigma_teach_tagged(&r1.core, 0, 1, cur_g, 5, .Wide, &r1.counters), TEACH_STATUS_APPLIED)
	testing.expect_value(t, sigma_teach_tagged(&r1.core, 0, 1, cur_g, 5, .Wide, &r1.counters), TEACH_STATUS_DUP)
	testing.expect_value(t, sigma_teach_tagged(&r1.core, 0, 1, cur_g, 4, .Wide, &r1.counters), TEACH_STATUS_DUP)
	testing.expect_value(t, r1.core.votes[0], i8(1))

	// Mid-queue identical replay continuation!
	r3: Sigma_Block
	testing.expect(t, sigma_restore(&r3, buf[:]))
	s_a: u32 = 9999
	s_b: u32 = 9999
	for i in 0 ..< 50 {
		pa, ka, na, ta := sigma_block_step_native(&r2, u32(i * 17), (i & 1) == 0, false, u8(i & 1), &s_a, sigma_rng_next(&s_a))
		pb, kb, nb, tb := sigma_block_step_native(&r3, u32(i * 17), (i & 1) == 0, false, u8(i & 1), &s_b, sigma_rng_next(&s_b))
		testing.expect(t, pa == pb && ka == kb && na == nb && ta == tb)
	}
	testing.expect_value(t, sigma_block_state_digest64(&r2.core), sigma_block_state_digest64(&r3.core))

	// Gen wraparound skips 0!
	r3.core.next_gen = 65535
	sigma_bank_replace_slot(&r3.core, 0, 123)
	testing.expect_value(t, r3.core.slot_gen[0], u16(65535))
	sigma_bank_replace_slot(&r3.core, 0, 456)
	testing.expect_value(t, r3.core.slot_gen[0], u16(1))

	// Packed-512 density helper preserves keys, votes, credit, slot_gen!
	p512 := sigma_pack_512(&r3.core)
	testing.expect_value(t, p512.credit, r3.core.credit)
	testing.expect_value(t, p512.slot_gen[0], r3.core.slot_gen[0])
	testing.expect_value(t, p512.keys[1], r3.core.keys[1])

	// Bus frame round-trip fields
	bf := sigma_block_emit_bus_frame(&r3, 0, 0)
	testing.expect_value(t, bf.src_tile, SIGMA_TILE_ID)
	testing.expect_value(t, bf.magic, SIGMA_POLICY_ID)
}
