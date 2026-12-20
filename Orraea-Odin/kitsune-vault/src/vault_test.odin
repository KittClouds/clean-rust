package kitsune_vault

import "core:fmt"
import "core:os"
import "core:sys/windows"
import "core:testing"
import "core:thread"
import ps "../../pharos-substrate/src"

@(private)
test_temp_dir :: proc(name: string) -> string {
	base := "C:/orraea-odin-target/test-vaults"
	_ = win_ensure_dir(base)
	p := fmt.aprintf("%s/%s", base, name, allocator = context.allocator)
	test_remove_dir_recursive(p)
	return p
}

@(private)
test_remove_dir_recursive :: proc(dir: string) {
	if !os.exists(dir) do return
	if os.is_dir(dir) {
		entries, err := os.read_all_directory_by_path(dir, context.allocator)
		if err == nil {
			defer os.file_info_slice_delete(entries, context.allocator)
			for fi in entries {
				child := fmt.aprintf("%s/%s", dir, fi.name, allocator = context.allocator)
				defer delete(child)
				if fi.type == .Directory {
					test_remove_dir_recursive(child)
				} else {
					_ = win_set_read_only(child, false)
					_ = os.remove(child)
				}
			}
		}
		_ = os.remove(dir)
	} else {
		_ = win_set_read_only(dir, false)
		_ = os.remove(dir)
	}
}

@(private)
make_deterministic_bytes :: proc(n: int, seed: u64, allocator := context.allocator) -> []u8 {
	out := make([]u8, n, allocator)
	s := seed
	for i in 0 ..< n {
		s ~= s << 13
		s ~= s >> 7
		s ~= s << 17
		// Printable ASCII pattern so UTF-8 checks pass cleanly while keeping high entropy
		out[i] = ' ' + u8(s % 95)
	}
	return out
}

