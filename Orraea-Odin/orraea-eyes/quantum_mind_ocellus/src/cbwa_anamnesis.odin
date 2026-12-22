package quantum_mind_ocellus

import "core:crypto/sha2"
import "core:fmt"
import "core:os"
import cbwa "../../wave2_bedrock/cbwa-v2/src"
import mnemo "../../wave2_bedrock/mnemosyne-bc01/src"

// ============================================================================
// Blade 5: CBWA v2.5 Heart + Mnemosyne-BC01 a007 Cold-H Spine & ANAMNESIS.
// 1. Demonstrates the Context-Dropping Compression Trap (marginal collapse to 0.50).
// 2. Enforces Revision_Capable_Crystal (capability_loss_mask == 0) via cbwa-v2.5.
// 3. Stages a real disk-paged Cold-H a007 generation (reopen_payload_bytes == 0),
//    selectively pages ONLY the quarantined contextual cluster, re-verifies 600/600
//    dormant episodes under the lifted Pauli operator algebra, and gates promotion
//    through cbwa.proposer_socket_intake + cbwa.authorize_with_radius.
// 4. Also verifies cbwa.reconstitute_from_sealed_generation zero-copy view.
// ============================================================================

@(private)
qm_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0 ..< 8 {
		dst[off + i] = u8(v >> uint(i * 8))
	}
}

@(private)
qm_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0
	for i in 0 ..< 8 {
		v |= u64(src[off + i]) << uint(i * 8)
	}
	return v
}

@(private)
qm_cluster_bit :: #force_inline proc "contextless" (stratum, cluster: u16) -> u64 {
	x := u32(stratum) * 0x9e3779b1 ~ u32(cluster) * 0x85ebca6b
	x = x ~ (x >> 16)
	return u64(1) << (x & 63)
}

@(private)
qm_encode_chunk_summary :: proc "contextless" (dst: []u8, c: ^mnemo.A007_Chunk_Meta) {
	put_u32 :: #force_inline proc "contextless" (b: []u8, at: int, val: u32) {
		for i in 0 ..< 4 {
			b[at + i] = u8(val >> uint(i * 8))
		}
	}
	put_u32(dst, 0, c.gen_index)
	put_u32(dst, 4, c.chunk_index)
	qm_put_u64(dst, 8, c.first_seq)
	put_u32(dst, 16, c.record_count)
	put_u32(dst, 20, c.payload_len)
	qm_put_u64(dst, 24, c.cluster_bloom)
}

@(private)
qm_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	v: u32 = 0
	for i in 0 ..< 4 {
		v |= u32(src[off + i]) << uint(i * 8)
	}
	return v
}

@(private)
qm_sha256 :: proc(bytes: []u8) -> (d: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(bytes) > 0 {
		sha2.update(&ctx, bytes)
	}
	sha2.final(&ctx, d[:])
	return
}

// Demonstrates the Context-Dropping Compression Trap on Peres-Mermin:
// Dropping context_id collapses every single variable's marginal P(v=1) to exactly 0.50!
check_context_dropping_trap :: proc "contextless" () -> (marginal_all_half: bool, max_dev: f64) {
	// Peres-Mermin has 9 variables in 6 contexts of 3. In each context of parity p,
	// uniform distribution over the 4 valid triples gives P(v=1) = 2/4 = 0.50 for every v.
	sys, _ := make_peres_mermin_system()
	max_dev = 0.0
	for v in 0 ..< int(sys.n_vars) {
		ctx_count := 0
		p_sum: f64 = 0.0
		for ci in 0 ..< int(sys.n_ctx) {
			if ((sys.rows[ci] >> u64(v)) & 1) == 0 {
				continue
			}
			// Enumerate all 2^3 = 8 outcomes on context ci of size 3
			valid_n := 0
			v_ones := 0
			for out in 0 ..< 8 {
				par := u8(((out >> 0) ~ (out >> 1) ~ (out >> 2)) & 1)
				if par == (sys.rhs[ci] & 1) {
					valid_n += 1
					// Find v's local position in context ci
					pos := 0
					for u in 0 ..< v {
						if ((sys.rows[ci] >> u64(u)) & 1) != 0 {
							pos += 1
						}
					}
					if ((out >> uint(pos)) & 1) != 0 {
						v_ones += 1
					}
				}
			}
			p_sum += f64(v_ones) / f64(valid_n)
			ctx_count += 1
		}
		marg := p_sum / f64(ctx_count)
		dev := marg - 0.5
		if dev < 0.0 {
			dev = -dev
		}
		if dev > max_dev {
			max_dev = dev
		}
	}
	return max_dev == 0.0, max_dev
}

