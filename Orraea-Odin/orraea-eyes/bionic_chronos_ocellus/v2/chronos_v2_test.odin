package bionic_chronos_v2

import "core:fmt"
import "core:mem"
import "core:testing"
import cr "../src"

@(test)
v2_2d_jeffress_flow_plane :: proc(t: ^testing.T) {
	j: Jeffress_2D
	j2d_reset(&j)
	// Diagonal wavefront: t(x, y) = 10 + 2*x + 1*y => tau_x_q8 = 512, tau_y_q8 = 256!
	for y in 0 ..< cr.RETINA_H {
		for x in 0 ..< cr.RETINA_W {
			ev := cr.Chronos_Event_16{timestamp = u32(10 + 2 * x + y), channel_x = u16(x), channel_y = u16(y), polarity = 1}
			j2d_ingest(&j, &ev)
		}
	}
	tx, ty, ox, oy := j2d_readout(&j)
	testing.expect(t, ox && oy)
	testing.expect_value(t, tx, i32(512))
	testing.expect_value(t, ty, i32(256))
	fmt.printf("V2-I 2D Jeffress: tau_x_q8=%d (exp 512) tau_y_q8=%d (exp 256)\n", tx, ty)
}

@(test)
v2_lif_rstdp_reflex_and_zero_alloc :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	r: RSTDP_Reflex
	rstdp_init(&r)
	// Train neuron 0 to fire on LEFT (0), neuron 1 to fire on RIGHT (1)!
	for ep in 0 ..< 80 {
		dir := u8(ep & 1)
		out := rstdp_step(&r, dir, 0)
		rew := i16(1) if out == dir else i16(-1)
		_ = rstdp_step(&r, dir, rew)
	}
	// Evaluate without reward over 20 trials
	hits := 0
	for ep in 0 ..< 20 {
		dir := u8(ep & 1)
		if rstdp_step(&r, dir, 0) == dir { hits += 1 }
	}
	testing.expect(t, hits >= 18)
	testing.expect_value(t, track.total_allocation_count, 0)
	fmt.printf("V2-II LIF+R-STDP: hits=%d/20 w=[[%d,%d],[%d,%d]] allocs=0\n",
		hits, r.w[0][0], r.w[0][1], r.w[1][0], r.w[1][1])
}

@(test)
v2_multi_target_looming_separation :: proc(t: ^testing.T) {
	// Target 0: pure lateral translation (must NOT lock!)
	// Target 1: radial constant-velocity approach r1=20, r2=25, dt=10 => TTC=40 (MUST lock!)
	// Target 2: receding object (must NOT lock!)
	b1 := [3]cr.Quad_Box{
		{t = 10, left = 10, right = 30, top = 10, bottom = 30},
		{t = 10, left = -20, right = 20, top = -20, bottom = 20},
		{t = 10, left = -30, right = 30, top = -30, bottom = 30},
	}
	b2 := [3]cr.Quad_Box{
		{t = 20, left = 18, right = 38, top = 10, bottom = 30},
		{t = 20, left = -25, right = 25, top = -25, bottom = 25},
		{t = 20, left = -20, right = 20, top = -20, bottom = 20},
	}
	rep := separate_looming_targets(b1[:], b2[:])
	testing.expect_value(t, rep.locked_mask, u8(0b010))
	testing.expect_value(t, rep.kinds[0], cr.MOTION_LATERAL)
	testing.expect_value(t, rep.kinds[1], cr.MOTION_LOOMING)
	testing.expect_value(t, rep.ttc[1], i32(40))
	testing.expect_value(t, rep.kinds[2], cr.MOTION_RECEDING)
	fmt.printf("V2-III Multi-Target: locked_mask=0b010 ttc=[%d,%d,%d]\n", rep.ttc[0], rep.ttc[1], rep.ttc[2])
}
