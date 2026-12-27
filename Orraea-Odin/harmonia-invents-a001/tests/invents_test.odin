package invents_test

import bx "../../harmonia/boxes"
import ha "../../harmonia/src"
import hi "../src"
import "core:testing"

recipe :: proc(t: ^testing.T, s: string) -> hi.Recipe { r, ok := hi.read(s); testing.expectf(t, ok, "%s cannot be read", s); return r }
two :: proc(d: ^ha.Dice) -> u64 { return u64(ha.roll(d)) << 32 | u64(ha.roll(d)) }

@(test)
a_recipe_is_read_and_written :: proc(t: ^testing.T) {
	for s in ([]string{"in", "wi-1-n", "i1-minx", "it+oinx"}) {
		r := recipe(t, s)
		to: [hi.LONGEST]u8
		testing.expect_value(t, string(to[:hi.write(&r, to[:])]), s)
	}
	for s in ([]string{"", "i", "n", "inn", "i1n", "inibxx", "in+", "inib", "qn", "inin", "ixn", "i1bb&", "tiobx"}) { _, ok := hi.read(s); testing.expectf(t, !ok, "%s should not be a recipe", s) }
}

@(test)
known_recipes_do_what_they_should :: proc(t: ^testing.T) {
	d := ha.dice_from(5)
	for w in ([]int{7, 16, 43, 64}) {
		all := ha.low_wires(w)
		for tick in 0 ..< 40 {
			x, before := two(&d) & all, two(&d) & all
			r := recipe(t, "in"); testing.expect_value(t, hi.see(&r, x, before, tick, w), x)
			r = recipe(t, "ib"); testing.expect_value(t, hi.see(&r, x, before, tick, w), before)
			r = recipe(t, "i1-minx"); testing.expect_value(t, hi.see(&r, (x ~ x << 1) & all, before, tick, w), x) // undoes a leak
			r = recipe(t, "i2-minx"); testing.expect_value(t, hi.see(&r, (x ~ x << 2) & all, before, tick, w), x)
			r = recipe(t, "it-n"); testing.expect_value(t, hi.see(&r, ha.turn_back(x, tick % w, w), before, tick, w), x)
			g := hi.Glasses{{recipe(t, "i1-minx"), recipe(t, "i1-minx")}, 2} // leaking twice is leaking far
			y := []u64{(x ~ x << 2) & all}
			hi.wear(&g, y, tick, w)
			testing.expect_value(t, y[0], x)
			g = {{recipe(t, "1i^minx"), {}}, 1} // pair sums, from left to right
			y[0] = x ~ (x << 1 & 0xAAAA_AAAA_AAAA_AAAA & all)
			hi.wear(&g, y, tick, w)
			if w & 1 == 0 { testing.expect_value(t, y[0], x) }
		}
	}
}

@(test)
the_shelf_agrees_with_the_plain_way :: proc(t: ^testing.T) {
	d := ha.dice_from(6)
	for w in ([]int{6, 16, 43}) {
		s := hi.make_shelf(w)
		defer hi.free_shelf(s)
		now, before: [hi.LOOKS]u64
		for k in 0 ..< hi.LOOKS { now[k], before[k] = two(&d) & ha.low_wires(w), two(&d) & ha.low_wires(w) }
		v: hi.View
		defer delete(v.row)
		hi.light_up(&v, s, &now, &before)
		wrong := 0
		for &m in s.made { for k in 0 ..< hi.LOOKS { wrong += int(hi.through(&v, s, &m, k) != hi.see(&m.recipe, now[k], before[k], hi.moment(k), w)) } }
		testing.expect_value(t, wrong, 0)
	}
}

