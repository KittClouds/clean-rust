package main

import cold "../cold"
import kf "../src"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:thread"

GATES :: 7
GATE_NAMES := [GATES]string {
	"KF-G0 determinism and memory", "KF-G1 one family, every case", "KF-G2 every square hole", "KF-G3 any wrong patch of 10 x 10",
	"KF-G4 larger wrong patches", "KF-G5 painting", "KF-G6 a file that mends itself",
}
SEED :: u64(0xFA40_2024)
HANDS :: 8

Report :: struct {
	checks, failures: [GATES]int,
	first:            [GATES]string,
	facts:            strings.Builder,
	count:            int,
	quick:            bool,
}

check :: proc(r: ^Report, g: int, ok: bool, what: string) {
	r.checks[g] += 1
	if ok { return }
	r.failures[g] += 1
	if r.first[g] == "" { r.first[g] = what }
}

fact :: proc(r: ^Report, name: string, values: ..int) {
	fmt.sbprintf(&r.facts, "%s\n  \"%s\": [", "," if r.count != 0 else "", name)
	for v, i in values { fmt.sbprintf(&r.facts, ", %d" if i != 0 else "%d", v) }
	strings.write_string(&r.facts, "]")
	r.count += 1
}

run_gates :: proc(dir: string, track: ^mem.Tracking_Allocator, quick: bool) -> int {
	r := Report{quick = quick}
	strings.builder_init(&r.facts)
	defer strings.builder_destroy(&r.facts)
	gate_0(&r, track)
	gate_1(&r)
	gate_2(&r)
	gate_3(&r)
	gate_4(&r)
	gate_5(&r)
	gate_6(&r, dir)
	if !write_cases(dir) { fmt.eprintln("cannot write the cases"); return 2 }

	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "{\n \"gates\": [")
	bad, total := 0, 0
	for name, g in GATE_NAMES {
		ok := r.failures[g] == 0 && r.checks[g] > 0
		bad += int(!ok)
		total += r.checks[g]
		fmt.sbprintf(&b, "%s\n  {{\"gate\": \"%s\", \"checks\": %d, \"failures\": %d}}", "," if g != 0 else "", name, r.checks[g], r.failures[g])
		fmt.printfln("%s %s checks=%d failures=%d %s", "PASS" if ok else "FAIL", name, r.checks[g], r.failures[g], r.first[g])
	}
	fmt.sbprintf(&b, "\n ],\n \"facts\": {{%s\n }}\n}}\n", strings.to_string(r.facts))
	if os.write_entire_file(fmt.tprintf("%s/run.json", dir), transmute([]u8)strings.to_string(b)) != nil { return 2 }
	fmt.printfln("GATES=%d FAILED=%d CHECKS=%d", GATES, bad, total)
	return 0 if bad == 0 else 1
}

Look :: enum u8 {
	NOISE, // every colour drawn
	SCENE, // a disc and a floor, large plain areas
	PLAIN, // one colour
	RAMP,
}

picture :: proc(look: Look, r: ^u64, p: ^kf.Picture) {
	z := kf.rand(r)
	a, b := [3]u8{u8(z), u8(z >> 8), u8(z >> 16)}, [3]u8{u8(z >> 24), u8(z >> 32), u8(z >> 40)}
	for &c, i in p {
		x, y := i % kf.SIDE, i / kf.SIDE
		switch look {
		case .NOISE:
			q := kf.rand(r)
			c = {u8(q), u8(q >> 8), u8(q >> 16)}
		case .SCENE:
			c = a if (x - 16) * (x - 16) + (y - 14) * (y - 14) < 80 else b if y > 24 else {30, 30, 60}
		case .PLAIN:
			c = a
		case .RAMP:
			c = {u8(8 * x), u8(8 * y), u8(4 * (x + y))}
		}
	}
}

Rig :: struct {
	p:                 kf.Picture,
	whole, now, other: kf.Sheet,
}

