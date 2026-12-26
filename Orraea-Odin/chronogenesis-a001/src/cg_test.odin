package chronogenesis

import "core:mem"
import "core:testing"
import tw  "../../tilewires/src"
import hfm "../../heph-fano-mind-a001/src"
import hts "../../holotsugi/src"
import hq  "../../holotsugi-qst/src"
import vt  "../../vitalis/src"
import hm  "../../homeostasis/src"

@(test)
test_cg_holotsugi_4b_and_8b_exact_donor_parity :: proc(t: ^testing.T) {
	// Prove bit-exact mathematical parity with frozen holotsugi (8 B) & holotsugi-qst (4 B)!
	for v in u32(0) ..< 256 {
		// T2 4-byte parity vs frozen holotsugi-qst `word` + `read`
		w4_cg := cg_ht4_word(v)
		w4_hq := hq.word(u8(v))
		testing.expect(t, w4_cg == w4_hq, "T2 4B sheet must match frozen holotsugi-qst word()")
		dec4, snd4 := cg_ht4_read(w4_cg)
		testing.expect(t, snd4 == 1 && dec4 == v, "T2 4B clean decode must be exact")

		// T3 8-byte parity vs frozen holotsugi `sow`
		lo, hi := cg_ht8_sow(v)
		w8_cg := u64(lo) | (u64(hi) << 32)
		w8_ht := u64(hts.sow(u8(v)))
		testing.expect(t, w8_cg == w8_ht, "T3 8B sheet must match frozen holotsugi sow()")
		dec8, snd8 := cg_ht8_read(lo, hi)
		testing.expect(t, snd8 == 1 && dec8 == v, "T3 8B clean decode must be exact")
	}

	// Prove T2 repairs arbitrary 3-bit flips (d=12 -> 5-bit max) and T3 repairs arbitrary 7-bit flips (d=24 -> 11-bit max)!
	val: u32 = 0xA7
	w0, w1, w2, w3 := cg_mat_store(2, val, 0x41)
	w0 ~= (u32(1) << 2) | (u32(1) << 11) | (u32(1) << 27)
	d2, s2 := cg_mat_load(2, w0, w1, w2, w3, 0x41)
	testing.expect(t, s2 == 1 && d2 == val, "T2 Holotsugi-4B must repair 3 arbitrary bit flips")

	w0, w1, w2, w3 = cg_mat_store(3, val, 0x41)
	w0 ~= (u32(1) << 1) | (u32(1) << 7) | (u32(1) << 19) | (u32(1) << 29)
	w1 ~= (u32(1) << 3) | (u32(1) << 14) | (u32(1) << 25)
	d3, s3 := cg_mat_load(3, w0, w1, w2, w3, 0x41)
	testing.expect(t, s3 == 1 && d3 == val, "T3 Holotsugi-8B must repair 7 arbitrary bit flips")

	// Sanity check frozen vitalis & homeostasis live contracts
	tr: vt.Vitalis_Treasury_64
	vt.vt_mint(&tr, vt.VT_CUR_VITA, 48)
	testing.expect(t, vt.vt_check_conservation(&tr), "Frozen VITALIS conservation live check")
	cor := [1]hm.Hm_Corridor_16{{rho_lo_bp = 1500, rho_hi_bp = 4500}}
	rhos := [1]u32{2500}
	loss, out_c := hm.hm_corridor_loss(rhos[:], cor[:])
	testing.expect(t, loss == 0 && out_c == 0, "Frozen HOMEOSTASIS corridor live check")
}

@(test)
test_cg_conservation_all_scheds_and_zero_leaks :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer {
		testing.expect(t, len(track.allocation_map) == 0, "Zero memory leaks")
		testing.expect(t, len(track.bad_free_array) == 0, "Zero bad frees")
		mem.tracking_allocator_destroy(&track)
	}
	context.allocator = mem.tracking_allocator(&track)

	chip := new(tw.TileChip)
	defer free(chip)
	org: hfm.Hfm_Mind_Organs
	cs := hfm.Conn_Spec{"CRC_D1_W1", 1, 1, 1}
	gr, _, drc := hfm.hfm_build_and_compile_graph(chip, &org, .G_SERPENT_7, cs)
	testing.expect(t, drc, "G_SERPENT_7 DRC ok")

	// Verify ZERO energy conservation violations across all 12 schedulers x all 10 habitats!
	for sc in u32(0) ..< CG_NUM_SCHEDS {
		for hb in u32(0) ..< CG_NUM_HABITATS {
			tk := Cg_Task_32{
				graph_idx  = 0,
				sched_kind = sc,
				mat_kind   = 2,
				habitat    = hb,
				seed_env   = 0x1020_3040 + sc * 7 + hb * 13,
				seed_lrn   = 0x5060_7080 + sc * 11,
				ticks      = CG_TICKS_STD,
				flags      = 0,
			}
			r := cg_run_episode_cpu(sc * 10 + hb, tk, &gr)
			testing.expect(t, (r.cons_viol_dig >> 31) == 0, "Zero energy conservation violations permitted")
			testing.expect(t, r.energy_spent > 0, "Actual executed energy expenditure must be positive")
		}
	}
}
