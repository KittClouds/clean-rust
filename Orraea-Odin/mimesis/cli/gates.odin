// The pass marks of GATES.md. Counts and faces go into the result file under a name; everything can be replayed from seeds.
package main

import bx "../boxes"
import mi "../src"
import "../cold"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"
import "core:sync"
import "core:thread"

WORKERS :: 6
SEED :: u32(#config(SEED, 0x4D49_0100)) // the pilots used others

Report :: struct {
	b:       strings.Builder,
	failed:  int,
	checks:  int,
	records: [cold.MAX_RECORDS]cold.Receipt,
	n:       int,
	root:    u64,
}

put :: proc(r: ^Report, name: string, v: int) {fmt.sbprintf(&r.b, ",\n  \"%s\": %d", name, v)}
check :: proc(r: ^Report, ok: bool, what: string) {
	r.checks += 1
	if !ok {
		r.failed += 1
		if r.failed <= 20 {fmt.printfln("  FAILED %s", what)}
	}
}
gate :: proc(r: ^Report, name: string, was: int, text: string) {
	fmt.printfln("%s %s  %s", name, "PASS" if r.failed == was else "FAIL", text)
}
seal :: proc(r: ^Report, q: cold.Receipt) {
	q := q
	q.magic, q.epoch = cold.RECEIPT_MAGIC, u32(r.n + 1)
	q.root = cold.chain_root(r.root, &q)
	r.root = q.root
	r.records[r.n] = q
	r.n += 1
}
seed_of :: proc "contextless" (gate, a, b: int) -> u32 {
	h := mi.fold(u64(SEED), u64(gate))
	return u32(mi.fold(mi.fold(h, u64(a)), u64(b)))
}
count_ones :: proc(w: u64) -> (n: int) {
	for left := w; left != 0; left &= left - 1 {n += 1}
	return
}
middle :: proc(v: []int) -> int {
	slice.sort(v)
	return v[len(v) >> 1]
}

// Runs f(0), f(1), ... on a few threads, each with a mind and a mask of its own.
Desk :: struct {
	mind: mi.Mind,
	mask: mi.Mask,
	wild: bx.Wild,
	truth: ^Gather,
}
Gather :: struct {
	next, n: int,
	f:    proc(d: ^Desk, i: int),
	data: rawptr,
}
spread :: proc(n: int, data: rawptr, f: proc(d: ^Desk, i: int)) {
	work := Gather{n = n, f = f, data = data}
	threads: [WORKERS]^thread.Thread
	for &th in threads {
		th = thread.create_and_start_with_poly_data(&work, proc(work: ^Gather) {
			d := new(Desk)
			defer free(d)
			d.truth = work
			for i := sync.atomic_add(&work.next, 1); i < work.n; i = sync.atomic_add(&work.next, 1) {work.f(d, i)}
		})
	}
	for th in threads {
		thread.join(th)
		thread.destroy(th)
	}
}

N :: len(bx.MAKES)
House :: struct {
	shelf:   [N]bx.Shelf,
	mask:    [N]mi.Mask,
	sample:  [N]mi.Sample,
	missed:  [N][64]int, // fresh pokes each wire of the copy got wrong
	fresh:   [N]int,
	whole:   [N]int, // 1: every state reached together was compared and is right, 0: a difference, -1: not tried
	pairs:   [N]int,
	faces:   [N][8]u64,
	sures:   [N][8]u64,
	pokes:   [N][8]int,
}

// ---- G0: no heap ----
run_g0 :: proc(r: ^Report, h: ^House, track: ^mem.Tracking_Allocator) {
	was := r.failed
	d := new(Desk)
	defer free(d)
	before := track.total_allocation_count
	for k in ([5]int{0, 9, 28, 29, 34}) {mi.meet(&d.mind, &h.shelf[k].box, &d.mask, 1)}
	used := int(track.total_allocation_count - before)
	check(r, used == 0, "G0 heap")
	put(r, "g0.allocations", used)
	gate(r, "MI-G0", was, fmt.tprintf("allocations while meeting five tiles: %d; a mask is %d KiB, a mind %d KiB", used, size_of(mi.Mask) >> 10, size_of(mi.Mind) >> 10))
}

// Walks the tile and its copy through every pair of states they can reach together.
Pair :: struct {now: bx.Inside, z: u64}
walk_all :: proc(s: ^bx.Shelf, m: ^mi.Mask) -> (right: bool, pairs: int) {
	seen: map[Key]bool
	defer delete(seen)
	Key :: struct {a, b: u64, tip: [3]u64, proto: [4]i32, z: u64}
	key :: proc(p: ^Pair) -> Key {
		t := &p.now.tip
		o := &p.now.proto
		return {p.now.a, p.now.b, {t.gtp_islands, u64(t.tip_len) | u64(t.gtp_cap) << 8, u64(t.mode) | u64(t.rescued) << 8}, {o.a, o.res_a, o.ab, o.res_ab}, p.z}
	}
	line: [dynamic]Pair
	defer delete(line)
	mi.wake(&s.box)
	append(&line, Pair{s.now, mi.begin(m)})
	seen[key(&line[0])] = true
	for i := 0; i < len(line); i += 1 {
		for x in 0 ..< u64(1) << uint(m.ins) {
			p := line[i]
			s.now = p.now
			if mi.poke(&s.box, x) != mi.answer(m, &p.z, x) {return false, len(line)}
			p.now = s.now
			at := key(&p)
			if at not_in seen {
				seen[at] = true
				append(&line, p)
			}
			if len(line) > 1 << 20 {return false, len(line)}
		}
	}
	return true, len(line)
}

// ---- G1, G2: the tiles of the house ----
run_g1 :: proc(r: ^Report, h: ^House, short: bool) {
	was := r.failed
	spread(N, h, proc(d: ^Desk, i: int) {
		h := (^House)(d.truth.data)
		s, m := &h.shelf[i], &h.mask[i]
		mi.meet(&d.mind, &s.box, m, seed_of(1, i, 0))
		// Pokes it never practised on. A machine is also followed through all of its states.
		dice := mi.dice_from(seed_of(1, i, 1))
		all := m.kind == .FORMULAS && m.ins <= 16
		n := 1 << uint(m.ins) if all else 1 << 16
		z := mi.begin(m)
		mi.wake(&s.box)
		for k in 0 ..< n {
			if !all && mi.below(&dice, 256) == 0 || all {
				z = mi.begin(m)
				mi.wake(&s.box)
			}
			x := u64(k) if all else mi.roll64(&dice)
			off := mi.poke(&s.box, x) ~ mi.answer(m, &z, x)
			for w in 0 ..< m.outs {h.missed[i][w] += int(off >> uint(w) & 1)}
		}
		h.fresh[i], h.whole[i] = n, -1
		if m.kind == .MACHINE && m.checked {
			right, pairs := walk_all(s, m)
			h.whole[i], h.pairs[i] = int(right), pairs
		}
	})
	sure_all, guess_all, cannot_all, tiles_whole := 0, 0, 0, 0
	for make, i in bx.MAKES {
		m := &h.mask[i]
		n: [mi.Verdict]int
		sure_wrong, worst := 0, 0
		for w in 0 ..< m.outs {
			n[m.verdict[w]] += 1
			if m.verdict[w] == .SURE {sure_wrong += h.missed[i][w]}
			if m.verdict[w] == .GUESS {worst = max(worst, h.missed[i][w])}
		}
		if make.sort != .TRAP {
			check(r, sure_wrong == 0, fmt.tprintf("G1 %s: sure and wrong", make.name))
			check(r, h.whole[i] != 0, fmt.tprintf("G1 %s: a state is wrong", make.name))
		}
		if make.sort == .TILE {
			sure_all += n[.SURE]
			guess_all += n[.GUESS]
			cannot_all += n[.CANNOT]
			tiles_whole += int(n[.SURE] == m.outs)
		}
		size := m.states if m.kind == .MACHINE else m.memory if m.kind == .ODD_EVEN else m.n_laws if m.kind == .NUMBERS else m.from[m.outs]
		face := mi.face(m)
		fmt.sbprintf(&r.b, ",\n  \"tile.%d\": [%d, %d, %d, %d, %d, %d, %d, %d, %d, %d, %d, \"%016x\"]", i, m.ins, m.outs, int(m.kind), n[.SURE], n[.GUESS], n[.CANNOT], size, m.learn, m.doubt_pokes, sure_wrong, worst, face)
		seal(r, {gate = 1, kind = u8(m.kind), sure = u8(n[.SURE]), guess = u8(n[.GUESS]), face = face, tried = u32(h.fresh[i]), good = u32(size), wrong = u32(sure_wrong), learn = u32(m.learn), doubt = u32(m.doubt_pokes), number = u32(i), extra = u64(h.pairs[i])})
	}
	texts := [?]string{"sum", "adds", "table", "laws"}
	gate(r, "MI-G1", was, fmt.tprintf("copies against the tiles on fresh pokes; of the tiles' %d wires %d sure, %d guessed, %d given up; sure and wrong: %s", sure_all + guess_all + cannot_all, sure_all, guess_all, cannot_all, "none" if r.failed == was else "SOME"))
	put(r, "g1.tiles_whole", tiles_whole)
	if short {return}
	for make, i in bx.MAKES {
		m := &h.mask[i]
		n: [mi.Verdict]int
		worst := 0
		for w in 0 ..< m.outs {
			n[m.verdict[w]] += 1
			if m.verdict[w] == .GUESS {worst = max(worst, h.missed[i][w])}
		}
		size := m.states if m.kind == .MACHINE else m.memory if m.kind == .ODD_EVEN else m.n_laws if m.kind == .NUMBERS else m.from[m.outs]
		fmt.printfln("  %-39s %2d>%2d %-5s %5d  sure %2d guess %2d no %2d  pokes %7d + %8d%s", make.name, m.ins, m.outs, texts[int(m.kind)], size, n[.SURE], n[.GUESS], n[.CANNOT], m.learn, m.doubt_pokes, fmt.tprintf("  all %d states right", h.pairs[i]) if h.whole[i] == 1 else fmt.tprintf("  guesses wrong up to %d of %d", worst, h.fresh[i]) if worst > 0 else "")
	}
}

run_g2 :: proc(r: ^Report, h: ^House, short: bool) {
	was := r.failed
	twins := 0
	for make, i in bx.MAKES {
		if make.sort != .OTHER_HANDS {continue}
		twins += 1
		check(r, mi.face(&h.mask[i]) == mi.face(&h.mask[make.same_as]), fmt.tprintf("G2 %s: another face than its twin", make.name))
	}
	// Eight Mimeses with other dice; two when short.
	turns := 2 if short else 8
	spread(N * turns, h, proc(d: ^Desk, i: int) {
		h := (^House)(d.truth.data)
		k, turn := i % N, i / N
		if h.whole[k] < 0 && h.mask[k].kind == .MACHINE {return} // the tip with islands, a guess
		s := new(bx.Shelf)
		defer free(s)
		s^ = h.shelf[k]
		s.box.inside = s
		mi.meet(&d.mind, &s.box, &d.mask, seed_of(2, k, turn))
		h.faces[k][turn], h.sures[k][turn], h.pokes[k][turn] = mi.face(&d.mask), mi.sure_wires(&d.mask), d.mask.learn
	})
	steady, others := 0, 0
	for make, k in bx.MAKES {
		if make.sort == .TRAP || h.whole[k] < 0 && h.mask[k].kind == .MACHINE {continue}
		same := true
		for turn in 0 ..< turns {same &&= h.faces[k][turn] == mi.face(&h.mask[k])}
		steady += int(same)
		others += 1
		check(r, same, fmt.tprintf("G2 %s: other dice, other face", make.name))
	}
	// Different behaviour, different faces.
	alike := 0
	for a, i in bx.MAKES {
		if a.sort != .TILE || mi.sure_wires(&h.mask[i]) != mi.low_bits(a.outs) {continue}
		for b, k in bx.MAKES[:i] {
			if b.sort != .TILE || mi.face(&h.mask[i]) != mi.face(&h.mask[k]) {continue}
			alike += 1
			fmt.printfln("  the same tile twice: %s (%s) and %s (%s)", b.name, b.from, a.name, a.from)
			put(r, fmt.tprintf("g2.alike.%d.%d", k, i), 1)
		}
	}
	put(r, "g2.steady", steady)
	put(r, "g2.others", others)
	gate(r, "MI-G2", was, fmt.tprintf("%d pairs that do the same but are made differently: one face each. %d learners with other dice: the same face for %d of %d boxes. Tiles found twice in the house: %d", twins, turns, steady, others, alike))
}

// ---- G3: tiles nobody designed ----
Drawn :: struct {
	kind:  bx.Wild_Kind,
	seed:  u32,
	whole: bool, // every wire sure
	right: bool, // and the copy is the tile
	wrong: int, // sure wires that are not right
	sure, outs: int,
	learn: int,
	face:  u64,
	size:  int,
}

// Whether every sure wire of the copy is right, decided from the truth and not from pokes where that is possible.
judge :: proc(w: ^bx.Wild, m: ^mi.Mask, seed: u32) -> (wrong: int) {
	sure := mi.sure_wires(m)
	#partial switch w.kind {
	case .ODD_EVEN, .FEW_WIRES, .PAIRS:
		if m.kind != .FORMULAS {return count_ones(sure)}
		for i in 0 ..< w.k {
			if sure >> uint(i) & 1 == 0 {continue}
			t := w.term[i][:w.size[i]]
			slice.sort(t)
			wrong += int(!slice.equal(t, m.terms[m.from[i]:m.from[i + 1]]))
		}
	case .MACHINE:
		if m.kind != .MACHINE && m.kind != .ODD_EVEN && m.kind != .FORMULAS {return count_ones(sure)}
		seen: map[[2]u64]bool
		defer delete(seen)
		line: [dynamic][2]u64
		defer delete(line)
		append(&line, [2]u64{0, mi.begin(m)})
		seen[line[0]] = true
		off := u64(0)
		for i := 0; i < len(line); i += 1 {
			for x in 0 ..< u64(1) << uint(w.n) {
				p := line[i]
				w.z = p[0]
				off |= mi.poke(&w.box, x) ~ mi.answer(m, &p[1], x)
				p[0] = w.z
				if p not_in seen {
					seen[p] = true
					append(&line, p)
				}
			}
		}
		wrong = count_ones(off & sure)
	case .NUMBERS:
		off := u64(0)
		for x in 0 ..< u64(1) << 14 {
			z := mi.begin(m)
			off |= mi.ask(&w.box, x) ~ mi.answer(m, &z, x)
		}
		wrong = count_ones(off & sure)
	case .ADDING_MEMORY, .SCRAMBLER:
		dice := mi.dice_from(seed)
		off := u64(0)
		for _ in 0 ..< 64 {
			z := mi.begin(m)
			mi.wake(&w.box)
			for _ in 0 ..< 256 {
				x := mi.roll64(&dice) & mi.low_bits(w.n)
				off |= mi.poke(&w.box, x) ~ mi.answer(m, &z, x)
			}
		}
		wrong = count_ones(off & sure)
	}
	return
}

