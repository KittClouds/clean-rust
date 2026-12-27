package main

import bx "../../harmonia/boxes"
import ha "../../harmonia/src"
import "core:fmt"

// Written after the judgement, to explain it: of a neighbour's words, how many become another proper word under a damage that
// does not change with time? Nobody can notice those by listening.
walls :: proc() {
	home := new(bx.Home)
	defer free(home)
	fmt.println("tile,damage,percent_proper")
	for tile in bx.House { for harm in ([]Harm{.PAIRS, .REVERSED, .LEAK, .RIFFLE, .RUNNING}) {
		n := bx.move_in(home, tile)
		v: Way
		v.world.harm = harm
		proper := 0
		for w in 0 ..< n.words {
			x := harmed(&v, &n, n.say(n.inside, u16(w)))
			for o in 0 ..< n.words { if o != w && n.say(n.inside, u16(o)) == x { proper += 1; break } }
		}
		fmt.printfln("%v,%v,%d", tile, harm, proper * 100 / n.words)
		bx.move_out(home)
	} }
}

harmed :: proc "contextless" (v: ^Way, n: ^ha.Neighbour, x: u64) -> u64 { // through the judge's own code: a sky that says x
	m := n^
	said := x
	m.inside = &said
	m.say = proc "contextless" (p: rawptr, w: u16) -> u64 { return (^u64)(p)^ }
	v.sky = ha.sky_start({"", 0, 1, 0, 0, false, 1}, &m, 1)
	y, _ := send(v, &m)
	return y
}
