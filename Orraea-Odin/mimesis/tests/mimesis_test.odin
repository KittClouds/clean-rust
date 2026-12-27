package mimesis_test

import bx "../boxes"
import "../cold"
import mi "../src"
import "core:testing"

Room :: struct {
	mind:  mi.Mind,
	mask:  mi.Mask,
	other: mi.Mask,
	wild:  bx.Wild,
	shelf: bx.Shelf,
	sa, sb: mi.Sample,
}

@(private)
meet :: proc(r: ^Room, k: int, seed: u32) -> ^mi.Mask {
	bx.put_on_shelf(&r.shelf, k)
	mi.meet(&r.mind, &r.shelf.box, &r.mask, seed)
	return &r.mask
}

@(test)
the_box_keeps_its_wires :: proc(t: ^testing.T) {
	step :: proc "contextless" (p: rawptr, x: u64) -> u64 {return x + 0xFF00}
	b := mi.Box{ins = 4, outs = 6, step = step, wake = proc "contextless" (p: rawptr) {}}
	testing.expect_value(t, mi.poke(&b, 0xF7), 0x7)
	testing.expect_value(t, mi.ask(&b, 0xFF), 0xF)
	testing.expect(t, b.pokes == 2 && b.wakes == 1)
	testing.expect(t, mi.low_bits(64) == ~u64(0) && mi.low_bits(3) == 7)
	dice := mi.dice_from(1)
	first := [3]u32{mi.roll(&dice), mi.roll(&dice), mi.roll(&dice)}
	testing.expect_value(t, first, FIRST_ROLLS)
}
FIRST_ROLLS :: [3]u32{769555353, 3443845178, 1905440248}

// The sheet's own law, read from the mask: every wire below the first row is the sum of three wires of the row above.
@(test)
the_sheet_is_understood :: proc(t: ^testing.T) {
	r := new(Room)
	defer free(r)
	m := meet(r, 0, 3)
	testing.expect(t, m.kind == .FORMULAS && mi.sure_wires(m) == ~u64(0) && m.all_tried)
	for w in 0 ..< 8 {
		testing.expect(t, m.from[w + 1] - m.from[w] == 1 && m.terms[m.from[w]] == 1 << uint(w))
		second := m.terms[m.from[8 + w]:m.from[9 + w]]
		sum := u64(0)
		for s in second {sum |= s}
		testing.expect(t, len(second) == 3 && sum == 1 << uint(w) | 1 << uint((w + 1) & 7) | 1 << uint((w + 7) & 7))
	}
	testing.expect(t, m.learn < 140 && m.doubts >= mi.DOUBTS + 256)
}

@(test)
a_formula_of_six_wires :: proc(t: ^testing.T) {
	r := new(Room)
	defer free(r)
	bx.draw_plain(&r.wild, 0, 20, 2)
	w := &r.wild
	w.size[0] = 4
	w.term[0][0], w.term[0][1], w.term[0][2], w.term[0][3] = 0, 1 << 19, 0b111 << 4, 1 << 3 | 1 << 4 | 1 << 10
	mi.meet(&r.mind, &w.box, &r.mask, 9)
	m := &r.mask
	testing.expect(t, mi.sure_wires(m) == 3 && m.from[1] == 4)
	testing.expect_value(t, [4]u64{m.terms[0], m.terms[1], m.terms[2], m.terms[3]}, [4]u64{0, 0b111 << 4, 1 << 3 | 1 << 4 | 1 << 10, 1 << 19})
	testing.expect(t, mi.telling(m.terms[0:4]) && !mi.telling(m.terms[4:5]) && !mi.telling([]u64{0, 4}) && !mi.telling([]u64{0}) && !mi.telling(nil) && mi.telling([]u64{2, 4}) && mi.telling([]u64{0, 2, 4}))
}

@(test)
machines_and_memories :: proc(t: ^testing.T) {
	r := new(Room)
	defer free(r)
	m := meet(r, 42, 5) // counter to five
	testing.expect(t, m.kind == .MACHINE && m.states == 5 && m.checked && mi.sure_wires(m) == 7)
	for q in 0 ..< 5 {testing.expect(t, int(m.next[2 * q]) == q && int(m.next[2 * q + 1]) == (q + 1) % 5 && int(m.say[2 * q + 1]) == (q + 1) % 5)}
	m = meet(r, 32, 5) // sheet that keeps adding
	testing.expect(t, m.kind == .ODD_EVEN && m.memory == 8 && m.start == 0)
	for j in 0 ..< 8 {testing.expect(t, m.turn[j] == 1 << uint(j) && m.feeds[j] == 1 << uint(j) && m.passes[j] == 1 << uint(j) && m.reads[j] == 1 << uint(j))}
	m = meet(r, 37, 5) // too many states
	testing.expect(t, m.kind == .MACHINE && !m.checked && mi.sure_wires(m) == 0)
}

