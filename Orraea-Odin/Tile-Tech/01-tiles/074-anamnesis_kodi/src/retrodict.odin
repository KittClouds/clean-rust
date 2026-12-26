package ak

import "core:math/bits"

// Which of m candidates is the true one? Question q reads bit q of the candidate's signature. Worst number of questions:
// exact  best possible decision tree
// greedy always the question with the most even split (lowest number on a tie)
// fixed  questions 0, 1, 2, ... in that order until everything is told apart
// exact <= greedy and exact <= fixed always hold. greedy <= fixed usually holds, but not always.

CANDIDATES_MAX :: 12
QUESTIONS_MAX  :: 16

Question_Set :: struct {
	signature: [CANDIDATES_MAX]u16,
	m, n:      int,
}

Memo :: [1 << CANDIDATES_MAX]u8 // depth by subset; 255 is not known yet, 254 cannot be resolved

@(private)
Columns :: struct {
	col: [QUESTIONS_MAX]u16, // candidates with a 1 on question q
	n:   int,
	all: u16,
}

@(private)
columns_of :: proc "contextless" (p: ^Question_Set) -> (c: Columns, status: Status) {
	if p.m < 1 || p.m > CANDIDATES_MAX || p.n < 0 || p.n > QUESTIONS_MAX { return {}, .REFUSED_OVERFLOW }
	c.n = p.n
	c.all = u16(1 << uint(p.m) - 1)
	for i in 0..<p.m {
		for q in 0..<p.n { c.col[q] |= (p.signature[i] >> uint(q) & 1) << uint(i) }
	}
	return c, .OK_EXACT
}

@(private)
exact_step :: proc "contextless" (c: ^Columns, memo: ^Memo, left: u16) -> u8 {
	if left & (left - 1) == 0 { return 0 }
	if memo[left] != 255 { return memo[left] }
	best := u8(254)
	for q in 0..<c.n {
		yes := left & c.col[q]
		if yes == 0 || yes == left { continue }
		worse := max(exact_step(c, memo, yes), exact_step(c, memo, left &~ yes))
		if worse < 254 { best = min(best, worse + 1) }
	}
	memo[left] = best
	return best
}

// REFUSED_FIBER_OPEN when two candidates have the same signature: no questions can separate them.
exact_minimax_depth :: proc "contextless" (p: ^Question_Set) -> (depth: int, status: Status) {
	c, e := columns_of(p)
	if e != .OK_EXACT { return 0, e }
	memo: Memo = ---
	for &x in memo[:1 << uint(p.m)] { x = 255 }
	d := exact_step(&c, &memo, c.all)
	if d >= 254 { return 0, .REFUSED_FIBER_OPEN }
	return int(d), .OK_EXACT
}

@(private)
greedy_step :: proc "contextless" (c: ^Columns, left: u16) -> int {
	if left & (left - 1) == 0 { return 0 }
	pick, size := u16(0), 99
	for q in 0..<c.n {
		yes := left & c.col[q]
		if yes == 0 || yes == left { continue }
		larger := int(max(bits.count_ones(yes), bits.count_ones(left &~ yes)))
		if larger < size { pick, size = yes, larger }
	}
	if pick == 0 { return 99 }
	return 1 + max(greedy_step(c, pick), greedy_step(c, left &~ pick))
}

greedy_worst_depth :: proc "contextless" (p: ^Question_Set) -> (depth: int, status: Status) {
	c, e := columns_of(p)
	if e != .OK_EXACT { return 0, e }
	d := greedy_step(&c, c.all)
	if d >= 99 { return 0, .REFUSED_FIBER_OPEN }
	return d, .OK_EXACT
}

fixed_worst_depth :: proc "contextless" (p: ^Question_Set) -> (depth: int, status: Status) {
	if _, e := columns_of(p); e != .OK_EXACT { return 0, e }
	for k in 0..=p.n {
		seen := u16(1 << uint(k) - 1)
		apart := true
		for i in 1..<p.m {
			for j in 0..<i { apart &= (p.signature[i] ~ p.signature[j]) & seen != 0 }
		}
		if apart { return k, .OK_EXACT }
	}
	return 0, .REFUSED_FIBER_OPEN
}

