package yggdrasil

import "core:math/bits"

// Every public operation (the `op_*` procedures, `genesis_build` and `forest_query`) returns one of these.
// Pure kernels without a receipt sit next to them, for callers that need only the number.

Faculty :: enum u8 {
	RADICLE = 1, RHIZOME, SEEK, MORPH, ERGOD, HENSEL, GROVE, GENESIS,
	AEGIS, SPECTRAL, ZOOM, WITNESS, GRAFT, RENT, CHORUS, CHRONICLE,
}

Status :: enum u8 {
	CERTIFIED_EXACT = 1,
	DEMATERIALIZED_FALLBACK, // exact too, but answered by a flat scan
	REFUSED_DOMAIN,          // input outside the domain; result_u64 and aux_u64 are 0
	STALE_EPOCH_REJECTED,
	CLOSURE_WITNESSED,
	UNRESOLVED,
}

Rel_Kind :: enum u8 { DIRECT = 1, INFERRED, CLOSURE, CERTIFIED, UNRESOLVED }

FLAG_NON_CRYPTO       :: u8(1) // ERGOD: an equidistribution clock, not a random generator
FLAG_BEYOND_GUARANTEE :: u8(2) // AEGIS: more damage than the code promises to repair; best guess returned
FLAG_CONFLICT         :: u8(4) // WITNESS: a direct observation is shallower than what the closure implies

Ygg_Receipt_64 :: struct #align(64) {
	result_u64:     u64,
	aux_u64:        u64,
	state_epoch:    u64,
	origin_root:    u64, // chain_root(previous origin_root, every other field)
	net_rent_delta: i64, // coordinate operations saved against a flat scan; negative when the hierarchy lost
	pt_evals:       u32,
	bound_evals:    u32,
	probe_cost:     u32,
	seq:            u32,
	faculty:        Faculty,
	status:         Status,
	rel_kind:       Rel_Kind,
	flags:          u8,
	reserved:       u32,
}
#assert(size_of(Ygg_Receipt_64) == 64 && align_of(Ygg_Receipt_64) == 64)
#assert(offset_of(Ygg_Receipt_64, reserved) == 60) // no padding, so the 64 bytes are all accounted for

YGG_ORIGIN :: u64(0x5967_6764_7261_7369)

Ygg_Chain :: struct {
	root: u64,
	seq:  u32,
}

Work :: struct {
	pt, bound, probe: int,
	rent:             i64,
}

chain_begin :: proc() -> Ygg_Chain { return {root = YGG_ORIGIN} }

// The splitmix64 finalizer: a bijection on 64 bits.
mix64 :: #force_inline proc(v: u64) -> u64 {
	z := v
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

fold64 :: #force_inline proc(h, v: u64) -> u64 { return mix64((h ~ v) + 0x9E37_79B9_7F4A_7C15) }

// Bijective in the previous root and in each word on its own, so changing any one word always changes the root.
// Changes to several words at once are caught with overwhelming likelihood, not certainty: this is not a cryptographic hash.
chain_root :: proc(prev: u64, r: Ygg_Receipt_64) -> u64 {
	w := transmute([8]u64)r
	h := prev
	for i in ([7]int{0, 1, 2, 4, 5, 6, 7}) { h = fold64(h, w[i]) }
	return h
}

receipt_verify :: proc(r: Ygg_Receipt_64, prev: u64) -> bool { return r.origin_root == chain_root(prev, r) }

seal :: proc(
	c: ^Ygg_Chain, faculty: Faculty, status: Status, rel: Rel_Kind, result, aux: u64,
	epoch: u64 = 0, work: Work = {}, flags: u8 = 0,
) -> (r: Ygg_Receipt_64) {
	r = {
		result_u64 = result, aux_u64 = aux, state_epoch = epoch, net_rent_delta = work.rent,
		pt_evals = u32(work.pt), bound_evals = u32(work.bound), probe_cost = u32(work.probe), seq = c.seq,
		faculty = faculty, status = status, rel_kind = rel, flags = flags,
	}
	r.origin_root = chain_root(c.root, r)
	c.root = r.origin_root
	c.seq += 1
	return r
}

@(private)
exact :: proc(c: ^Ygg_Chain, faculty: Faculty, result: u64, aux: u64 = 0, probe := 0, flags: u8 = 0) -> Ygg_Receipt_64 {
	return seal(c, faculty, .CERTIFIED_EXACT, .CERTIFIED, result, aux, 0, {probe = probe}, flags)
}

@(private)
refuse :: proc(c: ^Ygg_Chain, faculty: Faculty) -> Ygg_Receipt_64 {
	return seal(c, faculty, .REFUSED_DOMAIN, .UNRESOLVED, 0, 0)
}

// The lowest k bits set, for k from 0 to 64 (Odin defines a shift by 64 as 0).
low_mask :: #force_inline proc(k: int) -> u64 { return (u64(1) << uint(k)) - 1 }

bit_len :: #force_inline proc(v: u64) -> int { return 64 - int(bits.count_leading_zeros(v)) }
