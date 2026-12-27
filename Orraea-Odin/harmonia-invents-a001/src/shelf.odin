package harmonia_invents

import ha "../../harmonia/src"
import "base:runtime"
import "core:math/bits"

// Every short recipe for a neighbour with so many wires, each doing something no shorter one does. The shelf is the same for
// all neighbours with as many wires, and holds nothing about them.

LOOKS :: 48 // moments looked at; words stay about 20 ticks, so these are mostly different words
APART :: 19 // ticks between them; 19 has no rhythm in common with 2, 3, 4 ...
FIRST :: 5
moment :: #force_inline proc "contextless" (k: int) -> int { return FIRST + k * APART }
SMALL :: #config(SMALL, 5) // longest number
SHORT :: #config(SHORT, 7) // longest recipe on the shelf

Places :: [LOOKS][ha.WIRES]u8
Leaf :: struct { // one lamp
	op:    Op, // NOW, BEFORE, MINE, ODD
	place: int, // which table
	lit:   int, // ODD: which row of lights
}
Made :: struct {
	recipe: Recipe,
	op:     Op, // ONE: a single lamp; else DIFFER or BOTH
	a, b:   int, // leaves
	mine:   bool,
}
Shelf :: struct {
	wires: int,
	place: [dynamic]Places,
	light: [dynamic][LOOKS]u64,
	leaf:  [dynamic]Leaf,
	made:  [dynamic]Made,
	rows:  int, // leaves
}

@(private)
Number :: struct {recipe: Recipe, value: [LOOKS * ha.WIRES]i32}

@(private)
stir :: #force_inline proc "contextless" (h, v: u64) -> u64 { x := (h ~ v) * 0x9E37_79B9_7F4A_7C15; return x ~ x >> 29 }

@(private)
join :: proc "contextless" (a, b: ^Recipe, o: Op) -> (r: Recipe) {
	r = a^
	for x in b.op[:b.n] { r.op[r.n] = x; r.n += 1 }
	r.op[r.n] = o
	r.n += 1
	return
}
@(private)
then :: proc "contextless" (a: ^Recipe, o: Op) -> (r: Recipe) { r = a^; r.op[r.n] = o; r.n += 1; return }

make_shelf :: proc(wires: int, allocator := context.allocator) -> (s: ^Shelf) {
	context.allocator = allocator
	s = new(Shelf)
	s.wires = wires
	numbers: [dynamic]Number
	defer delete(numbers)
	known := make(map[u64]bool)
	defer delete(known)
	Bench :: struct {numbers: ^[dynamic]Number, known: ^map[u64]bool, wires: int}
	add_number :: proc(b: Bench, n: ^Number) {
		h := u64(1)
		for v in n.value[:LOOKS * b.wires] { h = stir(h, u64(u32(v))) }
		if h in b.known { return }
		b.known[h] = true
		append(b.numbers, n^)
	}
	bench := Bench{&numbers, &known, wires}
	n := new(Number)
	defer free(n)
	end: [SMALL + 1]int // numbers of at most this size
	for o in Op.WIRE ..= Op.TWO {
		n.recipe = {op = {0 = o}, n = 1}
		for k in 0 ..< LOOKS { for i in 0 ..< wires {
			v := 0
			#partial switch o { case .WIRE: v = i; case .TICK: v = moment(k); case .WIRES: v = wires; case .ONE: v = 1; case .TWO: v = 2 }
			n.value[k * wires + i] = i32(v)
		} }
		add_number(bench, n)
	}
	end[1] = len(numbers)
	for size := 3; size <= SMALL; size += 2 {
		for left := size - 2; left >= 1; left -= 2 {
			right := size - 1 - left
			for a in (end[left - 2] if left > 1 else 0) ..< end[left] { for b in (end[right - 2] if right > 1 else 0) ..< end[right] {
				for o in Op.PLUS ..= Op.MIX {
					if (o == .PLUS || o == .TIMES || o == .MIX) && a < b { continue }
					for j in 0 ..< LOOKS * wires { n.value[j] = i32(number(o, int(numbers[a].value[j]), int(numbers[b].value[j]))) }
					n.recipe = join(&numbers[a].recipe, &numbers[b].recipe, o)
					add_number(bench, n)
				}
			} }
		}
		end[size] = len(numbers)
	}
	// Lamps. What a recipe does is seen by looking through it at chance.
	d := ha.dice_from(77)
	chance: [2][LOOKS]u64
	for &c in chance { for &x in c { x = (u64(ha.roll(&d)) << 32 | u64(ha.roll(&d))) & ha.low_wires(wires) } }
	seen := make(map[u64]bool)
	defer delete(seen)
	rows := make([dynamic][LOOKS]u64)
	defer delete(rows)
	is_new :: proc(seen: ^map[u64]bool, y: ^[LOOKS]u64, salt := u64(3)) -> bool {
		h := salt
		for v in y { h = stir(h, v) }
		if h in seen { return false }
		seen[h] = true
		return true
	}
	leaf_end: [SHORT + 1]int
	at_place := make([]int, len(numbers))
	defer delete(at_place)
	for &p in at_place { p = -1 }
	from := 0
	for size := 1; size <= SHORT; size += 1 {
		if size & 1 == 0 && size - 1 <= SMALL {
			for i in from ..< end[size - 1] {
				for o in Op.NOW ..= Op.ODD {
					l := Leaf{op = o, place = -1, lit = -1}
					y: [LOOKS]u64
					if o == .ODD {
						for k in 0 ..< LOOKS { for j in 0 ..< wires { y[k] |= u64(numbers[i].value[k * wires + j] & 1) << uint(j) } }
					} else {
						if at_place[i] < 0 {
							at_place[i] = len(s.place)
							append(&s.place, Places{})
							p := &s.place[len(s.place) - 1]
							for k in 0 ..< LOOKS { for j in 0 ..< wires { p[k][j] = u8(round_to(int(numbers[i].value[k * wires + j]), wires)) } }
						}
						l.place = at_place[i]
						p := &s.place[l.place]
						for k in 0 ..< LOOKS { y[k] = gather(chance[0][k] if o == .NOW else chance[1][k], &p[k], wires) }
						if o == .MINE { // alone she only copies darkness; its own use shows when it is joined to another lamp
							for k in 0 ..< LOOKS { y[k] = 0; for j in 0 ..< wires { y[k] |= (y[k] >> p[k][j] ~ chance[0][k] >> uint(j)) & 1 << uint(j) } }
						}
					}
					if !is_new(&seen, &y, 4 if o == .MINE else 3) { continue } // what stands here for MINE is not what it shows
					if o == .ODD { l.lit = len(s.light); append(&s.light, y) }
					append(&s.leaf, l)
					append(&rows, y if o != .MINE else [LOOKS]u64{})
					append(&s.made, Made{then(&numbers[i].recipe, o), .ONE, len(s.leaf) - 1, 0, o == .MINE})
				}
			}
			from = end[size - 1]
		}
		leaf_end[size] = len(s.leaf)
		if size < 5 { continue }
		for left := size - 3; left >= 2; left -= 1 {
			right := size - 1 - left
			for a in leaf_end[left - 1] ..< leaf_end[left] { for b in leaf_end[right - 1] ..< min(leaf_end[right], a) {
				for o in Op.DIFFER ..= Op.BOTH {
					y: [LOOKS]u64
					m := s.leaf[a].op == .MINE || s.leaf[b].op == .MINE
					if m { for k in 0 ..< LOOKS { y[k] = fill(s, o, a, b, k, rows[a][k], rows[b][k]) } } else {
						for k in 0 ..< LOOKS { y[k] = rows[a][k] ~ rows[b][k] if o == .DIFFER else rows[a][k] & rows[b][k] }
					}
					if !is_new(&seen, &y) { continue }
					append(&s.made, Made{{}, o, a, b, m})
				}
			} }
		}
	}
	// The recipes of pairs are written out only now, from those of their lamps.
	name := make([]Recipe, len(s.leaf))
	defer delete(name)
	for &m in s.made { if m.op == .ONE { name[m.a] = m.recipe } }
	for &m in s.made { if m.op != .ONE { m.recipe = join(&name[m.a], &name[m.b], m.op) } }
	return
}
free_shelf :: proc(s: ^Shelf) { delete(s.place); delete(s.light); delete(s.leaf); delete(s.made); free(s) }