// The origins that are left after an erasure as candidates, the erased cells as questions (lowest cell first).
fiber_questions :: proc "contextless" (f: ^Past_Fiber, erased: u64, steps: int) -> (p: Question_Set, ok: bool) {
	if f.count < 1 || f.count > CANDIDATES_MAX || !steps_ok(steps) || bits.count_ones(erased) > QUESTIONS_MAX { return {}, false }
	for o in 0..<ORIGINS {
		if !fiber_has(f, o) { continue }
		w := lattice_forward(origin_embed(o), steps)
		p.n = 0
		for cell in 0..<uint(64) {
			if erased >> cell & 1 == 0 { continue }
			p.signature[p.m] |= u16(w >> cell & 1) << uint(p.n)
			p.n += 1
		}
		p.m += 1
	}
	return p, true
}

// What does one environment qubit say about S when it is measured along Z, X or Y? S is qubit 0, fragments are 1 to 6.

FRAGMENTS :: 6

Witness_Mode :: enum u8 {
	BRANCHED,  // each fragment is a copy of S in the Z basis
	SCRAMBLED, // the same after H on each fragment: the copy has moved to the X basis
	PARITY,    // only the parity of all six fragments equals S
}

Basis :: enum u8 { Z, X, Y }

witness_prepare :: proc "contextless" (st: ^State, mode: Witness_Mode) -> Status {
	if e := state_init(st, FRAGMENTS + 1); e != .OK_EXACT { return e }
	if e := apply_H(st, 0); e != .OK_EXACT { return e }
	if mode == .PARITY {
		for m in 1..<FRAGMENTS {
			if e := apply_H(st, m); e != .OK_EXACT { return e }
		}
		for q in 0..<FRAGMENTS {
			if e := apply_CNOT(st, q, FRAGMENTS); e != .OK_EXACT { return e }
		}
		return .OK_EXACT
	}
	for m in 1..=FRAGMENTS {
		if e := apply_CNOT(st, 0, m); e != .OK_EXACT { return e }
		if mode == .SCRAMBLED {
			if e := apply_H(st, m); e != .OK_EXACT { return e }
		}
	}
	return .OK_EXACT
}

// Chance that S (along Z) and the fragment (along the basis) give the same bit, times 2: always 0, 1 or 2 for the
// three modes; refused when it is anything else.
basis_agreement :: proc "contextless" (st: ^State, fragment: int, basis: Basis) -> (halves: i64, status: Status) {
	if e := check_state_admissible(st); e != .OK_EXACT { return 0, e }
	if fragment < 1 || fragment >= int(st.n) || basis > max(Basis) || st.sde > 32 { return 0, .REFUSED_OVERFLOW }
	x := st^
	if basis == .Y {
		if e := apply_phase(&x, fragment, -2); e != .OK_EXACT { return 0, e }
	}
	if basis != .Z {
		if e := apply_H(&x, fragment); e != .OK_EXACT { return 0, e }
	}
	su, sv: i64
	for i in 0..<1 << uint(x.n) {
		if i & 1 != i >> uint(fragment) & 1 { continue }
		u, v := oct_norm_sq(x.amp[i])
		su += u
		sv += v
	}
	for h in i64(0)..=2 {
		if s, ok := cmp_zsqrt2(su << 1, sv << 1, h << uint(x.sde), 0); ok && s == 0 { return h, .OK_EXACT }
	}
	return 0, .REFUSED_NON_UNITARY
}

// Do the other five fragments together say anything about S? Compares their joint density matrices for S = 0 and S = 1.
five_know_nothing :: proc "contextless" (st: ^State, left_out: int) -> (nothing: bool, status: Status) {
	if e := check_state_admissible(st); e != .OK_EXACT { return false, e }
	if st.n != FRAGMENTS + 1 || left_out < 1 || left_out > FRAGMENTS { return false, .REFUSED_OVERFLOW }
	low := 1 << uint(left_out) - 1
	for i in 0..<32 {
		for j in 0..<32 {
			diff: Octava
			for s in 0..<4 { // bit 0 is S, bit 1 the fragment left out
				a := (i << 1 & low) | (i << 1 &~ low) << 1 | s & 1 | (s >> 1) << uint(left_out)
				b := (j << 1 & low) | (j << 1 &~ low) << 1 | s & 1 | (s >> 1) << uint(left_out)
				t := oct_mul(st.amp[a], oct_conj(st.amp[b]))
				diff += t if s & 1 == 0 else -t
			}
			if diff != {} { return false, .OK_EXACT }
		}
	}
	return true, .OK_EXACT
}

// Parity of all six fragments equals S in every part of the state.
all_six_know :: proc "contextless" (st: ^State) -> bool {
	if check_state_admissible(st) != .OK_EXACT || st.n != FRAGMENTS + 1 { return false }
	for a, i in st.amp {
		if a != {} && bits.count_ones(u8(i)) & 1 != 0 { return false }
	}
	return true
}
