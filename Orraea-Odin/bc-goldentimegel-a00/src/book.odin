// The book: a gel that keeps its own past at the ticks 0, 1, 2, 4, 8, ... ago. These are its rungs. The first two are free (that is what is
// kept in it), all others follow. Every place loses its cells on all rungs when it is wounded.
//
// A check is six cells that add up to nothing: here on rung 0, here on the rung twice as far back, and the four neighbours on the rung between.
// Whoever is the only one missing in a check can be told by the other five. Whoever is wrong makes all his checks wrong in the same way.
package golden

RUNGS_MAX :: 2 * K_MAX + 1
CHECKS_MAX :: 32
Check :: struct {early, mid, late, stride: i8} // rungs, and the stride 2^stride
Book :: struct {
	size:   Size,
	rungs:  int,
	time:   [RUNGS_MAX]int, // rung 0 is now, rung 1 one tick ago, the others follow
	checks: int, // for every place
	law:    [CHECKS_MAX]Check,
	sits:   [RUNGS_MAX]struct {n: int, at: [CHECKS_MAX]struct {check: i8, mid: bool}}, // the checks of a rung
	born:   [RUNGS_MAX]i8, // the check that settles it
	cells:  []Cell, // rungs * n
}
Kind :: enum {THIN, FULL} // THIN: k + 4 rungs. FULL: 2k + 1, with a rung half way between any two
book_on :: proc "contextless" (k: uint, kind: Kind, cells: []Cell) -> (b: Book) {
	z := size_of_sheet(k)
	b.size = z
	add :: proc "contextless" (b: ^Book, t: int) { b.time[b.rungs] = t; b.rungs += 1 }
	for t in 0 ..< 3 { add(&b, t) }
	for j in 1 ..= k {
		if j > 1 { add(&b, 1 << j) }
		if j < k && (kind == .FULL || j == 1 || j == k - 1) { add(&b, 3 << (j - 1)) } // half way. The lowest and the highest rungs would have too few checks without
	}
	// All laws between these rungs
	for m in 0 ..< b.rungs { for j in 0 ..< k {
		s := 1 << j
		early, late := -1, -1
		for t, r in b.time[:b.rungs] {
			if t == b.time[m] - s { early = r }
			if t == b.time[m] + s { late = r }
		}
		if early < 0 || late < 0 { continue }
		c := i8(b.checks)
		b.law[c] = {i8(early), i8(m), i8(late), i8(j)}
		b.checks += 1
		for r in ([3]int{early, m, late}) { b.sits[r].at[b.sits[r].n] = {c, r == m}; b.sits[r].n += 1 }
	} }
	for t, r in b.time[:b.rungs] {
		if r < 2 { continue }
		for c, i in b.law[:b.checks] { if int(c.late) == r && b.time[c.mid] < t && b.time[c.early] < t { b.born[r] = i8(i) } }
	}
	b.cells = cells[:b.rungs * z.n]
	return
}
rung :: #force_inline proc "contextless" (b: ^Book, r: int) -> []Cell { return b.cells[r * b.size.n:][:b.size.n] }

// After writing on rungs 0 and 1: everything else follows.
settle :: proc "contextless" (b: ^Book) {
	done := u32(3)
	for _ in 2 ..< b.rungs { for r in 2 ..< b.rungs {
		c := b.law[b.born[r]]
		if done >> uint(r) & 1 != 0 || done >> uint(c.mid) & 1 == 0 || done >> uint(c.early) & 1 == 0 { continue }
		out := rung(b, r)
		copy(out, rung(b, int(c.early)))
		add_neighbours(b.size, out, rung(b, int(c.mid)), int(c.stride))
		done |= 1 << uint(r)
	} }
}
// How many checks are broken?
broken :: proc "contextless" (b: ^Book) -> (n: int) {
	for j in 0 ..< b.checks { for p in 0 ..< b.size.n { n += int(check(b, j, p) != 0) } }
	return
}
@(private)
check :: #force_inline proc "contextless" (b: ^Book, j, p: int) -> (v: Cell) { for c in six(b, j, p) { v ~= b.cells[int(c[0]) * b.size.n + int(c[1])] }; return }
@(private)
six :: #force_inline proc "contextless" (b: ^Book, j, p: int) -> [6][2]i32 {
	z, c := b.size, b.law[j]
	s, m := strides(z, int(c.stride)), i32(c.mid)
	return {{i32(c.early), i32(p)}, {i32(c.late), i32(p)}, {m, i32(round(z, p + s[0]))}, {m, i32(round(z, p - s[0]))}, {m, i32(round(z, p + s[1]))}, {m, i32(round(z, p - s[1]))}}
}
// The checks in which a cell sits, as check * n + place.
@(private)
checks_of :: #force_inline proc "contextless" (b: ^Book, r, p: int) -> (at: [CHECKS_MAX]i32, m: int) #no_bounds_check {
	z := b.size
	for i in 0 ..< b.sits[r].n {
		q := b.sits[r].at[i]
		c := int(q.check)
		if !q.mid { at[m] = i32(c * z.n + p); m += 1; continue }
		s := strides(z, int(b.law[c].stride))
		for d in ([4]int{s[0], -s[0], s[1], -s[1]}) { at[m] = i32(c * z.n + round(z, p + d)); m += 1 }
	}
	return
}

