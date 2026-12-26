package echomantia_gates

import echo "../src"
import hidden "../world"

TOUR_CHARTS :: 4
TOUR_RECEIPTS :: 32

Tour :: struct {
	charts:   [TOUR_CHARTS]echo.Echo_Chart_1216,
	receipts: [TOUR_RECEIPTS]echo.Echo_Receipt_64,
	n:        int,
}

// One pass through all five stages on a single receipt thread. This is what the snapshot stores.
run_tour :: proc(tour: ^Tour) {
	keep :: proc(tour: ^Tour, r: echo.Echo_Receipt_64) {
		tour.receipts[tour.n] = r
		tour.n += 1
	}
	thread: echo.Echo_Thread
	rng := hidden.Rng{0x70}

	line := hidden.box(47, 1, 1, false)
	_, ranged := echo.range_wall(hidden.world_port(&line), 40, 1024, &thread)
	keep(tour, ranged)
	rx: [31]i32
	for c, i in echo.mls31() {
		rx[(i + 12) % 31] = 256 * i32(c)
	}
	keep(tour, echo.chirp_locate(&rx, &thread))

	ring := hidden.box(16, 1, 1, true)
	res: echo.Spectral_Result
	a, p: [24]u16
	keep(tour, echo.resonate(hidden.world_port(&ring), 0, 0, a[:16], p[:16], &thread, &res))
	keep(tour, echo.resonate(hidden.world_port(&ring), 0, 0, a[:], p[:], &thread, &res))

	torus := hidden.box(4, 4, 1, true)
	wave: [96]i32
	spec := echo.Wave_Spec{amplitude = 1024, law = .LEAPFROG, deg_shift = 2, c_shift = 1, damp_shift = 4}
	keep(tour, echo.listen_wave(hidden.world_port(&torus), spec, wave[:], &thread))
	keep(tour, echo.resonate_wave(wave[:], 16, &thread, &res))

	rook := hidden.rook()
	for kind in echo.APERTURES {
		reading: echo.Aperture_Reading
		keep(tour, echo.aperture_read(hidden.world_port(&rook), kind, 0, &thread, &reading))
	}
	cube, _ := hidden.scramble(hidden.cube(6), &rng)
	other, _ := hidden.scramble(hidden.box(4, 4, 4, true), &rng)
	keep(tour, echo.discriminate(hidden.world_port(&cube), hidden.world_port(&other), 0, 0, &thread))

	worlds := [TOUR_CHARTS]hidden.World{cube, hidden.binary_tree(31), torus_rooms(), torus}
	for &w, i in worlds {
		chart := &tour.charts[i]
		keep(tour, echo.chart_acquire(hidden.world_port(&w), 0, chart, &thread))
		keep(tour, echo.chart_embed_partial_cube(chart, &thread))
	}
	_, r := echo.chart_find_bottleneck(&tour.charts[2], &thread)
	keep(tour, r)
	hidden.toggle(&worlds[3], 5, 6)
	keep(tour, echo.chart_revise_local(hidden.world_port(&worlds[3]), &tour.charts[3], &thread))
	keep(tour, echo.chart_embed_partial_cube(&tour.charts[3], &thread))
}
