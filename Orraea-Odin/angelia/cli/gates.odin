// The pass marks of GATES.md. Every measured value goes into the result file under a name as [u, v, k], that is
// (u + v*sqrt 2) / 2^k, so that the checker can work it out again without this program.
package main

import an "../src"
import "../cold"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"

ONE :: an.Real{1, 0, 0}
ZERO :: an.Real{}
QUARTER :: an.Real{1, 0, 2}
NOTHING :: [3]an.Real{}
RANDOM :: 2000
SHOWN :: 40 // random messages whose values are written down
SEED :: u64(0x414E_0000)

Report :: struct {
	b:       strings.Builder,
	failed:  int,
	checks:  int,
	records: [cold.MAX_RECORDS]cold.Receipt,
	n:       int,
	root:    u64,
}

put :: proc(r: ^Report, name: string, v: an.Real) {fmt.sbprintf(&r.b, ",\n  \"%s\": [%d, %d, %d]", name, v.u, v.v, v.k)}
check :: proc(r: ^Report, ok: bool, what: string) {
	r.checks += 1
	if !ok {
		r.failed += 1
		if r.failed <= 20 {fmt.printfln("  FAILED %s", what)}
	}
}
fold :: proc(h: ^u64, v: an.Real) {
	for w in ([3]i64{v.u, v.v, i64(v.k)}) {h^ = an.mix64(h^ ~ u64(w))}
}
seal :: proc(r: ^Report, gate: int, what: [3]int, value: an.Real, tries: int, was: int, digest: u64) {
	q := cold.Receipt {
		magic = cold.RECEIPT_MAGIC, gate = u8(gate), a = u8(what[0]), b = u8(what[1]), c = u8(what[2]), k = i32(value.k), tries = u32(tries),
		u = value.u, v = value.v, wrong = u64(r.failed - was), digest = digest, epoch = u64(r.n + 1),
	}
	q.root = cold.chain_root(r.root, &q)
	r.root = q.root
	r.records[r.n] = q
	r.n += 1
}
gate :: proc(r: ^Report, name: string, was: int, text: string) {
	fmt.printfln("%s %s  %s", name, "PASS" if r.failed == was else "FAIL", text)
}

run_g0 :: proc(r: ^Report, track: ^mem.Tracking_Allocator) {
	was, before := r.failed, track.total_allocation_count
	s: an.State
	seen := 0
	for i in 0 ..< 10_000 {
		an.start(&s, 3)
		an.spell(&s, 0, an.draw_word(u64(i)))
		an.share(&s, 1, 2)
		an.teleport(&s, 0, 1, 2, i & 3)
		seen += an.arrow(&s, 2)[0].k
	}
	seen += an.merge({5, 1, 1, 1})[0].k + an.coding_errors({5, 1, 1, 1}, 2)[0].k
	used := track.total_allocation_count - before
	check(r, used == 0 && seen > 0, "G0 heap use")
	seal(r, 0, {}, {i64(used), 0, 0}, 10_000, was, 0)
	gate(r, "AN-G0", was, fmt.tprintf("allocations in 10,000 warm rounds: %d", used))
}

// Message on qubit 1, entangled with qubit 0; pair on 2 and 3. Try -1 is the fully entangled message.
prepare :: proc(s: ^an.State, try: int) {
	an.start(s, 4)
	if try < 0 {an.share(s, 0, 1)} else {an.entangle_message(s, 0, 1, SEED + u64(try))}
	an.share(s, 2, 3)
}

run_g1 :: proc(r: ^Report) {
	was := r.failed
	s: an.State
	digest: u64
	for try in -1 ..< RANDOM {
		for note in 0 ..< 4 {
			prepare(&s, try)
			check(r, an.teleport(&s, 1, 2, 3, note), "G1 refused")
			c := an.chance(&s)
			check(r, c == QUARTER, "G1 chance of a note")
			if try < 0 {
				check(r, an.ask(&s, 0, 3), "G1 ask")
			} else {
				check(r, an.untangle_message(&s, 0, 3, SEED + u64(try)), "G1 untangle")
			}
			whole := an.chance(&s, 9, 0)
			check(r, whole == QUARTER, "G1 message arrives")
			fold(&digest, c)
			fold(&digest, whole)
		}
	}
	seal(r, 1, {}, ONE, 4 * (RANDOM + 1), was, digest)
	gate(r, "AN-G1", was, fmt.tprintf("%d messages, each after all four notes: every one arrives exactly, every note has chance 1/4", RANDOM + 1))
}

