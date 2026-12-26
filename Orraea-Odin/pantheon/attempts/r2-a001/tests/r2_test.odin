package pantheon_r2_tests

import "core:mem"
import "core:testing"
import r2 "../src"
import fm "../../../../ferryman/src"
import ygg "../../../../yggdrasil/src"

@(test)
test_r2_abi_and_sizes :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(r2.R2_Receipt_64), 64)
	testing.expect_value(t, align_of(r2.R2_Receipt_64), 64)
	testing.expect(t, size_of(ygg.Zoom_Node) > 0, "Zoom_Node > 0")
	testing.expect(t, size_of(fm.Tide) > 0, "Tide > 0")
}

@(test)
test_r2_permille_and_chain :: proc(t: ^testing.T) {
	testing.expect_value(t, r2.r2_permille(0, 100), u32(0))
	testing.expect_value(t, r2.r2_permille(100, 100), u32(1000))
	testing.expect_value(t, r2.r2_permille(1, 2), u32(500))
	testing.expect_value(t, r2.r2_permille(85, 100), u32(850))
	testing.expect_value(t, r2.r2_permille(5, 0), u32(0))

	ch := r2.R2_Chain{root = r2.R2_ORIGIN}
	buf: [64 * 4]u8
	for i in 0 ..< 4 {
		rec := r2.R2_Receipt_64{
			isomer_id = .ISO_D_TIDE_RENT_PROBE,
			status = .OK_MATERIALIZED,
			rank_conc_pm = 900,
			rebuilds_u16 = u16(i),
		}
		r2.r2_receipt_seal(&ch, &rec)
		mem.copy(&buf[i * 64], &rec, 64)
	}
	ok, root, cnt := r2.r2_verify_chain_bytes(buf[:])
	testing.expect(t, ok, "clean chain verifies")
	testing.expect_value(t, cnt, 4)
	testing.expect_value(t, root, ch.root)

	buf[77] ~= 0x01
	ok2, _, _ := r2.r2_verify_chain_bytes(buf[:])
	testing.expect(t, !ok2, "tampered chain must fail")
}

@(test)
test_r2_probe_clustered_vs_diffuse :: proc(t: ^testing.T) {
	N :: 256
	D :: 16
	coords := make([]i32, N * D)
	defer delete(coords)
	probe_buf := make([]i32, r2.R2_PROBE_PTS * D)
	defer delete(probe_buf)
	rng := r2.R2_Rng{0x1234_5678}

	// Clustered: 8 tight clusters spread wide
	for i in 0 ..< N {
		cl := i & 7
		base := i32((cl - 4) * 300)
		for j in 0 ..< D {
			coords[i * D + j] = base + r2.r2_rng_range_i32(&rng, -10, 10)
		}
	}
	pc := ygg.Points{coords = coords, n = N, dim = D}
	cl_ok, _, _, _ := r2.r2_probe_clusterable(pc, probe_buf, 0x999)
	testing.expect(t, cl_ok, "tight clusters must pass probe")

	// Diffuse uniform [-2000, 2000]
	for i in 0 ..< N * D {
		coords[i] = r2.r2_rng_range_i32(&rng, -2000, 2000)
	}
	pd := ygg.Points{coords = coords, n = N, dim = D}
	df_ok, _, _, _ := r2.r2_probe_clusterable(pd, probe_buf, 0x999)
	testing.expect(t, !df_ok, "uniform diffuse must fail probe")
}

@(test)
test_r2_zero_warm_allocs_10k :: proc(t: ^testing.T) {
	N :: 128
	D :: 8
	coords := make([]i32, N * D)
	defer delete(coords)
	rng := r2.R2_Rng{0xABCD_0001}
	for i in 0 ..< N {
		cl := i & 3
		base := i32((cl - 2) * 200)
		for j in 0 ..< D {
			coords[i * D + j] = base + r2.r2_rng_range_i32(&rng, -8, 8)
		}
	}
	p := ygg.Points{coords = coords, n = N, dim = D}

	st: r2.R2_Dynamic_State
	r2.r2_state_init(&st, .ISO_D_TIDE_RENT_PROBE, p, 4)
	defer r2.r2_state_destroy(&st)

	front := make([]ygg.Front, len(st.tree.nodes) + 8)
	defer delete(front)
	hits := make([]ygg.Hit, 10)
	defer delete(hits)
	q: [D]i32
	moved := [1]i32{0}

	// Enable Tracking_Allocator strictly around the 10,000 steady-state hot calls
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	for it in 0 ..< 10_000 {
		m := i32(it & (N - 1))
		moved[0] = m
		coords[int(m) * D] += 1 if (it & 1) == 0 else -1
		_ = r2.r2_expand_moved(&st, moved[:])
		_, _ = r2.r2_track_moves(&st, moved[:])
		for j in 0 ..< D { q[j] = coords[int(m) * D + j] }
		_, ok := ygg.zoom_topk(&st.tree, q[:], 10, front, hits)
		if !ok { testing.fail(t) }
	}
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, track.total_memory_allocated, i64(0))
	testing.expect_value(t, len(track.bad_free_array), 0)
}
