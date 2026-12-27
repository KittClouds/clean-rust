// The shadow: three bytes that know what the wall ought to be.
//
// Read both halves of the wall as polynomials and put in one number b of the field with 4,096 elements. That gives two numbers of 12 bits.
// When the wall lives one tick, those two follow by themselves: (p, q) becomes (t*p + q, p) with t = b^3 + b^-3 + b^13 + b^-13. So the shadow
// can walk along without looking at the wall. If a dimer flips, wall and shadow part, and their difference D is b^dimer * T^ticks * (1, 0).
//
// b has order 4,095 = 13 * 315 and the step T has order 4,097. 4,095 * 4,097 = 2^24 - 1, and the two have no common factor. So every one of the
// 16,777,215 possible differences belongs to exactly one dimer at exactly one of 4,097 moments. Multiplying by b never changes p/q, only its
// size: the direction of D says when, the size says where.
package toobgel

LIFE_BACK :: 4097 // after so many ticks the first shadow comes back to where it was
EYES :: 4 // one shadow finds one flip. Four at different b find two, notice more, and show when a shadow itself was hit

@(private, rodata)
EYE := [EYES]int{1, 19, 27, 15} // b = g^1, g^19, g^27, g^15. The first two have perfect order. Of three flips a third of the line apart these see
// nothing, because the three cube roots of one add up to nothing. The other two see that. oracles/no_mistakes.py goes through all sets of up to
// five flips of one moment: none is invisible, so two are always healed rightly and three always noticed

Shadow :: [EYES][2]u16

@(private)
Sums :: struct {
	exp:    [2 * DIMERS]u16,
	log:    [4096]u16,
	column: [EYES][LIFE_BACK][2]u16, // T^k * (1, 0)
	when_:  [4097]u16, // by direction p/q; 4096 stands for q = 0
	bytes:  [EYES][256]u16,
	power8: [EYES]u16,
	trace:  [EYES]u16,
}
@(private)
sums: Sums

@(private)
mul :: #force_inline proc "contextless" (x, y: u16) -> u16 {
	if x == 0 || y == 0 { return 0 }
	return sums.exp[int(sums.log[x]) + int(sums.log[y])]
}
@(private)
over :: #force_inline proc "contextless" (x, y: u16) -> u16 { return 0 if x == 0 else sums.exp[int(sums.log[x]) + DIMERS - int(sums.log[y])] }
@(private)
power :: #force_inline proc "contextless" (eye, dimer: int) -> u16 { return sums.exp[EYE[eye] * dimer % DIMERS] }
@(private)
direction :: #force_inline proc "contextless" (d: [2]u16) -> int { return 4096 if d[1] == 0 else int(over(d[0], d[1])) }

@(init, private)
make_sums :: proc "contextless" () {
	v := u16(1)
	for i in 0 ..< DIMERS {
		sums.exp[i], sums.exp[i + DIMERS], sums.log[v] = v, v, u16(i)
		v <<= 1
		if v >> 12 != 0 { v ~= 0x1053 } // x^12 = x^6 + x^4 + x + 1
	}
	for e in 0 ..< EYES {
		t := power(e, 3) ~ power(e, DIMERS - 3) ~ power(e, 13) ~ power(e, DIMERS - 13)
		sums.trace[e], sums.power8[e] = t, power(e, 8)
		c := [2]u16{1, 0}
		for k in 0 ..< LIFE_BACK {
			sums.column[e][k] = c
			if e == 0 { sums.when_[direction(c)] = u16(k) }
			c = {mul(t, c[0]) ~ c[1], c[0]}
		}
		for x in 0 ..< 256 { for i in 0 ..< 8 { if x >> uint(i) & 1 != 0 { sums.bytes[e][x] ~= power(e, i) } } }
	}
}

