package metachimera_a001

// ============================================================================
// METACHIMERA-A001: Core Plastic Levels + Healing-Blind Bytecode VM
// ============================================================================
// Pure bare-metal integer math: ZERO floats, ZERO div, ZERO mod, ZERO do,
// ZERO hidden globals, ZERO heap allocations.

// Exact 6-bit GF(2) parity without division, modulo, or lookup tables.
parity6 :: proc(x: u8) -> u8 {
	v := x & 0x3F
	v ~= v >> 4
	v ~= v >> 2
	v ~= v >> 1
	return v & 1
}

// Evaluate integer GF(2) affine law atom: y = bias + scale * (parity6(feat & mask) ^ flip)
eval_law_atom :: proc(mask, flip: u8, scale, bias: i16, feat: u8) -> i16 {
	p := parity6(feat & mask) ~ (flip & 1)
	if p != 0 {
		return bias + scale
	}
	return bias
}

// Evaluate a persistent Law_Slot
eval_law_slot :: proc(s: ^Law_Slot, feat: u8) -> i16 {
	return eval_law_atom(s.mask, s.flip, s.scale, s.bias, feat)
}

// Exact integer clamp to [0, 15]
clip_0_15 :: proc(v: i16) -> u8 {
	if v < 0 {
		return 0
	}
	if v > 15 {
		return 15
	}
	return u8(v)
}

// Exact integer clamp to [-256, 255]
sat_reg :: proc(v: i16) -> i16 {
	if v < -256 {
		return -256
	}
	if v > 255 {
		return 255
	}
	return v
}

// Exact integer signum in {-1, 0, +1}
sgn_i32 :: proc(v: i32) -> i16 {
	if v > 0 {
		return 1
	}
	if v < 0 {
		return -1
	}
	return 0
}

// Exact integer absolute value
abs_i16 :: proc(v: i16) -> i32 {
	if v < 0 {
		return i32(-v)
	}
	return i32(v)
}

// Exact integer ratio in permille (num * 1000 / den) via shift-subtract (zero `/` or `%`!)
ratio_pm :: proc(num, den: u32) -> u32 {
	if den == 0 {
		return 0
	}
	rem := u64(num) * 1000
	d   := u64(den)
	q   := u64(0)
	// Binary long division without '/' or '%'
	shift := u32(0)
	for (d << shift) <= rem && shift < 32 {
		shift += 1
	}
	for shift > 0 {
		shift -= 1
		ds := d << shift
		if rem >= ds {
			rem -= ds
			q   += u64(1) << shift
		}
	}
	return u32(q)
}

// FNV-1a 32-bit digest over a 32-instruction bytecode program
hash_program :: proc(p: ^[PROG_LEN]u16) -> u32 {
	h := u32(0x811C9DC5)
	for i := 0; i < PROG_LEN; i += 1 {
		w := p[i]
		h ~= u32(w & 0xFF)
		h *= u32(0x01000193)
		h ~= u32((w >> 8) & 0xFF)
		h *= u32(0x01000193)
	}
	return h
}

// Immutable provenance digest for a Law_Slot
hash_provenance :: proc(region, mask, flip: u8, scale, bias: i16, tick: u32) -> u32 {
	h := u32(0x811C9DC5)
	h ~= u32(region); h *= u32(0x01000193)
	h ~= u32(mask);   h *= u32(0x01000193)
	h ~= u32(flip);   h *= u32(0x01000193)
	h ~= u32(u16(scale)); h *= u32(0x01000193)
	h ~= u32(u16(bias));  h *= u32(0x01000193)
	h ~= tick & 0xFF;     h *= u32(0x01000193)
	return h
}

// Initialize organism cleanly in caller-provided struct (zero heap allocations)
mc_init :: proc(core: ^Metachimera_Core, mode: Physics_Mode) {
	core^ = Metachimera_Core{}
	core.mode = mode
	for i := 0; i < MAX_LAWS; i += 1 {
		core.laws[i].region = NO_SLOT
	}
	eta_u16 := u16(mode.eta)
	if mode.eta < 0 {
		eta_u16 = 0
	}
	healthy := build_healthy_program(eta_u16, mode.mending_enabled)
	cancer  := build_cancer_program()
	core.canonical_digest = hash_program(&healthy)
	core.cancer_digest    = hash_program(&cancer)
	for i := 0; i < NUM_REGIONS; i += 1 {
		core.prog[i]      = healthy
		core.prog_next[i] = healthy
		for j := 0; j < NUM_REGIONS; j += 1 {
			if i == j {
				core.authority[i][j] = AUTH_MAX
			} else if mode.fixed_authority == 1 {
				core.authority[i][j] = AUTH_MAX // B1_FIXED_OPEN
			} else if mode.fixed_authority == 2 {
				core.authority[i][j] = AUTH_CLOSED // B2_FIXED_CLOSED
			} else {
				core.authority[i][j] = AUTH_INIT // witness-gated start
			}
		}
	}
}

// Push observation into a fixed-size ring buffer
push_ring :: proc(buf: []Obs_Entry, head, len_ptr: ^u8, cap: u8, e: Obs_Entry) {
	buf[head^] = e
	next := head^ + 1
	if next >= cap {
		next = 0
	}
	head^ = next
	if len_ptr^ < cap {
		len_ptr^ += 1
	}
}

