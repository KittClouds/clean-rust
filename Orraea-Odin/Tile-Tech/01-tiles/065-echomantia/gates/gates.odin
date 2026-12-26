// Runs every measured gate and writes what was seen as JSON, so the Python checker can redo it from the raw worlds.
package echomantia_gates

import echo "../src"
import hidden "../world"
import "core:fmt"
import "core:math/bits"
import "core:mem"
import "core:strings"

Out :: ^strings.Builder

put :: proc(b: Out, format: string, args: ..any) {
	fmt.sbprintf(b, format, ..args)
}

put_list :: proc(b: Out, name: string, xs: []$T) {
	put(b, "\"%s\":[", name)
	for x, i in xs {
		put(b, "%s%d", "," if i > 0 else "", x)
	}
	put(b, "]")
}

comma :: proc(b: Out, first: ^bool) {
	if !first^ {
		put(b, ",\n")
	}
	first^ = false
}

run_all :: proc(b: Out) -> (pass: [5]bool) {
	put(b, "{{\"package\":\"echomantia-a001\",\n")
	pass[0] = gate_0(b)
	pass[1] = gate_1(b)
	pass[2] = gate_2(b)
	pass[3] = gate_3(b)
	pass[4] = gate_4(b)
	put(b, "\"pass\":[%v,%v,%v,%v,%v]}}\n", pass[0], pass[1], pass[2], pass[3], pass[4])
	return
}

// ---- EC-G0: arithmetic and memory ----

HOT_CALLS :: 10_000

// Every probe and transform, over and over, counted by a tracking allocator.
hot_loop_allocations :: proc() -> int {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)
	context.temp_allocator = context.allocator

	w := hidden.box(4, 4, 1, true)
	port := hidden.world_port(&w)
	thread: echo.Echo_Thread
	chart: echo.Echo_Chart_1216
	echo.chart_acquire(port, 0, &chart, &thread)
	wave: [64]i32
	m257, m263: [echo.MOMENTS]u16
	rx: [31]i32
	spec := echo.Wave_Spec{amplitude = 1024, law = .LEAPFROG, deg_shift = 2, c_shift = 1, damp_shift = 4}
	for i in 0 ..< HOT_CALLS {
		res: echo.Spectral_Result
		reading: echo.Aperture_Reading
		echo.listen_wave(port, spec, wave[:], &thread)
		echo.range_wall(port, 0, 1024, &thread)
		echo.resonate(port, 0, 0, m257[:], m263[:], &thread, &res)
		echo.aperture_read(port, echo.APERTURES[i % 6], u16(i & 15), &thread, &reading)
		rx[i % 31] = i32(i)
		echo.chirp_locate(&rx, &thread)
		echo.chart_embed_partial_cube(&chart, &thread)
		hidden.toggle(&w, 0, 1)
		echo.chart_revise_local(port, &chart, &thread)
		if i % 50 == 0 {
			echo.chart_find_bottleneck(&chart, &thread)
			echo.chart_acquire(port, 0, &chart, &thread)
		}
	}
	return int(track.total_allocation_count) + len(track.bad_free_array)
}

gate_0 :: proc(b: Out) -> bool {
	bad257, bad263, bad_inv := 0, 0, 0
	for x in u32(0) ..< 100_000 {
		bad257 += int(echo.mod257(x) != x % 257)
		bad263 += int(echo.mod263(x) != x % 263)
	}
	for x in u32(1) ..< 257 {
		bad_inv += int(x * u32(echo.INV_257[x]) % 257 != 1)
	}
	allocs := hot_loop_allocations()
	put(b, "\"g0\":{{\"mod257_errors\":%d,\"mod263_errors\":%d,\"inverse_errors\":%d,\"hot_rounds\":%d,\"hot_allocations\":%d,\"receipt_bytes\":%d,\"chart_bytes\":%d}},\n",
		bad257, bad263, bad_inv, HOT_CALLS, allocs, size_of(echo.Echo_Receipt_64), size_of(echo.Echo_Chart_1216))
	return bad257 + bad263 + bad_inv + allocs == 0
}

// ---- EC-G1: signals ----

NOISE_TRIALS :: 500
NOISE_SEED :: u64(0xec401)

Noise_Arm :: struct {
	name:       string,
	dirac, mls: i32, // launched peak
	bell:       bool, // sum of twelve small draws instead of one flat draw
}

