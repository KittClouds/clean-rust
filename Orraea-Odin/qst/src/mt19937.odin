package qst

// CPython's random.Random for a seed below 2^32, so that the native tournaments draw the inherited streams.
Mt :: struct {
	word: [624]u32,
	next: int,
}

mt_seed :: proc "contextless" (m: ^Mt, seed: u32) {
	w := &m.word
	w[0] = 19650218
	for i in 1 ..< 624 { w[i] = 1812433253 * (w[i - 1] ~ (w[i - 1] >> 30)) + u32(i) }
	i := 1
	for _ in 0 ..< 624 {
		w[i] = (w[i] ~ ((w[i - 1] ~ (w[i - 1] >> 30)) * 1664525)) + seed
		i += 1
		if i == 624 { w[0], i = w[623], 1 }
	}
	for _ in 0 ..< 623 {
		w[i] = (w[i] ~ ((w[i - 1] ~ (w[i - 1] >> 30)) * 1566083941)) - u32(i)
		i += 1
		if i == 624 { w[0], i = w[623], 1 }
	}
	w[0] = 0x8000_0000
	m.next = 624
}

mt_u32 :: proc "contextless" (m: ^Mt) -> u32 {
	if m.next == 624 {
		w := &m.word
		for i in 0 ..< 624 {
			after := i + 1 if i < 623 else 0
			far := i + 397 if i < 227 else i - 227
			y := (w[i] & 0x8000_0000) | (w[after] & 0x7FFF_FFFF)
			w[i] = w[far] ~ (y >> 1) ~ (0x9908_B0DF & -(y & 1))
		}
		m.next = 0
	}
	y := m.word[m.next]
	m.next += 1
	y ~= y >> 11
	y ~= (y << 7) & 0x9D2C_5680
	y ~= (y << 15) & 0xEFC6_0000
	return y ~ (y >> 18)
}

// randrange(n)
mt_below :: proc "contextless" (m: ^Mt, n: u32) -> u32 {
	drop := uint(0) // 32 - bit length of n
	for n >> (31 - drop) == 0 { drop += 1 }
	for {
		v := mt_u32(m) >> drop
		if v < n { return v }
	}
}