gather :: #force_inline proc "contextless" (x: u64, p: ^[ha.WIRES]u8, wires: int) -> (y: u64) {
	for i in 0 ..< wires { y |= x >> p[i] & 1 << uint(i) }
	return
}
// Wire after wire, for recipes that look at what is already filled in.
@(private)
fill :: proc "contextless" (s: ^Shelf, o: Op, a, b, k: int, ya, yb: u64) -> (y: u64) {
	for i in 0 ..< s.wires {
		u := ya >> uint(i) & 1 if s.leaf[a].op != .MINE else y >> s.place[s.leaf[a].place][k][i] & 1
		v := yb >> uint(i) & 1 if s.leaf[b].op != .MINE else y >> s.place[s.leaf[b].place][k][i] & 1
		y |= (u ~ v if o == .DIFFER else u & v) << uint(i)
	}
	return
}

// What the lamps show in some moments of a stretch.
View :: struct {row: [dynamic][LOOKS]u64}
light_up :: proc(v: ^View, s: ^Shelf, now, before: ^[LOOKS]u64) {
	resize(&v.row, len(s.leaf))
	for l, i in s.leaf {
		switch {
		case l.op == .ODD: v.row[i] = s.light[l.lit]
		case l.op == .MINE: v.row[i] = {}
		case:
			from := now if l.op == .NOW else before
			for k in 0 ..< LOOKS { v.row[i][k] = gather(from[k], &s.place[l.place][k], s.wires) }
		}
	}
}
through :: #force_inline proc "contextless" (v: ^View, s: ^Shelf, m: ^Made, k: int) -> u64 {
	if m.mine { return fill(s, m.op, m.a, m.b, k, v.row[m.a][k], v.row[m.b][k]) if m.op != .ONE else 0 }
	#partial switch m.op {
	case .ONE: return v.row[m.a][k]
	case .DIFFER: return v.row[m.a][k] ~ v.row[m.b][k]
	}
	return v.row[m.a][k] & v.row[m.b][k]
}

// How many wires of y are wrong if it was meant to be the nearest thing the neighbour could say.
nearest :: #force_inline proc "contextless" (y: u64, voice: []u64) -> i32 {
	least := u64(64)
	for v in voice { least = min(least, bits.count_ones(y ~ v)) }
	return i32(least)
}
@(private)
_ :: runtime.Allocator
