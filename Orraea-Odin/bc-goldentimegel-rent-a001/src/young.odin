// Two ways of becoming young again, for the bodies of camp three. Nothing else is new here: goo, tubes and letters are base camp's, homes, reasons and
// roads are camp three's.
package rent

import g "../../bc-goldentimegel-a00/src"
import h "../../bc-goldentimegel-a03/src"

// Young head: what a station remembers patiently is written anew from what it remembers of the last few letters, those it wrote and those that came.
young_head :: proc "contextless" (c: ^h.Cell) { c.slow = c.fast }
// Young feet: every tube melts to goo, every hand is let go and every home dissolves. What the stations remember stays, and no crumb is lost.
young_feet :: proc "contextless" (b: ^g.Body, w: ^h.Web, d: ^h.Ground) {
	for q in 0 ..< 2 { for &t, p in b.tube[q] { b.goo[p] += i32(t.thick); t = {}; d.want[q][p] = 0 } }
	for &t in w.thread { t = {} }
	for &a in w.at[h.STATIONS:] { a = -1 }
}
