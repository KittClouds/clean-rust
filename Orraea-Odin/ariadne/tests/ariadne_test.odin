package ariadne_test

import ar "../src"
import "../cold"
import "../rules"
import "core:testing"

// A world whose tile (i, j) carries this program and whose dice hurt nothing.
@(private)
with :: proc(w: ^ar.World, d, i, j: int, program: []u16) {
	healer, _ := rules.assemble(rules.HEALER)
	ar.create(w, d, &healer, 7)
	t := &w.tiles[i * ar.SPAN + j]
	t^ = {}
	copy(t[:], program)
	w.whole[i * ar.SPAN + j] = false
}
code :: proc(op: ar.Op, a := 0, b := 0, c := 0) -> u16 {return u16(op) << 12 | u16(a) << 8 | u16(b) << 4 | u16(c)}
low :: proc(op: ar.Op, a, v: int) -> u16 {return u16(op) << 12 | u16(a) << 8 | u16(v & 255)}

@(test)
instructions :: proc(t: ^testing.T) {
	w := new(ar.World)
	defer free(w)
	OUT :: 100
	k := ar.Waking{dice = 0xABCD}
	run :: proc(w: ^ar.World, k: ^ar.Waking, program: []u16) -> u16 { // the answer is register 1
		p: [32]u16
		copy(p[:], program)
		n := len(program)
		p[n], p[n + 1] = low(.Set, 14, OUT), code(.Put, 1, 14, 0)
		with(w, 5, 2, 2, p[:n + 2])
		ar.run_body(w, 2, 2, k)
		return w.tiles[2 * ar.SPAN + 2][OUT]
	}
	SEVEN, TWO, MINUS := low(.Set, 2, 7), low(.Set, 3, 2), low(.Inc, 4, -3)
	testing.expect_value(t, run(w, &k, {low(.Set, 1, 200)}), 200)
	testing.expect_value(t, run(w, &k, {low(.Set, 1, 5), low(.Inc, 1, -6)}), 0xFFFF)
	testing.expect_value(t, run(w, &k, {SEVEN, TWO, code(.Add, 1, 2, 3)}), 9)
	testing.expect_value(t, run(w, &k, {SEVEN, TWO, code(.Sub, 1, 3, 2)}), 0xFFFB)
	testing.expect_value(t, run(w, &k, {SEVEN, TWO, code(.And, 1, 2, 3)}), 2)
	testing.expect_value(t, run(w, &k, {low(.Set, 2, 5), TWO, code(.Or, 1, 2, 3)}), 7)
	testing.expect_value(t, run(w, &k, {SEVEN, TWO, code(.Xor, 1, 2, 3)}), 5)
	testing.expect_value(t, run(w, &k, {SEVEN, TWO, code(.Shr, 1, 2, 3)}), 1)
	testing.expect_value(t, run(w, &k, {low(.Set, 3, 18), code(.Shr, 1, 15, 3)}), 0x2AF3) // only four bits count
	testing.expect_value(t, run(w, &k, {SEVEN, TWO, code(.Less, 1, 3, 2)}), 1)
	testing.expect_value(t, run(w, &k, {SEVEN, MINUS, code(.Less, 1, 4, 2)}), 0) // no negative numbers
	testing.expect_value(t, run(w, &k, {SEVEN, code(.Less, 1, 2, 2)}), 0)
	testing.expect_value(t, run(w, &k, {low(.Jz, 0, 1), low(.Set, 1, 9)}), 0)
	testing.expect_value(t, run(w, &k, {low(.Jnz, 0, 1), low(.Set, 1, 9)}), 9)
	testing.expect_value(t, run(w, &k, {SEVEN, low(.Jnz, 2, 1), low(.Set, 1, 9)}), 0)
	testing.expect_value(t, run(w, &k, {low(.Set, 1, 3), low(.Inc, 1, -1), low(.Jnz, 1, -2), low(.Inc, 1, 4)}), 4)
	testing.expect_value(t, run(w, &k, {low(.Set, 2, 1), code(.Get, 1, 2, 0)}), code(.Get, 1, 2, 0)) // its own program
	testing.expect_value(t, run(w, &k, {low(.Set, 2, 128), code(.Get, 1, 2, 0)}), 0xFFFF)
	testing.expect_value(t, run(w, &k, {low(.Set, 3, 0x22), code(.Get, 1, 2, 3)}), 0xFFFF) // two away is nobody
	testing.expect_value(t, run(w, &k, {low(.Set, 2, 115), low(.Set, 3, 0x20), code(.Get, 1, 2, 3)}), 0xFFFF)
	testing.expect_value(t, run(w, &k, {low(.Set, 2, 115), low(.Set, 3, 0x02), code(.Get, 1, 2, 3)}), 0xFFFF)
	testing.expect_value(t, run(w, &k, {low(.Set, 2, 115), low(.Set, 3, 0xF1), code(.Get, 1, 2, 3)}), 0xF1) // the neighbour's list
	testing.expect_value(t, run(w, &k, {code(.Look, 1)}), 0)
	k.wrong = true
	testing.expect_value(t, run(w, &k, {code(.Look, 1)}), 1)
	k.wrong = false
	k.wires, k.lies = 1 << 2, 5 // the wire up right
	lie := run(w, &k, {low(.Set, 2, 115), low(.Set, 3, 0xF1), code(.Get, 1, 2, 3)})
	k.wires = 1
	testing.expect(t, lie != 0xF1 && run(w, &k, {low(.Set, 2, 115), low(.Set, 3, 0xF1), code(.Get, 1, 2, 3)}) == 0xF1)
	before := w.carried
	ar.run_body(w, 2, 2, &k)
	testing.expect_value(t, w.carried, before + 1)
}