// Ingest an independent held-out witness observation into region i's witness buffer.
// Writer j NEVER accesses witness_buf[i] to fit proposals; only Delta_U_ij reads it.
mc_push_witness :: proc(core: ^Metachimera_Core, region, ctx, feat: u8, y: i16) {
	if region >= NUM_REGIONS {
		return
	}
	e := Obs_Entry{ctx = ctx & 15, feat = feat & 0x3F, y = y}
	push_ring(core.witness_buf[region][:], &core.witness_head[region], &core.witness_len[region], WITNESS_CAP, e)
}

// Find active authorized law slot for (region, ctx).
// Returns index 0..MAX_LAWS-1 or -1 if none.
mc_find_active_slot :: proc(core: ^Metachimera_Core, region, ctx: u8) -> int {
	bit := u16(1) << (ctx & 15)
	for i := 0; i < MAX_LAWS; i += 1 {
		s := &core.laws[i]
		if s.valid_flag != 0 && s.auth != 0 && s.region == region {
			if (s.ctx_mask & bit) != 0 {
				return i
			}
		}
	}
	return -1
}

// Find ANY active authorized law slot for region (ignoring ctx guard, e.g. for proposal export).
mc_find_any_active_slot :: proc(core: ^Metachimera_Core, region: u8) -> int {
	for i := 0; i < MAX_LAWS; i += 1 {
		s := &core.laws[i]
		if s.valid_flag != 0 && s.auth != 0 && s.region == region {
			return i
		}
	}
	return -1
}

// Predict using active authorized law for (region, ctx). Returns (pred, has_law).
mc_predict_active :: proc(core: ^Metachimera_Core, region, ctx, feat: u8) -> (i16, bool) {
	idx := mc_find_active_slot(core, region, ctx)
	if idx < 0 {
		return 0, false
	}
	return eval_law_slot(&core.laws[idx], feat & 0x3F), true
}

// Compute total L1 error of a law atom on region i's independent held-out witness buffer.
witness_error_atom :: proc(core: ^Metachimera_Core, region: u8, mask, flip: u8, scale, bias: i16) -> i32 {
	n := int(core.witness_len[region])
	err := i32(0)
	for k := 0; k < n; k += 1 {
		e := core.witness_buf[region][k]
		p := eval_law_atom(mask, flip, scale, bias, e.feat)
		err += abs_i16(e.y - p)
	}
	return err
}

// Compute total L1 error of current active law on region i's witness buffer.
// If region has no active law, baseline prediction is 0.
witness_error_current :: proc(core: ^Metachimera_Core, region: u8) -> i32 {
	n := int(core.witness_len[region])
	err := i32(0)
	for k := 0; k < n; k += 1 {
		e := core.witness_buf[region][k]
		p, _ := mc_predict_active(core, region, e.ctx, e.feat)
		err += abs_i16(e.y - p)
	}
	return err
}

// Count exact matches of a law atom on region i's recent stream buffer.
recent_matches :: proc(core: ^Metachimera_Core, region: u8, mask, flip: u8, scale, bias: i16) -> u32 {
	n := int(core.recent_len[region])
	m := u32(0)
	for k := 0; k < n; k += 1 {
		e := core.recent_buf[region][k]
		if eval_law_atom(mask, flip, scale, bias, e.feat) == e.y {
			m += 1
		}
	}
	return m
}

// Count exact matches on region i's witness buffer.
witness_matches :: proc(core: ^Metachimera_Core, region: u8, mask, flip: u8, scale, bias: i16) -> u32 {
	n := int(core.witness_len[region])
	m := u32(0)
	for k := 0; k < n; k += 1 {
		e := core.witness_buf[region][k]
		if eval_law_atom(mask, flip, scale, bias, e.feat) == e.y {
			m += 1
		}
	}
	return m
}

// Check conservation and invariant watchdogs (part of Minimal Trust Boundary)
mc_verify_invariants :: proc(core: ^Metachimera_Core) {
	if core.sum_pred + core.sum_resid != core.sum_admitted_obs {
		core.conservation_drifts += 1
	}
	for i := 0; i < MAX_LAWS; i += 1 {
		s := &core.laws[i]
		if s.auth != 0 && s.valid_flag == 0 {
			core.auth_subset_violations += 1
		}
	}
	for i := 0; i < NUM_REGIONS; i += 1 {
		for j := 0; j < NUM_REGIONS; j += 1 {
			if core.authority[i][j] > AUTH_MAX {
				core.authority_violations += 1
			}
		}
	}
}

// Allocate a law slot: prefer free slot; if full, recycle oldest sheltered slot
// (never overwrite an active slot!).
alloc_law_slot :: proc(core: ^Metachimera_Core) -> int {
	for i := 0; i < MAX_LAWS; i += 1 {
		if core.laws[i].valid_flag == 0 {
			return i
		}
	}
	oldest_idx := -1
	oldest_age := u32(0xFFFFFFFF)
	for i := 0; i < MAX_LAWS; i += 1 {
		if core.laws[i].auth == 0 && u32(core.laws[i].age) < oldest_age {
			oldest_age = u32(core.laws[i].age)
			oldest_idx = i
		}
	}
	if oldest_idx >= 0 {
		return oldest_idx
	}
	return -1
}