run_g3 :: proc(r: ^Report, short: bool) {
	was := r.failed
	EACH := 12 if short else 200
	drawn := make([]Drawn, 7 * EACH)
	defer delete(drawn)
	for &t, i in drawn {t.kind, t.seed = bx.Wild_Kind(i / EACH), seed_of(3, i / EACH, i % EACH)}
	spread(len(drawn), raw_data(drawn), proc(d: ^Desk, i: int) {
		t := &([^]Drawn)(d.truth.data)[i]
		bx.draw_wild(&d.wild, t.kind, t.seed)
		m := &d.mask
		mi.meet(&d.mind, &d.wild.box, m, t.seed ~ 0x5555_5555)
		t.sure, t.outs = count_ones(mi.sure_wires(m)), m.outs
		t.whole = t.sure == t.outs
		t.learn = m.learn
		t.wrong = judge(&d.wild, m, t.seed ~ 0x3333_3333)
		t.right = t.whole && t.wrong == 0
		t.face = mi.face(m)
		t.size = m.states if m.kind == .MACHINE else m.memory if m.kind == .ODD_EVEN else m.from[m.outs]
	})
	names := [bx.Wild_Kind]string {
		.ODD_EVEN = "odd or even",
		.FEW_WIRES = "two to six wires, any way",
		.PAIRS = "sums of products of two",
		.ADDING_MEMORY = "memory that adds",
		.MACHINE = "2 to 64 states",
		.NUMBERS = "one or two number laws",
		.SCRAMBLER = "scrambler",
	}
	total_wrong := 0
	for kind in bx.Wild_Kind {
		part := drawn[int(kind) * EACH:][:EACH]
		right, wrong, sure, outs := 0, 0, 0, 0
		learn := make([]int, EACH)
		defer delete(learn)
		digest := u64(0)
		fmt.sbprintf(&r.b, ",\n  \"wild.%v\": [", kind)
		for t, i in part {
			right += int(t.right)
			wrong += t.wrong
			sure += t.sure
			outs += t.outs
			learn[i] = t.learn
			digest = mi.fold(digest, t.face)
			fmt.sbprintf(&r.b, "%s%d, %d, %d, \"%016x\"", ", " if i > 0 else "", t.seed, t.sure, t.wrong, t.face)
		}
		fmt.sbprint(&r.b, "]")
		total_wrong += wrong
		mid := middle(learn)
		fmt.printfln("  %-26s learned whole and right %3d of %d, wires sure %d of %d, sure and wrong %d; pokes to learn, middle %d", names[kind], right, EACH, sure, outs, wrong, mid)
		need := EACH * 98 / 100
		#partial switch kind {
		case .NUMBERS: need = EACH * 75 / 100
		case .SCRAMBLER:
			need = 0
			check(r, sure == 0, "G4 sure of a scrambler")
		}
		check(r, right >= need, fmt.tprintf("G3 %s: too few", names[kind]))
		seal(r, {gate = 3, kind = u8(kind), face = digest, tried = u32(EACH), good = u32(right), wrong = u32(wrong), learn = u32(mid), number = u32(sure), extra = u64(outs)})
	}
	check(r, total_wrong == 0, "G3 sure and wrong")
	gate(r, "MI-G3", was, fmt.tprintf("%d tiles drawn at random; wires it was sure of and got wrong: %d", len(drawn), total_wrong))
}