// A launched pulse splits in half, so half of it arrives. Both signals meet the same noise in each trial.
noise_arm :: proc(arm: Noise_Arm) -> (dirac_hits, mls_hits: int) {
	rng := hidden.Rng{NOISE_SEED}
	chips := echo.mls31()
	thread: echo.Echo_Thread
	for _ in 0 ..< NOISE_TRIALS {
		one, coded: [31]i32
		for t in 0 ..< 31 {
			noise := i32(0)
			if arm.bell {
				for _ in 0 ..< 12 {
					noise += i32(hidden.rng_below(&rng, 347)) - 173
				}
			} else {
				noise = i32(hidden.rng_below(&rng, 1201)) - 600
			}
			one[t] = noise + (arm.dirac >> 1 if t == 12 else 0)
			coded[t] = noise + (arm.mls >> 1) * i32(chips[(t + 31 - 12) % 31])
		}
		best := 0
		for x, t in one {
			if x > one[best] {
				best = t
			}
		}
		dirac_hits += int(best == 12)
		mls_hits += int(echo.chirp_locate(&coded, &thread).est_lag_or_rad == 12)
	}
	return
}

gate_1 :: proc(b: Out) -> bool {
	ok := true
	thread: echo.Echo_Thread
	put(b, "\"g1\":{{\"ranging\":[")
	for d, i in ([3]int{4, 7, 11}) {
		origin := 40
		w := hidden.box(origin + d, 1, 1, false) // the line ends one port short of the wall
		res, r := echo.range_wall(hidden.world_port(&w), u16(origin), 1024, &thread)
		ok &&= int(res.tick) == 2 * d && res.amplitude == -512 && res.wake == 0 && r.status == .OK_EXACT && int(r.est_lag_or_rad) == d
		put(b, "%s{{\"d\":%d,\"line\":%d,\"origin\":%d,\"tick\":%d,\"amp\":%d,\"wake\":%d}}", "," if i > 0 else "", d, w.n, origin, res.tick, res.amplitude, res.wake)
	}
	put(b, "],\n")

	chips := echo.mls31()
	clean, auto: [31]i32
	for c, i in chips {
		clean[i] = i32(c)
	}
	echo.mls31_match(&clean, &chips, &auto)
	for a, k in auto {
		ok &&= a == (31 if k == 0 else -1)
	}
	put_list(b, "chips", chips[:])
	put(b, ",")
	put_list(b, "autocorrelation", auto[:])

	arms := [?]Noise_Arm {
		{"equal_peak_512", 512, 512, false},
		{"equal_energy_262k", 512, 92, false},
		{"equal_energy_8126k", 2850, 512, false},
		{"equal_energy_262k_bell_noise", 512, 92, true},
	}
	put(b, ",\n\"noise_seed\":%d,\"noise_trials\":%d,\"noise\":[", NOISE_SEED, NOISE_TRIALS)
	for arm, i in arms {
		dirac, mls := noise_arm(arm)
		switch i {
		case 0:
			ok &&= mls * 100 >= 95 * NOISE_TRIALS && dirac * 100 >= 18 * NOISE_TRIALS && dirac * 100 <= 32 * NOISE_TRIALS
		case 1, 2:
			ok &&= dirac >= mls
		}
		put(b, "%s{{\"arm\":\"%s\",\"bell\":%v,\"dirac_peak\":%d,\"mls_peak\":%d,\"dirac_hits\":%d,\"mls_hits\":%d}}", "," if i > 0 else "", arm.name, arm.bell, arm.dirac, arm.mls, dirac, mls)
	}
	put(b, "],\n")

	// Transform and energy on random input, and on a real echo.
	rng := hidden.Rng{0x3a7}
	bad := 0
	x, w: [64]i64
	for _ in 0 ..< 1000 {
		for &v in x {
			v = i64(hidden.rng_below(&rng, 65536)) - 32768
		}
		w = x
		echo.wht64(&w)
		bad += int(!echo.wht64_parseval(&x, &w))
	}
	put(b, "\"parseval_errors\":%d,", bad)
	put_list(b, "wht_in", x[:])
	put(b, ",")
	put_list(b, "wht_out", w[:])
	ok &&= bad == 0

	// Open lattices. The wall is five steps from the centre, so nothing can return from it before tick 10.
	put(b, ",\n\"lattices\":[")
	lattice := new(hidden.Lattice)
	defer free(lattice)
	for dims in 2 ..= 3 {
		port := hidden.lattice_port(lattice, 9, dims)
		spec := echo.Wave_Spec{amplitude = 1024, law = .LEAPFROG, deg_shift = 2 if dims == 2 else 3}
		spec.source = u16(port.n_ports / 2)
		spec.receiver = spec.source
		rounded: [10]i32
		exact: [10]i64
		r := echo.listen_wave(port, spec, rounded[:], &thread)
		hidden.lattice_wave_unrounded(lattice, spec, exact[:])
		wake, wake_exact := 0, 0
		for t in 3 ..< 10 {
			wake += int(rounded[t] != 0)
			wake_exact += int(exact[t] != 0)
		}
		ok &&= wake >= 3 && wake_exact >= 3 && r.status == .OK_ESTIMATED
		put(b, "%s{{\"dims\":%d,\"side\":9,\"wake\":%d,\"wake_unrounded\":%d,", "," if dims > 2 else "", dims, wake, wake_exact)
		put_list(b, "rounded", rounded[:])
		put(b, ",")
		put_list(b, "unrounded", exact[:])
		put(b, "}}")
	}
	put(b, "]}},\n")
	return ok
}

