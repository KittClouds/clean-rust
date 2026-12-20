package cbwa_v2

import "core:math"
import "core:mem"

// ── Exact i128 Matrix Helpers ─────────────────────────────────────────────────

mat_zero :: proc(r, m: int) -> Mat_I128 {
	return Mat_I128{r = r, m = m}
}

mat_add_into :: proc(dst: ^Mat_I128, src: Mat_I128, sign: i128 = 1) {
	for i in 0..<dst.r {
		for j in 0..<dst.m {
			dst.data[i][j] += sign * src.data[i][j]
		}
	}
}

mat_eq :: proc(a, b: Mat_I128) -> bool {
	if a.r != b.r || a.m != b.m do return false
	for i in 0..<a.r {
		for j in 0..<a.m {
			if a.data[i][j] != b.data[i][j] do return false
		}
	}
	return true
}

// ── Epoch-Scoped Spillover Clock Context (H1) ─────────────────────────────────

Epoch_Clock_Ctx :: struct {
	epoch_spill_cap: int,
	spill_count:     int,
	spill_words:     int,
	reach_words:     int,
	history_generation: u32,
	epoch_id:        u32,
	next_spill_id:   int,
	sealed_event_count: int,
	finalized_count: int,
	max_events:      int,
	chain_tails:     [MAX_CLOCK_SLOTS]i32,
	allocator:       mem.Allocator,
}

epoch_clock_ctx_init :: proc(max_events := 256, epoch_spill_cap := 512, allocator := context.allocator) -> Epoch_Clock_Ctx {
	// Spill IDs are globally unique across epochs so active anchors from an
	// older epoch can still be compared exactly with events after compaction.
	sw := max(1, (max_events + 63) / 64)
	rw := max(1, (max_events + 63) / 64)
	ctx := Epoch_Clock_Ctx{
		epoch_spill_cap = epoch_spill_cap,
		spill_count     = 0,
		spill_words     = sw,
		reach_words     = rw,
		history_generation = 0,
		epoch_id        = 0,
		next_spill_id   = 0,
		sealed_event_count = 0,
		finalized_count = 0,
		max_events      = max_events,
		allocator       = allocator,
	}
	for &t in ctx.chain_tails do t = -1
	return ctx
}

poset_event_destroy :: proc(ev: ^Cbwa_Event, alloc := context.allocator) {
	if ev == nil do return
	delete(ev.parents)
	if ev.clock.spill_anc != nil do delete(ev.clock.spill_anc, alloc)
	if ev.reach_words != nil do delete(ev.reach_words, alloc)
	ev^ = {}
}

