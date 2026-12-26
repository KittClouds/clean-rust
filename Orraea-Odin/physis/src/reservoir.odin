package physis

// ============================================================================
// PHYSIS a001 · Reversible Reservoir Emission, Absorption & Closed Lattice
// Zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// Classical exact bijective cellular and ring-buffer computation only.
// ============================================================================

// Exact 16-entry Margolus BBM & HPP 2x2 reversible block rules (self-involutions).
BBM_LUT := [16]u8{0, 8, 4, 3, 2, 5, 9, 7, 1, 6, 10, 11, 12, 13, 14, 15}
HPP_LUT := [16]u8{0, 8, 4, 12, 2, 10, 9, 14, 1, 6, 5, 13, 3, 11, 7, 15}

// Bijective conditional exchange (exact involution).
reversible_swap_u8 :: #force_inline proc "contextless" (reservoir_slot, env_slot, enable_bit: u8) -> (u8, u8) {
	if enable_bit != 0 {
		return env_slot, reservoir_slot
	}
	return reservoir_slot, env_slot
}

// Bounded power-of-2 ring-buffer emitter (Source Reservoir -> Env Port).
// Swaps res_ring[head] <-> env_port and advances head = (head + 1) & mask.
// Zero silent particle loss: colliding occupied env_port is captured into res_ring[head].
emissaria_step_reversible :: proc "contextless" (
	res_ring: []u8,
	head: int,
	mask: int,
	env_port: u8,
	fire_gate: u8,
) -> (new_head: int, new_env: u8, status: Physis_Status, backpressure_pkt: u8) {
	if fire_gate == 0 {
		return head, env_port, .OK_REVERSIBLE, 0
	}
	src_pkt := res_ring[head]
	res_ring[head] = env_port
	new_head = (head + 1) & mask
	if src_pkt == 0 && env_port == 0 {
		return new_head, 0, .EMPTY_RESERVOIR, 0
	}
	if env_port != 0 {
		return new_head, src_pkt, .BACKPRESSURE_OCCUPIED, env_port
	}
	return new_head, src_pkt, .OK_REVERSIBLE, 0
}

// Exact algebraic inverse of emissaria_step_reversible.
emissaria_unstep_reversible :: proc "contextless" (
	res_ring: []u8,
	head: int,
	mask: int,
	env_port: u8,
	fire_gate: u8,
) -> (prev_head: int, prev_env: u8) {
	if fire_gate == 0 {
		return head, env_port
	}
	prev_head = (head - 1) & mask
	prev_env = res_ring[prev_head]
	res_ring[prev_head] = env_port
	return prev_head, prev_env
}

// Bounded reversible absorber + reversible CNOT observer bit-tape.
// Symmetric payload-selectivity predicate ensures exact involution.
absorptia_step_reversible :: proc "contextless" (
	sink_ring: []u8,
	tail: int,
	mask: int,
	env_port: u8,
	capture_gate: u8,
	obs_tape: []u8,
	obs_pos: int,
	selective_mask: u8,
) -> (new_tail: int, new_env: u8, new_obs_pos: int, status: Physis_Status) {
	if capture_gate == 0 {
		return tail, env_port, obs_pos, .TRANSPARENT_PASS
	}
	sink_slot := sink_ring[tail]
	if selective_mask != 0 {
		e_ok := (env_port == 0) || ((env_port & selective_mask) != 0)
		s_ok := (sink_slot == 0) || ((sink_slot & selective_mask) != 0)
		if !(e_ok && s_ok) {
			return (tail + 1) & mask, env_port, (obs_pos + 1) & mask, .TRANSPARENT_PASS
		}
	}
	sink_ring[tail] = env_port
	new_env = sink_slot
	if env_port != 0 {
		obs_tape[obs_pos] ~= 1
	}
	new_tail = (tail + 1) & mask
	new_obs_pos = (obs_pos + 1) & mask
	if sink_slot != 0 {
		return new_tail, new_env, new_obs_pos, .FULL_SINK
	}
	return new_tail, new_env, new_obs_pos, .OK_REVERSIBLE
}

