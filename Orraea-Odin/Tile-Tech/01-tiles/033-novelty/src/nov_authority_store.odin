package novelty

import "core:fmt"
import "core:mem"
import "core:os"
import "core:sys/windows"
import cbwa "root:cbwa-v2/src"
import mn "root:mnemosyne-bc01/src"

// ============================================================================
// Authoritative Store, OS Lock, Atomic Head CAS, Monotone Incarnation Fence,
// Fork/Rollback & Whole-Organism Cold-H 0x00020500 (Sections 2 & 6 Work Order)
// Zero floats, zero `do`.
// ============================================================================

NOV_HEAD_MAGIC    :: u32(0x4E48_4431) // "NHD1"
NOV_STORE_MAX_RECS:: 64

Authority_Error :: enum u8 {
	None                 = 0,
	Lock_Held_By_Other   = 1,
	Duplicate_Genesis    = 2,
	Stale_Writer_Fenced  = 3,
	Counter_Exhausted    = 4,
	Ambiguous_Head       = 5,
	Fork_Cannot_Commit   = 6,
	Corrupt_Head         = 7,
	Wrong_Schema         = 8,
	Incompatible_Payload = 9,
	Partial_Commit       = 10,
	Io_Failed            = 11,
	Cold_H_Verify_Failed = 12,
}

// 64 B atomic head descriptor persisted under authoritative store
Nov_Head_64 :: struct #align(64) {
	magic:            u32,
	abi_version:      u32,
	schema_version:   u32,
	incarnation:      u32, // persistent monotone writer fence!
	authority_epoch:  u64,
	tick:             u64,
	identity_hash:    u64,
	state_digest:     u64,
	cold_digest_lo:   u64,
	journal_seq:      u32,
	crc32:            u32,
}
#assert(size_of(Nov_Head_64) == 64)

// Append-only recovery / rollback journal entry (32 B)
Nov_Journal_32 :: struct {
	seq:                u32,
	kind:               u8, // 1=GENESIS, 2=COMMIT, 3=ROLLBACK_RECOVERY, 4=FENCE
	reserved0:          [3]u8,
	incarnation:        u32,
	abandoned_branch_id:u32,
	epoch:              u64,
	state_digest:       u64,
}
#assert(size_of(Nov_Journal_32) == 32)

Nov_Authority_Lock :: struct {
	handle:     windows.HANDLE,
	locked:     bool,
	store_dir:  string,
	incarnation:u32,
}

Nov_Cold_Result :: struct {
	ok:                        bool,
	err:                       Authority_Error,
	envelope_abi:              u32,
	horizon:                   u32,
	record_count:              u32,
	incarnation_written:       u32,
	incarnation_reopened:      u32,
	reopen_payload_bytes:      u64,
	reopen_payload_sha_checks: u64,
	max_live_handles:          u32,
	archive_bytes:             u64,
	digest_hex:                [64]u8,
}

@(private)
na_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	dst[off] = u8(v); dst[off + 1] = u8(v >> 8); dst[off + 2] = u8(v >> 16); dst[off + 3] = u8(v >> 24)
}
@(private)
na_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0 ..< 8 { dst[off + i] = u8(v >> uint(i * 8)) }
}
@(private)
na_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) | (u32(src[off + 1]) << 8) | (u32(src[off + 2]) << 16) | (u32(src[off + 3]) << 24)
}
@(private)
na_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0
	for i in 0 ..< 8 { v |= u64(src[off + i]) << uint(i * 8) }
	return v
}
@(private)
na_cbit :: #force_inline proc "contextless" (stratum, cluster: u16) -> u64 {
	x := u32(stratum) * 0x9e3779b1 ~ u32(cluster) * 0x85ebca6b
	x = x ~ (x >> 16)
	return u64(1) << (x & 63)
}

nov_head_seal_crc :: proc "contextless" (h: ^Nov_Head_64) {
	raw := ([^]u8)(h)[:60]
	h.crc32 = nov_crc32_bytes(raw)
}

nov_head_verify :: proc "contextless" (h: ^Nov_Head_64) -> Authority_Error {
	if h.magic != NOV_HEAD_MAGIC { return .Corrupt_Head }
	if h.abi_version != NOV_ABI_VERSION || h.schema_version != NOV_SCHEMA_VERSION { return .Wrong_Schema }
	raw := ([^]u8)(h)[:60]
	if h.crc32 != nov_crc32_bytes(raw) { return .Corrupt_Head }
	return .None
}