// ---- EC-G2: moments and apertures ----

put_world :: proc(b: Out, w: ^hidden.World) {
	put_list(b, "adj", w.adj[:w.n])
}

Moment_Case :: struct {
	name:    string,
	world:   hidden.World,
	samples: int,
	order:   int, // expected when certified, 0 when a refusal is expected
}

gate_2 :: proc(b: Out) -> bool {
	ok := true
	thread: echo.Echo_Thread
	rng := hidden.Rng{0x62}
	cases := [?]Moment_Case {
		{"rook_4x4", hidden.rook(), 16, 3},
		{"cube_6", hidden.cube(6), 16, 7},
		{"ring_16", hidden.box(16, 1, 1, true), 16, 0},
		{"ring_16", hidden.box(16, 1, 1, true), 24, 9},
		{"ring_18", hidden.box(18, 1, 1, true), 16, 0},
		{"ring_18", hidden.box(18, 1, 1, true), 24, 10},
		{"torus_2x4x8", hidden.box(2, 4, 8, true), 16, 0},
		{"torus_2x4x8", hidden.box(2, 4, 8, true), 24, 0},
		{"torus_2x4x8", hidden.box(2, 4, 8, true), 32, 14},
	}
	put(b, "\"g2\":{{\"moments\":[\n")
	first := true
	for c in cases {
		w, place := hidden.scramble(c.world, &rng)
		origin := u16(place[0])
		a, p: [echo.MAX_SERIES]u16
		res: echo.Spectral_Result
		r := echo.resonate(hidden.world_port(&w), origin, origin, a[:c.samples], p[:c.samples], &thread, &res)
		hits := 0
		if res.cert {
			longer, unused: [echo.MAX_SERIES]u16
			ahead: [8]u16
			port := hidden.world_port(&w)
			port.emit_linear_mod(port.ctx, origin, origin, .LINEAR, longer[:c.samples + 8], unused[:c.samples + 8])
			echo.spectral_rollout(&res, a[:c.samples], ahead[:])
			for x, i in ahead {
				hits += int(x == longer[c.samples + i])
			}
		}
		if c.order > 0 {
			ok &&= r.status == .OK_EXACT && res.order == c.order && res.rank == c.order && hits == 8
		} else {
			ok &&= r.status == .REFUSED_INSUFFICIENT_LEN
		}
		comma(b, &first)
		put(b, "{{\"name\":\"%s\",\"samples\":%d,\"origin\":%d,\"order\":%d,\"rank\":%d,\"status\":\"%v\",\"rollout_hits\":%d,", c.name, c.samples, origin, res.order, res.rank, r.status, hits)
		put_list(b, "poly", res.poly[:res.order + 1])
		put(b, ",")
		put_list(b, "m257", a[:c.samples])
		put(b, ",")
		put_list(b, "m263", p[:c.samples])
		put(b, ",")
		put_world(b, &w)
		put(b, "}}")
	}

	// The same recurrence test on wave echoes: an exact wave passes, rounded ones do not.
	put(b, "],\n\"waves\":[\n")
	first = true
	Wave_Case :: struct {
		name:    string,
		world:   hidden.World,
		spec:    echo.Wave_Spec,
		samples: int,
		status:  echo.Echo_Status,
	}
	waves := [?]Wave_Case {
		{"exact_line_8", hidden.box(8, 1, 1, false), {amplitude = 1024, law = .EXACT_SPLIT}, 40, .OK_EXACT},
		{"rounded_torus_4x4", hidden.box(4, 4, 1, true), {amplitude = 1024, law = .LEAPFROG, deg_shift = 2, c_shift = 1}, 96, .REFUSED_NON_LINEAR_DRIFT},
		{"rounded_damped_torus_4x4", hidden.box(4, 4, 1, true), {amplitude = 1024, law = .LEAPFROG, deg_shift = 2, c_shift = 1, damp_shift = 4}, 96, .REFUSED_NON_LINEAR_DRIFT},
	}
	for &c in waves {
		series: [echo.MAX_SERIES]i32
		res: echo.Spectral_Result
		heard := echo.listen_wave(hidden.world_port(&c.world), c.spec, series[:c.samples], &thread)
		r := echo.resonate_wave(series[:c.samples], c.world.n, &thread, &res)
		ok &&= r.status == c.status && res.cert == (c.status == .OK_EXACT) && heard.flags & echo.ECHO_FLAG_PARSEVAL_OK != 0
		comma(b, &first)
		put(b, "{{\"name\":\"%s\",\"law\":\"%v\",\"deg_shift\":%d,\"c_shift\":%d,\"damp_shift\":%d,\"order\":%d,\"rank\":%d,\"cert\":%v,\"status\":\"%v\",\"sat_hits\":%d,\"wht_peak\":%d,",
			c.name, c.spec.law, c.spec.deg_shift, c.spec.c_shift, c.spec.damp_shift, res.order, res.rank, res.cert, r.status, heard.witness_a, heard.witness_b)
		put_list(b, "echo", series[:c.samples])
		put(b, ",")
		put_world(b, &c.world)
		put(b, "}}")
	}

	// Two different graphs with the same spectrum.
	put(b, "],\n\"apertures\":[\n")
	first = true
	rook, rook_place := hidden.scramble(hidden.rook(), &rng)
	shri, shri_place := hidden.scramble(hidden.shrikhande(), &rng)
	for kind, i in echo.APERTURES {
		x, y: echo.Aperture_Reading
		rx := echo.aperture_read(hidden.world_port(&rook), kind, u16(rook_place[0]), &thread, &x)
		ry := echo.aperture_read(hidden.world_port(&shri), kind, u16(shri_place[0]), &thread, &y)
		differ := x.words != y.words
		ok &&= x.status == .OK_EXACT && y.status == .OK_EXACT && differ == (i >= 4)
		if kind == .ZENO_LOCALIZED {
			ok &&= x.words[3] == 12 && y.words[3] == 0
		}
		if kind == .HADAMARD_2PT {
			ok &&= x.words[0] == 2 && x.words[1] == 2 && y.words[0] == 2 && y.words[1] == 0
		}
		comma(b, &first)
		put(b, "{{\"kind\":\"%v\",\"differ\":%v,\"billed\":[%d,%d],", kind, differ, rx.probes_billed, ry.probes_billed)
		put_list(b, "rook", x.words[:x.count])
		put(b, ",")
		put_list(b, "shrikhande", y.words[:y.count])
		put(b, "}}")
	}
	told := echo.discriminate(hidden.world_port(&rook), hidden.world_port(&shri), u16(rook_place[0]), u16(shri_place[0]), &thread)
	ok &&= told.status == .OK_EXACT && told.aperture_kind == .ZENO_LOCALIZED
	put(b, "],\n\"rook_origin\":%d,\"rook\":{{", rook_place[0])
	put_world(b, &rook)
	put(b, "}},\"shrikhande_origin\":%d,\"shrikhande\":{{", shri_place[0])
	put_world(b, &shri)
	put(b, "}},\"told_apart_by\":\"%v\"}},\n", told.aperture_kind)
	return ok
}

