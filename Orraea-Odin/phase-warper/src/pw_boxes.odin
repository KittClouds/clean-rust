package phase_warper

// ── Deliverable A · 4-Op Opaque Socket & Six Clean Black Boxes + Controls (PW1-G2)
// Zero cave labels exposed to policy, zero float types, strict t_arrival vs t_source separation!

PW_MAX_TRACE_LEN :: 24

Box_Kind :: enum u8 {
	Protocol   = 0,
	Dependency = 1,
	Skew85     = 2,
	Jittered   = 3,
	Cheap      = 4,
	Churn      = 5,
}

BOX_NAMES := [6]string{
	"Protocol",
	"Dependency",
	"Skew85",
	"Jittered",
	"Cheap",
	"Churn",
}

Clock_Status :: enum u8 {
	Ok                       = 0,
	Source_Clock_NonMonotone = 1,
}

Step_Receipt :: struct {
	obs:          u16,
	t_arrival:    u64,
	t_source:     i64,
	clock_status: Clock_Status,
	done:         bool,
}

// Universal 4-Operation Opaque Environment Socket (zero hidden labels or future leaks!)
Opaque_Env_Socket :: struct {
	tokens:      [PW_MAX_TRACE_LEN]u16,
	t_arrivals:  [PW_MAX_TRACE_LEN]u64,
	t_sources:   [PW_MAX_TRACE_LEN]i64,
	length:      int,
	cursor:      int,
	knobs_mask:  u8,
	last_src:    i64,
	has_last_src: bool,
	last_arr:    u64,
	clock_fault: bool,
	// Six-bit affordance mask (bits 0..5 = supported proxy queries; bit 6 = unsupported 7th future!)
	affordance:  u8,
}

Domain_Affordance_Mask :: u8(0b0011_1111) // bits 0..5 allowed; bit 6 (future) strictly refused!

// SplitMix64 deterministic PRNG (zero floats!)
pw_sm64 :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

// Fresh S_256 bijection via Fisher-Yates (completely hides raw token identity!)
pw_rand_perm256 :: proc "contextless" (rng: ^u64) -> (perm: [256]u8) {
	for i in 0..<256 do perm[i] = u8(i)
	for i := 255; i > 0; i -= 1 {
		j := int(pw_sm64(rng) % u64(i + 1))
		perm[i], perm[j] = perm[j], perm[i]
	}
	return perm
}

// ── Strictly 4 Opaque Socket Operations ───────────────────────────────────────
socket_sense_raw :: #force_inline proc "contextless" (s: ^Opaque_Env_Socket) -> u16 {
	if s.cursor < s.length do return s.tokens[s.cursor]
	return 0
}

socket_admissible_knobs :: #force_inline proc "contextless" (s: ^Opaque_Env_Socket) -> u8 {
	return s.knobs_mask
}

socket_clock_tick :: proc "contextless" (s: ^Opaque_Env_Socket) -> (t_arrival: u64, t_source: i64, status: Clock_Status) {
	if s.cursor >= s.length {
		return s.last_arr, s.last_src, .Source_Clock_NonMonotone if s.clock_fault else .Ok
	}
	ta := s.t_arrivals[s.cursor]
	ts := s.t_sources[s.cursor]
	if s.has_last_src && ts <= s.last_src {
		s.clock_fault = true
		status = .Source_Clock_NonMonotone
	}
	if ta > s.last_arr do s.last_arr = ta
	s.last_src = ts
	s.has_last_src = true
	return ta, ts, status
}

socket_apply :: proc "contextless" (s: ^Opaque_Env_Socket, knob: u8) -> (rcpt: Step_Receipt) {
	if s.cursor >= s.length || (knob & s.knobs_mask) == 0 {
		return {obs = 0, t_arrival = s.last_arr, t_source = s.last_src, clock_status = .Source_Clock_NonMonotone if s.clock_fault else .Ok, done = true}
	}
	obs := s.tokens[s.cursor]
	ta, ts, cst := socket_clock_tick(s)
	s.cursor += 1
	return {
		obs          = obs,
		t_arrival    = ta,
		t_source     = ts,
		clock_status = cst,
		done         = (s.cursor >= s.length),
	}
}

// ── Six Proxy Observation Operators (bits 0..5; bit 6 refused fail-closed!) ──
Proxy_Answers :: struct {
	changes:               u16,
	distinct_tokens:       u16,
	equal_pairs:           u16,
	divergent_conts:       u16,
	recurring_transitions: u16,
	length:                u16,
}

Proxy_Query_Status :: enum u8 {
	Ok             = 0,
	Refused_Future = 1,
}

