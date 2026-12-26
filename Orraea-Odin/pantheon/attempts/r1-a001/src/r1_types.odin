package pantheon_r1

// ============================================================================
// PANTHEON-R1-a001 · Reaction R1 (echomantia x walshveil)
// Read-only composition over frozen echomantia/src and walshveil/src.
// Zero binary-real, zero loop-control keyword, zero division or remainder,
// zero world imports, zero heap allocations in hot paths.
// ============================================================================

import echo "../../../../echomantia/src"

// Thin read-only composition port (zero edits to frozen echomantia or walshveil).
R1_Port :: struct {
	probe:           echo.Probe_Port,
	eval_linear_vec: proc "contextless" (ctx: rawptr, x: []i64, y: []i64) -> bool,
	op_epoch:        proc "contextless" (ctx: rawptr) -> u64,
}

R1_Isomer :: enum u8 {
	ECHO_ONLY      = 0,
	ISO_A_SEQ      = 1,
	ISO_B_REG      = 2,
	ISO_C_FEEDBACK = 3,
	ISO_D_PARALLEL = 4,
}

R1_Status :: enum u8 {
	UNSET             = 0,
	OK_CLEAN          = 1,
	OK_REVISED        = 2,
	DETECTED_ONLY     = 3,
	REFUSED_AMBIGUOUS = 4,
	REFUSED_CONTRACT  = 5,
}

R1_FLAG_DIFF_PARALLAX_FIRED :: u8(1 << 0)
R1_FLAG_ECHO_MOMENT_FIRED   :: u8(1 << 1)
R1_FLAG_PEELED              :: u8(1 << 2)
R1_FLAG_FLASHED_RESIDUAL    :: u8(1 << 3)
R1_FLAG_GHOST_GUARD_FIRED   :: u8(1 << 4)
R1_FLAG_COORDS_INVALIDATED  :: u8(1 << 5)

// Exact 64-byte cache-line-aligned chained receipt ABI.
R1_Receipt_64 :: struct #align (64) {
	tick_u64:      u64,       // 0..8
	chart_digest:  u64,       // 8..16
	origin_root:   u64,       // 16..24
	isomer_id:     R1_Isomer, // 24
	status:        R1_Status, // 25
	flags:         u8,        // 26
	_pad0:         u8,        // 27
	_pad1:         u32,       // 28..32
	scalar_probes: u32,       // 32..36
	vector_calls:  u32,       // 36..40
	edges_peeled:  u16,       // 40..42
	ambig_rows:    u16,       // 42..44
	t_diff_echo:   u16,       // 44..46
	n_ports:       u16,       // 46..48
	aux_digest:    u64,       // 48..56
	_pad2:         u64,       // 56..64
}
#assert(size_of(R1_Receipt_64) == 64 && align_of(R1_Receipt_64) == 64)

// Caller-supplied zero-allocation scratch for all R1 isomers (N <= 64).
R1_MAX_N :: 64
R1_MAX_LOG :: 6

R1_Scratch :: struct {
	x:      [R1_MAX_N]i64,
	base:   [R1_MAX_N]i64,
	base0:  [R1_MAX_N]i64,
	shadow: [R1_MAX_N]i64,
	sx:     [R1_MAX_N]i64,
	y:      [R1_MAX_N]i64,
	rows:   [R1_MAX_N * R1_MAX_LOG]i64,
	live_y: [R1_MAX_N]i64,
	ambig:  [R1_MAX_N]u16,
	n_amb:  int,
}

R1_Thread :: struct {
	root: u64,
	tick: u64,
}

r1_mix64 :: #force_inline proc "contextless" (x: u64) -> u64 {
	return echo.mix64(x)
}

r1_absorb :: #force_inline proc "contextless" (h, w: u64) -> u64 {
	return echo.absorb(h, w)
}

r1_receipt_root :: proc "contextless" (previous: u64, r: ^R1_Receipt_64) -> u64 {
	words := transmute([8]u64)r^
	h := previous
	for w, i in words {
		if i != 2 {
			h = r1_absorb(h, w)
		}
	}
	return h
}

r1_receipt_seal :: proc "contextless" (th: ^R1_Thread, r: ^R1_Receipt_64) {
	th.tick += 1
	r.tick_u64 = th.tick
	r.origin_root = r1_receipt_root(th.root, r)
	th.root = r.origin_root
}

r1_next_log :: proc "contextless" (n: int) -> uint {
	m: uint = 0
	v := 1
	for v < n {
		v <<= 1
		m += 1
	}
	return m
}

r1_toggle_chart_edge :: #force_inline proc "contextless" (chart: ^echo.Echo_Chart_1216, u, v: int) {
	if u == v || u < 0 || v < 0 || u >= int(chart.n_ports) || v >= int(chart.n_ports) {
		return
	}
	chart.adj[u] ~= u64(1) << uint(v)
	chart.adj[v] ~= u64(1) << uint(u)
}

r1_invalidate_coords :: #force_inline proc "contextless" (chart: ^echo.Echo_Chart_1216) {
	chart.coords = {}
	chart.chart_dim = 0
	chart.is_partial_cube = 0
}

r1_lowest_port :: #force_inline proc "contextless" (mask: u64) -> int {
	return int(echo.lowest_port(mask))
}