// One cell turned and one neighbour written to in one waking, whatever the program tries; a loop ends.
@(test)
hands :: proc(t: ^testing.T) {
	w := new(ar.World)
	defer free(w)
	k: ar.Waking
	with(w, 5, 2, 2, {low(.Set, 1, 0xF1), code(.Turn, 1), code(.Turn, 1), low(.Set, 2, 0x11), code(.Turn, 2), low(.Set, 4, 50), low(.Set, 5, 60), code(.Put, 1, 4, 1), code(.Put, 1, 4, 2), code(.Put, 1, 5, 1), low(.Set, 6, 0xFF), code(.Put, 6, 0, 0), low(.Jz, 0, -1)})
	ar.run_body(w, 2, 2, &k)
	testing.expect_value(t, w.turns, 1)
	testing.expect(t, w.cells[0][1 * 5 + 2] && ar.odd(w, 2, 2) && ar.odd(w, 1, 3) && !ar.odd(w, 3, 3))
	up, down := &w.tiles[1 * ar.SPAN + 3], &w.tiles[3 * ar.SPAN + 3]
	testing.expect(t, up[50] == 0xF1 && up[60] == 0xF1 && down[50] == w.healthy[50])
	testing.expect(t, !w.whole[1 * ar.SPAN + 3] && w.whole[3 * ar.SPAN + 3])
	testing.expect_value(t, w.tiles[2 * ar.SPAN + 2][0], 0xFF)
	testing.expect_value(t, ar.broken(w), 2)
	w.tied = true
	with(w, 5, 2, 2, {low(.Set, 1, 0xF1), low(.Set, 4, 50), code(.Put, 1, 4, 1)})
	w.tied = true
	ar.run_body(w, 2, 2, &k)
	testing.expect_value(t, w.tiles[1 * ar.SPAN + 3][50], w.healthy[50])
	with(w, 5, 1, 1, {low(.Set, 1, 0xF1), code(.Turn, 1), low(.Set, 1, 0x01), code(.Turn, 1)}) // no cell straight ahead
	ar.run_body(w, 1, 1, &k)
	testing.expect(t, w.turns == 1 && w.cells[0][1])
}

// The places, and what lies behind the rims.
@(test)
sheet :: proc(t: ^testing.T) {
	w := new(ar.World)
	defer free(w)
	healer, size := rules.assemble(rules.HEALER)
	testing.expect_value(t, size, 95)
	testing.expect(t, !ar.create(w, 4, &healer, 1) && !ar.create(w, 1, &healer, 1) && !ar.create(w, 19, &healer, 1))
	for d in ([4]int{3, 5, 9, 17}) {
		testing.expect(t, ar.create(w, d, &healer, 1))
		kinds: [2]int
		for at in w.order[:w.n] {kinds[(at >> 8 + at) & 1] += 1}
		testing.expect(t, w.n == d * d - 1 && kinds[0] == kinds[1])
		testing.expect_value(t, ar.lights(w), 0)
		for c in 0 ..< d {w.cells[ar.Kind.FLIP][c * d + 1] = true} // from above to below: invisible, and it harms
		testing.expect(t, ar.lights(w) == 0 && ar.crossed(w, .FLIP) && !ar.crossed(w, .PHASE))
		w.cells = {}
		for c in 0 ..< d {w.cells[ar.Kind.PHASE][d + c] = true}
		testing.expect(t, ar.lights(w) == 0 && !ar.crossed(w, .FLIP) && ar.crossed(w, .PHASE))
		testing.expect_value(t, ar.finish(w), ar.End.LOST)
		w.cells = {}
		w.cells[ar.Kind.FLIP][0], w.cells[ar.Kind.FLIP][1], w.cells[ar.Kind.FLIP][d], w.cells[ar.Kind.FLIP][d + 1] = true, true, true, true
		testing.expect(t, !ar.crossed(w, .FLIP))
	}
}

