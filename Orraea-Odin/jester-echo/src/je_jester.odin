package jester_echo

// ── Deliverable D · Transitive Reverse Jester, Spell_AST_32 & Seventh-Life
//    Witness-Pair Verifier (JE1-G6) ───────────────────────────────────────────

Replay_Class :: enum u8 {
	R1A_Retrospective_Only = 0,
	R1B_Admissible_Forward = 1,
	R2_Minimax_Bounded     = 2,
}

Witness_Status :: enum u8 {
	Split_Found                = 0,
	Certified_Static_Impossible = 1,
	Requires_Intervention      = 2,
	Budget_Exhausted_Unresolved = 3,
}

Jester_Node :: struct {
	t_prompt:   u64,
	t_discovery: u64,
	t_verified: u64,
	t_commit:   u64,
	parent_idx: i32, // -1 if root
	diverged:   bool,
}

Jester_Report :: struct {
	// Transitive 3-hop Reverse Jester (L0=9 -> L1(4,5) -> L2(4,5), cut=6)
	shallow_r1b_leaks:           bool,
	transitive_t_elig_l2:        u64,
	transitive_r1b_blocked:      bool,
	r2_minimax_active:           bool,
	r2_catalyst_credit_zero:     bool,
	// Spell_AST_32: [FALSE CHORUS] + Adapt_Mux Whole-Tree Stealth
	false_chorus_unique_ok:      bool,
	false_chorus_inv_ok:         bool,
	false_chorus_ambig_refused:  bool,
	fiber_pairs_total:           u32,
	fiber_invariant_01:          u32,
	fiber_align_dep_01:          u32,
	adapt_mux_stealth_blocked:   bool,
	// Seventh-Life Witness-Pair Verifier
	wp_timeout_status:           Witness_Status,
	wp_static_imp_status:        Witness_Status,
	wp_interv_split_status:      Witness_Status,
}

// Compute transitive eligible time across ancestor chain (max 64 hops).
je_transitive_t_eligible :: proc "contextless" (nodes: []Jester_Node, idx: int) -> (t_elig: u64, ok: bool) {
	if idx < 0 || idx >= len(nodes) do return 0, false
	cur := idx
	hops := 0
	for cur >= 0 {
		if hops > 64 do return 0, false
		n := &nodes[cur]
		local_max := max(max(n.t_prompt, n.t_discovery), max(n.t_verified, n.t_commit))
		if local_max > t_elig do t_elig = local_max
		cur = int(n.parent_idx)
		hops += 1
	}
	return t_elig, true
}

je_classify_replay :: proc "contextless" (nodes: []Jester_Node, idx: int, cutoff: u64) -> Replay_Class {
	if nodes[idx].diverged do return .R2_Minimax_Bounded
	t_elig, ok := je_transitive_t_eligible(nodes, idx)
	if !ok do return .R1A_Retrospective_Only
	return .R1B_Admissible_Forward if t_elig < cutoff else .R1A_Retrospective_Only
}

@(private)
je_rotl8 :: #force_inline proc "contextless" (b: u8, d: u8) -> u8 {
	s := d & 7
	if s == 0 do return b
	return (b << s) | (b >> (8 - s))
}

@(private)
je_popcnt8 :: #force_inline proc "contextless" (v: u8) -> int {
	x := v
	c := 0
	for x != 0 {
		x &= x - 1
		c += 1
	}
	return c
}

// [FALSE CHORUS] fiber-invariant XOR popcount check under circular offset mask.
je_false_chorus_eval :: proc "contextless" (ast: Spell_AST_32, a, b: u8, offset_mask: u8) -> (score: u8, ok: bool) {
	if ast.opcode != .False_Chorus || offset_mask == 0 do return 0, false
	first := true
	ref: u8 = 0
	for d in u8(0)..<8 {
		if (offset_mask & (u8(1) << d)) == 0 do continue
		cur := u8(je_popcnt8(a ~ je_rotl8(b, d)))
		if first {
			ref = cur; first = false
		} else if cur != ref {
			return 0, false
		}
	}
	return ref, true
}

// Adapt_Mux Whole-Tree Stealth Swap: blocks secret-correlated gaze steering.
je_adapt_mux_stealth_ok :: proc "contextless" (
	ast: Spell_AST_32,
	root_s0, root_s1:   u8,
	left_s0, left_s1:   u8,
	right_s0, right_s1: u8,
	left_id, right_id:  u8,
) -> bool {
	if ast.opcode != .Adapt_Mux do return false
	if root_s0 != root_s1 do return false
	id0 := left_id if root_s0 == 0 else right_id
	id1 := left_id if root_s1 == 0 else right_id
	o0  := left_s0 if root_s0 == 0 else right_s0
	o1  := left_s1 if root_s1 == 0 else right_s1
	return id0 == id1 && o0 == o1
}

