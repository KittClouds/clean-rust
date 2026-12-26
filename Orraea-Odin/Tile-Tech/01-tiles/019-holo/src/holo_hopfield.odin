package holo

// ============================================================================
// A07 · HOPFIELD-EXP: Explicit-Pattern Associative Memory + Safe Upsert
//   Independent key + value = 256 B/pair before metadata (explicitly accounted!)
//   Reuses exact shared 64B+64B pow2_neg_q16 ROM (zero floats, zero div).
// ============================================================================

Holo_Hopfield :: struct {
	keys: [dynamic]Holo_Vec,
	vals: [dynamic]Holo_Vec,
}

holo_hop_destroy :: proc(h: ^Holo_Hopfield) {
	delete(h.keys)
	delete(h.vals)
}

// Append-only (kept ONLY to reproduce Pitfall 2 duplicate-key tie!)
holo_hop_append :: proc(h: ^Holo_Hopfield, k, v: Holo_Vec) {
	append(&h.keys, k)
	append(&h.vals, v)
}

// In-place upsert: replaces slot if best dot >= match_dot_thr (warns caller on non-exact match!)
holo_hop_upsert :: proc(h: ^Holo_Hopfield, k, v: Holo_Vec, match_dot_thr: i32) -> (slot: int, replaced: bool, exact_key: bool) {
	best_i := -1
	best_d := match_dot_thr - 1
	for i in 0 ..< len(h.keys) {
		d := holo_xnor_dot_16(k, h.keys[i])
		if d > best_d { best_d = d; best_i = i }
	}
	if best_i >= 0 {
		exact_key = holo_vec_eq(k, h.keys[best_i])
		h.vals[best_i] = v
		return best_i, true, exact_key
	}
	append(&h.keys, k)
	append(&h.vals, v)
	return len(h.keys) - 1, false, true
}

// Exact-identity delete (never deletes merely similar neighbors!)
holo_hop_delete_exact :: proc(h: ^Holo_Hopfield, k: Holo_Vec) -> bool {
	for i in 0 ..< len(h.keys) {
		if holo_vec_eq(k, h.keys[i]) {
			ordered_remove(&h.keys, i)
			ordered_remove(&h.vals, i)
			return true
		}
	}
	return false
}

holo_hop_query :: proc(
	h: ^Holo_Hopfield,
	q: Holo_Vec,
	beta_shift: uint,
	admit_dot_thr: i32,
	out: []i32,
) -> (admitted: bool, max_dot: i32) {
	for j in 0 ..< HOLO_DIM { out[j] = 0 }
	n := len(h.keys)
	if n == 0 { return false, 0 }
	mx := min(i32)
	dots := make([]i32, n); defer delete(dots)
	for i in 0 ..< n {
		d := holo_xnor_dot_16(q, h.keys[i])
		dots[i] = d
		if d > mx { mx = d }
	}
	if mx < admit_dot_thr { return false, mx }
	MAX_D :: i64(17 << 12)
	max_gap := MAX_D >> beta_shift
	for i in 0 ..< n {
		gap := i64(mx - dots[i])
		delta := MAX_D if gap >= max_gap else (gap << beta_shift)
		w := i32(holo_pow2_neg_q16(delta))
		if w == 0 { continue }
		vh := h.vals[i]
		holo_add_hv_i32(out, vh[:], w)
	}
	return true, mx
}