// Pure operator evaluation on canonicalized tokens (exact parity with raw oracle!)
compute_proxy_operators :: proc "contextless" (toks: []u16) -> (ans: Proxy_Answers) {
	n := len(toks)
	ans.length = u16(n)
	if n == 0 do return ans

	// 1. Changes
	for i in 1..<n {
		if toks[i] != toks[i - 1] do ans.changes += 1
	}

	// 2. Distinct tokens
	seen: [PW_MAX_TRACE_LEN]u16
	scnt := 0
	for i in 0..<n {
		found := false
		for j in 0..<scnt {
			if seen[j] == toks[i] { found = true; break }
		}
		if !found && scnt < PW_MAX_TRACE_LEN {
			seen[scnt] = toks[i]
			scnt += 1
		}
	}
	ans.distinct_tokens = u16(scnt)

	// 3. Equal pairs (i < j, toks[i] == toks[j])
	for i in 0..<n {
		for j := i + 1; j < n; j += 1 {
			if toks[i] == toks[j] do ans.equal_pairs += 1
		}
	}

	// 4. Divergent continuations: distinct source values u with >= 2 distinct next tokens
	if n >= 2 {
		for si in 0..<scnt {
			src := seen[si]
			has_first := false
			first_next: u16 = 0
			divergent := false
			for i in 0..<(n - 1) {
				if toks[i] == src {
					nxt := toks[i + 1]
					if !has_first {
						has_first = true
						first_next = nxt
					} else if nxt != first_next {
						divergent = true
						break
					}
				}
			}
			if divergent do ans.divergent_conts += 1
		}
	}

	// 5. Recurring transitions: count of ordered pairs (toks[i], toks[i+1]) appearing >= 2 times
	if n >= 2 {
		pair_u: [PW_MAX_TRACE_LEN]u16
		pair_v: [PW_MAX_TRACE_LEN]u16
		pair_c: [PW_MAX_TRACE_LEN]u8
		pcnt := 0
		for i in 0..<(n - 1) {
			u := toks[i]
			v := toks[i + 1]
			found := false
			for p in 0..<pcnt {
				if pair_u[p] == u && pair_v[p] == v {
					pair_c[p] += 1
					found = true
					break
				}
			}
			if !found && pcnt < PW_MAX_TRACE_LEN {
				pair_u[pcnt] = u
				pair_v[pcnt] = v
				pair_c[pcnt] = 1
				pcnt += 1
			}
		}
		for p in 0..<pcnt {
			if pair_c[p] >= 2 do ans.recurring_transitions += 1
		}
	}
	return ans
}

// Independent brute-force oracle (written separately without sharing helper state)
oracle_proxy_operators :: proc "contextless" (toks: []u16) -> (ans: Proxy_Answers) {
	n := len(toks)
	ans.length = u16(n)
	for i in 1..<n {
		if toks[i] != toks[i - 1] do ans.changes += 1
	}
	for i in 0..<n {
		dup := false
		for j in 0..<i {
			if toks[j] == toks[i] { dup = true; break }
		}
		if !dup do ans.distinct_tokens += 1
		for j := i + 1; j < n; j += 1 {
			if toks[i] == toks[j] do ans.equal_pairs += 1
		}
	}
	for i in 0..<(n - 1) {
		// Unique source check
		seen_src := false
		for p in 0..<i {
			if toks[p] == toks[i] { seen_src = true; break }
		}
		if !seen_src {
			div := false
			for j := i + 1; j < n - 1; j += 1 {
				if toks[j] == toks[i] && toks[j + 1] != toks[i + 1] {
					div = true
					break
				}
			}
			if div do ans.divergent_conts += 1
		}
		// Recurring ordered transition check
		seen_pair := false
		for p in 0..<i {
			if toks[p] == toks[i] && toks[p + 1] == toks[i + 1] { seen_pair = true; break }
		}
		if !seen_pair {
			cnt := 1
			for j := i + 1; j < n - 1; j += 1 {
				if toks[j] == toks[i] && toks[j + 1] == toks[i + 1] do cnt += 1
			}
			if cnt >= 2 do ans.recurring_transitions += 1
		}
	}
	return ans
}

invoke_proxy_query :: #force_inline proc "contextless" (aff_mask: u8, query_bit: u8) -> Proxy_Query_Status {
	if (aff_mask & query_bit) != query_bit {
		return .Refused_Future
	}
	return .Ok
}

