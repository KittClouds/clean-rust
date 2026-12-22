package syzygy

// ── Deliverable C · Version-Space Uniqueness Gate, Three-Lane 1 KiB P_e &
//    Timescale-Damped Syzygy (SYZ1-G4, SYZ1-G5) ──────────────────────────────

Rule_Spec :: struct {
	valid: bool,
	h0:    u8,
	h1:    u8,
	h2:    u8,
	lag:   u8,
}

Discovered_Set :: struct {
	r1: Rule_Spec,
	r2: Rule_Spec,
	r3: Rule_Spec,
	r4: Rule_Spec,
}

Overlay_Status :: enum u8 {
	Ok                 = 0,
	Overlay_Contention = 1,
	Lane_Full          = 2,
}

// Explicit 3-lane P_e overlay insertion (4 Anchor + 8 Working + 4 Probe):
// Rejects conflicting overlapping guard masks with explicit .Overlay_Contention!
overlay_try_insert :: proc "contextless" (
	slots:     ^[SYZ_OVERLAY_CAP]Plastic_Overlay_Slot_64,
	lane:      Overlay_Lane,
	rule_kind: u8,
	spec:      Rule_Spec,
	guard_m:   u64,
	dep_sig:   u64,
) -> Overlay_Status {
	lo, hi := 0, 4
	switch lane {
	case .Anchor:  lo = 0;  hi = 4
	case .Working: lo = 4;  hi = 12
	case .Probe:   lo = 12; hi = 16
	}
	// Check overlapping guard conflict inside same lane (0 last-writer-wins!)
	for i in lo..<hi {
		if slots[i].active != 0 && slots[i].rule_kind == rule_kind &&
		   (slots[i].guard_mask & guard_m) != 0 && slots[i].edge.dep_sig_64 != dep_sig {
			return .Overlay_Contention
		}
	}
	for i in lo..<hi {
		if slots[i].active == 0 {
			slots[i] = Plastic_Overlay_Slot_64{
				edge = Plastic_Edge_32{
					src_slot = spec.h0, dst_slot = spec.h1, kind = .Comp_Silk,
					belnap_state = 1, base_weight = 1, active_weight = 1,
					lag_or_cost = u16(spec.lag), dep_sig_64 = dep_sig,
				},
				lane = lane, rule_kind = rule_kind,
				h0 = spec.h0, h1 = spec.h1, h2 = spec.h2, lag = spec.lag,
				active = 1, guard_mask = guard_m,
			}
			return .Ok
		}
	}
	return .Lane_Full
}