@(test)
it_says_so_when_it_cannot :: proc(t: ^testing.T) {
	r := new(Room)
	defer free(r)
	m := meet(r, 26, 5) // scrambler
	for v, w in m.verdict[:32] {testing.expect(t, v == .CANNOT && m.mistakes[w] * 3 > m.doubts)}
	m = meet(r, 19, 5) // mostly silent
	guesses := 0
	for v, w in m.verdict[:16] {
		if v == .GUESS {
			guesses += 1
			testing.expect(t, m.mistakes[w] > 0)
		}
	}
	testing.expect_value(t, guesses, 8)
	bx.put_on_shelf(&r.shelf, 15) // the last wire of the bit counter is on for one input of 65,536: all lit
	for seed in u32(0) ..< 5 {
		mi.meet(&r.mind, &r.shelf.box, m, seed)
		testing.expect(t, m.verdict[4] != .SURE && m.verdict[0] == .SURE && m.verdict[1] == .SURE)
	}
}

@(test)
old_masks_help :: proc(t: ^testing.T) {
	r := new(Room)
	defer free(r)
	r.other = meet(r, 29, 1)^
	bx.put_on_shelf(&r.shelf, 30)
	mi.meet(&r.mind, &r.shelf.box, &r.mask, 2, {&r.other})
	testing.expect(t, r.mask.learn == 128 && r.mask.borrowed == 1 && mi.face(&r.mask) == mi.face(&r.other))
	bx.draw_wild(&r.wild, .MACHINE, 5)
	r.wild.n, r.wild.k = 3, 1
	r.wild.box.ins, r.wild.box.outs = 3, 1
	r.wild.states = 4
	for &v in r.wild.next {v &= 3}
	mi.meet(&r.mind, &r.wild.box, &r.mask, 2, {&r.other})
	testing.expect(t, r.mask.borrowed == 0 && r.mask.states <= 4 && r.mask.checked)
	// A formula is found again at another wire.
	bx.draw_parent(&r.wild, 11)
	mi.meet(&r.mind, &r.wild.box, &r.other, 1)
	parent := new_clone(r.wild)
	defer free(parent)
	bx.draw_child(&r.wild, parent, 0, 12)
	mi.meet(&r.mind, &r.wild.box, &r.mask, 1, {&r.other})
	testing.expect(t, r.mask.borrowed == 20 && r.mask.learn == 128 + 25)
}

// Small tiles for one question each.
Toy :: struct {z: u64, age, lies_at: int}
@(private)
toy :: proc(t: ^Toy, ins, outs: int, step: proc "contextless" (p: rawptr, x: u64) -> u64) -> mi.Box {
	return {ins = ins, outs = outs, inside = t, step = step, wake = proc "contextless" (p: rawptr) {(^Toy)(p).z = 0}}
}

@(test)
a_long_echo :: proc(t: ^testing.T) {
	r := new(Room)
	defer free(r)
	z: Toy
	b := toy(&z, 1, 1, proc "contextless" (p: rawptr, x: u64) -> u64 { // what went in 20 pokes ago
		q := (^Toy)(p)
		y := q.z >> 19 & 1
		q.z = q.z << 1 | x
		return y
	})
	mi.meet(&r.mind, &b, &r.mask, 3)
	testing.expect(t, r.mask.kind == .ODD_EVEN && r.mask.memory == 20 && mi.sure_wires(&r.mask) == 1)
	r.mind.dice = mi.dice_from(4)
	testing.expect(t, mi.adds_up(&r.mind, &b))
	bx.put_on_shelf(&r.shelf, 29)
	testing.expect(t, !mi.adds_up(&r.mind, &r.shelf.box))
	testing.expect(t, meet(r, 32, 5).learn == 1085) // it notices at once that this one remembers
}

@(test)
lies_near_its_own_answer :: proc(t: ^testing.T) {
	r := new(Room)
	defer free(r)
	z: Toy
	b := toy(&z, 40, 40, proc "contextless" (p: rawptr, x: u64) -> u64 {
		q := (^Toy)(p)
		y := (x ~ x >> 7 ~ 0x12_3456_789A) & mi.low_bits(40)
		if x == q.z && x != 0 {y ~= 1}
		q.z = y
		return y
	})
	mi.meet(&r.mind, &b, &r.mask, 3)
	testing.expect(t, r.mask.verdict[0] != .SURE)
}

@(test)
one_mistake_is_enough :: proc(t: ^testing.T) {
	r := new(Room)
	defer free(r)
	z: Toy
	b := toy(&z, 2, 1, proc "contextless" (p: rawptr, x: u64) -> u64 { // lit once both inputs were lit together; it lies a single time
		q := (^Toy)(p)
		q.age += 1
		q.z |= x & x >> 1
		return q.z ~ u64(q.age == q.lies_at)
	})
	mi.meet(&r.mind, &b, &r.mask, 3)
	testing.expect(t, r.mask.verdict[0] == .SURE && r.mask.states == 2)
	z = {lies_at = b.pokes - 5} // the same course again, up to the last few pokes
	mi.meet(&r.mind, &b, &r.mask, 3)
	testing.expect(t, r.mask.verdict[0] == .GUESS && r.mask.mistakes[0] == 1)
}

