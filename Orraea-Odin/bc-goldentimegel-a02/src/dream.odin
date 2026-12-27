// A gel that dreams.
//
// The tubes of a body are written into the same cells as the picture: two bits at every place say which tubes are kept there. So what the body is made of and what
// it remembers live in one nest of gels inside gels, and both are healed together.
//
//   dreaming   some small gels forget everything: their memory is wiped and their tubes melt to goo. Letters go on, and what they need grows again.
//   waking     the others give the dreamers their memory back, the old tubes included. Now both are known: how it was, and how it is.
//   choosing   if the body has become cheaper and the letters no slower, the new tubes are written down. Otherwise the old ones are put back.
//
// A gel may only forget because the others remember. How many may dream at the same time is therefore no question of taste: it is what the nest can heal.
package dream

import g "../../bc-goldentimegel-a00/src"
import n "../../bc-goldentimegel-a01/src"

TUBES :: g.Cell(3) // the lowest two bits: a tube to the right, a tube down. The other 62 are free, for a picture say
Dreamer :: struct {
	t:    ^n.Nest,
	e:    ^n.Echo,
	w:    ^n.Bench,
	b:    ^g.Body, // a sheet with the same side as the nest
	flat: []i32, // for every place of the nest: its number on the sheet
}
// Which tubes are there now
anatomy :: #force_inline proc "contextless" (d: ^Dreamer, p: int) -> g.Cell { f := d.flat[p]; return g.Cell(d.b.tube[0][f].thick >= g.CLOSED) | g.Cell(d.b.tube[1][f].thick >= g.CLOSED) << 1 }

// Writes down what the body looks like. Only what is different costs anything.
note :: proc "contextless" (d: ^Dreamer) -> (changed: int) {
	for p in 0 ..< d.t.total {
		if !n.exists(d.t, p) { continue }
		v := (d.t.cells[p] ~ anatomy(d, p)) & TUBES
		if v != 0 { n.write(d.t, d.e, p, 0, v); changed += 1 }
	}
	return
}
// The small gels in `who` (one flag each) forget. Crumbs are not lost: what was a tube is goo again.
forget :: proc "contextless" (d: ^Dreamer, who: []bool) {
	all := u32(1) << uint(d.t.rungs) - 1
	for p in 0 ..< d.t.total {
		if !who[p >> d.t.shift[1]] || !n.exists(d.t, p) { continue }
		d.t.lost[p] = all
		for r in 0 ..< d.t.rungs { d.t.cells[r * d.t.total + p] = 0 }
		for w in 0 ..< 2 { melt(d.b, w, int(d.flat[p])) }
	}
}
@(private)
melt :: proc "contextless" (b: ^g.Body, w, f: int) { t := &b.tube[w][f]; b.goo[f] += i32(t.thick); t^ = {} }
// The others remember. false: too many have forgotten, or were lied to
recall :: proc "contextless" (d: ^Dreamer) -> bool { return n.mend(d.t, d.w).whole }
// The body as it is written down: other tubes melt, and those that are missing are called for. They take their crumbs from the goo around them like every tube.
put_back :: proc "contextless" (d: ^Dreamer) {
	for p in 0 ..< d.t.total {
		if !n.exists(d.t, p) { continue }
		f, want := int(d.flat[p]), d.t.cells[p] & TUBES
		for w in 0 ..< 2 {
			q := g.beside(d.b.size, f, w)
			if want >> uint(w) & 1 == 0 { melt(d.b, w, f) } else if q >= 0 && d.b.dead[f] == 0 && d.b.dead[q] == 0 { d.b.tube[w][f].life = max(d.b.tube[w][f].life, i16(d.b.habits.life)) }
		}
	}
}
// ---- Was it a good dream? ----
Cost :: struct {bound, ticks, least: int} // crumbs in tubes, summed over some moments. Ticks that letters took, and the least they could have taken
bound :: proc "contextless" (b: ^g.Body) -> (sum: int) { for q in b.tube { for x in q { sum += int(x.thick) } }; return }
// Better: neither the upkeep nor the letters more than one part in a hundred worse, and both together at least two parts better.
better :: proc "contextless" (new, old: Cost) -> bool {
	if new.least == 0 || old.least == 0 || old.bound == 0 { return false }
	u, s := i128(new.bound) * 10000, i128(new.ticks) * i128(old.least) * 10000
	u0, s0 := i128(old.bound), i128(old.ticks) * i128(new.least)
	if u > 10100 * u0 || s > 10100 * s0 { return false }
	return u * s0 + s * u0 <= 19800 * u0 * s0
}
