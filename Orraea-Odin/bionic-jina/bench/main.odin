package bionic_jina_bench

import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import win "core:sys/windows"
import "core:time"
import bj "../src"
import bq "../../bionic-quant/src"

peak_ws_bytes :: proc() -> u64 {
	pmc: win.PROCESS_MEMORY_COUNTERS
	pmc.cb = size_of(win.PROCESS_MEMORY_COUNTERS)
	if win.GetProcessMemoryInfo(win.GetCurrentProcess(), &pmc, pmc.cb) {
		return u64(pmc.PeakWorkingSetSize)
	}
	return 0
}

format_hex :: proc(b: []u8, buf: []u8) -> string {
	hex := "0123456789abcdef"
	n := min(len(b), len(buf) / 2)
	for i in 0..<n {
		buf[i * 2] = hex[b[i] >> 4]
		buf[i * 2 + 1] = hex[b[i] & 0x0F]
	}
	return string(buf[:n * 2])
}

read_ids_bin :: proc(path: string, allocator := context.allocator) -> (seqs: [][]i32, flat: []i32, ok: bool) {
	raw, err := os.read_entire_file(path, context.allocator)
	if err != nil || len(raw) < 4 do return nil, nil, false
	defer delete(raw)
	n := int((^u32)(raw_data(raw))^)
	pos := 4
	total := 0
	p0 := pos
	for _ in 0..<n {
		if p0 + 4 > len(raw) do return nil, nil, false
		ln := int((^u32)(&raw[p0])^)
		p0 += 4 + ln * 4
		total += ln
	}
	if p0 != len(raw) do return nil, nil, false
	flat = make([]i32, total, allocator)
	seqs = make([][]i32, n, allocator)
	cur := 0
	for i in 0..<n {
		ln := int((^u32)(&raw[pos])^); pos += 4
		if ln > 0 {
			mem.copy(&flat[cur], &raw[pos], ln * 4)
			pos += ln * 4
		}
		seqs[i] = flat[cur : cur + ln]
		cur += ln
	}
	return seqs, flat, true
}

write_f32_bin :: proc(path: string, data: []f32) -> bool {
	bytes := ([^]u8)(raw_data(data))[:len(data) * 4]
	return os.write_entire_file(path, bytes) == nil
}

median_f64 :: proc(v: []f64) -> f64 {
	s := slice.clone(v, context.temp_allocator)
	slice.sort(s)
	return s[len(s) / 2]
}

p95_f64 :: proc(v: []f64) -> f64 {
	s := slice.clone(v, context.temp_allocator)
	slice.sort(s)
	idx := int(f64(len(s) - 1) * 0.95 + 0.5)
	return s[clamp(idx, 0, len(s) - 1)]
}

cmd_stamp :: proc(path: string) -> int {
	digest, ok := bj.crystal_stamp_file_blake3(path)
	if !ok {
		fmt.eprintfln("stamp FAILED for %s", path)
		return 1
	}
	hb: [64]u8
	fmt.printfln("Stamped %s -> blake3=%s", path, format_hex(digest[:], hb[:]))
	return 0
}