// Exclusive non-blocking OS file lock via Win32 CreateFileW + LockFileEx!
nov_store_acquire_lock :: proc(store_dir: string) -> (lk: Nov_Authority_Lock, err: Authority_Error) {
	if os.make_directory_all(store_dir) != nil { return lk, .Io_Failed }
	lock_path := fmt.tprintf("%s\\authority.lock", store_dir)
	wpath := windows.utf8_to_wstring(lock_path)
	h := windows.CreateFileW(
		wpath,
		windows.GENERIC_READ | windows.GENERIC_WRITE,
		windows.FILE_SHARE_READ | windows.FILE_SHARE_WRITE,
		nil,
		windows.OPEN_ALWAYS,
		windows.FILE_ATTRIBUTE_NORMAL,
		nil,
	)
	if h == windows.INVALID_HANDLE_VALUE { return lk, .Io_Failed }
	ov: windows.OVERLAPPED
	flags := u32(windows.LOCKFILE_EXCLUSIVE_LOCK | windows.LOCKFILE_FAIL_IMMEDIATELY)
	if !windows.LockFileEx(h, flags, 0, 1, 0, &ov) {
		windows.CloseHandle(h)
		return lk, .Lock_Held_By_Other
	}
	lk.handle = h
	lk.locked = true
	lk.store_dir = store_dir
	return lk, .None
}

nov_store_release_lock :: proc(lk: ^Nov_Authority_Lock) {
	if !lk.locked { return }
	ov: windows.OVERLAPPED
	_ = windows.UnlockFileEx(lk.handle, 0, 1, 0, &ov)
	windows.CloseHandle(lk.handle)
	lk.locked = false
	lk.handle = nil
}

nov_store_read_head :: proc(store_dir: string) -> (h: Nov_Head_64, exists: bool, err: Authority_Error) {
	// Refuse ambiguous dual heads (e.g. stray head.alt.bin left by split-brain)!
	alt_path := fmt.tprintf("%s\\head.alt.bin", store_dir)
	if os.exists(alt_path) { return h, true, .Ambiguous_Head }
	// Refuse partial commit marker (torn head.tmp.bin with no completed CAS)!
	tmp_path := fmt.tprintf("%s\\head.partial.tmp", store_dir)
	if os.exists(tmp_path) { return h, true, .Partial_Commit }

	head_path := fmt.tprintf("%s\\head.bin", store_dir)
	if !os.exists(head_path) { return h, false, .None }
	data, rerr := os.read_entire_file(head_path, context.allocator)
	if rerr != nil { return h, true, .Io_Failed }
	defer delete(data)
	if len(data) != size_of(Nov_Head_64) { return h, true, .Incompatible_Payload }
	mem.copy(&h, raw_data(data), size_of(Nov_Head_64))
	verr := nov_head_verify(&h)
	return h, true, verr
}

// Atomic head CAS under OS lock: writes head.cas.tmp -> MoveFileExW replace!
nov_store_cas_head :: proc(lk: ^Nov_Authority_Lock, expected_inc: u32, next: ^Nov_Head_64) -> Authority_Error {
	if !lk.locked { return .Stale_Writer_Fenced }
	cur, exists, rerr := nov_store_read_head(lk.store_dir)
	if rerr != .None { return rerr }
	if exists {
		if cur.incarnation != expected_inc { return .Stale_Writer_Fenced }
		if next.incarnation <= cur.incarnation { return .Stale_Writer_Fenced }
	} else {
		if expected_inc != 0 { return .Stale_Writer_Fenced }
	}
	if next.authority_epoch == ~u64(0) { return .Counter_Exhausted }
	nov_head_seal_crc(next)

	tmp_path := fmt.tprintf("%s\\head.cas.tmp", lk.store_dir)
	head_path := fmt.tprintf("%s\\head.bin", lk.store_dir)
	raw := ([^]u8)(next)[:size_of(Nov_Head_64)]
	if os.write_entire_file(tmp_path, raw) != nil { return .Io_Failed }
	wsrc := windows.utf8_to_wstring(tmp_path)
	wdst := windows.utf8_to_wstring(head_path)
	if !windows.MoveFileExW(wsrc, wdst, windows.MOVEFILE_REPLACE_EXISTING | windows.MOVEFILE_WRITE_THROUGH) {
		_ = os.remove(tmp_path)
		return .Io_Failed
	}
	lk.incarnation = next.incarnation
	return .None
}