@(test)
mostly_lit :: proc(t: ^testing.T) {
	r := new(Room)
	defer free(r)
	z: Toy
	b := toy(&z, 32, 1, proc "contextless" (p: rawptr, x: u64) -> u64 {return u64(mi.fold(7, x) & 15 != 0)})
	mi.meet(&r.mind, &b, &r.mask, 3)
	testing.expect(t, r.mask.verdict[0] == .GUESS && r.mask.mistakes[0] > 0)
	o := mi.obs_of(0x3FFF)
	testing.expect(t, o.x == {15, 15} && o.ctx == 15)
	m := meet(r, 28, 3)
	testing.expect(t, m.kind == .NUMBERS && m.all_tried && mi.sure_wires(m) == 0xFFFF)
}

// Masks written by hand: wires out as lists of terms.
@(private)
by_hand :: proc(m: ^mi.Mask, ins: int, wires: [][]u64) {
	m^ = {ins = ins, outs = len(wires)}
	n := 0
	for w, i in wires {
		m.from[i], m.verdict[i] = n, .SURE
		n += copy(m.terms[n:], w)
	}
	m.from[len(wires)] = n
}

@(test)
kinship_by_hand :: proc(t: ^testing.T) {
	r := new(Room)
	defer free(r)
	by_hand(&r.mask, 2, {{1}, {1}, {2}})
	by_hand(&r.other, 2, {{1}, {0, 1}, {2}}) // the same but for one wire turned round: no law in common
	mi.sample_of(&r.mask, &r.sa, 1)
	mi.sample_of(&r.other, &r.sb, 2)
	testing.expect_value(t, mi.kin_of(&r.mask, &r.other, &r.sa, &r.sb).laws, 0)
	testing.expect_value(t, mi.kin_of(&r.mask, &r.mask, &r.sa, &r.sa).laws, 1)
	by_hand(&r.other, 3, {{1, 2}, {}, {4}}) // the first wire falls silent, the second never spoke, the third goes on
	mi.sample_of(&r.other, &r.sb, 2)
	testing.expect_value(t, mi.kin_of(&r.other, &r.mask, &r.sb, &r.sa).judges, 1)
}

@(test)
kinship :: proc(t: ^testing.T) {
	r := new(Room)
	defer free(r)
	r.other = meet(r, 0, 1)^
	meet(r, 2, 1)
	mi.sample_of(&r.other, &r.sa, 1)
	mi.sample_of(&r.mask, &r.sb, 2)
	k := mi.kin_of(&r.mask, &r.other, &r.sb, &r.sa)
	testing.expect(t, k.judges == 64 && k.laws == 8 && k.chance == 64 && k.listens == 0 && !k.undoes)
	k = mi.kin_of(&r.other, &r.other, &r.sa, &r.sa)
	testing.expect(t, k.laws == 56 && k.chance == 56 * 8 && k.listens == 48 && k.judges == 0)
	meet(r, 39, 1) // eight copies: 50 laws in common, though they are strangers
	mi.sample_of(&r.mask, &r.sb, 2)
	k = mi.kin_of(&r.mask, &r.other, &r.sb, &r.sa)
	testing.expect(t, k.laws == 50 && k.chance == 100)
	meet(r, 21, 1) // the twin cell heals what the twin cell writes
	r.other = r.mask
	mi.sample_of(&r.other, &r.sa, 1)
	meet(r, 22, 1)
	mi.sample_of(&r.mask, &r.sb, 2)
	testing.expect(t, mi.kin_of(&r.mask, &r.other, &r.sb, &r.sa).judges == 2)
}

@(test)
sealed_files :: proc(t: ^testing.T) {
	recs: [2]cold.Receipt
	root := cold.CHAIN_SEED
	for &q, i in recs {
		q = {magic = cold.RECEIPT_MAGIC, gate = u8(i), face = 77, epoch = u32(i + 1)}
		q.root = cold.chain_root(root, &q)
		root = q.root
	}
	data: [cold.HEAD + 2 * cold.RECORD + cold.DIGEST]u8
	back: [4]cold.Receipt
	n := cold.encode(recs[:], data[:])
	got, fault := cold.decode(data[:n], back[:])
	testing.expect(t, n == len(data) && got == 2 && fault == .NONE && back[1] == recs[1])
	for i in 0 ..< n {
		data[i] ~= 4
		_, fault = cold.decode(data[:n], back[:])
		testing.expect(t, fault != .NONE)
		data[i] ~= 4
	}
	recs[0].pad = 9
	n = cold.encode(recs[:], data[:])
	_, fault = cold.decode(data[:n], back[:])
	testing.expect_value(t, fault, cold.Fault.CHAIN)
}