// Looks at the whole wall.
shadow_of :: proc "contextless" (w: ^Wall) -> (s: Shadow) {
	for e in 0 ..< EYES {
		for h, k in ([2]^Half{&w.a, &w.b}) {
			v := u16(0)
			for i := WORDS - 1; i >= 0; i -= 1 { for j := 56; j >= 0; j -= 8 { v = mul(v, sums.power8[e]) ~ sums.bytes[e][u8(h[i] >> uint(j))] } }
			s[e][k] = v
		}
	}
	return
}
// Follows the wall without looking at it.
shadow_tick :: proc "contextless" (s: ^Shadow) { for &v, e in s { v = {mul(sums.trace[e], v[0]) ~ v[1], v[0]} } }
shadow_tick_back :: proc "contextless" (s: ^Shadow) { for &v, e in s { v = {v[1], mul(sums.trace[e], v[1]) ~ v[0]} } }
shadow_carry :: proc "contextless" (s: ^Shadow, rows: int) {
	k := (rows * STRANDS) %% DIMERS
	for &v, e in s { v = {mul(v[0], power(e, k)), mul(v[1], power(e, DIMERS - k))} }
}
// Whoever writes on purpose tells the shadow too.
shadow_flip :: #force_inline proc "contextless" (s: ^Shadow, dimer: int, second := false) { for &v, e in s { v[int(second)] ~= power(e, dimer) } }

// A flip of the first half, `ago` ticks back. A second half that flips now becomes a first half at the next tick, so it is "-1 ticks back".
Hurt :: struct {dimer, ago: int}

// Which single flip makes this difference? There is always exactly one.
who_and_when :: proc "contextless" (d: [2]u16) -> Hurt {
	k := int(sums.when_[direction(d)])
	c := sums.column[0][k]
	i := int(sums.log[over(d[0], c[0]) if c[0] != 0 else over(d[1], c[1])])
	return {i, k if k < LIFE_BACK - 1 else -1}
}
@(private)
shadow_of_hurt :: #force_inline proc "contextless" (h: Hurt, eye: int) -> [2]u16 {
	c := sums.column[eye][h.ago] if h.ago >= 0 else {0, 1}
	b := power(eye, h.dimer)
	return {mul(c[0], b), mul(c[1], b)}
}

Verdict :: enum u8 {WELL, ONE, TWO, THE_SHADOW, LOST}
Finding :: struct {
	verdict: Verdict,
	hurt:    [2]Hurt,
	eye:     int, // which shadow was hit
}
@(private)
fits :: #force_inline proc "contextless" (d: ^Shadow, h, g: Hurt, both: bool) -> bool {
	for e in 1 ..< EYES { x := shadow_of_hurt(h, e); if both { x ~= shadow_of_hurt(g, e) }; if x != d[e] { return false } }
	return true
}
// What happened to the wall? difference: shadow of the wall as it is against the shadow that walked along. Two flips are looked for among the
// last `window` moments, a single one among all.
find_out :: proc "contextless" (d: ^Shadow, window: int) -> (f: Finding) {
	NONE :: [2]u16{}
	wrong, at := 0, 0
	for v, e in d { if v != NONE { wrong += 1; at = e } }
	if wrong == 0 { return }
	if wrong == 1 { return {verdict = .THE_SHADOW, eye = at} } // up to three flips of one moment always show in two at least
	if d[0] != NONE {
		h := who_and_when(d[0])
		if fits(d, h, {}, false) { return {verdict = .ONE, hurt = {h, {}}} }
	}
	for ago in -1 ..< window {
		for i in 0 ..< DIMERS {
			h := Hurt{i, ago}
			rest := d[0] ~ shadow_of_hurt(h, 0)
			if rest == NONE { continue }
			g := who_and_when(rest)
			if g.ago >= window || g.ago < ago || g == h { continue }
			if fits(d, h, g, true) { return {verdict = .TWO, hurt = {h, g}} }
		}
	}
	return {verdict = .LOST}
}
// Takes back what a flip has done since.
undo :: proc "contextless" (w: ^Wall, h: Hurt) {
	x: Wall
	if h.ago < 0 { flip(&w.b, h.dimer); return }
	flip(&x.a, h.dimer)
	run(&x, h.ago)
	for i in 0 ..< WORDS { w.a[i] ~= x.a[i]; w.b[i] ~= x.b[i] }
}
// Looks, finds, undoes. When it is lost it changes nothing.
heal :: proc "contextless" (w: ^Wall, s: ^Shadow, window := 64) -> (f: Finding) {
	now := shadow_of(w)
	d: Shadow
	for e in 0 ..< EYES { d[e] = now[e] ~ s[e] }
	f = find_out(&d, window)
	#partial switch f.verdict {
	case .ONE: undo(w, f.hurt[0])
	case .TWO: undo(w, f.hurt[0]); undo(w, f.hurt[1])
	case .THE_SHADOW: s[f.eye] = now[f.eye]
	}
	return
}