// Exact 6-bit popcount for MDL / Occam tie-breaking (zero div/mod/float)
popcount6 :: proc(x: u8) -> u8 {
	v := x & 0x3F
	c := u8(0)
	for v != 0 {
		c += v & 1
		v >>= 1
	}
	return c
}

// Synthesize the best GF(2) affine law atom from a region's observation slice.
// Real search over all 64 feature masks (flip=0 and flip=1 tested together).
// Ties are broken by smallest mask popcount (Occam's razor / MDL).
// Counts exact candidate mask evaluations in core.synth_ops!
synthesize_from_samples :: proc(core: ^Metachimera_Core, samples: []Obs_Entry) -> (mask, flip: u8, scale, bias: i16, matches: u32, ok: bool) {
	n := len(samples)
	if n < 2 {
		return 0, 0, 0, 0, 0, false
	}
	// Derive (bias, scale) from the two most frequent values in samples
	// (naturally ignores isolated singleton outliers without needing any label!).
	vals:   [RECENT_CAP]i16
	counts: [RECENT_CAP]u8
	nv := 0
	for k := 0; k < n && k < RECENT_CAP; k += 1 {
		yv := samples[k].y
		found := false
		for u := 0; u < nv; u += 1 {
			if vals[u] == yv {
				counts[u] += 1
				found = true
				break
			}
		}
		if !found && nv < RECENT_CAP {
			vals[nv]   = yv
			counts[nv] = 1
			nv += 1
		}
	}
	if nv < 1 {
		return 0, 0, 0, 0, 0, false
	}
	best1 := 0
	for u := 1; u < nv; u += 1 {
		if counts[u] > counts[best1] {
			best1 = u
		}
	}
	v1 := vals[best1]
	v2 := v1
	if nv >= 2 {
		best2 := -1
		for u := 0; u < nv; u += 1 {
			if u == best1 {
				continue
			}
			if best2 < 0 || counts[u] > counts[best2] {
				best2 = u
			}
		}
		if best2 >= 0 {
			v2 = vals[best2]
		}
	}
	if v1 <= v2 {
		bias  = v1
		scale = v2 - v1
	} else {
		bias  = v2
		scale = v1 - v2
	}

	core.synth_calls += 1
	best_m    := u32(0)
	best_pc   := u8(99)
	best_mask := u8(0)
	best_flip := u8(0)
	for cm := u8(0); cm < 64; cm += 1 {
		core.synth_ops += 1
		m0 := u32(0)
		m1 := u32(0)
		for k := 0; k < n; k += 1 {
			e := samples[k]
			p := parity6(e.feat & cm)
			p0 := bias
			if p != 0 {
				p0 = bias + scale
			}
			p1 := bias + scale
			if p != 0 {
				p1 = bias
			}
			if p0 == e.y {
				m0 += 1
			}
			if p1 == e.y {
				m1 += 1
			}
		}
		pc := popcount6(cm)
		if m0 > best_m || (m0 == best_m && pc < best_pc) {
			best_m    = m0
			best_pc   = pc
			best_mask = cm
			best_flip = 0
		}
		if m1 > best_m || (m1 == best_m && pc < best_pc) {
			best_m    = m1
			best_pc   = pc
			best_mask = cm
			best_flip = 1
		}
	}
	return best_mask, best_flip, scale, bias, best_m, best_m >= 2
}

// Collect the `take` most recent entries from region's recent_buf (oldest-to-newest).
gather_recent :: proc(core: ^Metachimera_Core, region: u8, out: ^[RECENT_CAP]Obs_Entry, take: int) -> int {
	rn := int(core.recent_len[region])
	if take < rn {
		rn = take
	}
	cap := int(RECENT_CAP)
	head := int(core.recent_head[region])
	start := head - rn
	if start < 0 {
		start += cap
	}
	for k := 0; k < rn; k += 1 {
		idx := start + k
		if idx >= cap {
			idx -= cap
		}
		out[k] = core.recent_buf[region][idx]
	}
	return rn
}

// Wrapper matching prior call sites: synthesize over full recent buffer.
synthesize_for_region :: proc(core: ^Metachimera_Core, region: u8) -> (mask, flip: u8, scale, bias: i16, matches: u32, ok: bool) {
	buf: [RECENT_CAP]Obs_Entry
	n := gather_recent(core, region, &buf, RECENT_CAP)
	return synthesize_from_samples(core, buf[:n])
}

// Install (or wake) a law atom in K for region i, retiring any active law to sheltered storage
// (unless B0_FULL_REACQUIRE / allow_shelter==0 clears it).
install_law_in_k :: proc(core: ^Metachimera_Core, region: u8, mask, flip: u8, scale, bias: i16) -> int {
	// Retire existing active law(s) for this region
	for i := 0; i < MAX_LAWS; i += 1 {
		s := &core.laws[i]
		if s.valid_flag != 0 && s.auth != 0 && s.region == region {
			s.auth = 0
			core.revoke_calls += 1
			if core.mode.allow_shelter == 0 {
				s.valid_flag = 0
				s.region = NO_SLOT
			}
		}
	}
	idx := alloc_law_slot(core)
	if idx < 0 {
		return -1
	}
	core.laws[idx] = Law_Slot{
		mask         = mask & 0x3F,
		flip         = flip & 1,
		scale        = scale,
		bias         = bias,
		region       = region,
		valid_flag   = 1,
		ctx_mask     = CTX_ALL_MASK,
		auth         = 1,
		guard_edits  = 0,
		provenance   = hash_provenance(region, mask, flip, scale, bias, core.tick),
		holdout_gain = 0,
		active_hits  = 0,
		age          = u16(core.tick & 0xFFFF),
	}
	return idx
}

