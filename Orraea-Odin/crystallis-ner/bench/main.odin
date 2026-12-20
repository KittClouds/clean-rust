package main

import "core:encoding/json"
import "core:fmt"
import "core:math"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import win "core:sys/windows"
import "core:time"

import cner "../src"
import sub "../../pharos-substrate/src"

Passage_Row :: struct {
	id:   string,
	text: string,
}

Oracle_Entity :: struct {
	text:  string,
	label: string,
	score: f32,
	start: u32,
	end:   u32,
}

Oracle_Row :: struct {
	id:       string,
	entities: []Oracle_Entity,
}

Story_Schema :: struct {
	labels: []string,
}

print_hex32 :: proc(h: [32]u8) {
	for b in h {
		fmt.printf("%02x", b)
	}
}

parse_jsonl_passages :: proc(path: string, allocator := context.allocator) -> ([dynamic]Passage_Row, bool) {
	raw, err := os.read_entire_file(path, allocator)
	if err != nil do return nil, false
	defer delete(raw, allocator)
	rows := make([dynamic]Passage_Row, 0, 64, allocator)
	txt := string(raw)
	for line in strings.split_lines_iterator(&txt) {
		trimmed := strings.trim_space(line)
		if len(trimmed) == 0 do continue
		pr: Passage_Row
		if json.unmarshal_string(trimmed, &pr, .JSON, allocator) == nil {
			append(&rows, pr)
		}
	}
	return rows, true
}

parse_jsonl_oracle :: proc(path: string, allocator := context.allocator) -> (map[string]Oracle_Row, bool) {
	raw, err := os.read_entire_file(path, allocator)
	if err != nil do return nil, false
	defer delete(raw, allocator)
	m := make(map[string]Oracle_Row, 64, allocator)
	txt := string(raw)
	for line in strings.split_lines_iterator(&txt) {
		trimmed := strings.trim_space(line)
		if len(trimmed) == 0 do continue
		or: Oracle_Row
		if json.unmarshal_string(trimmed, &or, .JSON, allocator) == nil {
			m[or.id] = or
		}
	}
	return m, true
}

