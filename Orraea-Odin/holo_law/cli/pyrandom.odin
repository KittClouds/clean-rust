// Python's random.Random for whole-number seeds: the sealed worlds of the specification were drawn with it.
package main

Py_Random :: struct {
	mt: [624]u32,
	i:  int,
}

py_seed :: proc(r: ^Py_Random, seed: u64) {
	r.mt[0] = 19650218
	for i in 1 ..< 624 {r.mt[i] = 1812433253 * (r.mt[i - 1] ~ (r.mt[i - 1] >> 30)) + u32(i)}
	key := [2]u32{u32(seed), u32(seed >> 32)}
	n := 2 if key[1] != 0 else 1
	i, j := 1, 0
	for _ in 0 ..< 624 {
		r.mt[i] = (r.mt[i] ~ ((r.mt[i - 1] ~ (r.mt[i - 1] >> 30)) * 1664525)) + key[j] + u32(j)
		i, j = i + 1, (j + 1) % n
		if i == 624 {r.mt[0], i = r.mt[623], 1}
	}
	for _ in 0 ..< 623 {
		r.mt[i] = (r.mt[i] ~ ((r.mt[i - 1] ~ (r.mt[i - 1] >> 30)) * 1566083941)) - u32(i)
		i += 1
		if i == 624 {r.mt[0], i = r.mt[623], 1}
	}
	r.mt[0] = 0x80000000
	r.i = 624
}

py_u32 :: proc(r: ^Py_Random) -> u32 {
	if r.i == 624 {
		for i in 0 ..< 624 {
			y := (r.mt[i] & 0x80000000) | (r.mt[(i + 1) % 624] & 0x7fffffff)
			r.mt[i] = r.mt[(i + 397) % 624] ~ (y >> 1) ~ (0x9908b0df if y & 1 == 1 else 0)
		}
		r.i = 0
	}
	y := r.mt[r.i]
	r.i += 1
	y ~= y >> 11
	y ~= (y << 7) & 0x9d2c5680
	y ~= (y << 15) & 0xefc60000
	return y ~ (y >> 18)
}

// randrange(n)
py_below :: proc(r: ^Py_Random, n: int) -> int {
	k := uint(0)
	for n >> k != 0 {k += 1}
	for {
		v := int(py_u32(r) >> (32 - k))
		if v < n {return v}
	}
}
py_between :: proc(r: ^Py_Random, lo, hi: int) -> int {return lo + py_below(r, hi - lo + 1)}
py_choice :: proc(r: ^Py_Random, from: []i8) -> i8 {return from[py_below(r, len(from))]}
py_shuffle :: proc(r: ^Py_Random, x: []int) {
	for i := len(x) - 1; i > 0; i -= 1 {
		j := py_below(r, i + 1)
		x[i], x[j] = x[j], x[i]
	}
}

// sample(from, len(out)), for at most 2,048 things to choose from
py_sample :: proc(r: ^Py_Random, from: []int, out: []int) {
	n, k := len(from), len(out)
	set_size := 21
	if k > 5 {
		p := 1
		for p < 3 * k {p *= 4}
		set_size += p
	}
	pool: [2048]int
	if n <= set_size {
		copy(pool[:], from)
		for &o, i in out {
			j := py_below(r, n - i)
			o = pool[j]
			pool[j] = pool[n - i - 1]
		}
		return
	}
	for &o in out {
		j := py_below(r, n)
		for pool[j] == 1 {j = py_below(r, n)}
		pool[j] = 1
		o = from[j]
	}
}