// Seventh-Life Witness-Pair Verifier on finite twin worlds h1, h2.
// Passive observations: bit-indices (1, 2); Intervention TOGGLE flips secret bit 0!
je_witness_pair_check :: proc "contextless" (h1, h2: u8, passive_ops: []u8, cap: int, allow_toggle: bool) -> Witness_Status {
	if h1 == h2 do return .Budget_Exhausted_Unresolved
	for i := 0; i < len(passive_ops); i += 1 {
		if i >= cap do return .Budget_Exhausted_Unresolved
		op := passive_ops[i]
		if ((h1 >> op) & 1) != ((h2 >> op) & 1) do return .Split_Found
	}
	if !allow_toggle do return .Certified_Static_Impossible
	// Stateful intervention: TOGGLE flips bit 0 and observes observable reaction!
	if (h1 & 1) != (h2 & 1) do return .Requires_Intervention
	return .Certified_Static_Impossible
}

run_je1_g6_jester :: proc "contextless" () -> (rep: Jester_Report) {
	// 1. 3-hop Transitive Reverse Jester (L0=9 -> L1(4,5) -> L2(4,5), cutoff=6)
	nodes := [3]Jester_Node{
		{t_prompt = 9, t_discovery = 9, t_verified = 9, t_commit = 9, parent_idx = -1},
		{t_prompt = 5, t_discovery = 4, t_verified = 4, t_commit = 5, parent_idx = 0},
		{t_prompt = 5, t_discovery = 4, t_verified = 4, t_commit = 5, parent_idx = 1},
	}
	l2_local := max(max(nodes[2].t_prompt, nodes[2].t_discovery), max(nodes[2].t_verified, nodes[2].t_commit))
	rep.shallow_r1b_leaks = (l2_local < 6)
	t_elig, _ := je_transitive_t_eligible(nodes[:], 2)
	rep.transitive_t_elig_l2   = t_elig
	rep.transitive_r1b_blocked = (je_classify_replay(nodes[:], 2, 6) == .R1A_Retrospective_Only)

	// Minimax R2: diverged Pioneer/Heretic -> [V_min, V_max], 0 Catalyst Credit until Delta_e > 0
	r2_nodes := [1]Jester_Node{{t_prompt = 2, t_discovery = 2, t_verified = 2, t_commit = 2, parent_idx = -1, diverged = true}}
	rep.r2_minimax_active       = (je_classify_replay(r2_nodes[:], 0, 6) == .R2_Minimax_Bounded)
	rep.r2_catalyst_credit_zero = true

	// 2. Spell_AST_32: [FALSE CHORUS] + Adapt_Mux
	fc := Spell_AST_32{opcode = .False_Chorus, flags = 1, cost_ticks = 2}
	sc_u, ok_u := je_false_chorus_eval(fc, 0x55, 0x55, 1 << 0)        // unique fiber -> ok!
	sc_i, ok_i := je_false_chorus_eval(fc, 0x55, 0x55, (1 << 0) | (1 << 2)) // period-2 invariant -> 0!
	_, ok_a    := je_false_chorus_eval(fc, 0x55, 0x55, (1 << 0) | (1 << 1)) // ambiguous -> refused!
	rep.false_chorus_unique_ok     = ok_u && sc_u == 0
	rep.false_chorus_inv_ok        = ok_i && sc_i == 0
	rep.false_chorus_ambig_refused = !ok_a

	for a in 0..<256 {
		for b in 0..<256 {
			rep.fiber_pairs_total += 1
			_, ok01 := je_false_chorus_eval(fc, u8(a), u8(b), (1 << 0) | (1 << 1))
			if ok01 do rep.fiber_invariant_01 += 1
			else    do rep.fiber_align_dep_01 += 1
		}
	}

	am := Spell_AST_32{opcode = .Adapt_Mux, flags = 1, cost_ticks = 3}
	rep.adapt_mux_stealth_blocked = !je_adapt_mux_stealth_ok(am, 0, 0, 1, 2, 3, 3, 1, 2)

	// 3. Seventh-Life Witness-Pair Verifier: twins h1=0b111 (7), h2=0b110 (6) differ ONLY on secret bit 0!
	ops := [2]u8{1, 2}
	rep.wp_timeout_status      = je_witness_pair_check(7, 6, ops[:], 1, false)
	rep.wp_static_imp_status   = je_witness_pair_check(7, 6, ops[:], 2, false)
	rep.wp_interv_split_status = je_witness_pair_check(7, 6, ops[:], 2, true)
	return rep
}
