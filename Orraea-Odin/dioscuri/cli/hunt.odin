// The hunt: prints of all functions, groups with equal prints, duels on fresh pokes, near-twins, and Mimesis on every function that fits.
package main

import mi "../../mimesis/src"
import di "../src"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:sync"
import "core:thread"
import table "work:table"

WORKERS :: 6
SEED :: u32(#config(SEED, 0x4449_0100))
N :: len(table.FNS)
FRESH :: len(table.WORDS) * di.WORD_POKES + 4 * di.POKES

Mask_Note :: struct {
	level, ins, outs: int,
	sure, guess: int,
	whole: bool,
	kind:  mi.Kind,
	size, learn: int,
	face:  u64,
	wires: [64]u64, // a digest of the formula of each wire that says something, else 0
}
Hunt :: struct {
	prints:  [N][len(di.LEVELS)]di.Print,
	home:    [N]int, // the largest level that is safe: there it is compared with its like
	answers: [][di.POKES]u64,
	says:    [][di.POKES]bool,
	rows:    [len(di.LEVELS)][]di.Row,
	fresh:   [len(di.LEVELS)][]di.Row,
	masks:   [N]Mask_Note,
	group:   [N]int, // the first function with the same print among those with the same types, itself if it has no twin
	fell:    [N]int, // 1: only the second round told it from an earlier one
	b:       strings.Builder,
}

Gather :: struct {
	next, n: int,
	f:       proc(h: ^Hunt, i: int, room: ^Room),
	h:       ^Hunt,
}
Room :: struct {mind: mi.Mind, mask: mi.Mask}
spread :: proc(h: ^Hunt, n: int, f: proc(h: ^Hunt, i: int, room: ^Room)) {
	work := Gather{n = n, f = f, h = h}
	threads: [WORKERS]^thread.Thread
	for &th in threads {
		th = thread.create_and_start_with_poly_data(&work, proc(w: ^Gather) {
			room := new(Room)
			defer free(room)
			for i := sync.atomic_add(&w.next, 1); i < w.n; i = sync.atomic_add(&w.next, 1) {w.f(w.h, i, room)}
		})
	}
	for th in threads {
		thread.join(th)
		thread.destroy(th)
	}
}

telling_print :: proc(p: ^di.Print) -> bool {return p.tried && p.speaks >= di.ENOUGH}

hunt :: proc(dir: string) -> int {
	h := new(Hunt)
	defer free(h)
	h.answers, h.says = make([][di.POKES]u64, N), make([][di.POKES]bool, N)
	defer delete(h.answers)
	defer delete(h.says)
	h.rows, h.fresh = all_rows()
	defer for level in 0 ..< len(di.LEVELS) {
		delete(h.rows[level])
		delete(h.fresh[level])
	}
	strings.builder_init(&h.b)
	defer strings.builder_destroy(&h.b)

	// Prints
	spread(h, N, proc(h: ^Hunt, i: int, room: ^Room) {
		f := &table.FNS[i]
		h.home[i] = -1
		for level in 0 ..< len(di.LEVELS) {
			if f.safe >> uint(level) & 1 == 0 {continue}
			h.prints[i][level] = di.print_of(f, level, h.rows[level])
			h.prints[i][level].second = di.second_of(f, level, h.prints[i][level].order, h.fresh[level])
			h.home[i] = level
		}
		home := h.home[i]
		if home < 0 {return}
		c: di.Common
		straight := di.order_of(f.n, 0)
		for &row, j in h.rows[home] {
			r: [8]u64
			di.answer(f, &row, home, straight, &r)
			h.answers[i][j] = di.digest(&r, f.m)
			di.vote(&c, h.answers[i][j])
		}
		for &row, j in h.rows[home] {
			r: [8]u64
			di.answer(f, &row, home, straight, &r)
			h.says[i][j] = di.says_something(f, &row, home, &r, c.held)
		}
	})
	fmt.println("prints done")

	// Groups: the same types and both prints the same at home. `fell` counts those that only the second round told from an earlier one.
	first: map[[2]u64]int
	defer delete(first)
	once: map[u64]bool
	defer delete(once)
	dumb, plain := 0, 0
	for i in 0 ..< N {
		h.group[i] = i
		if h.home[i] < 0 {
			dumb += 1
			continue
		}
		p := &h.prints[i][h.home[i]]
		if !telling_print(p) {
			plain += 1
			continue
		}
		key := [2]u64{p.hash, p.second}
		if at, ok := first[key]; ok {h.group[i] = at} else {
			first[key] = i
			h.fell[i] = int(once[p.hash])
			once[p.hash] = true
		}
	}
	fallen := 0
	for v in h.fell {fallen += v}
	fmt.println("groups done")

	// Mimesis learns every function that fits.
	spread(h, N, proc(h: ^Hunt, i: int, room: ^Room) {
		f := &table.FNS[i]
		m := &h.masks[i]
		m.level = -1
		if f.safe & MASKED == 0 {return}
		c := &room.mask
		hung: u64
		m.level, hung = learn(f, i, h.rows[:], h.fresh[:], &room.mind, c)
		if m.level < 0 {return}
		sure := mi.sure_wires(c)
		m.ins, m.outs, m.kind, m.learn = c.ins, c.outs, c.kind, c.learn
		m.whole, m.face = sure == mi.low_bits(c.outs), mi.fold(mi.face(c), hung)
		for w in 0 ..< c.outs {
			m.sure += int(c.verdict[w] == .SURE)
			m.guess += int(c.verdict[w] == .GUESS)
			if c.kind != .FORMULAS || c.verdict[w] != .SURE {continue}
			terms := c.terms[c.from[w]:c.from[w + 1]]
			if !mi.telling(terms) {continue}
			for t in terms {m.wires[w] = mi.fold(m.wires[w], t)}
		}
		m.size = c.from[c.outs] if c.kind == .FORMULAS else c.n_laws
	})
	fmt.println("masks done")

	b := &h.b
	fmt.sbprintf(b, "{{\n\"seed\": %d, \"functions\": %d, \"never_ran\": %d, \"say_too_little\": %d, \"fell\": %d,\n\"words\": [", SEED, N, dumb, plain, fallen)
	for w, i in table.WORDS {fmt.sbprintf(b, "%s%d", ", " if i > 0 else "", w)}
	fmt.sbprint(b, "],\n\"fn\": [\n")
	for &f, i in table.FNS {
		m := &h.masks[i]
		home := h.home[i]
		p := h.prints[i][max(home, 0)]
		fmt.sbprintf(b, "%s{{\"id\": %d, \"home\": %d, \"hash\": \"%016x\", \"order\": %d, \"tells\": %d, \"speaks\": %d, \"group\": %d, \"fell\": %d, \"few\": %d, \"mask\": [%d, %d, %d, %d, %d, %d, %d, %d, %d, \"%016x\"], \"levels\": {{", ",\n" if i > 0 else "", f.id, home, p.hash, p.order, int(home >= 0 && telling_print(&p)), p.speaks, table.FNS[h.group[i]].id, h.fell[i], di.few_bits(&f) if home == di.OWN else 0, m.level, m.ins, m.outs, m.sure, m.guess, int(m.whole), int(m.kind), m.size, m.learn, m.face)
		some := false
		for level in 0 ..< len(di.LEVELS) {
			q := &h.prints[i][level]
			if !q.tried {continue}
			fmt.sbprintf(b, "%s\"%d\": [\"%016x\", %d]", ", " if some else "", level, mi.fold(q.hash, q.second), int(telling_print(q)))
			some = true
		}
		fmt.sbprint(b, "}, \"wires\": [")
		some = false
		for w in m.wires {
			if w == 0 {continue}
			fmt.sbprintf(b, "%s\"%016x\"", ", " if some else "", w)
			some = true
		}
		fmt.sbprint(b, "], \"show\": [")
		if h.group[i] == i && home >= 0 && telling_print(&p) { // a few pokes with different answers, to look at
			shown: [6]u64
			n := 0
			next_row: for &row in h.rows[home] {
				r: [8]u64
				di.answer(&f, &row, home, di.order_of(f.n, 0), &r)
				d := di.digest(&r, f.m)
				for v in shown[:n] {if v == d {continue next_row}}
				shown[n] = d
				fmt.sbprintf(b, "%s[[", ", " if n > 0 else "")
				for a, c in f.args[:f.n] {fmt.sbprintf(b, "%s\"%d\"", ", " if c > 0 else "", di.cut(row[c], a, home))}
				fmt.sbprint(b, "], [")
				for v, c in r[:f.m] {fmt.sbprintf(b, "%s\"%d\"", ", " if c > 0 else "", v)}
				fmt.sbprint(b, "]]")
				n += 1
				if n == len(shown) {break}
			}
		}
		fmt.sbprint(b, "]}")
	}
	fmt.sbprint(b, "],\n\"near\": [")

	// Near-twins: one of each group, the same types in the same places, different, but mostly the same where there is something to tell.
	some := false
	near := 0
	for i in 0 ..< N {
		if h.group[i] != i || h.home[i] < 0 || !telling_print(&h.prints[i][h.home[i]]) {continue}
		for k in i + 1 ..< N {
			if h.group[k] != k || h.home[k] != h.home[i] || !telling_print(&h.prints[k][h.home[k]]) {continue}
			f, g := &table.FNS[i], &table.FNS[k]
			if f.n != g.n || f.m != g.m || f.args != g.args && h.home[i] == di.OWN {continue}
			q := di.near_of(h.answers[i][:], h.answers[k][:], h.says[i][:], h.says[k][:])
			if q.told < 256 || 4 * q.agree < 3 * q.told {continue}
			near += 1
			differ, at := di.duel(f, g, h.home[i], 0, 0, h.fresh[h.home[i]])
			fmt.sbprintf(b, "%s\n[%d, %d, %d, %d, %d, %d, [", "," if some else "", f.id, g.id, q.told, q.agree, q.differ, differ)
			some = true
			x, y: [8]u64
			o := di.order_of(f.n, 0)
			di.answer(f, &at, h.home[i], o, &x)
			di.answer(g, &at, h.home[i], o, &y)
			for c in 0 ..< f.n {fmt.sbprintf(b, "%s%d", ", " if c > 0 else "", i64(di.cut(at[c], f.args[c], h.home[i])))}
			for r, side in ([2]^[8]u64{&x, &y}) {
				fmt.sbprint(b, "], [[" if side == 0 else "], [")
				for v, c in r[:f.m] {fmt.sbprintf(b, "%s%d", ", " if c > 0 else "", i64(v))}
			}
			fmt.sbprint(b, "]]]")
		}
	}
	fmt.sbprint(b, "],\n\"apart\": [")

	// Other types: they meet at the largest level both can take. Alike there: twins as far as both reach. Alike only at a smaller one: they part
	// on the way up, and the first poke at which they do is noted.
	some = false
	alike, part := 0, 0
	for i in 0 ..< N {
		if h.group[i] != i || h.home[i] < 0 {continue}
		for k in i + 1 ..< N {
			if h.group[k] != k || h.home[k] < 0 {continue}
			f, g := &table.FNS[i], &table.FNS[k]
			top := di.meet_at(f, g)
			if top < 0 || top == di.OWN {continue}
			for level := top; level >= 0 && di.LEVELS[level].bits >= 8; level -= 1 {
				if (f.safe & g.safe) >> uint(level) & 1 == 0 {continue}
				p, q := &h.prints[i][level], &h.prints[k][level]
				if p.hash != q.hash || p.second != q.second || !telling_print(p) || !telling_print(q) {continue}
				fmt.sbprintf(b, "%s\n[%d, %d, %d, %d", "," if some else "", f.id, g.id, top, level)
				some = true
				if level == top {alike += 1} else {
					part += 1
					differ, at := di.duel(f, g, top, p.order, q.order, h.rows[top])
					if differ == 0 {differ, at = di.duel(f, g, top, p.order, q.order, h.fresh[top])}
					x, y: [8]u64
					di.answer(f, &at, top, di.order_of(f.n, p.order), &x)
					di.answer(g, &at, top, di.order_of(g.n, q.order), &y)
					fmt.sbprintf(b, ", %d, [%d, %d, %d], [%d, %d]", differ, i64(at[0]), i64(at[1]), i64(at[2]), i64(x[0]), i64(y[0]))
				}
				fmt.sbprint(b, "]")
				break
			}
		}
	}
	fmt.sbprint(b, "]\n}\n")
	fmt.printfln("FUNCTIONS=%d NEVER_RAN=%d SAY_TOO_LITTLE=%d FELL_IN_THE_SECOND_ROUND=%d NEAR=%d ALIKE_AS_FAR=%d PART_LATER=%d WORDS=%d", N, dumb, plain, fallen, near, alike, part, len(table.WORDS))
	if !os.exists(dir) {os.make_directory_all(dir)}
	return 0 if os.write_entire_file(fmt.tprintf("%s/hunt_raw.json", dir), transmute([]u8)strings.to_string(b^)) == nil else 2
}
