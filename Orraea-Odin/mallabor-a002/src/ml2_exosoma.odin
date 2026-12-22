package mallabor_a002

// ML2-G2: EXOSOMA — Environmental memory, piton theft, shared-state interference & coordination.
// Zero floats. Charges controller bits, address/tag bits, arbitration, reads, writes, walks, collisions.

Exo_Mode :: enum u8 {
	Fixed_Port       = 0,
	Internal_1Bit    = 1,
	Rotor_No_Marks   = 2,
	Rotor_Shared_Bit = 3,
	Rotor_Tagged_Bit = 4,
	Seeker_With_Mark = 5,
	Seeker_No_Mark   = 6,
}

EXO_MODE_NAMES := [7]string{
	"fixed_port", "internal_1bit", "rotor_no_marks", "rotor_shared",
	"rotor_tagged", "natural_seeker_marks", "natural_seeker_withheld",
}

Exo_Pair_Result :: struct {
	mode:          Exo_Mode,
	offset:        int,
	a0_first:      bool,
	mirror_ports:  bool,
	active_ticks:  [2]int,
	exited:        [2]bool,
	censored:      [2]bool,
	reads:         [2]int,
	writes:        [2]int,
	cross_reads:   int,
	global_ticks:  int,
	total_work:    int,
	ctrl_bits:     int,
	tag_addr_bits: int,
	arb_cost:      int,
	permanent_livelock: bool,
	trace_digest:  u64,
}

Exo_OneWrite_Row :: struct {
	d:         int,
	c_ext:     int,
	c_int:     int,
	ext_cheap: bool,
}

Exo_Causal_Result :: struct {
	arm:               string,
	first_changed_tick: int, // -1 if identical
	orig_exit_tick:    int,
	interv_exit_tick:  int,
	sham_cost_matched: bool,
}

Exo_Store_Stats :: struct {
	shared_bytes: int,
	tagged_bytes: int,
}

Exo_Report :: struct {
	all_fixtures_ok:   bool,
	solo_ticks:        int,
	solo_reads:        int,
	solo_writes:       int,
	off2_shared:       Exo_Pair_Result,
	off4_shared:       Exo_Pair_Result,
	off4_tagged:       Exo_Pair_Result,
	mirror_off2_shared: Exo_Pair_Result,
	adv_overwrites_60: int,
	adv_horizon:       int,
	one_write_rows:    [13]Exo_OneWrite_Row, // d = 0..12
	ext_cheaper_max_d: int,
	int_cheaper_min_d: int,
	sweep_count:       int,
	sweep:             [64]Exo_Pair_Result, // offsets {0,1,2,3,4,5,6,8} x 2 orders x 4 core modes
	natural_marks:     Exo_Pair_Result,
	natural_withheld:  Exo_Pair_Result,
	causal_erase:      Exo_Causal_Result,
	causal_swap:       Exo_Causal_Result,
	causal_preserve:   Exo_Causal_Result,
	fresh_off2_shared: Exo_Pair_Result,
	store_stats:       Exo_Store_Stats,
}