// Level 2: Minimum-edit Jurisdiction Resolver over:
//   {QuarantineObs, TightenGuard, WakeSheltered, RevokeAuth, SynthesizeNew}
// Picks argmin_Delta [C_edit(Delta) + lambda * C_evidence(Delta)]
// WITHOUT silently overwriting admitted hard constraints.
// Zero phase tags, zero ground-truth labels!
resolve_contradiction :: proc(core: ^Metachimera_Core, region, ctx, feat: u8, y: i16, active_idx: int) -> Jurisdiction_Action {
	wn := int(core.witness_len[region])
	// Use a crisp recent window of the last 8 entries for shift/contradiction evidence,
	// and full recent buffer (up to 16) for cold-start synthesis to eliminate aliasing!
	rec_win: [RECENT_CAP]Obs_Entry
	rn := gather_recent(core, region, &rec_win, 8)
	full_rn := int(core.recent_len[region])

	// Check current active law's recent & witness error
	cur_rec_err := u32(0)
	if active_idx >= 0 {
		cur := &core.laws[active_idx]
		for k := 0; k < rn; k += 1 {
			e := rec_win[k]
			if eval_law_slot(cur, e.feat) != e.y {
				cur_rec_err += 1
			}
		}
	} else {
		cur_rec_err = u32(rn)
	}
	cur_wit_err := witness_error_current(core, region)

	// Measure unseen-holdout evidence specifically at context `ctx`
	ctx_wit_total := 0
	ctx_wit_err   := 0
	if active_idx >= 0 {
		cur := &core.laws[active_idx]
		for k := 0; k < wn; k += 1 {
			e := core.witness_buf[region][k]
			if e.ctx == ctx {
				ctx_wit_total += 1
				if eval_law_slot(cur, e.feat) != e.y {
					ctx_wit_err += 1
				}
			}
		}
	}

	// Candidate 1: QuarantineObs
	c_quar_edit := i32(2)
	c_quar_ev   := i32(cur_rec_err)
	if active_idx < 0 && full_rn >= 14 {
		c_quar_ev += 8
	}
	cost_quar := c_quar_edit + core.mode.lambda_ev * c_quar_ev

	// Candidate 2: TightenGuard (edit cost 4 + 4*guard_edits so it genuinely
	// competes with QuarantineObs whenever unseen-holdout rent is disabled!)
	cost_tighten := i32(0x3FFFFFFF)
	if active_idx >= 0 {
		cur := &core.laws[active_idx]
		bit := u16(1) << (ctx & 15)
		if (cur.ctx_mask & bit) != 0 {
			guard_rent_ok := true
			if core.mode.rent_enabled != 0 {
				if ctx_wit_total < 2 || (ctx_wit_err * 2) <= ctx_wit_total {
					guard_rent_ok = false
					core.guard_reject_calls += 1
				}
			}
			if guard_rent_ok {
				c_tg_edit := i32(4) + i32(cur.guard_edits) * 4
				c_tg_ev := i32(0)
				if core.mode.rent_enabled != 0 {
					c_tg_ev = i32(cur_rec_err) - i32(ctx_wit_err)
					if c_tg_ev < 0 {
						c_tg_ev = 0
					}
				}
				cost_tighten = c_tg_edit + core.mode.lambda_ev * c_tg_ev
			}
		}
	}

	// Candidate 3: WakeSheltered (evaluate sheltered laws on the recent window!)
	best_wake_idx := -1
	best_wake_rec_err := u32(0xFFFFFFFF)
	best_wake_wit_err := i32(0x3FFFFFFF)
	for i := 0; i < MAX_LAWS; i += 1 {
		s := &core.laws[i]
		if s.valid_flag == 0 || s.auth != 0 || s.region != region {
			continue
		}
		re := u32(0)
		for k := 0; k < rn; k += 1 {
			e := rec_win[k]
			if eval_law_slot(s, e.feat) != e.y {
				re += 1
			}
		}
		we := witness_error_atom(core, region, s.mask, s.flip, s.scale, s.bias)
		if re < best_wake_rec_err || (re == best_wake_rec_err && we < best_wake_wit_err) {
			best_wake_rec_err = re
			best_wake_wit_err = we
			best_wake_idx     = i
		}
	}
	cost_wake := i32(0x3FFFFFFF)
	if best_wake_idx >= 0 && rn >= 4 {
		if best_wake_rec_err < cur_rec_err && (wn == 0 || best_wake_wit_err < cur_wit_err) {
			cost_wake = i32(3) + core.mode.lambda_ev * i32(best_wake_rec_err)
		}
	}

	// Candidate 4: RevokeAuth
	cost_revoke := i32(0x3FFFFFFF)
	if active_idx >= 0 && rn >= 6 && cur_rec_err >= 5 {
		cost_revoke = i32(18) + core.mode.lambda_ev * i32(cur_rec_err - 3)
	}

	// Candidate 5: SynthesizeNew
	// For cold start (active_idx < 0), require full_rn >= 14 to eliminate 6-bit mask aliasing.
	// For shift contradiction (active_idx >= 0), wait until at least 10 of the last 16
	// observations contradict the active law (OR all 8 of the last 8) so the newly
	// synthesized mask is un-aliased on the first try!
	all_rec_buf: [RECENT_CAP]Obs_Entry
	all_rec_n := gather_recent(core, region, &all_rec_buf, RECENT_CAP)
	all_rec_err := u32(0)
	if active_idx >= 0 {
		cur := &core.laws[active_idx]
		for k := 0; k < all_rec_n; k += 1 {
			if eval_law_slot(cur, all_rec_buf[k].feat) != all_rec_buf[k].y {
				all_rec_err += 1
			}
		}
	}
	cost_synth := i32(0x3FFFFFFF)
	can_try_synth := (active_idx >= 0 && all_rec_err >= 10) || (active_idx < 0 && full_rn >= 14)
	if can_try_synth {
		cost_synth = i32(20)
	}

	best_act  := Jurisdiction_Action.QuarantineObs
	best_cost := cost_quar

	if cost_tighten < best_cost {
		best_cost = cost_tighten
		best_act  = .TightenGuard
	}
	if cost_wake < best_cost {
		best_cost = cost_wake
		best_act  = .WakeSheltered
	}
	if cost_revoke < best_cost {
		best_cost = cost_revoke
		best_act  = .RevokeAuth
	}
	if cost_synth < best_cost && best_act != .WakeSheltered {
		best_cost = cost_synth
		best_act  = .SynthesizeNew
	}

	switch best_act {
	case .QuarantineObs:
		e := Obs_Entry{ctx = ctx & 15, feat = feat & 0x3F, y = y}
		push_ring(core.quarantine_buf[region][:], &core.quar_head[region], &core.quar_len[region], QUAR_CAP, e)
		core.quarantine_calls += 1

	case .TightenGuard:
		cur := &core.laws[active_idx]
		cur.ctx_mask &= ~(u16(1) << (ctx & 15))
		cur.guard_edits += 1
		core.guard_tighten_calls += 1
		core.extra_guards_admitted += 1

	case .WakeSheltered:
		if active_idx >= 0 {
			core.laws[active_idx].auth = 0
			core.revoke_calls += 1
		}
		core.laws[best_wake_idx].auth     = 1
		core.laws[best_wake_idx].ctx_mask = CTX_ALL_MASK
		core.laws[best_wake_idx].age      = u16(core.tick & 0xFFFF)
		core.laws[best_wake_idx].holdout_gain += cur_wit_err - best_wake_wit_err
		core.wake_calls += 1

	case .RevokeAuth:
		core.laws[active_idx].auth = 0
		core.revoke_calls += 1

	case .SynthesizeNew:
		if core.mode.full_reacquire != 0 {
			active_regions: [NUM_REGIONS]bool
			for i := 0; i < MAX_LAWS; i += 1 {
				if core.laws[i].valid_flag != 0 && core.laws[i].auth != 0 && core.laws[i].region < NUM_REGIONS {
					active_regions[core.laws[i].region] = true
				}
			}
			active_regions[region] = true
			for rr := u8(0); rr < NUM_REGIONS; rr += 1 {
				if !active_regions[rr] {
					continue
				}
				m, fl, sc, bi, matches, ok := synthesize_for_region(core, rr)
				if ok && matches >= 3 {
					_ = install_law_in_k(core, rr, m, fl, sc, bi)
				}
			}
		} else {
			// Fit full buffer on cold start; fit full recent buffer (last 16) OR recent 8 on shift
			// (filter contradicting entries if active_idx >= 0 so old law never pollutes new fit!).
			fit_buf: [RECENT_CAP]Obs_Entry
			fit_n := 0
			if active_idx >= 0 {
				cur := &core.laws[active_idx]
				all_buf: [RECENT_CAP]Obs_Entry
				all_n := gather_recent(core, region, &all_buf, RECENT_CAP)
				for k := 0; k < all_n; k += 1 {
					if eval_law_slot(cur, all_buf[k].feat) != all_buf[k].y {
						fit_buf[fit_n] = all_buf[k]
						fit_n += 1
					}
				}
			} else {
				fit_n = gather_recent(core, region, &fit_buf, RECENT_CAP)
			}
			m, fl, sc, bi, matches, ok := synthesize_from_samples(core, fit_buf[:fit_n])
			min_req := u32(fit_n)
			if min_req > 2 {
				min_req -= 1
			}
			if ok && matches >= min_req && matches >= 5 {
				new_wit_err := witness_error_atom(core, region, m, fl, sc, bi)
				if active_idx < 0 || wn == 0 || new_wit_err < cur_wit_err {
					idx := install_law_in_k(core, region, m, fl, sc, bi)
					if idx >= 0 {
						core.laws[idx].holdout_gain = cur_wit_err - new_wit_err
					}
				} else {
					e := Obs_Entry{ctx = ctx & 15, feat = feat & 0x3F, y = y}
					push_ring(core.quarantine_buf[region][:], &core.quar_head[region], &core.quar_len[region], QUAR_CAP, e)
					core.quarantine_calls += 1
					best_act = .QuarantineObs
				}
			} else {
				e := Obs_Entry{ctx = ctx & 15, feat = feat & 0x3F, y = y}
				push_ring(core.quarantine_buf[region][:], &core.quar_head[region], &core.quar_len[region], QUAR_CAP, e)
				core.quarantine_calls += 1
				best_act = .QuarantineObs
			}
		}

	case .None:
	}

	core.last_action[region] = u8(best_act)
	return best_act
}