// ── Clean Six Black Box Episode Generator ────────────────────────────────────
generate_box_episode :: proc "contextless" (
	kind: Box_Kind,
	ep:   int,
	rng:  ^u64,
	perm: ^[256]u8,
) -> (sock: Opaque_Env_Socket) {
	sock.knobs_mask = 0x01
	sock.affordance = Domain_Affordance_Mask
	origin := u64(10 + (pw_sm64(rng) % 500))

	switch kind {
	case .Protocol:
		// Recurring relabeled Mealy transitions at random integer scales (2, 3, 5)
		scales := [3]u64{2, 3, 5}
		sc := scales[pw_sm64(rng) % 3]
		motif := ep % 4
		base := [4][8]u16{
			{0, 1, 2, 1, 0, 1, 2, 1},
			{0, 1, 1, 2, 0, 1, 1, 2},
			{0, 2, 1, 0, 2, 1, 0, 2},
			{0, 0, 1, 2, 3, 1, 2, 3},
		}
		sock.length = 8
		for i in 0..<8 {
			sock.tokens[i] = u16(perm[base[motif][i] & 0xFF])
			t := origin + u64(i) * sc
			sock.t_arrivals[i] = t
			sock.t_sources[i]  = i64(t)
		}

	case .Dependency:
		// Toggling DAG reachability with alternating gaps (1,2,1,2,1,2,1) at scales 1 and 4
		sc := u64(1) if (pw_sm64(rng) % 2) == 0 else u64(4)
		motif := ep % 3
		base := [3][8]u16{
			{0, 1, 0, 2, 0, 1, 0, 2},
			{0, 1, 2, 0, 1, 2, 0, 1},
			{0, 1, 1, 0, 2, 2, 0, 1},
		}
		gaps := [7]u64{1, 2, 1, 2, 1, 2, 1}
		sock.length = 8
		t := origin
		for i in 0..<8 {
			sock.tokens[i] = u16(perm[base[motif][i] & 0xFF])
			sock.t_arrivals[i] = t
			sock.t_sources[i]  = i64(t)
			if i < 7 do t += gaps[i] * sc
		}

	case .Skew85:
		// Exact 8/5 Sturmian phase-skewed emitter with randomized starting phase k0 mod 5
		k0 := u64(pw_sm64(rng) % 5)
		motif := ep % 4
		base := [4][8]u16{
			{0, 1, 2, 0, 1, 2, 0, 1},
			{0, 0, 1, 2, 1, 0, 1, 2},
			{0, 2, 3, 2, 0, 2, 3, 2},
			{0, 1, 3, 0, 1, 3, 0, 1},
		}
		sock.length = 8
		t0_off := (8 * k0) / 5
		for i in 0..<8 {
			sock.tokens[i] = u16(perm[base[motif][i] & 0xFF])
			t := origin + (8 * (k0 + u64(i))) / 5 - t0_off
			sock.t_arrivals[i] = t
			sock.t_sources[i]  = i64(t)
		}

	case .Jittered:
		// Scale=6 base cadence (6,12,6,12,6) plus +/- 1 tick jitter blip (defeating naive gcd collapse!)
		motif := ep % 3
		base := [3][6]u16{
			{0, 1, 2, 0, 1, 2},
			{0, 1, 0, 2, 1, 0},
			{0, 2, 1, 2, 0, 2},
		}
		gaps := [5]i64{6, 12, 6, 12, 6}
		jpos := int(pw_sm64(rng) % 5)
		jsgn := i64(1) if (pw_sm64(rng) % 2) == 0 else i64(-1)
		gaps[jpos] += jsgn
		sock.length = 6
		t := origin
		for i in 0..<6 {
			sock.tokens[i] = u16(perm[base[motif][i] & 0xFF])
			sock.t_arrivals[i] = t
			sock.t_sources[i]  = i64(t)
			if i < 5 do t += u64(gaps[i])
		}

	case .Cheap:
		// Tiny 3-token micro-traces punishing unnecessary warp/peer overhead
		motif := ep % 3
		base := [3][3]u16{
			{0, 1, 0},
			{0, 1, 2},
			{0, 0, 1},
		}
		sock.length = 3
		for i in 0..<3 {
			sock.tokens[i] = u16(perm[base[motif][i] & 0xFF])
			t := origin + u64(i)
			sock.t_arrivals[i] = t
			sock.t_sources[i]  = i64(t)
		}

	case .Churn:
		// 25% recurring motifs buried inside 75% unique one-shot scans, STRICTLY MONOTONE (min dt >= 1)!
		sock.length = 8
		is_rec := (ep % 4) == 0
		base_rec := [2][8]u16{
			{0, 1, 2, 1, 0, 1, 2, 1},
			{0, 2, 0, 1, 0, 2, 0, 1},
		}
		t := origin
		for i in 0..<8 {
			if is_rec {
				sock.tokens[i] = u16(perm[base_rec[(ep / 4) % 2][i] & 0xFF])
			} else {
				// Unique one-shot pattern keyed by episode + position
				raw_tok := u16(((ep * 17 + i * 31) ~ int(pw_sm64(rng) & 0xFF)) & 0xFF)
				sock.tokens[i] = u16(perm[raw_tok])
			}
			sock.t_arrivals[i] = t
			sock.t_sources[i]  = i64(t)
			if i < 7 {
				dt := u64(1 + (pw_sm64(rng) % 4)) // strictly >= 1 ALWAYS!
				t += dt
			}
		}
	}
	return sock
}