direction :: proc(d: int) -> an.Word { // 26 directions
	if d == 0 {return {0, 0, 0, 0}}
	if d == 25 {return {4, 0, 0, 0}}
	return {1 + (d - 1) / 8, (d - 1) % 8, 0, 0}
}

run_g2 :: proc(r: ^Report) {
	was := r.failed
	s, t: an.State
	digest: u64
	for try in -1 ..< 200 {
		prepare(&s, try)
		shown := an.arrow(&s, 1)
		for a in shown {fold(&digest, a)}
		if try >= 0 && try < SHOWN {
			for a, i in shown {put(r, fmt.tprintf("g2.message%d.%d", try, i), a)}
		}
		an.ask(&s, 1, 2)
		check(r, an.arrow(&s, 3) == NOTHING, "G2 the friend sees something early")
		for note in 0 ..< 4 {check(r, an.chance(&s, 6, an.at(1, 2, note)) == QUARTER, "G2 the note tells something")}
		for d in 0 ..< 26 { // whatever the third qubit shows, the friend sees nothing
			t = s
			an.unspell(&t, 0, direction(d))
			an.keep(&t, 1, 0)
			check(r, an.arrow(&t, 3) == NOTHING, "G2 early, given the third qubit")
		}
		// Left behind: given the note the two qubits are |note>, whatever the message was, and the rest is gone from them.
		for note in 0 ..< 4 {
			t = s
			an.keep(&t, 6, an.at(1, 2, note))
			an.flip(&t, 1, note >> 1)
			an.flip(&t, 2, note & 1)
			check(r, an.chance(&t, 6, 0) == QUARTER, "G2 left behind")
		}
	}
	seal(r, 2, {}, ZERO, 201 * 26, was, digest)
	gate(r, "AN-G2", was, "before the note the friend's qubit is pure luck in every direction; the sender keeps only the note")
}

run_g3 :: proc(r: ^Report) {
	was := r.failed
	s, t: an.State
	digest: u64
	for message in 0 ..< 4 {
		an.start(&s, 2)
		an.share(&s, 0, 1)
		an.flip(&s, 0, message)
		check(r, an.arrow(&s, 0) == NOTHING, "G3 the travelling qubit shows something")
		for d in 0 ..< 26 {
			right := ZERO
			for look in 0 ..< 2 {
				t = s
				an.unspell(&t, 0, direction(d))
				an.keep(&t, 1, look)
				check(r, an.chance(&t) == {1, 0, 1}, "G3 the thief learns something")
				an.spell(&t, 0, direction(d))
				an.ask(&t, 0, 1)
				right = an.plus(right, an.chance(&t, 3, an.at(0, 1, message)))
			}
			check(r, right == {1, 0, 1}, "G3 after a thief")
			fold(&digest, right)
			if message == 0 {put(r, fmt.tprintf("g3.after_thief.%d", d), right)}
		}
		an.ask(&s, 0, 1)
		check(r, an.chance(&s, 3, an.at(0, 1, message)) == ONE, "G3 message arrives")
	}
	seal(r, 3, {}, {1, 0, 1}, 4 * 26, was, digest)
	gate(r, "AN-G3", was, "4 of 4 messages arrive through one qubit; a thief learns nothing in 26 directions and leaves the friend right half the time")
}

