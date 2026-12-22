package physical_ocellus

import "core:math"
import "core:simd"
import ar "../../eye_arith"

// ============================================================================
// Blade 1 · [Galois Crystal Shell]
// - Sound outer containment over 64-row pages: (mask_or, val_lo, val_hi, min_len, max_len)
// - Exact O(popcnt) mask_or via [64]u8 bit_cnt (zero full-page rescans ever!)
// - Exact O(1) scalar bound update unless sole boundary witness (cnt == 1) shrinks inward
// - Hillclimb Rung H2: #simd[4]u64 hot-directory batch screen over Cell_Header records
// - Tier-Gated Subspace Cap Toggle (WARM_L3_FLAT vs COLD_ARCHIVE_PAGE)
// ============================================================================

galois_rescan_scalars :: proc "contextless" (p: ^Galois_Page) {
	vlo := p.rows_val[0]
	vhi := p.rows_val[0]
	mlo := p.rows_len[0]
	mhi := p.rows_len[0]
	vlo_c := u8(1)
	vhi_c := u8(1)
	mlo_c := u8(1)
	mhi_c := u8(1)
	for i := 1; i < PAGE_ROWS; i += 1 {
		v := p.rows_val[i]
		if v < vlo { vlo = v; vlo_c = 1 } else if v == vlo { vlo_c += 1 }
		if v > vhi { vhi = v; vhi_c = 1 } else if v == vhi { vhi_c += 1 }
		ln := p.rows_len[i]
		if ln < mlo { mlo = ln; mlo_c = 1 } else if ln == mlo { mlo_c += 1 }
		if ln > mhi { mhi = ln; mhi_c = 1 } else if ln == mhi { mhi_c += 1 }
	}
	p.header.val_lo = vlo
	p.header.val_hi = vhi
	p.header.v_lo_cnt = vlo_c
	p.header.v_hi_cnt = vhi_c
	p.header.min_len = mlo
	p.header.max_len = mhi
	p.header.min_l_cnt = mlo_c
	p.header.max_l_cnt = mhi_c
}

galois_full_rebuild :: proc "contextless" (p: ^Galois_Page) {
	p.bit_cnt = {}
	mor := u64(0)
	for i := 0; i < PAGE_ROWS; i += 1 {
		m := p.rows_mask[i]
		mor |= m
		for m != 0 {
			b := int(intrinsics_ctz64(m))
			p.bit_cnt[b] += 1
			m &= m - 1
		}
	}
	p.header.mask_or = mor
	p.header.row_count = PAGE_ROWS
	galois_rescan_scalars(p)
}

intrinsics_ctz64 :: proc "contextless" (x: u64) -> u64 {
	// Portable branch-clean trailing zeros count (zero intrinsics dependency issues).
	if x == 0 {
		return 64
	}
	n := u64(0)
	v := x
	if (v & 0xFFFF_FFFF) == 0 { n += 32; v >>= 32 }
	if (v & 0xFFFF) == 0 { n += 16; v >>= 16 }
	if (v & 0xFF) == 0 { n += 8; v >>= 8 }
	if (v & 0xF) == 0 { n += 4; v >>= 4 }
	if (v & 0x3) == 0 { n += 2; v >>= 2 }
	if (v & 0x1) == 0 { n += 1 }
	return n
}

// Updates a single row; returns true iff resolved in O(1)/O(popcnt) WITHOUT full 64-row rescan!
galois_update_row :: proc "contextless" (
	p:        ^Galois_Page,
	row:      int,
	new_mask: u64,
	new_val:  i64,
	new_len:  u16,
) -> (fast_path: bool, ok: bool) {
	if row < 0 || row >= PAGE_ROWS {
		return false, false
	}
	// Exact O(popcnt(old ^ new)) mask_or update via [64]u8 bit_cnt — NEVER rescans 64 rows!
	old_m := p.rows_mask[row]
	removed := old_m & ~new_mask
	added := new_mask & ~old_m
	for removed != 0 {
		b := int(intrinsics_ctz64(removed))
		p.bit_cnt[b] -= 1
		if p.bit_cnt[b] == 0 {
			p.header.mask_or &= ~(u64(1) << u64(b))
		}
		removed &= removed - 1
	}
	for added != 0 {
		b := int(intrinsics_ctz64(added))
		if p.bit_cnt[b] == 0 {
			p.header.mask_or |= u64(1) << u64(b)
		}
		p.bit_cnt[b] += 1
		added &= added - 1
	}
	p.rows_mask[row] = new_mask

	old_v := p.rows_val[row]
	old_l := p.rows_len[row]
	p.rows_val[row] = new_val
	p.rows_len[row] = new_len

	need_rescan := false

	// Scalar val_lo / val_hi maintenance.
	if new_val != old_v {
		if old_v == p.header.val_lo {
			if p.header.v_lo_cnt == 1 {
				need_rescan = true
			} else {
				p.header.v_lo_cnt -= 1
			}
		}
		if old_v == p.header.val_hi {
			if p.header.v_hi_cnt == 1 {
				need_rescan = true
			} else {
				p.header.v_hi_cnt -= 1
			}
		}
		if !need_rescan {
			if new_val < p.header.val_lo {
				p.header.val_lo = new_val
				p.header.v_lo_cnt = 1
			} else if new_val == p.header.val_lo {
				p.header.v_lo_cnt += 1
			}
			if new_val > p.header.val_hi {
				p.header.val_hi = new_val
				p.header.v_hi_cnt = 1
			} else if new_val == p.header.val_hi {
				p.header.v_hi_cnt += 1
			}
		}
	}

	// Scalar min_len / max_len maintenance.
	if !need_rescan && new_len != old_l {
		if old_l == p.header.min_len {
			if p.header.min_l_cnt == 1 {
				need_rescan = true
			} else {
				p.header.min_l_cnt -= 1
			}
		}
		if old_l == p.header.max_len {
			if p.header.max_l_cnt == 1 {
				need_rescan = true
			} else {
				p.header.max_l_cnt -= 1
			}
		}
		if !need_rescan {
			if new_len < p.header.min_len {
				p.header.min_len = new_len
				p.header.min_l_cnt = 1
			} else if new_len == p.header.min_len {
				p.header.min_l_cnt += 1
			}
			if new_len > p.header.max_len {
				p.header.max_len = new_len
				p.header.max_l_cnt = 1
			} else if new_len == p.header.max_len {
				p.header.max_l_cnt += 1
			}
		}
	}

	if need_rescan {
		galois_rescan_scalars(p)
		return false, true
	}
	return true, true
}

