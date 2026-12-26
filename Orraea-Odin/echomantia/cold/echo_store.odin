// Snapshot of charts and their sealed receipts. Every load replays the whole receipt chain.
package echomantia_cold

import echo "../src"
import "core:crypto/sha2"
import "core:math/bits"
import "core:mem"

MAGIC :: "ECHOMNT1"
VERSION :: u32(1)
HEAD :: 24
SEAL :: 32
CORRUPT_EXIT :: 4

Store_Error :: enum {
	NONE,
	BAD_SIZE,
	BAD_HEAD,
	BAD_SEAL,
	BAD_RECEIPT,
	BAD_CHAIN,
	BAD_CHART,
}

// Layout: magic, version, chart count, receipt count, zero; charts; receipts; SHA-256 of all of it. Little-endian.
snapshot_size :: proc(charts, receipts: int) -> int {
	return HEAD + charts * size_of(echo.Echo_Chart_1216) + receipts * size_of(echo.Echo_Receipt_64) + SEAL
}

snapshot_write :: proc(charts: []echo.Echo_Chart_1216, receipts: []echo.Echo_Receipt_64, out: []u8) -> bool {
	if len(out) != snapshot_size(len(charts), len(receipts)) {
		return false
	}
	copy(out, MAGIC)
	head := [4]u32{VERSION, u32(len(charts)), u32(len(receipts)), 0}
	copy(out[8:], mem.slice_to_bytes(head[:]))
	at := HEAD + copy(out[HEAD:], mem.slice_to_bytes(charts))
	copy(out[at:], mem.slice_to_bytes(receipts))
	snapshot_reseal(out)
	return true
}

snapshot_reseal :: proc(data: []u8) {
	seal := sha256_of(data[:len(data) - SEAL])
	copy(data[len(data) - SEAL:], seal[:])
}

sha256_of :: proc(data: []u8) -> (digest: [SEAL]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, data)
	sha2.final(&ctx, digest[:])
	return
}

// charts and receipts must be large enough; the counts found are returned.
snapshot_read :: proc(data: []u8, charts: []echo.Echo_Chart_1216, receipts: []echo.Echo_Receipt_64) -> (n_charts, n_receipts: int, err: Store_Error) {
	if len(data) < HEAD + SEAL {
		return 0, 0, .BAD_SIZE
	}
	head: [4]u32
	copy(mem.slice_to_bytes(head[:]), data[8:HEAD])
	if string(data[:8]) != MAGIC || head[0] != VERSION || head[3] != 0 {
		return 0, 0, .BAD_HEAD
	}
	if u64(head[1]) > u64(len(charts)) || u64(head[2]) > u64(len(receipts)) || len(data) != snapshot_size(int(head[1]), int(head[2])) {
		return 0, 0, .BAD_SIZE
	}
	seal := sha256_of(data[:len(data) - SEAL])
	if string(seal[:]) != string(data[len(data) - SEAL:]) {
		return 0, 0, .BAD_SEAL
	}
	n_charts, n_receipts = int(head[1]), int(head[2])
	at := HEAD + copy(mem.slice_to_bytes(charts[:n_charts]), data[HEAD:])
	copy(mem.slice_to_bytes(receipts[:n_receipts]), data[at:])

	thread: echo.Echo_Thread
	for &r in receipts[:n_receipts] {
		if u8(r.stage_op) > 4 || u8(r.aperture_kind) > 8 || u8(r.status) == 0 || u8(r.status) > 10 || r.flags > 31 {
			return 0, 0, .BAD_RECEIPT
		}
		if r.tick_u64 != thread.tick + 1 || r.origin_root != echo.receipt_root(thread.root, &r) {
			return 0, 0, .BAD_CHAIN
		}
		thread = {r.origin_root, r.tick_u64}
	}
	for &chart in charts[:n_charts] {
		if !chart_sound(&chart, receipts[:n_receipts]) {
			return 0, 0, .BAD_CHART
		}
	}
	return
}

// The chart matches a receipt in the chain, its edges are seen from both ends, and its moments and labels follow.
@(private)
chart_sound :: proc(chart: ^echo.Echo_Chart_1216, receipts: []echo.Echo_Receipt_64) -> bool {
	n := int(chart.n_ports)
	at := chart.last.tick_u64
	if n == 0 || n > echo.MAX_PORTS || int(chart.origin_port) >= n || at == 0 || at > u64(len(receipts)) {
		return false
	}
	if receipts[at - 1] != chart.last || chart.last.aux_digest != echo.chart_digest(chart) {
		return false
	}
	for u in 0 ..< n {
		for v in 0 ..< 64 {
			lit := chart.adj[u] >> uint(v) & 1
			if lit == 1 && (v >= n || v == u) || v < n && lit != chart.adj[v] >> uint(u) & 1 {
				return false
			}
			if chart.is_partial_cube == 1 && lit == 1 && bits.count_ones(chart.coords[u] ~ chart.coords[v]) != 1 {
				return false
			}
		}
	}
	m257, m263: [echo.MOMENTS]u16
	echo.chart_predict_moments(chart, &m257, &m263)
	return m257 == chart.base_m257 && m263 == chart.base_m263
}
