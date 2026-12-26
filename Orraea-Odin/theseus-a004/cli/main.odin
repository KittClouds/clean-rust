// theseus-a004 outdir [full|quick|replay] [threads] [part]: runs the study and writes trials.json, limits.json and slips.json.
// `replay` runs only the small machines that the Python check replays; `part` runs only the trials with that name.
package main

import th "../src"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"

// Kinds of damage added one after another; each row keeps those above it.
Step :: enum {
	Cells, // only cells fail
	Wires, // what is heard and handed over can be lies
	Dead, // cells that never work
	Start, // one cell in ten damaged from the beginning
	Meteors, // an 8 x 8 hole through everything every 50 moments
}

Limit :: struct {
	harm:       th.Harm,
	step:       Step,
	holds:      int, // of 10,000: the highest rate tried at which every seed came through; -1 if not even 0 did
	tried, won: [GRID + 1]int,
}

GRID :: 160 // steps of half a percent

Named :: struct {
	name: string,
	t:    th.Trial,
	o:    th.Outcome,
}

Task :: union {
	^Named,
	^Limit,
	Slipped,
}

Slipped :: struct {
	t: ^th.Trial,
	o: ^th.Outcome,
}

tasks: [dynamic]Task
at: int
seeds := 3

WORST :: th.THRIFTY // the cancer that does best against the rule, of those in ENEMIES

rate :: proc(per_10000: int) -> u32 { return u32(per_10000 * 65536 / 10000) }

// Everything at once, at one rate.
full :: proc(harm: th.Harm, per_10000: int, m, n, digits, hold: int, seed: u64) -> (t: th.Trial) {
	t = {rule = th.HEALER, enemy = WORST, harm = harm, side = 24, meteor = 8, meteor_every = 50, seed = seed, m = m, n = n, digits = digits, hold = hold}
	t.p, t.wire, t.dead, t.spoiled = rate(per_10000), rate(per_10000), rate(per_10000), rate(1000)
	t.limit = 3 * (2 * n + digits) + 100 + hold // moments it may take, and then those it must hold
	return
}

Known :: struct {
	name, text: string,
}

ENEMIES := [?]Known{{"greedy", th.GREEDY}, {"quiet", th.QUIET}, {"thrifty", th.THRIFTY}, {"bred", th.BRED}, {"scribbler", th.SCRIBBLER}}

HARMS := [?]th.Harm{.Noise, .Dark, .Liar, .Hasty, .Late, .Traitor, .Cancer}

SEED_RATES := [?]int{200, 300, 400, 500, 600, 700}

// These keep broken cells busy to the end of every waking, so there are fewer trials of them.
LIVES := []struct {
	rule:  string,
	hands: int,
}{{th.HEALER, 4}, {th.HEALER, 1}, {th.ONE_HAND, 1}, {th.ONE_HAND, 4}}

about_time :: proc(h: th.Harm) -> bool { return h == .Hasty || h == .Late }

find_limit :: proc(l: ^Limit) {
	survives :: proc(l: ^Limit, g: int) -> bool {
		for s in 1 ..= seeds {
			t := full(l.harm, 50 * g, 2, 6, 2, 60, u64(s))
			if l.step < .Wires do t.wire = 0
			if l.step < .Dead do t.dead = 0
			if l.step < .Start do t.spoiled = 0
			if l.step < .Meteors do t.meteor_every = 0
			l.tried[g] += 1
			if o := th.run_trial(t, true); !o.right || o.first_wrong > 0 do return false
			l.won[g] += 1
		}
		return true
	}
	if !survives(l, 0) {
		l.holds = -1
		return
	}
	lo, hi := 0, GRID
	for hi - lo > 1 {
		mid := (lo + hi) / 2
		if survives(l, mid) do lo = mid
		else do hi = mid
	}
	l.holds = 50 * lo
}

worker :: proc() {
	for {
		i := sync.atomic_add(&at, 1)
		if i >= len(tasks) do return
		switch t in tasks[i] {
		case ^Named:
			t.o = th.run_trial(t.t, t.name == "seeds" || t.name == "hands" || t.name == "enemies" || t.name == "life") // these end when they are lost
		case ^Limit: find_limit(t)
		case Slipped: t.o^ = th.run_trial(t.t^)
		}
	}
}