run_gold_probe :: proc(crystal_path: string, passages_path: string, oracle_path: string, warmup_runs := 2, bench_runs := 3, use_graphs := true) {
	t_load0 := time.now()
	c, ok := cner.crystal_load(crystal_path, require_verified = true, keep_device_sections = false)
	if !ok {
		fmt.eprintfln("Failed loading verified crystal: %s", crystal_path)
		os.exit(1)
	}
	defer cner.crystal_destroy(&c)

	eng: cner.Gpu_Engine
	if !cner.gpu_engine_init(&eng, &c, max_batch = 1, max_q = 16, enable_graphs = use_graphs) {
		fmt.eprintln("Failed initializing GPU engine")
		os.exit(1)
	}
	defer cner.gpu_engine_destroy(&eng)
	load_ms := time.duration_milliseconds(time.since(t_load0))

	tel := cner.gpu_telemetry(&eng)
	fmt.printf("=== Crystallis-NER GPU Telemetry ===\n")
	fmt.printf("  Crystal:    %s (%.2f MiB, mode=%v)\n", crystal_path, f64(tel.file_bytes)/(1024*1024), tel.mode)
	fmt.printf("  BLAKE3:     "); print_hex32(tel.blake3); fmt.printf(" (verified=%v)\n", tel.verified)
	fmt.printf("  Device:     %s | Load: %.2f ms\n", eng.drv.device_name, load_ms)
	fmt.printf("  VRAM:       weights=%.2f MiB | scratch=%.2f MiB | delta=%.2f MiB | HostVocab=%.2f MiB\n",
		f64(tel.vram_weights_bytes)/(1024*1024),
		f64(tel.vram_scratch_bytes)/(1024*1024),
		f64(tel.vram_total_delta)/(1024*1024),
		f64(tel.host_vocab_bytes)/(1024*1024))

	passages, pok := parse_jsonl_passages(passages_path)
	if !pok {
		fmt.eprintln("Failed loading passages")
		os.exit(1)
	}
	oracles, ook := parse_jsonl_oracle(oracle_path)
	if !ook {
		fmt.eprintln("Failed loading oracle")
		os.exit(1)
	}

	labels := []string{"character", "faction", "location", "item", "concept"}
	s: cner.Ner_Scratch
	cner.scratch_init(&s)
	defer cner.scratch_destroy(&s)

	// Warmup (captures CUDA Graphs across active buckets!)
	for _ in 0..<warmup_runs {
		for p in passages {
			_, _ = cner.gpu_extract(&eng, p.text, labels, &s, 0.5, true)
		}
	}

	// Timed runs
	run_ms := make([]f64, bench_runs)
	defer delete(run_ms)
	for r in 0..<bench_runs {
		t0 := time.now()
		for p in passages {
			_, _ = cner.gpu_extract(&eng, p.text, labels, &s, 0.5, true)
		}
		run_ms[r] = time.duration_milliseconds(time.since(t0))
	}
	slice.sort(run_ms)
	med_ms := run_ms[len(run_ms)/2]

	// Exact parity scoring vs Oracle
	tp := 0; fp := 0; fn := 0
	total_pred := 0
	max_score_diff: f32 = 0.0
	for p in passages {
		preds, eok := cner.gpu_extract(&eng, p.text, labels, &s, 0.5, true)
		if !eok do os.exit(2)
		total_pred += len(preds)
		or := oracles[p.id]

		for oe in or.entities {
			matched := false
			for pm in preds {
				if pm.start_byte == oe.start && pm.end_byte == oe.end && pm.label == oe.label {
					matched = true
					d := math.abs(pm.score - oe.score)
					if d > max_score_diff do max_score_diff = d
					break
				}
			}
			if matched do tp += 1
			else {
				fn += 1
				fmt.printfln("  FN [%s]: (%d..%d) %s %q (oracle=%.4f)", p.id, oe.start, oe.end, oe.label, oe.text, oe.score)
			}
		}
		for pm in preds {
			matched := false
			for oe in or.entities {
				if pm.start_byte == oe.start && pm.end_byte == oe.end && pm.label == oe.label {
					matched = true; break
				}
			}
			if !matched {
				fp += 1
				fmt.printfln("  FP [%s]: (%d..%d) %s %q (pred=%.4f)", p.id, pm.start_byte, pm.end_byte, pm.label, pm.text, pm.score)
			}
		}
	}

	prec := f64(tp) / f64(max(1, tp + fp))
	rec  := f64(tp) / f64(max(1, tp + fn))
	f1   := 2.0 * prec * rec / max(1e-9, prec + rec)
	fmt.printfln("GoldProbe [%s]: passages=%d preds=%d TP=%d FP=%d FN=%d P=%.6f R=%.6f F1=%.6f max_score_diff=%.6e",
		crystal_path, len(passages), total_pred, tp, fp, fn, prec, rec, f1, max_score_diff)
	fmt.printfln("  Speed: median=%.2f ms for %d passages (%.2f ms/passage), captured_graphs=%d",
		med_ms, len(passages), med_ms / f64(max(1, len(passages))), eng.graph_count)
	fmt.printf("  AtlasCard: GLiNER 2.5 Small | Crystallis-NER %v | On disk · Verified · Loaded · Ready | Files=1 · %.2f MiB | VRAM=%.2f MiB | Pin=%02x%02x%02x%02x\n",
		tel.mode, f64(tel.file_bytes)/(1024*1024), f64(tel.vram_total_delta)/(1024*1024),
		tel.blake3[0], tel.blake3[1], tel.blake3[2], tel.blake3[3])
}