// ---- G4: where it is fooled ----
run_g4 :: proc(r: ^Report, h: ^House) {
	was := r.failed
	FROM, TO, EACH :: 4, 16, 200
	Trap :: struct {fooled, proud: [TO + 1][EACH]bool, pokes: [TO + 1][EACH]int}
	q := new(Trap)
	defer free(q)
	spread((TO - FROM + 1) * EACH, q, proc(d: ^Desk, i: int) {
		q := (^Trap)(d.truth.data)
		k, n := FROM + i / EACH, i % EACH
		bx.draw_wild(&d.wild, .ODD_EVEN, seed_of(4, 0, n))
		d.wild.flaw, d.wild.key = k, seed_of(4, k, n)
		mi.meet(&d.mind, &d.wild.box, &d.mask, seed_of(4, k + 100, n))
		q.fooled[k][n], q.pokes[k][n] = d.mask.verdict[0] == .SURE, d.mask.learn + d.mask.doubt_pokes
		q.proud[k][n] = q.fooled[k][n] && d.mask.mistakes[0] != 0
	})
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	for k in FROM ..= TO {
		n := 0
		for f in q.fooled[k] {n += int(f)}
		for proud in q.proud[k] {check(r, !proud, "G4 sure of a wire on which it saw a mistake")}
		mid := middle(q.pokes[k][:])
		put(r, fmt.tprintf("g4.fooled.%d", k), n)
		put(r, fmt.tprintf("g4.pokes.%d", k), mid)
		fmt.sbprintf(&b, "  1 in %d: %d;", 1 << uint(k), n)
		if k <= 7 {check(r, n == 0, "G4 a common flaw was missed")}
		if k == 16 {check(r, n >= EACH * 9 / 10, "G4 a rare flaw cannot be seen so often")}
		seal(r, {gate = 4, number = u32(k), tried = EACH, good = u32(EACH - n), wrong = u32(n), doubt = u32(mid)})
	}
	secret, sleeper := mi.sure_wires(&h.mask[43]) & 1, mi.sure_wires(&h.mask[44]) & 1
	put(r, "g4.secret_fools", int(secret))
	put(r, "g4.sleeper_fools", int(sleeper))
	gate(r, "MI-G4", was, fmt.tprintf("a tile that lies on a few inputs; times of %d it was fooled:%s", EACH, strings.to_string(b)))
}