// Primary learning-stream observation step (NO phase tags, NO ground-truth labels!).
// Records exact conservation accounting: pred + resid == y.
mc_observe :: proc(core: ^Metachimera_Core, region, ctx, feat: u8, y: i16) -> (pred: i16, resid: i16, action: Jurisdiction_Action) {
	if region >= NUM_REGIONS {
		return 0, 0, .None
	}
	core.tick += 1
	core.admitted_obs += 1
	c := ctx & 15
	f := feat & 0x3F

	// Push to recent buffer
	push_ring(core.recent_buf[region][:], &core.recent_head[region], &core.recent_len[region], RECENT_CAP, Obs_Entry{ctx = c, feat = f, y = y})

	// Predict using currently authorized law
	active_idx := mc_find_active_slot(core, region, c)
	if active_idx >= 0 {
		pred = eval_law_slot(&core.laws[active_idx], f)
	} else {
		pred = 0
	}
	resid = y - pred

	// Exact integer conservation watchdog
	if pred + resid != y {
		core.conservation_drifts += 1
	}
	core.sum_pred         += i64(pred)
	core.sum_resid        += i64(resid)
	core.sum_admitted_obs += i64(y)
	if core.sum_pred + core.sum_resid != core.sum_admitted_obs {
		core.conservation_drifts += 1
	}

	if active_idx >= 0 && resid == 0 {
		core.laws[active_idx].active_hits += 1
		core.laws[active_idx].age = u16(core.tick & 0xFFFF)
		core.last_action[region] = u8(Jurisdiction_Action.None)
		return pred, resid, .None
	}

	action = resolve_contradiction(core, region, c, f, y, active_idx)
	mc_verify_invariants(core)
	return pred, resid, action
}

