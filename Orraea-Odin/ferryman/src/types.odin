package ferryman

import "core:math/bits"

MAX_N :: 64
NONE  :: u8(0xFF)

Solver :: enum u8 { AUCTION = 1, LAPJV, CURRENT_JV, ESTUARY_FLOW, TREE_TIDE }

Status :: enum u8 {
	OK_EXACT = 1,
	OK_EXACT_MULTIPLE_OPTIMA,
	REFUSED_INFEASIBLE,        // the two Hall masks say why
	REFUSED_UNBALANCED,
	REFUSED_CAPACITY,          // a size, a mass or a weight outside the domain
	REFUSED_OVERFLOW,
	REFUSED_BUDGET,
	UNRESOLVED_CORRESPONDENCE, // no single partner can be vouched for
}

FLAG_COLD :: u8(1) // a warm start was asked for, and the work was done by a cold solve

// Every public operation (`op_*`) returns one of these.
Ferryman_Receipt_64 :: struct #align(64) {
	objective_i64:       i64,
	ambiguous_mask_u64:  u64, // rows (or sources) that differ between two optimal answers
	hall_left_mask_u64:  u64, // rows U whose allowed columns N(U), the right mask, are fewer than U
	hall_right_mask_u64: u64,
	state_epoch:         u64,
	origin_root:         u64, // chain_root(previous origin_root, every other field)
	evals_u32:           u32, // costs read by the solver, or tree balls updated; the certificate is not counted
	bids_or_augs_u32:    u32,
	free_rows_u16:       u16, // rows whose old place no longer fits (warm), or that reached the shortest-path stage (cold)
	n_dim_u16:           u16,
	solver_used:         Solver,
	status:              Status,
	flags:               u8,
	reserved:            u8,
}
#assert(size_of(Ferryman_Receipt_64) == 64 && align_of(Ferryman_Receipt_64) == 64)
#assert(offset_of(Ferryman_Receipt_64, reserved) == 63) // no padding, so the 64 bytes are all accounted for

// One assignment problem from tick to tick. Costs stay with the caller: n * n values, row by row.
State :: struct {
	prices:         [MAX_N]i64, // price_shift 0: exact column duals v, lowest 0. Otherwise auction prices p, in units of 2^-price_shift
	row_assign:     [MAX_N]u8,
	col_owner:      [MAX_N]u8,
	forbidden_mask: [MAX_N]u64, // bit j of row i: column j is not allowed
	epoch:          u64,        // number of answers so far
	ambiguous:      u64,
	objective:      i64,
	n:              u16,
	price_shift:    u8,
	solved:         bool,
}

Work :: struct { evals, augs, free: int }

FERRYMAN_ORIGIN :: u64(0x4665_7272_796D_616E)

Chain :: struct { root: u64 }

chain_begin :: proc() -> Chain { return {FERRYMAN_ORIGIN} }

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
chain_root :: proc(prev: u64, r: Ferryman_Receipt_64) -> u64 {
	w := transmute([8]u64)r
	h := prev
	for i in ([7]int{0, 1, 2, 3, 4, 6, 7}) { h = fold64(h, w[i]) }
	return h
}

receipt_verify :: proc(r: Ferryman_Receipt_64, prev: u64) -> bool { return r.origin_root == chain_root(prev, r) }

seal :: proc(c: ^Chain, receipt: Ferryman_Receipt_64, w: Work = {}) -> Ferryman_Receipt_64 {
	r := receipt
	r.evals_u32 = u32(min(w.evals, int(max(u32))))
	r.bids_or_augs_u32 = u32(min(w.augs, int(max(u32))))
	r.free_rows_u16 = u16(w.free)
	r.origin_root = chain_root(c.root, r)
	c.root = r.origin_root
	return r
}

@(private)
refuse :: proc(c: ^Chain, solver: Solver, status: Status, n: int, epoch: u64 = 0, w: Work = {}) -> Ferryman_Receipt_64 {
	return seal(c, {solver_used = solver, status = status, n_dim_u16 = u16(clamp(n, 0, 0xFFFF)), state_epoch = epoch}, w)
}

// The lowest k bits set, for k from 0 to 64 (Odin defines a shift by 64 as 0).
low_mask :: #force_inline proc(k: int) -> u64 { return (u64(1) << uint(k)) - 1 }

lowest :: #force_inline proc(m: u64) -> int { return int(bits.count_trailing_zeros(m)) }

bit :: #force_inline proc(i: int) -> u64 { return u64(1) << uint(i) }

bit_length :: #force_inline proc(v: int) -> uint { return uint(64 - bits.count_leading_zeros(u64(v))) }

// Starts a problem of n rows and n columns. `forbidden` may be nil: everything is allowed.
state_init :: proc(s: ^State, n: int, forbidden: []u64 = nil) -> bool {
	if n < 1 || n > MAX_N || (forbidden != nil && len(forbidden) != n) { return false }
	s^ = {n = u16(n)}
	for f, i in forbidden { s.forbidden_mask[i] = f & low_mask(n) }
	return true
}
