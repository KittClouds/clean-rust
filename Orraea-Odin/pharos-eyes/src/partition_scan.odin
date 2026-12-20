package pharos_eyes

import sub "../../pharos-substrate/src"

@(private)
hash_record_caps :: proc "contextless" (caps: []Evidence_Capture) -> u64 {
	h: u64 = 14695981039346656037
	for c in caps {
		h ~= u64(1 if c.has_value else 0)
		h *= 1099511628211
		h ~= u64(c.raw_start)
		h *= 1099511628211
		h ~= u64(c.raw_end)
		h *= 1099511628211
	}
	return h
}

@(private)
compact_partition_tail :: proc(
	out:                  ^Evidence_Batch,
	rec_start:            int,
	sc:                   ^Eyes_Scratch,
	prev_core_exact_end:  ^u32,
) {
	n := len(out.records)
	if rec_start >= n do return

	write_idx := rec_start
	exact_dropped: u32 = 0
	struct_dropped: u32 = 0
	approx_dropped: u32 = 0

	for ri in rec_start ..< n {
		rec := out.records[ri]
		cap_hash: u64 = 0
		if rec.caps_len > 0 {
			cap_hash = hash_record_caps(out.cap_pool[rec.caps_off : rec.caps_off + u32(rec.caps_len)])
		}
		skey := Seam_Key{
			engine         = rec.engine,
			rule_or_pat_id = rec.rule_or_pat_id,
			raw_start      = rec.raw_start,
			raw_end        = rec.raw_end,
			cap_hash       = cap_hash,
		}

		drop := false
		if stamp, exists := sc.seam_seen[skey]; exists && stamp == sc.seam_stamp {
			drop = true
		} else if rec.engine == .Exact_Aho && rec.raw_start < prev_core_exact_end^ {
			drop = true
		}

		if drop {
			switch rec.engine {
			case .Exact_Aho:          exact_dropped += 1
			case .Structural_Spanner: struct_dropped += 1
			case .Approx_Osa:         approx_dropped += 1
			}
			continue
		}

		sc.seam_seen[skey] = sc.seam_stamp
		if rec.engine == .Exact_Aho && rec.raw_end > prev_core_exact_end^ {
			prev_core_exact_end^ = rec.raw_end
		}
		if write_idx != ri {
			out.records[write_idx] = rec
		}
		write_idx += 1
	}

	if write_idx < n {
		resize(&out.records, write_idx)
		out.diag.exact_hits_emitted -= exact_dropped
		out.diag.struct_hits_emitted -= struct_dropped
		out.diag.approx_hits_emitted -= approx_dropped
	}
}

// Execute Three-Eyes analysis against an immutable Source_Table revision.
// Documents <= force_partition_bytes run directly; larger documents stream across
// pharos-substrate Core_Halo_Partitions with zero uncovered bytes and seam dedup.
eyes_scan_document :: proc(
	gen:                   ^Compiled_Generation,
	st:                    ^sub.Source_Table,
	rev_id:                sub.Rev_Id,
	policy:                Eyes_Policy,
	sc:                    ^Eyes_Scratch,
	out:                   ^Evidence_Batch,
	sub_opt:               ^sub.Structural_Substrate = nil,
	ps_opt:                ^sub.Partition_Set = nil,
	read_policy:           sub.Read_Policy = .Require_Current,
	verify_hash:           bool = false,
	force_partition_bytes: u32 = sub.DEFAULT_CORE_MAX_BYTES,
) -> sub.Resolve_Status {
	evidence_batch_clear(out)
	if gen == nil || st == nil {
		out.diag.source_status = .Unbound
		return .Unbound
	}

	rev, ok := sub.source_get_revision(st, rev_id)
	if !ok {
		out.diag.source_status = .Unbound
		return .Unbound
	}

	full_handle := sub.Text_Handle{
		rev_id     = rev_id,
		start_byte = 0,
		end_byte   = rev.byte_len,
	}
	full_bytes, rstat := sub.resolve_excerpt(st, full_handle, read_policy, verify_hash)
	if rstat != .Ok {
		out.diag.source_status = rstat
		return rstat
	}
	out.diag.source_status = .Ok

	if rev.byte_len == 0 {
		return .Ok
	}

	if rev.byte_len <= force_partition_bytes {
		eyes_scan_slice(gen, full_bytes, 0, rev_id, policy, sc, out, sub_opt, 0, rev.byte_len, false)
		out.diag.partitions_scanned = 1
		sort_evidence_batch_records(out)
		return .Ok
	}

	// Large document path: reuse ps_opt for 0 steady-state allocs, or build locally.
	ps_ptr := ps_opt
	local_ps: sub.Partition_Set
	local_sub: sub.Structural_Substrate
	using_local_ps := false
	using_local_sub := false

	active_sub := sub_opt
	if active_sub == nil {
		local_sub = sub.structural_substrate_init()
		local_sub_sc := sub.substrate_scratch_init()
		_ = sub.parse_structural_substrate(st, rev_id, sub.DEFAULT_CHUNKER_CONFIG, &local_sub_sc, &local_sub)
		sub.substrate_scratch_destroy(&local_sub_sc)
		active_sub = &local_sub
		using_local_sub = true
	}
	defer if using_local_sub do sub.structural_substrate_destroy(&local_sub)

	if ps_ptr == nil {
		local_ps = sub.partition_set_init()
		ps_ptr = &local_ps
		using_local_ps = true
	}
	defer if using_local_ps do sub.partition_set_destroy(&local_ps)

	if ps_ptr.rev_id != rev_id || len(ps_ptr.partitions) == 0 {
		cfg := sub.DEFAULT_PARTITION_CONFIG
		cfg.max_core_bytes = force_partition_bytes
		pstat := sub.partition_document_core_halo(st, rev_id, active_sub, cfg, ps_ptr)
		if pstat != .Ok {
			out.diag.source_status = pstat
			return pstat
		}
	}

	// Reset O(1) seam dedup stamp
	sc.seam_stamp += 1
	if sc.seam_stamp == 0 {
		clear(&sc.seam_seen)
		sc.seam_stamp = 1
	}

	prev_core_exact_end: u32 = 0
	np := len(ps_ptr.partitions)
	for pi in 0 ..< np {
		if out.diag.status == .Incomplete do break

		part := ps_ptr.partitions[pi]
		halo_bytes, hstat := sub.resolve_excerpt(st, part.halo_handle, read_policy, false)
		if hstat != .Ok {
			out.diag.source_status = hstat
			return hstat
		}

		rec_start := len(out.records)
		eyes_scan_slice(
			gen       = gen,
			raw_slice = halo_bytes,
			base_raw  = part.halo_handle.start_byte,
			rev_id    = rev_id,
			policy    = policy,
			sc        = sc,
			out       = out,
			sub_opt   = active_sub,
			core_lo   = part.core_handle.start_byte,
			core_hi   = part.core_handle.end_byte,
			clear_out = false,
		)
		out.diag.partitions_scanned += 1
		compact_partition_tail(out, rec_start, sc, &prev_core_exact_end)
	}

	sort_evidence_batch_records(out)
	return .Ok
}