nov_store_append_journal :: proc(lk: ^Nov_Authority_Lock, entry: Nov_Journal_32) -> Authority_Error {
	if !lk.locked { return .Stale_Writer_Fenced }
	jpath := fmt.tprintf("%s\\journal.bin", lk.store_dir)
	existing: []u8
	if os.exists(jpath) {
		d, e := os.read_entire_file(jpath, context.allocator)
		if e != nil { return .Io_Failed }
		existing = d
	}
	defer if len(existing) > 0 { delete(existing) }
	buf := make([]u8, len(existing) + size_of(Nov_Journal_32))
	defer delete(buf)
	if len(existing) > 0 { copy(buf[:len(existing)], existing) }
	ev := entry
	mem.copy(&buf[len(existing)], &ev, size_of(Nov_Journal_32))
	if os.write_entire_file(jpath, buf) != nil { return .Io_Failed }
	return .None
}

// Seal genesis ONCE; reject duplicate genesis or non-committable fork!
nov_store_seal_genesis :: proc(lk: ^Nov_Authority_Lock, org: ^Nov_Organism) -> Authority_Error {
	if !org.can_commit { return .Fork_Cannot_Commit }
	_, exists, rerr := nov_store_read_head(lk.store_dir)
	if rerr != .None { return rerr }
	if exists { return .Duplicate_Genesis }
	h := Nov_Head_64{
		magic           = NOV_HEAD_MAGIC,
		abi_version     = NOV_ABI_VERSION,
		schema_version  = NOV_SCHEMA_VERSION,
		incarnation     = 1,
		authority_epoch = org.env.authority_epoch,
		tick            = org.env.tick,
		identity_hash   = org.genesis.identity_hash,
		state_digest    = org.state_digest,
		journal_seq     = 1,
	}
	cerr := nov_store_cas_head(lk, 0, &h)
	if cerr != .None { return cerr }
	org.env.incarnation = 1
	return nov_store_append_journal(lk, Nov_Journal_32{
		seq = 1, kind = 1, incarnation = 1, epoch = org.env.authority_epoch, state_digest = org.state_digest,
	})
}

// On recovery, fence previous writer with persistent monotone incarnation BEFORE dispatch!
nov_store_fence_recovery :: proc(lk: ^Nov_Authority_Lock, org: ^Nov_Organism) -> (new_inc: u32, err: Authority_Error) {
	if !org.can_commit { return 0, .Fork_Cannot_Commit }
	cur, exists, rerr := nov_store_read_head(lk.store_dir)
	if rerr != .None { return 0, rerr }
	if !exists { return 0, .Corrupt_Head }
	if cur.incarnation == ~u32(0) { return 0, .Counter_Exhausted }
	nxt := cur
	nxt.incarnation = cur.incarnation + 1
	nxt.journal_seq = cur.journal_seq + 1
	cerr := nov_store_cas_head(lk, cur.incarnation, &nxt)
	if cerr != .None { return 0, cerr }
	org.env.incarnation = nxt.incarnation
	jerr := nov_store_append_journal(lk, Nov_Journal_32{
		seq = nxt.journal_seq, kind = 4, incarnation = nxt.incarnation, epoch = nxt.authority_epoch, state_digest = nxt.state_digest,
	})
	return nxt.incarnation, jerr
}

