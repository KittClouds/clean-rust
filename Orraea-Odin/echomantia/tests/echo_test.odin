package echomantia_tests

import cold "../cold"
import gates "../gates"
import echo "../src"
import hidden "../world"
import "core:strings"
import "core:testing"

@(test)
every_measured_gate_passes :: proc(t: ^testing.T) {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	for pass, i in gates.run_all(&b) {
		testing.expectf(t, pass, "EC-G%d", i)
	}
}

@(test)
a_zeroed_receipt_is_unset :: proc(t: ^testing.T) {
	r: echo.Echo_Receipt_64
	testing.expect_value(t, r.status, echo.Echo_Status.UNSET)
}

@(test)
damping_rounds_both_signs_alike :: proc(t: ^testing.T) {
	for x in i32(0) ..< 2000 {
		for s in u8(0) ..< 8 {
			testing.expect_value(t, echo.rshift_sym(-x, s), -echo.rshift_sym(x, s))
		}
	}
	testing.expect_value(t, echo.rshift_sym(24, 4), i32(2))
	testing.expect_value(t, echo.rshift_sym(7, 4), i32(0))
}

@(test)
leapfrog_clamps_and_says_so :: proc(t: ^testing.T) {
	spec := echo.Wave_Spec{law = .LEAPFROG, deg_shift = 2}
	high, sat_high := echo.wave_leapfrog_step(0, 32000, -32000, 0, spec) // 64000 + 32000 - 32000
	low, sat_low := echo.wave_leapfrog_step(0, -32000, 32000, 0, spec)
	calm, sat_calm := echo.wave_leapfrog_step(400, 100, 90, 0, spec) // 200 - 90 + (100 - 100)
	testing.expect(t, high == 32767 && sat_high)
	testing.expect(t, low == -32768 && sat_low)
	testing.expect(t, calm == 110 && !sat_calm)
	w := hidden.box(4, 4, 1, true)
	out: [64]i32
	thread: echo.Echo_Thread
	r := echo.listen_wave(hidden.world_port(&w), {amplitude = 32767, law = .LEAPFROG, deg_shift = 2, c_shift = 1}, out[:], &thread)
	testing.expect(t, r.flags & echo.ECHO_FLAG_SAT_HIT != 0 && r.witness_a > 0)
}

@(test)
ranging_refuses_what_is_not_a_clean_line :: proc(t: ^testing.T) {
	thread: echo.Echo_Thread
	tree := hidden.binary_tree(31)
	_, scattered := echo.range_wall(hidden.world_port(&tree), 0, 1024, &thread)
	testing.expect_value(t, scattered.status, echo.Echo_Status.REFUSED_NON_LINEAR_DRIFT)
	line := hidden.box(20, 1, 1, false)
	_, outside := echo.range_wall(hidden.world_port(&line), 20, 1024, &thread)
	testing.expect_value(t, outside.status, echo.Echo_Status.REFUSED_INVALID_PORT)
	lone: hidden.World
	lone.n = 1
	_, silent := echo.range_wall(hidden.world_port(&lone), 0, 1024, &thread)
	testing.expect(t, silent.status != .OK_EXACT)
}

@(test)
silence_is_not_a_recurrence :: proc(t: ^testing.T) {
	// Nineteen steps apart, so sixteen ticks bring nothing at all.
	w := hidden.box(20, 1, 1, false)
	a, b: [16]u16
	res: echo.Spectral_Result
	thread: echo.Echo_Thread
	r := echo.resonate(hidden.world_port(&w), 0, 19, a[:], b[:], &thread, &res)
	testing.expect_value(t, r.status, echo.Echo_Status.REFUSED_INSUFFICIENT_LEN)
	echo.spectral_certify(nil, 4, &res)
	testing.expect_value(t, res.status, echo.Echo_Status.REFUSED_INSUFFICIENT_LEN)
}

@(test)
bad_ports_are_refused :: proc(t: ^testing.T) {
	w := hidden.cube(4)
	port := hidden.world_port(&w)
	thread: echo.Echo_Thread
	chart: echo.Echo_Chart_1216
	testing.expect_value(t, echo.chart_acquire(port, 16, &chart, &thread).status, echo.Echo_Status.REFUSED_INVALID_PORT)
	reading: echo.Aperture_Reading
	for kind in echo.APERTURES {
		testing.expect_value(t, echo.aperture_read(port, kind, 16, &thread, &reading).status, echo.Echo_Status.REFUSED_INVALID_PORT)
	}
	testing.expect_value(t, echo.aperture_read(port, .FLASH_1HOP, 0, &thread, &reading).status, echo.Echo_Status.REFUSED_INVALID_PORT)
	empty: echo.Echo_Chart_1216
	_, r := echo.chart_find_bottleneck(&empty, &thread)
	testing.expect_value(t, r.status, echo.Echo_Status.REFUSED_INVALID_PORT)
	testing.expect_value(t, echo.chart_embed_partial_cube(&empty, &thread).status, echo.Echo_Status.REFUSED_INVALID_PORT)
	testing.expect_value(t, echo.chart_revise_local(port, &empty, &thread).status, echo.Echo_Status.REFUSED_INVALID_PORT)
}

