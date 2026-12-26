// Drawn laws added together, a001's refit against the pair search. drawn MODE LAWS SEED TOTAL FROM TO
// composite: a001's two-law world with the noise of "noisy".
// ramp: slanted, outside what the laws can state.
// exact: no noise. noisy: +-2 everywhere, +-50 on one in ten. noise: no law at all, LAWS odd = heavy tail.
package main
import al "../src"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:time"
import win "core:sys/windows"

foreign import kernel32 "system:Kernel32.lib"
@(default_calling_convention = "system")
foreign kernel32 {
	GetThreadTimes :: proc(thread: win.HANDLE, created, ended, kernel, user: ^win.FILETIME) -> win.BOOL ---
}

E: al.Ecology
obs: [al.CAP]al.Obs

// The same for the ramp: every input, most of them never seen.
ramp_distance :: proc(slope: i32) -> (wrong: int, sum: i64) {
	for x0 in i32(-16) ..= 15 {
		for x1 in i32(-16) ..= 15 {
			for ctx in 0 ..< 16 {
				d := -slope * max(0, x0 + x1)
				for k in 0 ..< E.n_active {
					g, _ := al.eval_law(E.active[k], {x = {x0, x1}, ctx = u8(ctx)})
					d += g
				}
				wrong += int(d != 0)
				sum += i64(al.abs32(d))
			}
		}
	}
	return
}

// The package's kinds of noise by name. LAWS 0 gives the noise alone.
KINDS := [al.Noise]string{.TINY = "tiny", .WIDE = "wide", .BELL = "bell", .RARE = "rare", .OFTEN = "often", .ONE_SIDE = "oneside", .GROWS = "grows", .BURST = "burst"}
fill_kind :: proc(kind: string, w: ^al.World, seed: u64) -> i64 {
	for name, k in KINDS {if name == kind {return al.fill_with(k, w, seed, &obs)}}
	return 0
}

is_kind :: proc(mode: string) -> bool {
	for k in KINDS {if k == mode {return true}}
	return false
}

// Processor time of this thread: other work on the machine slows it far less than the clock.
cpu_time :: proc() -> time.Duration {
	a, b, k, u: win.FILETIME
	GetThreadTimes(win.GetCurrentThread(), &a, &b, &k, &u)
	ticks :: proc(t: win.FILETIME) -> i64 {return i64(t.dwHighDateTime) << 32 | i64(t.dwLowDateTime)}
	return time.Duration((ticks(k) + ticks(u)) * 100)
}

// With the true laws in place: does the search think something is hidden, and which rule says so?
why :: proc(kind: string, n: int, seed: u64, total: int) {
	r := al.Rng{seed}
	sided, lines, scopes, moved := 0, 0, 0, 0
	for s in 0 ..< total {
		w := al.World{n_law = n}
		for k in 0 ..< n {w.laws[k] = al.drawn_law(&r, al.below(&r, 4))}
		if is_kind(kind) {fill_kind(kind, &w, u64(s) + seed * 1_000_003)} else {al.fill_noisy(&w, u64(s) + seed * 1_000_003, &obs)}
		E = {}
		for k in 0 ..< n {E.active[k] = w.laws[k]}
		E.n_active = n
		al.observe(&E, obs[:])
		if al.one_sided(&E) {sided += 1} else if al.line_hides(&E, al.resid_l1(&E)) {lines += 1} else if !al.looks_settled(&E) {scopes += 1}
		moved += int(al.nudge(&E))
	}
	fmt.printfln("%-8s of %d with the true laws in place: all on one side %d, a line hides one %d, a region hides one %d, nudged off the truth %d", kind, total, sided, lines, scopes, moved)
}

main :: proc() {
	if os.args[1] == "why" {
		seed, _ := strconv.parse_int(os.args[3])
		why(os.args[2], 2, u64(seed), 100)
		return
	}
	a: [6]int
	for &v, i in a[1:] {v, _ = strconv.parse_int(os.args[i + 2])}
	mode, n, seed, total, from, to := os.args[1], a[1], u64(a[2]), a[3], a[4], a[5]
	r := al.Rng{seed}
	exact, zero, laws, near: [2]int
	off: [2]i64
	fits := 0 // wrong, but the residual is no larger than the truth's
	broken := 0 // right before the pair search, wrong after it
	took: [2]time.Duration
	longest: time.Duration
	for s in 0 ..< min(total, to) {
		w := al.World{n_law = 0 if mode == "noise" || mode == "composite" || mode == "ramp" else n}
		for k in 0 ..< w.n_law {w.laws[k] = al.drawn_law(&r, al.below(&r, 4))}
		if s < from {continue}
		// The world seeds of a001's attack when SEED is its seed, 0x5eed.
		ws := u64(s) * 104729 + u64(n) + (0 if seed == 0x5eed else seed * 1_000_003)
		floor := i64(0)
		if is_kind(mode) {floor = fill_kind(mode, &w, ws)}
		switch mode {
		case "exact": al.fill_world(&w, ws, &obs)
		case "noisy": floor = al.fill_noisy(&w, ws, &obs)
		case "composite":
			w = al.world(4)
			floor = al.fill_noisy(&w, ws, &obs)
		case "ramp": // a rule along the diagonal, which no law here can state; LAWS is the slope
			w.n_law = 0
			q := al.Rng{1000 + u64(s)}
			for &o in obs {
				o = al.random_obs(&q)
				o.y = i32(n) * max(0, o.x[0] + o.x[1])
			}
		case "noise": al.fill_pure_noise(ws, n & 1 == 1, &obs)
		}
		E = {}
		t := cpu_time()
		al.observe(&E, obs[:])
		al.learn(&E)
		al.re_equilibrate_laws(&E)
		al.shelter_failed(&E)
		right := false
		for m in 0 ..< 2 {
			if m == 1 {al.refit_pairs(&E)}
			d := cpu_time() - t
			took[m] += d
			longest = max(longest, d)
			if al.verify_conservation(&E) != 0 {
				fmt.println("DRIFT")
				os.exit(1)
			}
			wrong, sum := al.distance(&E, &w)
			if mode == "ramp" {wrong, sum = ramp_distance(i32(n))}
			exact[m] += int(wrong == 0)
			broken += int(m == 1 && right && wrong != 0)
			right = wrong == 0
			fits += int(m == 1 && wrong != 0 && al.resid_l1(&E) <= floor)
			zero[m] += int(al.resid_l1(&E) == 0)
			near[m] += int(al.resid_l1(&E) <= floor + 64)
			laws[m] += E.n_active
			off[m] += sum * 1000 / 16384
		}
	}
	fmt.printfln("%s laws=%d seed=%d cases=%d exact=%d,%d broken=%d fits=%d zero=%d,%d near=%d,%d kept=%d,%d off=%d,%d ms=%d,%d longest_ms=%d", mode, n, seed, min(total, to) - from,
		exact[0], exact[1], broken, fits, zero[0], zero[1], near[0], near[1], laws[0], laws[1], off[0], off[1], i64(time.duration_milliseconds(took[0])), i64(time.duration_milliseconds(took[1])), i64(time.duration_milliseconds(longest)))
}
