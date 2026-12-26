// Finds every code on an 8 x 8 ring sheet that laws within a 3 x 3 window can define, and how well FIT heals it.
package laws

import "core:fmt"
import "core:math/bits"
import "core:os"
import "core:slice"
import "core:strconv"

twist := 0 // columns that the sheet moves when it closes at the bottom

Ideal :: struct {
	row:  [64]u64, // row[i] has highest bit i, or is 0; fully reduced
	rank: int,
}

shift :: proc(w: u64, x, y: int) -> (out: u64) { // moves the sheet x columns and y rows
	for i in 0..<64 { if w >> uint(i) & 1 == 1 { out |= 1 << uint(place(i & 7 + x, i >> 3 + y)) } }
	return
}

place :: proc(x, y: int) -> int {
	return (x + twist * (y >> 3) + 64) & 7 + 8 * (y & 7)
}

window :: proc(m: int) -> (w: u64) { // bit x + 3y of m sits at column x, row y
	for i in 0..<9 { if m >> uint(i) & 1 == 1 { w |= 1 << uint(i % 3 + 8 * (i / 3)) } }
	return
}

reduce :: proc(a: ^Ideal, w: u64) -> u64 {
	v := w
	for i := 63; i >= 0; i -= 1 { if v >> uint(i) & 1 == 1 { v ~= a.row[i] } }
	return v
}

put :: proc(a: ^Ideal, w: u64) {
	v := reduce(a, w)
	if v == 0 { return }
	top := 63 - int(bits.count_leading_zeros(v))
	for &r in a.row { if r >> uint(top) & 1 == 1 { r ~= v } }
	a.row[top] = v
	a.rank += 1
}

add :: proc(a: ^Ideal, m: int) {
	for i in 0..<64 { put(a, shift(window(m), i & 7, i >> 3)) }
}

Found :: struct { k, d, laws, near, w1, w2, w3, w4, all2, all3, all4: int, gen: [8]int, gens: int }

words :: proc(a: ^Ideal) -> (basis: [64]u64, k: int) {
	for f in 0..<64 {
		if a.row[f] != 0 { continue }
		v := u64(1) << uint(f)
		for r, i in a.row { if r >> uint(f) & 1 == 1 { v |= 1 << uint(i) } }
		basis[k] = v
		k += 1
	}
	return
}

distance :: proc(basis: []u64) -> int {
	w, best := u64(0), 64
	for i in 1..<u64(1) << uint(len(basis)) {
		w ~= basis[bits.count_trailing_zeros(i)]
		best = min(best, int(bits.count_ones(w)))
	}
	return best
}

// Become the middle of the nearest allowed window; if the nearest ones disagree, stay.
fit_table :: proc(a: ^Ideal) -> (t: [512]bool, laws, near: int) {
	check: [dynamic]int
	defer delete(check)
	for m in 1..<512 { if reduce(a, window(m)) == 0 { append(&check, m) } }
	legal: [dynamic]int
	defer delete(legal)
	near = 9
	outer: for v in 0..<512 {
		for m in check { if bits.count_ones(m & v) & 1 == 1 { continue outer } }
		append(&legal, v)
		if v != 0 { near = min(near, bits.count_ones(v)) }
	}
	for v in 0..<512 {
		best, says := 10, 0
		for l in legal {
			n := bits.count_ones(l ~ v)
			if n < best { best, says = n, 0 }
			if n == best { says |= 1 << uint(l >> 4 & 1) }
		}
		t[v] = says == 2 || says == 3 && v >> 4 & 1 == 1
	}
	return t, len(check), near
}

step :: proc(t: ^[512]bool, w: u64) -> (out: u64) {
	for y in 0..<8 {
		for x in 0..<8 {
			v := 0
			for i in 0..<9 { v |= int(w >> uint(place(x + i % 3 - 1, y + i / 3 - 1)) & 1) << uint(i) }
			if t[v] { out |= 1 << uint(x + 8 * y) }
		}
	}
	return
}

heals :: proc(t: ^[512]bool, start: u64) -> bool {
	w := start
	for _ in 0..<40 {
		if w == 0 { return true }
		n := step(t, w)
		if n == w { return false }
		w = n
	}
	return false
}

main :: proc() {
	if len(os.args) > 1 { twist, _ = strconv.parse_int(os.args[1]) }
	all: [dynamic]Ideal
	gens: [dynamic]Found
	seen := make(map[u64]bool)
	key :: proc(a: ^Ideal) -> u64 {
		h := u64(1469598103934665603)
		for r in a.row { h = (h ~ r) * 0x9E37_79B9_7F4A_7C15; h ~= h >> 29 }
		return h
	}
	append(&all, Ideal{})
	append(&gens, Found{})
	for at := 0; at < len(all); at += 1 {
		for m in 1..<512 {
			if bits.count_ones(m) & 1 == 1 { continue } // an odd law allows only the empty sheet
			b := all[at]
			if reduce(&b, window(m)) == 0 { continue }
			add(&b, m)
			h := key(&b)
			if seen[h] { continue }
			seen[h] = true
			g := gens[at]
			if g.gens < 8 { g.gen[g.gens] = m; g.gens += 1 }
			append(&all, b)
			append(&gens, g)
		}
	}
	fmt.println("twist", twist, "codes with a local law:", len(all) - 1)
	list: [dynamic]Found
	for &a, i in all {
		basis, k := words(&a)
		if k > 20 || k == 0 { continue }
		f := gens[i]
		f.k, f.d = k, distance(basis[:k])
		t: [512]bool
		t, f.laws, f.near = fit_table(&a)
		f.w1 = int(heals(&t, 1))
		if f.w1 == 1 {
			for p in 1..<64 {
				f.all2 += 1
				f.w2 += int(heals(&t, 1 | 1 << uint(p)))
				for q in p + 1..<64 {
					f.all3 += 1
					f.w3 += int(heals(&t, 1 | 1 << uint(p) | 1 << uint(q)))
				}
			}
		}
		append(&list, f)
	}
	slice.sort_by(list[:], proc(a, b: Found) -> bool { return a.k > b.k || a.k == b.k && (a.d > b.d || a.d == b.d && a.w2 * 100000 + a.w3 > b.w2 * 100000 + b.w3) })
	last, shown := -1, 0
	for f in list {
		if f.k != last { last, shown = f.k, 0 }
		shown += 1
		if shown <= 1 && f.k <= 20 { fmt.printfln("k=%2d d=%2d local laws=%3d window d=%d one=%d two=%d/%d three=%d/%d  laws %v", f.k, f.d, f.laws, f.near, f.w1, f.w2, f.all2, f.w3, f.all3, f.gen) }
	}
	fmt.println("best healers:")
	slice.sort_by(list[:], proc(a, b: Found) -> bool { return a.k * 0 + a.w3 > b.w3 })
	for f, i in list { if i < 6 { fmt.printfln("k=%2d d=%2d window d=%d two=%d/%d three=%d/%d laws %v", f.k, f.d, f.near, f.w2, f.all2, f.w3, f.all3, f.gen) } }
}
