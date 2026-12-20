package kitsune_vault_bench

import "core:fmt"
import "core:os"
import "core:thread"
import "core:time"
import kv "../src"

remove_dir_recursive :: proc(dir: string) {
	if !os.exists(dir) do return
	if os.is_dir(dir) {
		entries, err := os.read_all_directory_by_path(dir, context.allocator)
		if err == nil {
			defer os.file_info_slice_delete(entries, context.allocator)
			for fi in entries {
				child := fmt.aprintf("%s/%s", dir, fi.name, allocator = context.allocator)
				defer delete(child)
				if fi.type == .Directory {
					remove_dir_recursive(child)
				} else {
					_ = kv.win_set_read_only(child, false)
					_ = os.remove(child)
				}
			}
		}
		_ = os.remove(dir)
	} else {
		_ = kv.win_set_read_only(dir, false)
		_ = os.remove(dir)
	}
}

make_bytes :: proc(n: int, seed: u64) -> []u8 {
	out := make([]u8, n)
	s := seed
	for i in 0 ..< n {
		s ~= s << 13; s ~= s >> 7; s ~= s << 17
		out[i] = ' ' + u8(s % 95)
	}
	return out
}

Reader_Bench_Args :: struct {
	v:        ^kv.Vault,
	revs:     []i64,
	doc_len:  u64,
	iters:    int,
	seed:     u64,
	ok_count: int,
}

bench_reader_worker :: proc(thr: ^thread.Thread) {
	args := (^Reader_Bench_Args)(thr.data)
	sess, err := kv.win_read_session_init()
	if err != .None do return
	defer kv.win_read_session_destroy(&sess)

	s := args.seed
	ok := 0
	for _ in 0 ..< args.iters {
		s ~= s << 13; s ~= s >> 7; s ~= s << 17
		rev := args.revs[int(s % u64(len(args.revs)))]
		s ~= s << 13; s ~= s >> 7; s ~= s << 17
		off := u64(s % (args.doc_len - 256))
		ex, st := kv.vault_resolve_excerpt(args.v, rev, off, off + 256, .Require_Current, true, &sess)
		if st == .Ok && len(ex) == 256 {
			ok += 1
		}
		if ex != nil do delete(ex)
	}
	args.ok_count = ok
}

