package mimesis

import al "../../act_law-a004/src"
import "core:math/bits"

DOUBTS :: 2048 // fresh pokes against the finished copy
TRY_ALL :: 14 // up to so many wires in, every input is tried
ROUNDS :: 4 // times the doubter may send the learner back
MOST_POKES :: 1 << 28 // for one table

// Everything Mimesis thinks with. Large; the caller keeps it.
Mind :: struct {
	dice:       Dice,
	most_pokes: int,
	pool:       Pool,
	draft:      Draft,
	pairs:      [2016][2]u64,
	table:      [1 << FEW]u8,
	work:       [2081]u64,
	runs:       [64][2 * LOOK + 1]u64,
	space:      Space,
	scholar:    Scholar,
	ecology:    al.Ecology,
	ledger:     al.Ledger,
	obs:        [al.CAP]al.Obs,
}

GREET_WALKS :: 4
GREET_STEPS :: 16

// Learns the tile in the box into `out`. `old` are masks learned before; none is needed.
meet :: proc "contextless" (m: ^Mind, b: ^Box, out: ^Mask, seed: u32, old: []^Mask = nil) {
	m.dice = dice_from(seed)
	if m.most_pokes == 0 {m.most_pokes = MOST_POKES}
	m.pool.n = 0
	b.pokes, b.wakes = 0, 0
	out^ = {}
	out.ins, out.outs = b.ins, b.outs
	all := low_bits(b.outs)

	// Four short walks, then the same pokes again with the tile woken up before each: does it remember?
	x, y: [GREET_WALKS][GREET_STEPS]u64
	for w in 0 ..< GREET_WALKS {
		wake(b)
		for t in 0 ..< GREET_STEPS {
			x[w][t] = roll64(&m.dice) & low_bits(b.ins)
			y[w][t] = poke(b, x[w][t])
		}
	}
	remembers := false
	for w in 0 ..< GREET_WALKS {
		for t in 0 ..< GREET_STEPS {
			fresh := ask(b, x[w][t])
			remembers |= fresh != y[w][t]
			pool_add(m, x[w][t], fresh)
		}
	}

	// An old acquaintance?
	for o in old {
		if o.ins != b.ins || o.outs != b.outs || sure_wires(o) != all {continue}
		same := true
		for w in 0 ..< GREET_WALKS {
			z := begin(o)
			for t in 0 ..< GREET_STEPS {same &&= answer(o, &z, x[w][t]) == y[w][t]}
		}
		if !same {continue}
		out^ = o^
		out.doubts, out.mistakes, out.doubt_pokes = 0, {}, 0
		out.borrowed = b.outs
		out.learn = b.pokes
		if wrong, _ := doubt(m, b, out, all); wrong == 0 {return}
		out^ = {}
		out.ins, out.outs = b.ins, b.outs
		break
	}

	if !remembers {
		m.draft.n = 0
		want, left := all, u64(0)
		wrong: u64
		for round in 0 ..< ROUNDS {
			got: int
			left, got = learn_formulas(m, b, &m.draft, want, old)
			out.borrowed += got
			settle(m, out, left)
			if left != 0 && b.ins == 14 && learn_numbers(m, b, out) {
				doubt(m, b, out, all)
				return
			}
			wrong, remembers = doubt(m, b, out, all &~ left)
			wrong &= all &~ left
			if remembers {break}
			if wrong == 0 {return}
			if round == ROUNDS - 1 {return}
			want = wrong | left
		}
	}
	// It remembers.
	out.borrowed = 0
	if adds_up(m, b) && learn_odd_even(m, b, out) {
		if wrong, _ := doubt(m, b, out, all); wrong == 0 {return}
	}
	if b.ins <= 8 {
		sound := learn_machine(m, b, out)
		out.doubt_pokes = m.scholar.tested
		doubt(m, b, out, all if sound else 0)
		return
	}
	m.draft.n = 0
	settle(m, out, all)
	doubt(m, b, out, 0)
}

// Puts the drafts into the mask. A wire without one becomes whatever it mostly was.
@(private)
settle :: proc "contextless" (m: ^Mind, out: ^Mask, left: u64) {
	d := &m.draft
	out.kind = .FORMULAS
	n := 0
	for w in 0 ..< out.outs {
		out.from[w] = n
		if left >> uint(w) & 1 == 0 {
			terms := d.terms[d.from[w]:d.to[w]]
			copy(out.terms[n:], terms)
			n += len(terms)
			continue
		}
		on := 0
		for y in m.pool.y[:m.pool.n] {on += int(y >> uint(w) & 1)}
		if 2 * on > m.pool.n && n < MAX_TERMS {
			out.terms[n] = 0
			n += 1
		}
	}
	out.from[out.outs] = n
}