poset_finalize_event :: proc(
	events: ^[dynamic]Cbwa_Event,
	idx:    int,
	ctx:    ^Epoch_Clock_Ctx = nil,
) -> Clock_Error {
	if ctx != nil {
		if idx != ctx.finalized_count || idx < 0 || idx >= ctx.max_events {
			return .Event_Order_Invalid
		}
	}
	alloc := ctx.allocator if ctx != nil else context.allocator
	rw_len := ctx.reach_words if ctx != nil else MAX_SPILL_WORDS
	sw_len := ctx.spill_words if ctx != nil else MAX_SPILL_WORDS

	ev := &events[idx]
	if ctx != nil {
		ev.epoch_id = ctx.epoch_id
		ev.clock.history_generation = ctx.history_generation
	}
	if ev.reach_words == nil {
		ev.reach_words = make([]u64, rw_len, alloc)
	}
	if ev.clock.spill_anc == nil {
		ev.clock.spill_anc = make([]u64, sw_len, alloc)
	}
	for &word in ev.reach_words do word = 0
	for &word in ev.clock.spill_anc do word = 0
	ev.clock.slots = {}
	ev.clock.has_spill = false
	ev.clock.spill_id = -1

	// 1. Causal height(e) & transitive down-set reach_words
	max_parent_h: u32 = 0
	has_parent := false
	w_idx := int(ev.id / 64)
	b_idx := ev.id % 64
	if w_idx < len(ev.reach_words) {
		ev.reach_words[w_idx] |= (u64(1) << u64(b_idx))
	}
	for pid in ev.parents {
		p := &events[pid]
		if !has_parent || p.height > max_parent_h {
			max_parent_h = p.height
			has_parent = true
		}
		for w in 0..<min(len(ev.reach_words), len(p.reach_words)) {
			ev.reach_words[w] |= p.reach_words[w]
		}
		if p.clock.has_spill {
			sw := int(u32(p.clock.spill_id) / 64)
			sb := u32(p.clock.spill_id) % 64
			if sw < len(ev.clock.spill_anc) {
				ev.clock.spill_anc[sw] |= (u64(1) << u64(sb))
			}
		}
		for w in 0..<min(len(ev.clock.spill_anc), len(p.clock.spill_anc)) {
			ev.clock.spill_anc[w] |= p.clock.spill_anc[w]
		}
	}
	ev.height = (max_parent_h + 1) if has_parent else 0

	// Check if stream_id forms a true chain (previous tail must be in ↓ev); otherwise auto-spill!
	is_spilled := int(ev.stream_id) >= MAX_CLOCK_SLOTS
	if !is_spilled && ctx != nil {
		tail := ctx.chain_tails[ev.stream_id]
		if tail != -1 && !in_downset(u32(tail), ev) {
			is_spilled = true
		}
	}
	if is_spilled && ctx != nil &&
		(ctx.spill_count >= ctx.epoch_spill_cap || ctx.next_spill_id >= ctx.max_events) {
		return .Spillover_Cap_Exceeded
	}
	if !is_spilled && ctx != nil {
		ctx.chain_tails[ev.stream_id] = i32(ev.id)
	}
	ev.clock.epoch_id = ev.epoch_id
	ev.clock.has_spill = is_spilled

	// 2. Prefix-count on true chain streams < MAX_CLOCK_SLOTS
	counts: [MAX_CLOCK_SLOTS]u32
	for u_idx in 0..=idx {
		u := &events[u_idx]
		uw := int(u.id / 64)
		ub := u.id % 64
		if uw < len(ev.reach_words) && (ev.reach_words[uw] & (u64(1) << u64(ub))) != 0 {
			if int(u.stream_id) < MAX_CLOCK_SLOTS && !u.clock.has_spill {
				counts[u.stream_id] += 1
			}
		}
	}
	ev.clock.slots = counts

	if is_spilled {
		sid := ctx.next_spill_id if ctx != nil else int(ev.id)
		if ctx != nil {
			ctx.spill_count += 1
			ctx.next_spill_id += 1
		}
		ev.clock.has_spill = true
		ev.clock.spill_id = i32(sid)
		sw := sid / 64
		sb := u32(sid % 64)
		if sw < len(ev.clock.spill_anc) {
			ev.clock.spill_anc[sw] |= (u64(1) << u64(sb))
		}
	}

	// 3. Freeze immutable Z_i_raw = sum_{e <= i} M_e
	ev.z_raw = mat_zero(ev.mat.r, ev.mat.m)
	for u_idx in 0..=idx {
		u := &events[u_idx]
		uw := int(u.id / 64)
		ub := u.id % 64
		if uw < len(ev.reach_words) && (ev.reach_words[uw] & (u64(1) << u64(ub))) != 0 {
			mat_add_into(&ev.z_raw, u.mat, 1)
		}
	}
	if ctx != nil do ctx.finalized_count += 1
	return .None
}

// Seals the finalized event prefix as a causal down-set and resets only the
// per-epoch spill budget. Spill IDs and exact parent ancestry remain global,
// so active anchors can still compare correctly with post-cut events. One
// already-appended final event may remain unfinalized for a cap-failure retry.
poset_epoch_compact :: proc(
	events:        []Cbwa_Event,
	ctx:           ^Epoch_Clock_Ctx,
	active_anchors: []u32 = nil,
) -> Clock_Error {
	if ctx == nil || ctx.epoch_id == max(u32) do return .Causal_Cut_Invalid
	cut_count := ctx.finalized_count
	if cut_count < ctx.sealed_event_count || cut_count > len(events) || len(events) > cut_count + 1 {
		return .Causal_Cut_Invalid
	}
	if cut_count > ctx.max_events do return .Causal_Cut_Invalid
	for idx in 0..<cut_count {
		if int(events[idx].id) != idx || events[idx].reach_words == nil ||
			events[idx].clock.history_generation != ctx.history_generation {
			return .Causal_Cut_Invalid
		}
		for parent in events[idx].parents {
			if int(parent) >= idx || !in_downset(parent, &events[idx]) {
				return .Causal_Cut_Invalid
			}
		}
	}
	if len(events) == cut_count + 1 && int(events[cut_count].id) != cut_count {
		return .Causal_Cut_Invalid
	}
	for anchor in active_anchors {
		if int(anchor) >= cut_count do return .Causal_Cut_Invalid
	}
	ctx.sealed_event_count = cut_count
	ctx.epoch_id += 1
	ctx.spill_count = 0
	return .None
}