// Rollback appends a recovery event preserving the abandoned branch (never erases history!)
nov_store_rollback_append :: proc(lk: ^Nov_Authority_Lock, org: ^Nov_Organism, abandoned_branch_id: u32) -> Authority_Error {
	if !org.can_commit { return .Fork_Cannot_Commit }
	cur, exists, rerr := nov_store_read_head(lk.store_dir)
	if rerr != .None { return rerr }
	if !exists { return .Corrupt_Head }
	nxt := cur
	nxt.incarnation = cur.incarnation + 1
	nxt.authority_epoch = org.env.authority_epoch
	nxt.tick = org.env.tick
	nxt.state_digest = org.state_digest
	nxt.journal_seq = cur.journal_seq + 1
	cerr := nov_store_cas_head(lk, cur.incarnation, &nxt)
	if cerr != .None { return cerr }
	org.env.incarnation = nxt.incarnation
	return nov_store_append_journal(lk, Nov_Journal_32{
		seq = nxt.journal_seq, kind = 3, incarnation = nxt.incarnation,
		abandoned_branch_id = abandoned_branch_id, epoch = org.env.authority_epoch, state_digest = org.state_digest,
	})
}

// Fork produces a disposable experimental branch: separate experiment_id, NO commit, NO external actions!
nov_fork_experiment :: proc "contextless" (parent: ^Nov_Organism, experiment_id: u32) -> (forked: Nov_Organism) {
	forked = parent^
	forked.genesis.is_canonical = 0
	forked.genesis.experiment_id = experiment_id if experiment_id != 0 else 1
	forked.can_commit = false
	forked.external_actions = false
	return forked
}

// ============================================================================
// Whole-Organism Cold-H 0x00020500 Serialization & Restoration
// Packs the ENTIRE drained Nov_Organism (all banks, clocks, pending queue,
// ledgers, RNG, lineage, authority) into 64-byte Cold-H records!
// ============================================================================