// Exact algebraic inverse of absorptia_step_reversible:
// uncomputes the CNOT tape bit BEFORE un-swapping sink_ring <-> env_port.
absorptia_unstep_reversible :: proc "contextless" (
	sink_ring: []u8,
	tail: int,
	mask: int,
	env_port: u8,
	capture_gate: u8,
	obs_tape: []u8,
	obs_pos: int,
	selective_mask: u8,
) -> (prev_tail: int, prev_env: u8, prev_obs_pos: int) {
	if capture_gate == 0 {
		return tail, env_port, obs_pos
	}
	prev_tail = (tail - 1) & mask
	prev_obs_pos = (obs_pos - 1) & mask
	sink_slot := sink_ring[prev_tail]
	if selective_mask != 0 {
		e_ok := (env_port == 0) || ((env_port & selective_mask) != 0)
		s_ok := (sink_slot == 0) || ((sink_slot & selective_mask) != 0)
		if !(e_ok && s_ok) {
			return prev_tail, env_port, prev_obs_pos
		}
	}
	if sink_slot != 0 {
		obs_tape[prev_obs_pos] ~= 1
	}
	sink_ring[prev_tail] = env_port
	return prev_tail, sink_slot, prev_obs_pos
}

// Explicitly non-invertible destructive detector with refractory dead-time
// and saturating counter. Never labeled reversible.
absorptia_detect_destructive :: proc "contextless" (
	env_port: u8,
	refractory_rem: int,
	refractory_len: int,
	count: int,
	count_cap: int,
) -> (new_env: u8, new_ref_rem: int, new_count: int, fired_bit: u8, status: Physis_Status) {
	if refractory_rem > 0 {
		return env_port, refractory_rem - 1, count, 0, .REFRACTORY_BLOCKED
	}
	if env_port == 0 {
		return 0, 0, count, 0, .OK_IRREVERSIBLE
	}
	new_count = count + 1 if count < count_cap else count_cap
	return 0, refractory_len, new_count, 1, .OK_IRREVERSIBLE
}

// Exact reversible 8x8 periodic Margolus block step (64 cells, 0 or 1).
margolus_8x8_step :: proc "contextless" (grid: ^[64]u8, phase: int, rule_lut: ^[16]u8, out: ^[64]u8) {
	out^ = {}
	sh := phase & 1
	for br in 0..<4 {
		r0 := ((br << 1) + sh) & 7
		r1 := (r0 + 1) & 7
		for bc in 0..<4 {
			c0 := ((bc << 1) + sh) & 7
			c1 := (c0 + 1) & 7
			i0 := (r0 << 3) | c0
			i1 := (r0 << 3) | c1
			i2 := (r1 << 3) | c0
			i3 := (r1 << 3) | c1
			nib := grid[i0] | (grid[i1] << 1) | (grid[i2] << 2) | (grid[i3] << 3)
			nn := rule_lut[nib]
			out[i0] = nn & 1
			out[i1] = (nn >> 1) & 1
			out[i2] = (nn >> 2) & 1
			out[i3] = (nn >> 3) & 1
		}
	}
}

// Exact reversible 16x16 periodic Margolus block step (256 cells) for causal cone checks.
margolus_16x16_step :: proc "contextless" (grid: ^[256]u8, phase: int, rule_lut: ^[16]u8, out: ^[256]u8) {
	out^ = {}
	sh := phase & 1
	for br in 0..<8 {
		r0 := ((br << 1) + sh) & 15
		r1 := (r0 + 1) & 15
		for bc in 0..<8 {
			c0 := ((bc << 1) + sh) & 15
			c1 := (c0 + 1) & 15
			i0 := (r0 << 4) | c0
			i1 := (r0 << 4) | c1
			i2 := (r1 << 4) | c0
			i3 := (r1 << 4) | c1
			nib := grid[i0] | (grid[i1] << 1) | (grid[i2] << 2) | (grid[i3] << 3)
			nn := rule_lut[nib]
			out[i0] = nn & 1
			out[i1] = (nn >> 1) & 1
			out[i2] = (nn >> 2) & 1
			out[i3] = (nn >> 3) & 1
		}
	}
}

// Emit exact 2-particle OCTAVA Bell pair (sde = 1).
//   0: |Phi+> = (|00> + |11>) / sqrt(2)
//   1: |Phi-> = (|00> - |11>) / sqrt(2)
//   2: |Psi+> = (|01> + |10>) / sqrt(2)
//   3: |Psi-> = (|01> - |10>) / sqrt(2)
emit_octava_bell_pair :: proc "contextless" (pair_type: int, out: ^[4]Octava) -> i32 {
	out^ = {}
	switch pair_type {
	case 0:
		out[0] = OCT_ONE; out[3] = OCT_ONE
	case 1:
		out[0] = OCT_ONE; out[3] = OCT_NEG
	case 2:
		out[1] = OCT_ONE; out[2] = OCT_ONE
	case:
		out[1] = OCT_ONE; out[2] = OCT_NEG
	}
	return 1
}

