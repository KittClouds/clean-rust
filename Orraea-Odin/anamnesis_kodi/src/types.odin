package ak

// Receipts: 64 bytes each, chained through origin_root.

SEED  :: u64(0x414B_4F44_4930_0001)
MAGIC :: u32(0x414B_5231) // "AKR1"

Organ :: enum u8 {
	PHASE3_ECC       = 0,
	CODE5_ECC        = 1,
	CORR_RECOHERENCE = 2,
	DYN_CODEBOOK     = 3,
	MINIMAX_RETRO    = 4,
	BASIS_RETRO      = 5,
}

Status :: enum u8 {
	OK_EXACT              = 0,
	OK_REPAIRED           = 1,
	OK_UNIQUE_ORIGIN      = 2,
	REFUSED_FIBER_OPEN    = 3, // more than one origin fits, or two candidates cannot be told apart
	REFUSED_AMBIGUOUS_TIE = 4, // two codewords are equally near
	REFUSED_CORRUPTED     = 5, // outside the code, or repaired into the wrong word
	REFUSED_OVERFLOW      = 6, // a number, an index or a size is out of range
	REFUSED_NON_UNITARY   = 7, // the squared norm is not 1, or the requested step is not possible on this state
}

Ak_Receipt_64 :: struct #align(64) {
	result_u64:            u64,
	aux_u64:               u64,
	metric_num_i64:        i64,
	metric_den_i64:        i64,
	state_epoch:           u64,
	origin_root:           u64,
	syndrome_or_depth_u16: u16,
	fiber_count_u16:       u16,
	ops_u32:               u32,
	organ:                 Organ,
	status:                Status,
	flags:                 u16, // always zero
	magic:                 u32,
}
#assert(size_of(Ak_Receipt_64) == 64 && align_of(Ak_Receipt_64) == 64)
#assert(offset_of(Ak_Receipt_64, syndrome_or_depth_u16) == 48)
#assert(offset_of(Ak_Receipt_64, organ) == 56)
#assert(offset_of(Ak_Receipt_64, magic) == 60)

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
receipt_root :: proc "contextless" (previous: u64, r: ^Ak_Receipt_64) -> u64 {
	h := mix(previous, r.state_epoch)
	h = mix(h, u64(r.organ) | u64(r.status) << 8 | u64(r.flags) << 16 | u64(r.magic) << 32)
	h = mix(h, u64(r.syndrome_or_depth_u16) | u64(r.fiber_count_u16) << 16 | u64(r.ops_u32) << 32)
	h = mix(h, r.result_u64)
	h = mix(h, r.aux_u64)
	h = mix(h, u64(r.metric_num_i64))
	return mix(h, u64(r.metric_den_i64))
}

// A refusal keeps syndrome, depth and fiber size, which say why, but carries no result and no metric.
emit :: proc "contextless" (ch: ^Chain, organ: Organ, status: Status, result, aux: u64, num, den: i64, depth, fiber: int, ops: u32) -> Ak_Receipt_64 {
	r := Ak_Receipt_64{
		result_u64 = result, aux_u64 = aux, metric_num_i64 = num, metric_den_i64 = den,
		ops_u32 = ops, organ = organ, status = status, magic = MAGIC,
	}
	if depth < 0 || depth > 0xFFFF || fiber < 0 || fiber > 0xFFFF {
		r.status = .REFUSED_OVERFLOW
	} else {
		r.syndrome_or_depth_u16, r.fiber_count_u16 = u16(depth), u16(fiber)
	}
	if refused(r.status) { r.result_u64, r.aux_u64, r.metric_num_i64, r.metric_den_i64 = 0, 0, 0, 0 }
	ch.epoch += 1
	r.state_epoch = ch.epoch
	r.origin_root = receipt_root(ch.root, &r)
	ch.root = r.origin_root
	return r
}

refused :: #force_inline proc "contextless" (s: Status) -> bool {
	return s >= .REFUSED_FIBER_OPEN
}