main :: proc() {
	root := "C:/orraea-odin-target/bench-vault-run"
	remove_dir_recursive(root)
	defer remove_dir_recursive(root)

	// 1. Batch + per-commit throughput (BC0 + BC1 SQLite WAL, sync=NORMAL)
	cfg := kv.DEFAULT_VAULT_CONFIG(root)
	cfg.pack_target_bytes = 256 * 1024 // Force multiple seal rotations during bench
	cfg.sync_mode = .Normal

	v, open_err := kv.vault_open(cfg)
	if open_err != .None {
		fmt.eprintf("vault_open failed: %v\n", open_err)
		os.exit(1)
	}
	defer kv.vault_close(v)

	n_small := 200
	small_sz := 4096
	small_revs := make([]i64, n_small)
	defer delete(small_revs)

	// 1a. Single-transaction batch commit (200 x 4 KiB = 800 KiB)
	batch_inputs := make([]kv.Commit_Input, n_small)
	defer {
		for inp in batch_inputs {
			delete(inp.resource_key)
			delete(inp.bytes)
		}
		delete(batch_inputs)
	}
	for i in 0 ..< n_small {
		batch_inputs[i] = kv.Commit_Input{
			resource_key = fmt.aprintf("bench:small:%d", i),
			vault_id     = "bench",
			kind         = "doc",
			title        = "small",
			bytes        = make_bytes(small_sz, u64(i + 1) * 0x9e3779b97f4a7c15),
			digest_alg   = .Blake3,
			is_utf8_text = true,
		}
	}

	t0 := time.tick_now()
	b_rec, b_err := kv.vault_commit(v, batch_inputs, nil, nil, "bench", "op-batch", "200x4k")
	batch_ms := time.duration_milliseconds(time.tick_since(t0))
	if b_err != .None {
		fmt.eprintf("batch commit failed: %v\n", b_err)
		os.exit(1)
	}
	copy(small_revs, b_rec.revision_ids)
	batch_mib_s := (f64(b_rec.bytes_logical) / 1_048_576.0) / (batch_ms / 1000.0)
	packs_sealed_batch := b_rec.packs_sealed
	kv.commit_receipt_destroy(&b_rec)

	// 1b. Individual ACID TX commits (50 x 4 KiB individual transactions)
	t_ind0 := time.tick_now()
	for i in 0 ..< 50 {
		key := fmt.aprintf("bench:ind:%d", i)
		defer delete(key)
		buf := make_bytes(small_sz, u64(1000 + i))
		defer delete(buf)
		rec, err := kv.vault_commit(v, []kv.Commit_Input{{
			resource_key = key,
			vault_id     = "bench",
			kind         = "doc",
			title        = key,
			bytes        = buf,
			digest_alg   = .Blake3,
			is_utf8_text = true,
		}})
		if err != .None {
			fmt.eprintf("individual commit failed: %v\n", err)
			os.exit(1)
		}
		kv.commit_receipt_destroy(&rec)
	}
	ind_ms := time.duration_milliseconds(time.tick_since(t_ind0))
	ind_tx_s := 50.0 / (ind_ms / 1000.0)

	// 2. FastCDC 1 MiB cross-revision dedup + Bao O(log N) excerpt latency
	large_len := 1024 * 1024
	doc1 := make_bytes(large_len, 0x1122334455667788)
	defer delete(doc1)
	doc2 := make([]u8, large_len)
	defer delete(doc2)
	copy(doc2, doc1)
	for i in 0 ..< 256 {
		doc2[524_288 + i] = 'A' + u8(i % 26)
	}

	t_l1 := time.tick_now()
	l1_rec, l1_err := kv.vault_commit(v, []kv.Commit_Input{{
		resource_key = "bench:large1m",
		vault_id     = "bench",
		kind         = "chapter",
		title        = "Large 1MiB v1",
		bytes        = doc1,
		digest_alg   = .Blake3,
		is_utf8_text = true,
	}})
	l1_ms := time.duration_milliseconds(time.tick_since(t_l1))
	if l1_err != .None {
		fmt.eprintf("large v1 failed: %v\n", l1_err)
		os.exit(1)
	}
	l1_pack_bytes := l1_rec.bytes_written_pack
	l1_chunks := l1_rec.chunk_writes
	kv.commit_receipt_destroy(&l1_rec)

	t_l2 := time.tick_now()
	l2_rec, l2_err := kv.vault_commit(v, []kv.Commit_Input{{
		resource_key = "bench:large1m",
		vault_id     = "bench",
		kind         = "chapter",
		title        = "Large 1MiB v2",
		bytes        = doc2,
		digest_alg   = .Blake3,
		is_utf8_text = true,
	}})
	l2_ms := time.duration_milliseconds(time.tick_since(t_l2))
	if l2_err != .None {
		fmt.eprintf("large v2 failed: %v\n", l2_err)
		os.exit(1)
	}
	l2_rev := l2_rec.revision_ids[0]
	l2_pack_bytes := l2_rec.bytes_written_pack
	l2_dedup_hits := l2_rec.chunk_dedup_hits
	l2_chunk_writes := l2_rec.chunk_writes
	dedup_saved_pct := (1.0 - f64(l2_pack_bytes) / f64(l1_pack_bytes)) * 100.0
	kv.commit_receipt_destroy(&l2_rec)

	// Measure 100 Bao-verified 256-byte excerpts inside the 1 MiB document
	sess, _ := kv.win_read_session_init()
	defer kv.win_read_session_destroy(&sess)
	t_bao0 := time.tick_now()
	for i in 0 ..< 100 {
		off := u64((i * 9973) % (large_len - 256))
		ex, st := kv.vault_resolve_excerpt(v, l2_rev, off, off + 256, .Require_Current, true, &sess)
		if st != .Ok {
			fmt.eprintf("bao excerpt failed: %v\n", st)
			os.exit(1)
		}
		delete(ex)
	}
	bao_us_per_excerpt := time.duration_microseconds(time.tick_since(t_bao0)) / 100.0

	// 3. Concurrent 8-thread OVERLAPPED positional reads across sealed packs (2000 x 8 = 1600? let's do 8 x 250 = 2000 reads)
	n_thr :: 8
	per_thr :: 250
	wargs: [n_thr]Reader_Bench_Args
	thrs: [n_thr]^thread.Thread
	t_conc0 := time.tick_now()
	for i in 0 ..< n_thr {
		wargs[i] = Reader_Bench_Args{
			v       = v,
			revs    = small_revs,
			doc_len = u64(small_sz),
			iters   = per_thr,
			seed    = u64(0x99887766 + i * 131),
		}
		thrs[i] = thread.create(bench_reader_worker)
		thrs[i].data = &wargs[i]
		thread.start(thrs[i])
	}
	total_ok := 0
	for i in 0 ..< n_thr {
		thread.join(thrs[i])
		thread.destroy(thrs[i])
		total_ok += wargs[i].ok_count
	}
	conc_ms := time.duration_milliseconds(time.tick_since(t_conc0))
	conc_reads_s := f64(total_ok) / (conc_ms / 1000.0)

	// 4. Pack scan throughput on sealed pack-000001.kpak
	p1 := fmt.aprintf("%s/authority/packs/pack-000001.kpak", root)
	defer delete(p1)
	t_sc0 := time.tick_now()
	rep := kv.bc0_scan_pack(p1, 1)
	scan_ms := time.duration_milliseconds(time.tick_since(t_sc0))
	scan_mib_s := (f64(rep.data_end_offset) / 1_048_576.0) / (scan_ms / 1000.0)
	scan_frames := len(rep.frames)
	kv.scan_report_destroy(&rep)

	fmt.printf(
		"{{\"batch_200x4k_ms\":%.3f,\"batch_mib_s\":%.2f,\"packs_sealed_in_batch\":%d," +
		"\"ind_50x4k_tx_s\":%.1f,\"ind_50x4k_ms\":%.3f," +
		"\"large_1m_v1_ms\":%.3f,\"large_1m_v1_chunks\":%d,\"large_1m_v1_pack_bytes\":%d," +
		"\"large_1m_v2_ms\":%.3f,\"large_1m_v2_dedup_hits\":%d,\"large_1m_v2_chunk_writes\":%d,\"large_1m_v2_pack_bytes\":%d,\"fastcdc_dedup_savings_pct\":%.2f," +
		"\"bao_1m_excerpt_256b_us\":%.2f," +
		"\"concurrent_8t_reads\":%d,\"concurrent_8t_ms\":%.3f,\"concurrent_8t_reads_s\":%.1f," +
		"\"scan_pack1_frames\":%d,\"scan_pack1_ms\":%.3f,\"scan_pack1_mib_s\":%.2f}}\n",
		batch_ms, batch_mib_s, packs_sealed_batch,
		ind_tx_s, ind_ms,
		l1_ms, l1_chunks, l1_pack_bytes,
		l2_ms, l2_dedup_hits, l2_chunk_writes, l2_pack_bytes, dedup_saved_pct,
		bao_us_per_excerpt,
		total_ok, conc_ms, conc_reads_s,
		scan_frames, scan_ms, scan_mib_s,
	)
}