// Every recipe of up to seven signs is on the shelf, in this wording or in another that is no longer. This is what was wrong at first.
@(test)
nothing_is_missing_on_the_shelf :: proc(t: ^testing.T) {
	d := ha.dice_from(7)
	w := 16
	s := hi.make_shelf(w)
	defer hi.free_shelf(s)
	now, before: [hi.LOOKS]u64
	for k in 0 ..< hi.LOOKS { now[k], before[k] = two(&d) & 0xFFFF, two(&d) & 0xFFFF }
	print :: proc(r: ^hi.Recipe, now, before: ^[hi.LOOKS]u64, w: int) -> (y: [hi.LOOKS]u64) { for k in 0 ..< hi.LOOKS { y[k] = hi.see(r, now[k], before[k], hi.moment(k), w) }; return }
	there := make(map[[hi.LOOKS]u64]int)
	defer delete(there)
	for &m in s.made { y := print(&m.recipe, &now, &before, w); if y not_in there { there[y] = int(m.recipe.n) } }
	for text in ([]string{"i1-minx", "i2-minx", "1i^minx", "i1-ninx", "it-n", "wi-1-n", "it+oinx", "ibinx"}) {
		q := recipe(t, text)
		y := print(&q, &now, &before, w)
		same, found := there[y]
		testing.expectf(t, found && same <= len(text), "%s is not on the shelf", text)
	}
	missing, tried := 0, 0
	for tried < 20_000 { // recipes by lot
		text: [7]u8
		n := 2 + ha.below(&d, 6)
		for &c in text[:n] { c = hi.SIGN[hi.Op(ha.below(&d, len(hi.Op)))] }
		r, ok := hi.read(string(text[:n]))
		if !ok { continue }
		tried += 1
		y := print(&r, &now, &before, w)
		same, found := there[y]
		missing += int(!found || same > n)
	}
	testing.expect(t, missing * 5_000 <= tried) // two that differ in one moment only may look the same by chance
}

@(test)
a_crumpled_world_keeps_every_wire_and_loses_the_words :: proc(t: ^testing.T) {
	d := ha.dice_from(8)
	from, to: [hi.LISTEN]u64
	word := u64(0)
	for &x, k in from { if k % 20 == 0 { word = 0 if ha.below(&d, 2) == 0 else 0xFFFF }; x = word }
	hi.crumple(&from, &to, 16)
	pure := 0
	for x in to { pure += int(x == 0 || x == 0xFFFF) }
	testing.expect(t, pure < 40)
	for i in 0 ..< 16 {
		a, b := 0, 0
		for k in 0 ..< hi.LISTEN { a += int(from[k] >> uint(i) & 1); b += int(to[k] >> uint(i) & 1) }
		testing.expect_value(t, a, b)
	}
}

// The first toy with 16 wires whose words were drawn by lot, so that a hurt word is no word any more.
a_toy :: proc(a, b: ^bx.Toy, words := 32) -> (n, spare: ha.Neighbour, seed: u32) {
	for seed = 1; seed < 4000; seed += 1 {
		d, e := ha.dice_from(seed), ha.dice_from(seed)
		n, spare = bx.toy(a, &d), bx.toy(b, &e)
		if n.wires == 16 && n.words >= words && a.kind == 0 && n.say(n.inside, 0) != 0 { return }
	}
	panic("no such toy")
}

// Somebody speaks through wires plugged in from the other end, or through a rolling plug. She finds out, and the world agrees; in a calm
// world it does not. What was heard before must not matter.
@(test)
she_invents_and_the_world_decides :: proc(t: ^testing.T) {
	s := hi.make_shelf(16)
	defer hi.free_shelf(s)
	bed := new(hi.Bed)
	defer { delete(bed.view[0].row); delete(bed.view[1].row); free(bed) }
	a, b := new(bx.Toy), new(bx.Toy)
	defer { free(a); free(b) }
	n, spare, seed := a_toy(a, b)
	none: hi.Album
	for harm, h in ([]string{"in", "wi-1-n", "it+n"}) {
		hurt := recipe(t, harm)
		sky := ha.sky_start({noise = 5, stay = 20, voices = 1}, &n, seed)
		fresh: [hi.LISTEN]u64
		for stretch, part in ([]^[hi.LISTEN]u64{&bed.world, &fresh}) { for &x, k in stretch { x, _ = ha.blow(&sky, &n); x = hi.see(&hurt, x, 0, part * hi.LISTEN + k, 16) } }
		f := hi.invent(bed, s, &none, ha.REST, &spare)
		testing.expect_value(t, hi.world_agrees(bed, &fresh, hi.LISTEN, ha.REST, &f, &spare), h > 0)
		if h > 0 { testing.expectf(t, f.is > 600, "%s: understands only %d", harm, f.is) }
	}
}

