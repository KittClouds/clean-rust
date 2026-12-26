package chronogenesis_a002

import "core:mem"
import "core:testing"
import "core:math/bits"
import tw  "../../tilewires/src"
import hfm "../../heph-fano-mind-a001/src"
import hts "../../holotsugi/src"
import hq  "../../holotsugi-qst/src"

@(test)
test_al_uniform_corruption_and_holotsugi_habit_parity :: proc(t: ^testing.T) {
	// 1. Verify exact bit-for-bit parity with frozen holotsugi-qst (4 B) & holotsugi (8 B)
	ops: u32 = 0
	for v in u32(0) ..< 256 {
		testing.expect(t, al_ht4_word(v) == hq.word(u8(v)), "T2 4B must match frozen holotsugi-qst")
		lo, hi := al_ht8_sow(v)
		testing.expect(t, (u64(lo) | (u64(hi) << 32)) == u64(hts.sow(u8(v))), "T3 8B must match frozen holotsugi")
	}

	// 2. Verify Fisher-Yates uniform sampling without replacement flips EXACTLY k distinct bits!
	rng: u32 = 0x1234_5678
	for mk in u32(0) ..< AL_NUM_MATERIALS {
		w0, w1, w2, w3: u32
		al_mat_corrupt_uniform(mk, 4, &rng, &w0, &w1, &w2, &w3)
		cnt := bits.count_ones(w0) + bits.count_ones(w1) + bits.count_ones(w2) + bits.count_ones(w3)
		testing.expect(t, cnt == 4, "Uniform Fisher-Yates must flip exactly 4 distinct bits")
	}

	// 3. Verify T2 4B & T3 8B decode acquired physiological habit AND honestly charge 256 ops!
	hab_pack := al_pack_habit(112, 14, 16, 1, 10, 28)
	w0, w1, w2, w3 := al_mat_store(2, hab_pack, 0x41, &ops)
	al_mat_corrupt_uniform(2, 4, &rng, &w0, &w1, &w2, &w3)
	ops_before := ops
	dec, snd := al_mat_load(2, w0, w1, w2, w3, 0x41, &ops)
	testing.expect(t, snd == 1 && dec == (hab_pack & 0xFF), "T2 must recover acquired habit under 4 uniform flips")
	testing.expect(t, ops - ops_before == 256, "T2 Holotsugi decode must honestly bill 256 ops")
}

@(test)
test_al_conservation_all_archs_and_zero_leaks :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer {
		testing.expect(t, len(track.allocation_map) == 0, "Zero leaks")
		testing.expect(t, len(track.bad_free_array) == 0, "Zero bad frees")
		mem.tracking_allocator_destroy(&track)
	}
	context.allocator = mem.tracking_allocator(&track)

	chip := new(tw.TileChip)
	defer free(chip)
	org: hfm.Hfm_Mind_Organs
	cs := hfm.Conn_Spec{"CRC_D1_W1", 1, 1, 1}
	gr, _, drc := hfm.hfm_build_and_compile_graph(chip, &org, .FANO_CYCLIC_21, cs)
	testing.expect(t, drc, "FANO_CYCLIC_21 DRC ok")

	// Zero energy conservation violations across all 11 archs x all 15 habitats + nonzero measured work_ops!
	for ac in u32(0) ..< AL_NUM_ARCHS {
		for hb in u32(0) ..< AL_NUM_HABITATS {
			tk := Al_Task_32{
				graph_idx = 0, arch_kind = ac, mat_kind = 2, habitat = hb,
				seed_env = 0x2026_1225 + ac * 7 + hb * 13,
				seed_lrn = 0x5555_AAAA + ac * 11,
				ticks = AL_TICKS_STD, sub_mode = 0,
			}
			r := al_run_episode_cpu(ac * 15 + hb, tk, &gr)
			testing.expect(t, (r.cons_viol_dig >> 31) == 0, "Zero energy conservation violations")
			testing.expect(t, r.work_ops > 0 && r.energy_spent > 0, "Both measured work_ops and energy must be positive")
		}
	}
}