nov_cold_write_organism :: proc(dir: string, org: ^Nov_Organism, horizon: u32) -> (res: Nov_Cold_Result) {
	if org.in_transaction { res.err = .Partial_Commit; return res }
	if os.exists(dir) { _ = os.remove_all(dir) }
	if os.make_directory_all(dir) != nil { res.err = .Io_Failed; return res }

	org_copy := org^
	org_bytes := ([^]u8)(&org_copy)[:size_of(Nov_Organism)]
	// Chunk into 64-byte Cold-H records (+1 header record with magic/schema/total_bytes)
	n_chunks := (len(org_bytes) + 63) / 64
	total_recs := 1 + n_chunks
	records := make([]mn.A006_V2_Record, total_recs)
	defer delete(records)

	emit64 :: proc(recs: []mn.A006_V2_Record, idx: int, stratum: u16, src64: []u8) {
		rr := &recs[idx]
		rr.seq = u64(idx)
		rr.kind = mn.A006_V2_KIND_CURVATURE
		rr.stratum_id = stratum
		rr.cluster_id = stratum
		rr.body = {}
		n_u32 := 16
		rr.body[0] = u8(n_u32); rr.body[1] = 0
		na_put_u64(rr.body[:], 8, 64)
		for i in 0 ..< 16 {
			off := 16 + i * 8
			for b in 0 ..< 4 { rr.body[off + b] = src64[i * 4 + b] }
		}
		rr.body_len = u16(16 + 16 * 8)
	}

	// Record 0: 64-byte Cold-H metadata header (magic, abi, schema, org_size, inc, digest, crc)
	hdr: [64]u8
	na_put_u32(hdr[:], 0, NOV_MAGIC)
	na_put_u32(hdr[:], 4, NOV_ABI_VERSION)
	na_put_u32(hdr[:], 8, NOV_SCHEMA_VERSION)
	na_put_u32(hdr[:], 12, u32(len(org_bytes)))
	na_put_u32(hdr[:], 16, org_copy.env.incarnation)
	na_put_u32(hdr[:], 20, horizon)
	na_put_u64(hdr[:], 24, org_copy.env.authority_epoch)
	na_put_u64(hdr[:], 32, org_copy.env.tick)
	na_put_u64(hdr[:], 40, org_copy.state_digest)
	na_put_u64(hdr[:], 48, nov_fnv1a_bytes(org_bytes))
	na_put_u32(hdr[:], 56, nov_crc32_bytes(hdr[:56]))
	emit64(records, 0, 1, hdr[:])

	for ci in 0 ..< n_chunks {
		blk: [64]u8
		start := ci * 64
		rem := min(64, len(org_bytes) - start)
		copy(blk[:rem], org_bytes[start : start + rem])
		emit64(records, 1 + ci, u16(2 + (ci & 31)), blk[:])
	}

	zero: [32]u8
	prov := mn.a006_v2_build_cold_image(records, 1, 0, zero, zero, 4096, context.allocator)
	if prov.status != .Ok { if len(prov.bytes) > 0 { delete(prov.bytes) }; res.err = .Io_Failed; return res }
	chunk_cnt := int(na_get_u32(prov.bytes, 24))
	hdr_total := int(mn.FILE_HEADER_BYTES + mn.ENVELOPE_BYTES)
	idx_off := int(na_get_u64(prov.bytes, 32))
	chunks := make([]mn.A007_Chunk_Meta, max(1, chunk_cnt)); defer delete(chunks)
	pos := hdr_total; seen: u64 = 0
	for ci in 0 ..< chunk_cnt {
		h := prov.bytes[pos : pos + int(mn.CHUNK_HEADER_BYTES)]
		plen := int(na_get_u32(h, 16)); rcn := na_get_u32(h, 12)
		ch := &chunks[ci]; ch.gen_index = 0; ch.chunk_index = u32(ci); ch.first_seq = seen
		ch.record_count = rcn; ch.payload_len = u32(plen); ch.offset = u64(pos)
		copy(ch.digest[:], h[24:56])
		payload := prov.bytes[pos + int(mn.CHUNK_HEADER_BYTES) : pos + int(mn.CHUNK_HEADER_BYTES) + plen]
		at := 0
		for at < len(payload) { dec, n, _ := mn.a006_v2_decode_record(payload[at:]); ch.cluster_bloom |= na_cbit(dec.stratum_id, dec.cluster_id); at += n }
		seen += u64(rcn); pos += int(mn.CHUNK_HEADER_BYTES) + plen
	}
	delete(prov.bytes)
	if pos != idx_off { res.err = .Io_Failed; return res }

	summary := make([]u8, chunk_cnt * mn.A007_MANIFEST_CHUNK_BYTES); defer delete(summary)
	for ci in 0 ..< chunk_cnt {
		dst := summary[ci * mn.A007_MANIFEST_CHUNK_BYTES : (ci + 1) * mn.A007_MANIFEST_CHUNK_BYTES]
		ch := &chunks[ci]
		na_put_u32(dst, 0, ch.gen_index); na_put_u32(dst, 4, ch.chunk_index)
		na_put_u64(dst, 8, ch.first_seq); na_put_u32(dst, 16, ch.record_count)
		na_put_u32(dst, 20, ch.payload_len); na_put_u64(dst, 24, ch.cluster_bloom)
	}
	frontier := nov_sha256_bytes(summary)
	built := mn.a006_v2_build_cold_image(records, 1, 0, zero, frontier, 4096, context.allocator)
	if built.status != .Ok { if len(built.bytes) > 0 { delete(built.bytes) }; res.err = .Io_Failed; return res }
	defer delete(built.bytes)
	cold_dig := nov_sha256_bytes(built.bytes)

	cold_path := fmt.tprintf("%s\\gen_0000.cold_H.bin", dir)
	if os.write_entire_file(cold_path, built.bytes) != nil { res.err = .Io_Failed; return res }
	gens := [1]mn.A007_Gen_Meta{{
		gen_id = 1, first_seq = 0, record_count = u32(total_recs),
		chunk_start = 0, chunk_count = u32(chunk_cnt), file_bytes = u64(len(built.bytes)),
		_envelope_digest = built.envelope.envelope_digest,
	}}
	man_bytes, merr := mn.a007_manifest_build(gens[:], chunks[:chunk_cnt], u64(total_recs), context.allocator)
	if merr != .None { res.err = .Io_Failed; return res }
	defer delete(man_bytes)
	if os.write_entire_file(fmt.tprintf("%s\\MANIFEST.active", dir), man_bytes) != nil { res.err = .Io_Failed; return res }

	contract := cbwa.Continuation_Contract{
		gen_id = 1, contract_tier = .Revision_Capable_Crystal,
		event_count = u64(total_recs), max_causal_height = u32(total_recs),
		live_root_count = 4, active_law_count = u32(NOV_NUM_SOCKETS),
		model_summary_digest = frontier, proof_frontier_digest = frontier,
		generation_state_digest = cold_dig, declared_menu_digest = frontier, cold_history_digest = cold_dig,
	}
	sealed, hv := cbwa.seal_generation_envelope(contract, 0, zero)
	if hv != .Ok || cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zero) != .Ok {
		res.err = .Cold_H_Verify_Failed; return res
	}
	res.ok = true
	res.envelope_abi = sealed.abi_version
	res.horizon = horizon
	res.record_count = u32(total_recs)
	res.incarnation_written = org_copy.env.incarnation
	res.archive_bytes = u64(len(built.bytes) + len(man_bytes))
	res.digest_hex = nov_hex32(cold_dig)
	return res
}