run_g4 :: proc(r: ^Report) {
	was := r.failed
	digest: u64
	n := 0
	for a in 0 ..= 16 {
		for b in 0 ..= 16 - a {
			for c in 0 ..= 16 - a - b {
				p := an.Pair{a, b, c, 16 - a - b - c}
				errors := an.teleport_errors(p)
				for e, kind in errors {
					check(r, e == {i64(p[kind]), 0, 0}, "G4 teleportation")
					fold(&digest, e)
				}
				coded := an.coding_errors(p, n & 3)
				check(r, coded == errors, "G4 superdense coding")
				n += 1
			}
		}
	}
	check(r, n == 969, "G4 count")
	seal(r, 4, {}, {i64(n), 0, 0}, n, was, digest)
	gate(r, "AN-G4", was, fmt.tprintf("%d worn pairs: both classics make exactly the errors of the pair", n))
}

// Without a pair: look in one direction and answer with another. Six times the mean score.
best_without_a_pair :: proc(r: ^Report) -> (teleported, coded: an.Real) {
	s: an.State
	hits: [26][6][2]an.Real // direction looked in, message, reading
	fits: [26][6]an.Real // answer, message
	for d in 0 ..< 26 {
		for word, m in an.AXES {
			for look in 0 ..< 2 {
				an.start(&s, 1)
				an.spell(&s, 0, word)
				an.unspell(&s, 0, direction(d))
				hits[d][m][look] = an.chance(&s, 1, look)
			}
			an.start(&s, 1)
			an.spell(&s, 0, direction(d))
			an.unspell(&s, 0, word)
			fits[d][m] = an.chance(&s, 1, 0)
		}
	}
	for d in 0 ..< 26 {
		best: [2]an.Real
		for look in 0 ..< 2 {
			for answer in 0 ..< 26 {
				score: an.Real
				for m in 0 ..< 6 {score = an.plus(score, an.times(hits[d][m][look], fits[answer][m]))}
				if an.larger(score, best[look]) {best[look] = score}
			}
		}
		both := an.plus(best[0], best[1])
		put(r, fmt.tprintf("g5.look.%d", d), both)
		if an.larger(both, teleported) {teleported = both}
		// Coding: each reading stands for one message, sent as the direction that gives this reading most often.
		sent: [2]an.Real
		for look in 0 ..< 2 {
			for e in 0 ..< 26 {
				an.start(&s, 1)
				an.spell(&s, 0, direction(e))
				an.unspell(&s, 0, direction(d))
				c := an.chance(&s, 1, look)
				if an.larger(c, sent[look]) {sent[look] = c}
			}
		}
		right := an.plus(sent[0], sent[1]) // of four messages
		if an.larger(right, coded) {coded = right}
	}
	return
}

run_g5 :: proc(r: ^Report) {
	was := r.failed
	teleported, coded := best_without_a_pair(r)
	check(r, teleported == {4, 0, 0}, "G5 best teleportation without a pair is 4 of 6")
	check(r, coded == {2, 0, 0}, "G5 best coding without a pair is 2 of 4")
	digest: u64
	n, beats := 0, 0
	for a in 0 ..= 16 {
		for b in 0 ..= 16 - a {
			for c in 0 ..= 16 - a - b {
				p := an.Pair{a, b, c, 16 - a - b - c}
				likely := 0
				for w, kind in p {if w > p[likely] {likely = kind}}
				// The friend knows how the pair is usually hurt and undoes that first.
				known: an.Pair
				for w, kind in p {known[kind ~ likely] = w}
				score := an.teleport_score(known)
				coding := an.coding_errors(known, 3)[0]
				over := p[likely] > 8
				check(r, an.larger(score, an.scaled(teleported, 16)) == over, "G5 teleportation beats the limit")
				check(r, an.larger(an.scaled(coding, 4), an.scaled(coded, 16)) == over, "G5 coding beats the limit")
				check(r, score == {i64(2 * 16 + 4 * p[likely]), 0, 0}, "G5 mean score is (2f + 1) / 3")
				fold(&digest, score)
				n += 1
				beats += int(over)
			}
		}
	}
	for f in ([5]int{4, 8, 10, 13, 16}) {
		rest := 16 - f
		p := an.Pair{f, rest / 3, rest / 3, rest - 2 * (rest / 3)}
		put(r, fmt.tprintf("g5.worn%d", f), an.teleport_score(p))
	}
	put(r, "g5.teleport_without", teleported)
	put(r, "g5.coding_without", coded)
	seal(r, 5, {}, teleported, n, was, digest)
	gate(r, "AN-G5", was, fmt.tprintf("without a pair 2/3 and 1/2 at best; %d of %d worn pairs beat both, exactly those with a weight above 1/2", beats, n))
}

