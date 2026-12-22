package bionic_metasurface_ocellus

import "core:crypto/sha2"

// ============================================================================
// Blades 4 & 5: SEAM-02 Morphable Reconfiguration Seam, H=32 Redundant-Stream
// Immunity, Paired-Fork Plasticity Consolidation Assay, Full-Capsule Outer
// "GOLDMETA1" SHA-256 MAC, and Tactile Baptism / Chirality Lock.
// ============================================================================

@(private)
put_u32_le :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	for i in 0 ..< 4 {
		dst[off + i] = u8(v >> uint(i * 8))
	}
}

@(private)
put_u64_le :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0 ..< 8 {
		dst[off + i] = u8(v >> uint(i * 8))
	}
}

@(private)
update_len_prefixed :: proc(ctx: ^sha2.Context_256, part: []u8) {
	lp: [4]u8
	put_u32_le(lp[:], 0, u32(len(part)))
	sha2.update(ctx, lp[:])
	if len(part) > 0 {
		sha2.update(ctx, part)
	}
}

// Domain-separated "GOLDMETA1" outer SHA-256 MAC over length-prefixed
// (W_stable, W_constructed, P_t, D_seam).
seam02_compute_outer_mac :: proc(cap: ^Seam02_Capsule) -> (digest: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, transmute([]u8)string("GOLDMETA1"))
	update_len_prefixed(&ctx, cap.w_stable[:])

	wc_buf: [MAX_BM_ROWS * 16]u8
	wc_len := int(cap.w_const_count) * 16
	for i in 0 ..< int(cap.w_const_count) {
		put_u64_le(wc_buf[:], i * 16, cap.w_constructed[i].pos_mask)
		put_u64_le(wc_buf[:], i * 16 + 8, cap.w_constructed[i].neg_mask)
	}
	update_len_prefixed(&ctx, wc_buf[:wc_len])

	pt_buf: [MAX_BM_ROWS * 16]u8
	pt_len := int(cap.p_active_count) * 16
	for i in 0 ..< int(cap.p_active_count) {
		put_u64_le(pt_buf[:], i * 16, cap.p_active[i].pos_mask)
		put_u64_le(pt_buf[:], i * 16 + 8, cap.p_active[i].neg_mask)
	}
	update_len_prefixed(&ctx, pt_buf[:pt_len])

	update_len_prefixed(&ctx, cap.d_seam[:])
	sha2.final(&ctx, digest[:])
	return
}

seam02_seal_mac :: proc(cap: ^Seam02_Capsule) {
	cap.outer_mac = seam02_compute_outer_mac(cap)
}

seam02_verify_mac :: proc(cap: ^Seam02_Capsule) -> Seam_Mac_Status {
	if cap == nil {
		return .Capsule_Mac_Mismatch
	}
	got := seam02_compute_outer_mac(cap)
	diff: u8 = 0
	for i in 0 ..< 32 {
		diff |= got[i] ~ cap.outer_mac[i]
	}
	return .Ok if (diff == 0) else .Capsule_Mac_Mismatch
}

seam02_init_capsule :: proc(
	dead_raw:         u64,
	dead_halo:        u64,
	w_const:          []Ternary_Row,
	free_morph_slots: u8,
) -> Seam02_Capsule {
	cap: Seam02_Capsule
	put_u64_le(cap.w_stable[:], 0, dead_raw)
	put_u64_le(cap.w_stable[:], 8, dead_halo)
	wc := min(len(w_const), MAX_BM_ROWS)
	for i in 0 ..< wc {
		cap.w_constructed[i] = w_const[i]
	}
	cap.w_const_count = u8(wc)
	cap.free_morph_slots = free_morph_slots
	cap.d_seam_strength = 0.0
	cap.baptism = .Unbaptized_Contingent
	seam02_seal_mac(&cap)
	return cap
}

// Novelty-gated ingest into D_seam using exact Bareiss-Jordan rowspace membership:
//   - If v lies strictly inside row(W_constructed) (K_W * v == 0): CERTIFIED NO-OP!
//   - Otherwise records novel residual into D_seam and refreshes outer MAC.
seam02_ingest_observation :: proc(
	cap:       ^Seam02_Capsule,
	bk_w:      ^Bareiss_Kernel,
	v:         []i128,
	tag_byte:  u8,
) -> (admitted_novel: bool) {
	if cap == nil || bk_w == nil || seam02_verify_mac(cap) != .Ok {
		return false
	}
	if bareiss_in_rowspace(bk_w, v) {
		return false
	}
	slot := int(cap.d_seam_novel_cnt) % MAX_BM_SEAM_B
	cap.d_seam[slot] = tag_byte
	cap.d_seam_novel_cnt += 1
	cap.d_seam_strength = 1.0
	seam02_seal_mac(cap)
	return true
}

