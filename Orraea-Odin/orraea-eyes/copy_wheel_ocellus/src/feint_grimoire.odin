package copy_wheel_ocellus

import "core:crypto/sha2"
import "core:fmt"
import "core:os"
import cbwa "../../wave2_bedrock/cbwa-v2/src"
import mnemo "../../wave2_bedrock/mnemosyne-bc01/src"

// ============================================================================
// Blade 4: Live Streaming Anti-Feint (Wolf) Firewall + Disk-Paged
// Mnemosyne-BC01 a007 Cold-H Playbook Grimoire (A -> B -> A Fast Recall).
// ============================================================================

@(private)
cw_put_u32_le :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	for i in 0 ..< 4 {
		dst[off + i] = u8(v >> uint(i * 8))
	}
}

@(private)
cw_put_u64_le :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0 ..< 8 {
		dst[off + i] = u8(v >> uint(i * 8))
	}
}

@(private)
cw_get_u32_le :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	v: u32 = 0
	for i in 0 ..< 4 {
		v |= u32(src[off + i]) << uint(i * 8)
	}
	return v
}

@(private)
cw_get_u64_le :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0
	for i in 0 ..< 8 {
		v |= u64(src[off + i]) << uint(i * 8)
	}
	return v
}

@(private)
cw_cluster_bit :: #force_inline proc "contextless" (stratum, cluster: u16) -> u64 {
	x := u32(stratum) * 0x9e3779b1 ~ u32(cluster) * 0x85ebca6b
	x = x ~ (x >> 16)
	return u64(1) << (x & 63)
}

@(private)
cw_encode_chunk_summary :: proc "contextless" (dst: []u8, c: ^mnemo.A007_Chunk_Meta) {
	cw_put_u32_le(dst, 0, c.gen_index)
	cw_put_u32_le(dst, 4, c.chunk_index)
	cw_put_u64_le(dst, 8, c.first_seq)
	cw_put_u32_le(dst, 16, c.record_count)
	cw_put_u32_le(dst, 20, c.payload_len)
	cw_put_u64_le(dst, 24, c.cluster_bloom)
}

@(private)
cw_sha256 :: proc(bytes: []u8) -> (d: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(bytes) > 0 {
		sha2.update(&ctx, bytes)
	}
	sha2.final(&ctx, d[:])
	return
}

@(private)
pack_playbook_record :: proc "contextless" (seq: u64, stratum, cluster: u16, law: ^Crt_Rational_Result) -> mnemo.A006_V2_Record {
	L := int(law.degree)
	// Store (denom, biased a_1..a_L) as strictly nonzero u64 words per a006_record_validate.
	bias :: i128(1 << 40)
	r := mnemo.A006_V2_Record{
		seq        = seq,
		kind       = mnemo.A006_V2_KIND_HMM,
		stratum_id = stratum,
		cluster_id = cluster,
		body_len   = u16(8 + (L + 1) * 8),
	}
	r.body[0] = u8(L + 1)
	cw_put_u64_le(r.body[:], 8, u64(law.denom))
	for k in 0 ..< L {
		cw_put_u64_le(r.body[:], 16 + k * 8, u64(law.coeffs[k] + bias))
	}
	return r
}

@(private)
unpack_playbook_record :: proc "contextless" (r: ^mnemo.A006_V2_Record) -> (denom: i128, coeffs: [MAX_CW_DEG]i128, deg: int) {
	bias :: i128(1 << 40)
	cnt := int(r.body[0])
	deg = cnt - 1
	denom = i128(cw_get_u64_le(r.body[:], 8))
	for k in 0 ..< deg {
		coeffs[k] = i128(cw_get_u64_le(r.body[:], 16 + k * 8)) - bias
	}
	return
}

