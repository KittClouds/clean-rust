// dioscuri: finds functions that do the same. Every function gets the same pokes; what counts is what it answers, not how it is written.
package dioscuri

import mi "../../mimesis/src"

// A box: numbers in, numbers out, each as 64 bits; negative numbers with their sign carried on.
Run :: proc "contextless" (a: ^[8]u64, r: ^[8]u64)

Arg :: struct {
	bits:   u8, // 1 for a bool
	signed: bool,
	cell:   bool, // a pointer: the number is read and may be changed; what it is afterwards is one more answer
}

Fn :: struct {
	id:     int,
	run:    Run,
	n, m:   int, // numbers in and out, cells counted in both
	args:   [8]Arg,
	outs:   [8]u8, // bits of each answer
	safe:   u32, // one bit per level: tried before, neither crashed nor ran for ever
}

// How large the numbers of a poke are. At OWN each argument gets the whole range of its type, so only functions with the same types meet there.
Level :: struct {bits: u8, signed: bool}
LEVELS := [?]Level{{2, false}, {3, false}, {4, false}, {4, true}, {5, false}, {6, false}, {7, false}, {8, false}, {8, true}, {15, false}, {16, false}, {16, true}, {31, false}, {32, false}, {32, true}, {63, false}, {64, false}, {64, true}, {0, false}}
OWN :: len(LEVELS) - 1

// Whether every argument can hold the numbers of this level.
holds :: proc "contextless" (f: ^Fn, level: int) -> bool {
	l := LEVELS[level]
	if level == OWN {return true}
	some := false
	for a in f.args[:f.n] {
		if a.bits == 1 {continue}
		some = true
		if l.signed && (!a.signed || a.bits < l.bits) {return false}
		if !l.signed && a.bits < l.bits + u8(a.signed) {return false}
	}
	return some
}

POKES :: 4096
// Eight columns of raw numbers; an argument takes a column and cuts it to size. Many are small, sparse, at the rim or near their neighbour.
Row :: [8]u64
rows_of :: proc "contextless" (level: int, seed: u32, rows: []Row) {
	d := mi.dice_from(seed ~ u32(level) * 0x9E37_79B9)
	for &row in rows {
		for &v, c in row {
			v = mi.roll64(&d)
			switch mi.below(&d, 8) {
			case 0 ..= 3:
			case 4: v &= 15
			case 5: v = 1 << uint(v & 63) | 1 << uint(v >> 6 & 63)
			case 6: v = (0 - (v & 1)) ~ (v >> 1 & 3) ~ (v >> 3 & 1) << (63 >> uint(v >> 4 & 3)) // nothing, everything, close to them and to the sign
			case: v = row[(c + 7) & 7] + (v & 3) if c > 0 else v & 255
			}
		}
	}
}

// The second round: every word, one less and one more, in every column, then new pokes like those of the first round.
words_of :: proc "contextless" (level: int, seed: u32, words: []u64, rows: []Row) {
	rows_of(level, seed, rows)
	j := 0
	for w in words {
		for d in u64(0) ..< 3 {
			for c in 0 ..< 8 {
				if j >= len(rows) {return}
				rows[j][c] = w + d - 1
				j += 1
			}
		}
	}
}
WORD_POKES :: 24 // for each word

// Input bits, if there are so few that every input can be tried; else 0.
FEW :: 16
few_bits :: proc "contextless" (f: ^Fn) -> int {
	n := 0
	for a in f.args[:f.n] {n += int(a.bits)}
	return n if n <= FEW else 0
}
// The j-th input of all.
every :: proc "contextless" (f: ^Fn, order: [8]u8, j: u64) -> (row: Row) {
	at := uint(0)
	for c in 0 ..< f.n {
		for i in 0 ..< f.n {
			if int(order[i]) != c {continue}
			row[c] = j >> at
			at += uint(f.args[i].bits)
		}
	}
	return
}

cut :: #force_inline proc "contextless" (v: u64, a: Arg, level: int) -> u64 {
	if a.bits == 1 {return v & 1}
	l := LEVELS[level]
	bits, signed := l.bits, l.signed
	if level == OWN {bits, signed = a.bits, a.signed}
	up := uint(64 - bits)
	return u64(i64(v << up) >> up) if signed else v << up >> up
}

// One poke. order[i] is the column that argument i takes. r must be empty.
answer :: proc "contextless" (f: ^Fn, row: ^Row, level: int, order: [8]u8, r: ^[8]u64) {
	a: [8]u64
	for i in 0 ..< f.n {a[i] = cut(row[order[i]], f.args[i], level)}
	f.run(&a, r)
}

FACTORIAL := [5]int{1, 1, 2, 6, 24}
orders :: proc "contextless" (n: int) -> int {return FACTORIAL[n] if n <= 4 else 1}
// The k-th order of n columns.
order_of :: proc "contextless" (n, k_in: int) -> (o: [8]u8) {
	for i in 0 ..< 8 {o[i] = u8(i)}
	if n > 4 {return}
	k := k_in
	for i in 0 ..< n {
		at := i
		for k >= FACTORIAL[n - 1 - i] {
			k -= FACTORIAL[n - 1 - i]
			at += 1
		}
		for j := at; j > i; j -= 1 {o[j], o[j - 1] = o[j - 1], o[j]}
	}
	return
}
