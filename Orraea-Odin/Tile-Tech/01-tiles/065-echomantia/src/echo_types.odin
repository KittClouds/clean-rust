// ECHOMANTIA: integer-only active probing of an unknown graph through a callback port.
// Nothing in this package ever sees the graph itself. It sends probes and pays for each one.
package echomantia

MAX_PORTS :: 64
MAX_SERIES :: 96
MOMENTS :: 16

Echo_Stage :: enum u8 {
	ECHO            = 0,
	RESONANCE       = 1,
	APERTURE        = 2,
	CARTOGRAPHIA    = 3,
	MORPHOGEOMETRIA = 4,
}

Aperture_Kind :: enum u8 {
	WAVE_1D_OR_GRAPH = 0,
	MLS31_CHIRP      = 1,
	LIN_1PT          = 2,
	LIN_2PT          = 3,
	NONLIN_1PT_SQ    = 4,
	ZENO_UNIFORM     = 5,
	ZENO_LOCALIZED   = 6,
	HADAMARD_2PT     = 7,
	FLASH_1HOP       = 8,
}

Echo_Status :: enum u8 {
	UNSET                    = 0, // a zeroed receipt never reads as valid
	OK_EXACT                 = 1,
	OK_ESTIMATED             = 2,
	OK_REVISED               = 3,
	REFUSED_INSUFFICIENT_LEN = 4,
	REFUSED_NON_LINEAR_DRIFT = 5,
	REFUSED_AMBIGUOUS_LABEL  = 6,
	REFUSED_ODD_CYCLE        = 7,
	REFUSED_NON_PARTIAL_CUBE = 8,
	REFUSED_DIM_OVERFLOW     = 9,
	REFUSED_INVALID_PORT     = 10,
}

ECHO_FLAG_BM_CERT :: u8(1 << 0)
ECHO_FLAG_PARSEVAL_OK :: u8(1 << 1)
ECHO_FLAG_DUAL_PRIME_OK :: u8(1 << 2)
ECHO_FLAG_SAT_HIT :: u8(1 << 3)
ECHO_FLAG_ISO_REFUSED :: u8(1 << 4)

Echo_Receipt_64 :: struct #align (64) {
	tick_u64:       u64, // position in its thread, from 1
	echo_digest:    u64, // digest of the returned signal
	origin_root:    u64, // chains this receipt to the one before it
	stage_op:       Echo_Stage,
	aperture_kind:  Aperture_Kind,
	status:         Echo_Status,
	flags:          u8,
	bm_order_l:     u16,
	hankel_rank:    u16,
	est_lag_or_rad: u16,
	chart_dim:      u16,
	witness_a:      u32,
	witness_b:      u32,
	probes_billed:  u32,
	l2_energy_lo:   u64,
	aux_digest:     u64,
}
#assert(size_of(Echo_Receipt_64) == 64 && align_of(Echo_Receipt_64) == 64)

Echo_Chart_1216 :: struct #align (64) {
	adj:             [64]u64,
	coords:          [64]u64,
	base_m257:       [16]u16,
	base_m263:       [16]u16,
	n_ports:         u16,
	chart_dim:       u16,
	origin_port:     u8,
	is_partial_cube: u8,
	_pad0:           [58]u8,
	last:            Echo_Receipt_64, // the last operation that changed this chart
}
#assert(size_of(Echo_Chart_1216) == 1216 && align_of(Echo_Chart_1216) == 64)

Drive_Law :: enum u8 {
	LINEAR, // x <- A x
	SQUARED, // x <- (A x)^2, pointwise
}

Wave_Law :: enum u8 {
	EXACT_SPLIT, // next = neighbour sum - previous, first step split in half
	LEAPFROG, // rounded, optionally damped, clamped to i16
}

Wave_Spec :: struct {
	source, receiver: u16,
	amplitude:        i32,
	law:              Wave_Law,
	deg_shift:        u8,
	c_shift:          u8,
	damp_shift:       u8, // 0 means no damping
}

Shell_Start :: enum u8 {
	UNIFORM, // every lit neighbour starts at 1; the reply is the total
	LOCALIZED, // one lit neighbour starts at 1; the reply is read at the same place
}

// The only way to reach a world. Each callback is one billed probe.
Probe_Port :: struct {
	ctx:                rawptr, // belongs to the world; never opened here
	n_ports:            u16,
	// one launch, its returns reported modulo both primes: out[t] = <receiver| A^t |source>
	emit_linear_mod:    proc(ctx: rawptr, source, receiver: u16, law: Drive_Law, out257, out263: []u16) -> bool,
	emit_wave:          proc(ctx: rawptr, spec: Wave_Spec, out: []i32) -> (sat_hits: u32, ok: bool),
	emit_1hop_flash:    proc(ctx: rawptr, port: u16) -> (lit: u64, ok: bool),
	emit_clamped_shell: proc(ctx: rawptr, center: u16, start: Shell_Start, pulse: u16, out: []u64) -> bool,
	emit_coincidence:   proc(ctx: rawptr, u, v: u16) -> (mass, interaction: u32, ok: bool),
}

// Receipts made on one thread form a chain, so none can be changed, dropped or reordered unnoticed.
Echo_Thread :: struct {
	root: u64,
	tick: u64,
}

mix64 :: proc "contextless" (x: u64) -> u64 {
	z := x
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

absorb :: proc "contextless" (h, word: u64) -> u64 {
	return mix64((h ~ word) + 0x9e3779b97f4a7c15)
}

digest_u16 :: proc "contextless" (start: u64, xs: []u16) -> u64 {
	h := absorb(start, u64(len(xs)))
	for x in xs {
		h = absorb(h, u64(x))
	}
	return h
}

digest_i32 :: proc "contextless" (start: u64, xs: []i32) -> u64 {
	h := absorb(start, u64(len(xs)))
	for x in xs {
		h = absorb(h, u64(u32(x)))
	}
	return h
}

digest_u64 :: proc "contextless" (start: u64, xs: []u64) -> u64 {
	h := absorb(start, u64(len(xs)))
	for x in xs {
		h = absorb(h, x)
	}
	return h
}

receipt_root :: proc "contextless" (previous: u64, r: ^Echo_Receipt_64) -> u64 {
	words := transmute([8]u64)r^
	h := previous
	for w, i in words {
		if i != 2 {
			h = absorb(h, w)
		}
	}
	return h
}

receipt_seal :: proc "contextless" (thread: ^Echo_Thread, r: ^Echo_Receipt_64) {
	thread.tick += 1
	r.tick_u64 = thread.tick
	r.origin_root = receipt_root(thread.root, r)
	thread.root = r.origin_root
}

// Covers every byte of the chart except its receipt.
chart_digest :: proc "contextless" (chart: ^Echo_Chart_1216) -> u64 {
	words := cast(^[152]u64)chart
	return digest_u64(0, words[:144])
}