// ---- Reading without mending ----
// What is (or was) on a rung at a place that lies in an open wound? Ask cells somewhere else. Every living cell costs one question. A missing one costs what
// the five others of its cheapest check cost together, and these may be missing too. The prices are found for the whole wound at once.
NEVER :: i32(1) << 24 // it cannot be told
fares :: proc "contextless" (b: ^Book, lost: []u32, fare, via: []i32) { // rungs * n each
	n := b.size.n
	for r in 0 ..< b.rungs { for p in 0 ..< n { fare[r * n + p] = 1 if lost[p] >> uint(r) & 1 == 0 else NEVER } }
	for again := true; again; {
		again = false
		for j in 0 ..< b.checks { for p in 0 ..< n {
			cells := six(b, j, p)
			at: [6]int
			sum := 0
			for c, i in cells { at[i] = int(c[0]) * n + int(c[1]); sum += int(fare[at[i]]) }
			if sum == 6 || sum >= 2 * int(NEVER) { continue }
			for x in at { if others := sum - int(fare[x]); others < int(fare[x]) { fare[x], via[x] = i32(others), i32(j * n + p); again = true; break } }
		} }
	}
}
// Which cells to ask, as rung * n + place. Their sum is the answer. A cell that would be asked twice is not asked at all. ok: false when it cannot be told or
// when there are more than fit.
questions :: proc "contextless" (b: ^Book, fare, via: []i32, r, p: int, ask: []i32) -> (m: int, ok: bool) {
	n := b.size.n
	if fare[r * n + p] >= NEVER || len(ask) == 0 { return }
	ask[0] = i32(r * n + p)
	m = 1
	for {
		dearest := -1 // cheaper cells never lead back to a dearer one, so everything that is the same meets here before it is opened
		for x, i in ask[:m] { if fare[x] > 1 && (dearest < 0 || fare[x] > fare[ask[dearest]]) { dearest = i } }
		if dearest < 0 { return m, true }
		x := int(ask[dearest])
		m -= 1
		ask[dearest] = ask[m]
		j, q := 0, int(via[x])
		for q >= n { q -= n; j += 1 }
		next: for c in six(b, j, q) {
			y := c[0] * i32(n) + c[1]
			if int(y) == x { continue }
			for old, i in ask[:m] { if old == y { m -= 1; ask[i] = ask[m]; continue next } }
			if m == len(ask) { return 0, false }
			ask[m] = y
			m += 1
		}
	}
}

