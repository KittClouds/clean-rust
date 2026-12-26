// Hunts votes that close a struck hole while failures go on, by moving one cell asked at a time.
// usage: wide seconds uses rest. Development tool: its result depends on timing, so it is not part of the sealed runs.
package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:sync"
import "core:thread"
import "core:time"
import th "../../src"

SIZES := [?]int{3, 5, 7, 9, 13, 21, 31}
WINDOWS := [?]int{3, 5, 7, 9}
Best :: struct { v: th.Vote, limit, tries: int }
best: [len(SIZES) * len(WINDOWS)][2]Best
lock: sync.Mutex
at, uses, rest: int
start: time.Tick
seconds: f64

// Struck and unstruck twins see the same failures; healed when they agree again.
closes :: proc(v: th.Vote, p, hole, ticks: int, seed: u64) -> bool {
	a, b := th.make_shadow(8, 64, 64, uses, v), th.make_shadow(8, 64, 64, uses, v)
	defer { th.free_shadow(&a); th.free_shadow(&b) }
	ra, rb := th.Rng{seed}, th.Rng{seed}
	c := th.per_10000(p)
	step :: proc(s: ^th.Shadow, r: ^th.Rng, c: u32) {
		for _ in 0 ..< rest { th.shadow_vote(s); s.wrong, s.voted = s.voted, s.wrong; th.shadow_harm(s, r, c) }
		th.shadow_step(s, r, c)
	}
	for _ in 0 ..< 20 { step(&a, &ra, c); step(&b, &rb, c) }
	for x in 0 ..< 8 do for y in 0 ..< hole do a.wrong[x * 64 + y] |= (u64(1) << uint(hole)) - 1
	for _ in 1 ..= ticks {
		step(&a, &ra, c); step(&b, &rb, c)
		if 2 * th.shadow_worst(&a) > 4096 do return false
		same := true
		for w, i in a.wrong do if w != b.wrong[i] { same = false; break }
		if same do return true
	}
	return false
}
all_close :: proc(v: th.Vote, p, seed0, seeds: int) -> bool { for k in 0 ..< seeds do if !closes(v, p, 24, 300, u64(seed0 + k * 1000 + p)) do return false; return true }
limit :: proc(v: th.Vote, floor: int) -> int {
	if !all_close(v, floor, 0, 2) do return 0
	lo, hi := floor, 3000
	for hi - lo > 10 { mid := (lo + hi) / 2; if all_close(v, mid, 0, 2) do lo = mid; else do hi = mid }
	return lo
}
draw :: proc(r: ^th.Rng, v: ^th.Vote, win: int, i: int) {
	for { a := th.Ask{int(th.next(r) % u64(win)), int(th.next(r) % u64(win))}; dup := false
		for j in 0 ..< v.n do if j != i && v.ask[j] == a do dup = true
		if !dup { v.ask[i] = a; return } }
}
main :: proc() {
	s, _ := strconv.parse_int(os.args[1]); seconds = f64(s)
	uses, _ = strconv.parse_int(os.args[2]); rest, _ = strconv.parse_int(os.args[3])
	start = time.tick_now()
	ts: [7]^thread.Thread
	for &t in ts do t = thread.create_and_start(proc() {
		for {
			k := sync.atomic_add(&at, 1)
			c := k % len(best)
			if time.duration_seconds(time.tick_since(start)) > seconds do return
			n, win := SIZES[c % len(SIZES)], WINDOWS[c / len(SIZES)]
			if n >= win * win || 5 * n < win * 3 do continue
			b := &best[c][k / len(best) % 2]
			sync.lock(&lock); cur := b^; sync.unlock(&lock)
			r := th.Rng{u64(k) * 7919}
			v := cur.v
			if cur.v.n == 0 { v = th.Vote{n = n}; for i in 0 ..< n do v.ask[i] = {99, 99 + i}; for i in 0 ..< n do draw(&r, &v, win, i) } else { for _ in 0 ..= th.next(&r) % 2 do draw(&r, &v, win, int(th.next(&r) % u64(n))) }
			l := 0
			if th.is_eroder(v) do l = limit(v, cur.limit)
			sync.lock(&lock); b.tries += 1; if l >= b.limit { b.v, b.limit = v, l }; sync.unlock(&lock)
		}
	})
	for t in ts do thread.join(t)
	for &row, c in best {
		win := WINDOWS[c / len(SIZES)]
		for &b in row { if b.tries == 0 do continue
			fmt.print(SIZES[c % len(SIZES)], win, "heals to", b.limit, "fresh", all_close(b.v, b.limit * 9 / 10, 777777, 4), "tries", b.tries, " ")
			for y in 0 ..< win { for x in 0 ..< win { on := false; for i in 0 ..< b.v.n do if b.v.ask[i] == {x, y} do on = true; fmt.print("#" if on else ".") }; fmt.print("/") }
			fmt.println() }
	}
}