cmd_tokenize :: proc(crystal_path, texts_path, out_ids_bin: string) -> int {
	c, ok := bj.crystal_open(crystal_path, require_verified = true, keep_device_sections = false)
	if !ok {
		fmt.eprintln("crystal_open failed")
		return 1
	}
	defer bj.crystal_destroy(&c)

	tok: bj.Bpe_Tokenizer
	if !bj.bpe_tokenizer_init(&tok, c.bpe_raw) do return 1
	defer bj.bpe_tokenizer_destroy(&tok)

	raw, err := os.read_entire_file(texts_path, context.allocator)
	if err != nil || len(raw) < 4 {
		fmt.eprintfln("failed reading %s", texts_path)
		return 1
	}
	defer delete(raw)

	sc: bj.Bpe_Scratch
	bj.bpe_scratch_init(&sc)
	defer bj.bpe_scratch_destroy(&sc)

	// Input format: u32 N, then [u32 byte_len, utf8_bytes[byte_len]]
	n_texts := int((^u32)(raw_data(raw))^)
	out_buf := make([dynamic]u8, 0, n_texts * 128)
	defer delete(out_buf)
	append(&out_buf, ..mem.any_to_bytes(u32(n_texts)))

	pos := 4
	t0 := time.tick_now()
	for _ in 0..<n_texts {
		if pos + 4 > len(raw) do return 1
		blen := int((^u32)(&raw[pos])^); pos += 4
		if pos + blen > len(raw) do return 1
		txt := string(raw[pos : pos + blen]); pos += blen
		ids := bj.bpe_encode(&tok, txt, &sc, bj.MAX_SEQ_LEN, true)
		append(&out_buf, ..mem.any_to_bytes(u32(len(ids))))
		if len(ids) > 0 {
			append(&out_buf, ..([^]u8)(raw_data(ids))[:len(ids) * 4])
		}
	}
	ms := time.duration_milliseconds(time.tick_since(t0))
	if os.write_entire_file(out_ids_bin, out_buf[:]) != nil do return 1
	fmt.printfln("Tokenized %d texts in %.2f ms -> %s", n_texts, ms, out_ids_bin)
	return 0
}

cmd_embed_bin :: proc(crystal_path, ids_path: string, target_dim: int, out_path: string, use_cpu: bool, use_p5: bool, threads: int, tq4_out_path: string) -> int {
	c, ok := bj.crystal_open(crystal_path, require_verified = true, keep_device_sections = use_cpu)
	if !ok do return 1
	defer bj.crystal_destroy(&c)

	seqs, flat, r_ok := read_ids_bin(ids_path)
	if !r_ok do return 1
	defer { delete(seqs); delete(flat) }

	out := make([]f32, len(seqs) * target_dim)
	defer delete(out)
	use_fused_tq4 := !use_cpu && len(tq4_out_path) > 0 && target_dim == bj.HIDDEN_SIZE
	out_tq4 := make([]u8, len(seqs) * bq.PACKED_BYTES if use_fused_tq4 else 0)
	defer if len(out_tq4) > 0 do delete(out_tq4)

	if use_cpu {
		ce: bj.Cpu_Engine
		prof := bj.Jina_Profile.P5_Proj_Cpu if use_p5 else bj.Jina_Profile.P3_Packed_Cpu
		if !bj.cpu_engine_init(&ce, &c, prof, threads, bj.DEFAULT_GPU_MICROBATCH_TOKENS) do return 1
		defer bj.cpu_engine_destroy(&ce)

		idx := 0
		for idx < len(seqs) {
			b_n := 0
			ts := 0
			for idx + b_n < len(seqs) && b_n < 24 {
				sl := max(1, len(seqs[idx + b_n]))
				if b_n > 0 && ts + sl > bj.DEFAULT_GPU_MICROBATCH_TOKENS do break
				ts += sl
				b_n += 1
			}
			dst := out[idx * target_dim : (idx + b_n) * target_dim]
			if !bj.cpu_embed_tokens(&ce, &c, seqs[idx : idx + b_n], target_dim, dst) do return 1
			idx += b_n
		}
	} else {
		ge: bj.Gpu_Engine
		if !bj.gpu_engine_init(&ge, &c) do return 1
		defer bj.gpu_engine_destroy(&ge)

		idx := 0
		for idx < len(seqs) {
			b_n := 0
			ts := 0
			for idx + b_n < len(seqs) && b_n < bj.DEFAULT_GPU_MICROBATCH_SEQS {
				sl := max(1, len(seqs[idx + b_n]))
				if b_n > 0 && ts + sl > bj.DEFAULT_GPU_MICROBATCH_TOKENS do break
				ts += sl
				b_n += 1
			}
			dst := out[idx * target_dim : (idx + b_n) * target_dim]
			if use_fused_tq4 {
				tdst := out_tq4[idx * bq.PACKED_BYTES : (idx + b_n) * bq.PACKED_BYTES]
				if !bj.gpu_embed_tokens_and_tq4(&ge, &c, seqs[idx : idx + b_n], dst, tdst, nil) do return 1
			} else {
				if !bj.gpu_embed_tokens(&ge, &c, seqs[idx : idx + b_n], target_dim, dst) do return 1
			}
			idx += b_n
		}
	}

	if !write_f32_bin(out_path, out) do return 1
	if use_fused_tq4 {
		if os.write_entire_file(tq4_out_path, out_tq4) != nil do return 1
	}
	fmt.printfln("Embedded %d seqs (dim=%d, cpu=%v, p5=%v) -> %s", len(seqs), target_dim, use_cpu, use_p5, out_path)
	return 0
}