main :: proc() {
	out := os.args[1]
	quick := len(os.args) > 2 && os.args[2] != "full"
	threads := 8
	if len(os.args) > 3 do threads, _ = strconv.parse_int(os.args[3])
	part := os.args[4] if len(os.args) > 4 else ""
	if quick do seeds = 1
	began := time.tick_now()
	named: [dynamic]^Named
	limits: [dynamic]^Limit
	name :: proc(list: ^[dynamic]^Named, part, name: string, t: th.Trial) {
		if part != "" && part != name do return
		append(list, new_clone(Named{name = name, t = t}))
		append(&tasks, list[len(list) - 1])
	}
	swap :: proc(text, old, new: string) -> string {
		s, changed := strings.replace(text, old, new, 1)
		assert(changed)
		return s
	}
	no_hand := swap(th.HEALER, "put x k who", "put x k zero") // writes its body over itself
	other_words := swap(swap(th.HEALER, "x = r5", "x = r6"), "best = r6", "best = r5") // does the same, written differently

	if only := len(os.args) > 2 && os.args[2] == "replay"; !only {
		k := 5 if quick else 1
		// the big calculations, everything failing at 2%
		name(&named, part, "big", full(.Cancer, 200, 2, 200 / k, 61, 100, 1))
		name(&named, part, "big", full(.Liar, 200, 3, 120 / k, 58, 100, 2))
		name(&named, part, "big", full(.Traitor, 200, 2, 150 / k, 46, 100, 3))
		name(&named, part, "big", full(.Dark, 200, 3, 100 / k, 48, 100, 4))
		name(&named, part, "big", full(.Noise, 200, 2, 150 / k, 46, 100, 5))
		// holding an answer
		for h in HARMS do name(&named, part, "hold", full(h, 200, 2, 12, 4, (400 if about_time(h) else 4000) / k, 6))
		name(&named, part, "hold", full(.Cancer, 100, 2, 12, 4, 4000 / k, 6))
		// nothing fails: no cell may ever be wrong
		for side in ([]int{12, 16, 24}) {
			t := full(.Noise, 0, 3, 20, 10, 50, u64(side))
			t.side, t.meteor_every, t.spoiled = side, 0, 0
			name(&named, part, "calm", t)
		}
		// fresh seeds near the limit
		for h in HARMS do for r in SEED_RATES do for s in 0 ..< (3 if about_time(h) else 10) / k do name(&named, part, "seeds", full(h, r, 2, 6, 2, 60, u64(100 + s)))
		// one meteor, of growing size, on a machine that fails at 0 or 2%
		for h in HARMS do for r in ([]int{0, 200}) do for side := 8; side <= 20; side += 2 {
			t := full(h, r, 2, 12, 4, 80, 7)
			t.meteor, t.meteor_every, t.limit = side, 80, 159 // the next one would come at 160; the sum takes about 60
			name(&named, part, "meteor", t)
		}
		// a machine whose cells never use their hand for others, and the same machine with the real rule
		for h in HARMS do for r in ([]int{0, 100}) {
			t := full(h, r, 2, 2, 1, 60, 8)
			if r == 0 do t.meteor_every = 0
			name(&named, part, "hand", t)
			t.rule = no_hand
			name(&named, part, "no hand", t)
		}
		// a share of the cells starts with the same rule written in other words; nothing else fails
		for share in ([]int{10, 30, 40, 45, 50, 55, 60, 70, 90}) {
			t := full(.Stranger, 0, 2, 3, 2, 60, 9)
			t.meteor_every, t.spoiled, t.enemy = 0, rate(100 * share), other_words
			name(&named, part, "swap", t)
		}
		// cells with more hands or fewer, this rule and the one of theseus-a003, which uses only one of them
		for rule in ([]string{th.HEALER, th.ONE_HAND}) do for hands in ([]int{1, 2, 4, 8, 16}) do for r in ([]int{50, 100, 200, 300}) do for seed in u64(1) ..= 3 {
			if rule == th.ONE_HAND && (hands == 16 || r == 100 || r == 300) do continue // it has lost before that, and takes long
			t := full(.Cancer, r, 2, 1, 1, 40, seed)
			t.rule, t.enemy, t.hands, t.meteor_every, t.limit = rule, WORST, hands, 30, 100
			name(&named, part, "hands", t)
		}
		// how long a small machine lives with the cancer: this rule with four hands and one, a003's rule with one and four
		// too slow for every build: `life` runs all of them, `again` those that are lost early, to compare with the saved ones
		if part == "life" || part == "again" do for r in ([]int{100, 150, 200, 250}) do for c in LIVES do for seed in u64(1) ..= 5 {
			if part == "again" && !(c.hands == 1 && c.rule == th.HEALER && r >= 200 || c.hands == 4 && (c.rule == th.ONE_HAND || r == 250 && (seed == 3 || seed == 4))) do continue
			t := full(.Cancer, r, 2, 1, 1, 3000, 200 + seed)
			t.rule, t.hands = c.rule, c.hands
			name(&named, "life", "life", t)
		}
		// every cancer there is
		for enemy in ENEMIES do for r in ([]int{200, 300, 400, 500}) do for seed in u64(1) ..= 10 {
			if enemy.name == "scribbler" && seed > 3 do continue // every one of its wakings lasts as long as the physics lets it
			t := full(.Cancer, r, 2, 1, 1, 40, seed)
			t.enemy, t.meteor_every, t.limit = enemy.text, 30, 100
			name(&named, part, "enemies", t)
		}
		for step in Step do for h in HARMS do if (part == "" || part == "limit") && (step == .Meteors || !about_time(h)) {
			append(&limits, new_clone(Limit{harm = h, step = step}))
			append(&tasks, limits[len(limits) - 1])
		}
	}
	// small machines for the independent check, which carries out every instruction again
	for h in th.Harm do for no in 0 ..< 2 {
		t := full(h, 300, 2 + int(h) % 2, 1, 1, 1, 11 + u64(h))
		t.side, t.meteor, t.meteor_every, t.limit, t.slip = 9, 3, 4, 7, 354
		if h == .Stranger do t.enemy, t.spoiled = other_words, rate(4000)
		if no == 1 {
			if h != .Liar && h != .Cancer do continue
			t.rule = no_hand
			if h == .Cancer do t.enemy, t.hands, t.rule = th.GREEDY, 2, th.ONE_HAND
		}
		name(&named, part, "replay", t)
	}
	// every single bit of the rule and its tables wrong, in every cell that fails
	slips: []th.Trial
	slipped: []th.Outcome
	if !quick && (part == "" || part == "slip") {
		slips, slipped = make([]th.Trial, 64 * th.RING), make([]th.Outcome, 64 * th.RING)
		for &t, bit in slips {
			t = full(.Slip, 300, 2, 1, 1, 30, 1)
			t.slip, t.side, t.meteor, t.meteor_every, t.limit = bit, 12, 4, 15, 50
			append(&tasks, Slipped{&t, &slipped[bit]})
		}
	}

	pool := make([]^thread.Thread, threads)
	for &t in pool do t = thread.create_and_start(worker)
	for t in pool do thread.join(t)
	failed := 0
	b: strings.Builder
	fmt.sbprintln(&b, "[")
	for n, i in named {
		t, o := n.t, n.o
		rule := "healer" if t.rule == th.HEALER else "one hand" if t.rule == th.ONE_HAND else "no hand"
		enemy := "other words"
		for e in ENEMIES do if e.text == t.enemy do enemy = e.name
		fmt.sbprintf(&b, `{{"name":"%s","rule":"%s","harm":"%v","enemy":"%s","slip":%d,"hands":%d,"side":%d,"p":%d,"wire":%d,"dead":%d,"spoiled":%d,"meteor":%d,"meteor_every":%d,"seed":%d,"m":%d,"n":%d,"digits":%d,"hold":%d,"limit":%d,`, n.name, rule, t.harm, enemy, t.slip, t.hands if t.hands > 0 else 4, t.side, t.p, t.wire, t.dead, t.spoiled, t.meteor, t.meteor_every, t.seed, t.m, t.n, t.digits, t.hold, t.limit)
		fmt.sbprintf(&b, `"finished":%d,"right":%v,"first_wrong":%d,"wrong":%d,"broken":%d,"astray":%d,"turned":%d,"cells":%d,"places":%d,"moments":%d,"wakings":%d,"strikes":%d,"by_hand":%d,"spent":%d,"reads":[%d,%d,%d],"answer":"%s","digest":"%016x"}}%s`, o.finished, o.right, o.first_wrong, o.wrong, o.broken, o.astray, o.turned, o.cells, o.places, o.moments, o.wakings, o.strikes, o.by_hand, o.spent, o.reads[0], o.reads[1], o.reads[2], o.answer, o.digest, "\n" if i == len(named) - 1 else ",\n")
		good := o.right && o.first_wrong == 0
		switch n.name {
		case "big": if !good do failed += 1
		case "hold": if !good && !(t.harm == .Cancer && t.p == rate(200)) do failed += 1 // at 2% a colony takes over in the end, see README
		case "calm": if !good || o.astray > 0 do failed += 1
		}
		if n.name == "replay" || n.name == "seeds" || n.name == "hands" || n.name == "enemies" || n.name == "life" do continue
		fmt.printfln("%s %v side %d p %.2f%% %d^%d meteor %d spoiled %.0f%%: finished %d, right %v, first wrong %d, wrong %d broken %d turned %d of %d, struck %d, by hand %d of %d, reads %v, %s", n.name, t.harm, t.side, f64(t.p) / 655.36, t.m, t.n, t.meteor if t.meteor_every > 0 else 0, f64(t.spoiled) / 655.36, o.finished, o.right, o.first_wrong, o.wrong, o.broken, o.turned, o.cells, o.strikes, o.by_hand, o.wakings, o.reads, o.answer)
	}
	for h in HARMS do for r in SEED_RATES {
		tried, won := 0, 0
		for n in named do if n.name == "seeds" && n.t.harm == h && n.t.p == rate(r) {
			tried += 1
			won += int(n.o.right && n.o.first_wrong == 0)
		}
		if tried > 0 do fmt.printfln("seeds %v %.0f%%: %d of %d", h, f64(r) / 100, won, tried)
	}
	for r in ([]int{100, 150, 200, 250}) do for c in LIVES {
		seen := false
		for n in named do if n.name == "life" && n.t.p == rate(r) && n.t.rule == c.rule && n.t.hands == c.hands {
			if !seen do fmt.printf("life %s, %d hands, %.1f%%: lost at", "this rule" if c.rule == th.HEALER else "a003's rule", c.hands, f64(r) / 100)
			seen = true
			fmt.printf(" %d", n.o.first_wrong)
		}
		if seen do fmt.println()
	}
	tried, won := 0, 0
	for n, i in named {
		if n.name != "hands" && n.name != "enemies" do continue
		a := "this rule" if n.t.rule == th.HEALER else "a003's rule"
		if n.name == "enemies" do for e in ENEMIES do if e.text == n.t.enemy do a = e.name
		tried += 1
		won += int(n.o.right && n.o.first_wrong == 0)
		if i + 1 < len(named) {
			next := named[i + 1]
			if next.name == n.name && next.t.p == n.t.p && next.t.hands == n.t.hands && next.t.enemy == n.t.enemy && next.t.rule == n.t.rule do continue
		}
		fmt.printfln("%s %s, %d hands, %.1f%%: %d of %d", n.name, a, n.t.hands if n.t.hands > 0 else 4, f64(n.t.p) / 655.36, won, tried)
		tried, won = 0, 0
	}
	fmt.sbprintln(&b, "]")
	save(out, "trials.json", &b, &failed)
	fmt.sbprintln(&b, "[")
	for l, i in limits {
		fmt.sbprintf(&b, `{{"harm":"%v","step":"%v","holds":%d,"probes":[`, l.harm, l.step, l.holds)
		first := true
		for n, g in l.tried do if n > 0 {
			fmt.sbprintf(&b, "%s[%d,%d,%d]", "" if first else ",", 50 * g, n, l.won[g])
			first = false
		}
		fmt.sbprintf(&b, "]}}%s", "\n" if i == len(limits) - 1 else ",\n")
	}
	fmt.sbprintln(&b, "]")
	save(out, "limits.json", &b, &failed)
	for l in limits do fmt.printfln("limit +%v %v: %d", l.step, l.harm, l.holds)
	// one line per bit: came through, damaged bodies left at the end, digest
	healed := 0
	fmt.sbprintln(&b, "[")
	for o, bit in slipped {
		good := o.right && o.first_wrong == 0
		healed += int(good)
		fmt.sbprintf(&b, `[%d,%v,%d,"%016x"]%s`, bit, good, o.broken, o.digest, "\n" if bit == len(slipped) - 1 else ",\n")
	}
	fmt.sbprintln(&b, "]")
	save(out, "slips.json", &b, &failed)
	if len(slips) > 0 do fmt.printfln("slip: %d of %d one-bit mistakes healed", healed, len(slips))
	fmt.printfln("THESEUS_A004_FAILED=%d SECONDS=%.1f", failed, time.duration_seconds(time.tick_since(began)))
	if failed > 0 do os.exit(1)
}

save :: proc(out, name: string, b: ^strings.Builder, failed: ^int) {
	if os.write_entire_file(strings.concatenate({out, "/", name}), transmute([]u8)strings.to_string(b^)) != nil do failed^ += 1
	strings.builder_reset(b)
}