run_cpu_probe :: proc(crystal_path: string, passages_path: string, oracle_path: string) {
	t_load0 := time.now()
	c, ok := cner.crystal_load(crystal_path, require_verified = true, keep_device_sections = false)
	if !ok {
		fmt.eprintfln("Failed loading verified crystal: %s", crystal_path)
		os.exit(1)
	}
	defer cner.crystal_destroy(&c)

	eng: cner.Cpu_Engine
	if !cner.cpu_engine_init(&eng, &c, max_q = 16) {
		fmt.eprintln("Failed initializing CPU engine")
		os.exit(1)
	}
	defer cner.cpu_engine_destroy(&eng)
	load_ms := time.duration_milliseconds(time.since(t_load0))

	fmt.printf("=== Crystallis-NER CPU Telemetry ===\n")
	fmt.printf("  Crystal:    %s (%.2f MiB, mode=%v, blake3_ok=%v)\n",
		crystal_path, f64(len(c.raw_bytes))/(1024*1024), c.mode, c.verified)
	fmt.printf("  CPU RAM:    engine=%.2f MiB | Load: %.2f ms\n",
		f64(eng.ram_bytes)/(1024*1024), load_ms)

	passages, pok := parse_jsonl_passages(passages_path)
	if !pok do os.exit(1)
	oracles, ook := parse_jsonl_oracle(oracle_path)
	if !ook do os.exit(1)

	labels := []string{"character", "faction", "location", "item", "concept"}
	s: cner.Ner_Scratch
	cner.scratch_init(&s)
	defer cner.scratch_destroy(&s)

	t0 := time.now()
	tp := 0; fp := 0; fn := 0; total_pred := 0
	max_score_diff: f32 = 0.0
	for p in passages {
		preds, eok := cner.cpu_extract(&eng, p.text, labels, &s, 0.5, true)
		if !eok do os.exit(2)
		total_pred += len(preds)
		or := oracles[p.id]
		for oe in or.entities {
			matched := false
			for pm in preds {
				if pm.start_byte == oe.start && pm.end_byte == oe.end && pm.label == oe.label {
					matched = true
					d := math.abs(pm.score - oe.score)
					if d > max_score_diff do max_score_diff = d
					break
				}
			}
			if matched do tp += 1
			else do fn += 1
		}
		for pm in preds {
			matched := false
			for oe in or.entities {
				if pm.start_byte == oe.start && pm.end_byte == oe.end && pm.label == oe.label {
					matched = true; break
				}
			}
			if !matched do fp += 1
		}
	}
	elapsed_ms := time.duration_milliseconds(time.since(t0))
	prec := f64(tp) / f64(max(1, tp + fp))
	rec  := f64(tp) / f64(max(1, tp + fn))
	f1   := 2.0 * prec * rec / max(1e-9, prec + rec)
	fmt.printfln("CpuProbe [%s]: passages=%d preds=%d TP=%d FP=%d FN=%d P=%.6f R=%.6f F1=%.6f max_score_diff=%.6e",
		crystal_path, len(passages), total_pred, tp, fp, fn, prec, rec, f1, max_score_diff)
	fmt.printfln("  Speed: %.2f ms for %d passages (%.2f ms/passage)",
		elapsed_ms, len(passages), elapsed_ms / f64(max(1, len(passages))))
}

Doc_Window :: struct {
	index:      u32,
	chapter:    u32,
	byte_start: u32,
	byte_end:   u32,
}