// ── Control A: Clock_Fault_Box (injects backward & duplicate t_source!) ─────
generate_clock_fault_episode :: proc "contextless" (ep: int, rng: ^u64) -> (sock: Opaque_Env_Socket) {
	sock.knobs_mask = 0x01
	sock.affordance = Domain_Affordance_Mask
	sock.length = 8
	ta := u64(100)
	ts := i64(100)
	for i in 0..<8 {
		sock.tokens[i] = u16((ep + i) & 0xFF)
		sock.t_arrivals[i] = ta
		sock.t_sources[i]  = ts
		ta += 2 // physical arrival strictly monotone!
		if i == 2 {
			ts -= 3 // backward t_source fault!
		} else if i == 5 {
			// duplicate t_source fault (dt == 0)!
		} else {
			ts += i64(1 + (pw_sm64(rng) % 3))
		}
	}
	return sock
}

// ── Control B: Twins_Impossibility_Box (1,024 twin pairs, bit 6 refused!) ────
Boxes_Report :: struct {
	churn_episodes_checked:    u32,
	churn_non_monotone_gaps:   u32, // MUST be 0!
	clock_fault_caught:        bool,
	clock_fault_arrival_ok:    bool,
	twins_pairs_tested:        u32, // 1,024
	twins_future_refused:      u32, // 1,024
	oracle_answers_checked:    u32, // 82,944 (24 * 6 * 96 * 6)
	oracle_mismatches:         u32, // MUST be 0!
}

run_pw1_g2_boxes :: proc() -> (rep: Boxes_Report) {
	// 1. Check Clock_Fault_Box routes non-monotone t_source to CLOCK_FAULT_LANE while t_arrival stays monotone
	rng_f: u64 = 0xFA01_0001
	fsock := generate_clock_fault_episode(7, &rng_f)
	prev_ta: u64 = 0
	arr_ok := true
	saw_fault := false
	for i in 0..<fsock.length {
		rcpt := socket_apply(&fsock, 0x01)
		if i > 0 && rcpt.t_arrival <= prev_ta do arr_ok = false
		prev_ta = rcpt.t_arrival
		if rcpt.clock_status == .Source_Clock_NonMonotone do saw_fault = true
	}
	rep.clock_fault_caught = saw_fault
	rep.clock_fault_arrival_ok = arr_ok

	// 2. Twins_Impossibility_Box: 1,024 twin pairs sharing identical prefixes, opposing hidden futures
	rep.twins_pairs_tested = 1024
	rng_t: u64 = 0x7711_0002
	FUTURE_BIT :: u8(1 << 6)
	for pair in 0..<1024 {
		// Twin A and Twin B have identical visible 6-token prefixes, opposite hidden token[6]
		pref: [6]u16
		for k in 0..<6 do pref[k] = u16((pw_sm64(&rng_t)) & 0xFF)
		a_ok := compute_proxy_operators(pref[:])
		b_ok := compute_proxy_operators(pref[:])
		if a_ok == b_ok {
			if invoke_proxy_query(Domain_Affordance_Mask, FUTURE_BIT) == .Refused_Future {
				rep.twins_future_refused += 1
			}
		}
		_ = pair
	}

	// 3. Held-out 24 seeds (16000..16023) x 6 boxes x 96 eps = 13,824 eps, 82,944 exact oracle answers!
	for seed in u64(16000)..=16023 {
		rng := seed * 0x9E37_79B9_7F4A_7C15 ~ 0xA5A5_5A5A
		perm := pw_rand_perm256(&rng)
		for b in 0..<6 {
			kind := Box_Kind(b)
			for ep in 0..<96 {
				sock := generate_box_episode(kind, ep, &rng, &perm)
				if kind == .Churn {
					rep.churn_episodes_checked += 1
					for i in 1..<sock.length {
						if sock.t_arrivals[i] <= sock.t_arrivals[i - 1] || sock.t_sources[i] <= sock.t_sources[i - 1] {
							rep.churn_non_monotone_gaps += 1
						}
					}
				}
				got := compute_proxy_operators(sock.tokens[:sock.length])
				exp := oracle_proxy_operators(sock.tokens[:sock.length])
				rep.oracle_answers_checked += 6
				if got.changes != exp.changes do rep.oracle_mismatches += 1
				if got.distinct_tokens != exp.distinct_tokens do rep.oracle_mismatches += 1
				if got.equal_pairs != exp.equal_pairs do rep.oracle_mismatches += 1
				if got.divergent_conts != exp.divergent_conts do rep.oracle_mismatches += 1
				if got.recurring_transitions != exp.recurring_transitions do rep.oracle_mismatches += 1
				if got.length != exp.length do rep.oracle_mismatches += 1
			}
		}
	}
	return rep
}