cmd_bench_gpu :: proc(crystal_path, q_path, d_path: string) -> int {
	t_cold0 := time.tick_now()
	c, ok := bj.crystal_open(crystal_path, require_verified = true, keep_device_sections = false)
	if !ok do return 1
	defer bj.crystal_destroy(&c)

	ge: bj.Gpu_Engine
	if !bj.gpu_engine_init(&ge, &c) do return 1
	defer bj.gpu_engine_destroy(&ge)
	cold_ms := time.duration_milliseconds(time.tick_since(t_cold0))

	q_seqs, q_flat, q_ok := read_ids_bin(q_path)
	d_seqs, d_flat, d_ok := read_ids_bin(d_path)
	if !q_ok || !d_ok do return 1
	defer { delete(q_seqs); delete(q_flat); delete(d_seqs); delete(d_flat) }

	sq_toks := len(q_seqs[0])
	q_toks := len(q_flat)
	d_toks := len(d_flat)

	out_q := make([]f32, max(len(q_seqs), len(d_seqs)) * bj.HIDDEN_SIZE)
	out_q_b := make([]f32, len(q_seqs) * bj.HIDDEN_SIZE)
	defer { delete(out_q); delete(out_q_b) }

	run_batches :: proc(ge: ^bj.Gpu_Engine, c: ^bj.Crystal, seqs: [][]i32, out: []f32) -> bool {
		idx := 0
		for idx < len(seqs) {
			b_n := 0
			ts := 0
			for idx + b_n < len(seqs) && b_n < bj.DEFAULT_GPU_MICROBATCH_SEQS {
				sl := max(1, len(seqs[idx + b_n]))
				if b_n > 0 && ts + sl > bj.DEFAULT_GPU_MICROBATCH_TOKENS do break
				ts += sl
				b_n += 1
			}
			if !bj.gpu_embed_tokens(ge, c, seqs[idx : idx + b_n], bj.HIDDEN_SIZE, out) do return false
			idx += b_n
		}
		return true
	}

	// Warmup graphs + verify bitwise determinism
	if !bj.gpu_embed_tokens(&ge, &c, q_seqs[:1], bj.HIDDEN_SIZE, out_q) do return 1
	if !run_batches(&ge, &c, q_seqs, out_q[:len(q_seqs) * bj.HIDDEN_SIZE]) do return 1
	if !run_batches(&ge, &c, q_seqs, out_q_b) do return 1

	max_det := f32(0)
	for i in 0..<len(out_q_b) {
		d := abs(out_q[i] - out_q_b[i])
		if d > max_det do max_det = d
	}

	if !run_batches(&ge, &c, d_seqs, out_q[:len(d_seqs) * bj.HIDDEN_SIZE]) do return 1

	sq_lats := make([]f64, 9)
	q_lats := make([]f64, 9)
	d_lats := make([]f64, 7)
	defer { delete(sq_lats); delete(q_lats); delete(d_lats) }

	for r in 0..<9 {
		t0 := time.tick_now()
		_ = bj.gpu_embed_tokens(&ge, &c, q_seqs[:1], bj.HIDDEN_SIZE, out_q)
		sq_lats[r] = time.duration_milliseconds(time.tick_since(t0))
	}
	for r in 0..<9 {
		t0 := time.tick_now()
		_ = run_batches(&ge, &c, q_seqs, out_q)
		q_lats[r] = time.duration_milliseconds(time.tick_since(t0))
	}
	for r in 0..<7 {
		t0 := time.tick_now()
		_ = run_batches(&ge, &c, d_seqs, out_q)
		d_lats[r] = time.duration_milliseconds(time.tick_since(t0))
	}

	sq_p50 := median_f64(sq_lats)
	sq_p95 := p95_f64(sq_lats)
	q_p50  := median_f64(q_lats)
	q_p95  := p95_f64(q_lats)
	d_p50  := median_f64(d_lats)
	d_p95  := p95_f64(d_lats)

	pws := peak_ws_bytes()
	tel := ge.telemetry
	fmt.printfln("BENCH_GPU [%s] vocab=%v device=%s", crystal_path, tel.vocab_format, ge.drv.device_name)
	fmt.printfln("  B1_cold_load_ms=%.2f (init=%.2f) | VRAM: weights=%.2f MiB scratch=%.2f MiB delta=%.2f MiB | graphs=%d | PeakWS=%.2f MiB (%d B)",
		cold_ms, tel.last_load_ms, f64(tel.vram_weights_bytes)/1048576.0, f64(tel.vram_scratch_bytes)/1048576.0,
		f64(tel.vram_delta_bytes)/1048576.0, tel.captured_graphs, f64(pws)/1048576.0, pws)
	fmt.printfln("  B2_SQ(tok=%d): p50=%.3f ms p95=%.3f ms (%.1f tok/s)", sq_toks, sq_p50, sq_p95, f64(sq_toks)/(sq_p50*1e-3))
	fmt.printfln("  B2_Q32(tok=%d): p50=%.3f ms p95=%.3f ms (%.1f tok/s) det_max_abs=%.8f", q_toks, q_p50, q_p95, f64(q_toks)/(q_p50*1e-3), max_det)
	fmt.printfln("  B3_DOCS(tok=%d): p50=%.3f ms p95=%.3f ms (%.1f tok/s)", d_toks, d_p50, d_p95, f64(d_toks)/(d_p50*1e-3))
	return 0
}

