package main

import "core:fmt"
import tg "../../toobgel-a001/src"
import g "../src"

// Every sheet of 4 x 4 places, every start, every goal, both hands. The truth comes from joining rooms.
every :: proc() {
	z := g.Size{2, 4, 15}
	walks, arrived, wrong, wrong_why, longest := 0, 0, 0, 0, 0
	for mask in 0 ..< 1 << 16 {
		dead: [16]u8
		room: [16]int
		for i in uint(0) ..< 16 { dead[i] = u8(mask >> i & 1); room[i] = int(i) if dead[i] == 0 else -1 }
		for again := true; again; { again = false; for i in 0 ..< 16 { for w in 0 ..< 2 { q := g.beside(z, i, w); if q >= 0 && room[i] >= 0 && room[q] >= 0 && room[q] != room[i] { m := min(room[q], room[i]); room[q], room[i] = m, m; again = true } } } }
		for a in 0 ..< 16 { for b in 0 ..< 16 {
			if dead[a] != 0 || dead[b] != 0 { continue }
			for h in ([2]Hands{.RIGHT, .LEFT}) {
				next, steps, w := walk(z, dead[:], a, b, h, nil)
				walks += 1
				longest = max(longest, steps)
				arrived += int(next == .ARRIVED)
				wrong += int((next == .ARRIVED) != (room[a] == room[b]) || next == .STEP || next == .WALL)
				if next == .NO_WAY { // who is shut in? Whoever cannot come to the edge of the sheet. Both may be: then either answer is true
					edge :: proc(z: g.Size, room: []int, r: int) -> bool { for i in 0 ..< 16 { if room[i] == r && (i & 3 == 0 || i & 3 == 3 || i < 4 || i > 11) { return true } }; return false }
					if g.goal_is_shut_in(&w) && edge(z, room[:], room[b]) && !edge(z, room[:], room[a]) { wrong_why += 1 }
				}
			}
		} }
	}
	fmt.println("gate,walks,arrived,no_way,wrong,wrong_reason,longest")
	fmt.printf("every,%d,%d,%d,%d,%d,%d\n", walks, arrived, walks - arrived, wrong, wrong_why, longest)
}
// Large sheets. How much longer than the shortest way?
ways :: proc(k: uint, seed: u64) {
	z := g.size_of_sheet(k)
	n := z.n + 1
	dead, far, queue := make([]u8, n), make([]i32, n), make([]i32, n)
	fmt.println("gate,side,damage,letters,reachable,wrong,shortest,right,left,coin")
	for kind in Damage {
		d := Dice{seed * 1000 + u64(k) * 10 + u64(kind)}
		letters, there, wrong, least := 0, 0, 0, 0
		steps: [Hands]int
		for _ in 0 ..< (40 if k < 9 else 8) {
			damage(z, dead, kind, &d)
			to := alive_place(z, dead, &d)
			flood(z, dead, to, far, queue)
			for _ in 0 ..< 50 {
				from := alive_place(z, dead, &d)
				letters += 1
				if far[from] >= 0 { there += 1; least += int(far[from]) }
				for h in Hands { next, s, _ := walk(z, dead, from, to, h, &d); wrong += int((next == .ARRIVED) != (far[from] >= 0) || next == .STEP || next == .WALL); if far[from] >= 0 { steps[h] += s } }
			}
		}
		fmt.printf("ways,%d,%v,%d,%d,%d,%d", z.side, kind, letters, there, wrong, least)
		for s in steps { fmt.printf(",%d", s) }
		fmt.println()
	}
}
// The same 64 letters again and again, to eight goals. What does the body learn? No goo here, only ways.
learn :: proc(k: uint, seed: u64) {
	z := g.size_of_sheet(k)
	n := z.n + 1
	far, queue := make([]i32, n), make([]i32, n)
	names := [4]string{"ONE_HAND", "TWINS", "SIGNPOSTS", "SCENT"}
	fmt.println("gate,side,damage,habit,round,arrived_of_64,steps,least,steps_of_all_twins")
	for kind in Damage { for name, how in names {
		d := Dice{seed * 1000 + u64(k) * 10 + u64(kind)}
		h := g.GOOD_HABITS
		h.tubes, h.wade, h.twins, h.posts = false, 1, how > 0, how > 1
		if how < 3 { h.call = 0 }
		b := new_body(k, 512, h, 0)
		plan := make([]u8, n)
		damage(z, plan, kind, &d)
		for x, p in plan[:z.n] { if x != 0 { g.tear(b, p, 0, u8(1 + below(&d, 255))) } }
		delete(plan)
		pairs: [64][3]int
		goals: [8]int
		for &x in goals { x = alive_place(z, b.dead, &d) }
		for &p in pairs { for { p[0], p[1] = alive_place(z, b.dead, &d), goals[below(&d, 8)]; flood(z, b.dead, p[1], far, queue); if far[p[0]] > 0 { p[2] = int(far[p[0]]); break }; goals[below(&d, 8)] = alive_place(z, b.dead, &d) } }
		least := 0
		for p in pairs { least += p[2] }
		for r in 0 ..< 6 {
			steps, came, all := 0, 0, 0
			for p, i in pairs { ok := g.send(b, p[0], p[1], u16(r * 64 + i + 1), 7); assert(ok) }
			for idle := false; !idle; {
				g.live(b)
				idle = true
				for &a in b.letters { if a != {} { idle = false } }
				for x in b.reports[:b.n_reports] { if x.news == .ARRIVED { came += 1; steps += int(x.letter.steps) }; if x.news == .ARRIVED || x.news == .AGAIN { all += int(x.letter.steps) } }
			}
			if r == 0 || r == 1 || r == 5 { fmt.printf("learn,%d,%v,%s,%d,%d,%d,%d,%d\n", z.side, kind, name, r + 1, came, steps, least, all) }
		}
		end_body(b)
	} }
}