run_g6 :: proc(r: ^Report) {
	was := r.failed
	WANT := [4]i64{3, 4, 4, 6} // sixths
	digest: u64
	for seen in 0 ..< 4 {
		score := an.teleport_score({1, 0, 0, 0}, seen)
		put(r, fmt.tprintf("g6.seen%d", seen), score)
		fold(&digest, score)
		check(r, score == {WANT[seen], 0, 0}, "G6 score")
		seal(r, 6, {seen, 0, 0}, score, 24, was, digest)
	}
	gate(r, "AN-G6", was, "no note 3/6, one bit 4/6, both bits 6/6 on average")
}

run_g7 :: proc(r: ^Report) {
	was := r.failed
	s, t: an.State
	lucky: an.Real
	// T is done on the friend's half before there is a message. Repair without T: X, then a quarter turn, then Z.
	for note in 0 ..< 4 {
		an.start(&s, 4)
		an.share(&s, 2, 3)
		an.turn(&s, 3, 1)
		an.share(&s, 0, 1)
		an.ask(&s, 1, 2)
		an.keep(&s, 6, an.at(1, 2, note))
		t = s
		an.turn(&t, 3, -1)
		an.ask(&t, 0, 3)
		lucky = an.plus(lucky, an.chance(&t, 9, 0))
		an.flip(&s, 3, note & 1)
		if note & 1 == 1 {an.turn(&s, 3, 2)}
		an.flip(&s, 3, note & 2)
		an.turn(&s, 3, -1) // did T happen to the message? undo it and ask
		an.ask(&s, 0, 3)
		check(r, an.chance(&s, 9, 0) == QUARTER, "G7 T sent ahead")
	}
	check(r, lucky == QUARTER, "G7 luck without the note")
	put(r, "g7.lucky", lucky)

	// The note itself travels in one qubit: 0 third, 1 message, 2-3 first pair, 4-5 second pair. Nobody reads anything.
	an.start(&s, 6)
	an.share(&s, 0, 1)
	an.share(&s, 2, 3)
	an.share(&s, 4, 5)
	an.ask(&s, 1, 2)
	an.cx(&s, 2, 4) // write the note on qubit 4
	an.cz(&s, 1, 4)
	an.ask(&s, 4, 5) // qubit 4 arrives, the friend reads the note
	an.cx(&s, 5, 3)
	an.cz(&s, 4, 3)
	an.ask(&s, 0, 3)
	check(r, an.chance(&s, 9, 0) == ONE, "G7 note by superdense coding")
	put(r, "g7.note_by_coding", an.chance(&s, 9, 0))
	seal(r, 7, {}, lucky, 4, was, 0)
	gate(r, "AN-G7", was, "a T done before the message exists reaches it after all four notes; without the note 1 in 4; a note sent in one qubit works")
}

run_g8 :: proc(r: ^Report) {
	was := r.failed
	digest: u64
	helps := 0
	for bad in 0 ..= 16 {
		f := 48 - 3 * bad
		p := an.Pair{f, bad, bad, bad}
		left := an.merge(p)
		kept: an.Real
		for l, kind in left {
			kept = an.plus(kept, l)
			put(r, fmt.tprintf("g8.bad%d.%d", bad, kind), l)
			fold(&digest, l)
		}
		// left[0] / kept against f / 48
		better := an.larger(an.scaled(left[0], 48), an.scaled(kept, f))
		check(r, better == (f > 24 && f < 48 || f < 12), "G8 where merging raises the weight")
		check(r, an.larger(an.scaled(left[0], 2), kept) == (f > 24), "G8 a merged pair is above one half")
		check(r, (an.scaled(left[0], 48) == an.scaled(kept, f)) == (f == 24 || f == 48 || f == 12), "G8 where it changes nothing")
		helps += int(better && f > 24)
		seal(r, 8, {f, 48, 0}, left[0], 32, was, digest)
	}
	gate(r, "AN-G8", was, fmt.tprintf("two worn pairs into one: better for the %d of 17 weights between 1/2 and 1; below 1/2 no merged pair gets above 1/2", helps))
}