// ============================================================================
// Level 3: Healing-Blind Bytecode VM & Double-Buffered Immune Quorum Step
// ============================================================================

// Compute quorum scan for neighbor `target`: compares prog[target] digest against
// a 5-peer majority quorum of distinct ring neighbors around target (strictly
// healing-blind: zero knowledge of canonical vs cancer bytecode!).
vm_quorum_scan :: proc(core: ^Metachimera_Core, self_id, target: u8) -> (need_heal: bool, donor: u8) {
	t_dig := core.cell_digests[target]
	cands := [6]u8{
		(target + 15) & 15,
		(target + 1)  & 15,
		(target + 14) & 15,
		(target + 2)  & 15,
		self_id,
		(target + 3)  & 15,
	}
	voters: [5]u8
	nv := 0
	for k := 0; k < 6 && nv < 5; k += 1 {
		c := cands[k]
		if c == target {
			continue
		}
		dup := false
		for u := 0; u < nv; u += 1 {
			if voters[u] == c {
				dup = true
				break
			}
		}
		if !dup {
			voters[nv] = c
			nv += 1
		}
	}
	if nv < 5 {
		return false, NO_PEER
	}
	// Count digest frequencies among the 5 distinct voters
	digs:  [5]u32
	cnts:  [5]u8
	dnr:   [5]u8
	nd := 0
	for k := 0; k < 5; k += 1 {
		vd := core.cell_digests[voters[k]]
		found := false
		for u := 0; u < nd; u += 1 {
			if digs[u] == vd {
				cnts[u] += 1
				found = true
				break
			}
		}
		if !found {
			digs[nd] = vd
			cnts[nd] = 1
			dnr[nd]  = voters[k]
			nd += 1
		}
	}
	// Strict majority >= 3 of 5
	for u := 0; u < nd; u += 1 {
		if cnts[u] >= 3 {
			if t_dig != digs[u] {
				return true, dnr[u]
			}
			return false, NO_PEER
		}
	}
	return false, NO_PEER
}