// ---- Mending ----
Bench :: struct { // working space, given by the caller
	missing: []u8, // checks * n
	wrong:   []Cell, // checks * n
	queue:   []i32, // checks * n
	cells:   []Cell, // rungs * n
	lost:    []u32, // n
}
Cure :: enum u8 {DOUBT, STRICT, VOTE, VOTE_LAST}
Mended :: struct {
	whole:   bool, // nothing is missing and no check is broken
	filled:  int, // cells that were missing or doubted and are there again
	doubted: int, // cells that were there and that no check would vouch for
	turned:  int, // cells of which single bits were turned over
	left:    int, // cells that are still missing
	cure:    Cure,
	rounds:  int, // how often the news had to pass from neighbour to neighbour
}
// lost[p]: bit r is set when the cell on rung r is missing. What it holds then does not matter.
//
// Who is wrong? A wrong cell makes every check wrong in which it sits. So a cell in one check that adds up is right, and nobody has to vote. A cell in broken
// checks only is doubted, and whoever is doubted counts as missing. Growing back what is missing is what the gel is good at.
//
// Where much is missing, a wrong cell may sit in no complete check at all, and nobody sees it. So the second cure is strict: only whom a check vouches for
// may stay.
//
// Both fail when many cells are wrong in the same way, two in one check, for then the check adds up although both are wrong. Single flipped bits are like
// that. So there is another cure: every bit asks its own checks and turns over when most of them are broken, the surest ones first. What does not make
// the book whole is taken back before the other cure is tried.
mend :: proc "contextless" (b: ^Book, lost: []u32, w: ^Bench) -> (f: Mended) {
	n := b.size.n
	for l, p in lost[:n] { w.lost[p] = l; for r in 0 ..< b.rungs { if l >> uint(r) & 1 != 0 { b.cells[r * n + p] = 0 } } }
	copy(w.cells, b.cells)
	for cure in Cure {
		f = {cure = cure}
		if cure != .DOUBT { copy(b.cells, w.cells); copy(lost, w.lost[:n]) }
		look(b, lost, w)
		if cure == .VOTE { f.turned = vote(b, lost, w) }
		if doubt(b, lost, w, &f, cure == .STRICT) { look(b, lost, w) }
		grow(b, lost, w, &f)
		if cure == .VOTE_LAST { f.turned = vote(b, lost, w) }
		f.whole = f.left == 0
		for x in w.wrong[:b.checks * n] { if x != 0 { f.whole = false; break } }
		if f.whole { return }
	}
	return
}
@(private)
look :: proc "contextless" (b: ^Book, lost: []u32, w: ^Bench) {
	for j in 0 ..< b.checks { for p in 0 ..< b.size.n {
		m, v := u8(0), Cell(0)
		for c in six(b, j, p) { m += u8(lost[c[1]] >> uint(c[0]) & 1); v ~= b.cells[int(c[0]) * b.size.n + int(c[1])] }
		w.missing[j * b.size.n + p], w.wrong[j * b.size.n + p] = m, v
	} }
}
@(private)
doubt :: proc "contextless" (b: ^Book, lost: []u32, w: ^Bench, f: ^Mended, strict: bool) -> bool {
	before, all := f.doubted, b.checks * b.size.n
	trouble := false
	for x, i in w.wrong[:all] { if x != 0 && w.missing[i] == 0 { trouble = true; break } }
	if !trouble && !strict { return false }
	for r in 0 ..< b.rungs { for p in 0 ..< b.size.n {
		if lost[p] >> uint(r) & 1 != 0 { continue }
		at, m := checks_of(b, r, p)
		good, bad := false, false
		for c in at[:m] { if w.missing[c] == 0 { if w.wrong[c] == 0 { good = true } else { bad = true } } }
		if !good && (bad || strict) { lost[p] |= 1 << uint(r); b.cells[r * b.size.n + p] = 0; f.doubted += 1 }
	} }
	return f.doubted > before
}
// One missing in a check: fill it. That may leave one missing in another check, and so on: a wave from the rim inwards.
@(private)
grow :: proc "contextless" (b: ^Book, lost: []u32, w: ^Bench, f: ^Mended) {
	n := b.size.n
	head, tail := 0, 0
	for m, c in w.missing[:b.checks * n] { if m == 1 { w.queue[tail] = i32(c); tail += 1 } }
	for head < tail {
		f.rounds += 1
		for end := tail; head < end; head += 1 {
			c := int(w.queue[head])
			if w.missing[c] != 1 { continue }
			j, q := 0, c
			for q >= n { q -= n; j += 1 }
			for cell in six(b, j, q) {
				r, p := int(cell[0]), int(cell[1])
				if lost[p] >> uint(r) & 1 == 0 { continue }
				lost[p] &~= 1 << uint(r)
				f.filled += 1
				v := w.wrong[c]
				b.cells[r * n + p] ~= v
				at, m := checks_of(b, r, p)
				for x in at[:m] { w.wrong[x] ~= v; w.missing[x] -= 1; if w.missing[x] == 1 { w.queue[tail] = x; tail += 1 } }
				break
			}
		}
	}
	f.left = 0
	for l in lost[:n] { for x := l; x != 0; x &= x - 1 { f.left += 1 } }
}
@(private)
vote :: proc "contextless" (b: ^Book, lost: []u32, w: ^Bench) -> (turned: int) {
	n := b.size.n
	for slack := 0; slack < 6; {
		moved := false
		for r in 0 ..< b.rungs { for p in 0 ..< n {
			if lost[p] >> uint(r) & 1 != 0 { continue }
			at, m := checks_of(b, r, p)
			sum: [5]Cell // for each of the 64 bits: how many checks are broken, in binary
			asked := 0
			for c in at[:m] {
				if w.missing[c] != 0 { continue }
				asked += 1
				carry := w.wrong[c]
				for &s in sum { s, carry = s ~ carry, s & carry }
			}
			need := max(asked - slack, asked >> 1 + 1)
			if asked < 2 { continue }
			carry := Cell(0) // sum + (32 - need) runs over exactly where sum >= need
			for s, i in sum { a := -Cell((32 - need) >> uint(i) & 1); carry = s & a | carry & (s | a) }
			if carry == 0 { continue }
			b.cells[r * n + p] ~= carry
			for c in at[:m] { w.wrong[c] ~= carry }
			turned += 1
			moved = true
		} }
		if !moved { slack += 1 } else if turned > 40 * b.rungs * n { return }
	}
	return
}