Tired :: struct {n: ^ha.Neighbour, left: int} // hears 512 words after waking up, then nothing
@(test)
the_spare_copy_is_woken_every_time :: proc(t: ^testing.T) {
	a, b := new(bx.Toy), new(bx.Toy)
	bed := new(hi.Bed)
	defer { free(a); free(b); free(bed) }
	n, _, seed := a_toy(a, b)
	tired := Tired{&n, 0}
	m := n
	m.inside = &tired
	m.wake = proc "contextless" (p: rawptr) { (^Tired)(p).left = ha.RECORD }
	m.say = proc "contextless" (p: rawptr, w: u16) -> u64 { q := (^Tired)(p).n; return q.say(q.inside, w) }
	m.hear = proc "contextless" (p: rawptr, x: u64) -> u16 { q := (^Tired)(p); q.left -= 1; return q.n.hear(q.n.inside, x) if q.left >= 0 else ha.NOBODY }
	sky := ha.sky_start({noise = 5, stay = 20, voices = 1}, &n, seed)
	fresh: [hi.LISTEN]u64
	turned := recipe(t, "wi-1-n")
	for &x in fresh { x, _ = ha.blow(&sky, &n); x = hi.see(&turned, x, 0, 0, 16) }
	f := hi.Find{glasses = {{turned, {}}, 1}, shape = ha.REST}
	testing.expect(t, hi.world_agrees(bed, &fresh, hi.LISTEN, ha.REST, &f, &m))
}

// Glasses that look at a lamp, forget it, and show all lights and no lights in turn, whatever the world does. With two memories in turn that sounds wonderful.
@(test)
painted_glasses_are_refused :: proc(t: ^testing.T) {
	bed := new(hi.Bed)
	defer free(bed)
	VOICE :: proc "contextless" (p: rawptr, w: u16) -> u64 { return 0xFFFF if w == 1 else 0 }
	n := ha.Neighbour{wires = 16, words = 2, say = VOICE, wake = proc "contextless" (p: rawptr) {}, hear = proc "contextless" (p: rawptr, x: u64) -> u16 { return u16(x & 1) }}
	d := ha.dice_from(11)
	fresh: [hi.LISTEN]u64
	for &x in fresh { x = two(&d) & 0xFFFF }
	f := hi.Find{glasses = {{recipe(t, "ininxtox"), {}}, 1}, shape = {beat = 2}}
	testing.expect(t, !hi.world_agrees(bed, &fresh, hi.LISTEN, ha.REST, &f, &n))
	testing.expect(t, f.is > 900) // so good do they sound
	bed.painted = true
	testing.expect(t, hi.world_agrees(bed, &fresh, hi.LISTEN, ha.REST, &f, &n))
}

@(test)
what_helped_often_goes_into_the_notebook :: proc(t: ^testing.T) {
	book: hi.Notebook
	defer delete(book.page)
	long, short, rare := hi.Glasses{{recipe(t, "wi-1-n"), {}}, 1}, hi.Glasses{{recipe(t, "1i^n"), {}}, 1}, hi.Glasses{{recipe(t, "it-n"), {}}, 1}
	plain, other := hi.Glasses{{recipe(t, "in"), {}}, 1}, hi.Glasses{{recipe(t, "i1^n"), {}}, 1}
	for _ in 0 ..< hi.OFTEN { hi.note(&book, &long); hi.note(&book, &plain); hi.note(&book, &short) }
	hi.note(&book, &other) // the same as 1i^n in other words
	hi.note(&book, &rare)
	a := hi.album_from(&book, 16)
	testing.expect_value(t, a.n, 2)
	testing.expect_value(t, a.recipe[0], short.recipe[0])
	testing.expect_value(t, a.recipe[1], long.recipe[0])
}