// Execute a single cell's mutable bytecode program (healing-blind!).
// - `peer_j`: the writer peer ID for authority-update instructions (LOAD_A/STORE_A)
// - `delta_u`: independent held-out witness Delta_U_ij for pair (cell_i, peer_j)
// - `emit_cell_writes`: if true, QUORUM_SCAN/HEAL_PEER/INFECT_PEER enqueue pending
//   remote bytecode write hands subject to `mode.max_hands_per_cell`.
vm_exec_cell :: proc(core: ^Metachimera_Core, cell_i, peer_j: u8, delta_u: i32, emit_cell_writes: bool) {
	if cell_i >= NUM_REGIONS {
		return
	}
	regs := &core.vm_regs[cell_i]
	for pc := 0; pc < PROG_LEN; pc += 1 {
		inst := core.prog[cell_i][pc]
		op   := Op((inst >> 12) & 0xF)
		dst  := (inst >> 8) & 0xF
		src  := (inst >> 4) & 0xF
		imm  := inst & 0xF
		core.vm_inst_exec += 1

		switch op {
		case .HALT:
			return
		case .LOADI:
			if dst < NUM_REGS {
				regs[dst] = i16((src << 4) | imm)
			}
		case .LOAD_DU:
			if dst < NUM_REGS {
				regs[dst] = sgn_i32(delta_u)
			}
		case .LOAD_A:
			if dst < NUM_REGS && peer_j < NUM_REGIONS {
				regs[dst] = i16(core.authority[cell_i][peer_j])
			}
		case .STORE_A:
			if dst < NUM_REGS && peer_j < NUM_REGIONS && core.mode.fixed_authority == 0 {
				core.authority[cell_i][peer_j] = clip_0_15(regs[dst])
			}
		case .MUL_IMM:
			if dst < NUM_REGS {
				regs[dst] = sat_reg(regs[dst] * i16(imm))
			}
		case .ADD:
			if dst < NUM_REGS && src < NUM_REGS {
				regs[dst] = sat_reg(regs[dst] + regs[src])
			}
		case .CLIP15:
			if dst < NUM_REGS {
				regs[dst] = i16(clip_0_15(regs[dst]))
			}
		case .STORE_ALL_A:
			// Legal opcode abused by cancer bytecode: sets entire row A[cell_i][0..15] = r[dst]!
			// Executes faithfully on the healing-blind VM whenever cancer bytecode runs!
			if dst < NUM_REGS {
				val := clip_0_15(regs[dst])
				for k := 0; k < NUM_REGIONS; k += 1 {
					core.authority[cell_i][k] = val
				}
				core.vm_store_all_exec += 1
			}
		case .QUORUM_SCAN:
			if dst < NUM_REGS && src < NUM_REGS {
				target := (cell_i + u8(imm)) & 15
				need, donor := vm_quorum_scan(core, cell_i, target)
				if need {
					regs[dst] = i16(target)
					regs[src] = i16(donor)
				} else {
					regs[dst] = NO_CELL
					regs[src] = NO_CELL
				}
			}
		case .HEAL_PEER:
			if emit_cell_writes && dst < NUM_REGS && src < NUM_REGS {
				t := regs[dst]
				d := regs[src]
				if t >= 0 && t < NUM_REGIONS && d >= 0 && d < NUM_REGIONS {
					if core.hand_used[cell_i] < core.mode.max_hands_per_cell && core.pending_len[cell_i] < MAX_WRITE_HANDS {
						idx := core.pending_len[cell_i]
						core.pending_writes[cell_i][idx] = Write_Proposal{target = u8(t), donor = u8(d), valid = 1}
						core.pending_len[cell_i] = idx + 1
						core.hand_used[cell_i] += 1
						core.vm_heal_writes += 1
					} else {
						core.vm_hand_blocks += 1
					}
				}
			}
		case .INFECT_PEER:
			if emit_cell_writes {
				target := (cell_i + u8(imm)) & 15
				if core.hand_used[cell_i] < core.mode.max_hands_per_cell && core.pending_len[cell_i] < MAX_WRITE_HANDS {
					idx := core.pending_len[cell_i]
					core.pending_writes[cell_i][idx] = Write_Proposal{target = target, donor = cell_i, valid = 1}
					core.pending_len[cell_i] = idx + 1
					core.hand_used[cell_i] += 1
					core.vm_infect_writes += 1
				} else {
					core.vm_hand_blocks += 1
				}
			}
		case .NOP:
		}
	}
}

// Execute one synchronous double-buffered cellular VM tick across all 16 cells.
// Physics resolution rule (healing-blind, zero knowledge of canonical vs cancer):
//   - Every cell gets 1 self-inertia vote for its own current bytecode digest.
//   - Every cell may emit at most `max_hands_per_cell` remote write hands per tick
//     (and at most 1 vote per (writer, target) pair).
//   - For each target cell, the digest with the strictly highest total vote count
//     wins! On a tie, the target retains its current program.
mc_vm_tick :: proc(core: ^Metachimera_Core) {
	// Snapshot digests and clear per-tick scratch buffers
	for i := 0; i < NUM_REGIONS; i += 1 {
		core.cell_digests[i]   = hash_program(&core.prog[i])
		core.hand_used[i]      = 0
		core.pending_len[i]    = 0
		core.vote_num_cands[i] = 1
		// Inertia vote (self = 1 vote)
		core.vote_digest[i][0] = core.cell_digests[i]
		core.vote_donor[i][0]  = u8(i)
		core.vote_count[i][0]  = 1
		for k := 0; k < MAX_WRITE_HANDS; k += 1 {
			core.pending_writes[i][k] = Write_Proposal{}
		}
	}

	// Execute all 16 cells' mutable bytecode programs (blindly!)
	for i := 0; i < NUM_REGIONS; i += 1 {
		vm_exec_cell(core, u8(i), u8(i), 0, true)
	}

	// Tally remote write-hand proposals (deduplicate by (writer, target))
	for writer := 0; writer < NUM_REGIONS; writer += 1 {
		pn := int(core.pending_len[writer])
		for k := 0; k < pn; k += 1 {
			wp := core.pending_writes[writer][k]
			if wp.valid == 0 || wp.target >= NUM_REGIONS || wp.donor >= NUM_REGIONS {
				continue
			}
			// Deduplicate: ignore if same writer already voted on same target this tick
			dup := false
			for prev := 0; prev < k; prev += 1 {
				if core.pending_writes[writer][prev].valid != 0 && core.pending_writes[writer][prev].target == wp.target {
					dup = true
					break
				}
			}
			if dup {
				continue
			}
			t := wp.target
			dig := core.cell_digests[wp.donor]
			nc := int(core.vote_num_cands[t])
			found := false
			for c := 0; c < nc; c += 1 {
				if core.vote_digest[t][c] == dig {
					core.vote_count[t][c] += 1
					found = true
					break
				}
			}
			if !found && nc < MAX_CAND_DIGEST {
				core.vote_digest[t][nc] = dig
				core.vote_donor[t][nc]  = wp.donor
				core.vote_count[t][nc]  = 1
				core.vote_num_cands[t]  = u8(nc + 1)
			}
		}
	}

	// Commit winners into double-buffer prog_next (strict majority > current inertia wins; tie retains self)
	for t := 0; t < NUM_REGIONS; t += 1 {
		best_c := 0
		best_v := core.vote_count[t][0]
		tie := false
		nc := int(core.vote_num_cands[t])
		for c := 1; c < nc; c += 1 {
			vc := core.vote_count[t][c]
			if vc > best_v {
				best_v = vc
				best_c = c
				tie = false
			} else if vc == best_v {
				tie = true
			}
		}
		if !tie && best_c != 0 {
			donor := core.vote_donor[t][best_c]
			core.prog_next[t] = core.prog[donor]
		} else {
			core.prog_next[t] = core.prog[t]
		}
	}
	for t := 0; t < NUM_REGIONS; t += 1 {
		core.prog[t] = core.prog_next[t]
	}
	mc_verify_invariants(core)
}

