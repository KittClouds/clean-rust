package epr

// Tables of outcomes instead of states: local, quantum-sized and beyond, and what lost pairs do to a Bell test.

// count[x << 1 | y][a << 1 | b]. An exact distribution, not a noisy sample: marginals are compared for equality.
Box :: [4][4]i64

COUNT_MAX :: i64(1) << 40

Box_Report :: struct {
	largest: i64, // largest of the eight CHSH expressions, over total
	total:   i64, // pairs per setting
	status:  Status,
}

// For two settings and two outcomes a box without signaling is local exactly when all eight expressions stay within 2.
box_judge :: proc "contextless" (box: ^Box) -> (rep: Box_Report) {
	e, a0, b0: [4]i64
	for xy in 0..<4 {
		n: i64
		for c in box[xy] {
			if c < 0 || c > COUNT_MAX { rep.status = .REFUSED_INPUT; return rep }
			n += c
		}
		if xy == 0 { rep.total = n }
		if n == 0 || n != rep.total { rep.status = .REFUSED_INPUT; return rep }
		e[xy] = box[xy][0] - box[xy][1] - box[xy][2] + box[xy][3]
		a0[xy] = box[xy][0] + box[xy][1]
		b0[xy] = box[xy][0] + box[xy][2]
	}
	if a0[0] != a0[1] || a0[2] != a0[3] || b0[0] != b0[2] || b0[1] != b0[3] { rep.status = .REFUSED_SIGNALING; return rep }
	sum := e[0] + e[1] + e[2] + e[3]
	for x in e { rep.largest = max(rep.largest, sum - x << 1, x << 1 - sum) }
	if rep.largest <= rep.total << 1 {
		rep.status = .OK_NO_VIOLATION
	} else {
		rep.status = .OK_ABOVE_QUANTUM if i128(rep.largest) * i128(rep.largest) > i128(rep.total) * i128(rep.total) << 3 else .OK_NONLOCAL
	}
	return rep
}

// b = a ~ (x & y) with a random a
pr_box :: proc "contextless" () -> (box: Box) {
	for xy in 0..<4 {
		for a in 0..<2 { box[xy][a << 1 | (a ~ (1 if xy == 3 else 0))] = 1 }
	}
	return box
}

// Fixed answers: bits a(x=0), a(x=1), b(y=0), b(y=1).
local_box :: proc "contextless" (strategy: int) -> (box: Box) {
	for xy in 0..<4 {
		a, b := strategy >> uint(xy >> 1) & 1, strategy >> uint(2 + xy & 1) & 1
		box[xy][a << 1 | b] = 1
	}
	return box
}

// Fixed answers with losses: +1, -1, or 0 for no click. Order A(0), A(1), B(0), B(1).
Lossy :: [4]i8

lossy_strategy :: proc "contextless" (index: int) -> (s: Lossy) { // 0 to 80 in base 3, by table and not by division
	rest := index
	place := [4]int{27, 9, 3, 1}
	for k in 0..<4 {
		for rest >= place[k] && s[k] < 2 { rest -= place[k]; s[k] += 1 }
		s[k] -= 1
	}
	return s
}

Loss_Report :: struct {
	pairs:    [4]int, // both sides clicked, per setting
	products: [4]int, // sum of a*b over those
	single_a: [2]int,
	single_b: [2]int,
	s_12:     int,    // CHSH of the pairs that were seen, times 12
	status:   Status, // REFUSED_INPUT when some setting has no pair at all
}

// Equal mixture of up to four strategies.
loss_run :: proc "contextless" (mix_: []Lossy) -> (rep: Loss_Report) {
	TWELFTHS := [5]int{0, 12, 6, 4, 3} // 12 over n
	if len(mix_) == 0 || len(mix_) > 4 { rep.status = .REFUSED_INPUT; return rep }
	for s in mix_ {
		for k in 0..<2 {
			rep.single_a[k] += int(s[k] & 1) // -1 and 1 are odd
			rep.single_b[k] += int(s[2 + k] & 1)
		}
		for xy in 0..<4 {
			p := int(s[xy >> 1]) * int(s[2 + xy & 1])
			rep.pairs[xy] += p & 1
			rep.products[xy] += p
		}
	}
	for xy in 0..<4 {
		if rep.pairs[xy] == 0 { rep.status = .REFUSED_INPUT; return rep }
		term := rep.products[xy] * TWELFTHS[rep.pairs[xy]]
		rep.s_12 += -term if xy == 3 else term
	}
	return rep
}

// The local model from the design study: every detector fires 3 times in 4, yet only 2 of 3 clicks have a partner.
pearle_mixture :: proc "contextless" () -> [4]Lossy {
	return {{1, 0, 1, 1}, {1, 1, 1, 0}, {-1, 1, 0, -1}, {0, -1, -1, 1}}
}

// The verdict on a CHSH value S = value over den, measured with losses. pairs over singles is the smallest chance, over
// all settings and both sides, that a click has a partner. Local models reach S = 4 * singles over pairs - 2 and no more,
// so a value counts only when it is above that. This comes before the quantum bound: losses can fake S = 4 as well.
loss_verdict :: proc "contextless" (value: Real, den, pairs, singles: i64) -> Status {
	LIMIT :: COUNT_MAX << 4
	if den <= 0 || den > COUNT_MAX || value[0] > LIMIT || value[0] < -LIMIT || value[1] > LIMIT || value[1] < -LIMIT { return .REFUSED_OVERFLOW }
	if pairs <= 0 || singles < pairs || singles > COUNT_MAX { return .REFUSED_INPUT }
	s := value
	if real_less(s, {}) { s = -s }
	if real_less({den << 2, 0}, s) { return .REFUSED_INPUT } // four correlations never add up to more than 4
	class := chsh_class(s, den)
	if class == .OK_NO_VIOLATION { return class }
	u := i128(singles) * i128(den) << 2 - (i128(s[0]) + i128(den) << 1) * i128(pairs)
	v := -i128(s[1]) * i128(pairs)
	return class if negative_wide(u, v) else .REFUSED_SELECTION_BIAS
}

// The setting and side where a click is least likely to have a partner.
loss_worst :: proc "contextless" (rep: ^Loss_Report) -> (pairs, singles: int) {
	pairs, singles = 1, 1
	for xy in 0..<4 {
		for n in ([2]int{rep.single_a[xy >> 1], rep.single_b[xy & 1]}) {
			if rep.pairs[xy] * singles < pairs * n { pairs, singles = rep.pairs[xy], n }
		}
	}
	return pairs, singles
}

loss_judge :: proc "contextless" (rep: ^Loss_Report) -> Status {
	if rep.status != .OK { return rep.status }
	pairs, singles := loss_worst(rep)
	return loss_verdict({i64(rep.s_12), 0}, 12, i64(pairs), i64(singles))
}