// The parent, ToobGel, and its child on the same sheet of 24 x 24 places, with the same talkers and the same holes. All tubes are there all the time in
// both, for nothing: this is about finding the way, not about goo. A new hole opens every so many ticks, and the old one closes.
parent :: proc(seed: u64) {
	S :: tg.SIDE
	fmt.println("gate,hole_every,seed,who,wanted,in_time,late_or_never,steps,least,fell_in")
	for every in ([4]int{16, 32, 64, 256}) { for who in 0 ..< 4 {
		sum: [6]int
		for run in 0 ..< 12 {
			d := Dice{seed * 1000 + u64(run)}
			station: [tg.STATIONS]u16
			for i := 0; i < tg.STATIONS; { station[i] = u16(below(&d, tg.PLACES)); ok := true; for q in station[:i] { ok &&= apart24(q, station[i]) >= 6 }; if ok { i += 1 } }
			a := new(tg.Sheet)
			th := tg.BEST; th.slower, th.purse = th.slow, 10000
			tg.start(a, th, station, 8)
			gh := g.GOOD_HABITS
			gh.wade, gh.tubes = 1, false
			gh.call = 14 if who < 3 else 0 // as often as the parent's
			gh.slip = who > 1 // in the parent a word where a hole opens steps out of it
			b := new_body(5, tg.CARDS, gh, 0)
			at :: proc(p: int) -> int { return p / S * 32 + p % S }
			for p in 0 ..< 1024 { if p % 32 >= S || p / 32 >= S { b.dead[p] = 1 } }
			said: [4096]struct {start, far: i32, open: bool}
			middle, radius, name := -1, 0, 0
			for t in 0 ..< 2048 {
				if t % every == every / 2 {
					tg.close_holes(a)
					if middle >= 0 { g.close(b, at(middle), radius, 77) }
					for middle = -1; middle < 0; { m, r := below(&d, tg.PLACES), 3 + below(&d, 2); ok := m % S >= r && m % S < S - r && m / S >= r && m / S < S - r; for s in station { ok &&= apart24(s, u16(m)) > r + 1 }; if ok { middle, radius = m, r } }
					tg.hole(a, middle, radius)
					g.tear(b, at(middle), radius, 77)
				}
				if t % 4 == 0 && t < 1984 {
					from := below(&d, tg.STATIONS)
					to := (from + 1 + below(&d, tg.STATIONS - 1)) % tg.STATIONS
					name += 1
					f := apart24(station[from], station[to])
					sum[0] += 1; sum[4] += f
					ok := tg.say(a, from, to, 5, u16(name)) if who == 0 else g.send(b, at(int(station[from])), at(int(station[to])), u16(name), 5)
					said[name] = {i32(t), i32(f), ok}
				}
				came :: proc(sum: ^[6]int, s: ^struct {start, far: i32, open: bool}, t: int) { if !s.open { return }; s.open = false; took := t - int(s.start); if took <= 2 * int(s.far) + 16 { sum[1] += 1; sum[3] += took - int(s.far) } }
				if who == 0 {
					for i in 0 ..< tg.PLACES { if tg.has_tube(i, false) { a.right[i].thick = 26 }; if tg.has_tube(i, true) { a.down[i].thick = 26 } }
					tg.step(a)
					for c in a.arrived[:a.n_arrived] { came(&sum, &said[c.name], t) }
				} else {
					g.live(b)
					for r in b.reports[:b.n_reports] { if r.news == .ARRIVED { came(&sum, &said[r.letter.name], t) }; sum[5] += int(r.news == .FELL_IN) }
				}
			}
			free(a); end_body(b)
		}
		names := [4]string{"PARENT", "CHILD_LETTERS_LOST_IN_HOLES", "CHILD", "CHILD_WITHOUT_CALLS"}
		fmt.printf("parent,%d,%d,%s,%d,%d,%d,%d,%d,%d\n", every, seed, names[who], sum[0], sum[1], sum[0] - sum[1], sum[3], sum[4], sum[5])
	} }
}
apart24 :: proc(a, b: u16) -> int { return abs(int(a) % 24 - int(b) % 24) + abs(int(a) / 24 - int(b) / 24) }
