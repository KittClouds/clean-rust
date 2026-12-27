// Gels inside gels.
//
// The law of the gel only adds, and it does not care whether it adds numbers or whole gels. So let every place of a big gel hold a small gel.
// Each small gel lives and heals by itself, and the big one lives by the same law with whole gels for cells.
//
// The trick that makes it cheap: "now" and "one tick ago" are the two free moments of every small gel, and the same cells are the two free moments of
// the big gel too. Everybody only adds what follows from them. A nest of 32 x 32 in 32 x 32 keeps 20 cells for a place; one flat gel of that size keeps 21.
//
// Seen from above, the big gel is many thin ones: all cells that lie at the same spot of their small gels form one gel of their own, a fibre. Seen from
// inside, a small gel is a fibre as well. So every cell of now and of one tick ago lies in one fibre of every layer, and each of them can bring it back.
// There may be more than two layers.
package nest

import g "../../bc-goldentimegel-a00/src"

LAYERS :: 4
Nest :: struct {
	layers: int, // layer 0 is the innermost
	total:  int, // places, those that do not exist among them
	rungs:  int, // cells of a place
	book:   [LAYERS]g.Book, // the laws of a layer, and working space for one fibre
	shift:  [LAYERS]uint, // where the coordinate of a layer begins in the number of a place
	first:  [LAYERS]int, // the third rung of a layer's book lies here. The first two are shared by all
	cells:  []g.Cell, // rungs * total
	lost:   []u32, // for every place, one bit for a rung
}
// How many cells for a place? ks: the k of each layer, the innermost first.
rungs_of :: proc "contextless" (ks: []uint) -> int { n := 2; for k in ks { n += int(2 * k) - 1 }; return n }
places_of :: proc "contextless" (ks: []uint) -> int { n := uint(0); for k in ks { n += 2 * k }; return 1 << n }
// fibres: working space, at least RUNGS_MAX * 4^k cells for each layer
nest_on :: proc "contextless" (ks: []uint, cells: []g.Cell, lost: []u32, fibres: [][]g.Cell) -> (t: Nest) {
	t.layers, t.total, t.rungs = len(ks), places_of(ks), 2
	at := uint(0)
	for k, i in ks {
		t.book[i] = g.book_on(k, .FULL, fibres[i])
		t.shift[i], t.first[i] = at, t.rungs
		at += 2 * k
		t.rungs += t.book[i].rungs - 2
	}
	t.cells, t.lost = cells[:t.rungs * t.total], lost[:t.total]
	return
}
coordinate :: #force_inline proc "contextless" (t: ^Nest, p, layer: int) -> int { return p >> t.shift[layer] & t.book[layer].size.n }
// The last place of every square does not exist, on no layer.
exists :: proc "contextless" (t: ^Nest, p: int) -> bool { for i in 0 ..< t.layers { if coordinate(t, p, i) == t.book[i].size.n { return false } }; return true }
row :: #force_inline proc "contextless" (t: ^Nest, layer, r: int) -> int { return r if r < 2 else t.first[layer] + r - 2 } // rung r of a layer, among the rungs of the nest
begins_fibre :: #force_inline proc "contextless" (t: ^Nest, p, layer: int) -> bool { return coordinate(t, p, layer) == 0 && exists(t, p) }

// After writing on rungs 0 and 1: everything else follows, on every layer.
settle :: proc "contextless" (t: ^Nest) {
	for i in 0 ..< t.layers { for p in 0 ..< t.total { if begins_fibre(t, p, i) {
		b := &t.book[i]
		for r in 0 ..< 2 { for x in 0 ..< b.size.n { b.cells[r * b.size.n + x] = t.cells[r * t.total + p + x << t.shift[i]] } }
		g.settle(b)
		for r in 2 ..< b.rungs { for x in 0 ..< b.size.n { t.cells[row(t, i, r) * t.total + p + x << t.shift[i]] = b.cells[r * b.size.n + x] } }
	} } }
}

