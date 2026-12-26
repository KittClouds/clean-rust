package janus

import "core:mem"
import "core:testing"
import pal "../../palindromia/src"
import q3  "../../qst-v3/src"

@(test)
test_janus_bijection_all_80_organs :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Janus_Receipt_64), 64)
	testing.expect_value(t, align_of(Janus_Receipt_64), 64)
	testing.expect_value(t, size_of(q3.Tracker), 176)

	rng: u64 = 0x1234_5678_9ABC_DEF0
	for oid in 0..<JANUS_ALPHABET {
		o := j_organ_from_id(oid)
		testing.expect_value(t, j_organ_id(o), oid)
		p := j_rand_planes(&rng)
		f := j_fwd(o, p)
		b := j_rev(o, f)
		testing.expect_value(t, b, p)
	}
}

@(test)
test_janus_mitm_and_zero_warm_allocs :: proc(t: ^testing.T) {
	tb := new(J_Mitm_Table)
	defer free(tb)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	base := track.total_allocation_count
	ra := j_run_exp_a(2, tb, 0x1111)
	testing.expect_value(t, track.total_allocation_count - base, 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	testing.expect_value(t, ra.solved_exact, ra.trials)
	testing.expect_value(t, ra.unseen_ok, ra.unseen_tot)
}

@(test)
test_janus_repair_and_traps :: proc(t: ^testing.T) {
	tb := new(J_Mitm_Table)
	defer free(tb)

	// Single-organ unannounced fault: JANUS_SHADOW repairs 100% and localizes exact mutated slot!
	rc := j_run_exp_c(2, 1, tb, 0x2222)
	testing.expect_value(t, rc.repaired, rc.trials)
	testing.expect_value(t, rc.loc_exact, rc.trials)
	testing.expect_value(t, rc.unseen_ok, rc.unseen_tot)

	// Lossy bottleneck must NEVER vanish seam disagreement!
	rd0 := j_run_exp_d(0, 0x3333)
	testing.expect_value(t, rd0.zero_seam, u32(0))
	testing.expect(t, rd0.min_seam_sum > 0, "lossy bottleneck must leave nonzero disagreement floor")

	// Noise 8-pair vote must crush 1-pair naive repair!
	rd2 := j_run_exp_d(2, 0x4444)
	rd3 := j_run_exp_d(3, 0x5555)
	testing.expect(t, rd3.exact_unseen > rd2.exact_unseen, "8-pair consensus should outperform corrupted 1-pair")
	testing.expect_value(t, rd3.latent_match, rd3.trials)

	// Also verify palindromia single-step involution used in D2 explanation.
	rng: u64 = 0x7777
	p := j_rand_planes(&rng)
	testing.expect_value(t, pal.evolve_planes(.HPP, pal.evolve_planes(.HPP, p, 0, 1), 0, 1), p)
	testing.expect_value(t, pal.evolve_planes(.BBM, pal.evolve_planes(.BBM, p, 0, 1), 0, 1), p)
}