cmd_bench_cpu :: proc(crystal_path, q_path, d_path: string, threads: int, use_p5: bool) -> int {
	c, ok := bj.crystal_open(crystal_path, require_verified = true, keep_device_sections = true)
	if !ok do return 1
	defer bj.crystal_destroy(&c)

	prof := bj.Jina_Profile.P5_Proj_Cpu if use_p5 else bj.Jina_Profile.P3_Packed_Cpu
	ce: bj.Cpu_Engine
	if !bj.cpu_engine_init(&ce, &c, prof, threads, bj.DEFAULT_GPU_MICROBATCH_TOKENS) do return 1
	defer bj.cpu_engine_destroy(&ce)

	q_seqs, q_flat, q_ok := read_ids_bin(q_path)
	d_seqs, d_flat, d_ok := read_ids_bin(d_path)
	if !q_ok || !d_ok do return 1
	defer { delete(q_seqs); delete(q_flat); delete(d_seqs); delete(d_flat) }

	run_cpu_batches :: proc(ce: ^bj.Cpu_Engine, c: ^bj.Crystal, seqs: [][]i32, out: []f32) -> bool {
		idx := 0
		for idx < len(seqs) {
			b_n := 0
			ts := 0
			for idx + b_n < len(seqs) && b_n < bj.DEFAULT_GPU_MICROBATCH_SEQS {
				sl := max(1, len(seqs[idx + b_n]))
				if b_n > 0 && ts + sl > bj.DEFAULT_GPU_MICROBATCH_TOKENS do break
				ts += sl
				b_n += 1
			}
			if !bj.cpu_embed_tokens(ce, c, seqs[idx : idx + b_n], bj.HIDDEN_SIZE, out[idx * bj.HIDDEN_SIZE : (idx + b_n) * bj.HIDDEN_SIZE]) {
				return false
			}
			idx += b_n
		}
		return true
	}

	out := make([]f32, max(len(q_seqs), len(d_seqs)) * bj.HIDDEN_SIZE)
	defer delete(out)

	if !bj.cpu_embed_tokens(&ce, &c, q_seqs[:1], bj.HIDDEN_SIZE, out) do return 1
	if !run_cpu_batches(&ce, &c, d_seqs, out) do return 1

	sq_lats := make([]f64, 5)
	d_lats := make([]f64, 3)
	defer { delete(sq_lats); delete(d_lats) }

	for r in 0..<5 {
		t0 := time.tick_now()
		if !bj.cpu_embed_tokens(&ce, &c, q_seqs[:1], bj.HIDDEN_SIZE, out) do return 1
		sq_lats[r] = time.duration_milliseconds(time.tick_since(t0))
	}
	for r in 0..<3 {
		t0 := time.tick_now()
		if !run_cpu_batches(&ce, &c, d_seqs, out) do return 1
		d_lats[r] = time.duration_milliseconds(time.tick_since(t0))
	}

	sq_p50 := median_f64(sq_lats)
	d_p50  := median_f64(d_lats)
	pws := peak_ws_bytes()
	fmt.printfln("BENCH_CPU [%s] prof=%v threads=%d load=%.2f ms trunk=%.2f MiB PeakWS=%.2f MiB",
		crystal_path, prof, threads, ce.telemetry.last_load_ms, f64(ce.ram_bytes)/1048576.0, f64(pws)/1048576.0)
	fmt.printfln("  SQ(tok=%d): p50=%.3f ms | B4_DOCS(tok=%d): p50=%.3f ms (%.1f tok/s)",
		len(q_seqs[0]), sq_p50, len(d_flat), d_p50, f64(len(d_flat))/(d_p50*1e-3))
	return 0
}