build_chapter_windows :: proc(text: string, size := 384, overlap := 64) -> [dynamic]Doc_Window {
	words := make([dynamic]cner.Word_Token, 0, len(text) / 4)
	defer delete(words)
	cner.split_words(text, &words)

	chunks := make([dynamic]Doc_Window, 0, 128)
	if len(words) == 0 do return chunks

	// Match chunk.rs::chapter_starts (case-insensitive "chapter " after leading ASCII whitespace)
	starts := make([dynamic]u32, 0, 64)
	defer delete(starts)
	append(&starts, 0)
	n := len(text)
	pos := 0
	for pos < n {
		ls := pos
		trim := ls
		for trim < n && (text[trim] == ' ' || text[trim] == '\t' || text[trim] == '\r' || text[trim] == '\v' || text[trim] == '\f') {
			trim += 1
		}
		if trim + 8 <= n {
			hdr := text[trim : trim + 8]
			if strings.equal_fold(hdr, "chapter ") {
				append(&starts, u32(trim))
			}
		}
		// Advance past next '\n'
		for pos < n && text[pos] != '\n' do pos += 1
		if pos < n && text[pos] == '\n' do pos += 1
	}

	// Map byte offsets -> word index via partition_point(word.end_byte <= b)
	chap_words := make([dynamic]int, 0, len(starts) + 2)
	defer delete(chap_words)
	for b in starts {
		lo := 0; hi := len(words)
		for lo < hi {
			mid := (lo + hi) / 2
			if words[mid].end_byte <= b {
				lo = mid + 1
			} else {
				hi = mid
			}
		}
		append(&chap_words, lo)
	}
	slice.sort(chap_words[:])
	// Dedup
	w_idx := 0
	for v in chap_words {
		if w_idx == 0 || chap_words[w_idx - 1] != v {
			chap_words[w_idx] = v
			w_idx += 1
		}
	}
	resize(&chap_words, w_idx)
	if chap_words[0] != 0 {
		inject_at(&chap_words, 0, 0)
	}
	if chap_words[len(chap_words) - 1] != len(words) {
		append(&chap_words, len(words))
	}

	step := size - overlap
	for ch := 0; ch < len(chap_words) - 1; ch += 1 {
		rs := chap_words[ch]
		re := chap_words[ch + 1]
		st := rs
		for st < re {
			en := min(st + size, re)
			append(&chunks, Doc_Window{
				index      = u32(len(chunks)),
				chapter    = u32(ch),
				byte_start = words[st].start_byte,
				byte_end   = words[en - 1].end_byte,
			})
			if en == re do break
			st += step
		}
	}
	return chunks
}

Census_Row :: struct {
	start: u32,
	end:   u32,
	label: string,
	text:  string,
	score: f32,
}

