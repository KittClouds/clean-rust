package walshveil_tests

import gates "../gates"
import wv "../src"
import "core:slice"
import "core:testing"

expect :: testing.expect_value

@(test)
walsh_signs_are_parities :: proc(t: ^testing.T) {
	expect(t, wv.walsh_sign(0, 7), i64(1))
	expect(t, wv.walsh_sign(3, 1), i64(-1))
	expect(t, wv.walsh_sign(3, 3), i64(1))
}

// Two blocks of one, F(x) = A x with A = [[2, 5], [7, 3]] and x = (1, 10): only 2 and 30 may remain.
@(test)
a_two_by_two_projection_by_hand :: proc(t: ^testing.T) {
	a := []i32{2, 5, 7, 3}
	o := gates.Dense_Op{a = a, d = 2, epoch = 1}
	op := gates.dense_operator(&o)
	p: wv.Wv_Partition
	s: wv.Wv_Label_Schedule
	wv.partition_even(&p, 2, 1)
	wv.labels_make(&s, .STANDARD, 2)
	acc, sx, y: [2]i64
	st: wv.Wv_Stream
	thread: wv.Wv_Thread
	keep: [4]i64
	wv.stream_begin(&st, &op, &p, &s, {1, 10}, acc[:], sx[:], y[:], keep[:], 0)
	expect(t, wv.stream_step(&st), wv.Wv_Status.UNSET)
	expect(t, [2]i64{y[0], y[1]}, [2]i64{52, 37})
	expect(t, wv.stream_run(&st, 9), wv.Wv_Status.UNSET)
	r := wv.stream_finish(&st, false, &thread)
	expect(t, r.status, wv.Wv_Status.CERTIFIED_EXACT)
	expect(t, acc, [2]i64{2, 30})
	view, work, _ := wv.spectral_forward(keep[:], 2, 1)
	expect(t, work, u64(4))
	testing.expect(t, slice.equal(wv.channel(&view, 1), []i64{100, 14})) // twice 50 and 7
}

@(test)
the_smallest_number_needs_64_bits :: proc(t: ^testing.T) {
	expect(t, wv.bits_of(min(i64)), uint(64))
	expect(t, wv.bits_of_all({1, min(i64), -3}), uint(64))
	expect(t, wv.bits_of_all({}), uint(0))
}

@(test)
next_log_and_ranks :: proc(t: ^testing.T) {
	for want, i in ([9]uint{0, 0, 1, 2, 2, 3, 3, 3, 3}) { expect(t, wv.next_log(i), want) }
	s: wv.Wv_Label_Schedule
	wv.labels_make(&s, .STANDARD, 8)
	expect(t, wv.labels_rank(&s), 3)
	wv.labels_make(&s, .ODD_PARITY, 8)
	expect(t, wv.labels_rank(&s), 4)
}

@(test)
a_five_ring_needs_three_colors :: proc(t: ^testing.T) {
	g: wv.Wv_Graph
	g.n = 5
	for i in 0 ..< 5 { wv.graph_link(&g, i, (i + 1) % 5) }
	testing.expect(t, !wv.graph_link(&g, 0, 5))
	c: wv.Wv_Coloring
	wv.graph_color(&g, .DSATUR, &c)
	testing.expect(t, !c.proven) // the largest clique has two blocks
	wv.color_exact(&g, 1000, &c)
	testing.expect(t, c.proven && c.colors == 3 && c.lower == 3)
}

@(test)
an_unlimited_search_can_be_cut_short :: proc(t: ^testing.T) {
	r := gates.Rng{4}
	g := gates.random_graph(&r, 60, 50)
	c: wv.Wv_Coloring
	wv.graph_color(&g, .GREEDY, &c)
	before := c.colors
	testing.expect(t, wv.color_exact(&g, 500, &c) <= 500 && !c.proven && c.colors <= before)
	expect(t, wv.coloring_clashes(&g, c.color[:60]), 0)
}

@(test)
coverage_is_rounded_down :: proc(t: ^testing.T) {
	a := wv.Wv_Audit_State{pairs = 1000, excited = 999}
	expect(t, wv.audit_coverage(&a), u8(254))
	a.excited = 1000
	expect(t, wv.audit_coverage(&a), u8(255))
}

@(test)
a_dispatched_refusal_zeroes_the_output :: proc(t: ^testing.T) {
	o := gates.Dense_Op{kind = .HALVED, a = {1, 0, 0, 1}, d = 2, epoch = 1}
	op := gates.dense_operator(&o)
	p: wv.Wv_Partition
	wv.partition_even(&p, 2, 1)
	out, sx, y, shadow, rows := [2]i64{8, 9}, [2]i64{}, [2]i64{}, [2]i64{}, [2]i64{}
	w := new(wv.Wv_Workspace)
	defer free(w)
	w.out, w.sx, w.y, w.shadow, w.rows = out[:], sx[:], y[:], shadow[:], rows[:]
	rent, thread := wv.RENT_DEFAULT, wv.Wv_Thread{}
	q := wv.Wv_Request{channels = 1, memory_bytes = 1 << 20, max_calls = 99, epoch_stable = true}
	r := wv.project_blocks(&rent, &q, &op, &p, nil, nil, {1, 2}, w, &thread)
	expect(t, r.route, wv.Wv_Route.REFUSE)
	expect(t, r.status, wv.Wv_Status.REFUSED_UNSUPPORTED)
	expect(t, out, [2]i64{0, 0})
}