nov_cold_restore_organism :: proc(
	dir:               string,
	expected_schema:   u32,
	min_incarnation:   u32,
	out_org:           ^Nov_Organism,
) -> (res: Nov_Cold_Result) {
	reader: mn.A007_Paged_Reader
	if mn.a007_paged_open(&reader, dir, 8, .Buffered_OS_Cached, context.allocator) != .None {
		res.err = .Cold_H_Verify_Failed; return res
	}
	defer mn.a007_paged_close(&reader)
	res.reopen_payload_bytes = reader.telemetry.reopen_payload_bytes
	res.reopen_payload_sha_checks = reader.telemetry.reopen_payload_sha_checks
	res.max_live_handles = reader.telemetry.max_live_handles

	raw_out := make([]u8, size_of(Nov_Organism))
	defer delete(raw_out)
	hdr_seen := false
	exp_bytes: u32 = 0
	exp_fnv: u64 = 0
	inc_w: u32 = 0
	hz_w: u32 = 0
	rec_idx := 0

	for ci in 0 ..< reader.gens[0].chunk_count {
		payload, rerr := mn.a007_paged_read_chunk(&reader, 0, ci)
		if rerr != .None { res.err = .Cold_H_Verify_Failed; return res }
		at := 0
		for at < len(payload) {
			dec, n, dst := mn.a006_v2_decode_record(payload[at:])
			if dst != .Ok || n <= 0 || dec.body_len != 16 + 16 * 8 {
				res.err = .Incompatible_Payload; return res
			}
			blk: [64]u8
			for i in 0 ..< 16 {
				off := 16 + i * 8
				for b in 0 ..< 4 { blk[i * 4 + b] = dec.body[off + b] }
			}
			if rec_idx == 0 {
				if na_get_u32(blk[:], 0) != NOV_MAGIC { res.err = .Corrupt_Head; return res }
				if na_get_u32(blk[:], 4) != NOV_ABI_VERSION || na_get_u32(blk[:], 8) != expected_schema {
					res.err = .Wrong_Schema; return res
				}
				if na_get_u32(blk[:], 56) != nov_crc32_bytes(blk[:56]) { res.err = .Corrupt_Head; return res }
				exp_bytes = na_get_u32(blk[:], 12)
				inc_w = na_get_u32(blk[:], 16)
				hz_w = na_get_u32(blk[:], 20)
				exp_fnv = na_get_u64(blk[:], 48)
				if int(exp_bytes) != size_of(Nov_Organism) { res.err = .Incompatible_Payload; return res }
				if inc_w < min_incarnation { res.err = .Stale_Writer_Fenced; return res }
				hdr_seen = true
			} else {
				start := (rec_idx - 1) * 64
				if start < len(raw_out) {
					rem := min(64, len(raw_out) - start)
					copy(raw_out[start : start + rem], blk[:rem])
				}
			}
			rec_idx += 1
			at += n
		}
	}
	if !hdr_seen || nov_fnv1a_bytes(raw_out) != exp_fnv {
		res.err = .Corrupt_Head; return res
	}
	mem.copy(out_org, raw_data(raw_out), size_of(Nov_Organism))
	if out_org.in_transaction { res.err = .Partial_Commit; return res }
	// Advance incarnation strictly upon restore (declared incarnation difference!)
	out_org.env.incarnation = inc_w + 1
	res.ok = (res.reopen_payload_bytes == 0 && res.reopen_payload_sha_checks == 0 && res.max_live_handles == 0)
	res.envelope_abi = NOV_ABI_VERSION
	res.horizon = hz_w
	res.record_count = u32(rec_idx)
	res.incarnation_written = inc_w
	res.incarnation_reopened = out_org.env.incarnation
	res.digest_hex = nov_hex32(nov_sha256_bytes(raw_out))
	return res
}
