package syzygy

// ── Deliverable B · D-CTM Execution & 2-Tick Progress-Monotone Halting (SYZ1-G3)

Halt_Reason :: enum u8 {
	Settled                  = 0,
	Ring_Cycle               = 1,
	Thought_Stall_No_Progress = 2,
	Budget_Exhausted         = 3,
}

Thought_Dyn :: enum u8 {
	Period_2_Osc    = 0,
	Period_11_Cycle = 1,
	Runaway_Counter = 2,
	Solver_4_Tick   = 3,
	Solver_1_Plateau = 4, // 12 -> 12 -> 6 -> 0 (must NOT false-halt!)
}

run_thought_loop :: proc "contextless" (
	dyn:               Thought_Dyn,
	max_ticks:         int,
	use_progress_halt: bool,
	ring:              ^[8]u64,
) -> (ticks: int, reason: Halt_Reason) {
	ring^ = {}
	ring_len := 0
	ring_pos := 0
	state: u64 = 0
	has_prev := false
	prev_ec2: u64 = 0
	prev_set: i64 = -1
	stall_streak := 0

	for tau := 1; tau <= max_ticks; tau += 1 {
		d_hash: u64
		ec2: u64
		settled: i64
		switch dyn {
		case .Period_2_Osc:
			state = (state + 1) % 2
			d_hash = state + 1
			ec2 = 10; settled = 4
		case .Period_11_Cycle:
			state = (state + 1) % 11
			d_hash = state + 1
			ec2 = 10; settled = 4
		case .Runaway_Counter:
			state += 1
			d_hash = state
			ec2 = 10; settled = 4
		case .Solver_4_Tick:
			tbl := [4]u64{12, 6, 2, 0}
			idx := int(state) if state < 4 else 3
			ec2 = tbl[idx]
			state += 1
			d_hash = state
			settled = i64(state) if state < 4 else 4
		case .Solver_1_Plateau:
			tbl := [4]u64{12, 12, 6, 0}
			idx := int(state) if state < 4 else 3
			ec2 = tbl[idx]
			state += 1
			d_hash = state
			settled = 1 if state <= 2 else i64(state)
		}

		if ec2 == 0 do return tau, .Settled
		for i in 0..<ring_len {
			if ring[i] == d_hash do return tau, .Ring_Cycle
		}
		ring[ring_pos] = d_hash
		ring_pos = (ring_pos + 1) & 7
		if ring_len < 8 do ring_len += 1

		if use_progress_halt {
			progressed := (has_prev && ec2 < prev_ec2) || (settled > prev_set)
			if has_prev && !progressed {
				stall_streak += 1
				if stall_streak >= 2 do return tau, .Thought_Stall_No_Progress
			} else {
				stall_streak = 0
			}
			prev_ec2 = ec2
			prev_set = settled
			has_prev = true
		}
	}
	return max_ticks, .Budget_Exhausted
}

DCTM_Report :: struct {
	p2_prog_ticks:        int,
	p2_prog_reason:       Halt_Reason,
	p11_ring_ticks:       int,
	p11_ring_reason:      Halt_Reason,
	p11_prog_ticks:       int,
	p11_prog_reason:      Halt_Reason,
	ctr_ring_ticks:       int,
	ctr_ring_reason:      Halt_Reason,
	ctr_prog_ticks:       int,
	ctr_prog_reason:      Halt_Reason,
	solver_prog_ticks:    int,
	solver_prog_reason:   Halt_Reason,
	plateau_prog_ticks:   int,
	plateau_prog_reason:  Halt_Reason,
}

run_syz1_g3_dctm :: proc() -> (rep: DCTM_Report) {
	ring: [8]u64
	rep.p2_prog_ticks, rep.p2_prog_reason           = run_thought_loop(.Period_2_Osc, 6, true, &ring)
	rep.p11_ring_ticks, rep.p11_ring_reason         = run_thought_loop(.Period_11_Cycle, 6, false, &ring)
	rep.p11_prog_ticks, rep.p11_prog_reason         = run_thought_loop(.Period_11_Cycle, 6, true, &ring)
	rep.ctr_ring_ticks, rep.ctr_ring_reason         = run_thought_loop(.Runaway_Counter, 6, false, &ring)
	rep.ctr_prog_ticks, rep.ctr_prog_reason         = run_thought_loop(.Runaway_Counter, 6, true, &ring)
	rep.solver_prog_ticks, rep.solver_prog_reason   = run_thought_loop(.Solver_4_Tick, 6, true, &ring)
	rep.plateau_prog_ticks, rep.plateau_prog_reason = run_thought_loop(.Solver_1_Plateau, 6, true, &ring)
	return rep
}