// ---- Writing ----
// One changed cell changes the same cells round it, wherever it is. So the echo of a single 1 is worked out once for every layer.
Echo :: struct {n: [LAYERS][2]int, at: [LAYERS][2][]i32} // for each layer and free rung: rung * n + place, seen from the cell that was changed
echoes :: proc "contextless" (t: ^Nest, e: ^Echo) {
	for i in 0 ..< t.layers { for from in 0 ..< 2 {
		b := &t.book[i]
		for &c in b.cells { c = 0 }
		b.cells[from * b.size.n] = 1
		g.settle(b)
		e.n[i][from] = 0
		for c, x in b.cells { if c != 0 && x >= 2 * b.size.n { e.at[i][from][e.n[i][from]] = i32(x); e.n[i][from] += 1 } }
	} }
}
// change: what is added. moment: 0 now, 1 one tick ago. Tells how many cells were touched.
write :: proc "contextless" (t: ^Nest, e: ^Echo, p, moment: int, change: g.Cell) -> (touched: int) {
	t.cells[moment * t.total + p] ~= change
	touched = 1
	for i in 0 ..< t.layers {
		n, x := t.book[i].size.n, coordinate(t, p, i)
		start := p - x << t.shift[i]
		for a in e.at[i][moment][:e.n[i][moment]] {
			r, y := 2, int(a) - 2 * n
			for y >= n { y -= n; r += 1 }
			t.cells[row(t, i, r) * t.total + start + g.round(t.book[i].size, x + y) << t.shift[i]] ~= change
		}
		touched += e.n[i][moment]
	}
	return
}