cmd_bench_e2e :: proc(crystal_path, texts_path: string) -> int {
	c, ok := bj.crystal_open(crystal_path, require_verified = true, keep_device_sections = false)
	if !ok do return 1
	defer bj.crystal_destroy(&c)

	tok: bj.Bpe_Tokenizer
	if !bj.bpe_tokenizer_init(&tok, c.bpe_raw) do return 1
	defer bj.bpe_tokenizer_destroy(&tok)

	sc: bj.Bpe_Scratch
	bj.bpe_scratch_init(&sc)
	defer bj.bpe_scratch_destroy(&sc)

	ge: bj.Gpu_Engine
	if !bj.gpu_engine_init(&ge, &c) do return 1
	defer bj.gpu_engine_destroy(&ge)

	raw, err := os.read_entire_file(texts_path, context.allocator)
	if err != nil do return 1
	defer delete(raw)
	lines := strings.split_lines(string(raw), context.allocator)
	defer delete(lines)
	n := len(lines)
	if n > 0 && len(lines[n - 1]) == 0 do n -= 1
	texts := lines[:n]

	sids := make([]u64, n)
	acls := make([]u64, n)
	for i in 0..<n {
		sids[i] = u64(i + 1)
		acls[i] = 1
	}
	defer { delete(sids); delete(acls) }

	space := bq.Space_ID{0 = 0x11, 1 = 0x22, 2 = 0x33}

	// Warmup directory + fused TQ4 epilogue
	{
		dir := bq.cow_directory_init(space, true)
		defer bq.cow_directory_destroy(&dir)
		_, _ = bj.jina_embed_into_bionic_quant(&ge, &c, &tok, &sc, &dir, 1, sids, acls, texts)
		free_all(context.temp_allocator)
	}

	fused_lats := make([]f64, 5)
	split_lats := make([]f64, 5)
	defer { delete(fused_lats); delete(split_lats) }

	for r in 0..<5 {
		dir := bq.cow_directory_init(space, true)
		t0 := time.tick_now()
		_, _ = bj.jina_embed_into_bionic_quant(&ge, &c, &tok, &sc, &dir, 1, sids, acls, texts)
		fused_lats[r] = time.duration_milliseconds(time.tick_since(t0))
		bq.cow_directory_destroy(&dir)
		free_all(context.temp_allocator)
	}

	// Compare vs unfused GPU f32 + CPU cow_upsert_file
	for r in 0..<5 {
		dir := bq.cow_directory_init(space, true)
		t0 := time.tick_now()
		vecs := make([]f32, n * bq.DIMENSION, context.temp_allocator)
		all_toks := make([][]i32, n, context.temp_allocator)
		for i in 0..<n {
			e := bj.bpe_encode(&tok, texts[i], &sc, bj.MAX_SEQ_LEN, true)
			cp := make([]i32, len(e), context.temp_allocator)
			copy(cp, e)
			all_toks[i] = cp
		}
		idx := 0
		for idx < n {
			bc := 0; ts := 0
			for idx + bc < n && bc < bj.DEFAULT_GPU_MICROBATCH_SEQS {
				sl := max(1, len(all_toks[idx + bc]))
				if bc > 0 && ts + sl > bj.DEFAULT_GPU_MICROBATCH_TOKENS do break
				ts += sl; bc += 1
			}
			_ = bj.gpu_embed_tokens(&ge, &c, all_toks[idx:idx+bc], bq.DIMENSION, vecs[idx*bq.DIMENSION:(idx+bc)*bq.DIMENSION])
			idx += bc
		}
		rows := make([]bq.Directory_Row_Input, n, context.temp_allocator)
		for i in 0..<n {
			rows[i] = bq.Directory_Row_Input{symbol_id = sids[i], acl_mask = acls[i], vector = vecs[i*bq.DIMENSION:(i+1)*bq.DIMENSION]}
		}
		_, _ = bq.cow_upsert_file(&dir, 1, rows, true)
		split_lats[r] = time.duration_milliseconds(time.tick_since(t0))
		bq.cow_directory_destroy(&dir)
		free_all(context.temp_allocator)
	}

	fmt.printfln("B5_E2E_EMBED_TO_SLAB (%d docs): fused_gpu_tq4=%.3f ms vs unfused_cpu_quant=%.3f ms (speedup=%.2fx)",
		n, median_f64(fused_lats), median_f64(split_lats), median_f64(split_lats)/median_f64(fused_lats))
	return 0
}

