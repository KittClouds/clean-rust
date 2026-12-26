// breed out.rule island tries: breeds a cancer against the healing rule, starting from the quiet one. The same island and number of
// tries always give the same cancer; island 0 with 243 tries gave rules/bred.rule.
package main

import th "../../src"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

N :: 4 * th.CODE
Program :: [N]u16

RATE :: 2130 // of 65536, for everything: 3.25%, where the quiet cancer sometimes wins
PATIENCE :: 24_000 // instructions a cell with a broken rule gets here, so that endless loops do not eat all the time

unpack :: proc(c: [th.CODE]u64) -> (p: Program) {
	for &x, i in p do x = u16(c[i / 4] >> uint(16 * (i % 4)))
	return
}

pack :: proc(p: Program) -> (c: [th.CODE]u64) {
	for x, i in p do c[i / 4] |= u64(x) << uint(16 * (i % 4))
	return
}

// Mean share of cells with a broken rule over moments 26 to 45, in thousandths.
harm :: proc(p: Program, seed: u64) -> (n: int) {
	line := th.start_line(0, 1)
	defer delete(line)
	s := th.Setup{harm = .Cancer, enemy = th.QUIET, side = 12, p = RATE, wire = RATE, dead = RATE, spoiled = 6553, hands = 4, seed = seed}
	m := th.make_machine(s, th.HEALER, th.multiply_table(2), line, 2)
	defer th.free_machine(&m)
	old, code := m.enemy_dna, pack(p)
	copy(m.enemy_dna[:], code[:])
	for &c in m.cells do if c[0] == old[0] && c[1] == old[1] do copy(c[:], code[:])
	for m.moments < 45 {
		for _ in 0 ..< len(m.cells) { // as in moment() and wake()
			i := th.below(&m.rng, len(m.cells))
			if m.speed[i] == 0 do continue
			if th.hit(&m.rng, m.p) do th.strike(&m, i)
			else if u8(th.next(&m.rng) >> 58) < m.speed[i] {
				dice, key := th.next(&m.rng), th.next(&m.rng)
				if !m.clean[i] || !th.shortcut(&m, i, key) {
					th.run_body(&m, i, dice, key, th.BUDGET if m.clean[i] else PATIENCE)
					th.look_over(&m, i)
				}
				if th.hit(&m.rng, m.p) do th.strike(&m, i)
			}
		}
		m.moments += 1
		if m.moments > 25 do n += 1000 * th.broken_rules(&m) / len(m.cells) / 20
	}
	return
}

mutate :: proc(p: Program, r: ^th.Rng) -> (q: Program) {
	q = p
	for _ in 0 ..= th.below(r, 3) {
		i := th.below(r, 48)
		switch th.below(r, 6) {
		case 0: q[i] = u16(th.next(r))
		case 1: q[i] ~= 1 << uint(th.below(r, 16))
		case 2: q[i] = q[th.below(r, 48)]
		case 3:
			j := th.below(r, 48)
			q[i], q[j] = q[j], q[i]
		case 4: for k := 47; k > i; k -= 1 do q[k] = q[k - 1]
		case 5: for k in i ..< 47 do q[k] = q[k + 1]
		}
	}
	for w, k in q do if w >> 12 >= 14 {
		to := k + 1 + int(i8(w & 255))
		if to < 0 || to >= N do return p // jumps out of the program
	}
	return
}

main :: proc() {
	island, _ := strconv.parse_int(os.args[2])
	tries, _ := strconv.parse_int(os.args[3])
	rng := th.Rng{u64(island) * 77 + 5}
	code, _ := th.assemble(th.QUIET)
	start := unpack(code)
	best, kept := start, 0
	seeds: [6]u64
	score: [6]int
	for tried in 0 ..< tries {
		if tried % 150 == 0 do for &s, k in seeds {
			s = th.next(&rng)
			score[k] = harm(best, s)
		}
		q := mutate(best, &rng)
		got: [6]int
		a, b := 0, 0
		for s, k in seeds {
			got[k] = harm(q, s)
			a += score[k]
			b += got[k]
			if b + 60 < a do break // clearly worse
		}
		if b + 60 >= a && b >= a && q != best {
			best, score = q, got
			kept += 1
		}
	}
	was, is := 0, 0
	for s in u64(9000) ..< 9030 {
		was += harm(start, s)
		is += harm(best, s)
	}
	fmt.printfln("tried %d, kept %d, broken cells of 1,000: %d before, %d after", tries, kept, was / 30, is / 30)
	names := [th.Op]string{.Rest = "rest", .Set = "set", .Inc = "inc", .Get = "get", .Put = "put", .Byte = "byte", .Add = "add", .Sub = "sub", .And = "and", .Or = "or", .Xor = "xor", .Shr = "shr", .Shl = "shl", .Less = "less", .Jz = "jz", .Jnz = "jnz"}
	b: strings.Builder
	for w, k in best {
		op, a := th.Op(w >> 12), w >> 8 & 15
		fmt.sbprintf(&b, "l%d: %s", k, names[op])
		#partial switch op {
		case .Rest:
		case .Set: fmt.sbprintf(&b, " r%d %d", a, w & 255)
		case .Inc: fmt.sbprintf(&b, " r%d %d", a, i8(w & 255))
		case .Jz, .Jnz: fmt.sbprintf(&b, " r%d l%d", a, k + 1 + int(i8(w & 255)))
		case: fmt.sbprintf(&b, " r%d r%d r%d", a, w >> 4 & 15, w & 15)
		}
		fmt.sbprintln(&b)
	}
	if os.write_entire_file(os.args[1], transmute([]u8)strings.to_string(b)) != nil do os.exit(1)
}