// ---- G5: what an old mask is worth ----
Family :: struct {
	changed:         int,
	alone, helped:   int, // pokes to learn
	stranger_alone, stranger_helped: int,
	borrowed, stranger_borrowed: int,
	listens, stranger_listens: int, // with the parent
	right:           bool,
	speaks, stranger_speaks: int, // chance, in powers of two
	own:             int,
}
run_g5 :: proc(r: ^Report) {
	was := r.failed
	EACH :: 200
	q := make([]Family, EACH)
	defer delete(q)
	spread(EACH, raw_data(q), proc(d: ^Desk, i: int) {
		f := &([^]Family)(d.truth.data)[i]
		Room :: struct {
			parent, child: bx.Wild,
			book: [8]mi.Mask, // the parent's mask and seven strangers'
			sa, sb: mi.Sample,
		}
		o := new(Room)
		defer free(o)
		old: [8]^mi.Mask
		for &m, k in o.book {
			bx.draw_parent(&d.wild, seed_of(5, i, k))
			if k == 0 {o.parent = d.wild}
			mi.meet(&d.mind, &d.wild.box, &m, seed_of(5, i, 50 + k))
			old[k] = &m
		}
		f.changed = i % 17
		bx.draw_child(&o.child, &o.parent, f.changed, seed_of(5, i, 20))
		mi.meet(&d.mind, &o.child.box, &d.mask, seed_of(5, i, 21))
		f.alone = d.mask.learn
		alone := mi.face(&d.mask)
		mi.meet(&d.mind, &o.child.box, &d.mask, seed_of(5, i, 22), old[:])
		f.helped, f.borrowed = d.mask.learn, d.mask.borrowed
		f.right = alone == mi.face(&d.mask) && mi.sure_wires(&d.mask) == mi.low_bits(24)
		mi.sample_of(&o.book[0], &o.sa, 5)
		mi.sample_of(&d.mask, &o.sb, 6)
		f.listens = mi.kin_of(&d.mask, &o.book[0], &o.sb, &o.sa).listens
		// A stranger, with the same old masks at hand
		bx.draw_parent(&d.wild, seed_of(5, i, 30))
		mi.meet(&d.mind, &d.wild.box, &d.mask, seed_of(5, i, 31))
		f.stranger_alone = d.mask.learn
		alone = mi.face(&d.mask)
		mi.meet(&d.mind, &d.wild.box, &d.mask, seed_of(5, i, 32), old[:])
		f.stranger_helped, f.stranger_borrowed = d.mask.learn, d.mask.borrowed
		f.right &&= alone == mi.face(&d.mask)
		mi.sample_of(&d.mask, &o.sb, 7)
		f.stranger_listens = mi.kin_of(&d.mask, &o.book[0], &o.sb, &o.sa).listens
		// Answers that obey the same laws
		words: [3][12]u64
		dice := mi.dice_from(seed_of(5, i, 40))
		for &w in words {for &v in w {v = mi.roll64(&dice) & mi.low_bits(bx.SPEAKERS)}}
		f.own = i % 9
		bx.draw_speaker(&d.wild, &words[0], 0, seed_of(5, i, 41))
		mi.meet(&d.mind, &d.wild.box, &o.book[0], seed_of(5, i, 42))
		mi.sample_of(&o.book[0], &o.sa, 8)
		for turn in 0 ..< 2 {
			bx.draw_speaker(&d.wild, &words[turn], f.own, seed_of(5, i, 43 + turn))
			mi.meet(&d.mind, &d.wild.box, &d.mask, seed_of(5, i, 45 + turn))
			mi.sample_of(&d.mask, &o.sb, 9)
			chance := mi.kin_of(&d.mask, &o.book[0], &o.sb, &o.sa).chance
			if turn == 0 {f.speaks = chance} else {f.stranger_speaks = chance}
		}
	})
	kin_heard, stranger_heard, kin_spoke, stranger_spoke, wrong, kin_of_few := 0, 0, 0, 0, 0, 0
	close_alone, close_helped, far_alone, far_helped := make([dynamic]int), make([dynamic]int), make([dynamic]int), make([dynamic]int)
	defer {
		delete(close_alone)
		delete(close_helped)
		delete(far_alone)
		delete(far_helped)
	}
	fmt.sbprint(&r.b, ",\n  \"g5\": [")
	digest := u64(0)
	for f, i in q {
		wrong += int(!f.right)
		if f.changed <= 14 { // at least two wires in common
			kin_of_few += 1
			kin_heard += int(f.listens >= 2)
		}
		stranger_heard += int(f.stranger_listens >= 2)
		kin_spoke += int(f.speaks >= 20)
		stranger_spoke += int(f.stranger_speaks >= 20)
		if f.changed <= 4 {
			append(&close_alone, f.alone)
			append(&close_helped, f.helped)
		}
		append(&far_alone, f.stranger_alone)
		append(&far_helped, f.stranger_helped)
		fmt.sbprintf(&r.b, "%s%d, %d, %d, %d, %d, %d, %d, %d, %d", ", " if i > 0 else "", f.changed, f.alone, f.helped, f.listens, f.stranger_alone, f.stranger_helped, f.stranger_listens, f.speaks, f.stranger_speaks)
		for v in ([4]int{f.alone, f.helped, f.listens, f.speaks}) {digest = mi.fold(digest, u64(v))}
	}
	fmt.sbprint(&r.b, "]")
	a, b, c, e := middle(close_alone[:]), middle(close_helped[:]), middle(far_alone[:]), middle(far_helped[:])
	check(r, wrong == 0, "G5 an old mask led it astray")
	check(r, 3 * b < 2 * a, "G5 a parent should save a third of the pokes")
	check(r, e * 100 <= c * 105, "G5 strangers' masks cost too much")
	check(r, kin_heard * 100 >= kin_of_few * 98, "G5 relatives by formula")
	check(r, stranger_heard * 100 <= EACH * 2, "G5 strangers by formula")
	check(r, kin_spoke * 100 >= EACH * 98, "G5 relatives by law")
	check(r, stranger_spoke * 100 <= EACH * 2, "G5 strangers by law")
	for v, i in ([10]int{a, b, c, e, kin_heard, kin_of_few, stranger_heard, kin_spoke, stranger_spoke, wrong}) {put(r, fmt.tprintf("g5.sum.%d", i), v)}
	seal(r, {gate = 5, face = digest, tried = EACH, good = u32(kin_heard), wrong = u32(stranger_heard), learn = u32(a), doubt = u32(b), number = u32(kin_spoke), extra = u64(stranger_spoke)})
	gate(r, "MI-G5", was, fmt.tprintf("pokes to learn a child that has at least 12 of 16 formulas from a known parent: %d without old masks, %d with; a stranger: %d and %d. Relatives known by their formulas %d of %d, by the laws of their answers %d of %d; strangers taken for relatives %d and %d", a, b, c, e, kin_heard, kin_of_few, kin_spoke, EACH, stranger_heard, stranger_spoke))
}