cmd_eval_tq4 :: proc(docs_f32_path, gpu_tq4_path, queries_f32_path: string) -> int {
	raw_d, okd := os.read_entire_file(docs_f32_path, context.allocator)
	raw_t, okt := os.read_entire_file(gpu_tq4_path, context.allocator)
	raw_q, okq := os.read_entire_file(queries_f32_path, context.allocator)
	if okd != nil || okt != nil || okq != nil do return 1
	defer { delete(raw_d); delete(raw_t); delete(raw_q) }

	n_docs := len(raw_d) / (bq.DIMENSION * 4)
	n_q    := len(raw_q) / (bq.DIMENSION * 4)
	docs   := ([^]f32)(raw_data(raw_d))[:n_docs * bq.DIMENSION]
	gtq4   := raw_t[:n_docs * bq.PACKED_BYTES]
	qs     := ([^]f32)(raw_data(raw_q))[:n_q * bq.DIMENSION]

	space := bq.Space_ID{}
	plan := bq.hadamard_plan_init(space)
	work: [bq.DIMENSION]f32
	dec: [bq.DIMENSION]f32
	qv: bq.Quantized_Vector

	exact_nibs := 0
	tot_nibs := n_docs * bq.DIMENSION
	had_sq_err := f64(0)
	uni_sq_err := f64(0)

	// Build Cow_Directory with GPU TQ4 slabs & CPU TQ4 slabs to verify Recall@10 delta
	dir_gpu := bq.cow_directory_init(space, true)
	dir_cpu := bq.cow_directory_init(space, true)
	defer { bq.cow_directory_destroy(&dir_gpu); bq.cow_directory_destroy(&dir_cpu) }

	rows_gpu := make([]bq.Directory_Prequantized_Row, n_docs)
	rows_cpu := make([]bq.Directory_Row_Input, n_docs)
	defer { delete(rows_gpu); delete(rows_cpu) }

	for i in 0..<n_docs {
		v := docs[i*bq.DIMENSION : (i+1)*bq.DIMENSION]
		_ = bq.quantize_vector_with_plan(v, plan, &qv, work[:])
		_ = bq.decode_vector_with_plan(qv, plan, dec[:], work[:])

		g_slice := gtq4[i*bq.PACKED_BYTES : (i+1)*bq.PACKED_BYTES]
		for p in 0..<bq.PACKED_BYTES {
			if (g_slice[p] & 0x0F) == (qv.codes[p] & 0x0F) do exact_nibs += 1
			if (g_slice[p] >> 4) == (qv.codes[p] >> 4) do exact_nibs += 1
		}

		max_a := f32(0)
		for x in v { if abs(x) > max_a do max_a = abs(x) }
		step := max_a / 7.0 if max_a > 0 else f32(1)
		for d in 0..<bq.DIMENSION {
			dh := f64(v[d] - dec[d])
			had_sq_err += dh * dh
			qc := clamp(f32(int(v[d] / step + (0.5 if v[d] >= 0 else -0.5))), -7.0, 7.0) * step
			du := f64(v[d] - qc)
			uni_sq_err += du * du
		}

		rg := bq.Directory_Prequantized_Row{
			symbol_id = u64(i + 1), acl_mask = 1, vector = v, norm = 1.0,
		}
		copy(rg.codes[:], g_slice)
		for d in 0..<bq.DIMENSION {
			p := g_slice[d >> 1]
			code := p & 0x0F if (d & 1) == 0 else p >> 4
			if code >= 8 do rg.bq1_bits[d >> 3] |= u8(1) << u32(d & 7)
		}
		rows_gpu[i] = rg
		rows_cpu[i] = bq.Directory_Row_Input{symbol_id = u64(i + 1), acl_mask = 1, vector = v}
	}
	_, _ = bq.cow_upsert_prequantized_file(&dir_gpu, 1, rows_gpu, true)
	_, _ = bq.cow_upsert_file(&dir_cpu, 1, rows_cpu, true)

	sg, _ := bq.cow_acquire(&dir_gpu, 0); defer bq.cow_release(&dir_gpu, sg)
	sc, _ := bq.cow_acquire(&dir_cpu, 0); defer bq.cow_release(&dir_cpu, sc)

	sc_g: bq.Search_Scratch
	sc_c: bq.Search_Scratch
	r10_gpu, r10_cpu := f64(0), f64(0)
	exact_top10 := [10]u64{}
	for qi in 0..<n_q {
		qv_f := qs[qi*bq.DIMENSION : (qi+1)*bq.DIMENSION]
		// Exact top-10 ground truth by brute-force f32 dot
		scores := make([]struct{idx: int, s: f32}, n_docs, context.temp_allocator)
		for di in 0..<n_docs {
			dv := docs[di*bq.DIMENSION : (di+1)*bq.DIMENSION]
			dot := f32(0)
			for d in 0..<bq.DIMENSION { dot += qv_f[d] * dv[d] }
			scores[di] = {di, dot}
		}
		slice.sort_by(scores, proc(a, b: struct{idx: int, s: f32}) -> bool { return a.s > b.s })
		for k in 0..<10 { exact_top10[k] = u64(scores[k].idx + 1) }
		free_all(context.temp_allocator)

		opts := bq.Search_Options{query_acl = 1, result_k = 10, bq1_shortlist = 128}
		_, _ = bq.search_bq1_funnel_top64_exact10(sg.root.view, qv_f, opts, &sc_g)
		_, _ = bq.search_bq1_funnel_top64_exact10(sc.root.view, qv_f, opts, &sc_c)
		hg, hc := 0, 0
		for k in 0..<min(10, sc_g.result_len) {
			if slice.contains(exact_top10[:], sc_g.results[k].symbol_id) do hg += 1
		}
		for k in 0..<min(10, sc_c.result_len) {
			if slice.contains(exact_top10[:], sc_c.results[k].symbol_id) do hc += 1
		}
		r10_gpu += f64(hg) / 10.0
		r10_cpu += f64(hc) / 10.0
	}

	tot_elems := f64(n_docs * bq.DIMENSION)
	mse_had := had_sq_err / tot_elems
	mse_uni := uni_sq_err / tot_elems
	fmt.printfln("EVAL_TQ4 (%d docs, %d queries): nibble_match=%.4f%% | mse_bionic_had=%.6e mse_legacy_uni=%.6e ratio=%.2fx | R@10_gpu=%.4f R@10_cpu=%.4f delta=%+.4f",
		n_docs, n_q, f64(exact_nibs)*100.0/f64(tot_nibs),
		mse_had, mse_uni, mse_uni/max(mse_had, 1e-18),
		r10_gpu/f64(n_q), r10_cpu/f64(n_q), (r10_gpu-r10_cpu)/f64(n_q))
	return 0
}