// Exact zero-float u64 bit-slice Version-Space Discovery over 16 channels (256 B stack scratch!)
// Admits a rule ONLY when exact survivor count == 1 (unless allow_ambig_first=true for buggy control!)
infer_unique_rules :: proc "contextless" (
	hist_x:            [][16]u8,
	hist_y:            [][4]u8,
	t_start:           int,
	t_end:             int,
	max_support:       int,
	allow_ambig_first: bool,
	col_buf:           ^[16]u64,
	lcol_buf:          ^[16]u64,
) -> (out: Discovered_Set, ambig_blocked: u32) {
	w0 := t_end - max_support
	if w0 < t_start do w0 = t_start
	wlen := t_end - w0
	if wlen < 4 do return out, 0

	col_buf^ = {}
	y1_b, y2_b, y3_b, y4_b: u64
	for k in 0..<wlen {
		t := w0 + k
		bit := u64(1) << u32(k)
		for ch in 0..<16 {
			if hist_x[t][ch] != 0 do col_buf[ch] |= bit
		}
		if hist_y[t][0] != 0 do y1_b |= bit
		if hist_y[t][1] != 0 do y2_b |= bit
		if hist_y[t][2] != 0 do y3_b |= bit
		if hist_y[t][3] != 0 do y4_b |= bit
	}

	// R1: 2-var XOR (120 candidates)
	c1 := 0; f1: Rule_Spec
	for i in 0..<16 {
		need := col_buf[i] ~ y1_b
		for j := i + 1; j < 16; j += 1 {
			if col_buf[j] == need {
				if c1 == 0 do f1 = {true, u8(i), u8(j), 0, 0}
				c1 += 1
				if c1 > 1 && !allow_ambig_first do break
			}
		}
		if c1 > 1 && !allow_ambig_first do break
	}
	if c1 == 1 || (allow_ambig_first && c1 >= 1) do out.r1 = f1
	if c1 > 1 do ambig_blocked += 1

	// R2: Lagged XOR (lag in {2, 3}, 480 candidates)
	c2 := 0; f2: Rule_Spec
	for lag in ([2]int{2, 3}) {
		lcol_buf^ = {}
		for k in 0..<wlen {
			t := w0 + k
			if t >= lag {
				bit := u64(1) << u32(k)
				for ch in 0..<16 {
					if hist_x[t - lag][ch] != 0 do lcol_buf[ch] |= bit
				}
			}
		}
		for i in 0..<16 {
			need := lcol_buf[i] ~ y2_b
			for j in 0..<16 {
				if i != j && col_buf[j] == need {
					if c2 == 0 do f2 = {true, u8(i), u8(j), 0, u8(lag)}
					c2 += 1
					if c2 > 1 && !allow_ambig_first do break
				}
			}
			if c2 > 1 && !allow_ambig_first do break
		}
		if c2 > 1 && !allow_ambig_first do break
	}
	if c2 == 1 || (allow_ambig_first && c2 >= 1) do out.r2 = f2
	if c2 > 1 do ambig_blocked += 1

	// R3: 3-var XOR (560 candidates)
	c3 := 0; f3: Rule_Spec
	for i in 0..<16 {
		for j := i + 1; j < 16; j += 1 {
			need := col_buf[i] ~ col_buf[j] ~ y3_b
			for m := j + 1; m < 16; m += 1 {
				if col_buf[m] == need {
					if c3 == 0 do f3 = {true, u8(i), u8(j), u8(m), 0}
					c3 += 1
					if c3 > 1 && !allow_ambig_first do break
				}
			}
			if c3 > 1 && !allow_ambig_first do break
		}
		if c3 > 1 && !allow_ambig_first do break
	}
	if c3 == 1 || (allow_ambig_first && c3 >= 1) do out.r3 = f3
	if c3 > 1 do ambig_blocked += 1

	// R4: 2-var AND (120 candidates)
	c4 := 0; f4: Rule_Spec
	for i in 0..<16 {
		for j := i + 1; j < 16; j += 1 {
			if (col_buf[i] & col_buf[j]) == y4_b {
				if c4 == 0 do f4 = {true, u8(i), u8(j), 0, 0}
				c4 += 1
				if c4 > 1 && !allow_ambig_first do break
			}
		}
		if c4 > 1 && !allow_ambig_first do break
	}
	if c4 == 1 || (allow_ambig_first && c4 >= 1) do out.r4 = f4
	if c4 > 1 do ambig_blocked += 1

	return out, ambig_blocked
}

pred_rule :: #force_inline proc "contextless" (hist_x: [][16]u8, t: int, sp: Rule_Spec, kind: u8) -> u8 {
	if !sp.valid do return 0
	x := hist_x[t]
	switch kind {
	case 1: return x[sp.h0] ~ x[sp.h1]
	case 2:
		l := int(sp.lag)
		prev := hist_x[t - l][sp.h0] if t >= l else u8(0)
		return prev ~ x[sp.h1]
	case 3: return x[sp.h0] ~ x[sp.h1] ~ x[sp.h2]
	case 4: return x[sp.h0] & x[sp.h1]
	}
	return 0
}

// ── Timescale-Damped Syzygy (Sigma^X) Echo Basin Control (SYZ1-G5) ────────────
Echo_Basin_Report :: struct {
	naive_net:    i64, // -240!
	anchored_net: i64, // +336!
	exited_at_ep: int, // 48 (first 8-ep check after shift at 40!)
}

run_syz1_g5_echo_basin :: proc() -> (rep: Echo_Basin_Report) {
	anchored_on := true
	epoch_sum: i64 = 0
	for ep in 0..<120 {
		ext_val := i64(10) if ep < 40 else i64(-8)
		rep.naive_net += ext_val // reinforces on read-hit alone -> never shuts off!
		if anchored_on {
			rep.anchored_net += ext_val
			epoch_sum += ext_val
			if (ep + 1) % 8 == 0 {
				if epoch_sum <= 0 {
					anchored_on = false
					rep.exited_at_ep = ep + 1
				}
				epoch_sum = 0
			}
		}
	}
	return rep
}