gate_0 :: proc(r: ^Report, track: ^mem.Tracking_Allocator) {
	q := new(Rig)
	defer free(q)
	held, made := len(track.allocation_map), track.total_allocation_count
	ends: [2]kf.Sheet
	for &e in ends {
		s := SEED
		picture(.SCENE, &s, &q.p)
		kf.draw(&q.p, &q.now)
		for _ in 0 ..< 50 { kf.hurt(&q.now, .SCRIBBLE, kf.below(&s, 32), kf.below(&s, 32), 24, 24, &s); kf.heal(&q.now) }
		e = q.now
	}
	check(r, 0, ends[0] == ends[1], "two equal runs differ")
	check(r, 0, len(track.allocation_map) == held && track.total_allocation_count == made, "healing asks for memory")
	for l in 0 ..< 7 { m := kf.line(l); check(r, 0, kf.POINT[m[0]] ~ kf.POINT[m[1]] ~ kf.POINT[m[2]] == 0, "a line does not add up") }
	for f in 0 ..< kf.CELLS { for i in 0 ..< kf.MEMBERS { check(r, 0, kf.family_of(kf.cell_of(f, i), i) == f, "a seat and its family do not match") } }
}

// Heals one family alone, by mending only.
mend_family :: proc(v: ^[7]u8, gone: ^u8) {
	for _ in 0 ..< 12 {
		w, g := v^, gone^
		moved := false
		for i in 0 ..< 7 { if x, clear := kf.vote(v^, gone^, i); clear { w[i] = x; g &~= 1 << uint(i); moved = true } }
		v^, gone^ = w, g
		if !moved { return }
	}
}

gate_1 :: proc(r: ^Report) {
	word :: proc(c: [3]u8) -> (v: [7]u8) {
		for p, i in kf.POINT { for x, b in c { if p >> uint(b) & 1 != 0 { v[i] ~= x } } }
		return
	}
	back: [8]int
	for gone in u8(0) ..< 128 {
		n := 0
		for i in 0 ..< 7 { n += int(gone >> uint(i) & 1) }
		healed := true
		for k in 0 ..< 3 {
			c := [3]u8{}
			c[k] = 1
			v := word(c)
			want := v
			for i in 0 ..< 7 { if gone >> uint(i) & 1 != 0 { v[i] = 0 } }
			g := gone
			mend_family(&v, &g)
			healed &&= g == 0 && v == want
		}
		check(r, 1, healed == kf.comes_back(gone), "healing and the rule of the line disagree")
		back[n] += int(healed)
	}
	fact(r, "families_back_of_lost_0_to_7", ..back[:])
	// One wrong member, every place, every error; also with one more member lost.
	for i in 0 ..< 7 {
		for lost in 0 ..< 8 {
			if lost == i { continue }
			for e in 1 ..< 256 {
				v, g := [7]u8{}, u8(1 << uint(lost)) & kf.ALL
				v[i] = u8(e)
				mend_family(&v, &g)
				check(r, 1, v == {} && g == 0, "one wrong member stays")
			}
		}
	}
	// Every word there is with two bits per member, each member possibly lost. When one picture agrees with more of what is left
	// than any other, no decoder can do better than to choose it. How often does the vote get there?
	words: [64][7]u8
	for &w, k in words { w = word({u8(k & 3), u8(k >> 2 & 3), u8(k >> 4)}) }
	clear, reached, other, open := 0, 0, 0, 0
	for n in 0 ..< 78125 {
		v: [7]u8
		g: u8
		left := n
		for i in 0 ..< 7 { d := left % 5; left /= 5; if d == 4 { g |= 1 << uint(i) } else { v[i] = u8(d) } }
		best, at, ties := -1, 0, 0
		for w, k in words {
			same := 0
			for x, i in w { same += int(g >> uint(i) & 1 == 0 && x == v[i]) }
			if same > best { best = same; at = k; ties = 1 } else if same == best { ties += 1 }
		}
		mend_family(&v, &g)
		if ties != 1 { continue }
		clear += 1
		if g == 0 && v == words[at] { reached += 1 } else if g == 0 && whole_word(v) { other += 1 } else { open += 1 }
	}
	fact(r, "clear_words_reached_other_open", clear, reached, other, open)
	check(r, 1, reached == clear, "the vote misses a clear best word")
	whole_word :: proc(v: [7]u8) -> bool { for l in 0 ..< 7 { m := kf.line(l); if v[m[0]] ~ v[m[1]] ~ v[m[2]] != 0 { return false } }; return true }
}