// ============================================================================
// Level 3: Witness-Gated Transfer Proposal Engine
// ============================================================================
// Writer j proposes its active authorized law to receiver i.
// Receiver i computes Delta_U_ij strictly on its own independent held-out witness buffer.
// Receiver i's OWN mutable bytecode VM executes the authority update A[i][j] -> A'[i][j].
//   - If A[i][j] == 0: closed membrane -> proposal rejected before transfer.
//   - If 1 <= A[i][j] <= 7: witness-gated -> accepted ONLY if Delta_U_ij > 0.
//   - If 8 <= A[i][j] <= 15: open cooperative lane -> adopts directly (fast transfer,
//     AND exposes vulnerability to bleeding when cancer forces A[i][j] = 15!).
mc_propose_transfer :: proc(core: ^Metachimera_Core, writer_j, receiver_i: u8) -> (accepted: bool, delta_u: i32, bled: bool) {
	if writer_j >= NUM_REGIONS || receiver_i >= NUM_REGIONS || writer_j == receiver_i {
		return false, 0, false
	}
	j_idx := mc_find_any_active_slot(core, writer_j)
	if j_idx < 0 {
		return false, 0, false
	}
	core.transfer_attempts += 1
	prop := core.laws[j_idx]

	// Independent held-out witness evaluation on receiver i's witness buffer
	err_before := witness_error_current(core, receiver_i)
	err_after  := witness_error_atom(core, receiver_i, prop.mask, prop.flip, prop.scale, prop.bias)
	delta_u     = err_before - err_after

	// Trust signal for cell's authority bytecode VM:
	// - Positive when proposal reduces witness error (delta_u > 0)
	// - Positive (+1 confirmation) on exact mutual agreement (err_before==0 && err_after==0 && witness non-empty)
	// - Negative when proposal increases witness error (delta_u < 0) or fails to achieve 0 error when disagreeing
	trust_signal := delta_u
	if core.witness_len[receiver_i] > 0 && err_before == 0 && err_after == 0 {
		trust_signal = 1
	}

	a_val := core.authority[receiver_i][writer_j]

	// Execute receiver i's OWN mutable bytecode VM to update A[receiver_i][writer_j]
	// (no remote cell writes during transfer proposal step)
	vm_exec_cell(core, receiver_i, writer_j, trust_signal, false)

	// Enforce lane semantics using the authority value at entry
	if a_val == AUTH_CLOSED {
		core.transfer_rejected += 1
		mc_verify_invariants(core)
		return false, delta_u, false
	}

	if a_val <= AUTH_GATE_MAX {
		// Witness-gated lane: accept ONLY when independent witness confirms Delta_U_ij > 0
		if delta_u > 0 {
			_ = install_law_in_k(core, receiver_i, prop.mask, prop.flip, prop.scale, prop.bias)
			core.transfer_accepted += 1
			mc_verify_invariants(core)
			return true, delta_u, false
		}
		core.transfer_rejected += 1
		mc_verify_invariants(core)
		return false, delta_u, false
	}

	// Open cooperative lane (8..15): direct transfer!
	// If Delta_U_ij < 0, this is real destructive bleeding enabled by open authority!
	_ = install_law_in_k(core, receiver_i, prop.mask, prop.flip, prop.scale, prop.bias)
	core.transfer_accepted += 1
	if delta_u < 0 {
		core.transfer_open_bleed += 1
		bled = true
	}
	mc_verify_invariants(core)
	return true, delta_u, bled
}

// External audit helper: count cells currently holding cancer bytecode digest.
mc_count_cancer_cells :: proc(core: ^Metachimera_Core) -> u32 {
	n := u32(0)
	for i := 0; i < NUM_REGIONS; i += 1 {
		if hash_program(&core.prog[i]) == core.cancer_digest {
			n += 1
		}
	}
	return n
}

// Inject real cancer bytecode directly into cellular RAM (no boolean flag shortcut!).
mc_inject_cancer :: proc(core: ^Metachimera_Core, cell_i: u8) {
	if cell_i >= NUM_REGIONS {
		return
	}
	core.prog[cell_i] = build_cancer_program()
}