main :: proc() {
	if len(os.args) < 2 {
		fmt.eprintln("Usage: bionic-jina-bench <stamp|tokenize|embed-bin|bench-gpu|bench-cpu|bench-e2e> ...")
		os.exit(1)
	}
	cmd := os.args[1]
	rc := 1
	switch cmd {
	case "stamp":
		if len(os.args) >= 3 do rc = cmd_stamp(os.args[2])
	case "tokenize":
		if len(os.args) >= 5 do rc = cmd_tokenize(os.args[2], os.args[3], os.args[4])
	case "embed-bin":
		if len(os.args) >= 6 {
			td, _ := strconv.parse_int(os.args[4])
			use_cpu := slice.contains(os.args[6:], "--cpu")
			use_p5  := slice.contains(os.args[6:], "--p5")
			threads := bj.CPU_DEFAULT_THREADS
			tq4_path := ""
			for i := 6; i + 1 < len(os.args); i += 1 {
				if os.args[i] == "--threads" { threads, _ = strconv.parse_int(os.args[i+1]) }
				if os.args[i] == "--tq4" { tq4_path = os.args[i+1] }
			}
			rc = cmd_embed_bin(os.args[2], os.args[3], td, os.args[5], use_cpu, use_p5, threads, tq4_path)
		}
	case "bench-gpu":
		if len(os.args) >= 5 do rc = cmd_bench_gpu(os.args[2], os.args[3], os.args[4])
	case "bench-cpu":
		if len(os.args) >= 5 {
			use_p5 := slice.contains(os.args[5:], "--p5")
			threads := bj.CPU_DEFAULT_THREADS
			for i := 5; i + 1 < len(os.args); i += 1 {
				if os.args[i] == "--threads" { threads, _ = strconv.parse_int(os.args[i+1]) }
			}
			rc = cmd_bench_cpu(os.args[2], os.args[3], os.args[4], threads, use_p5)
		}
	case "bench-e2e":
		if len(os.args) >= 4 do rc = cmd_bench_e2e(os.args[2], os.args[3])
	case "eval-tq4":
		if len(os.args) >= 5 do rc = cmd_eval_tq4(os.args[2], os.args[3], os.args[4])
	case:
		fmt.eprintfln("Unknown command: %s", cmd)
	}
	os.exit(rc)
}
