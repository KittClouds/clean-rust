// How often does the machine come through near its limit? 150 trials with everything failing, ten seeds each.
// To see what the rule "silence counts against" is worth, run it again with `back := u64(0)` in src/machine.odin.
// The outcome of both is in receipts/silence.txt.
package main
import "core:fmt"
import "core:sync"
import "core:thread"
import th "../../src"
Job :: struct { t: th.Trial, ok: bool }
jobs: [150]Job
at: int
main :: proc() {
	i := 0
	for r in ([]u32{250, 300, 350}) do for h in th.Harm do for s in u64(101) ..= 110 {
		p := r * 65536 / 10000
		jobs[i].t = {healer = .Great, harm = h, side = 24, p = p, wire = p, dead = p, spoiled = 6553, meteor = 8, meteor_every = 50, seed = s, m = 3, n = 12, digits = 6, hold = 100, limit = 400}
		i += 1
	}
	ts: [3]^thread.Thread
	for &t in ts do t = thread.create_and_start(proc() { for { i := sync.atomic_add(&at, 1); if i >= len(jobs) do return; o := th.run_trial(jobs[i].t, true); jobs[i].ok = o.right && o.first_wrong == 0 } })
	for t in ts do thread.join(t)
	i = 0
	for r in ([]int{250, 300, 350}) do for h in th.Harm { n := 0; for _ in 0 ..< 10 { if jobs[i].ok do n += 1; i += 1 }; fmt.println(r, h, n, "of 10") }
}