// What the page in demo/ must reproduce, step by step. The ten colours are |0>, |1> and eight directions around the equator.
colour :: proc(c: int) -> an.Word {
	if c < 2 {return {4 * c, 0, 0, 0}}
	return {2, c & 7, 0, 0} // colour 2 is (|0> + |1>) / sqrt 2
}
which_colour :: proc(s: ^an.State, q: int) -> int {
	all := an.chance(s)
	for c in 0 ..< 10 {
		t := s^
		an.unspell(&t, q, colour(c))
		if an.chance(&t, 1 << uint(q), 0) == all {return c}
	}
	return -1
}
write_page_table :: proc(b: ^strings.Builder) {
	s: an.State
	strings.write_string(b, ",\n  \"page_teleport\": [") // colour, hit, note, bits seen: the colour that the friend has
	for i in 0 ..< 640 {
		c, hit, note, seen := i >> 6, i >> 4 & 3, i >> 2 & 3, i & 3
		an.start(&s, 3)
		an.spell(&s, 0, colour(c))
		an.share(&s, 1, 2)
		an.flip(&s, 1, hit)
		an.ask(&s, 0, 1)
		an.keep(&s, 3, an.at(0, 1, note))
		an.flip(&s, 2, note & seen)
		fmt.sbprintf(b, "%s%d", "" if i == 0 else ",", which_colour(&s, 2))
	}
	strings.write_string(b, "],\n  \"page_coding\": [") // message, hit, thief (2: none, else what they saw), reading: chance in quarters
	for i in 0 ..< 192 {
		message, hit, thief, reading := i / 48, i / 12 % 4, i / 4 % 3, i % 4
		an.start(&s, 2)
		an.share(&s, 0, 1)
		an.flip(&s, 0, hit)
		an.flip(&s, 0, message)
		if thief < 2 {an.keep(&s, 1, thief)}
		an.ask(&s, 0, 1)
		c := an.scaled(an.chance(&s, 3, an.at(0, 1, reading)), 4)
		fmt.sbprintf(b, "%s%d", "" if i == 0 else ",", c.u if c.v == 0 && c.k == 0 else -1)
	}
	strings.write_string(b, "]")
}

run_gates :: proc(dir: string, track, temp: ^mem.Tracking_Allocator) -> int {
	r := new(Report)
	defer free(r)
	strings.builder_init(&r.b)
	defer strings.builder_destroy(&r.b)
	r.root = cold.CHAIN_SEED
	run_g0(r, track)
	run_g1(r)
	run_g2(r)
	run_g3(r)
	run_g4(r)
	run_g5(r)
	run_g6(r)
	run_g7(r)
	run_g8(r)
	write_page_table(&r.b)
	data: [cold.HEAD + cold.MAX_RECORDS * cold.RECORD + cold.DIGEST]u8
	back: [cold.MAX_RECORDS]cold.Receipt
	n := cold.encode(r.records[:r.n], data[:])
	got, fault := cold.decode(data[:n], back[:])
	check(r, n > 0 && got == r.n && fault == .NONE, "G9 sealed file")
	text := fmt.tprintf("{{\n  \"gates_failed\": %d,\n  \"checks\": %d,\n  \"records\": %d,\n  \"chain_head\": \"%016x\"%s\n}}\n", r.failed, r.checks, r.n, r.root, strings.to_string(r.b))
	if os.write_entire_file(fmt.tprintf("%s/angelia_run_raw.json", dir), transmute([]u8)text) != nil {return 2}
	if os.write_entire_file(fmt.tprintf("%s/%s", dir, SNAPSHOT), data[:n]) != nil {return 2}
	fmt.printfln("CHECKS=%d FAILED=%d RECORDS=%d CHAIN_HEAD=%016x", r.checks, r.failed, r.n, r.root)
	return 0 if r.failed == 0 else 1
}