// ---- EC-G3: charts ----

Chart_Case :: struct {
	name:   string,
	world:  hidden.World,
	status: echo.Echo_Status,
	dim:    int,
}

torus_rooms :: proc() -> hidden.World {
	return hidden.join_rooms(hidden.box(4, 4, 1, true), hidden.box(4, 4, 1, true), 0, 0)
}

gate_3 :: proc(b: Out) -> bool {
	ok := true
	thread: echo.Echo_Thread
	rng := hidden.Rng{0x63}
	two_rings := hidden.box(8, 1, 1, true)
	hidden.toggle(&two_rings, 0, 7)
	hidden.toggle(&two_rings, 3, 4)
	cases := [?]Chart_Case {
		{"grid_4x4x4", hidden.box(4, 4, 4, false), .OK_EXACT, 9},
		{"torus_4x4x4", hidden.box(4, 4, 4, true), .OK_EXACT, 6},
		{"cube_6", hidden.cube(6), .OK_EXACT, 6},
		{"torus_4x8", hidden.box(4, 8, 1, true), .OK_EXACT, 6},
		{"tree_31", hidden.binary_tree(31), .OK_EXACT, 30},
		{"tree_64", hidden.binary_tree(64), .OK_EXACT, 63},
		{"two_rooms_32", torus_rooms(), .OK_EXACT, 9},
		{"k_2_3", hidden.complete_bipartite(2, 3), .REFUSED_NON_PARTIAL_CUBE, 0},
		{"rook_4x4", hidden.rook(), .REFUSED_ODD_CYCLE, 0},
		{"k_32_32", hidden.complete_bipartite(32, 32), .REFUSED_DIM_OVERFLOW, 0},
		{"two_separate_lines", two_rings, .REFUSED_NON_PARTIAL_CUBE, 0},
	}
	put(b, "\"g3\":{{\"charts\":[\n")
	first := true
	for c in cases {
		w, place := hidden.scramble(c.world, &rng)
		chart: echo.Echo_Chart_1216
		got := echo.chart_acquire(hidden.world_port(&w), u16(place[0]), &chart, &thread)
		ok &&= got.status == .OK_EXACT && got.probes_billed == w.probes && int(got.probes_billed) == w.n + 1
		r := echo.chart_embed_partial_cube(&chart, &thread)
		routed, isometric := 0, 0
		for u in 0 ..< w.n {
			dist: [64]u8
			echo.chart_bfs(&chart, u, &dist)
			for v in 0 ..< w.n {
				path: [64]u8
				hops, there := echo.chart_greedy_route(&chart, u, v, &path)
				routed += int(there && hops == int(dist[v]))
				isometric += int(r.status == .OK_EXACT && u8(bits.count_ones(chart.coords[u] ~ chart.coords[v])) == dist[v])
			}
		}
		pairs := w.n * w.n if c.status == .OK_EXACT else 0
		ok &&= r.status == c.status && int(chart.chart_dim) == c.dim && routed == pairs && isometric == pairs && chart.adj == w.adj
		comma(b, &first)
		put(b, "{{\"name\":\"%s\",\"status\":\"%v\",\"dim\":%d,\"routed\":%d,\"isometric\":%d,\"billed\":%d,", c.name, r.status, chart.chart_dim, routed, isometric, got.probes_billed)
		put_world(b, &w)
		put(b, ",")
		put_list(b, "coords", chart.coords[:w.n])
		put(b, "}}")
	}
	big := new(hidden.Lattice)
	defer free(big)
	chart: echo.Echo_Chart_1216
	too_big := echo.chart_acquire(hidden.lattice_port(big, 9, 3), 0, &chart, &thread)
	ok &&= too_big.status == .REFUSED_DIM_OVERFLOW && too_big.probes_billed == 0

	// One graph built two ways.
	x, x_place := hidden.scramble(hidden.box(4, 4, 4, true), &rng)
	y, y_place := hidden.scramble(hidden.cube(6), &rng)
	same := echo.discriminate(hidden.world_port(&x), hidden.world_port(&y), u16(x_place[0]), u16(y_place[0]), &thread)
	ok &&= same.status == .REFUSED_AMBIGUOUS_LABEL && same.flags & echo.ECHO_FLAG_ISO_REFUSED != 0 && same.probes_billed == x.probes + y.probes
	put(b, "],\n\"over_64_ports\":\"%v\",\"torus_against_cube\":{{\"status\":\"%v\",\"proved_same\":%v,\"billed\":%d}},\n\"bottlenecks\":[\n",
		too_big.status, same.status, same.flags & echo.ECHO_FLAG_ISO_REFUSED != 0, same.probes_billed)

	Room_Case :: struct {
		name:  string,
		a, b:  hidden.World,
		gated: bool,
	}
	rooms := [?]Room_Case {
		{"tori_32_32", hidden.box(4, 8, 1, true), hidden.box(4, 8, 1, true), true},
		{"grids_15_15", hidden.box(3, 5, 1, false), hidden.box(3, 5, 1, false), true},
		{"tori_16_32", hidden.box(4, 4, 1, true), hidden.box(4, 8, 1, true), true},
		{"open_grids_32_32", hidden.box(4, 8, 1, false), hidden.box(4, 8, 1, false), false},
	}
	first = true
	for c in rooms {
		found := 0
		comma(b, &first)
		put(b, "{{\"name\":\"%s\",\"trials\":[", c.name)
		for trial in 0 ..< 50 {
			u, v := hidden.rng_below(&rng, c.a.n), hidden.rng_below(&rng, c.b.n)
			w, place := hidden.scramble(hidden.join_rooms(c.a, c.b, u, v), &rng)
			got := echo.chart_acquire(hidden.world_port(&w), 0, &chart, &thread)
			best, r := echo.chart_find_bottleneck(&chart, &thread)
			p, q := place[u], place[c.a.n + v]
			hit := got.status == .OK_EXACT && r.status == .OK_ESTIMATED && best.cut == 1 && min(p, q) == int(min(best.u, best.v)) && max(p, q) == int(max(best.u, best.v))
			found += int(hit)
			put(b, "%s\n{{\"cut\":%d,\"bal\":%d,\"u\":%d,\"v\":%d,\"side\":%d,", "," if trial > 0 else "", best.cut, best.bal, best.u, best.v, best.side)
			put_world(b, &w)
			put(b, "}}")
		}
		put(b, "],\"found\":%d,\"gated\":%v}}", found, c.gated)
		ok &&= found == 50 || !c.gated
	}
	put(b, "]}},\n")
	return ok
}

