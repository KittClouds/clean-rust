package entropia

// Receipts, status codes and the receipt chain. Whole numbers only; no procedure here can allocate.

MAGIC :: u32(0x454E_5431) // "ENT1"
SEED  :: u64(0x454E_5452_4F50_0001)

Organ :: enum u8 {
	REDUCED_RHO    = 0,
	COLLISION_DECAY = 1,
	DARWINISM      = 2,
	DFS_PROTECT    = 3,
	KRAUS_EINSELECT = 4,
}

Status :: enum u8 {
	OK_EXACT            = 0,
	OK_DECOHERED        = 1,
	OK_RECOHERED        = 2,
	OK_DFS_PROTECTED    = 3,
	OK_DFS_BROKEN       = 4,
	REFUSED_OVERFLOW    = 5, // a number, a qubit index or a power of sqrt(2) is out of range
	REFUSED_NON_UNITARY = 6, // the squared norm is not 1, or the requested gate is not a unitary map
}

// purity_u + purity_v*sqrt(2) is the numerator over 1 << (2 * sde_i32).
Entropia_Receipt_64 :: struct #align(64) {
	result_u64:   u64,
	aux_u64:      u64,
	purity_u_i64: i64,
	purity_v_i64: i64,
	state_epoch:  u64,
	origin_root:  u64,
	sde_i32:      i32,
	ops_u32:      u32,
	organ:        Organ,
	status:       Status,
	flags:        u16,
	magic:        u32,
}
#assert(size_of(Entropia_Receipt_64) == 64 && align_of(Entropia_Receipt_64) == 64)
#assert(offset_of(Entropia_Receipt_64, origin_root) == 40)
#assert(offset_of(Entropia_Receipt_64, sde_i32) == 48)
#assert(offset_of(Entropia_Receipt_64, organ) == 56)
#assert(offset_of(Entropia_Receipt_64, magic) == 60)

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
receipt_root :: proc "contextless" (previous: u64, r: ^Entropia_Receipt_64) -> u64 {
	h := mix(previous, r.state_epoch)
	h = mix(h, u64(r.organ) | u64(r.status) << 8 | u64(r.flags) << 16 | u64(r.magic) << 32)
	h = mix(h, u64(u32(r.sde_i32)) | u64(r.ops_u32) << 32)
	h = mix(h, r.result_u64)
	h = mix(h, r.aux_u64)
	h = mix(h, u64(r.purity_u_i64))
	return mix(h, u64(r.purity_v_i64))
}

// Purity that does not fit the 64-bit fields turns the receipt into a refusal; it is never cut short.
emit :: proc "contextless" (ch: ^Chain, organ: Organ, status: Status, result, aux: u64, pur_u, pur_v: i128, sde: i32, ops: u32) -> Entropia_Receipt_64 {
	r := Entropia_Receipt_64{
		result_u64 = result, aux_u64 = aux, purity_u_i64 = i64(pur_u), purity_v_i64 = i64(pur_v),
		sde_i32 = sde, ops_u32 = ops, organ = organ, status = status, magic = MAGIC,
	}
	if !fits_i64(pur_u) || !fits_i64(pur_v) {
		r.status = .REFUSED_OVERFLOW
		r.result_u64, r.aux_u64, r.purity_u_i64, r.purity_v_i64 = 0, 0, 0, 0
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
	return s == .REFUSED_OVERFLOW || s == .REFUSED_NON_UNITARY
}
