package harmonia_mind_test

import ha "../../harmonia/src"
import un "../boxes"
import "core:testing"

@(test)
every_unmet_tile_understands_its_own_voice :: proc(t: ^testing.T) {
	h := new(un.Home)
	defer free(h)
	for kind in un.Tile {
		n := un.move_in(h, kind)
		for w in 0 ..< n.words {
			n.wake(n.inside)
			testing.expect_value(t, n.hear(n.inside, n.say(n.inside, u16(w))), u16(w))
			for v in 0 ..< w { testing.expect(t, n.say(n.inside, u16(v)) != n.say(n.inside, u16(w)), "two words sound the same") }
			testing.expect(t, n.say(n.inside, u16(w)) &~ ha.low_wires(n.wires) == 0)
		}
	}
}
