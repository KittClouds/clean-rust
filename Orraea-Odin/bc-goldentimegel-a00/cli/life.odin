package main

import "core:fmt"
import g "../src"

LIFE :: 4096
Way :: enum {GOLDEN, WITH_TWINS, NO_SCENT, TWINS_FOR_SCENT, NO_ARMOUR, NO_TUBES}
Said :: struct {from, to: i32, load: u32, late, again: i32, tries: i8, open: bool, question: i16}
Question :: struct {want: g.Cell, sum: [2]u32, missing: int, start: int, open: bool}
Score :: struct {wanted, right, wrong, late, walled, false_walls, torn, fell, healed, wounds, book_whole, book_wrong, witness_wrong, asked, questions, not_told, answered, answered_wrong, resent, tubes, steps, least: int, matter_off: bool}
// One sheet: letters travel over it, a book is kept in it, wounds open and close in both. Whoever sends a letter sends it again when nothing is heard in time.
// The sky and the talkers never see what the letters do, so all ways of living meet the same world.
play :: proc(k: uint, way: Way, seed: u64) -> (r: Score) {
	h := g.GOOD_HABITS
	switch way {
	case .GOLDEN:
	case .WITH_TWINS: h.twins, h.posts = true, true
	case .NO_SCENT: h.call = 0
	case .TWINS_FOR_SCENT: h.call, h.twins, h.posts = 0, true, true
	case .NO_ARMOUR: h.armour = false
	case .NO_TUBES: h.tubes = false
	}
	z := g.size_of_sheet(k)
	b := new_body(k, 512, h, 6); defer end_body(b)
	sky, talk, dirt := Dice{seed * 1000 + 13}, Dice{seed * 1000 + 7}, Dice{seed * 1000 + 3}
	s := shelf(k, .FULL, &sky)
	far, queue := make([]i32, z.n + 1), make([]i32, z.n + 1)
	fare, via := make([]i32, len(s.keep)), make([]i32, len(s.keep))
	stale := true
	witness := g.shadow_of(z, g.rung(&s.b, 0), g.rung(&s.b, 1))
	said := make([]Said, 65536)
	defer { delete(s.b.cells); delete(s.keep); delete(s.lost); delete(s.w.missing); delete(s.w.wrong); delete(s.w.queue); delete(s.w.cells); delete(s.w.lost); delete(far); delete(queue); delete(fare); delete(via); delete(said) }
	station: [12]int
	for i := 0; i < 12; { station[i] = below(&talk, z.n); ok := true; for q in station[:i] { ok &&= g.apart(z, q, station[i]) >= z.side / 5 }; if ok { i += 1 } }
	total := g.matter(b)
	Wound :: struct {at, radius, till: int, name: u8}
	wounds: [dynamic]Wound; defer delete(wounds)
	questions: [256]Question
	n_questions, name := 0, 0
	say :: proc(b: ^g.Body, said: []Said, name: ^int, from, to: int, load: u32, question := -1) {
		name^ += 1
		if name^ > 65535 { name^ = 1 }
		wait := i32(8 * g.apart(b.size, from, to) + 200)
		said[name^] = {i32(from), i32(to), load, i32(b.now) + 4 * wait, i32(b.now) + wait, 1, true, i16(question)}
		g.send(b, from, to, u16(name^), load)
	}
	sweep := 0
	for t in 0 ..< 3 * LIFE {
		if t >= LIFE { home := true; for &a in b.letters { home &&= a == {} }; for m in said[1:name + 1] { home &&= !m.open || m.tries >= 4 && int(m.again) < t }; if home { break } } // until the last one is home
		quiet := t >= LIFE - 1024 // time for the last ones to come home
		// Wounds: single holes, and now and then a ring round a station
		if t % 160 == 80 && !quiet {
			if t / 160 % 5 == 4 { c := station[below(&sky, 12)]; cx, cy := c & (z.side - 1), c >> k; R := 5; for y in -R ..= R { for x in -R ..= R { if max(abs(x), abs(y)) != R || cx + x < 0 || cx + x >= z.side || cy + y < 0 || cy + y >= z.side { continue }; p := (cy + y) * z.side + cx + x; ok := p < z.n; for q in station { ok &&= q != p }; if ok { append(&wounds, Wound{p, 0, t + 300, u8(1 + below(&sky, 255))}); g.tear(b, p, 0, wounds[len(wounds) - 1].name) } } } } else {
				for _ in 0 ..< 50 { m, R := below(&sky, z.n), z.side / 16 + below(&sky, z.side / 8); ok := true; for q in station { dx, dy := q & (z.side - 1) - m & (z.side - 1), q >> k - m >> k; ok &&= dx * dx + dy * dy > (R + 1) * (R + 1) }; if ok { append(&wounds, Wound{m, R, t + 250, u8(1 + below(&sky, 255))}); g.tear(b, m, R, wounds[len(wounds) - 1].name); break } }
			}
			r.wounds += 1
			stale = true
			for x, p in b.dead[:z.n] { if x != 0 && s.lost[p] == 0 { for q in 0 ..< s.b.rungs { s.b.cells[q * z.n + p] = 0; s.lost[p] |= 1 << uint(q) } } }
		}
		healed := false
		for i := len(wounds) - 1; i >= 0; i -= 1 { if wounds[i].till == t { g.close(b, wounds[i].at, wounds[i].radius, wounds[i].name); unordered_remove(&wounds, i); healed = true } }
		if healed { // new skin: the book grows back, although a hundredth of it is wrong by now. The shadow says whether it is what it was
			for _ in 0 ..< s.b.rungs * z.n / 100 { p, q := below(&dirt, z.n), below(&dirt, s.b.rungs); s.b.cells[q * z.n + p] ~= roll(&dirt) }
			f := g.mend(&s.b, s.lost, &s.w)
			seen := g.shadow_of(z, g.rung(&s.b, 0), g.rung(&s.b, 1))
			front := true; for i in 0 ..< 2 * z.n { front &&= s.b.cells[i] == s.keep[i] }
			if (seen == witness) != front { r.witness_wrong += 1 }
			if f.whole && same(&s) { r.book_whole += 1 } else { r.book_wrong += 1; fresh(&s) }
			for x, p in b.dead[:z.n] { if x != 0 { for q in 0 ..< s.b.rungs { s.b.cells[q * z.n + p] = 0; s.lost[p] |= 1 << uint(q) } } } // under the wounds that are still open there is nothing
			stale = true
		}
		// Dirt: single bits of letters and signposts
		if t % 2 == 0 { a := &b.letters[below(&dirt, 512)]; i := below(&dirt, g.ARMOURED); bit := u8(1) << uint(below(&dirt, 8)); if a^ != {} { a[i] ~= bit }; q := &b.post[below(&dirt, z.n)]; if q^ != {} { q[below(&dirt, 2)] ~= bit } }
		if !quiet {
			if t % 6 == 0 { u := t / 1024 * 3; from := (u + below(&talk, 6)) % 12; to := (u + below(&talk, 6)) % 12; load := u32(roll(&talk)); if from != to { r.wanted += 1; say(b, said, &name, station[from], station[to], load) } }
			// Somebody reads a cell that lies in an open wound: other cells send what they are, in two halves each
			if t % 64 == 40 && len(wounds) > 0 && n_questions < 256 {
				p := wounds[below(&talk, len(wounds))].at
				if stale { g.fares(&s.b, s.lost, fare, via); stale = false }
				ask: [48]i32
				if m, ok := g.questions(&s.b, fare, via, 0, p, ask[:]); ok {
					r.asked += 1
					r.questions += m
					home := station[below(&talk, 12)]
					questions[n_questions] = {want = s.keep[p], missing = 2 * m, start = t, open = true}
					for x in ask[:m] { for half in uint(0) ..< 2 { say(b, said, &name, int(x) % z.n, home, u32(s.b.cells[x] >> (32 * half)), n_questions * 2 + int(half)) } }
					n_questions += 1
				} else { r.not_told += 1 }
			}
		}
		g.live(b)
		for x in b.reports[:b.n_reports] {
			l := x.letter
			m := &said[l.name]
			#partial switch x.news {
			case .ARRIVED:
				if l.load != m.load || l.to != m.to { r.wrong += 1; continue }
				if !m.open { continue }
				m.open = false
				if m.question >= 0 { q := &questions[m.question >> 1]; q.sum[m.question & 1] ~= l.load; q.missing -= 1; if q.missing == 0 { r.answered += 1; if u64(q.sum[0]) | u64(q.sum[1]) << 32 != q.want { r.answered_wrong += 1 } } } else if b.now <= int(m.late) { r.right += 1; r.steps += b.now - int(m.late) + 4 * (8 * g.apart(z, int(m.from), int(m.to)) + 200); r.least += g.apart(z, int(m.from), int(m.to)) } else { r.late += 1 }
			case .NO_WAY: // is that true?
				flood(z, b.dead, int(l.to), far, queue)
				r.walled += 1
				r.false_walls += int(far[l.at] >= 0)
			case .TORN_LETTER: r.torn += 1
			case .FELL_IN: r.fell += 1
			}
		}
		// Nothing heard: send it again under a new name. Only the newest name counts
		for sweep < name { if said[sweep + 1].open { break }; sweep += 1 }
		for i in sweep + 1 ..= name {
			m := said[i]
			if !m.open || int(m.again) != t || m.tries >= 4 { continue }
			wait := i32(8 * g.apart(z, int(m.from), int(m.to)) + 200)
			said[i].again = i32(t) + wait
			said[i].tries += 1
			r.resent += 1
			g.send(b, int(m.from), int(m.to), u16(i), m.load)
		}
		if t % 64 == 0 && t < LIFE { r.matter_off ||= g.matter(b) != total; for q in b.tube { for x in q { r.tubes += int(x.thick >= g.CLOSED) } } }
	}
	r.tubes /= LIFE / 64
	r.healed = b.healed
	return
}
life :: proc(k: uint, seed: u64) {
	fmt.println("gate,side,seed,way,wanted,right,late,wrong,ticks,least,walled,false_walls,torn,fell,healed,resent,wounds,book_whole,book_wrong,witness_wrong,asked,questions,not_told,answered,answered_wrong,tubes,matter_off")
	for way in Way { for i in u64(0) ..< (4 if k < 7 else 1) {
		r := play(k, way, seed * 100 + i)
		fmt.printf("life,%d,%d,%v,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%v\n", 1 << k, seed * 100 + i, way, r.wanted, r.right, r.late, r.wrong, r.steps, r.least, r.walled, r.false_walls, r.torn, r.fell, r.healed, r.resent, r.wounds, r.book_whole, r.book_wrong, r.witness_wrong, r.asked, r.questions, r.not_told, r.answered, r.answered_wrong, r.tubes, r.matter_off)
	} }
}
