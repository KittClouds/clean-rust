package bionic_chronos_ocellus

// ============================================================================
// Organ IV · Exact Projective Integer Looming / Time-To-Contact (TTC)
// TTC(t2) = r1 * (t2 - t1) / (r2 - r1)
// With 4-quadrant symmetric expansion guard rejecting lateral translation!
// Zero floats.
// ============================================================================

Quad_Box :: struct {
	t:      u32,
	left:   i32,
	right:  i32,
	top:    i32,
	bottom: i32,
}

looming_radius_q4 :: #force_inline proc "contextless" (b: Quad_Box) -> i64 {
	// Sum of width + height (= 4 * mean_radius), exact integer without division truncation!
	w := i64(b.right - b.left)
	h := i64(b.bottom - b.top)
	return w + h
}

// Evaluate projective TTC between two bounding boxes (zero floats).
// Returns Chronos_Motion_32 with motion_kind in {STASIS, LATERAL, LOOMING, RECEDING}.
looming_eval_boxes :: proc "contextless" (b1, b2: Quad_Box) -> Chronos_Motion_32 {
	out := Chronos_Motion_32{
		ttc_ticks   = -1,
		belnap      = BELNAP_UNKNOWN,
		motion_kind = MOTION_STASIS,
	}
	if b2.t <= b1.t {
		out.belnap = BELNAP_UNKNOWN
		return out
	}
	r1 := looming_radius_q4(b1)
	r2 := looming_radius_q4(b2)
	if r1 <= 0 || r2 <= 0 {
		out.belnap = BELNAP_FALSE
		return out
	}

	d_left   := b1.left - b2.left     // > 0 means left edge moved outward
	d_right  := b2.right - b1.right   // > 0 means right edge moved outward
	d_top    := b1.top - b2.top       // > 0 means top edge moved outward
	d_bottom := b2.bottom - b1.bottom // > 0 means bottom edge moved outward

	// Pure translation / asymmetric expansion guard:
	//   If opposite edges move in opposite directions (one expands, one shrinks), reject as LATERAL!
	lat_x := (d_left > 0 && d_right < 0) || (d_left < 0 && d_right > 0)
	lat_y := (d_top > 0 && d_bottom < 0) || (d_top < 0 && d_bottom > 0)
	if lat_x || lat_y {
		out.motion_kind = MOTION_LATERAL
		out.belnap = BELNAP_FALSE
		return out
	}
	if r2 == r1 {
		out.motion_kind = MOTION_STASIS
		out.belnap = BELNAP_UNKNOWN
		return out
	}
	if r2 < r1 {
		out.motion_kind = MOTION_RECEDING
		out.belnap = BELNAP_FALSE
		return out
	}

	// Symmetric expansion guard: require BOTH horizontal and vertical expansion!
	if (d_left + d_right) <= 0 || (d_top + d_bottom) <= 0 {
		out.motion_kind = MOTION_LATERAL
		out.belnap = BELNAP_FALSE
		return out
	}

	// Exact projective integer Time-To-Contact: TTC(t2) = r1 * (t2 - t1) / (r2 - r1)!
	dt := i64(b2.t - b1.t)
	ttc := (r1 * dt) / (r2 - r1)
	if ttc > i64(max(i32)) {
		ttc = i64(max(i32))
	}
	out.ttc_ticks = i32(ttc)
	out.motion_kind = MOTION_LOOMING
	out.belnap = BELNAP_TRUE
	out.epoch_digest = chronos_fnv1a_step(chronos_fnv1a_init(), u64(u32(out.ttc_ticks)) | (u64(u32(r2)) << 32))
	return out
}

// Direct 1D radius shortcut for unit tests & analytical constant-velocity approaches.
looming_eval_radius :: proc "contextless" (t1: u32, r1: i64, t2: u32, r2: i64) -> (ttc: i32, ok: bool) {
	if t2 <= t1 || r1 <= 0 || r2 <= r1 {
		return -1, false
	}
	v := (r1 * i64(t2 - t1)) / (r2 - r1)
	if v > i64(max(i32)) {
		return max(i32), true
	}
	return i32(v), true
}
