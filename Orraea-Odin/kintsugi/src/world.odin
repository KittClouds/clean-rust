package kintsugi

// The cells at work, all at once, on a plane with room around the picture. Nothing here knows where the picture is.

SPAN :: 44
MARGIN :: 12 // the picture's first cell is at (MARGIN, MARGIN)

World :: [SPAN * SPAN]u8

@(rodata)
NEAR := [8]int{-SPAN, 1 - SPAN, 1, 1 + SPAN, SPAN, SPAN - 1, -1, -1 - SPAN}

spot :: proc "contextless" (x, y: int) -> int { return (y + MARGIN) * SPAN + x + MARGIN }

Rule :: enum u8 {
	FILL, // empty cells become what is certain; others never change
	DOUBT, // and a cell that sees something impossible empties itself
	FIT, // every cell becomes what agrees with most of its neighbours; its own state only decides between equals
}

// Is there any place where a cell of this state has these neighbours? Empty neighbours say nothing.
possible :: proc "contextless" (a: ^Atlas, self: u8, around: [8]u8) -> bool {
	could := a.home[self]
	for s, d in around { if s != 0 { could &= a.seen[d][s] } }
	return could != {}
}

// Counts for all places at once how many neighbours agree, and keeps the places with the most. If they do not agree on
// a state, a cell keeps its own if that is one of theirs, and is empty otherwise.
fit :: proc "contextless" (a: ^Atlas, states: int, self: u8, around: [8]u8) -> u8 {
	ones, twos, fours, eights: Places
	add :: #force_inline proc "contextless" (v: Places, ones, twos, fours, eights: ^Places) {
		c := v
		n := ones^ & c; ones^ ~= c; c = n
		n = twos^ & c; twos^ ~= c; c = n
		n = fours^ & c; fours^ ~= c
		eights^ |= n
	}
	any := false
	for s, d in around { if s != 0 { add(a.seen[d][s], &ones, &twos, &fours, &eights); any = true } }
	if !any { return self }
	best := ones | twos | fours | eights
	if best == {} { return 0 }
	for level in ([4]^Places{&eights, &fours, &twos, &ones}) { if best & level^ != {} { best &= level^ } }
	if self != 0 && best & a.home[self] != {} { return self }
	for s in 0 ..= states { if best & a.home[s] != {} { return u8(s) if best &~ a.home[s] == {} else 0 } }
	return 0
}

// The whole rule of one cell.
next :: proc "contextless" (a: ^Atlas, states: int, rule: Rule, self: u8, around: [8]u8) -> u8 {
	if rule == .FIT { return fit(a, states, self, around) }
	if self == 0 { return certain(a, around, states) }
	return 0 if rule == .DOUBT && !possible(a, self, around) else self
}

lay_out :: proc "contextless" (p: ^Picture, w: ^World) {
	w^ = {}
	for y in 0 ..< p.h { for x in 0 ..< p.w { w[spot(x, y)] = p.cells[at(x, y)] } }
}

End :: enum u8 {
	WHOLE,
	STUCK, // nothing moves any more and it is not the picture
	RESTLESS, // still moving after `steps`
	SPILLED, // came to the edge of the plane
}

// Lets all cells step until nothing changes. A cell is looked at again only if it or a neighbour has changed, which
// gives the same as looking at all of them.
heal :: proc "contextless" (a: ^Atlas, p: ^Picture, w: ^World, rule: Rule, steps: int) -> (end: End, took: int) {
	todo, then: [SPAN * SPAN]u16
	now: [SPAN * SPAN]u8
	stamp: [SPAN * SPAN]u16
	n := 0
	for y in 1 ..< SPAN - 1 {
		for x in 1 ..< SPAN - 1 {
			i := y * SPAN + x
			if w[i] != 0 { for j in 0 ..< 9 { k := i + (NEAR[j] if j < 8 else 0); if stamp[k] == 0 { stamp[k] = 1; todo[n] = u16(k); n += 1 } } }
		}
	}
	for t in 0 ..< steps {
		changed := 0
		for i in todo[:n] {
			around: [8]u8
			for step, d in NEAR { around[d] = w[int(i) + step] }
			v := next(a, p.states, rule, w[i], around)
			if v != w[i] { now[changed] = v; then[changed] = i; changed += 1 }
		}
		if changed == 0 {
			whole: World
			lay_out(p, &whole)
			return .WHOLE if w^ == whole else .STUCK, t
		}
		n = 0
		for i, c in then[:changed] {
			w[i] = now[c]
			x, y := int(i) % SPAN, int(i) / SPAN
			if x < 2 || y < 2 || x > SPAN - 3 || y > SPAN - 3 { return .SPILLED, t }
			for j in 0 ..< 9 { k := int(i) + (NEAR[j] if j < 8 else 0); if stamp[k] != u16(t + 2) { stamp[k] = u16(t + 2); todo[n] = u16(k); n += 1 } }
		}
	}
	return .RESTLESS, steps
}