run_fast_census :: proc(crystal_path: string, doc_path: string, schema_path: string, oracle_path := "", use_cpu := false, batch_size := 1) {
	if batch_size < 1 || batch_size > cner.MAX_MICROBATCH_SIZE || (use_cpu && batch_size != 1) {
		fmt.eprintln("fast-census batch size must be 1..8; CPU mode supports only batch size 1")
		os.exit(1)
	}
	doc_bytes, err_d := os.read_entire_file(doc_path, context.allocator)
	if err_d != nil {
		fmt.eprintfln("Failed reading doc: %s", doc_path)
		os.exit(1)
	}
	defer delete(doc_bytes)
	doc_text := string(doc_bytes)

	schema_bytes, err_s := os.read_entire_file(schema_path, context.allocator)
	if err_s != nil {
		fmt.eprintfln("Failed reading schema: %s", schema_path)
		os.exit(1)
	}
	defer delete(schema_bytes)
	schema: Story_Schema
	if json.unmarshal(schema_bytes, &schema) != nil || len(schema.labels) == 0 {
		fmt.eprintln("Failed parsing story schema JSON")
		os.exit(1)
	}

	windows := build_chapter_windows(doc_text, 384, 64)
	defer delete(windows)
	window_texts := make([]string, len(windows), context.allocator)
	defer delete(window_texts)
	for w, i in windows {
		window_texts[i] = doc_text[w.byte_start:w.byte_end]
	}

	t_load0 := time.now()
	c, ok_c := cner.crystal_load(crystal_path, require_verified = true, keep_device_sections = use_cpu)
	if !ok_c do os.exit(1)
	defer cner.crystal_destroy(&c)

	geng: cner.Gpu_Engine
	ceng: cner.Cpu_Engine
	if use_cpu {
		if !cner.cpu_engine_init(&ceng, &c, max_q = 16) do os.exit(1)
	} else {
		if !cner.gpu_engine_init(&geng, &c, max_batch = batch_size, max_q = 16, enable_graphs = true) do os.exit(1)
	}
	defer {
		if use_cpu {
			cner.cpu_engine_destroy(&ceng)
		} else {
			cner.gpu_engine_destroy(&geng)
		}
	}
	load_ms := time.duration_milliseconds(time.since(t_load0))

	s: cner.Ner_Scratch
	cner.scratch_init(&s)
	defer cner.scratch_destroy(&s)
	batch_scratches := make([]cner.Ner_Scratch, len(windows), context.allocator)
	if batch_size > 1 {
		for i in 0..<len(batch_scratches) { cner.scratch_init(&batch_scratches[i]) }
	}
	defer {
		if batch_size > 1 {
			for i in 0..<len(batch_scratches) { cner.scratch_destroy(&batch_scratches[i]) }
		}
		delete(batch_scratches)
	}
	batch_workspace: cner.Microbatch_Workspace
	if batch_size > 1 {
		if !cner.microbatch_workspace_init(&batch_workspace, len(windows), batch_size, 16) do os.exit(1)
	}
	defer cner.microbatch_workspace_destroy(&batch_workspace)

	seen := make(map[string]bool, 4096)
	defer delete(seen)
	rows := make([dynamic]Census_Row, 0, 2048)
	defer delete(rows)

	run_once :: proc(
		windows: []Doc_Window, doc_text: string, labels: []string, s: ^cner.Ner_Scratch,
		use_cpu: bool, geng: ^cner.Gpu_Engine, ceng: ^cner.Cpu_Engine,
		seen: ^map[string]bool, rows: ^[dynamic]Census_Row, collect: bool,
		batch_size: int, window_texts: []string, batch_scratches: []cner.Ner_Scratch, batch_workspace: ^cner.Microbatch_Workspace,
	) -> (f64, int) {
		dups := 0
		if collect {
			clear(seen)
			clear(rows)
		}
		t0 := time.now()
		if !use_cpu && batch_size > 1 {
			if !cner.gpu_extract_windows_batched(geng, window_texts, labels, batch_scratches, batch_workspace) do os.exit(2)
			if collect {
				for w, i in windows {
					for pm in batch_scratches[i].results {
						gs := w.byte_start + pm.start_byte
						ge := w.byte_start + pm.end_byte
						if int(ge) > len(doc_text) || gs >= ge do continue
						key := fmt.tprintf("%d:%d:%s", gs, ge, pm.label)
						if key in seen {
							dups += 1
							continue
						}
						seen[strings.clone(key)] = true
						append(rows, Census_Row{
							start = gs, end = ge, label = pm.label,
							text = doc_text[gs:ge], score = pm.score,
						})
					}
					free_all(context.temp_allocator)
				}
			}
			return time.duration_milliseconds(time.since(t0)), dups
		}
		for w in windows {
			wtext := doc_text[w.byte_start : w.byte_end]
			preds: []cner.Mention
			ok_ex: bool
			if use_cpu {
				preds, ok_ex = cner.cpu_extract(ceng, wtext, labels, s, 0.5, true)
			} else {
				preds, ok_ex = cner.gpu_extract(geng, wtext, labels, s, 0.5, true)
			}
			if !ok_ex do os.exit(2)
			if collect {
				for pm in preds {
					gs := w.byte_start + pm.start_byte
					ge := w.byte_start + pm.end_byte
					if int(ge) > len(doc_text) || gs >= ge do continue
					key := fmt.tprintf("%d:%d:%s", gs, ge, pm.label)
					if key in seen {
						dups += 1
						continue
					}
					seen[strings.clone(key)] = true
					append(rows, Census_Row{
						start = gs, end = ge, label = pm.label,
						text = doc_text[gs : ge], score = pm.score,
					})
				}
			}
			free_all(context.temp_allocator)
		}
		return time.duration_milliseconds(time.since(t0)), dups
	}

	runs := 5 if !use_cpu else 1
	if !use_cpu {
		// Warmup captures CUDA Graphs across buckets
		_, _ = run_once(windows[:], doc_text, schema.labels, &s, false, &geng, &ceng, &seen, &rows, false, batch_size, window_texts, batch_scratches, &batch_workspace)
	}
	run_ms := make([]f64, runs)
	defer delete(run_ms)
	dups := 0
	for r in 0..<runs {
		ms, d := run_once(windows[:], doc_text, schema.labels, &s, use_cpu, &geng, &ceng, &seen, &rows, r == runs - 1, batch_size, window_texts, batch_scratches, &batch_workspace)
		run_ms[r] = ms
		dups = d
	}
	slice.sort(run_ms)
	med_ms := run_ms[len(run_ms) / 2]
	p95_idx := int(math.ceil(f64(len(run_ms)) * 0.95)) - 1
	if p95_idx < 0 do p95_idx = 0
	if p95_idx >= len(run_ms) do p95_idx = len(run_ms) - 1
	p95_ms := run_ms[p95_idx]

	pmc: win.PROCESS_MEMORY_COUNTERS
	pmc.cb = size_of(win.PROCESS_MEMORY_COUNTERS)
	_ = win.GetProcessMemoryInfo(win.GetCurrentProcess(), &pmc, pmc.cb)
	peak_ws_bytes := u64(pmc.PeakWorkingSetSize)

	// Canonical sort by (start, end, label)
	slice.sort_by(rows[:], proc(a, b: Census_Row) -> bool {
		if a.start != b.start do return a.start < b.start
		if a.end != b.end do return a.end < b.end
		return a.label < b.label
	})

	id_sb := strings.builder_make(0, len(rows) * 48)
	defer strings.builder_destroy(&id_sb)
	for r in rows {
		fmt.sbprintf(&id_sb, "%d:%d:%s:%s\n", r.start, r.end, r.label, r.text)
	}
	id_blake3 := sub.blake3_hash(transmute([]u8)strings.to_string(id_sb))

	mode_str := "CPU" if use_cpu else "GPU"
	fmt.printf("FastCensus [%s %s]: mode=%v batch_size=%d reps=%d file=%.2f MiB load=%.2f ms windows=%d median=%.2f ms p95=%.2f ms (%.2f ms/win)\n",
		crystal_path, mode_str, c.mode, batch_size, runs, f64(len(c.raw_bytes))/(1024*1024),
		load_ms, len(windows), med_ms, p95_ms, med_ms / f64(max(1, len(windows))))
	if !use_cpu {
		fmt.printf("  VRAM: weights=%.2f MiB scratch=%.2f MiB delta=%.2f MiB | captured_graphs=%d | PeakWS=%.2f MiB (%d B)\n",
			f64(geng.vram_weights)/(1024*1024), f64(geng.vram_scratch)/(1024*1024),
			f64(geng.vram_delta)/(1024*1024), geng.graph_count, f64(peak_ws_bytes)/(1024*1024), peak_ws_bytes)
	} else {
		fmt.printf("  CPU RAM: engine=%.2f MiB | PeakWS=%.2f MiB (%d B)\n",
			f64(ceng.ram_bytes)/(1024*1024), f64(peak_ws_bytes)/(1024*1024), peak_ws_bytes)
	}
	fmt.printf("  Retained: %d (dups_removed=%d) | identity_blake3=", len(rows), dups)
	print_hex32(id_blake3); fmt.println()

	if len(oracle_path) > 0 {
		or_raw, err_o := os.read_entire_file(oracle_path, context.allocator)
		if err_o != nil {
			fmt.eprintfln("Failed reading census oracle: %s", oracle_path)
			os.exit(1)
		}
		defer delete(or_raw)
		or_rows := make([dynamic]Census_Row, 0, 2048)
		defer delete(or_rows)
		or_seen := make(map[string]bool, 4096)
		defer delete(or_seen)
		or_txt := string(or_raw)
		for line in strings.split_lines_iterator(&or_txt) {
			tr := strings.trim_space(line)
			if len(tr) == 0 do continue
			cr: Census_Row
			if json.unmarshal_string(tr, &cr) == nil {
				append(&or_rows, cr)
				or_seen[fmt.aprintf("%d:%d:%s", cr.start, cr.end, cr.label)] = true
			}
		}
		pred_seen := make(map[string]bool, len(rows))
		defer delete(pred_seen)
		for r in rows {
			pred_seen[fmt.aprintf("%d:%d:%s", r.start, r.end, r.label)] = true
		}
		tp := 0; fp := 0; fn := 0
		for r in rows {
			k := fmt.tprintf("%d:%d:%s", r.start, r.end, r.label)
			if k in or_seen do tp += 1
			else do fp += 1
		}
		for o in or_rows {
			k := fmt.tprintf("%d:%d:%s", o.start, o.end, o.label)
			if !(k in pred_seen) do fn += 1
		}
		prec := f64(tp) / f64(max(1, tp + fp))
		rec  := f64(tp) / f64(max(1, tp + fn))
		f1   := 2.0 * prec * rec / max(1e-9, prec + rec)
		fmt.printfln("  Vs Oracle (%d): TP=%d FP=%d FN=%d P=%.6f R=%.6f F1=%.6f",
			len(or_rows), tp, fp, fn, prec, rec, f1)
	}
}