// ---- EC-G4: revision after hidden changes ----

Edit_Set :: struct {
	name:   string,
	limit:  int, // mean probes must stay below limit tenths; 0 for no gate
	trials: [dynamic][2][2]int, // up to two toggled edges; {0, 0} means none
}

// Applies each set of edits to a fresh copy, revises the chart, and compares it with the changed world.
revise_trials :: proc(b: Out, base: ^hidden.World, start: ^echo.Echo_Chart_1216, set: ^Edit_Set, list_all: bool, thread: ^echo.Echo_Thread) -> (repaired, missed, probes: int, honest: bool) {
	honest = true
	first := true
	put(b, "{{\"name\":\"%s\",\"trials\":[", set.name)
	for edits in set.trials {
		w := base^
		w.probes = 0
		for e in edits {
			if e[0] != e[1] {
				hidden.toggle(&w, e[0], e[1])
			}
		}
		chart := start^
		r := echo.chart_revise_local(hidden.world_port(&w), &chart, thread)
		same := chart.adj == w.adj
		repaired += int(same && r.status == .OK_REVISED)
		missed += int(!same)
		probes += int(r.probes_billed)
		honest &&= r.probes_billed == w.probes
		if list_all || !same {
			put(b, "%s[%d,%d,%d,%d,%d,%d,%d]", "" if first else ",", edits[0][0], edits[0][1], edits[1][0], edits[1][1], r.probes_billed, int(r.status), int(same))
			first = false
		}
	}
	put(b, "],\"count\":%d,\"repaired\":%d,\"unnoticed\":%d,\"probes\":%d}}", len(set.trials), repaired, missed, probes)
	return
}