// After some peace every tile knows how far the rim is where damage may end, in each quarter.
@(test)
distances :: proc(t: ^testing.T) {
	w := new(ar.World)
	defer free(w)
	healer, _ := rules.assemble(rules.HEALER)
	for fast in ([2]bool{true, false}) {
		ar.create(w, 9, &healer, 3)
		w.fast = fast
		for _ in 0 ..< 40 {ar.moment(w)} // the slanting way right or left ends at the upper rim
		middle := w.tiles[4 * ar.SPAN + 4]
		testing.expect_value(t, [5]u16{middle[ar.VALUES], middle[ar.VALUES + 1], middle[ar.VALUES + 2], middle[ar.VALUES + 3], middle[ar.AGE]}, [5]u16{4, 5, 4, 4, 0})
		w.cells[0][4 * 9 + 6] = true // lights at (4, 6) and (5, 7)
		for _ in 0 ..< 2 {ar.wake(w)}
		testing.expect_value(t, ar.lights(w), 2)
		testing.expect_value(t, ar.finish(w), ar.End.KEPT)
	}
}

@(test)
mending :: proc(t: ^testing.T) {
	w := new(ar.World)
	defer free(w)
	healer, _ := rules.assemble(rules.HEALER)
	cancer, _ := rules.assemble(rules.CANCER)
	for junk in ([2]bool{false, true}) {
		ar.create(w, 9, &healer, 11)
		w.fast, w.enemy, w.junk = true, cancer, junk
		ar.strike(w, 3 * ar.SPAN + 3)
		testing.expect_value(t, ar.broken(w), 1)
		testing.expect_value(t, w.struck, 1)
		for _ in 0 ..< 10 {ar.moment(w)}
		testing.expect_value(t, ar.broken(w), 0)
		same := true
		for v, k in healer[:ar.VALUES] {same &= w.tiles[3 * ar.SPAN + 3][k] == v}
		testing.expect(t, same)
	}
	// nobody mends anybody
	ar.create(w, 9, &healer, 11)
	w.fast, w.tied = true, true
	ar.strike(w, 3 * ar.SPAN + 3)
	for _ in 0 ..< 10 {ar.moment(w)}
	testing.expect_value(t, ar.broken(w), 1)
}

@(test)
dice :: proc(t: ^testing.T) {
	d := ar.dice_from(1)
	count: [6]int
	hits := 0
	for _ in 0 ..< 60_000 {
		count[ar.below(&d, 6)] += 1
		hits += int(ar.chance(&d, 250_000))
	}
	for c in count {testing.expect(t, abs(c - 10_000) < 400)}
	testing.expect(t, abs(hits - 15_000) < 500)
	testing.expect(t, !ar.chance(&d, 0) && ar.chance(&d, 1_000_000))
	a, b := ar.dice_from(5), ar.dice_from(6)
	testing.expect(t, ar.roll(&a) != ar.roll(&b))
	seen: [256]bool
	for i in 0 ..< 256 {seen[u8(ar.scramble(u32(i)) >> 24)] = true}
	n := 0
	for s in seen {n += int(s)}
	testing.expect(t, n > 140)
}

@(test)
sealed_file :: proc(t: ^testing.T) {
	r: [3]cold.Receipt
	root := cold.CHAIN_SEED
	for &q, i in r {
		q = {magic = cold.RECEIPT_MAGIC, gate = u8(i), lost = 5, epoch = u32(i + 1)}
		q.root = cold.chain_root(root, &q)
		root = q.root
	}
	data: [400]u8
	back: [8]cold.Receipt
	n := cold.encode(r[:], data[:])
	testing.expect_value(t, n, cold.size_for(3))
	got, fault := cold.decode(data[:n], back[:])
	testing.expect(t, got == 3 && fault == .NONE && back[2] == r[2])
	testing.expect(t, cold.encode(r[:], data[:n - 1]) == 0 && cold.encode(nil, data[:]) == 0)
	redo :: proc(data: []u8) {cold.digest_of(data[:len(data) - cold.DIGEST], data[len(data) - cold.DIGEST:])}
	data[20] ~= 1
	_, fault = cold.decode(data[:n], back[:])
	testing.expect_value(t, fault, cold.Fault.DIGEST)
	redo(data[:n])
	_, fault = cold.decode(data[:n], back[:])
	testing.expect_value(t, fault, cold.Fault.CHAIN)
	data[20] ~= 1
	data[8] ~= 1 // the head's copy of the last root
	redo(data[:n])
	_, fault = cold.decode(data[:n], back[:])
	testing.expect_value(t, fault, cold.Fault.CHAIN)
	data[8] ~= 1
	data[4] ~= 1
	_, fault = cold.decode(data[:n], back[:])
	testing.expect_value(t, fault, cold.Fault.HEAD)
}