// A flash that disagrees with the flash from the other end, and a launch that disagrees with both.
@(test)
worlds_that_contradict_themselves_are_refused :: proc(t: ^testing.T) {
	w := hidden.cube(4)
	thread: echo.Echo_Thread
	chart: echo.Echo_Chart_1216
	one_sided := w
	one_sided.adj[3] ~= 1 << 9
	testing.expect_value(t, echo.chart_acquire(hidden.world_port(&one_sided), 0, &chart, &thread).status, echo.Echo_Status.REFUSED_INVALID_PORT)

	wrong_launch := hidden.world_port(&w)
	wrong_launch.emit_linear_mod = proc(ctx: rawptr, source, receiver: u16, law: echo.Drive_Law, out257, out263: []u16) -> bool {
		for i in 0 ..< len(out257) {
			out257[i], out263[i] = 1, 1
		}
		return true
	}
	testing.expect_value(t, echo.chart_acquire(wrong_launch, 0, &chart, &thread).status, echo.Echo_Status.REFUSED_NON_LINEAR_DRIFT)

	// Every flash agrees with the chart although the launch does not. The chart must survive the refusal.
	testing.expect_value(t, echo.chart_acquire(hidden.world_port(&w), 0, &chart, &thread).status, echo.Echo_Status.OK_EXACT)
	before := chart.adj
	r := echo.chart_revise_local(wrong_launch, &chart, &thread)
	testing.expect_value(t, r.status, echo.Echo_Status.REFUSED_NON_LINEAR_DRIFT)
	testing.expect(t, chart.adj == before)
}

@(test)
random_worlds_heal_after_many_changes :: proc(t: ^testing.T) {
	rng := hidden.Rng{0x51}
	thread: echo.Echo_Thread
	wrong := 0
	for _ in 0 ..< 300 {
		w: hidden.World
		w.n = 8 + hidden.rng_below(&rng, 57)
		for u in 1 ..< w.n {
			hidden.link(&w, u, hidden.rng_below(&rng, u))
			hidden.link(&w, u, hidden.rng_below(&rng, u))
		}
		chart: echo.Echo_Chart_1216
		testing.expect(t, echo.chart_acquire(hidden.world_port(&w), 0, &chart, &thread).status == .OK_EXACT)
		for _ in 0 ..< 5 {
			u := 1 + hidden.rng_below(&rng, w.n - 1)
			hidden.toggle(&w, u, hidden.rng_below(&rng, u))
		}
		w.probes = 0
		r := echo.chart_revise_local(hidden.world_port(&w), &chart, &thread)
		testing.expect(t, r.status == .OK_REVISED || r.status == .OK_EXACT)
		testing.expect(t, r.probes_billed == w.probes)
		for u in 0 ..< w.n {
			if chart.adj[u] != w.adj[u] {
				// Only parts the origin cannot reach may stay wrong.
				dist: [64]u8
				truth := chart
				truth.adj = w.adj
				echo.chart_bfs(&truth, 0, &dist)
				wrong += int(dist[u] != echo.UNREACHED && dist[u] < 7)
			}
		}
	}
	testing.expect_value(t, wrong, 0)
}

@(test)
revision_drops_stale_coordinates :: proc(t: ^testing.T) {
	w := hidden.box(4, 4, 1, true)
	thread: echo.Echo_Thread
	chart: echo.Echo_Chart_1216
	echo.chart_acquire(hidden.world_port(&w), 0, &chart, &thread)
	echo.chart_embed_partial_cube(&chart, &thread)
	testing.expect(t, echo.is_complete_cube(&chart))
	path: [64]u8
	hidden.toggle(&w, 5, 6)
	echo.chart_revise_local(hidden.world_port(&w), &chart, &thread)
	testing.expect(t, chart.is_partial_cube == 0 && chart.coords == {})
	_, ok := echo.chart_greedy_route(&chart, 0, 5, &path)
	testing.expect(t, !ok)
}

@(test)
snapshot_reloads_and_refuses_reordered_receipts :: proc(t: ^testing.T) {
	tour, back := new(gates.Tour), new(gates.Tour)
	defer free(tour)
	defer free(back)
	gates.run_tour(tour)
	data := make([]u8, cold.snapshot_size(gates.TOUR_CHARTS, tour.n))
	defer delete(data)
	testing.expect(t, cold.snapshot_write(tour.charts[:], tour.receipts[:tour.n], data))
	_, n, err := cold.snapshot_read(data, back.charts[:], back.receipts[:])
	testing.expect(t, err == .NONE && n == tour.n && back.charts == tour.charts)
	tour.receipts[3], tour.receipts[4] = tour.receipts[4], tour.receipts[3]
	cold.snapshot_write(tour.charts[:], tour.receipts[:tour.n], data)
	_, _, err = cold.snapshot_read(data, back.charts[:], back.receipts[:])
	testing.expect_value(t, err, cold.Store_Error.BAD_CHAIN)
}