Closed_Loop_Result :: struct {
	init_mass:               int,
	mass_violations:         int,
	absorbed_into_sink:      int,
	obs_tape_clicks:         int,
	backpressure_events:     int,
	complete_system_rev_ok:  bool,
	erased_sink_lost_mass:   int,
}

// Run 32-tick closed Source -> 8x8 Margolus Lattice -> Sink + CNOT Observer Tape loop.
run_closed_lattice_loop :: proc "contextless" (rule_lut: ^[16]u8) -> (res: Closed_Loop_Result) {
	C :: 16
	MASK :: C - 1
	T_HOR :: 32

	src0: [C]u8
	for i in 0..<6 { src0[i] = 1 }
	sink0: [C]u8
	obs0: [C]u8
	grid0: [64]u8
	grid0[9] = 1; grid0[18] = 1; grid0[27] = 1; grid0[36] = 1

	sum_slice :: proc "contextless" (a: []u8) -> int {
		s := 0
		for v in a { s += int(v) }
		return s
	}

	res.init_mass = sum_slice(src0[:]) + sum_slice(grid0[:]) + sum_slice(sink0[:])
	src := src0
	sink := sink0
	obs := obs0
	grid := grid0
	tmp: [64]u8
	head, tail, obs_p := 0, 0, 0

	for t in 0..<T_HOR {
		fire: u8 = 1 if (t & 1) == 0 else 0
		bp: u8
		head, grid[0], _, bp = emissaria_step_reversible(src[:], head, MASK, grid[0], fire)
		if bp != 0 { res.backpressure_events += 1 }
		margolus_8x8_step(&grid, t & 1, rule_lut, &tmp)
		grid = tmp
		tail, grid[63], obs_p, _ = absorptia_step_reversible(sink[:], tail, MASK, grid[63], 1, obs[:], obs_p, 0)
		cm := sum_slice(src[:]) + sum_slice(grid[:]) + sum_slice(sink[:])
		if cm != res.init_mass { res.mass_violations += 1 }
	}

	f_src := src
	f_sink := sink
	f_obs := obs
	f_grid := grid
	f_head, f_tail, f_obsp := head, tail, obs_p
	res.absorbed_into_sink = sum_slice(f_sink[:])
	res.obs_tape_clicks = sum_slice(f_obs[:])

	// Complete-system reversal (Source + Env + Sink + CNOT Observer Tape)
	for t := T_HOR - 1; t >= 0; t -= 1 {
		tail, grid[63], obs_p = absorptia_unstep_reversible(sink[:], tail, MASK, grid[63], 1, obs[:], obs_p, 0)
		margolus_8x8_step(&grid, t & 1, rule_lut, &tmp)
		grid = tmp
		fire: u8 = 1 if (t & 1) == 0 else 0
		head, grid[0] = emissaria_unstep_reversible(src[:], head, MASK, grid[0], fire)
	}
	res.complete_system_rev_ok = (src == src0 && sink == sink0 && obs == obs0 && grid == grid0 && head == 0 && tail == 0 && obs_p == 0)

	// Erased-sink reversal (simulates irreversible deletion inside reversal boundary)
	s_src := f_src
	s_sink: [C]u8
	s_obs := f_obs
	s_grid := f_grid
	sh, st, so := f_head, f_tail, f_obsp
	for t := T_HOR - 1; t >= 0; t -= 1 {
		st, s_grid[63], so = absorptia_unstep_reversible(s_sink[:], st, MASK, s_grid[63], 1, s_obs[:], so, 0)
		margolus_8x8_step(&s_grid, t & 1, rule_lut, &tmp)
		s_grid = tmp
		fire: u8 = 1 if (t & 1) == 0 else 0
		sh, s_grid[0] = emissaria_unstep_reversible(s_src[:], sh, MASK, s_grid[0], fire)
	}
	res.erased_sink_lost_mass = res.init_mass - (sum_slice(s_src[:]) + sum_slice(s_grid[:]) + sum_slice(s_sink[:]))
	return res
}