gate_2 :: proc(r: ^Report) {
	first_bad := 0
	for k in 1 ..= 24 {
		bad, most := kf.lost_families(k, k)
		fact(r, fmt.tprintf("hole_%d_lost_families_and_most_members", k), bad, most)
		if k <= 21 { check(r, 2, bad == 0, "a square hole up to 21 leaves a family lost") }
		if bad != 0 && first_bad == 0 { first_bad = k }
	}
	check(r, 2, first_bad == 22, "the first square hole that does not heal is not 22 x 22")
	widest: [kf.SIDE]int // for every height the widest hole that always heals
	for h in 1 ..= kf.SIDE { for w in 1 ..= kf.SIDE { if bad, _ := kf.lost_families(w, h); bad != 0 { break }; widest[h - 1] = w } }
	fact(r, "widest_hole_by_height", ..widest[:])
	// The same by healing: every place, four kinds of picture in turn.
	q := new(Rig)
	defer free(q)
	s := SEED
	most_rounds := 0
	for at in 0 ..< kf.CELLS {
		picture(Look(at & 3), &s, &q.p)
		kf.draw(&q.p, &q.whole)
		q.now = q.whole
		kf.hurt(&q.now, .HOLE, at % 32, at / 32, 21, 21, &s)
		end, rounds := kf.heal(&q.now)
		most_rounds = max(most_rounds, rounds)
		check(r, 2, end == .WHOLE && q.now == q.whole, "a 21 x 21 hole did not heal")
	}
	fact(r, "most_rounds_for_a_hole_of_21", most_rounds)
	q.now = q.whole
	kf.hurt(&q.now, .HOLE, 0, 0, 22, 22, &s)
	end, _ := kf.heal(&q.now)
	check(r, 2, end == .OPEN, "a 22 x 22 hole is called whole")
}

// Any contents whatever: the proof needs that no family has two members in such a square, that an honest cell then never gives up,
// and that one wrong member is always outvoted (KF-G1).
gate_3 :: proc(r: ^Report) {
	bad, most := kf.lost_families(10, 10)
	check(r, 3, bad == 0 && most == 1, "a 10 x 10 square holds two members of a family")
	_, more := kf.lost_families(11, 11)
	check(r, 3, more == 2, "11 x 11 would do as well")
	q := new(Rig)
	defer free(q)
	s := SEED + 3
	for n in 0 ..< (1500 if r.quick else 12000) {
		picture(Look(n & 3), &s, &q.p)
		kf.draw(&q.p, &q.whole)
		picture(Look(n >> 2 & 3), &s, &q.p)
		kf.draw(&q.p, &q.other)
		q.now = q.whole
		x, y := kf.below(&s, 32), kf.below(&s, 32)
		kf.hurt(&q.now, kf.Harm(n % len(kf.Harm)), x, y, 10, 10, &s, &q.other)
		if n % 3 == 0 { // some members only, chosen at random
			for dy in 0 ..< 10 { for dx in 0 ..< 10 {
				c := (y + dy) % 32 * 32 + (x + dx) % 32
				keep := u8(kf.rand(&s))
				for i in 0 ..< 7 { if keep >> uint(i) & 1 != 0 { q.now[c].v[i] = q.whole[c].v[i]; q.now[c].gone &~= 1 << uint(i) } }
			} }
		}
		hurt := q.now
		for bar in kf.BARS {
			kf.doubt(&q.now, bar)
			for i in 0 ..< kf.CELLS { if (i % 32 - x + 32) % 32 >= 10 || (i / 32 - y + 32) % 32 >= 10 { check(r, 3, q.now[i] == hurt[i], "an honest cell gave up") } }
		}
		q.now = hurt
		end, _ := kf.heal(&q.now)
		check(r, 3, end == .WHOLE && q.now == q.whole, "a wrong 10 x 10 patch stayed")
	}
}

SIZES := [9]int{11, 12, 14, 16, 18, 19, 20, 21, 22}
Job :: struct {
	how:           kf.Harm,
	look:          Look,
	trials, order: int,
	healed, wrong: [len(SIZES)]int, // wrong: called whole, but another picture
	plain:         [len(SIZES)]int, // healed by mending alone, without doubt
}