// ---- G6: who is related in this house ----
Link :: struct {a, b, listens, chance, judges: int}
run_g6 :: proc(r: ^Report, h: ^House) {
	was := r.failed
	for i in 0 ..< N {mi.sample_of(&h.mask[i], &h.sample[i], 6)}
	// How near is each tile to the plainest things with as many wires?
	Yard :: struct {listens, chance, judges: [N]int, h: ^House}
	y := new(Yard)
	defer free(y)
	y.h = h
	spread(N, y, proc(d: ^Desk, i: int) {
		y := (^Yard)(d.truth.data)
		m := &y.h.mask[i]
		s := new(mi.Sample)
		defer free(s)
		for which in 0 ..< bx.PLAINS {
			bx.draw_plain(&d.wild, which, m.ins, m.outs)
			mi.meet(&d.mind, &d.wild.box, &d.mask, 1)
			mi.sample_of(&d.mask, s, 7)
			k := mi.kin_of(m, &d.mask, &y.h.sample[i], s)
			y.listens[i], y.chance[i] = max(y.listens[i], k.listens), max(y.chance[i], k.chance)
			for ins in ([4]int{3, 8, 14, 32}) {
				bx.draw_plain(&d.wild, which, min(ins, m.ins), m.ins)
				mi.meet(&d.mind, &d.wild.box, &d.mask, 1)
				mi.sample_of(&d.mask, s, 7)
				y.judges[i] = max(y.judges[i], mi.kin_of(m, &d.mask, &y.h.sample[i], s).judges)
			}
		}
	})
	raw, kept := 0, 0
	for a, i in bx.MAKES {
		if a.sort != .TILE {continue}
		for b, k in bx.MAKES {
			if b.sort != .TILE || i == k {continue}
			kin := mi.kin_of(&h.mask[i], &h.mask[k], &h.sample[i], &h.sample[k])
			heard, spoke, judged := kin.listens >= 2 && i < k, kin.chance >= 20 && i < k, kin.judges >= 2
			raw += int(heard) + int(spoke) + int(judged)
			heard &&= kin.listens > max(y.listens[i], y.listens[k])
			spoke &&= kin.chance > max(y.chance[i], y.chance[k])
			judged &&= kin.judges > y.judges[i]
			if !heard && !spoke && !judged {continue}
			kept += int(heard) + int(spoke) + int(judged)
			if heard {fmt.printfln("  %s and %s: %d wires listen for the same (plain things: %d)", a.name, b.name, kin.listens, max(y.listens[i], y.listens[k]))}
			if spoke {fmt.printfln("  %s and %s: %d laws in common, chance 1 in 2^%d (plain things: 2^%d)", a.name, b.name, kin.laws, kin.chance, max(y.chance[i], y.chance[k]))}
			if judged {fmt.printfln("  %s falls silent on %d wires at everything %s says (plain things: %d)", a.name, kin.judges, b.name, y.judges[i])}
			fmt.sbprintf(&r.b, ",\n  \"kin.%d.%d\": [%d, %d, %d, %d]", i, k, kin.listens if heard else 0, kin.laws if spoke else 0, kin.chance if spoke else 0, kin.judges if judged else 0)
			seal(r, {gate = 6, number = u32(i << 8 | k), good = u32(kin.listens), wrong = 0, learn = u32(kin.laws), doubt = u32(kin.judges), extra = u64(kin.chance)})
		}
	}
	put(r, "g6.raw", raw)
	put(r, "g6.kept", kept)
	check(r, kept > 0, "G6 nobody is related")
	gate(r, "MI-G6", was, fmt.tprintf("relations between the house's tiles: %d at first sight, %d left when plain things are closer to neither", raw, kept))
}