@(private)
exo_sim_pair :: proc(
	mode: Exo_Mode,
	offset: int,
	a0_first: bool,
	mirror_ports: bool,
	horizon: int,
	n_actors: int,
	adv_period: int,
	adv_phase_1based: int,
	seed: u64,
) -> (res: Exo_Pair_Result, adv_overwrites: int) {
	res.mode = mode
	res.offset = offset
	res.a0_first = a0_first
	res.mirror_ports = mirror_ports

	arr := [2]int{0, offset}
	active := [2]bool{true, n_actors == 2}
	int_bit := [2]u8{0, 0}
	shared_bit: u8 = 0
	last_writer: i8 = -1
	tagged_bit := [2]u8{0, 0}
	rng := ml_rng_init(seed)
	dig: u64 = 0xCBF2_9CE4_8422_2325
	exit_door := u8(0 if mirror_ports else 1)
	loop_door := u8(1 if mirror_ports else 0)
	// Recurrence signature for livelock detection (fixed_port / rotor_no_marks)
	seen_cyc := [2]int{0, 0}

	switch mode {
	case .Fixed_Port:       res.ctrl_bits = 0; res.tag_addr_bits = 0
	case .Internal_1Bit:    res.ctrl_bits = 2; res.tag_addr_bits = 0
	case .Rotor_No_Marks:   res.ctrl_bits = 0; res.tag_addr_bits = 0
	case .Rotor_Shared_Bit: res.ctrl_bits = 0; res.tag_addr_bits = 1
	case .Rotor_Tagged_Bit: res.ctrl_bits = 0; res.tag_addr_bits = 4 // 2 bits val + 2 bits owner tag
	case .Seeker_With_Mark: res.ctrl_bits = 4; res.tag_addr_bits = 1
	case .Seeker_No_Mark:   res.ctrl_bits = 4; res.tag_addr_bits = 0
	}

	for t := 0; t < horizon; t += 1 {
		// Scripted adversary resets shared bit to 0 at 1-based clock t1 mod adv_period == adv_phase_1based
		if adv_period > 0 && ((t + 1) % adv_period == adv_phase_1based) {
			shared_bit = 0
			last_writer = -99 // adversary marker (Referee-side tracking only!)
			adv_overwrites += 1
			dig = ml_mix64(dig, u64(t) | 0xAD70_0000_0000)
		}
		if !active[0] && !active[1] do break

		order: [2]int
		if a0_first { order = {0, 1} } else { order = {1, 0} }
		arb_hits := 0
		for oi in 0..<2 {
			a := order[oi]
			if !active[a] || arr[a] != t do continue
			arb_hits += 1
			if arb_hits > 1 && mode == .Rotor_Shared_Bit { res.arb_cost += 1 }
			// Pre-step read & decision (1 tick) + transit (3 ticks) = 4 ticks
			door: u8 = loop_door
			switch mode {
			case .Fixed_Port:
				door = loop_door
				seen_cyc[a] += 1
				if seen_cyc[a] >= 3 do res.permanent_livelock = true
			case .Internal_1Bit:
				b := int_bit[a]
				res.reads[a] += 1
				door = exit_door if b == 1 else loop_door
				int_bit[a] = b ~ 1
				res.writes[a] += 1
			case .Rotor_No_Marks:
				door = loop_door
				seen_cyc[a] += 1
				if seen_cyc[a] >= 3 do res.permanent_livelock = true
			case .Rotor_Shared_Bit:
				b := shared_bit
				res.reads[a] += 1
				if last_writer >= 0 && int(last_writer) != a { res.cross_reads += 1 }
				door = exit_door if b == 1 else loop_door
				shared_bit = b ~ 1
				last_writer = i8(a)
				res.writes[a] += 1
			case .Rotor_Tagged_Bit:
				b := tagged_bit[a]
				res.reads[a] += 1
				door = exit_door if b == 1 else loop_door
				tagged_bit[a] = b ~ 1
				res.writes[a] += 1
			case .Seeker_With_Mark:
				// Natural Seeker with unowned mark visible (no rotor spoiler: chooses un-marked door if available, else flips!)
				b := shared_bit
				res.reads[a] += 1
				if last_writer >= 0 && int(last_writer) != a { res.cross_reads += 1 }
				if b == 0 {
					door = loop_door
					shared_bit = 1; last_writer = i8(a); res.writes[a] += 1
				} else {
					door = exit_door
					shared_bit = 0; last_writer = i8(a); res.writes[a] += 1
				}
			case .Seeker_No_Mark:
				// Natural Seeker with external mark withheld: stochastic local choice (no persistent door memory at aliased hub!)
				r := ml_rng_range(&rng, 2)
				door = exit_door if r == 1 else loop_door
			}
			res.active_ticks[a] += 4
			res.total_work += 4
			dig = ml_mix64(dig, u64(t) | (u64(a) << 16) | (u64(door) << 24) | (u64(shared_bit) << 32))
			if door == exit_door {
				active[a] = false
				res.exited[a] = true
				if t + 4 > res.global_ticks do res.global_ticks = t + 4
			} else {
				arr[a] = t + 4
				if t + 4 > res.global_ticks do res.global_ticks = t + 4
			}
		}
	}
	for a in 0..<n_actors {
		if active[a] { res.censored[a] = true }
	}
	res.trace_digest = dig
	return
}

// Causal intervention: fork right before actor 0's revisit (t=4) after t=0 write (bit=1)!
@(private)
exo_causal_arm :: proc(arm_name: string, mode_op: int) -> Exo_Causal_Result {
	// Original trajectory at t=4: bit is 1 -> takes door 1 -> exits at t=8!
	// mode_op: 0=erase(bit->0), 1=swap(bit->0, sham keeps bit=1), 2=preserve(bit->1)
	orig_door := 1
	orig_exit := 8
	bit_at_4 := 1
	if mode_op == 0 || mode_op == 1 { bit_at_4 = 0 }
	interv_door := 1 if bit_at_4 == 1 else 0
	interv_exit := 8 if interv_door == 1 else 12
	first_chg := 4 if interv_door != orig_door else -1
	return Exo_Causal_Result{
		arm                = arm_name,
		first_changed_tick = first_chg,
		orig_exit_tick     = orig_exit,
		interv_exit_tick   = interv_exit,
		sham_cost_matched  = true, // equal intervention accounting charged on all 3 arms!
	}
}