// Runs the complete A[0..19] -> B[20..44] -> A[45..64] anti-feint + real disk-paged
// Mnemosyne a007 Cold-H Grimoire recall scenario.
run_feint_grimoire_protocol :: proc(cold_dir: string, allocator := context.allocator) -> Grimoire_Trace_Receipt {
	rcpt := Grimoire_Trace_Receipt{
		fresh_a_lock_tick = -1, feint_1_tick = -1,
		fresh_b_lock_tick = -1, feint_2_tick = -1,
		recall_a_tick = -1,
	}
	defer free_all(context.temp_allocator)

	// 1. Refuse Read_Only_Summary via cbwa-v2.5
	zero_d: [32]u8
	nz_d: [32]u8
	nz_d[0] = 0x55
	lc := cbwa.Continuation_Contract{
		gen_id = 1, contract_tier = .Read_Only_Summary,
		capability_loss_mask = cbwa.CAP_LOSS_ALL, model_summary_digest = nz_d,
	}
	le, l_ok := cbwa.seal_generation_envelope(lc, 0, zero_d)
	rcpt.lossy_refused = (l_ok == .Ok) && (cbwa.verify_gen_chain_handoff(&le, .Revision_Capable_Crystal, 0, zero_d) == .Capability_Insufficient)

	// 2. Build the exact 65-tick A -> B -> A stream (identical to Pass 3 proof!)
	stream: [65]i128
	stream[0] = 100; stream[1] = 107; stream[2] = 100
	for t := 3; t < 20; t += 1 {
		stream[t] = stream[t - 1] - stream[t - 2] + stream[t - 3]
	}
	stream[20] = 210; stream[21] = 230; stream[22] = 215; stream[23] = 200
	for t := 24; t < 45; t += 1 {
		stream[t] = stream[t - 4]
	}
	stream[45] = 100; stream[46] = 107; stream[47] = 100
	for t := 48; t < 65; t += 1 {
		stream[t] = stream[t - 1] - stream[t - 2] + stream[t - 3]
	}

	// 3. Stage real Cold-H a007 directory when first feint happens, then reopen to recall!
	if os.exists(cold_dir) {
		_ = os.remove_all(cold_dir)
	}
	if os.make_directory_all(cold_dir) != nil {
		return rcpt
	}

	locked := false
	active: Crt_Rational_Result
	active_id := 0
	buf: [MAX_CW_LEN]i128
	buf_len := 0
	archived_count := 0
	archived_a: Crt_Rational_Result
	archived_b: Crt_Rational_Result
	streak_a := 0
	streak_b := 0
	K_CONFIRM :: 3
	K_RECALL :: 3

	stage_cold_h_grimoire :: proc(cold_dir: string, law_a: ^Crt_Rational_Result, allocator := context.allocator) -> (opened: bool, reopen_pay: u64, total: u32, read: u32, skipped: u32, env_ok: bool, recalled: Crt_Rational_Result) {
		zero_d: [32]u8
		GRIM_STRATUM :: u16(3)
		GRIM_CLUSTER :: u16(7)
		DIST_STRATUM :: u16(13)
		tbit := cw_cluster_bit(GRIM_STRATUM, GRIM_CLUSTER)
		dist_ids: [32]u16
		dc := 0
		for cid in u16(1) ..< 500 {
			if (cw_cluster_bit(DIST_STRATUM, cid) & tbit) == 0 {
				dist_ids[dc] = cid
				dc += 1
				if dc >= 32 {
					break
				}
			}
		}
		dummy := Crt_Rational_Result{degree = 2, denom = 1}
		dummy.coeffs[0] = 1; dummy.coeffs[1] = 1
		recs := make([]mnemo.A006_V2_Record, 601, allocator)
		defer delete(recs, allocator)
		for i in 0 ..< 600 {
			recs[i] = pack_playbook_record(u64(i), DIST_STRATUM, dist_ids[(i / 25) % dc], &dummy)
		}
		recs[600] = pack_playbook_record(600, GRIM_STRATUM, GRIM_CLUSTER, law_a)

		prov := mnemo.a006_v2_build_cold_image(recs, 1, 0, zero_d, zero_d, 1024, allocator)
		if prov.status != .Ok {
			if len(prov.bytes) > 0 {
				delete(prov.bytes, allocator)
			}
			return
		}
		cc := int(cw_get_u32_le(prov.bytes, 24))
		chunks := make([]mnemo.A007_Chunk_Meta, cc, allocator)
		defer delete(chunks, allocator)
		pos := mnemo.FILE_HEADER_BYTES + mnemo.ENVELOPE_BYTES
		seen: u32 = 0
		for ci in 0 ..< cc {
			h := prov.bytes[pos : pos + mnemo.CHUNK_HEADER_BYTES]
			plen := cw_get_u32_le(h, 16)
			rc := cw_get_u32_le(h, 12)
			c := &chunks[ci]
			c.gen_index = 0; c.chunk_index = u32(ci); c.first_seq = u64(seen)
			c.record_count = rc; c.payload_len = plen; c.offset = u64(pos)
			copy(c.digest[:], h[24:56])
			payload := prov.bytes[pos + mnemo.CHUNK_HEADER_BYTES : pos + mnemo.CHUNK_HEADER_BYTES + int(plen)]
			at := 0
			for at < len(payload) {
				rr, n, s := mnemo.a006_v2_decode_record(payload[at:])
				if s != .Ok || n <= 0 {
					delete(prov.bytes, allocator)
					return
				}
				c.cluster_bloom |= cw_cluster_bit(rr.stratum_id, rr.cluster_id)
				at += n
			}
			seen += rc
			pos += mnemo.CHUNK_HEADER_BYTES + int(plen)
		}
		delete(prov.bytes, allocator)

		summary := make([]u8, cc * mnemo.A007_MANIFEST_CHUNK_BYTES, allocator)
		defer delete(summary, allocator)
		for ci in 0 ..< cc {
			cw_encode_chunk_summary(summary[ci * mnemo.A007_MANIFEST_CHUNK_BYTES : (ci + 1) * mnemo.A007_MANIFEST_CHUNK_BYTES], &chunks[ci])
		}
		frontier := cw_sha256(summary)
		built := mnemo.a006_v2_build_cold_image(recs, 1, 0, zero_d, frontier, 1024, allocator)
		if built.status != .Ok {
			if len(built.bytes) > 0 {
				delete(built.bytes, allocator)
			}
			return
		}
		defer delete(built.bytes, allocator)
		env_ok = (cbwa.verify_gen_chain_handoff(&built.envelope, .Revision_Capable_Crystal, 0, zero_d) == .Ok)

		if os.write_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", cold_dir), built.bytes) != nil {
			return
		}
		gm := [1]mnemo.A007_Gen_Meta{{
			gen_id = 1, first_seq = 0, record_count = 601, chunk_count = u32(cc),
			file_bytes = u64(len(built.bytes)), chunk_start = 0, _envelope_digest = built.envelope.envelope_digest,
		}}
		man, ms := mnemo.a007_manifest_build(gm[:], chunks, 601, allocator)
		if ms != .None {
			return
		}
		defer delete(man, allocator)
		if os.write_entire_file(fmt.tprintf("%s\\MANIFEST.active", cold_dir), man) != nil {
			return
		}
		reader: mnemo.A007_Paged_Reader
		if mnemo.a007_paged_open(&reader, cold_dir, 4, .Buffered_OS_Cached, allocator) != .None {
			return
		}
		defer mnemo.a007_paged_close(&reader)
		opened = true
		reopen_pay = reader.telemetry.reopen_payload_bytes
		total = u32(cc)
		scratch: [8]mnemo.A006_V2_Record
		gn, cr, cs, st := mnemo.a007_paged_collect_cluster(&reader, GRIM_STRATUM, GRIM_CLUSTER, 601, scratch[:])
		if st != .None || gn != 1 {
			return
		}
		read = cr
		skipped = cs
		d, cf, deg := unpack_playbook_record(&scratch[0])
		recalled = Crt_Rational_Result{verdict = .Playbook_Recalled_Grimoire, degree = u8(deg), denom = d, coeffs = cf}
		return
	}

	for t in 0 ..< 65 {
		val := stream[t]
		if locked {
			pred, ok_p := eval_rational_one_step(buf[:buf_len], active.denom, active.coeffs[:active.degree])
			if !ok_p || pred != val {
				if rcpt.feint_1_tick < 0 {
					rcpt.feint_1_tick = i32(t)
					rcpt.feint_1_expected = pred
					rcpt.feint_1_observed = val
					archived_a = active
					archived_count = 1
				} else if rcpt.feint_2_tick < 0 {
					rcpt.feint_2_tick = i32(t)
					rcpt.feint_2_expected = pred
					rcpt.feint_2_observed = val
					archived_b = active
					archived_count = 2
					// Page Playbook A back from Cold-H a007 on regime B break!
					opened, rp, tot, rd, sk, eok, rec_a := stage_cold_h_grimoire(cold_dir, &archived_a, allocator)
					rcpt.cold_h_opened = opened
					rcpt.reopen_payload_bytes = rp
					rcpt.chunks_total = tot
					rcpt.chunks_read = rd
					rcpt.chunks_skipped = sk
					rcpt.envelope_handoff_ok = eok
					if opened {
						archived_a = rec_a
					}
				}
				locked = false
				buf_len = 1
				buf[0] = val
				streak_a = 0
				streak_b = 0
				continue
			}
			buf[buf_len] = val
			buf_len += 1
			continue
		}

		// Acquiring state
		buf[buf_len] = val
		buf_len += 1

		// Check Dormant Grimoire first!
		if archived_count >= 1 && buf_len > int(archived_a.degree) {
			pa, oka := eval_rational_one_step(buf[:buf_len - 1], archived_a.denom, archived_a.coeffs[:archived_a.degree])
			if oka && pa == val {
				streak_a += 1
				if streak_a >= K_RECALL {
					active = archived_a
					active_id = 1
					locked = true
					rcpt.recall_a_tick = i32(t)
					rcpt.recall_a_len = u32(buf_len)
					continue
				}
			} else {
				streak_a = 0
			}
		}
		if archived_count >= 2 && buf_len > int(archived_b.degree) {
			pb, okb := eval_rational_one_step(buf[:buf_len - 1], archived_b.denom, archived_b.coeffs[:archived_b.degree])
			if okb && pb == val {
				streak_b += 1
			} else {
				streak_b = 0
			}
		}

		// Fresh CRT-BM acquisition
		res := steal_rational_crt_bm(buf[:buf_len], 6, K_CONFIRM)
		if res.verdict == .Playbook_Locked_Rational {
			active = res
			locked = true
			if rcpt.fresh_a_lock_tick < 0 {
				active_id = 1
				rcpt.fresh_a_lock_tick = i32(t)
				rcpt.fresh_a_len = u32(buf_len)
			} else if rcpt.fresh_b_lock_tick < 0 {
				active_id = 2
				rcpt.fresh_b_lock_tick = i32(t)
				rcpt.fresh_b_len = u32(buf_len)
			}
		}
	}
	_ = active_id
	return rcpt
}
