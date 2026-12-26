package seeker_tiles

import ap "../../apate/src"

// Trick: Apate turns signs, a tracker tries to name the hidden key all the same. The game is that of apate-a001: sixteen
// signs a tick, 200 ticks, keys 1 to 15. The attack is worked out before the game (`trick_plan`, up to ten seconds, on a
// thread); the game itself replays it on the real tracker.

TRICK_TICKS :: ap.TICKS
TRICK_NONE :: ap.NONE
TRICK_PURSES := [4]int{80, 160, 320, 800} // 2.5, 5, 10 and 25 % of all signs

Trick_Liar :: enum u8 {APATE, CHANCE}
Trick_Tracker :: enum u8 {V3, SHIELD}
@(private = "file") KIND := [Trick_Tracker]ap.Kind{.V3 = .V3, .SHIELD = .SHIELD}

Lies :: [TRICK_TICKS]u16

Trick :: struct {
	seed:    u64,
	dwell:   int, // ticks between changes of key
	liar:    Trick_Liar,
	tracker: Trick_Tracker,
	purse:   int, // index into TRICK_PURSES
	keys:    [TRICK_TICKS]u8,
	plans:   [Trick_Tracker][4]Lies, // Apate's, for this seed and dwell
	planned: [Trick_Tracker][4]bool,
	lies:    Lies, // in play
	state:   ap.State,
	die:     Rng,
	t:       int, // ticks played
	answers: [TRICK_TICKS]u16,
	wrong:   int,
	spent:   int,
	sides:   int, // of the die that were wrong, summed: what the attack was worth on average
}

trick_start :: proc(k: ^Trick, seed: u64, dwell: int) {
	k.seed, k.dwell = seed, dwell
	k.keys = ap.episode(seed, dwell)
	k.planned = {}
	trick_again(k)
}

// Back to the first tick of the same game. Also after a change of liar, tracker or purse.
trick_again :: proc(k: ^Trick) {
	k.state, k.die, k.t, k.wrong, k.spent, k.sides = {}, {k.seed ~ 0xD1E}, 0, 0, 0, 0
	if k.liar == .APATE do k.lies = k.plans[k.tracker][k.purse]
	else do k.lies = chance_lies(k.seed, TRICK_PURSES[k.purse])
}

trick_ready :: proc(k: ^Trick) -> bool {return k.liar == .CHANCE || k.planned[k.tracker][k.purse]}
trick_over :: proc(k: ^Trick) -> bool {return k.t >= TRICK_TICKS}

// A plan for the game it was made for is kept; false for any other.
trick_take_plan :: proc(k: ^Trick, job: Trick_Job, lies: ^Lies) -> bool {
	if job.seed != k.seed || job.dwell != k.dwell do return false
	k.plans[job.tracker][job.purse], k.planned[job.tracker][job.purse] = lies^, true
	if k.liar == .APATE && job.tracker == k.tracker && job.purse == k.purse do trick_again(k)
	return true
}

trick_step :: proc(k: ^Trick) -> bool {
	if !trick_ready(k) || trick_over(k) do return false
	kind, truth, lie := KIND[k.tracker], u16(k.keys[k.t]), k.lies[k.t]
	answer := ap.track(&k.state, kind, trick_sent(k, k.t) ~ lie)
	k.sides += ap.wrong_sides(&k.state, kind, answer, truth)
	if k.tracker == .SHIELD do answer = ap.throw(kind, &k.state.count, answer, below(&k.die, ap.DIE))
	k.answers[k.t] = answer
	k.wrong += int(answer != truth)
	k.spent += ap.weight(lie)
	k.t += 1
	return !trick_over(k)
}

// The sixteen signs the truth would send at tick t; a set bit is a minus.
trick_sent :: proc(k: ^Trick, t: int) -> u16 {return ap.walsh(u16(k.keys[t]))}

trick_average :: proc(k: ^Trick) -> f32 {return f32(k.sides) / ap.DIE}

// ------------------------------------------------------------------ the liar's plan

Trick_Job :: struct {
	seed:    u64,
	dwell:   int,
	tracker: Trick_Tracker,
	purse:   int,
}

trick_job :: proc(k: ^Trick) -> Trick_Job {return {k.seed, k.dwell, k.tracker, k.purse}}

// Apate's own search. `sides` is what it says the attack is worth.
trick_plan :: proc(job: Trick_Job, lies: ^Lies) -> (sides: int) {
	d := ap.Desk{purse = TRICK_PURSES[job.purse]}
	for &l in d.layers do l = make([]ap.Node, (d.purse + 1) * ap.SLOTS)
	d.steps = make([]ap.Step, ap.TICKS * (d.purse + 1) * ap.SLOTS)
	bought := make([]i32, d.purse + 1)
	defer {
		for l in d.layers do delete(l)
		delete(d.steps)
		delete(bought)
	}
	keys := ap.episode(job.seed, job.dwell)
	ap.scheme(&d, KIND[job.tracker], {}, keys[:], bought)
	ap.way_there(&d, d.purse, lies[:])
	return int(bought[d.purse])
}

// The same number of wrong signs in drawn places, no sign twice.
@(private)
chance_lies :: proc(seed: u64, n: int) -> (lies: Lies) {
	r := Rng{seed ~ 0xC4A2CE}
	for left := n; left > 0; {
		at := below(&r, TRICK_TICKS * 16)
		bit := u16(1) << uint(at % 16)
		if lies[at / 16] & bit != 0 do continue
		lies[at / 16] |= bit
		left -= 1
	}
	return
}