galois_headers_equal :: proc "contextless" (a, b: Cell_Header) -> bool {
	return a.mask_or == b.mask_or &&
		a.val_lo == b.val_lo && a.val_hi == b.val_hi &&
		a.min_len == b.min_len && a.max_len == b.max_len &&
		a.min_l_cnt == b.min_l_cnt && a.max_l_cnt == b.max_l_cnt &&
		a.v_lo_cnt == b.v_lo_cnt && a.v_hi_cnt == b.v_hi_cnt
}

// Galois outer containment check: returns true iff row is soundly enclosed by header.
galois_contains_row :: proc "contextless" (h: Cell_Header, mask: u64, val: i64, ln: u16) -> bool {
	return (mask & ~h.mask_or) == 0 &&
		val >= h.val_lo && val <= h.val_hi &&
		ln >= h.min_len && ln <= h.max_len
}

// Tier-Gated Subspace Cap Toggle (Hillclimb Expansion).
// WARM_L3_FLAT disables dense per-cell PCA cap (Transit T07).
// COLD_ARCHIVE_PAGE computes outward-rounded min(1, u_sphere, u_split) in Q16.
Subspace_Cap_Result :: struct {
	cap_enabled: bool,
	cap_q16:     u32, // 65536 = 1.0
}

eval_tier_subspace_cap :: proc "contextless" (
	tier:     Tier_Policy,
	u_sphere: f64,
	u_split:  f64,
) -> (Subspace_Cap_Result, bool) {
	if tier == .WARM_L3_FLAT {
		return Subspace_Cap_Result{cap_enabled = false, cap_q16 = 65536}, true
	}
	if !ar.f64_is_finite_bits(u_sphere) || !ar.f64_is_finite_bits(u_split) || u_sphere < 0.0 || u_split < 0.0 {
		return {}, false
	}
	m := min(1.0, min(ar.f64_next_up(u_sphere), ar.f64_next_up(u_split)))
	// Outward ceiling into Q16 integer units of 1/65536 (never underestimates overlap!).
	scaled := math.ceil(ar.f64_next_up(m * 65536.0))
	if !ar.f64_is_finite_bits(scaled) {
		return Subspace_Cap_Result{cap_enabled = true, cap_q16 = 65536}, true
	}
	q := u32(min(65536.0, max(0.0, scaled)))
	return Subspace_Cap_Result{cap_enabled = true, cap_q16 = q}, true
}

// Hillclimb Rung H2: #simd[4]u64 Hot-Directory Batch Screen (zero heap alloc).
// Returns count of Cell_Header records matching (required_bits subset mask_or) AND [q_lo, q_hi] overlaps [val_lo, val_hi].
screen_cell_headers_scalar :: proc "contextless" (headers: []Cell_Header, req_bits: u64, q_lo, q_hi: i64) -> int {
	hits := 0
	for i := 0; i < len(headers); i += 1 {
		h := headers[i]
		if (h.mask_or & req_bits) == req_bits && h.val_hi >= q_lo && h.val_lo <= q_hi {
			hits += 1
		}
	}
	return hits
}

screen_cell_headers_simd :: proc "contextless" (headers: []Cell_Header, req_bits: u64, q_lo, q_hi: i64) -> int {
	n := len(headers)
	hits := 0
	v_req := simd.u64x4(req_bits)
	i := 0
	for ; i + 4 <= n; i += 4 {
		vm := simd.u64x4{headers[i].mask_or, headers[i + 1].mask_or, headers[i + 2].mask_or, headers[i + 3].mask_or}
		and_m := vm & v_req
		if simd.extract(and_m, 0) == req_bits && headers[i].val_hi >= q_lo && headers[i].val_lo <= q_hi { hits += 1 }
		if simd.extract(and_m, 1) == req_bits && headers[i + 1].val_hi >= q_lo && headers[i + 1].val_lo <= q_hi { hits += 1 }
		if simd.extract(and_m, 2) == req_bits && headers[i + 2].val_hi >= q_lo && headers[i + 2].val_lo <= q_hi { hits += 1 }
		if simd.extract(and_m, 3) == req_bits && headers[i + 3].val_hi >= q_lo && headers[i + 3].val_lo <= q_hi { hits += 1 }
	}
	for ; i < n; i += 1 {
		h := headers[i]
		if (h.mask_or & req_bits) == req_bits && h.val_hi >= q_lo && h.val_lo <= q_hi {
			hits += 1
		}
	}
	return hits
}
