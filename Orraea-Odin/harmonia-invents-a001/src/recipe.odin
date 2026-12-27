// harmonia-invents: Harmonia makes up her own glasses from very small parts, looks through them, and lets the world decide.
// This file: recipes. A recipe says for every wire which lamp she sees there. Nothing in it is a finished cure.
package harmonia_invents

Op :: enum u8 {
	// numbers
	WIRE, // which wire is being filled, i
	TICK, // which tick it is, t
	WIRES, // how many wires there are, w
	ONE,
	TWO,
	PLUS,
	MINUS,
	TIMES,
	OVER, // whole part, 0 if it cannot be done
	REST, // what is left over, 0 if it cannot be done
	MIX, // exclusive or
	// lamps; places go round, so every number is a place
	NOW, // the lamp at that place
	BEFORE, // the lamp at that place one tick ago
	MINE, // what she has already filled in this tick at that place; dark if not yet
	ODD, // lit if the number is odd
	DIFFER, // one of two lamps is lit, not both
	BOTH, // both are lit
}
SIGN := [Op]u8{.WIRE = 'i', .TICK = 't', .WIRES = 'w', .ONE = '1', .TWO = '2', .PLUS = '+', .MINUS = '-', .TIMES = '*', .OVER = '/', .REST = '%', .MIX = '^', .NOW = 'n', .BEFORE = 'b', .MINE = 'm', .ODD = 'o', .DIFFER = 'x', .BOTH = '&'}

LONGEST :: 15
Recipe :: struct { // read from left to right, like an old pocket calculator: first the things, then what is done with them
	op: [LONGEST]Op,
	n:  u8,
}
PLAIN_GLASS :: Recipe{op = {0 = .WIRE, 1 = .NOW}, n = 2}

arms :: #force_inline proc "contextless" (o: Op) -> int {
	switch o {
	case .WIRE, .TICK, .WIRES, .ONE, .TWO: return 0
	case .NOW, .BEFORE, .MINE, .ODD: return 1
	case .PLUS, .MINUS, .TIMES, .OVER, .REST, .MIX, .DIFFER, .BOTH: return 2
	}
	return 0
}

TOO_BIG :: 1 << 30
number :: #force_inline proc "contextless" (o: Op, a, b: int) -> int {
	c := 0
	#partial switch o {
	case .PLUS: c = a + b
	case .MINUS: c = a - b
	case .TIMES: c = a * b
	case .OVER: c = a / b if b > 0 && a >= 0 else 0
	case .REST: c = a % b if b > 0 && a >= 0 else 0
	case .MIX: c = a ~ b
	}
	return c if abs(c) < TOO_BIG else 0
}
round_to :: #force_inline proc "contextless" (a, w: int) -> int { r := a % w; return r + w if r < 0 else r }

// One look, straight from the recipe. The plainest way there is; the fast way in look.odin must agree with it.
see :: proc "contextless" (r: ^Recipe, now, before: u64, t, w: int) -> (y: u64) {
	for i in 0 ..< w {
		pile: [LONGEST + 1]int
		n := 0
		for o in r.op[:r.n] {
			switch o {
			case .WIRE: pile[n] = i; n += 1
			case .TICK: pile[n] = t; n += 1
			case .WIRES: pile[n] = w; n += 1
			case .ONE: pile[n] = 1; n += 1
			case .TWO: pile[n] = 2; n += 1
			case .PLUS, .MINUS, .TIMES, .OVER, .REST, .MIX: n -= 1; pile[n - 1] = number(o, pile[n - 1], pile[n])
			case .NOW: pile[n - 1] = int(now >> uint(round_to(pile[n - 1], w)) & 1)
			case .BEFORE: pile[n - 1] = int(before >> uint(round_to(pile[n - 1], w)) & 1)
			case .MINE: pile[n - 1] = int(y >> uint(round_to(pile[n - 1], w)) & 1)
			case .ODD: pile[n - 1] &= 1
			case .DIFFER: n -= 1; pile[n - 1] ~= pile[n]
			case .BOTH: n -= 1; pile[n - 1] &= pile[n]
			}
		}
		y |= u64(pile[0] & 1) << uint(i)
	}
	return
}

// Glasses that never look at the present show the world one tick late.
late :: proc "contextless" (r: ^Recipe) -> int {
	for o in r.op[:r.n] { if o == .NOW { return 0 } }
	return 1
}

write :: proc "contextless" (r: ^Recipe, to: []u8) -> int {
	for o, i in r.op[:r.n] { to[i] = SIGN[o] }
	return int(r.n)
}
read :: proc "contextless" (text: string) -> (r: Recipe, ok: bool) {
	Thing :: enum u8 {NUMBER, LAMP}
	pile: [LONGEST + 1]Thing
	n := 0
	if len(text) > LONGEST { return }
	next: for c in transmute([]u8)text {
		for s, o in SIGN {
			if s != c { continue }
			need := Thing.LAMP if o == .DIFFER || o == .BOTH else .NUMBER
			if n < arms(o) { return }
			for k in 0 ..< arms(o) { if pile[n - 1 - k] != need { return } }
			n -= arms(o)
			pile[n] = .LAMP if o >= .NOW else .NUMBER
			n += 1
			r.op[r.n] = o
			r.n += 1
			continue next
		}
		return
	}
	return r, n == 1 && pile[0] == .LAMP
}

// Two looks one after the other.
Glasses :: struct {
	recipe: [2]Recipe,
	n:      int,
}

// Puts them on for a whole stretch that begins at tick `from`. `x` is overwritten. Before the first tick it was dark.
wear :: proc "contextless" (g: ^Glasses, x: []u64, from, w: int) {
	for &r in g.recipe[:g.n] {
		before := u64(0)
		for &v, t in x {
			now := v
			v = see(&r, now, before, from + t, w)
			before = now
		}
	}
}
