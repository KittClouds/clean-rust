package pantheon_r3_tests

import "core:math/bits"
import "core:mem"
import "core:testing"
import r3 "../src"
import echo "../../../../echomantia/src"
import pr "../../../../prismatic/src"

@(test)
test_r3_abi_and_probe_counts :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(r3.R3_Receipt_64), 64)
	testing.expect_value(t, align_of(r3.R3_Receipt_64), 64)
	testing.expect_value(t, size_of(echo.Echo_Chart_1216), 1216)

	probes: [64]u64
	unk: [16]u8
	for i in 0 ..< 16 { unk[i] = u8(i) }

	// ISO_A: 16 rows x m=16
	a_tot := 16 * r3.r3_build_ft_probes(unk[:16], 1, probes[:])
	// ISO_C/D: m = 15, 14, ..., 1, 0
	c_tot := 0
	for u in 0 ..< 16 {
		m := 15 - u
		c_tot += r3.r3_build_ft_probes(unk[:m], 1, probes[:])
	}
	testing.expect_value(t, a_tot, 384)
	testing.expect_value(t, c_tot, 219)
}

@(test)
test_r3_probe_code_single_fault_m1_16 :: proc(t: ^testing.T) {
	obs := new(pr.Observer); defer free(obs)
	scr := new(pr.Fault_Scratch); defer free(scr)
	probes: [64]u64
	unk: [16]u8
	for i in 0 ..< 16 { unk[i] = u8(i) }

	for m in 1 ..= 16 {
		np := r3.r3_build_ft_probes(unk[:m], 1, probes[:])
		true_a := u64(0xA55A) & ((u64(1) << uint(m)) - 1)
		true_b := u8(m & 1)
		for f_idx in 0 ..< np {
			_ = pr.cal_init(obs, m)
			for pi in 0 ..< np {
				rd := u8(bits.count_ones(true_a & probes[pi]) & 1) ~ true_b
				if pi == f_idx { rd ~= 1 }
				_ = pr.cal_feed(obs, probes[pi], rd, 0, u8(pi))
			}
			for j in 0 ..< m {
				ver := pr.aegis_decide(obs, u64(1) << uint(j), 1, scr, 4096)
				want := u8((true_a >> uint(j)) & 1)
				if ver.outcome != .RESOLVED || ver.value != want {
					testing.fail(t)
					return
				}
			}
		}
	}
}

@(test)
test_r3_chain_and_permille :: proc(t: ^testing.T) {
	testing.expect_value(t, r3.r3_permille(219, 384), u32(570))
	ch := r3.R3_Chain{root = r3.R3_ORIGIN}
	buf: [64 * 4]u8
	for i in 0 ..< 4 {
		rec := r3.R3_Receipt_64{isomer_id = .ISO_D_FULL_AUDIT, status = .OK_CERTIFIED_ISOMETRY, cal_probes = 219}
		r3.r3_receipt_seal(&ch, &rec)
		mem.copy(&buf[i * 64], &rec, 64)
	}
	ok, root, cnt := r3.r3_verify_chain_bytes(buf[:])
	testing.expect(t, ok && cnt == 4 && root == ch.root, "clean chain ok")
	buf[99] ~= 0x01
	ok2, _, _ := r3.r3_verify_chain_bytes(buf[:])
	testing.expect(t, !ok2, "tampered chain fails")
}

Dummy_Ctx :: struct {
	adj:  [16]u64,
	bias: [16]u8,
}

dummy_read :: proc "contextless" (ctx: rawptr, port_u: u16, x_mask: u64, probe_idx: u16) -> (u8, bool) {
	c := (^Dummy_Ctx)(ctx)
	_ = probe_idx
	return u8(bits.count_ones(c.adj[port_u] & x_mask) & 1) ~ c.bias[port_u], true
}

dummy_emit :: proc "contextless" (ctx: rawptr, origin: u16, out257, out263: []u16) -> bool {
	c := (^Dummy_Ctx)(ctx)
	ch: echo.Echo_Chart_1216
	ch.n_ports = 16
	ch.origin_port = u8(origin)
	for i in 0 ..< 16 { ch.adj[i] = c.adj[i] }
	m257, m263: [echo.MOMENTS]u16
	echo.chart_predict_moments(&ch, &m257, &m263)
	copy(out257, m257[:])
	copy(out263, m263[:])
	return true
}

@(test)
test_r3_zero_warm_allocs_10k :: proc(t: ^testing.T) {
	// 4x4 torus
	dc: Dummy_Ctx
	for r in 0 ..< 4 {
		for col in 0 ..< 4 {
			u := r * 4 + col
			dc.adj[u] = (u64(1) << uint(((r + 1) & 3) * 4 + col)) |
				(u64(1) << uint(((r + 3) & 3) * 4 + col)) |
				(u64(1) << uint(r * 4 + ((col + 1) & 3))) |
				(u64(1) << uint(r * 4 + ((col + 3) & 3)))
			dc.bias[u] = u8(u & 1)
		}
	}
	port := r3.R3_Sensor_Port{ctx = &dc, n_ports = 16, read_affine_probe = dummy_read, emit_linear_mod = dummy_emit}
	obs := new(pr.Observer); defer free(obs)
	scr := new(pr.Fault_Scratch); defer free(scr)
	chart := new(echo.Echo_Chart_1216); defer free(chart)
	eth: echo.Echo_Thread

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	for _ in 0 ..< 10_000 {
		res := r3.r3_run_isomer(port, .ISO_D_FULL_AUDIT, 1, obs, scr, chart, &eth)
		if res.status != .OK_CERTIFIED_ISOMETRY { testing.fail(t); break }
	}
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, track.total_memory_allocated, i64(0))
	testing.expect_value(t, len(track.bad_free_array), 0)
}