// The other half of Mimesis: it only wants to prove the copy wrong. Walks beside the copy and counts mistakes per wire. Pokes
// are random, nearly empty, close to the last one, or made from the tile's own last answer, because some tiles only do
// something special near their own kind of pattern. `learned` are the wires that may become SURE.
@(private)
doubt :: proc "contextless" (m: ^Mind, b: ^Box, c: ^Mask, learned: u64) -> (wrong: u64, remembers: bool) {
	d := &m.dice
	before := b.pokes
	c.mistakes, c.doubts, c.all_tried = {}, 0, false
	note :: proc "contextless" (c: ^Mask, off: u64) {
		c.doubts += 1
		for left := off; left != 0; left &= left - 1 {c.mistakes[bits.count_trailing_zeros(left)] += 1}
	}
	in_mask := low_bits(b.ins)
	last_x, last_y := u64(0), u64(0)
	for c.doubts < DOUBTS {
		wake(b)
		z := begin(c)
		steps := 1 + below(d, 64) // a range asks its end again on every pass
		for _ in 0 ..< steps {
			x: u64
			switch below(d, 8) {
			case 0 ..= 3: x = roll64(d)
			case 4: x = few_bits(d, b.ins, 4)
			case 5: x = last_x ~ few_bits(d, b.ins, 3)
			case 6: x = last_y ~ few_bits(d, b.ins, 3)
			case: // dark, all lit, nearly all lit, or its own last answer
				switch below(d, 4) {
				case 0: x = 0
				case 1: x = in_mask
				case 2: x = in_mask ~ few_bits(d, b.ins, 3)
				case: x = last_y
				}
			}
			x &= in_mask
			y := poke(b, x)
			off := y ~ answer(c, &z, x)
			note(c, off)
			wrong |= off
			last_x, last_y = x, y
			if off != 0 && c.kind == .FORMULAS {
				fresh := ask(b, x)
				none := u64(0)
				remembers |= fresh != y
				if (fresh ~ answer(c, &none, x)) & learned != 0 {pool_add(m, x, fresh)}
				break
			}
		}
	}
	if (c.kind == .FORMULAS || c.kind == .NUMBERS) && b.ins <= TRY_ALL && !remembers {
		for x in 0 ..< u64(1) << uint(b.ins) {
			none := u64(0)
			y := ask(b, x)
			off := y ~ answer(c, &none, x)
			note(c, off)
			wrong |= off
			if off & learned != 0 {pool_add(m, x, y)}
		}
		c.all_tried = true
	}
	for w in 0 ..< c.outs {
		if c.mistakes[w] == 0 && learned >> uint(w) & 1 == 1 {
			c.verdict[w] = .SURE
		} else {
			c.verdict[w] = .GUESS if 8 * c.mistakes[w] <= c.doubts else .CANNOT
		}
	}
	c.doubt_pokes += b.pokes - before
	c.learn = b.pokes - c.doubt_pokes
	return
}

@(private)
few_bits :: proc "contextless" (d: ^Dice, n, most: int) -> (x: u64) {
	count := 1 + below(d, most)
	for _ in 0 ..< count {x ~= 1 << uint(below(d, n))}
	return
}

// Tiles that work with numbers: act_law-a004 looks for laws in 512 answers.
@(private)
learn_numbers :: proc "contextless" (m: ^Mind, b: ^Box, out: ^Mask) -> bool {
	pool_grow(m, b, al.CAP)
	for i in 0 ..< al.CAP {
		m.obs[i] = obs_of(m.pool.x[i])
		m.obs[i].y = i32(m.pool.y[i] << uint(64 - b.outs) >> 32) >> uint(32 - b.outs) if b.outs <= 32 else i32(m.pool.y[i])
	}
	m.ecology, m.ledger = {}, {}
	e := &m.ecology
	al.observe(e, m.obs[:])
	al.discover(e, &m.ledger)
	al.refine_pairs(e, &m.ledger)
	if e.n_active == 0 || al.resid_l1(e) != 0 {return false}
	out.kind, out.n_laws, out.laws = .NUMBERS, e.n_active, e.active
	for i in 1 ..< out.n_laws {
		for k := i; k > 0 && transmute(u64)out.laws[k] < transmute(u64)out.laws[k - 1]; k -= 1 {
			out.laws[k], out.laws[k - 1] = out.laws[k - 1], out.laws[k]
		}
	}
	return true
}
