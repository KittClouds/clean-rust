package tb2

import tb "../../tubulina/src"

// The lattice of a001 with any local rule. A rule is a table of 16 bits: bit up + 2*dn + 4*lt + 8*rt says whether a cell
// flips. Every rule can be run back, because a half-step never reads a cell that it writes.

RULE_A001 :: u16(0x0AC6) // (up & lt) ~ (dn | rt) ~ (up ~ rt)
RULE_BEST :: u16(0x9666) // up ~ dn ~ (lt & rt), the shortest of the best rules among all 65,536, see trials/best_rule

// Coefficients of the rule as a sum (xor) of products of its inputs.
rule_products :: proc "contextless" (table: u16) -> u16 {
	t := table
	t ~= (t & 0x5555) << 1
	t ~= (t & 0x3333) << 2
	t ~= (t & 0x0F0F) << 4
	t ~= (t & 0x00FF) << 8
	return t
}

rule_half_step :: proc "contextless" (l: ^tb.Lattice, products: u16, phase: int) {
	for p in 0..<tb.N_PROTO {
		_, lt := tb.helical_step_right(int(tb.PREV_P[p]), l[tb.PREV_P[p]])
		_, rt := tb.helical_step_left(int(tb.NEXT_P[p]), l[tb.NEXT_P[p]])
		w := l[p]
		up, dn := tb.rotr64(w, 1), tb.rotr64(w, -1)
		product: [16]u64 = ---
		product[0] = max(u64)
		product[1], product[2], product[3] = up, dn, up & dn
		for k in 0..<4 {
			product[4 + k] = product[k] & lt
		}
		for k in 0..<8 {
			product[8 + k] = product[k] & rt
		}
		flip := u64(0)
		for k in 0..<uint(16) {
			flip ~= product[k] & -u64(products >> k & 1)
		}
		l[p] = w ~ (flip & (tb.EVEN if (p + phase) & 1 == 0 else tb.ODD))
	}
}

// ticks < 0 runs back.
rule_run :: proc "contextless" (l: ^tb.Lattice, table: u16, ticks: int) {
	products := rule_products(table)
	for _ in 0..<abs(ticks) {
		rule_half_step(l, products, 0 if ticks > 0 else 1)
		rule_half_step(l, products, 1 if ticks > 0 else 0)
	}
}

// Half a tick of the best rule, written out for speed: each word is loaded once and handed on to the next protofilament.
// Passing on the old left neighbour is right, because a half-step never changes the cells that others read in it.
@(private)
best_half_step :: proc "contextless" (l: ^tb.Lattice, phase: int) {
	_, lt := tb.helical_step_right(tb.N_PROTO - 1, l[tb.N_PROTO - 1])
	_, past_seam := tb.helical_step_left(0, l[0])
	w := l[0]
	mask := tb.EVEN if phase & 1 == 0 else tb.ODD
	for p in 0..<tb.N_PROTO {
		rt := l[p + 1] if p + 1 < tb.N_PROTO else past_seam
		new := w ~ ((tb.rotr64(w, 1) ~ tb.rotr64(w, -1) ~ (lt & rt)) & mask)
		l[p] = new
		lt, w, mask = w, rt, ~mask
	}
}

// ticks < 0 runs back.
best_rule_run :: proc "contextless" (l: ^tb.Lattice, ticks: int) {
	for _ in 0..<ticks {
		best_half_step(l, 0)
		best_half_step(l, 1)
	}
	for _ in 0..<-ticks {
		best_half_step(l, 1)
		best_half_step(l, 0)
	}
}