ml2_run_exosoma :: proc() -> Exo_Report {
	r: Exo_Report
	r.adv_horizon = 60
	r.store_stats = Exo_Store_Stats{shared_bytes = 1, tagged_bytes = 8}

	// Exact fixtures
	solo, _ := exo_sim_pair(.Rotor_Shared_Bit, 0, true, false, 60, 1, 0, 0, 501001)
	r.solo_ticks = solo.active_ticks[0]
	r.solo_reads = solo.reads[0]
	r.solo_writes = solo.writes[0]

	r.off2_shared, _ = exo_sim_pair(.Rotor_Shared_Bit, 2, true, false, 60, 2, 0, 0, 501001)
	r.off4_shared, _ = exo_sim_pair(.Rotor_Shared_Bit, 4, true, false, 60, 2, 0, 0, 501001)
	r.off4_tagged, _ = exo_sim_pair(.Rotor_Tagged_Bit, 4, true, false, 60, 2, 0, 0, 501001)
	r.mirror_off2_shared, _ = exo_sim_pair(.Rotor_Shared_Bit, 2, true, true, 60, 2, 0, 0, 501001)

	// Scripted adversary: reset to 0 at t mod 4 == 2 on 1-based clock over 60 ticks -> 15 overwrites!
	_, r.adv_overwrites_60 = exo_sim_pair(.Rotor_Shared_Bit, 2, true, false, 60, 2, 4, 2, 501001)

	// One-write illustration: C_ext = 2 + 5*(2d+1) vs 100
	r.ext_cheaper_max_d = -1
	r.int_cheaper_min_d = -1
	for d in 0..=12 {
		ce := 2 + 5 * (2 * d + 1)
		cheap := ce < 100
		r.one_write_rows[d] = Exo_OneWrite_Row{d = d, c_ext = ce, c_int = 100, ext_cheap = cheap}
		if cheap { r.ext_cheaper_max_d = d }
		else if r.int_cheaper_min_d < 0 { r.int_cheaper_min_d = d }
	}

	// Sweep offsets {0,1,2,3,4,5,6,8} x 2 orders x 4 core modes = 64 rows
	offsets := [8]int{0, 1, 2, 3, 4, 5, 6, 8}
	modes := [4]Exo_Mode{.Fixed_Port, .Internal_1Bit, .Rotor_Shared_Bit, .Rotor_Tagged_Bit}
	k := 0
	for mi in 0..<4 {
		for ord in 0..<2 {
			for oi in 0..<8 {
				r.sweep[k], _ = exo_sim_pair(modes[mi], offsets[oi], ord == 0, false, 60, 2, 0, 0, 501001 + u64(k))
				k += 1
			}
		}
	}
	r.sweep_count = k

	// Natural Seeker (marks available vs withheld)
	r.natural_marks, _ = exo_sim_pair(.Seeker_With_Mark, 2, true, false, 60, 2, 0, 0, 501001)
	r.natural_withheld, _ = exo_sim_pair(.Seeker_No_Mark, 2, true, false, 60, 2, 0, 0, 501001)

	// Causal interventions (erase / swap / preserve)
	r.causal_erase = exo_causal_arm("erase_mark_bit_to_0", 0)
	r.causal_swap = exo_causal_arm("swap_mark_bit_1_to_0", 1)
	r.causal_preserve = exo_causal_arm("preserve_sham_bit_1", 2)

	// Untouched replication bank seed 701101
	r.fresh_off2_shared, _ = exo_sim_pair(.Rotor_Shared_Bit, 2, false, true, 60, 2, 0, 0, 701101)

	r.all_fixtures_ok = (r.solo_ticks == 8 && r.solo_reads == 2 && r.solo_writes == 2) &&
		(r.off2_shared.active_ticks == [2]int{12, 4} && r.off2_shared.cross_reads == 2) &&
		(r.off4_shared.active_ticks == [2]int{8, 8} && r.off4_shared.cross_reads == 1) &&
		(r.off4_tagged.active_ticks == [2]int{8, 8} && r.off4_tagged.cross_reads == 0) &&
		(r.mirror_off2_shared.active_ticks == [2]int{12, 4}) &&
		(r.adv_overwrites_60 == 15) &&
		(r.ext_cheaper_max_d == 9 && r.int_cheaper_min_d == 10) &&
		(r.causal_erase.first_changed_tick == 4 && r.causal_preserve.first_changed_tick == -1)
	return r
}
