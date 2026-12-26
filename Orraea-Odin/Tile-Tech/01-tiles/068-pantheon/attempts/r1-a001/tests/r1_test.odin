package pantheon_r1_tests

import "core:mem"
import "core:testing"
import echo   "../../../../echomantia/src"
import hidden "../../../../echomantia/world"
import r1     "../src"

@(private)
test_vec_eval :: proc "contextless" (ctx: rawptr, x: []i64, y: []i64) -> bool {
	w := cast(^hidden.World)ctx
	for u in 0 ..< w.n {
		sum: i64 = 0
		for rest := w.adj[u]; rest != 0; rest &= rest - 1 {
			sum += x[r1.r1_lowest_port(rest)]
		}
		y[u] = sum
	}
	return true
}

@(private)
test_epoch :: proc "contextless" (ctx: rawptr) -> u64 { return 1 }

@(private)
make_test_port :: proc(w: ^hidden.World) -> r1.R1_Port {
	return r1.R1_Port{
		probe           = hidden.world_port(w),
		eval_linear_vec = test_vec_eval,
		op_epoch        = test_epoch,
	}
}

@(test)
test_r1_abi_and_zero_hot_allocs :: proc(t: ^testing.T) {
	testing.expect(t, size_of(r1.R1_Receipt_64) == 64, "R1_Receipt_64 size != 64")
	testing.expect(t, align_of(r1.R1_Receipt_64) == 64, "R1_Receipt_64 align != 64")

	w := hidden.box(4, 4, 1, true)
	port := make_test_port(&w)
	chart: echo.Echo_Chart_1216
	eth: echo.Echo_Thread
	echo.chart_acquire(port.probe, 0, &chart, &eth)
	sc: r1.R1_Scratch
	rth: r1.R1_Thread

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	prev_alloc := context.allocator
	prev_temp := context.temp_allocator
	context.allocator = mem.tracking_allocator(&track)
	context.temp_allocator = context.allocator
	defer {
		context.allocator = prev_alloc
		context.temp_allocator = prev_temp
	}

	for _ in 0 ..< 10_000 {
		work := chart
		hidden.toggle(&w, 0, 1)
		_ = r1.r1_run_iso_d_parallel(&port, &work, &sc, &eth, &rth)
		hidden.toggle(&w, 0, 1)
	}
	testing.expect(t, track.total_allocation_count == 0, "warm hot loop allocated memory")
	testing.expect(t, len(track.bad_free_array) == 0, "bad free detected")
}

@(test)
test_r1_ghost_edge_guard_and_cayley :: proc(t: ^testing.T) {
	// Adjacent-twin opposite-sign ghost control: port 28 loses (28,12) and gains (28,13).
	w := hidden.box(32, 1, 1, false)
	hidden.link(&w, 28, 12)
	before := w
	hidden.toggle(&w, 28, 12)
	hidden.toggle(&w, 28, 13)

	port := make_test_port(&w)
	port_b := make_test_port(&before)
	chart: echo.Echo_Chart_1216
	eth: echo.Echo_Thread
	echo.chart_acquire(port_b.probe, 0, &chart, &eth)

	sc: r1.R1_Scratch
	rth: r1.R1_Thread
	rb, _ := r1.r1_run_iso_b_reg(&port, &chart, &sc, &rth)
	testing.expect(t, (rb.flags & r1.R1_FLAG_GHOST_GUARD_FIRED) != 0, "ghost guard did not fire")
	testing.expect(t, rb.status == .REFUSED_AMBIGUOUS, "ghost row not flagged ambiguous")

	rd := r1.r1_run_iso_d_parallel(&port, &chart, &sc, &eth, &rth)
	testing.expect(t, rd.status == .OK_REVISED, "ISO_D failed to revise ghost twin")
	for u in 0 ..< w.n {
		testing.expect(t, chart.adj[u] == w.adj[u], "chart mismatch after ISO_D ghost repair")
	}
}
