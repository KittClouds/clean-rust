// theseus-a002 outdir [full|quick|replay] [threads]: runs the study and writes trials.json and limits.json. `replay` runs only
// the small machines that the Python check replays.
package main

import th "../src"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"

// The cheats taken away one after another; each row keeps those above it.
Step :: enum {
	Clock, // only cells fail; no clock already
	Wires, // questions come back as lies
	Dead, // cells that never work
	Start, // one cell in ten wrong from the beginning
	Meteors, // an 8 x 8 hole through everything every 50 moments
}

Limit :: struct {
	healer:     th.Healer,
	harm:       th.Harm,
	step:       Step,
	holds:      int, // of 10,000: the highest rate tried at which every seed came through; -1 if not even 0 did
	tried, won: [GRID + 1]int,
}

GRID :: 64 // steps of a quarter percent

Named :: struct {
	name: string,
	t:    th.Trial,
	o:    th.Outcome,
}

Task :: union {
	^Named,
	^Limit,
}

tasks: [dynamic]Task
at: int
seeds := 2

rate :: proc(per_10000: int) -> u32 { return u32(per_10000 * 65536 / 10000) }

// Everything at once, at one rate.
full :: proc(harm: th.Harm, per_10000: int, m, n, digits, hold: int, seed: u64) -> (t: th.Trial) {
	t = {healer = .Great, harm = harm, side = 24, meteor = 8, meteor_every = 50, seed = seed, m = m, n = n, digits = digits, hold = hold}
	t.p, t.wire, t.dead, t.spoiled = rate(per_10000), rate(per_10000), rate(per_10000), rate(1000)
	t.limit = 5 * (2 * n + digits) + 200 + hold // moments it may take, and then those it must hold
	return
}