gate_4 :: proc(r: ^Report) {
	jobs: [len(kf.Harm) * 2]Job
	for &j, i in jobs { j = {how = kf.Harm(i / 2), look = Look(i & 1), trials = 25 if r.quick else 1000, order = i} }
	work :: proc(p: rawptr) {
		all := cast(^[len(kf.Harm) * 2]Job)(cast(^[2]rawptr)p)[0]
		hand := int(uintptr((cast(^[2]rawptr)p)[1]))
		q := new(Rig)
		defer free(q)
		for i := hand; i < len(all); i += HANDS {
			j := &all[i]
			s := SEED + 1000 * u64(j.order + 1)
			for k, at in SIZES {
				for _ in 0 ..< j.trials {
					picture(j.look, &s, &q.p)
					kf.draw(&q.p, &q.whole)
					picture(.NOISE, &s, &q.p)
					kf.draw(&q.p, &q.other)
					q.now = q.whole
					kf.hurt(&q.now, j.how, kf.below(&s, 32), kf.below(&s, 32), k, k, &s, &q.other)
					q.other = q.now
					end, _ := kf.heal(&q.now)
					j.healed[at] += int(q.now == q.whole)
					j.wrong[at] += int(end == .WHOLE && q.now != q.whole)
					for _ in 0 ..< kf.ROUNDS { if kf.mend(&q.other) == 0 { break } }
					j.plain[at] += int(q.other == q.whole)
				}
			}
		}
	}
	hands: [HANDS]^thread.Thread
	args: [HANDS][2]rawptr
	for i in 0 ..< HANDS { args[i] = {&jobs, rawptr(uintptr(i))}; hands[i] = thread.create_and_start_with_data(&args[i], work, context) }
	for h in hands { thread.join(h); thread.destroy(h) }
	fact(r, "patch_sizes", ..SIZES[:])
	fact(r, "patch_trials", jobs[0].trials)
	for &j in jobs {
		name := fmt.tprintf("%v_%v", j.how, j.look)
		fact(r, fmt.tprintf("healed_%s", name), ..j.healed[:])
		fact(r, fmt.tprintf("mended_into_another_%s", name), ..j.wrong[:])
		fact(r, fmt.tprintf("without_doubt_%s", name), ..j.plain[:])
		if j.how == .HOLE { for k, at in SIZES { check(r, 4, k > 21 || j.healed[at] == j.trials, "a hole stayed") } }
		// Set after the first trials and before this run, which draws other numbers: drawn colours up to 20 x 20 heal in 99 of 100 cases, a patch of another picture up to 18 x 18.
		if j.how == .SCRIBBLE { for k, at in SIZES { check(r, 4, k > 20 || 100 * j.healed[at] >= 99 * j.trials, "too few scribbles healed") } }
		if j.how == .FOREIGN && j.look == .NOISE { for k, at in SIZES { check(r, 4, k > 18 || 100 * j.healed[at] >= 99 * j.trials, "too few foreign patches healed") } }
	}
	// Single cells all over the sheet.
	q := new(Rig)
	defer free(q)
	s := SEED + 4
	for how in ([2]kf.Harm{.HOLE, .SCRIBBLE}) {
		out: [6]int
		for lost, at in ([6]int{10, 20, 50, 100, 200, 300}) {
			for _ in 0 ..< (50 if r.quick else 1000) {
				picture(.NOISE, &s, &q.p)
				kf.draw(&q.p, &q.whole)
				q.now = q.whole
				left := lost
				for left > 0 { c := kf.below(&s, kf.CELLS); if q.now[c] != q.whole[c] { continue }; kf.hurt(&q.now, how, c % 32, c / 32, 1, 1, &s); left -= 1 }
				kf.heal(&q.now)
				out[at] += int(q.now == q.whole)
			}
		}
		fact(r, fmt.tprintf("single_cells_10_20_50_100_200_300_%v", how), ..out[:])
	}
}

