package physis

// ============================================================================
// PHYSIS a001 · Core Types & 64-Byte Cache-Line Receipt ABI
// Zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// Classical exact integer and symbolic computation only.
// Authority: proposed / Qualification: HOLD (ai_only_self_audit).
// ============================================================================

PHYSIS_MAGIC   :: u32(0x5048_0001) // "PH" v1
PHYSIS_SEED0   :: u64(0x5048_5953_4953_0001)

Physis_Module :: enum u8 {
	OCTAVA       = 0,
	RESERVOIR    = 1,
	INTERFERENCE = 2,
	DECOHERENCE  = 3,
	CORRELATION  = 4,
}

Physis_Status :: enum u8 {
	OK_REVERSIBLE         = 0,
	OK_IRREVERSIBLE       = 1,
	OK_JOINT_SIM          = 2,
	BACKPRESSURE_OCCUPIED = 3,
	EMPTY_RESERVOIR       = 4,
	FULL_SINK             = 5,
	TRANSPARENT_PASS      = 6,
	REFRACTORY_BLOCKED    = 7,
	REFUSED_OVERFLOW      = 8,
	REFUSED_NON_UNITARY   = 9,
	REFUSED_COMM_LEAK     = 10,
	REFUSED_SELECTION_BIAS = 11,
	REFUSED_SETTING_DEP   = 12,
}

// 64-byte cache-line-aligned receipt returned by public operations.
Physis_Receipt_64 :: struct #align(64) {
	result_u64:  u64,           // 0..8
	aux_u64:     u64,           // 8..16
	norm_u_i64:  i64,           // 16..24  (u in u + v*sqrt(2))
	norm_v_i64:  i64,           // 24..32  (v in u + v*sqrt(2))
	state_epoch: u64,           // 32..40
	origin_root: u64,           // 40..48  (bijective hash chain)
	sde_i32:     i32,           // 48..52
	ops_u32:     u32,           // 52..56
	module:      Physis_Module, // 56
	status:      Physis_Status, // 57
	flags:       u16,           // 58..60
	magic:       u32,           // 60..64
}
#assert(size_of(Physis_Receipt_64) == 64 && align_of(Physis_Receipt_64) == 64)
#assert(offset_of(Physis_Receipt_64, result_u64) == 0)
#assert(offset_of(Physis_Receipt_64, aux_u64) == 8)
#assert(offset_of(Physis_Receipt_64, norm_u_i64) == 16)
#assert(offset_of(Physis_Receipt_64, norm_v_i64) == 24)
#assert(offset_of(Physis_Receipt_64, state_epoch) == 32)
#assert(offset_of(Physis_Receipt_64, origin_root) == 40)
#assert(offset_of(Physis_Receipt_64, sde_i32) == 48)
#assert(offset_of(Physis_Receipt_64, ops_u32) == 52)
#assert(offset_of(Physis_Receipt_64, module) == 56)
#assert(offset_of(Physis_Receipt_64, status) == 57)
#assert(offset_of(Physis_Receipt_64, flags) == 58)
#assert(offset_of(Physis_Receipt_64, magic) == 60)

// Receipt chain state (zero heap allocations).
Physis_Chain :: struct {
	epoch: u64,
	root:  u64,
}

ph_chain_init :: proc "contextless" (seed: u64 = PHYSIS_SEED0) -> Physis_Chain {
	return Physis_Chain{epoch = 0, root = seed}
}

// Bijective SplitMix64 mixing step (zero division, zero modulo).
ph_sm64_next :: #force_inline proc "contextless" (st: ^u64) -> u64 {
	st^ += 0x9e37_79b9_7f4a_7c15
	z := st^
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

ph_mix64 :: #force_inline proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9e37_79b9_7f4a_7c15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

// Advance receipt chain and seal a Physis_Receipt_64 (pure integer, bijective chaining).
ph_receipt_emit :: proc "contextless" (
	ch: ^Physis_Chain,
	module: Physis_Module,
	status: Physis_Status,
	result_u64: u64,
	aux_u64: u64,
	norm_u: i64,
	norm_v: i64,
	sde: i32,
	ops: u32,
	flags: u16 = 0,
) -> Physis_Receipt_64 {
	ch.epoch += 1
	tag := ch.root
	tag = ph_mix64(tag, ch.epoch)
	tag = ph_mix64(tag, u64(module) | (u64(status) << 8) | (u64(flags) << 16) | (u64(ops) << 32))
	tag = ph_mix64(tag, result_u64)
	tag = ph_mix64(tag, aux_u64)
	tag = ph_mix64(tag, u64(norm_u) ~ (u64(norm_v) << 1))
	tag = ph_mix64(tag, u64(sde))
	ch.root = tag
	return Physis_Receipt_64{
		result_u64  = result_u64,
		aux_u64     = aux_u64,
		norm_u_i64  = norm_u,
		norm_v_i64  = norm_v,
		state_epoch = ch.epoch,
		origin_root = tag,
		sde_i32     = sde,
		ops_u32     = ops,
		module      = module,
		status      = status,
		flags       = flags,
		magic       = PHYSIS_MAGIC,
	}
}

ph_iabs64 :: #force_inline proc "contextless" (x: i64) -> i64 {
	return -x if x < 0 else x
}

ph_iabs128 :: #force_inline proc "contextless" (x: i128) -> i128 {
	return -x if x < 0 else x
}
