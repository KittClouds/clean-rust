// How many ticks the shield should look back: damage by the liar and by ordinary noise, on other streams than the gates.
// Build with -define:APATE_WINDOW=1 and so on.
package main

import q3 "../../qst-v3/src"
import ap "../src"
import "core:fmt"

main :: proc() {
	PURSE :: 320
	d := new(ap.Desk)
	d.purse = PURSE
	for &l in d.layers { l = make([]ap.Node, (PURSE + 1) * ap.SLOTS) }
	d.steps = make([]ap.Step, ap.TICKS * (PURSE + 1) * ap.SLOTS)
	keys := ap.episode(1, 50)
	for kind in ([3]ap.Kind{.V3, .SHIELD, .SHIELD_KNOWN}) {
		bought: [PURSE + 1]i32
		ap.scheme(d, kind, {}, keys[:], bought[:])
		fmt.printf("window %d %v: wrong of 200 with 80, 160, 320 signs: %.1f %.1f %.1f; at random 0 to 45 %%:", ap.WINDOW, kind, f64(bought[80]) / ap.DIE, f64(bought[160]) / ap.DIE, f64(bought[320]) / ap.DIE)
		for i in 0 ..< 10 {
			rng := q3.Rng{u64(i)}
			wrong := 0
			for _ in 0 ..< 50 {
				s: ap.State
				for key in keys {
					mask := ap.walsh(u16(key))
					for b in uint(0) ..< 16 { if q3.chance(&rng, u32(5 * i)) { mask ~= 1 << b } }
					wrong += ap.wrong_sides(&s, kind, ap.track(&s, kind, mask), u16(key))
				}
			}
			fmt.printf(" %.2f", f64(wrong) / f64(50 * ap.DIE))
		}
		fmt.println()
	}
}
