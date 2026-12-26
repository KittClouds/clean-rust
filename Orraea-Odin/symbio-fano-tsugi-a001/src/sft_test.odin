package sft_a001

import "core:mem"
import "core:testing"
import ht  "../../holotsugi/src"
import kf  "../../kintsugi-fano/src"
import pal "../../palindromia/src"
import tb  "../../tubulina/src"
import tb2 "../../tubulina-v2/src"
import da  "../../dendrite_axon/src"
import axt "../../axon_tile/src"

@(test)
test_sft_abi_zero_alloc_and_live_donors :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Sft_Receipt_64), 64)
	testing.expect_value(t, align_of(Sft_Receipt_64), 64)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }
	base := track.total_allocation_count

	// 1. Live HOLOTSUGI holographic superposition + regrow + doubt!
	s1 := ht.sow(0x5A)
	s2 := ht.add(s1, 0xA5) // 0x5A ^ 0xA5 = 0xFF
	v2, ok2 := ht.read(s2)
	testing.expect(t, ok2 && v2 == 0xFF, "holotsugi holographic add exact")
	w, st, _ := ht.regrow(s1, ht.Cells(0x0000_0000_007F_FFFF)) // 23 erased cells == SAFE!
	vr, okr := ht.read(w)
	testing.expect(t, st == 0 && okr && vr == 0x5A, "holotsugi SAFE=23 regrow exact")

	// 2. Live KINTSUGI-FANO draw + hurt + heal!
	pic: kf.Picture; pic[0] = {11, 22, 33}
	ks: kf.Sheet; kf.draw(&pic, &ks)
	rng := u64(0x1234)
	kf.hurt(&ks, .HOLE, 0, 0, 10, 10, &rng)
	_, _ = kf.heal(&ks)
	testing.expect(t, kf.sound(&ks) && ks[0].v[0] == 11 && ks[0].v[1] == 22 && ks[0].v[2] == 33, "kintsugi-fano heal exact")

	// 3. Live PALINDROMIA exact time-rewind!
	orig_p, okp := pal.origin_index_to_planes(42)
	testing.expect(t, okp, "origin valid")
	ev_p := pal.evolve_planes(.BBM, orig_p, 0, 4)
	testing.expect(t, pal.reverse_planes(.BBM, ev_p, 4, 4) == orig_p, "palindromia rewind exact")

	// 4. Live TUBULINA-V2 microtubule syndrome time-rewind repair (ZERO backup copy!)
	cl: tb.Lattice; cl[0] = 0x1234_5678_9ABC_DEF0
	dm := cl; g := tb2.log_init(&dm)
	for tk in 1 ..< 17 {
		tb2.best_rule_run(&cl, 1)
		_ = tb2.log_step(&g, &dm) // notes live lattice (zero clean copy needed!)
		if tk == 9 { dm[3] ~= u64(1) << 17 } // flip AFTER tick-9 note -> avalanches through tick 16!
	}
	rep := tb2.log_repair(&g, &dm)
	testing.expect(t, rep.ok && rep.count == 1 && dm == cl, "tubulina-v2 rewind repair exact")

	// 5. Live Axon_Live_Bus + Axon_Event_64 CRC32 catch!
	bus: da.Axon_Live_Bus; da.da_bus_reset(&bus)
	testing.expect(t, da.da_bus_graft(&bus, 0, 1), "graft ok")
	ev := axt.Axon_Event_64{src_id = 0, dst_id = 1, payload = {42, 7}}
	axt.axt_seal_event(&ev)
	testing.expect(t, axt.axt_verify_event(&ev), "crc valid")
	ev.payload[0] ~= 1
	testing.expect(t, !axt.axt_verify_event(&ev), "crc catches bit flip")

	testing.expect_value(t, track.total_allocation_count - base, 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}
