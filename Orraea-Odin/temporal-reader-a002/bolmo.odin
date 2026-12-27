package main
blm_build_utf8_masks :: proc "contextless" () -> (masks: [8][4]u64) {
	allow :: #force_inline proc "contextless" (m: ^[8][4]u64, st, lo, hi: int) {
		for b in lo ..= hi {
			m[st][b >> 6] |= u64(1) << uint(b & 63)
		}
	}
	allow(&masks, 0, 0x00, 0x7F)
	allow(&masks, 0, 0xC2, 0xF4)
	allow(&masks, 1, 0x80, 0xBF)
	allow(&masks, 2, 0x80, 0xBF)
	allow(&masks, 3, 0xA0, 0xBF)
	allow(&masks, 4, 0x80, 0x9F)
	allow(&masks, 5, 0x80, 0xBF)
	allow(&masks, 6, 0x90, 0xBF)
	allow(&masks, 7, 0x80, 0x8F)
	return masks
}


blm_boundary_fires_exact_nodiv :: proc "contextless" (u, v: []i32, tau_q8: i32) -> bool {
	d: i128 = 0
	nu: i128 = 0
	nv: i128 = 0
	for i in 0 ..< len(u) {
		a := i128(u[i]); b := i128(v[i])
		d += a * b; nu += a * a; nv += b * b
	}
	if nu == 0 || nv == 0 { return true }
	if tau_q8 == 0 { return d < 0 }
	lhs := (d * d) << 16
	t := i128(tau_q8)
	rhs := (t * t) * nu * nv
	if tau_q8 > 0 {
		if d < 0 { return true }
		return lhs < rhs
	}
	if d >= 0 { return false }
	return lhs > rhs
}

// 1-slot deferred pending_k streaming boundary handoff (0 mismatches across chunk edges!)
Blm_Boundary_Stream :: struct {
	pending_k:     [128]i32,
	dim:           int,
	has_pending:   bool,
	cur_patch_len: int,
}

blm_boundary_stream_step :: proc "contextless" (
	bs: ^Blm_Boundary_Stream, q_t, k_t: []i32, tau_q8: i32, max_patch_len: int,
) -> (emitted: bool, fire_prev: bool) {
	if bs.has_pending {
		bs.cur_patch_len += 1
		fire := (bs.cur_patch_len >= max_patch_len) || blm_boundary_fires_exact_nodiv(q_t, bs.pending_k[:bs.dim], tau_q8)
		if fire { bs.cur_patch_len = 0 }
		emitted = true; fire_prev = fire
	}
	bs.dim = len(k_t)
	for i in 0 ..< bs.dim { bs.pending_k[i] = k_t[i] }
	bs.has_pending = true
	return
}

blm_boundary_stream_flush :: proc "contextless" (bs: ^Blm_Boundary_Stream, max_patch_len: int) -> (emitted: bool, fire_last: bool) {
	if !bs.has_pending { return false, false }
	bs.cur_patch_len += 1
	fire := bs.cur_patch_len >= max_patch_len
	if fire { bs.cur_patch_len = 0 }
	bs.has_pending = false
	return true, fire
}

blm_utf8_next_state :: #force_inline proc "contextless" (st, b: u8) -> u8 {
	if st == 0 {
		if b <= 0x7F { return 0 }
		if b <= 0xDF { return 1 }
		if b == 0xE0 { return 3 }
		if b == 0xED { return 4 }
		if b <= 0xEF { return 2 }
		if b == 0xF0 { return 6 }
		if b == 0xF4 { return 7 }
		return 5
	}
	if st == 1 { return 0 }
	if st == 2 || st == 3 || st == 4 { return 1 }
	return 2
}