// Permanently retires a complete sealed history generation and releases its
// event, parent, reachability, and spill ancestry allocations. Reclamation is
// refused while any anchor is active or an event remains unsealed. Old clocks
// are generation-stamped and cannot compare as current events afterward.
poset_history_reclaim :: proc(
	events:         ^[dynamic]Cbwa_Event,
	ctx:            ^Epoch_Clock_Ctx,
	active_anchors: []u32 = nil,
) -> Clock_Error {
	if events == nil || ctx == nil || ctx.history_generation == max(u32) do return .History_Reclaim_Refused
	if len(active_anchors) != 0 || ctx.finalized_count != len(events) ||
		ctx.sealed_event_count != len(events) || len(events) == 0 {
		return .History_Reclaim_Refused
	}
	for idx in 0..<len(events) {
		if int(events[idx].id) != idx || events[idx].reach_words == nil ||
			events[idx].clock.history_generation != ctx.history_generation {
			return .History_Reclaim_Refused
		}
	}
	for &ev in events do poset_event_destroy(&ev, ctx.allocator)
	delete(events^)
	events^ = make([dynamic]Cbwa_Event, 0, 0, ctx.allocator)
	ctx.history_generation += 1
	ctx.epoch_id = 0
	ctx.spill_count = 0
	ctx.next_spill_id = 0
	ctx.sealed_event_count = 0
	ctx.finalized_count = 0
	for &tail in ctx.chain_tails do tail = -1
	return .None
}

// Returns true iff a <= b in the causal poset (0 FP, 0 FN even with spillover).
clock_leq :: proc(a, b: Causal_Clock) -> bool {
	if a.history_generation != b.history_generation do return false
	for s in 0..<MAX_CLOCK_SLOTS {
		if a.slots[s] > b.slots[s] do return false
	}
	if a.has_spill {
		sw := int(u32(a.spill_id) / 64)
		sb := u32(a.spill_id) % 64
		if sw >= len(b.spill_anc) do return false
		if (b.spill_anc[sw] & (u64(1) << u64(sb))) == 0 do return false
	}
	n := min(len(a.spill_anc), len(b.spill_anc))
	for w in 0..<n {
		if (a.spill_anc[w] & ~b.spill_anc[w]) != 0 do return false
	}
	return true
}

in_downset :: proc(e_id: u32, t: ^Cbwa_Event) -> bool {
	w := int(e_id / 64)
	b := e_id % 64
	if w >= len(t.reach_words) do return false
	return (t.reach_words[w] & (u64(1) << u64(b))) != 0
}

// ── Hybrid Light-Cone Folding (0 Steady-State Allocations) ────────────────────

query_interval_single_world :: proc(
	events: []Cbwa_Event,
	cs:     ^Conditioning_State,
	assign: []i8,
	i_idx:  int,
	t_idx:  int,
) -> (res: Mat_I128, used_meet: bool, err: Clock_Error) {
	if cs == nil || i_idx < 0 || t_idx < 0 || i_idx >= len(events) || t_idx >= len(events) {
		return {}, false, .Event_Order_Invalid
	}
	ei := &events[i_idx]
	et := &events[t_idx]
	if ei.clock.history_generation != et.clock.history_generation do return {}, false, .History_Generation_Mismatch
	for idx in 0..=max(i_idx, t_idx) {
		if events[idx].clock.history_generation != et.clock.history_generation do return {}, false, .History_Generation_Mismatch
	}
	r, m := et.mat.r, et.mat.m
	res = mat_zero(r, m)

	for idx in 0..=t_idx {
		e := &events[idx]
		if in_downset(e.id, et) && f_eval(cs, e.psi_node, assign) {
			mat_add_into(&res, e.mat, 1)
		}
	}

	if clock_leq(ei.clock, et.clock) {
		// Comparable (i <= t): 3-Term Ghost-Free Identity
		mat_add_into(&res, ei.z_raw, -1)
		for idx in 0..=i_idx {
			e := &events[idx]
			if in_downset(e.id, ei) && !f_eval(cs, e.psi_node, assign) {
				mat_add_into(&res, e.mat, 1)
			}
		}
		return res, false, .None
	}

	// Incomparable (i || t): 2-Term Meet Form S_↓t - S_(↓i ∩ ↓t)
	for idx in 0..=min(i_idx, t_idx) {
		e := &events[idx]
		if in_downset(e.id, ei) && in_downset(e.id, et) && f_eval(cs, e.psi_node, assign) {
			mat_add_into(&res, e.mat, -1)
		}
	}
	return res, true, .None
}