find_limit :: proc(l: ^Limit) {
	survives :: proc(l: ^Limit, g: int) -> bool {
		for s in 1 ..= seeds {
			t := full(l.harm, 25 * g, 2, 12, 4, 200, u64(s))
			t.healer = l.healer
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
	l.holds = 25 * lo
}

worker :: proc() {
	for {
		i := sync.atomic_add(&at, 1)
		if i >= len(tasks) do return
		switch t in tasks[i] {
		case ^Named: t.o = th.run_trial(t.t)
		case ^Limit: find_limit(t)
		}
	}
}

main :: proc() {
	out := os.args[1]
	quick := len(os.args) > 2 && os.args[2] != "full"
	only_replay := len(os.args) > 2 && os.args[2] == "replay"
	threads := 8
	if len(os.args) > 3 do threads, _ = strconv.parse_int(os.args[3])
	if quick do seeds = 1
	began := time.tick_now()
	named: [dynamic]^Named
	limits: [dynamic]^Limit
	name :: proc(list: ^[dynamic]^Named, name: string, t: th.Trial) {
		append(list, new_clone(Named{name = name, t = t}))
		append(&tasks, list[len(list) - 1])
	}

	if !only_replay {
		// the big calculations, everything failing at 2%
		k := 5 if quick else 1
		name(&named, "big", full(.Liar, 200, 2, 200 / k, 61, 100, 1))
		name(&named, "big", full(.Dark, 200, 3, 120 / k, 58, 100, 2))
		name(&named, "big", full(.Hasty, 200, 2, 150 / k, 46, 100, 3))
		name(&named, "big", full(.Late, 200, 3, 100 / k, 48, 100, 4))
		name(&named, "big", full(.Noise, 200, 2, 150 / k, 46, 100, 5))
		// holding an answer
		for harm in th.Harm do name(&named, "hold", full(harm, 200, 2, 12, 4, 4000 / k, 6))
		// nothing fails: no cell may ever be wrong
		for h in th.Healer do if h != .Alone do for side in ([]int{8, 16, 24}) {
			t := full(.Noise, 0, 3, 20, 10, 50, u64(side))
			t.healer, t.side, t.meteor_every, t.spoiled = h, side, 0, 0
			name(&named, "calm", t)
		}
		// one meteor, of growing size, on a machine that fails at 0 or 2%
		for harm in th.Harm do for r in ([]int{0, 200}) do for side in 9 ..= 16 do if !quick || side % 4 == 0 {
			t := full(harm, r, 2, 12, 4, 200, 7)
			t.meteor, t.meteor_every, t.limit = side, 40, 290
			name(&named, "meteor", t)
		}
		for h in ([]th.Healer{.Great, .Block, .Tee, .Classic}) do for s in Step do for harm in th.Harm {
			append(&limits, new_clone(Limit{healer = h, harm = harm, step = s}))
			append(&tasks, limits[len(limits) - 1])
		}
	}
	// small machines for the independent check, which replays them cell by cell
	for h in th.Healer do for harm in th.Harm do if h == .Great || h == .Block || harm == .Noise {
		t := full(harm, 300, 2 + int(harm) % 2, 3, 2, 10, 11 + u64(harm))
		t.healer, t.side, t.meteor, t.meteor_every, t.limit = h, 9, 3, 7, 25
		name(&named, "replay", t)
	}

	pool := make([]^thread.Thread, threads)
	for &t in pool do t = thread.create_and_start(worker)
	for t in pool do thread.join(t)

	failed := 0
	b: strings.Builder
	fmt.sbprintln(&b, "[")
	for n, i in named {
		t, o := n.t, n.o
		fmt.sbprintf(&b, `{{"name":"%s","healer":"%v","harm":"%v","side":%d,"p":%d,"wire":%d,"dead":%d,"spoiled":%d,"meteor":%d,"meteor_every":%d,"seed":%d,"m":%d,"n":%d,"digits":%d,"hold":%d,"limit":%d,`, n.name, t.healer, t.harm, t.side, t.p, t.wire, t.dead, t.spoiled, t.meteor, t.meteor_every, t.seed, t.m, t.n, t.digits, t.hold, t.limit)
		fmt.sbprintf(&b, `"finished":%d,"right":%v,"first_wrong":%d,"wrong":%d,"broken":%d,"cells":%d,"places":%d,"moments":%d,"updates":%d,"strikes":%d,"lies":%d,"forgotten":%d,"reads":[%d,%d,%d],"answer":"%s","digest":"%016x"}}%s`, o.finished, o.right, o.first_wrong, o.wrong, o.broken, o.cells, o.places, o.moments, o.updates, o.strikes, o.lies, o.forgotten, o.reads[0], o.reads[1], o.reads[2], o.answer, o.digest, "\n" if i == len(named) - 1 else ",\n")
		good := o.right && o.first_wrong == 0
		switch n.name {
		case "big", "hold": if !good || o.moments != o.finished + t.hold do failed += 1
		case "calm": if !good || o.wrong > 0 do failed += 1
		}
		if n.name != "replay" do fmt.printfln("%s %v %v side %d p %.2f%% %d^%d meteor %d: finished %d, right %v, first wrong %d, wrong %d of %d, struck %d, lies %d, forgotten %d, reads %v, %s", n.name, t.healer, t.harm, t.side, f64(t.p) / 655.36, t.m, t.n, t.meteor if t.meteor_every > 0 else 0, o.finished, o.right, o.first_wrong, o.wrong, o.cells, o.strikes, o.lies, o.forgotten, o.reads, o.answer)
	}
	fmt.sbprintln(&b, "]")
	if os.write_entire_file(strings.concatenate({out, "/trials.json"}), transmute([]u8)strings.to_string(b)) != nil do failed += 1
	strings.builder_reset(&b)
	fmt.sbprintln(&b, "[")
	for l, i in limits {
		fmt.sbprintf(&b, `{{"healer":"%v","harm":"%v","step":"%v","holds":%d,"probes":[`, l.healer, l.harm, l.step, l.holds)
		first := true
		for n, g in l.tried do if n > 0 {
			fmt.sbprintf(&b, "%s[%d,%d,%d]", "" if first else ",", 25 * g, n, l.won[g])
			first = false
		}
		fmt.sbprintf(&b, "]}}%s", "\n" if i == len(limits) - 1 else ",\n")
	}
	fmt.sbprintln(&b, "]")
	if os.write_entire_file(strings.concatenate({out, "/limits.json"}), transmute([]u8)strings.to_string(b)) != nil do failed += 1
	for i := 0; i < len(limits); i += len(th.Harm) {
		fmt.printf("limit %v +%v:", limits[i].healer, limits[i].step)
		for l in limits[i:][:len(th.Harm)] do fmt.printf(" %v %d", l.harm, l.holds)
		fmt.println()
	}
	fmt.printfln("THESEUS_A002_FAILED=%d SECONDS=%.1f", failed, time.duration_seconds(time.tick_since(began)))
	if failed > 0 do os.exit(1)
}
