package tb

// Receipts, status codes and the receipt chain. Whole numbers only; no procedure in this package can allocate.

MAGIC   :: u32(0x5455_4231) // "TUB1"
VERSION :: u8(1)
SEED    :: u64(0x5455_4255_4130_0001)
N_PROTO :: 13
CELLS   :: 832

Organ :: enum u8 {
	LATTICE_CA        = 0,
	INSTABILITY       = 1,
	MOTORS_TASEP      = 2,
	WAVEGUIDE_13      = 3,
	CAMKII_HEX        = 4,
	SOLITON_FROHLICH  = 5,
	TRP_SUPERRADIANCE = 6,
	SSH_SEAM_ZERO     = 7,
}

Status :: enum u8 {
	OK_EXACT            = 0,
	OK_RESCUED          = 1, // a GTP island stopped the shrinking, or credit capped a shrinking tip again
	OK_CATASTROPHE      = 2,
	OK_DELIVERED        = 3,
	OK_DETACHED         = 4, // at least one motor lost its track
	OK_DECOHERED        = 5, // the two ports are not all or nothing, so no synapse is chosen
	REFUSED_OVERFLOW    = 6, // a number, an index or a power of sqrt(2) is out of range
	REFUSED_NON_UNITARY = 7, // the squared norm is not 1
}

Tubulin_Receipt_64 :: struct #align(64) {
	result_u64:       u64,
	aux_u64:          u64,
	metric_num_i64:   i64,
	metric_den_i64:   i64,
	state_epoch:      u64,
	origin_root:      u64,
	tip_len_u8:       u8,
	gtp_cap_u8:       u8,
	active_motors_u8: u8,
	organ:            Organ,
	status:           Status,
	version_u8:       u8,
	flags_u16:        u16,
	ops_u32:          u32,
	magic:            u32,
}
#assert(size_of(Tubulin_Receipt_64) == 64 && align_of(Tubulin_Receipt_64) == 64)
#assert(offset_of(Tubulin_Receipt_64, state_epoch) == 32 && offset_of(Tubulin_Receipt_64, origin_root) == 40)
#assert(offset_of(Tubulin_Receipt_64, tip_len_u8) == 48 && offset_of(Tubulin_Receipt_64, organ) == 51)
#assert(offset_of(Tubulin_Receipt_64, status) == 52 && offset_of(Tubulin_Receipt_64, flags_u16) == 54)
#assert(offset_of(Tubulin_Receipt_64, ops_u32) == 56 && offset_of(Tubulin_Receipt_64, magic) == 60)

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
receipt_root :: proc "contextless" (previous: u64, r: ^Tubulin_Receipt_64) -> u64 {
	h := mix(previous, r.state_epoch)
	h = mix(h, u64(r.tip_len_u8) | u64(r.gtp_cap_u8) << 8 | u64(r.active_motors_u8) << 16 | u64(r.organ) << 24 |
		u64(r.status) << 32 | u64(r.version_u8) << 40 | u64(r.flags_u16) << 48)
	h = mix(h, u64(r.ops_u32) | u64(r.magic) << 32)
	h = mix(h, r.result_u64)
	h = mix(h, r.aux_u64)
	h = mix(h, u64(r.metric_num_i64))
	return mix(h, u64(r.metric_den_i64))
}

// Fills in the fixed fields and chains the receipt. A refusal carries no result and no metric.
emit :: proc "contextless" (ch: ^Chain, receipt: Tubulin_Receipt_64) -> Tubulin_Receipt_64 {
	r := receipt
	r.magic, r.version_u8 = MAGIC, VERSION
	if refused(r.status) { r.result_u64, r.aux_u64, r.metric_num_i64, r.metric_den_i64 = 0, 0, 0, 0 }
	ch.epoch += 1
	r.state_epoch = ch.epoch
	r.origin_root = receipt_root(ch.root, &r)
	ch.root = r.origin_root
	return r
}

refused :: #force_inline proc "contextless" (s: Status) -> bool {
	return s >= .REFUSED_OVERFLOW
}

fingerprint :: proc "contextless" (words: []u64) -> u64 {
	h := SEED
	for w in words {
		h = mix(h, w)
	}
	return h
}