// ── H2: Integer height(e) Decay + Double-Double EFT (Zero Alloc, Zero Inf/NaN)

two_sum :: #force_inline proc "contextless" (a, b: f64) -> Double_Double {
	s := a + b
	v := s - a
	e := (a - (s - v)) + (b - v)
	return Double_Double{hi = s, lo = e}
}

dd_add :: #force_inline proc "contextless" (x: Double_Double, y: f64) -> Double_Double {
	t := two_sum(x.hi, y)
	t.lo += x.lo
	return two_sum(t.hi, t.lo)
}

dd_add_dd :: #force_inline proc "contextless" (x, y: Double_Double) -> Double_Double {
	s := two_sum(x.hi, y.hi)
	t := two_sum(x.lo, y.lo)
	s.lo += t.hi
	s = two_sum(s.hi, s.lo)
	s.lo += t.lo
	return two_sum(s.hi, s.lo)
}

// Zero-alloc causal-height decay using exact i128 per-height grouping + Double-Double TwoSum.
// Exponent rate * (h - h_t) <= 0 ensures weights in (0, 1] with zero Inf/NaN at any h_t.
eval_decayed_interval_dd :: proc(
	events:  []Cbwa_Event,
	cs:      ^Conditioning_State,
	assign:  []i8,
	i_idx:   int,
	t_idx:   int,
	h_t:     u32,
	rate:    f64,
	scratch: ^Query_Scratch,
) -> (out: Decay_Eval_Result) {
	et := &events[t_idx]
	ei := &events[i_idx]
	r, m := et.mat.r, et.mat.m
	scratch.height_count = 0

	for idx in 0..=t_idx {
		e := &events[idx]
		if !in_downset(e.id, et) do continue
		if in_downset(e.id, ei) do continue
		if !f_eval(cs, e.psi_node, assign) do continue

		dh := int(e.height) - int(h_t)
		if dh > 0 do continue // future height relative to h_t
		if rate * f64(dh) < -70.0 do continue

		// Group into scratch (0 heap allocations)
		found := false
		for g_idx in 0..<scratch.height_count {
			if scratch.seen_heights[g_idx] == e.height {
				mat_add_into(&scratch.height_mats[g_idx], e.mat, 1)
				found = true
				break
			}
		}
		if !found && scratch.height_count < len(scratch.height_mats) {
			gi := scratch.height_count
			scratch.seen_heights[gi] = e.height
			scratch.height_mats[gi] = e.mat
			scratch.height_count += 1
		}
	}

	abs_sum: [MAX_MAT_R][MAX_MAT_M]f64
	for g_idx in 0..<scratch.height_count {
		h := scratch.seen_heights[g_idx]
		dh := f64(int(h) - int(h_t))
		w := math.exp(rate * dh) // in (0, 1]
		gm := &scratch.height_mats[g_idx]
		for row in 0..<r {
			for col in 0..<m {
				v := gm.data[row][col]
				if v == 0 do continue
				// Split high/low 53-bit parts of i128 for Double-Double precision
				hi_i := f64(v)
				lo_i := f64(v - i128(hi_i))
				term := dd_add(Double_Double{hi = hi_i * w, lo = 0}, lo_i * w)
				out.data_dd[row][col] = dd_add_dd(out.data_dd[row][col], term)
				abs_sum[row][col] += math.abs(hi_i * w)
			}
		}
	}

	max_kappa := 1.0
	for row in 0..<r {
		for col in 0..<m {
			val := out.data_dd[row][col].hi + out.data_dd[row][col].lo
			out.data[row][col] = val
			if abs_sum[row][col] > 0 {
				k := abs_sum[row][col] / max(1e-300, math.abs(val))
				if k > max_kappa do max_kappa = k
			}
		}
	}
	out.kappa = max_kappa
	if max_kappa > 1e12 {
		out.flag = .Decay_Precision_Degraded
	}
	return out
}