// ---- Mending ----
Bench :: struct {
	fibre: g.Bench, // for the largest layer
	lost:  []u32, // places of the largest layer
	doubt: []u8, // total. Bit i: the fibre of layer i that goes through here (kept at its first place) could not be made whole and something in it is wrong
	sure:  []u8, // total. The same for a fibre that is whole
	tried: [][LAYERS]u64, // total. What a fibre looked like when it could not be made whole. The same again would only fail again
}
Mended :: struct {
	whole:   bool,
	rounds:  int,
	alone:   int, // fibres of the innermost layer that made themselves whole, in the first round
	helped:  int, // fibres that needed others
	left:    int, // cells still missing
	doubted: int, // fibres still in doubt
}
// First everybody heals alone. Who is beyond that raises a hand: if only cells are missing, what is there is still true and what could be filled stays
// filled. If something in it is wrong, the whole fibre counts as missing for the others, and that is much easier to heal for them than a lie. Then the next
// layer has its turn, and so on, as long as it helps. In the end every check on every layer is asked again.
mend :: proc "contextless" (t: ^Nest, w: ^Bench) -> (f: Mended) {
	for p in 0 ..< t.total { w.doubt[p], w.sure[p], w.tried[p] = 0, 0, {} }
	trust := false // when raising hands leads nowhere: hear also those who are in doubt
	for {
		moved := false
		for i in 0 ..< t.layers { for p in 0 ..< t.total { if begins_fibre(t, p, i) { moved |= mend_fibre(t, w, i, p, trust, &f) } } }
		f.rounds += 1
		f.left, f.doubted = 0, 0
		for l in t.lost { for x := l; x != 0; x &= x - 1 { f.left += 1 } }
		for d in w.doubt[:t.total] { f.doubted += int(d != 0) }
		if f.left == 0 && f.doubted == 0 { f.whole = !moved || broken(t) == 0; if f.whole || !moved { return } }
		if !moved { if trust { return }; trust = true } else { trust = false }
		if f.rounds == 40 { return }
	}
}
@(private)
mend_fibre :: proc "contextless" (t: ^Nest, w: ^Bench, i, p: int, trust: bool, f: ^Mended) -> (moved: bool) {
	b := &t.book[i]
	n, all := b.size.n, u32(1) << uint(b.rungs) - 1
	bit := u8(1) << uint(i)
	some, none, vouched := false, true, true
	for x in 0 ..< n {
		q := p + x << t.shift[i]
		l := t.lost[q]
		m := l & 3 | (l >> uint(t.first[i]) << 2) & all
		if !trust { for j in 0 ..< t.layers { if j != i && w.doubt[q - coordinate(t, q, j) << t.shift[j]] >> uint(j) & 1 != 0 { m |= 3 } } }
		others := false
		for j in 0 ..< t.layers { if j != i && w.sure[q - coordinate(t, q, j) << t.shift[j]] >> uint(j) & 1 != 0 { others = true } }
		vouched &&= others && m & 3 == 0
		w.lost[x] = m
		some ||= m != 0
		none &&= m == all
	}
	if none { return }
	fetch(t, b, i, p)
	if !some && g.broken(b) == 0 { moved = w.doubt[p] & bit != 0; w.doubt[p] &~= bit; w.sure[p] |= bit; return }
	look := u64(0x9E37_79B9_7F4A_7C15) ~ u64(vouched)
	for r in 0 ..< b.rungs { for c, x in b.cells[r * n:][:n] { look = (look ~ (0 if w.lost[x] >> uint(r) & 1 != 0 else c + 1)) * 0xFF51_AFD7_ED55_8CCD; look ~= look >> 29 } }
	if w.tried[p][i] == look { return }
	m: g.Mended
	if vouched { m.whole = follows(b, w, n, false) }
	if !m.whole { m = g.mend(b, w.lost[:n], &w.fibre) }
	if !m.whole && vouched { fetch(t, b, i, p); m.whole = follows(b, w, n, true) } // what is there tells no story at all. Then the others are right
	if !m.whole {
		w.tried[p][i] = look
		w.sure[p] &~= bit
		wrong := m.doubted > 0 || m.turned > 0
		if !wrong { for c, x in w.fibre.wrong[:b.checks * n] { if c != 0 && w.fibre.missing[x] == 0 { wrong = true; break } } }
		if wrong { moved = w.doubt[p] & bit == 0; w.doubt[p] |= bit; return }
	}
	if w.doubt[p] & bit != 0 { moved = true; w.doubt[p] &~= bit }
	if m.whole { w.sure[p] |= bit }
	if m.whole { if i == 0 && f.rounds == 0 { f.alone += 1 } else { f.helped += 1 } }
	for r in 0 ..< b.rungs {
		at, one := row(t, i, r), u32(1) << uint(row(t, i, r))
		for x in 0 ..< n {
			q := p + x << t.shift[i]
			if w.lost[x] >> uint(r) & 1 != 0 { continue }
			c := &t.cells[at * t.total + q]
			if t.lost[q] & one != 0 || c^ != b.cells[r * n + x] {
				if t.lost[q] & one == 0 && r < 2 { for j in 0 ..< t.layers { if j != i { w.sure[q - coordinate(t, q, j) << t.shift[j]] &~= 1 << uint(j) } } } // two layers do not agree
				c^ = b.cells[r * n + x]; t.lost[q] &~= one; moved = true
			}
		}
	}
	return
}
// The two free moments are all vouched for by fibres of other layers that are whole. Then let the rest follow from them, and compare with what is still
// there. If more than half of it agrees, that is the answer, however much of the rest was wrong.
@(private)
follows :: proc "contextless" (b: ^g.Book, w: ^Bench, n: int, anyway: bool) -> bool {
	copy(w.fibre.cells, b.cells)
	g.settle(b)
	there, agree := 0, 0
	for r in 2 ..< b.rungs { for x in 0 ..< n { if w.lost[x] >> uint(r) & 1 == 0 { there += 1; agree += int(b.cells[r * n + x] == w.fibre.cells[r * n + x]) } } }
	if 2 * agree < there && !anyway { copy(b.cells, w.fibre.cells[:len(b.cells)]); return false }
	for &l in w.lost[:n] { l = 0 }
	return true
}
@(private)
fetch :: proc "contextless" (t: ^Nest, b: ^g.Book, i, p: int) { for r in 0 ..< b.rungs { at := row(t, i, r) * t.total + p; for x in 0 ..< b.size.n { b.cells[r * b.size.n + x] = t.cells[at + x << t.shift[i]] } } }
// Checks of all layers that do not add up to nothing.
broken :: proc "contextless" (t: ^Nest) -> (n: int) {
	for i in 0 ..< t.layers { b := &t.book[i]; for p in 0 ..< t.total { if begins_fibre(t, p, i) {
		fetch(t, b, i, p)
		n += g.broken(b)
	} } }
	return
}
