// theseus-a003 outdir [full|quick|replay] [threads] [part]: runs the study and writes trials.json, limits.json and slips.json.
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

GRID :: 64 // steps of half a percent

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
seeds := 2

rate :: proc(per_10000: int) -> u32 { return u32(per_10000 * 65536 / 10000) }

// Everything at once, at one rate.
full :: proc(harm: th.Harm, per_10000: int, m, n, digits, hold: int, seed: u64) -> (t: th.Trial) {
	t = {rule = th.HEALER, enemy = th.CANCER, harm = harm, side = 24, meteor = 8, meteor_every = 50, seed = seed, m = m, n = n, digits = digits, hold = hold}
	t.p, t.wire, t.dead, t.spoiled = rate(per_10000), rate(per_10000), rate(per_10000), rate(1000)
	t.limit = 3 * (2 * n + digits) + 100 + hold // moments it may take, and then those it must hold
	return
}

HARMS := [?]th.Harm{.Noise, .Dark, .Liar, .Hasty, .Late, .Traitor, .Cancer}

find_limit :: proc(l: ^Limit) {
	survives :: proc(l: ^Limit, g: int) -> bool {
		for s in 1 ..= seeds {
			t := full(l.harm, 50 * g, 2, 12, 4, 60, u64(s))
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
		case ^Named: t.o = th.run_trial(t.t)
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
	no_hand := swap(th.HEALER, "put x j sick", "put x j zero") // writes its body over itself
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
		for h in HARMS do name(&named, part, "hold", full(h, 200, 2, 12, 4, 4000 / k, 6))
		// nothing fails: no cell may ever be wrong
		for side in ([]int{12, 16, 24}) {
			t := full(.Noise, 0, 3, 20, 10, 50, u64(side))
			t.side, t.meteor_every, t.spoiled = side, 0, 0
			name(&named, part, "calm", t)
		}
		// fresh seeds near the limit
		for h in HARMS do for r in ([]int{200, 300, 400, 500}) do for s in 0 ..< 10 / k do name(&named, part, "seeds", full(h, r, 3, 12, 6, 60, u64(100 + s)))
		// one meteor, of growing size, on a machine that fails at 0 or 2%
		for h in HARMS do for r in ([]int{0, 200}) do for side := 8; side <= 20; side += 2 {
			t := full(h, r, 2, 12, 4, 100, 7)
			t.meteor, t.meteor_every, t.limit = side, 80, 159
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
		// the physics gives every cell more hands; the healing rule goes on using one, a greedy cancer uses all
		for hands in ([]int{1, 2, 3, 4}) do for r in ([]int{50, 100, 200, 300}) do for seed in u64(1) ..= 3 {
			t := full(.Cancer, r, 2, 4, 2, 60, seed)
			t.enemy, t.hands, t.meteor_every = th.GREEDY, hands, 30
			name(&named, part, "hands", t)
		}
		for step in Step do for h in HARMS do if part == "" || part == "limit" {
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
			if h == .Cancer do t.enemy, t.hands = th.GREEDY, 3
			t.rule = no_hand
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
			t.slip, t.side, t.meteor, t.meteor_every, t.limit = bit, 16, 5, 15, 50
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
		rule := "healer" if t.rule == th.HEALER else "no hand"
		enemy := "cancer" if t.enemy == th.CANCER else "greedy" if t.enemy == th.GREEDY else "other words"
		fmt.sbprintf(&b, `{{"name":"%s","rule":"%s","harm":"%v","enemy":"%s","slip":%d,"hands":%d,"side":%d,"p":%d,"wire":%d,"dead":%d,"spoiled":%d,"meteor":%d,"meteor_every":%d,"seed":%d,"m":%d,"n":%d,"digits":%d,"hold":%d,"limit":%d,`, n.name, rule, t.harm, enemy, t.slip, max(t.hands, 1), t.side, t.p, t.wire, t.dead, t.spoiled, t.meteor, t.meteor_every, t.seed, t.m, t.n, t.digits, t.hold, t.limit)
		fmt.sbprintf(&b, `"finished":%d,"right":%v,"first_wrong":%d,"wrong":%d,"broken":%d,"astray":%d,"turned":%d,"cells":%d,"places":%d,"moments":%d,"wakings":%d,"strikes":%d,"by_hand":%d,"spent":%d,"reads":[%d,%d,%d],"answer":"%s","digest":"%016x"}}%s`, o.finished, o.right, o.first_wrong, o.wrong, o.broken, o.astray, o.turned, o.cells, o.places, o.moments, o.wakings, o.strikes, o.by_hand, o.spent, o.reads[0], o.reads[1], o.reads[2], o.answer, o.digest, "\n" if i == len(named) - 1 else ",\n")
		good := o.right && o.first_wrong == 0
		switch n.name {
		case "big", "hold": if !good do failed += 1
		case "calm": if !good || o.astray > 0 do failed += 1
		}
		if n.name == "replay" || n.name == "seeds" do continue
		if n.name == "hands" do fmt.printf("%d ", t.hands)
		fmt.printfln("%s %v side %d p %.2f%% %d^%d meteor %d spoiled %.0f%%: finished %d, right %v, first wrong %d, wrong %d broken %d turned %d of %d, struck %d, by hand %d of %d, reads %v, %s", n.name, t.harm, t.side, f64(t.p) / 655.36, t.m, t.n, t.meteor if t.meteor_every > 0 else 0, f64(t.spoiled) / 655.36, o.finished, o.right, o.first_wrong, o.wrong, o.broken, o.turned, o.cells, o.strikes, o.by_hand, o.wakings, o.reads, o.answer)
	}
	for h in HARMS do for r in ([]int{200, 300, 400, 500}) {
		tried, won := 0, 0
		for n in named do if n.name == "seeds" && n.t.harm == h && n.t.p == rate(r) {
			tried += 1
			won += int(n.o.right && n.o.first_wrong == 0)
		}
		if tried > 0 do fmt.printfln("seeds %v %.0f%%: %d of %d", h, f64(r) / 100, won, tried)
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
	for i := 0; i < len(limits); i += len(HARMS) {
		fmt.printf("limit +%v:", limits[i].step)
		for l in limits[i:][:len(HARMS)] do fmt.printf(" %v %d", l.harm, l.holds)
		fmt.println()
	}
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
	fmt.printfln("THESEUS_A003_FAILED=%d SECONDS=%.1f", failed, time.duration_seconds(time.tick_since(began)))
	if failed > 0 do os.exit(1)
}

save :: proc(out, name: string, b: ^strings.Builder, failed: ^int) {
	if os.write_entire_file(strings.concatenate({out, "/", name}), transmute([]u8)strings.to_string(b^)) != nil do failed^ += 1
	strings.builder_reset(b)
}