@(test)
test_sqlite_link_smoke :: proc(t: ^testing.T) {
	ver := sqlite3_libversion()
	testing.expect(t, len(ver) > 0, "sqlite3_libversion non-empty")

	db: ^SQLite3_DB
	rc := sqlite3_open_v2(":memory:", &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
	testing.expect_value(t, rc, SQLITE_OK)
	defer sqlite3_close_v2(db)

	rc = sqlite3_exec(db, "CREATE TABLE t(x INTEGER); INSERT INTO t VALUES(42);", nil, nil, nil)
	testing.expect_value(t, rc, SQLITE_OK)

	stmt: ^SQLite3_Stmt
	rc = sqlite3_prepare_v2(db, "SELECT x FROM t;", -1, &stmt, nil)
	testing.expect_value(t, rc, SQLITE_OK)
	defer sqlite3_finalize(stmt)

	step_rc := sqlite3_step(stmt)
	testing.expect_value(t, step_rc, SQLITE_ROW)
	val := sqlite3_column_int64(stmt, 0)
	testing.expect_value(t, val, 42)

	h := ps.blake3_hash(nil)
	testing.expect_value(t, h[0], 0xaf)
}

@(test)
test_bao_matches_pharos_blake3_across_boundaries :: proc(t: ^testing.T) {
	sizes := []int{0, 1, 64, 1024, 1025, 2048, 3072, 4097, 65536, 65537, 131072, 200000}
	for sz in sizes {
		data := make_deterministic_bytes(sz, u64(sz) + 0x9e3779b97f4a7c15)
		defer delete(data)

		expected := ps.blake3_hash(data)
		nodes, bao_root := bao_build_tree(data)
		defer if nodes != nil do delete(nodes)

		testing.expectf(t, bao_root == expected, "Bao root mismatch at size %d", sz)
	}

	// Verify Bao O(log N) sub-slice proof & 1-bit tamper rejection on a 256 KiB payload
	root_dir := test_temp_dir("bao_unit")
	_ = win_ensure_dir(root_dir)
	defer {
		test_remove_dir_recursive(root_dir)
		delete(root_dir)
	}

	data := make_deterministic_bytes(256 * 1024, 0x123456789abcdef1)
	defer delete(data)

	nodes, root_digest := bao_build_tree(data)
	defer delete(nodes)

	bao_path := fmt.aprintf("%s/test.kbao", root_dir)
	defer delete(bao_path)

	bh, _, _, open_err := win_open_writable_prealloc(bao_path, 0, 0)
	testing.expect_value(t, open_err, Vault_Error.None)

	hdr := Bao_Entry_Header{magic = KBAO_MAGIC, flags = 0, byte_length = u64(len(data))}
	hdr_b := (^[size_of(Bao_Entry_Header)]u8)(&hdr)[:]
	testing.expect_value(t, win_write_at(bh, 0, hdr_b), Vault_Error.None)
	nodes_b := ([^]u8)(raw_data(nodes))[:len(nodes) * size_of(Bao_Node)]
	testing.expect_value(t, win_write_at(bh, BAO_FILE_HEADER_SIZE, nodes_b), Vault_Error.None)
	testing.expect_value(t, win_flush(bh), Vault_Error.None)
	win_close_handle(&bh)

	ro_h, ro_err := win_open_overlapped_reader(bao_path, false)
	testing.expect_value(t, ro_err, Vault_Error.None)
	defer win_close_handle(&ro_h)

	sess, s_err := win_read_session_init()
	testing.expect_value(t, s_err, Vault_Error.None)
	defer win_read_session_destroy(&sess)

	// Verify slice [100_500 .. 101_000) (spans 1 KiB chunk 98)
	start_b := u64(100_500)
	end_b := u64(101_000)
	lo_c := start_b / BAO_LEAF_SIZE
	hi_c := (end_b - 1) / BAO_LEAF_SIZE
	leaf_slice := data[int(lo_c * BAO_LEAF_SIZE) : int((hi_c + 1) * BAO_LEAF_SIZE)]

	visited, v_err := bao_verify_range(ro_h, &sess, 0, u64(len(data)), root_digest, start_b, end_b, leaf_slice)
	testing.expect_value(t, v_err, Vault_Error.None)
	// 256 KiB = 256 1-KiB chunks -> depth 8 -> only 8 nodes visited!
	testing.expectf(t, visited <= 10, "expected O(log N) <= 10 Bao nodes visited, got %d", visited)

	// 1-bit flip in leaf_slice must fail with Digest_Mismatch
	tampered := make([]u8, len(leaf_slice))
	defer delete(tampered)
	copy(tampered, leaf_slice)
	tampered[500] ~= 0x01
	_, t_err := bao_verify_range(ro_h, &sess, 0, u64(len(data)), root_digest, start_b, end_b, tampered)
	testing.expect_value(t, t_err, Vault_Error.Digest_Mismatch)

	// 1-bit flip in an internal Bao node on disk must also fail with Digest_Mismatch
	win_close_handle(&ro_h)
	bh2, _, _, bh2_err := win_open_writable_prealloc(bao_path, BAO_FILE_HEADER_SIZE + u64(len(nodes)) * BAO_NODE_SIZE, 0)
	testing.expect_value(t, bh2_err, Vault_Error.None)
	orig_n: [1]u8
	_, _ = win_read_sync_at(bh2, BAO_FILE_HEADER_SIZE + 3, orig_n[:])
	flip_n := [1]u8{orig_n[0] ~ 0x04}
	_ = win_write_at(bh2, BAO_FILE_HEADER_SIZE + 3, flip_n[:])
	_ = win_flush(bh2)
	win_close_handle(&bh2)

	ro_h2, ro_err2 := win_open_overlapped_reader(bao_path, false)
	testing.expect_value(t, ro_err2, Vault_Error.None)
	defer win_close_handle(&ro_h2)
	_, nt_err := bao_verify_range(ro_h2, &sess, 0, u64(len(data)), root_digest, start_b, end_b, leaf_slice)
	testing.expect_value(t, nt_err, Vault_Error.Digest_Mismatch)
}

@(test)
test_kpak_layout_scan_recovery_and_tamper :: proc(t: ^testing.T) {
	root_dir := test_temp_dir("kpak_scan_tamper")
	defer {
		test_remove_dir_recursive(root_dir)
		delete(root_dir)
	}

	cfg := DEFAULT_VAULT_CONFIG(root_dir)
	cfg.pack_target_bytes = 256 * 1024
	v, err := vault_open(cfg)
	testing.expect_value(t, err, Vault_Error.None)

	// Verify Twin-Bedrock on-disk layout
	p_db := fmt.aprintf("%s/authority/bc1.sqlite", root_dir); defer delete(p_db)
	p_wal := fmt.aprintf("%s/authority/bc1.sqlite-wal", root_dir); defer delete(p_wal)
	p_pk1 := fmt.aprintf("%s/authority/packs/pack-000001.kpak", root_dir); defer delete(p_pk1)
	p_bao1 := fmt.aprintf("%s/authority/bao/bao-000001.kbao", root_dir); defer delete(p_bao1)
	p_drv := fmt.aprintf("%s/derived", root_dir); defer delete(p_drv)

	testing.expect(t, os.exists(p_db), "bc1.sqlite exists")
	testing.expect(t, os.exists(p_wal), "bc1.sqlite-wal exists")
	testing.expect(t, os.exists(p_pk1), "pack-000001.kpak exists")
	testing.expect(t, os.exists(p_bao1), "bao-000001.kbao exists")
	testing.expect(t, os.is_dir(p_drv), "derived/ exists")

	// Commit BLAKE3 + SHA-256 raw frames (<= 64 KiB) with multibyte UTF-8 text
	txt_b3 := "## Chapter 1: Élan\n\n“Aella,” Kai said. Café lights."
	txt_s2 := "Second payload authenticated with SHA-256 digest."

	inputs := []Commit_Input{
		{
			resource_key = "doc:b3",
			vault_id     = "hall",
			kind         = "chapter",
			title        = "Chapter 1",
			bytes        = transmute([]u8)txt_b3,
			digest_alg   = .Blake3,
			is_utf8_text = true,
		},
		{
			resource_key = "doc:sha256",
			vault_id     = "hall",
			kind         = "note",
			title        = "SHA256 Note",
			bytes        = transmute([]u8)txt_s2,
			digest_alg   = .Sha256,
			is_utf8_text = true,
		},
	}

	rec, c_err := vault_commit(v, inputs, nil, nil, "tester", "op-scan-1", "raw frames")
	testing.expect_value(t, c_err, Vault_Error.None)
	defer commit_receipt_destroy(&rec)

	testing.expect_value(t, rec.dedup_hits, u32(0))
	testing.expect(t, (rec.hwm_offset & 63) == 0, "hwm_offset is 64-byte aligned")

	// Verify both resolve cleanly
	ex1, st1 := vault_resolve_excerpt(v, rec.revision_ids[0], 0, u64(len(txt_b3)), .Require_Current, true)
	defer delete(ex1)
	testing.expect_value(t, st1, ps.Resolve_Status.Ok)
	testing.expect_value(t, string(ex1), txt_b3)
	into := make([]u8, len(txt_b3))
	defer delete(into)
	into_n, into_status := vault_read_raw_frame_into(v, rec.revision_ids[0], into)
	testing.expect_value(t, into_status, ps.Resolve_Status.Ok)
	testing.expect_value(t, into_n, len(txt_b3))
	testing.expect_value(t, string(into), txt_b3)
	locator, locator_len, locator_status := vault_raw_locator_for_revision(v, rec.revision_ids[0])
	testing.expect_value(t, locator_status, ps.Resolve_Status.Ok)
	testing.expect_value(t, locator_len, u64(len(txt_b3)))
	direct_into := make([]u8, len(txt_b3))
	defer delete(direct_into)
	direct_n, direct_status := vault_read_raw_locator_into(v, locator, locator_len, direct_into)
	testing.expect_value(t, direct_status, ps.Resolve_Status.Ok)
	testing.expect_value(t, direct_n, len(txt_b3))
	testing.expect_value(t, string(direct_into), txt_b3)

	ex2, st2 := vault_resolve_excerpt(v, rec.revision_ids[1], 0, u64(len(txt_s2)), .Require_Current, true)
	defer delete(ex2)
	testing.expect_value(t, st2, ps.Resolve_Status.Ok)
	testing.expect_value(t, string(ex2), txt_s2)

	// Invalid UTF-8 boundary check (inside 'É' at byte 15)
	ex_bad_u, st_bad_u := vault_resolve_excerpt(v, rec.revision_ids[0], 15, 18, .Require_Current, true)
	if ex_bad_u != nil do delete(ex_bad_u)
	testing.expect_value(t, st_bad_u, ps.Resolve_Status.Invalid_Utf8_Boundary)

	// Self-describing .kpak scan from byte 0 without bc1.sqlite
	rep := bc0_scan_pack(p_pk1, 1)
	defer scan_report_destroy(&rep)
	testing.expect_value(t, rep.err, Vault_Error.None)
	testing.expect_value(t, len(rep.frames), 2)
	testing.expect_value(t, rep.data_end_offset, rec.hwm_offset)
	testing.expect_value(t, rep.frames[0].offset, u64(0))
	testing.expect(t, (rep.frames[1].offset & 63) == 0, "frame 1 64-byte aligned")

	vault_close(v)

	// Tamper 1 bit inside frame 0 payload on disk -> scan & resolve must reject with Digest_Mismatch
	th, _, _, th_err := win_open_writable_prealloc(p_pk1, rec.hwm_offset, cfg.pack_target_bytes)
	testing.expect_value(t, th_err, Vault_Error.None)
	orig_b: [1]u8
	_, _ = win_read_sync_at(th, FRAME_HEADER_SIZE + 5, orig_b[:])
	flip_b := [1]u8{orig_b[0] ~ 0x01}
	_ = win_write_at(th, FRAME_HEADER_SIZE + 5, flip_b[:])
	_ = win_flush(th)
	win_close_handle(&th)

	rep_bad := bc0_scan_pack(p_pk1, 1)
	defer scan_report_destroy(&rep_bad)
	testing.expect_value(t, rep_bad.err, Vault_Error.Digest_Mismatch)

	v2, err2 := vault_open(cfg)
	testing.expect_value(t, err2, Vault_Error.None)
	defer vault_close(v2)

	ex_tamper, st_tamper := vault_resolve_excerpt(v2, rec.revision_ids[0], 0, 12, .Require_Current, true)
	if ex_tamper != nil do delete(ex_tamper)
	testing.expect_value(t, st_tamper, ps.Resolve_Status.Digest_Mismatch)
}

@(test)
test_fastcdc_cross_revision_dedup_and_bao_excerpt :: proc(t: ^testing.T) {
	root_dir := test_temp_dir("fastcdc_bao")
	defer {
		test_remove_dir_recursive(root_dir)
		delete(root_dir)
	}

	cfg := DEFAULT_VAULT_CONFIG(root_dir)
	v, err := vault_open(cfg)
	testing.expect_value(t, err, Vault_Error.None)
	defer vault_close(v)

	doc_len := 256 * 1024
	doc1 := make_deterministic_bytes(doc_len, 0xfeedfacecafebeef)
	defer delete(doc1)

	doc2 := make([]u8, doc_len)
	defer delete(doc2)
	copy(doc2, doc1)
	// Edit 128 bytes near the middle (~128 KiB offset)
	for i in 0 ..< 128 {
		doc2[130_000 + i] = 'X' if (i % 2 == 0) else 'Y'
	}

	r1_rec, err1 := vault_commit(v, []Commit_Input{{
		resource_key = "manuscript:h023",
		vault_id     = "foxglove",
		kind         = "chapter",
		title        = "H-023 v1",
		bytes        = doc1,
		digest_alg   = .Blake3,
		is_utf8_text = true,
	}}, nil, nil, "author", "op-cdc-1", "v1")
	testing.expect_value(t, err1, Vault_Error.None)
	defer commit_receipt_destroy(&r1_rec)
	testing.expect(t, r1_rec.chunk_writes >= 4, "expected multiple FastCDC chunks on 256 KiB payload")

	r2_rec, err2 := vault_commit(v, []Commit_Input{{
		resource_key = "manuscript:h023",
		vault_id     = "foxglove",
		kind         = "chapter",
		title        = "H-023 v2",
		bytes        = doc2,
		digest_alg   = .Blake3,
		is_utf8_text = true,
	}}, nil, nil, "author", "op-cdc-2", "v2 edit")
	testing.expect_value(t, err2, Vault_Error.None)
	defer commit_receipt_destroy(&r2_rec)

	// Cross-revision FastCDC dedup: majority of chunks deduplicated, only changed chunk(s) written!
	testing.expect(t, r2_rec.chunk_dedup_hits >= r1_rec.chunk_writes - 3, "most FastCDC chunks should dedup across small mid-file edit")
	testing.expect(t, r2_rec.chunk_writes <= 3, "at most 3 chunks should be rewritten for localized 128B edit")

	rev1 := r1_rec.revision_ids[0]
	rev2 := r2_rec.revision_ids[0]

	// Stale policy check on rev1 vs Allow_Historical
	ex_stale, st_stale := vault_resolve_excerpt(v, rev1, 100, 200, .Require_Current, true)
	if ex_stale != nil do delete(ex_stale)
	testing.expect_value(t, st_stale, ps.Resolve_Status.Stale)

	ex_hist, st_hist := vault_resolve_excerpt(v, rev1, 129_980, 130_150, .Allow_Historical, true)
	defer delete(ex_hist)
	testing.expect_value(t, st_hist, ps.Resolve_Status.Ok)
	testing.expect(t, string(ex_hist) == string(doc1[129_980:130_150]), "historical rev1 excerpt matches doc1")

	// Current rev2 Bao-verified excerpt spanning edited bytes
	ex_curr, st_curr := vault_resolve_excerpt(v, rev2, 129_980, 130_150, .Require_Current, true)
	defer delete(ex_curr)
	testing.expect_value(t, st_curr, ps.Resolve_Status.Ok)
	testing.expect(t, string(ex_curr) == string(doc2[129_980:130_150]), "current rev2 excerpt matches doc2")

	// Full read matches doc2 byte-for-byte
	full2, st_full := vault_read_full(v, rev2, .Require_Current, true)
	defer delete(full2)
	testing.expect_value(t, st_full, ps.Resolve_Status.Ok)
	testing.expect(t, len(full2) == len(doc2) && string(full2) == string(doc2), "full read matches doc2")

	// Withdraw rev2 -> Withdrawn under both policies
	testing.expect(t, vault_withdraw_revision(v, rev2), "withdraw rev2")
	ex_wd, st_wd := vault_resolve_excerpt(v, rev2, 0, 64, .Allow_Historical, true)
	if ex_wd != nil do delete(ex_wd)
	testing.expect_value(t, st_wd, ps.Resolve_Status.Withdrawn)
}

@(private)
Reader_Worker_Args :: struct {
	v:       ^Vault,
	revs:    []i64,
	payloads:[][]u8,
	iters:   int,
	seed:    u64,
	failed:  bool,
}

@(private)
concurrent_reader_proc :: proc(thr: ^thread.Thread) {
	args := (^Reader_Worker_Args)(thr.data)
	sess, err := win_read_session_init()
	if err != .None {
		args.failed = true
		return
	}
	defer win_read_session_destroy(&sess)

	s := args.seed
	for _ in 0 ..< args.iters {
		s ~= s << 13; s ~= s >> 7; s ~= s << 17
		idx := int(s % u64(len(args.revs)))
		pay := args.payloads[idx]
		rev := args.revs[idx]

		s ~= s << 13; s ~= s >> 7; s ~= s << 17
		start := u64(s % u64(len(pay) - 64))
		end := start + 64

		ex, st := vault_resolve_excerpt(args.v, rev, start, end, .Require_Current, true, &sess)
		if st != .Ok || len(ex) != 64 || string(ex) != string(pay[start:end]) {
			if ex != nil do delete(ex)
			args.failed = true
			return
		}
		delete(ex)
	}
}

@(test)
test_seal_rotation_and_concurrent_overlapped_readers :: proc(t: ^testing.T) {
	root_dir := test_temp_dir("seal_concurrent")
	defer {
		test_remove_dir_recursive(root_dir)
		delete(root_dir)
	}

	cfg := DEFAULT_VAULT_CONFIG(root_dir)
	cfg.pack_target_bytes = 32 * 1024 // Force frequent seal rotations
	cfg.read_only_sealed = true

	v, err := vault_open(cfg)
	testing.expect_value(t, err, Vault_Error.None)
	defer vault_close(v)

	n_docs := 12
	revs := make([]i64, n_docs)
	defer delete(revs)
	payloads := make([][]u8, n_docs)
	defer {
		for p in payloads do delete(p)
		delete(payloads)
	}

	total_sealed := u32(0)
	for i in 0 ..< n_docs {
		payloads[i] = make_deterministic_bytes(10 * 1024, u64(i + 1) * 0x517cc1b727220a95)
		key := fmt.aprintf("seal-doc:%d", i)
		defer delete(key)
		rec, c_err := vault_commit(v, []Commit_Input{{
			resource_key = key,
			vault_id     = "seal",
			kind         = "doc",
			title        = key,
			bytes        = payloads[i],
			digest_alg   = .Blake3,
			is_utf8_text = true,
		}})
		testing.expect_value(t, c_err, Vault_Error.None)
		revs[i] = rec.revision_ids[0]
		total_sealed += rec.packs_sealed
		commit_receipt_destroy(&rec)
	}

	testing.expect(t, total_sealed >= 3, "expected >= 3 pack seal rotations")
	testing.expect(t, v.state.active_pack_id >= 4, "active_pack_id advanced past sealed packs")

	// Verify pack-000001.kpak is sealed, read-only, and passes byte-0 scan
	p1 := fmt.aprintf("%s/authority/packs/pack-000001.kpak", root_dir)
	defer delete(p1)
	wbuf: [512]u16
	wp1, _, ok_w := win_to_wide(wbuf[:], p1)
	testing.expect(t, ok_w)
	attr := windows.GetFileAttributesW(wp1)
	testing.expect(t, (attr & windows.FILE_ATTRIBUTE_READONLY) != 0, "sealed pack marked FILE_ATTRIBUTE_READONLY")

	rep1 := bc0_scan_pack(p1, 1)
	defer scan_report_destroy(&rep1)
	testing.expect_value(t, rep1.err, Vault_Error.None)
	testing.expect(t, rep1.sealed, "pack-000001.kpak has valid seal footer")

	// Spawn 8 concurrent OVERLAPPED reader threads hitting sealed + active packs simultaneously
	n_threads :: 8
	worker_args: [n_threads]Reader_Worker_Args
	threads: [n_threads]^thread.Thread
	for i in 0 ..< n_threads {
		worker_args[i] = Reader_Worker_Args{
			v        = v,
			revs     = revs,
			payloads = payloads,
			iters    = 80,
			seed     = u64(0xdeadbeef + i * 97),
		}
		threads[i] = thread.create(concurrent_reader_proc)
		threads[i].data = &worker_args[i]
		thread.start(threads[i])
	}
	for i in 0 ..< n_threads {
		thread.join(threads[i])
		thread.destroy(threads[i])
		testing.expectf(t, !worker_args[i].failed, "concurrent reader thread %d failed", i)
	}
}

@(test)
test_crash_recovery_torn_write_before_commit :: proc(t: ^testing.T) {
	root_dir := test_temp_dir("crash_recovery")
	defer {
		test_remove_dir_recursive(root_dir)
		delete(root_dir)
	}

	cfg := DEFAULT_VAULT_CONFIG(root_dir)
	cfg.pack_target_bytes = 256 * 1024

	v, err := vault_open(cfg)
	testing.expect_value(t, err, Vault_Error.None)

	d1 := "Committed revision 1 before crash."
	rec1, err1 := vault_commit(v, []Commit_Input{{
		resource_key = "crash:doc",
		vault_id     = "crash",
		kind         = "doc",
		title        = "r1",
		bytes        = transmute([]u8)d1,
		digest_alg   = .Blake3,
		is_utf8_text = true,
	}})
	testing.expect_value(t, err1, Vault_Error.None)
	rev1 := rec1.revision_ids[0]
	hwm_before := rec1.hwm_offset
	commit_before := rec1.commit_id
	commit_receipt_destroy(&rec1)

	// Inject crash AFTER Step 2 FlushFileBuffers BEFORE Step 3 SQLite COMMIT
	v.inject_crash_before_commit = true
	d_torn := "UNCOMMITTED TORN WRITE PAYLOAD THAT MUST BE WIPED ON RECOVERY!"
	_, err_torn := vault_commit(v, []Commit_Input{{
		resource_key = "crash:doc",
		vault_id     = "crash",
		kind         = "doc",
		title        = "torn",
		bytes        = transmute([]u8)d_torn,
		digest_alg   = .Blake3,
		is_utf8_text = true,
	}})
	testing.expect_value(t, err_torn, Vault_Error.Crash_Injected)
	vault_close(v)

	// Verify torn frame was physically flushed onto disk in pack-000001.kpak
	p1 := fmt.aprintf("%s/authority/packs/pack-000001.kpak", root_dir)
	defer delete(p1)
	rep_pre := bc0_scan_pack(p1, 1)
	defer scan_report_destroy(&rep_pre)
	testing.expect_value(t, rep_pre.err, Vault_Error.None)
	testing.expect_value(t, len(rep_pre.frames), 2) // r1 + uncommitted torn frame!

	// Reopen vault -> deterministic crash recovery truncates/zeros orphan tail back to hwm_offset
	v2, err2 := vault_open(cfg)
	testing.expect_value(t, err2, Vault_Error.None)
	defer vault_close(v2)

	testing.expect_value(t, v2.state.hwm_offset, hwm_before)
	testing.expect_value(t, v2.state.latest_commit_id, commit_before)

	// Scan pack after recovery -> orphan frame is completely wiped!
	rep_post := bc0_scan_pack(p1, 1)
	defer scan_report_destroy(&rep_post)
	testing.expect_value(t, rep_post.err, Vault_Error.None)
	testing.expect_value(t, len(rep_post.frames), 1)
	testing.expect_value(t, rep_post.data_end_offset, hwm_before)

	// Subsequent commit writes cleanly at hwm_before overwriting the old orphan tail
	d2 := "Clean post-recovery revision 2 overwriting orphan tail."
	rec2, err3 := vault_commit(v2, []Commit_Input{{
		resource_key = "crash:doc",
		vault_id     = "crash",
		kind         = "doc",
		title        = "r2",
		bytes        = transmute([]u8)d2,
		digest_alg   = .Blake3,
		is_utf8_text = true,
	}})
	testing.expect_value(t, err3, Vault_Error.None)
	defer commit_receipt_destroy(&rec2)

	ex1, st1 := vault_resolve_excerpt(v2, rev1, 0, u64(len(d1)), .Allow_Historical, true)
	defer delete(ex1)
	testing.expect_value(t, st1, ps.Resolve_Status.Ok)
	testing.expect_value(t, string(ex1), d1)

	ex2, st2 := vault_resolve_excerpt(v2, rec2.revision_ids[0], 0, u64(len(d2)), .Require_Current, true)
	defer delete(ex2)
	testing.expect_value(t, st2, ps.Resolve_Status.Ok)
	testing.expect_value(t, string(ex2), d2)

	rep_final := bc0_scan_pack(p1, 1)
	defer scan_report_destroy(&rep_final)
	testing.expect_value(t, rep_final.err, Vault_Error.None)
	testing.expect_value(t, len(rep_final.frames), 2)
}

@(test)
test_bc1_acid_cyclic_relations_maintenance_and_derived_header :: proc(t: ^testing.T) {
	root_dir := test_temp_dir("bc1_relations_derived")
	defer {
		test_remove_dir_recursive(root_dir)
		delete(root_dir)
	}

	cfg := DEFAULT_VAULT_CONFIG(root_dir)
	v, err := vault_open(cfg)
	testing.expect_value(t, err, Vault_Error.None)
	defer vault_close(v)

	// Commit 2 resources + cyclic relation A->B and B->A + dependency edge + library/notebook metadata
	inputs := []Commit_Input{
		{
			resource_key     = "res:A",
			vault_id         = "research",
			kind             = "experiment",
			title            = "Node A",
			bytes            = transmute([]u8)string("Payload A"),
			digest_alg       = .Blake3,
			acl_mask         = 0x07,
			temporal_start   = 1000,
			temporal_end     = 2000,
			epistemic_state  = "proposed",
			authority_status = "proposed",
			review_kind      = "ai_exploratory",
			notebook_type    = "hypothesis",
			is_utf8_text     = true,
		},
		{
			resource_key     = "res:B",
			vault_id         = "research",
			kind             = "artifact",
			title            = "Node B",
			bytes            = transmute([]u8)string("Payload B"),
			digest_alg       = .Blake3,
			acl_mask         = 0x07,
			temporal_start   = 1000,
			temporal_end     = 2000,
			epistemic_state  = "proposed",
			is_utf8_text     = true,
		},
	}
	relations := []Relation_Input{
		{
			src_resource_key = "res:A",
			dst_resource_key = "res:B",
			relation_kind    = "produced",
			weight           = 1.0,
			acl_mask         = 0x07,
		},
		{
			src_resource_key = "res:B",
			dst_resource_key = "res:A",
			relation_kind    = "derived_from",
			weight           = 0.9,
			acl_mask         = 0x07,
		},
	}
	edges := []Dependency_Edge_Input{
		{
			src_kind  = "bc1_commit",
			src_id    = "1",
			dst_kind  = "derived",
			dst_id    = "pharos-graph.phgx",
			edge_kind = "invalidates",
		},
	}

	rec, c_err := vault_commit(v, inputs, relations, edges, "agent", "op-rel-1", "cyclic rel test")
	testing.expect_value(t, c_err, Vault_Error.None)
	defer commit_receipt_destroy(&rec)

	rel_count, rc_err := bc1_count_rows(v.db, "relation")
	testing.expect_value(t, rc_err, Vault_Error.None)
	testing.expect_value(t, rel_count, i64(2))

	dep_count, dc_err := bc1_count_rows(v.db, "dependency_edge_record")
	testing.expect_value(t, dc_err, Vault_Error.None)
	testing.expect_value(t, dep_count, i64(1))

	lib_count, lc_err := bc1_count_rows(v.db, "library_record_meta")
	testing.expect_value(t, lc_err, Vault_Error.None)
	testing.expect_value(t, lib_count, i64(1))

	nb_count, nc_err := bc1_count_rows(v.db, "notebook_entry_meta")
	testing.expect_value(t, nc_err, Vault_Error.None)
	testing.expect_value(t, nb_count, i64(1))

	// Maintenance state roundtrip
	testing.expect_value(t, vault_set_maintenance_state(v, "last_compaction_pack", "pack-000001", 1), Vault_Error.None)
	m_txt, m_int, m_ok := vault_get_maintenance_state(v, "last_compaction_pack")
	defer delete(m_txt)
	testing.expect(t, m_ok, "maintenance_state found")
	testing.expect_value(t, m_txt, "pack-000001")
	testing.expect_value(t, m_int, i64(1))

	// Derived cache header compatibility helper (pharos-graph.phgx / *.cxar / *.dfx)
	bind1 := vault_derived_binding(v)
	phgx_hdr := derived_header_make(.Pharos_Graph_Phgx, 1, bind1, ps.blake3_hash(nil))
	testing.expect(t, derived_header_is_fresh(phgx_hdr, .Pharos_Graph_Phgx, 1, bind1), "derived header fresh before epoch bump")

	new_ep, ep_err := vault_bump_epoch(v)
	testing.expect_value(t, ep_err, Vault_Error.None)
	testing.expect_value(t, new_ep, i64(2))

	bind2 := vault_derived_binding(v)
	testing.expect(t, !derived_header_is_fresh(phgx_hdr, .Pharos_Graph_Phgx, 1, bind2), "derived header stale after epoch bump")
}