gate_5 :: proc(r: ^Report) {
	q := new(Rig)
	defer free(q)
	s := SEED + 5
	picture(.SCENE, &s, &q.p)
	kf.draw(&q.p, &q.now)
	for n in 0 ..< 3000 {
		c := kf.below(&s, kf.CELLS)
		z := kf.rand(&s)
		q.p[c] = {u8(z), u8(z >> 8), u8(z >> 16)}
		check(r, 5, kf.paint(&q.now, c, q.p[c]), "painting was refused")
		if n % 30 != 0 { continue }
		kf.draw(&q.p, &q.whole)
		check(r, 5, q.now == q.whole, "painting and drawing anew differ")
		kf.hurt(&q.now, .HOLE, kf.below(&s, 32), kf.below(&s, 32), 21, 21, &s)
		kf.heal(&q.now)
		check(r, 5, q.now == q.whole, "a painted picture does not heal")
	}
	q.now[5] = kf.LOST
	before := q.now
	check(r, 5, !kf.paint(&q.now, 5, {1, 2, 3}) && q.now == before, "painted over a hole")
	check(r, 5, !kf.paint(&q.now, -1, {}) && !kf.paint(&q.now, kf.CELLS, {}), "painted outside")
}

gate_6 :: proc(r: ^Report, dir: string) {
	q := new(Rig)
	defer free(q)
	image, hurt := make([]u8, cold.BYTES), make([]u8, cold.BYTES)
	defer delete(image)
	defer delete(hurt)
	s := SEED + 6
	picture(.NOISE, &s, &q.p)
	kf.draw(&q.p, &q.whole)
	check(r, 6, cold.encode(&q.whole, image), "a whole sheet is not stored")
	path := fmt.tprintf("%s/sheet.kintsugi", dir)
	check(r, 6, os.write_entire_file(path, image) == nil, "cannot write")
	data, err := os.read_entire_file(path, context.allocator)
	defer delete(data)
	check(r, 6, err == nil && cold.decode(data, &q.now) == .NONE && q.now == q.whole, "the file does not come back")
	kf.paint(&q.now, 77, {9, 8, 7})
	kf.paint(&q.whole, 77, {9, 8, 7})
	check(r, 6, q.now == q.whole && kf.sound(&q.now), "work does not go on after loading")
	q.now[3] = kf.LOST
	check(r, 6, !cold.encode(&q.now, hurt), "a broken sheet is stored")
	// Bytes in a row overwritten with drawn ones, anywhere in the cells.
	out: [6]int
	for len_, at in ([6]int{100, 1000, 1500, 2000, 2500, 3000}) {
		for _ in 0 ..< 200 {
			copy(hurt, image)
			from := cold.HEAD + kf.below(&s, cold.BYTES - cold.HEAD - cold.DIGEST - len_ + 1)
			for &b in hurt[from:from + len_] { b = u8(kf.rand(&s)) }
			f := cold.decode(hurt, &q.now)
			good := false
			if f == .MENDED { good = cold.encode(&q.now, hurt) && string(hurt) == string(image) }
			check(r, 6, f != .NONE && (f != .MENDED || good), "a damaged file passed as the old one")
			out[at] += int(good)
		}
	}
	fact(r, "file_mended_of_200_bytes_100_1000_1500_2000_2500_3000", ..out[:])
	check(r, 6, out[0] == 200 && out[1] == 200, "a run of 1000 bytes does not mend")
}

// Damaged sheets and what became of them, for the independent checker: before, damaged, after; eight bytes per cell.
write_cases :: proc(dir: string) -> bool {
	b := make([dynamic]u8)
	defer delete(b)
	q := new(Rig)
	defer free(q)
	s := SEED + 7
	for n in 0 ..< 140 {
		picture(Look(n & 3), &s, &q.p)
		kf.draw(&q.p, &q.whole)
		picture(.NOISE, &s, &q.p)
		kf.draw(&q.p, &q.other)
		q.now = q.whole
		for _ in 0 ..< 1 + n % 2 { kf.hurt(&q.now, kf.Harm(n % len(kf.Harm)), kf.below(&s, 32), kf.below(&s, 32), 4 + kf.below(&s, 20), 4 + kf.below(&s, 20), &s, &q.other) }
		if q.now == q.whole { q.now[n] = kf.LOST } // a patch moved within one plain colour is no damage
		append(&b, ..mem.ptr_to_bytes(&q.whole))
		append(&b, ..mem.ptr_to_bytes(&q.now))
		kf.heal(&q.now)
		append(&b, ..mem.ptr_to_bytes(&q.now))
	}
	return os.write_entire_file(fmt.tprintf("%s/cases.bin", dir), b[:]) == nil
}
