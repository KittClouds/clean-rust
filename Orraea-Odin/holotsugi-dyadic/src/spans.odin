package dyadic

// Two-span sheets (a different law, measured for comparison): rows alternate a bar of reach 1 and a bar of reach s, so row
// y+1 is row y times x^-1 + 1 + x after an even row and x^-s + 1 + x^s after an odd one. A wide bar is no longer a law of
// neighbours: at s = w/2 - 1 it reaches almost half way round.

span_step :: #force_inline proc "contextless" (r: u64, s, w: int) -> u64 {
	m := u64(1) << uint(w) - 1
	n := uint(s %% w)
	l := (r << n | r >> (uint(w) - n)) & m
	g := (r >> n | r << (uint(w) - n)) & m
	return l ~ r ~ g
}

// The sheets grown from each single lit cell of the first row; ok is false unless every one comes back after h rows (then,
// the law being linear, every first row does, and these w sheets are a basis).
span_basis :: proc(w, h, s: int) -> (basis: []Set, ok: bool) {
	assert(h % 2 == 0 && w * h <= 64 * MAX_WORDS && w <= MAX_W)
	basis = make([]Set, w)
	ok = true
	for i in 0 ..< w {
		r := u64(1) << uint(i)
		for y in 0 ..< h {
			for x in 0 ..< w { if r >> uint(x) & 1 != 0 { put(&basis[i], i32(x + w * y)) } }
			r = span_step(r, 1 if y % 2 == 0 else s, w)
		}
		if r != u64(1) << uint(i) { ok = false }
	}
	return
}
