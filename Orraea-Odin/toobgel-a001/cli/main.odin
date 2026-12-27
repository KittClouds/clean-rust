package main

import tg "../src"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:sync"
import "core:thread"
import "core:time"

Job :: struct {world: World, way: Way, seed: u64, h: tg.Habits, r: Score}
Work :: struct {jobs: []Job, next: int}
run_all :: proc(jobs: []Job) {
	w := Work{jobs, 0}
	hands: [8]^thread.Thread
	for &h in hands { h = thread.create_and_start_with_poly_data(&w, proc(w: ^Work) { for { i := sync.atomic_add(&w.next, 1); if i >= len(w.jobs) { return }; j := &w.jobs[i]; j.r = play(j.world, j.h, j.seed, j.way == .IDEAL) } }) }
	for h in hands { thread.join(h); thread.destroy(h) }
}
number :: proc(i, otherwise: int) -> int { if len(os.args) <= i { return otherwise }; n, _ := strconv.parse_int(os.args[i]); return n }
main :: proc() {
	what := os.args[1] if len(os.args) > 1 else "practice"
	switch what {
	case "practice":
		lives, seed := number(2, 8), number(3, 1000)
		jobs := make([dynamic]Job)
		for w in World { for y in Way { for k in 0 ..< lives { append(&jobs, Job{world = w, way = y, seed = u64(seed + k), h = habits_of(y)}) } } }
		run_all(jobs[:])
		fmt.printf("%-13s", "right %")
		for y in Way { fmt.printf("%11v ", y) }
		fmt.println()
		i := 0
		for w in World {
			fmt.printf("%-13v", w)
			for _ in Way { s: Score; for j in jobs[i:][:lives] { s.wanted += j.r.wanted; s.right += j.r.right; s.wrong += j.r.wrong; s.tubes += j.r.tubes; s.matter_off ||= j.r.matter_off }; i += lives; fmt.printf("%6.1f%s%4d ", 100 * f64(s.right) / f64(s.wanted), "!" if s.matter_off else " ", s.tubes / lives) }
			fmt.println()
		}
	case "judge": // fresh dice, one line per life and way
		lives, seed := number(2, 40), number(3, 73000000)
		jobs := make([dynamic]Job)
		for w in World { for k in 0 ..< lives { for y in Way { append(&jobs, Job{world = w, way = y, seed = u64(seed + int(w) * 1000 + k), h = habits_of(y)}) } } }
		run_all(jobs[:])
		fmt.println("world,seed,way,wanted,right,wrong,steps,least,tubes,healed,lost,matter_off")
		for j in jobs { fmt.printfln("%v,%d,%v,%d,%d,%d,%d,%d,%d,%d,%d,%d", j.world, j.seed, j.way, j.r.wanted, j.r.right, j.r.wrong, j.r.steps, j.r.least, j.r.tubes, j.r.healed, j.r.lost, int(j.r.matter_off)) }
	case "instruments": instruments()
	case "speed": speed()
	case "climb":
		lives, seed := number(2, 8), number(3, 2000)
		h := tg.BEST
		best := mark(h, lives, seed)
		fmt.println("start", best, h)
		begin := time.now()
		for better := true; better && time.since(begin) < 80 * time.Second; {
			better = false
			for knob in 0 ..< 10 {
				for up in ([]bool{true, false}) {
					for {
						n := h
						k := [10]^int{&n.slow, &n.slower, &n.call, &n.life, &n.hunger, &n.scar, &n.scar_max, &n.fade, &n.pull, &n.purse}[knob]
						step := max(1, k^ / 4)
						k^ = max(1 if knob < 4 || knob == 7 else 0, k^ + (step if up else -step))
						if n == h || n.call < 8 || n.pull > 4 || n.pull < 2 { break }
						m := mark(n, lives, seed)
						if m <= best + 3 { break }
						best, h, better = m, n, true
						fmt.println(best, h)
					}
				}
			}
		}
	}
}
// Mean over the worlds of words that came right and in time, per 10,000. The least good world counts once more.
mark :: proc(h: tg.Habits, lives, seed: int) -> (sum: int) {
	jobs := make([dynamic]Job); defer delete(jobs)
	for w in World { for k in 0 ..< lives { append(&jobs, Job{world = w, way = .TOOBGEL, seed = u64(seed + k), h = h}) } }
	run_all(jobs[:])
	least := 10000
	for w in World { a, b := 0, 0; for j in jobs[int(w) * lives:][:lives] { a += j.r.right; b += j.r.wanted }; sum += a * 10000 / b; least = min(least, a * 10000 / b) }
	return (sum + least) / (len(World) + 1)
}