main :: proc() {
	if len(os.args) < 2 {
		fmt.println("Usage:")
		fmt.println("  crystallis-ner-bench stamp <crystal.grbin01>")
		fmt.println("  crystallis-ner-bench gold-probe <crystal.grbin01> <passages.jsonl> <oracle.jsonl> [--no-graph]")
		fmt.println("  crystallis-ner-bench cpu-probe <crystal.grbin01> <passages.jsonl> <oracle.jsonl>")
		fmt.println("  crystallis-ner-bench fast-census <crystal.grbin01> <doc_path> <story_schema.json> [--oracle <oracle.jsonl>] [--cpu] [--batch-size 1..8]")
		os.exit(0)
	}
	cmd := os.args[1]
	switch cmd {
	case "stamp":
		if len(os.args) < 3 do os.exit(1)
		h, ok := cner.stamp_grbin01_blake3(os.args[2])
		if !ok do os.exit(1)
		fmt.printf("Stamped %s -> blake3=", os.args[2]); print_hex32(h); fmt.println()
	case "gold-probe":
		if len(os.args) < 5 do os.exit(1)
		use_g := true
		for i := 5; i < len(os.args); i += 1 {
			if os.args[i] == "--no-graph" do use_g = false
		}
		run_gold_probe(os.args[2], os.args[3], os.args[4], use_graphs = use_g)
	case "cpu-probe":
		if len(os.args) < 5 do os.exit(1)
		run_cpu_probe(os.args[2], os.args[3], os.args[4])
	case "fast-census":
		if len(os.args) < 5 do os.exit(1)
		or_path := ""
		use_cpu := false
		batch_size := 1
		for i := 5; i < len(os.args); i += 1 {
			if os.args[i] == "--oracle" && i + 1 < len(os.args) {
				or_path = os.args[i + 1]
				i += 1
			} else if os.args[i] == "--batch-size" && i + 1 < len(os.args) {
				parsed, parsed_ok := strconv.parse_int(os.args[i + 1])
				if !parsed_ok || parsed < 1 || parsed > cner.MAX_MICROBATCH_SIZE do os.exit(1)
				batch_size = parsed
				i += 1
			} else if os.args[i] == "--cpu" {
				use_cpu = true
			}
		}
		run_fast_census(os.args[2], os.args[3], os.args[4], or_path, use_cpu, batch_size)
	case "profile-b8":
		if len(os.args) < 3 do os.exit(1)
		c, ok := cner.crystal_load(os.args[2], require_verified = true)
		if !ok do os.exit(1)
		defer cner.crystal_destroy(&c)
		eng: cner.Gpu_Engine
		if !cner.gpu_engine_init(&eng, &c, 8, 16, false) do os.exit(1)
		defer cner.gpu_engine_destroy(&eng)
		sc := make([]cner.Ner_Scratch, 8); defer { for i in 0..<8 { cner.scratch_destroy(&sc[i]) }; delete(sc) }
		for i in 0..<8 do cner.scratch_init(&sc[i])
		doc_b, _ := os.read_entire_file(`C:\code land\clean-rust\docs\shortrun.md`, context.allocator); defer delete(doc_b)
		wins := build_chapter_windows(string(doc_b), 384, 64); defer delete(wins)
		texts: [8]string
		for i in 0..<8 do texts[i] = string(doc_b)[wins[i].byte_start:wins[i].byte_end]
		lbls := []string{"person", "location", "organization", "group", "creature", "item", "concept", "event", "temporal expression", "causal trigger", "memory"}
		ws: cner.Microbatch_Workspace
		cner.microbatch_workspace_init(&ws, 8, 8, 16); defer cner.microbatch_workspace_destroy(&ws)
		_ = cner.gpu_extract_windows_batched(&eng, texts[:], lbls, sc, &ws)
		t_host0 := time.now()
		for _ in 0..<5 { _ = cner.gpu_extract_windows_batched(&eng, texts[:], lbls, sc, &ws) }
		host_b8_ms := time.duration_milliseconds(time.since(t_host0)) / 5.0
		eg, ea, el, hm := cner.gpu_profile_stages(&eng, 512, 512, len(lbls), 384)
		fmt.printfln("Profile B8 (14 batches eq=%.2fms) | 1_batch=%.2fms | gemm=%.2fms attn=%.2fms ln=%.2fms head=%.2fms sum=%.2fms",
			host_b8_ms * 14.0, host_b8_ms, eg, ea, el, hm, eg+ea+el+hm)
	case "profile":
		if len(os.args) < 3 do os.exit(1)
		c, ok := cner.crystal_load(os.args[2], require_verified = true)
		if !ok do os.exit(1)
		defer cner.crystal_destroy(&c)
		eng: cner.Gpu_Engine
		if !cner.gpu_engine_init(&eng, &c, 1, 16, false) do os.exit(1)
		defer cner.gpu_engine_destroy(&eng)
		s: cner.Ner_Scratch; cner.scratch_init(&s); defer cner.scratch_destroy(&s)
		p00 := "It was May 8th, 2020 for the third time, and Ryan had already caused two traffic accidents. He blamed the people of New Rome for this. Thankfully, he had saved right before passing the ‘Welcome to New Rome’ sign at the end of the highway linking the city to the rest of the Campania region."
		lbls := []string{"character", "faction", "location", "item", "concept"}
		seq_len, _, nw, bkt := cner.pack_window(&c.tok, p00, lbls, &s)
		_, _ = cner.gpu_extract(&eng, p00, lbls, &s)
		eg, ea, el, hm := cner.gpu_profile_stages(&eng, seq_len, bkt, len(lbls), nw)
		fmt.printfln("Profile S=%d W=%d: gemm=%.2fms attn=%.2fms ln=%.2fms head=%.2fms total=%.2fms", seq_len, bkt, eg, ea, el, hm, eg+ea+el+hm)
	case:
		fmt.eprintfln("Unknown command: %s", cmd)
		os.exit(1)
	}
}
