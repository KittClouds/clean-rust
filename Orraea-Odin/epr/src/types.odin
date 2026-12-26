package epr

// Receipts, status codes and the receipt chain. Whole numbers only; no procedure here can allocate.

MAGIC :: u32(0x4550_5231) // "EPR1"
SEED  :: u64(0x4550_525F_4130_0001)

Organ :: enum u8 {
	WERNER       = 0,
	MERMIN       = 1,
	MONOGAMY     = 2,
	POLYTOPES    = 3,
	SWAPPING     = 4,
}

Status :: enum u8 {
	OK                     = 0,
	OK_NO_VIOLATION        = 1, // none of the settings tried passes the local bound
	OK_NONLOCAL            = 2, // a local bound is passed, the quantum bound is not
	OK_ABOVE_QUANTUM       = 3, // past 2*sqrt(2): no quantum state does this
	OK_BOUND_HELD          = 4,
	REFUSED_OVERFLOW       = 5, // a number, a qubit index or a power of sqrt(2) is out of range
	REFUSED_NON_UNITARY    = 6, // the squared norm is not 1, or the requested gate is not a unitary map
	REFUSED_SELECTION_BIAS = 7, // so many partners were lost that a local model can explain the value
	REFUSED_SIGNALING      = 8, // one side's statistics depend on the other side's setting
	REFUSED_INPUT          = 9, // counts that cannot be counts
}

// value_u + value_v*sqrt(2) is the numerator over 1 << den_shift.
Epr_Receipt_64 :: struct #align(64) {
	result_u64:   u64,
	aux_u64:      u64,
	value_u_i64: i64,
	value_v_i64: i64,
	state_epoch:  u64,
	origin_root:  u64,
	den_shift_i32:      i32,
	ops_u32:      u32,
	organ:        Organ,
	status:       Status,
	flags:        u16,
	magic:        u32,
}
#assert(size_of(Epr_Receipt_64) == 64 && align_of(Epr_Receipt_64) == 64)
#assert(offset_of(Epr_Receipt_64, origin_root) == 40)
#assert(offset_of(Epr_Receipt_64, den_shift_i32) == 48)
#assert(offset_of(Epr_Receipt_64, organ) == 56)
#assert(offset_of(Epr_Receipt_64, magic) == 60)

Chain :: struct {
	epoch: u64,
	root:  u64,
}

chain_init :: proc "contextless" (seed: u64 = SEED) -> Chain {
	return {0, seed}
}

// For a fixed word this is a bijection of the root, and for a fixed root a bijection of the word. Not cryptographic.
mix :: #force_inline proc "contextless" (root, word: u64) -> u64 {
	z := (root ~ word) + 0x9e37_79b9_7f4a_7c15
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

// Root after a receipt: every field except origin_root itself goes in.
receipt_root :: proc "contextless" (previous: u64, r: ^Epr_Receipt_64) -> u64 {
	h := mix(previous, r.state_epoch)
	h = mix(h, u64(r.organ) | u64(r.status) << 8 | u64(r.flags) << 16 | u64(r.magic) << 32)
	h = mix(h, u64(u32(r.den_shift_i32)) | u64(r.ops_u32) << 32)
	h = mix(h, r.result_u64)
	h = mix(h, r.aux_u64)
	h = mix(h, u64(r.value_u_i64))
	return mix(h, u64(r.value_v_i64))
}

// A value that does not fit the 64-bit fields turns the receipt into a refusal; it is never cut short.
emit :: proc "contextless" (ch: ^Chain, organ: Organ, status: Status, result, aux: u64, val_u, val_v: i128, shift: i32, ops: u32) -> Epr_Receipt_64 {
	r := Epr_Receipt_64{
		result_u64 = result, aux_u64 = aux, value_u_i64 = i64(val_u), value_v_i64 = i64(val_v),
		den_shift_i32 = shift, ops_u32 = ops, organ = organ, status = status, magic = MAGIC,
	}
	if !fits_i64(val_u) || !fits_i64(val_v) {
		r.status = .REFUSED_OVERFLOW
		r.result_u64, r.aux_u64, r.value_u_i64, r.value_v_i64 = 0, 0, 0, 0
	}
	ch.epoch += 1
	r.state_epoch = ch.epoch
	r.origin_root = receipt_root(ch.root, &r)
	ch.root = r.origin_root
	return r
}

fits_i64 :: #force_inline proc "contextless" (x: i128) -> bool {
	return x == i128(i64(x))
}

refused :: #force_inline proc "contextless" (s: Status) -> bool {
	return s >= .REFUSED_OVERFLOW
}