@(private)
make_pm_episode_record :: proc "contextless" (seq: u64, stratum, cluster: u16, ctx_idx: u64, row_mask: u64, parity: u64) -> mnemo.A006_V2_Record {
	r := mnemo.A006_V2_Record{
		seq        = seq,
		kind       = mnemo.A006_V2_KIND_HMM,
		stratum_id = stratum,
		cluster_id = cluster,
		body_len   = 32, // 8 + 3 * 8
	}
	r.body[0] = 3
	// All u64 words in HMM body must be non-zero per a006_record_validate.
	qm_put_u64(r.body[:], 8, ctx_idx + 1)
	qm_put_u64(r.body[:], 16, row_mask)
	qm_put_u64(r.body[:], 24, parity + 1)
	return r
}

// Runs the complete CBWA v2.5 + Mnemosyne-BC01 a007 Cold-H ANAMNESIS protocol
// on disk inside `cold_dir`, returning full verifiable receipt metrics.
run_cbwa_anamnesis_protocol :: proc(cold_dir: string, allocator := context.allocator) -> Anamnesis_Receipt {
	rcpt: Anamnesis_Receipt
	defer free_all(context.temp_allocator)

	// 1. Context-Dropping Trap + Read_Only_Summary refusal via real cbwa-v2.5
	trap_ok, _ := check_context_dropping_trap()
	rcpt.marginal_collapsed_to_half = trap_ok

	sys, pm_ops := make_peres_mermin_system()
	lossy_triage := triage_context_system(&sys, true)
	non_zero_d := [32]u8{}
	non_zero_d[0] = 0xAB
	lossy_contract := cbwa.Continuation_Contract{
		gen_id               = 1,
		contract_tier        = .Read_Only_Summary,
		capability_loss_mask = cbwa.CAP_LOSS_ALL,
		model_summary_digest = non_zero_d,
	}
	zero_d: [32]u8
	lossy_env, l_verdict := cbwa.seal_generation_envelope(lossy_contract, 0, zero_d)
	handoff_lossy := cbwa.verify_gen_chain_handoff(&lossy_env, .Revision_Capable_Crystal, 0, zero_d)
	rcpt.lossy_refused = (lossy_triage.verdict == .Refused_Lossy_Summary) &&
		(l_verdict == .Ok) && (handoff_lossy == .Capability_Insufficient)

	// 2. Stage real Cold-H a007 generation on disk:
	//    - Cluster (7, 42): 600 dormant Peres-Mermin episodes (100 per context)
	//    - Distractor clusters (9, c): 1200 unrelated episodes with non-colliding bloom bits
	if os.exists(cold_dir) {
		_ = os.remove_all(cold_dir)
	}
	if os.make_directory_all(cold_dir) != nil {
		return rcpt
	}

	CTX_STRATUM :: u16(7)
	CTX_CLUSTER :: u16(42)
	target_bit := qm_cluster_bit(CTX_STRATUM, CTX_CLUSTER)
	DIST_STRATUM :: u16(9)

	// Build 1200 distractor records first, then 600 Peres-Mermin records (1800 total across many 1024 B chunks).
	// Placing distractors in clusters with non-colliding bloom bits guarantees clean selective paging.
	total_recs :: 1800
	pm_recs :: 600
	dist_recs :: 1200
	records := make([]mnemo.A006_V2_Record, total_recs, allocator)
	defer delete(records, allocator)

	dist_cluster_ids: [32]u16
	dc_count := 0
	for cid in u16(1) ..< 500 {
		if (qm_cluster_bit(DIST_STRATUM, cid) & target_bit) == 0 {
			dist_cluster_ids[dc_count] = cid
			dc_count += 1
			if dc_count >= 32 {
				break
			}
		}
	}

	seq: u64 = 0
	for i in 0 ..< dist_recs {
		cid := dist_cluster_ids[(i / 40) % dc_count]
		records[i] = make_pm_episode_record(seq, DIST_STRATUM, cid, 0, 0x1000 + u64(i), 0)
		seq += 1
	}
	for i in 0 ..< pm_recs {
		ci := i % 6
		records[dist_recs + i] = make_pm_episode_record(seq, CTX_STRATUM, CTX_CLUSTER, u64(ci), sys.rows[ci], u64(sys.rhs[ci]))
		seq += 1
	}

	// Pass 1: provisional Cold-H image to compute exact chunk summaries + frontier digest.
	prov := mnemo.a006_v2_build_cold_image(records, 1, 0, zero_d, zero_d, 1024, allocator)
	if prov.status != .Ok {
		if len(prov.bytes) > 0 {
			delete(prov.bytes, allocator)
		}
		return rcpt
	}
	chunk_count := int(qm_get_u32(prov.bytes, 24))
	chunks := make([]mnemo.A007_Chunk_Meta, chunk_count, allocator)
	defer delete(chunks, allocator)

	pos := mnemo.FILE_HEADER_BYTES + mnemo.ENVELOPE_BYTES
	seen: u32 = 0
	for ci in 0 ..< chunk_count {
		h := prov.bytes[pos : pos + mnemo.CHUNK_HEADER_BYTES]
		plen := qm_get_u32(h, 16)
		rc := qm_get_u32(h, 12)
		c := &chunks[ci]
		c.gen_index = 0
		c.chunk_index = u32(ci)
		c.first_seq = u64(seen)
		c.record_count = rc
		c.payload_len = plen
		c.offset = u64(pos)
		copy(c.digest[:], h[24:56])
		payload := prov.bytes[pos + mnemo.CHUNK_HEADER_BYTES : pos + mnemo.CHUNK_HEADER_BYTES + int(plen)]
		at := 0
		for at < len(payload) {
			rec, n, s := mnemo.a006_v2_decode_record(payload[at:])
			if s != .Ok || n <= 0 {
				delete(prov.bytes, allocator)
				return rcpt
			}
			c.cluster_bloom |= qm_cluster_bit(rec.stratum_id, rec.cluster_id)
			at += n
		}
		seen += rc
		pos += mnemo.CHUNK_HEADER_BYTES + int(plen)
	}
	delete(prov.bytes, allocator)

	summary := make([]u8, chunk_count * mnemo.A007_MANIFEST_CHUNK_BYTES, allocator)
	defer delete(summary, allocator)
	for ci in 0 ..< chunk_count {
		qm_encode_chunk_summary(summary[ci * mnemo.A007_MANIFEST_CHUNK_BYTES : (ci + 1) * mnemo.A007_MANIFEST_CHUNK_BYTES], &chunks[ci])
	}
	frontier := qm_sha256(summary)

	// Pass 2: final sealed Cold-H image bound to frontier digest.
	built := mnemo.a006_v2_build_cold_image(records, 1, 0, zero_d, frontier, 1024, allocator)
	if built.status != .Ok {
		if len(built.bytes) > 0 {
			delete(built.bytes, allocator)
		}
		return rcpt
	}
	defer delete(built.bytes, allocator)

	handoff_ok := cbwa.verify_gen_chain_handoff(&built.envelope, .Revision_Capable_Crystal, 0, zero_d)
	rcpt.envelope_handoff_ok = (handoff_ok == .Ok)

	gen_path := fmt.tprintf("%s\\gen_0000.cold_H.bin", cold_dir)
	if os.write_entire_file(gen_path, built.bytes) != nil {
		return rcpt
	}
	gen_meta := [1]mnemo.A007_Gen_Meta{
		{
			gen_id           = 1,
			first_seq        = 0,
			record_count     = total_recs,
			chunk_count      = u32(chunk_count),
			file_bytes       = u64(len(built.bytes)),
			chunk_start      = 0,
			_envelope_digest = built.envelope.envelope_digest,
		},
	}
	manifest, ms := mnemo.a007_manifest_build(gen_meta[:], chunks, total_recs, allocator)
	if ms != .None {
		return rcpt
	}
	defer delete(manifest, allocator)
	manifest_path := fmt.tprintf("%s\\MANIFEST.active", cold_dir)
	if os.write_entire_file(manifest_path, manifest) != nil {
		return rcpt
	}

	// 3. Reopen via real Mnemosyne a007 paged reader and verify reopen_payload_bytes == 0!
	reader: mnemo.A007_Paged_Reader
	if mnemo.a007_paged_open(&reader, cold_dir, 4, .Buffered_OS_Cached, allocator) != .None {
		return rcpt
	}
	defer mnemo.a007_paged_close(&reader)
	rcpt.cold_h_opened = true
	rcpt.reopen_payload_bytes = reader.telemetry.reopen_payload_bytes
	rcpt.chunks_total = u32(chunk_count)

	// 4. ANAMNESIS: synthesize/verify 2-qubit Pauli lift, page ONLY cluster (7, 42),
	//    and re-verify every dormant episode under the lifted operator algebra!
	scratch := make([]mnemo.A006_V2_Record, pm_recs + 16, allocator)
	defer delete(scratch, allocator)
	got_count, ch_read, ch_skip, col_status := mnemo.a007_paged_collect_cluster(
		&reader, CTX_STRATUM, CTX_CLUSTER, seq, scratch,
	)
	if col_status != .None {
		return rcpt
	}
	rcpt.chunks_read = ch_read
	rcpt.chunks_skipped = ch_skip
	rcpt.episodes_reconstituted = u32(got_count)

	ok_ep: u32 = 0
	bad_ep: u32 = 0
	for i in 0 ..< got_count {
		rec := &scratch[i]
		row_mask := qm_get_u64(rec.body[:], 16)
		par := u8(qm_get_u64(rec.body[:], 24) - 1)
		single_row := [1]u64{row_mask}
		single_rhs := [1]u8{par}
		chk := verify_pauli_lift(pm_ops[:], single_row[:], single_rhs[:])
		if chk.ok {
			ok_ep += 1
		} else {
			bad_ep += 1
		}
	}
	rcpt.episodes_verified_lifted = ok_ep
	rcpt.episodes_failed_lifted = bad_ep

	// 5. Verify CBWA zero-copy selective_reconstitute_history view on the sealed generation
	cbwa_blob_str := "PM-LIFT-EPISODE-0001"
	cbwa_blob := transmute([]u8)cbwa_blob_str
	cbwa_recs := [1]cbwa.Cold_History_Record{
		{
			event_id      = 1001,
			causal_height = 1,
			offset        = 0,
			byte_count    = u32(len(cbwa_blob)),
			digest        = qm_sha256(cbwa_blob),
		},
	}
	cbwa_crystal := cbwa.Cold_History_Crystal_View{
		gen_id         = 1,
		archive_digest = qm_sha256(cbwa_blob),
		bytes          = cbwa_blob,
		records        = cbwa_recs[:],
	}
	cbwa_contract := cbwa.Continuation_Contract{
		gen_id              = 1,
		contract_tier       = .Revision_Capable_Crystal,
		capability_loss_mask = 0,
		event_count         = 1,
		cold_history_digest = cbwa_crystal.archive_digest,
	}
	cbwa_env, c_err := cbwa.seal_generation_envelope(cbwa_contract, 0, zero_d)
	if c_err == .Ok {
		ids := [1]u64{1001}
		out_views: [1]cbwa.History_Record_View
		w_cnt, r_st := cbwa.reconstitute_from_sealed_generation(&cbwa_env, &cbwa_crystal, ids[:], out_views[:])
		rcpt.zero_copy_cbwa_ok = (r_st == .Ok && w_cnt == 1 && string(out_views[0].bytes) == "PM-LIFT-EPISODE-0001")
	}

	// 6. Gate lifted-rule promotion through cbwa.proposer_socket_intake + authorize_with_radius
	cs := cbwa.cond_state_init(4, allocator)
	defer cbwa.cond_state_destroy(&cs)
	reg := cbwa.law_registry_init(allocator)
	defer cbwa.law_registry_destroy(&reg)
	origins := cbwa.origin_trust_init(allocator)
	defer cbwa.origin_trust_destroy(&origins)
	receipts := cbwa.proposal_receipts_init(allocator)
	defer cbwa.proposal_receipts_destroy(&receipts)

	psi := cbwa.f_var(&cs, 0)
	guard := cbwa.f_var(&cs, 1)
	prop := cbwa.Untrusted_Law_Proposal{
		source_id      = 77,
		proposal_id    = 1,
		support_psi    = cbwa.Formula_Id(psi),
		guard_psi      = cbwa.Formula_Id(guard),
		guard_mask     = 0x01,
		collapsed_mask = 0x00,
		measure_before = 10,
		measure_after  = 3,
		acq_cost       = 1,
		attempt_cost   = 1,
		admission_cost = 1,
	}
	intake := cbwa.proposer_socket_intake(&reg, &cs, &origins, &receipts, 77, prop)
	rcpt.proposer_accepted = (intake.status == .Accepted)

	mission_cap := cbwa.Irreversibility_Radius{undo_cost = 100, undo_window_ticks = 100, escaped_microbits_lower = 0, escaped_microbits_upper = 0}
	sandbox_cap := cbwa.Irreversibility_Radius{undo_cost = 10, undo_window_ticks = 50, escaped_microbits_lower = 0, escaped_microbits_upper = 0}
	small_r     := cbwa.Irreversibility_Radius{undo_cost = 5, undo_window_ticks = 100, escaped_microbits_lower = 0, escaped_microbits_upper = 0}
	big_r       := cbwa.Irreversibility_Radius{undo_cost = 500, undo_window_ticks = 100, escaped_microbits_lower = 0, escaped_microbits_upper = 0}
	empty_probe := cbwa.Probe_Plan{}

	rcpt.radius_allowed_committed = cbwa.authorize_with_radius(.Auth_Proven, small_r, mission_cap, sandbox_cap, empty_probe, false).decision == .Allow_Committed
	rcpt.radius_blocked_secret    = cbwa.authorize_with_radius(.Auth_Proven, small_r, mission_cap, sandbox_cap, empty_probe, true).decision == .Refuse_Secret_Disclosure
	rcpt.radius_blocked_exceeded  = cbwa.authorize_with_radius(.Auth_Proven, big_r, mission_cap, sandbox_cap, empty_probe, false).decision == .Refuse_Irreversibility_Exceeded

	return rcpt
}