// Masks and a few answers of the real tiles, for the checker.
write_masks :: proc(h: ^House, dir: string) -> bool {
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	for make, i in bx.MAKES {
		m := &h.mask[i]
		fmt.sbprintfln(&b, "TILE %d %d %d %d %016x %016x %s", i, m.ins, m.outs, int(m.kind), mi.sure_wires(m), mi.face(m), make.name)
		switch m.kind {
		case .FORMULAS:
			for w in 0 ..< m.outs {
				fmt.sbprint(&b, "W")
				for t in m.terms[m.from[w]:m.from[w + 1]] {fmt.sbprintf(&b, " %x", t)}
				fmt.sbprintln(&b)
			}
		case .ODD_EVEN:
			fmt.sbprintfln(&b, "M %d %x", m.memory, m.start)
			for w in 0 ..< m.outs {fmt.sbprintfln(&b, "R %x %x", m.reads[w], m.passes[w])}
			for t in m.turn[:m.memory] {fmt.sbprintfln(&b, "T %x", t)}
			for t in m.feeds[:m.ins] {fmt.sbprintfln(&b, "F %x", t)}
		case .MACHINE:
			fmt.sbprintfln(&b, "S %d %d", m.states, m.letters)
			for q in 0 ..< m.states {
				fmt.sbprint(&b, "Q")
				for a in 0 ..< m.letters {fmt.sbprintf(&b, " %d:%x", m.next[q * m.letters + a], m.say[q * m.letters + a])}
				fmt.sbprintln(&b)
			}
		case .NUMBERS:
			for law in m.laws[:m.n_laws] {fmt.sbprintfln(&b, "L %d %d %d %d %d %d %d", int(law.grammar), law.code, law.mask, law.m, law.lo, law.hi, law.b)}
		}
		s := &h.shelf[i]
		dice := mi.dice_from(seed_of(8, i, 0))
		mi.wake(&s.box)
		fmt.sbprint(&b, "A")
		for _ in 0 ..< 64 {
			x := mi.roll64(&dice) & mi.low_bits(m.ins)
			fmt.sbprintf(&b, " %x:%x", x, mi.poke(&s.box, x))
		}
		fmt.sbprintln(&b)
	}
	return os.write_entire_file(fmt.tprintf("%s/mimesis_masks.txt", dir), transmute([]u8)strings.to_string(b)) == nil
}