// Paired-Fork Plasticity Consolidation Assay:
// Admits promoting P_t -> W_constructed (resetting P_t -> 0) IFF:
//   (a) all current conflicts stay separated under the consolidated rows, AND
//   (b) `d_seam_preserved` is true AND `reserve_slots_after >= 1`, AND
//   (c) held-out follow-on shift on orthogonal channels compiles cleanly in reserve slots!
seam02_paired_fork_consolidate :: proc(
	cap:               ^Seam02_Capsule,
	cur_hyps:          [][MAX_BM_CHANNELS]i64,
	cur_classes:       []u32,
	follow_hyps:       [][MAX_BM_CHANNELS]i64,
	follow_classes:    []u32,
	n_channels:        int,
	delta_req:         i64,
	wipe_d_seam:       bool,
	consume_all_slots: bool,
) -> Consolidation_Status {
	if cap == nil || seam02_verify_mac(cap) != .Ok {
		return .Refused_Breaks_Current
	}
	dead_halo := u64(0)
	for i in 0 ..< 8 {
		dead_halo |= u64(cap.w_stable[8 + i]) << uint(i * 8)
	}

	// Candidate merged W_constructed = W_constructed U P_t
	merged: [MAX_BM_ROWS]Ternary_Row
	mc := 0
	for i in 0 ..< int(cap.w_const_count) {
		if mc < MAX_BM_ROWS {
			merged[mc] = cap.w_constructed[i]
			mc += 1
		}
	}
	for i in 0 ..< int(cap.p_active_count) {
		if mc < MAX_BM_ROWS {
			merged[mc] = cap.p_active[i]
			mc += 1
		}
	}

	// (a) Verify all current conflicts remain separated.
	for i in 0 ..< len(cur_hyps) {
		for j := i + 1; j < len(cur_hyps); j += 1 {
			if cur_classes[i] == cur_classes[j] {
				continue
			}
			diff: [MAX_BM_CHANNELS]i64
			for c in 0 ..< n_channels {
				diff[c] = cur_hyps[i][c] - cur_hyps[j][c]
			}
			sep := false
			for r in 0 ..< mc {
				d := ternary_dot_i64(merged[r], diff[:n_channels])
				if d < 0 {
					d = -d
				}
				if d >= delta_req {
					sep = true
					break
				}
			}
			if !sep {
				return .Refused_Breaks_Current
			}
		}
	}

	// (b) Anti-ossification check: D_seam intact AND >= 1 free morph slot remaining!
	rem_slots := u8(0) if consume_all_slots else cap.free_morph_slots
	if wipe_d_seam || rem_slots == 0 {
		return .Refused_Ossifies_Seam
	}

	// (c) Verify held-out follow-on shift acquires cleanly within remaining reserve morph slots.
	f_ap := compile_aperture_canonical(follow_hyps, follow_classes, n_channels, dead_halo, delta_req, true, 0, int(rem_slots))
	if f_ap.status != .Compiled {
		return .Refused_FollowOn_Failed
	}

	// Commit consolidation: P_t -> W_constructed, reset P_t -> 0, keep D_seam & reserve slots intact!
	for i in 0 ..< mc {
		cap.w_constructed[i] = merged[i]
	}
	cap.w_const_count = u8(mc)
	cap.p_active_count = 0
	cap.p_active = {}
	seam02_seal_mac(cap)
	return .Admitted_Seam_Preserved
}

// Tactile Baptism & Chirality Lock:
//   - Optical reading vs independent tactile kill-experiment.
//   - Agreement promotes Unbaptized_Contingent -> Chirality_Locked (Auth_Proven).
//   - Contradiction (optical mirage) quarantines as Quarantined_Mirage (Belnap .Contested).
seam02_tactile_baptize :: proc(
	cap:            ^Seam02_Capsule,
	optical_sign:   i8,
	tactile_sign:   i8,
	has_touch:      bool,
) -> Baptism_State {
	if cap == nil || seam02_verify_mac(cap) != .Ok {
		return .Quarantined_Mirage
	}
	if !has_touch || optical_sign == 0 || tactile_sign == 0 {
		cap.baptism = .Unbaptized_Contingent
		return cap.baptism
	}
	if (optical_sign > 0) == (tactile_sign > 0) {
		cap.baptism = .Chirality_Locked
	} else {
		cap.baptism = .Quarantined_Mirage
	}
	seam02_seal_mac(cap)
	return cap.baptism
}