gate_4 :: proc(b: Out) -> bool {
	ok := true
	thread: echo.Echo_Thread
	rng := hidden.Rng{0x64}
	put(b, "\"g4\":{{\"worlds\":[\n")
	Base :: struct {
		name:  string,
		world: hidden.World,
	}
	bases := [?]Base{{"torus_4x4", hidden.box(4, 4, 1, true)}, {"torus_4x8", hidden.box(4, 8, 1, true)}, {"cube_6", hidden.cube(6)}, {"tree_31", hidden.binary_tree(31)}}
	for base, i in bases {
		w, place := hidden.scramble(base.world, &rng)
		start: echo.Echo_Chart_1216
		ok &&= echo.chart_acquire(hidden.world_port(&w), u16(place[0]), &start, &thread).status == .OK_EXACT

		edges, gaps: [dynamic][2]int
		defer delete(edges)
		defer delete(gaps)
		for u in 0 ..< w.n {
			for v in 0 ..< u {
				append(&edges if hidden.linked(&w, u, v) else &gaps, [2]int{u, v})
			}
		}
		put(b, "%s{{\"name\":\"%s\",\"origin\":%d,", ",\n" if i > 0 else "", base.name, place[0])
		put_world(b, &w)
		put(b, ",\"sets\":[\n")

		sets: [7]Edit_Set
		n_sets := 2
		sets[0] = {name = "no_change"}
		append(&sets[0].trials, [2][2]int{})
		sets[1] = {name = "every_single_cut", limit = 55 if i == 0 else 0}
		for e in edges {
			append(&sets[1].trials, [2][2]int{e, {}})
		}
		if i == 0 {
			n_sets = 7
			sets[2] = {name = "random_two_cuts", limit = 80}
			sets[3] = {name = "random_one_added", limit = 60}
			for _ in 0 ..< 30 {
				p := hidden.rng_below(&rng, len(edges))
				q := (p + 1 + hidden.rng_below(&rng, len(edges) - 1)) % len(edges)
				append(&sets[2].trials, [2][2]int{edges[p], edges[q]})
				append(&sets[3].trials, [2][2]int{gaps[hidden.rng_below(&rng, len(gaps))], {}})
			}
			sets[4] = {name = "all_two_cuts"}
			sets[5] = {name = "all_one_added"}
			sets[6] = {name = "all_one_cut_one_added"}
			for e, k in edges {
				for f in edges[:k] {
					append(&sets[4].trials, [2][2]int{e, f})
				}
				for g in gaps {
					append(&sets[6].trials, [2][2]int{e, g})
				}
			}
			for g in gaps {
				append(&sets[5].trials, [2][2]int{g, {}})
			}
		}
		for &set, k in sets[:n_sets] {
			if k > 0 {
				put(b, ",\n")
			}
			repaired, missed, probes, honest := revise_trials(b, &w, &start, &set, k < 4 && i == 0 || k == 0, &thread)
			ok &&= honest
			if k == 0 {
				ok &&= missed == 0 && probes == 1
			} else {
				ok &&= repaired == len(set.trials)
			}
			if set.limit > 0 {
				ok &&= probes * 10 < set.limit * len(set.trials)
			}
			delete(set.trials)
		}
		put(b, "]}}")
	}

	// Changes the origin cannot hear. The library reports OK_EXACT and keeps a wrong chart.
	put(b, "],\n\"blind_spots\":[\n")
	Blind_Case :: struct {
		name:          string,
		before, after: hidden.World,
		origin:        u16,
	}
	tree := hidden.binary_tree(30)
	moved := tree
	hidden.toggle(&moved, 13, 28)
	hidden.toggle(&moved, 14, 28)
	line := hidden.box(20, 1, 1, false)
	far_cut, near_cut := line, line
	hidden.toggle(&far_cut, 7, 8)
	hidden.toggle(&near_cut, 6, 7)
	blind := [?]Blind_Case {
		{"same_spectrum_swap", hidden.rook(), hidden.shrikhande(), 0},
		{"leaf_moved_to_a_twin", tree, moved, 0},
		{"cut_beyond_seven_steps", line, far_cut, 0},
		{"cut_at_seven_steps", line, near_cut, 0}, // the nearest edge that is heard
	}
	for &c, i in blind {
		chart: echo.Echo_Chart_1216
		ok &&= echo.chart_acquire(hidden.world_port(&c.before), c.origin, &chart, &thread).status == .OK_EXACT
		r := echo.chart_revise_local(hidden.world_port(&c.after), &chart, &thread)
		same := chart.adj == c.after.adj
		ok &&= same == (i == 3) && r.status == (.OK_REVISED if i == 3 else .OK_EXACT)
		put(b, "%s{{\"name\":\"%s\",\"origin\":%d,\"status\":\"%v\",\"chart_right\":%v,\"probes\":%d,", ",\n" if i > 0 else "", c.name, c.origin, r.status, same, r.probes_billed)
		put_list(b, "before", c.before.adj[:c.before.n])
		put(b, ",")
		put_list(b, "after", c.after.adj[:c.after.n])
		put(b, "}}")
	}
	put(b, "]}},\n")
	return ok
}