// `short` leaves the long trials out; the planted faults are tried with it.
run_gates :: proc(dir: string, track: ^mem.Tracking_Allocator, short := false) -> int {
	r := new(Report)
	defer free(r)
	strings.builder_init(&r.b)
	defer strings.builder_destroy(&r.b)
	r.root = cold.CHAIN_SEED
	h := new(House)
	defer {
		for &s in h.shelf {bx.take_down(&s)}
		free(h)
	}
	for k in 0 ..< N {bx.put_on_shelf(&h.shelf[k], k)}
	run_g0(r, h, track)
	run_g1(r, h, short)
	run_g2(r, h, short)
	run_g3(r, short)
	run_g4(r, h)
	run_g5(r)
	run_g6(r, h)
	data: [cold.HEAD + cold.MAX_RECORDS * cold.RECORD + cold.DIGEST]u8
	back: [cold.MAX_RECORDS]cold.Receipt
	n := cold.encode(r.records[:r.n], data[:])
	got, fault := cold.decode(data[:n], back[:])
	check(r, n > 0 && got == r.n && fault == .NONE, "G8 sealed file")
	text := fmt.tprintf("{{\n  \"gates_failed\": %d,\n  \"checks\": %d,\n  \"records\": %d,\n  \"chain_head\": \"%016x\"%s\n}}\n", r.failed, r.checks, r.n, r.root, strings.to_string(r.b))
	if !write_masks(h, dir) {return 2}
	if os.write_entire_file(fmt.tprintf("%s/mimesis_run_raw.json", dir), transmute([]u8)text) != nil {return 2}
	if os.write_entire_file(fmt.tprintf("%s/%s", dir, SNAPSHOT), data[:n]) != nil {return 2}
	fmt.printfln("CHECKS=%d FAILED=%d RECORDS=%d CHAIN_HEAD=%016x", r.checks, r.failed, r.n, r.root)
	return 0 if r.failed == 0 else 1
}
