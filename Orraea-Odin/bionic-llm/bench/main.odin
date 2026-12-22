package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import win "core:sys/windows"
import bl "../src"

PROCESS_MEMORY_COUNTERS :: struct {
	cb:                         win.DWORD,
	PageFaultCount:             win.DWORD,
	PeakWorkingSetSize:         uint,
	WorkingSetSize:             uint,
	QuotaPeakPagedPoolUsage:    uint,
	QuotaPagedPoolUsage:        uint,
	QuotaPeakNonPagedPoolUsage: uint,
	QuotaNonPagedPoolUsage:     uint,
	PagefileUsage:              uint,
	PeakPagefileUsage:          uint,
}

foreign import psapi "system:Psapi.lib"
@(default_calling_convention = "system")
foreign psapi {
	GetProcessMemoryInfo :: proc(Process: win.HANDLE, ppsmemCounters: ^PROCESS_MEMORY_COUNTERS, cb: win.DWORD) -> win.BOOL ---
}

peak_ws_mib :: proc() -> f64 {
	pmc: PROCESS_MEMORY_COUNTERS
	pmc.cb = size_of(pmc)
	if GetProcessMemoryInfo(win.GetCurrentProcess(), &pmc, pmc.cb) {
		return f64(pmc.PeakWorkingSetSize) / (1024.0 * 1024.0)
	}
	return 0
}

cmd_probe :: proc() {
	ctx, err := bl.vk_context_init(true)
	if err != .None {
		fmt.eprintf("vk_context_init failed: %v\n", err)
		os.exit(1)
	}
	defer bl.vk_context_destroy(&ctx)
	c := &ctx.caps
	fmt.printf("GPU: %s\n", bl.vk_caps_device_name(c))
	fmt.printf("Vulkan API: %d.%d.%d | VRAM: %.2f GiB | maxStorageRange: %d | maxPushConst: %d B\n",
		(c.api_version >> 22) & 0x7F, (c.api_version >> 12) & 0x3FF, c.api_version & 0xFFF,
		f64(c.vram_bytes) / (1024.0 * 1024.0 * 1024.0), c.max_storage_range, c.max_push_const_bytes)
	fmt.printf("Subgroup: %d (min=%d max=%d) | Timestamp period: %.3f ns\n",
		c.subgroup_size, c.min_subgroup_size, c.max_subgroup_size, c.timestamp_period_ns)
	fmt.printf("Features: BDA=%v f16=%v i8=%v s8=%v s16=%v scalar=%v sync2=%v dp4a=%v coopmat=%v validation=%v\n",
		c.bda, c.float16, c.int8, c.storage_8bit, c.storage_16bit, c.scalar_block_layout, c.sync2, c.dp4a, c.coop_matrix, c.validation_enabled)
	pipes, perr := bl.pipelines_init(&ctx)
	if perr != .None {
		fmt.eprintf("pipelines_init failed: %v\n", perr)
		os.exit(1)
	}
	defer bl.pipelines_destroy(&ctx, &pipes)
	n_pipes := int(bl.Shader_Kind.Count)
	fmt.printf("Pipelines: %d/%d loaded OK | validation_errors=%d\n", n_pipes, n_pipes, bl.vk_validation_errors())
}

cmd_info :: proc(path: string) {
	m, err := bl.gguf_open_header(path, false)
	if err != .None {
		fmt.eprintf("gguf_open_header failed: %v\n", err)
		os.exit(1)
	}
	defer bl.gguf_model_destroy(nil, &m)
	cfg := &m.config
	fmt.printf("Model: %s (arch=%s, gguf v%d, tensors=%d, data_off=%d)\n", cfg.name, cfg.arch, m.version, len(m.tensors), m.data_offset)
	fmt.printf("Dims: layers=%d dim=%d ffn=%d heads=%d kv=%d hd=%d rope_dim=%d base=%.1f eps=%g vocab=%d\n",
		cfg.n_layers, cfg.dim, cfg.ffn_dim, cfg.n_heads, cfg.n_kv_heads, cfg.head_dim, cfg.rope_dim, cfg.rope_freq_base, cfg.rms_eps, cfg.vocab_size)
	fmt.printf("Tokenizer: model=%s pre=%s bos=%d eos=%d add_bos=%v\n", cfg.tokenizer_model, cfg.tokenizer_pre, cfg.bos_token_id, cfg.eos_token_id, cfg.add_bos)
	fmt.printf("Supported tensor bytes: %.2f MiB\n", f64(m.total_tensor_bytes) / (1024.0 * 1024.0))
}

cmd_tokenize :: proc(path, text: string) {
	m, err := bl.gguf_open_header(path, true)
	if err != .None {
		fmt.eprintf("gguf_open_header failed: %v\n", err)
		os.exit(1)
	}
	defer bl.gguf_model_destroy(nil, &m)
	tok, ok := bl.bpe_tokenizer_from_gguf(&m)
	if !ok {
		fmt.eprintln("bpe_tokenizer_from_gguf failed")
		os.exit(1)
	}
	defer bl.bpe_tokenizer_destroy(&tok)
	scratch: bl.Bpe_Scratch
	bl.bpe_scratch_init(&scratch)
	defer bl.bpe_scratch_destroy(&scratch)
	ids := bl.bpe_encode(&tok, text, &scratch, false)
	fmt.printf("count=%d ids=[", len(ids))
	for id, i in ids {
		if i > 0 do fmt.print(", ")
		fmt.printf("%d", id)
	}
	fmt.println("]")
}

cmd_run :: proc(path, prompt: string, n_gen: int, enable_val: bool, json_out: string) {
	t_total := time.tick_now()
	ctx, err := bl.vk_context_init(enable_val)
	if err != .None { fmt.eprintf("vk_context_init: %v\n", err); os.exit(1) }
	defer bl.vk_context_destroy(&ctx)
	pipes, perr := bl.pipelines_init(&ctx)
	if perr != .None { fmt.eprintf("pipelines_init: %v\n", perr); os.exit(1) }
	defer bl.pipelines_destroy(&ctx, &pipes)

	t_hdr := time.tick_now()
	m, merr := bl.gguf_open_header(path, true)
	if merr != .None { fmt.eprintf("gguf_open_header: %v\n", merr); os.exit(1) }
	defer bl.gguf_model_destroy(&ctx, &m)
	hdr_ms := time.duration_milliseconds(time.tick_since(t_hdr))

	tok, tok_ok := bl.bpe_tokenizer_from_gguf(&m)
	if !tok_ok { fmt.eprintln("tokenizer load failed"); os.exit(1) }
	defer bl.bpe_tokenizer_destroy(&tok)

	t_up := time.tick_now()
	if uerr := bl.gguf_upload_to_gpu(&ctx, &m); uerr != .None {
		fmt.eprintf("gguf_upload_to_gpu: %v\n", uerr)
		os.exit(1)
	}
	upload_ms := time.duration_milliseconds(time.tick_since(t_up))
	load_peak_ws := peak_ws_mib()

	eng, eerr := bl.engine_init(&ctx, pipes, &m, 2048)
	if eerr != .None { fmt.eprintf("engine_init: %v\n", eerr); os.exit(1) }
	defer bl.engine_destroy(&eng)

	scratch: bl.Bpe_Scratch
	bl.bpe_scratch_init(&scratch)
	defer bl.bpe_scratch_destroy(&scratch)
	prompt_ids := bl.bpe_encode(&tok, prompt, &scratch, false)
	if len(prompt_ids) == 0 {
		fmt.eprintln("empty prompt")
		os.exit(1)
	}

	// Prefill prompt token-by-token (Sprint 1 greedy decode path)
	t_pf := time.tick_now()
	next_tok: i32 = 0
	for id in prompt_ids {
		nt, serr := bl.engine_step_token(&eng, id)
		if serr != .None { fmt.eprintf("prefill step: %v\n", serr); os.exit(1) }
		next_tok = nt
	}
	prefill_ms := time.duration_milliseconds(time.tick_since(t_pf))

	gen_ids := make([dynamic]i32, 0, n_gen)
	defer delete(gen_ids)
	text_buf := make([dynamic]u8, 0, n_gen * 8)
	defer delete(text_buf)

	append(&gen_ids, next_tok)
	bl.bpe_decode_token(&tok, next_tok, &text_buf)

	// Measure pure unprofiled warm decode (wall clock) first, then 4 profiled tokens for GPU breakdown.
	prof: bl.Decode_Profile
	prof_sum: bl.Decode_Profile
	prof_cnt := 0
	t_dec := time.tick_now()
	cur := next_tok
	for i in 1 ..< n_gen {
		nt, serr := bl.engine_step_token(&eng, cur, nil)
		if serr != .None { fmt.eprintf("decode step %d: %v\n", i, serr); os.exit(1) }
		append(&gen_ids, nt)
		bl.bpe_decode_token(&tok, nt, &text_buf)
		cur = nt
	}
	decode_ms := time.duration_milliseconds(time.tick_since(t_dec))
	// 4 extra steady-state tokens for hardware GPU timestamp breakdown (separate from wall tok/s)
	prof_tok := cur
	for _ in 0 ..< 4 {
		nt, serr := bl.engine_step_token(&eng, prof_tok, &prof)
		if serr != .None do break
		for st in bl.Timing_Stage {
			if st == .Count do continue
			prof_sum.stage_ms[st] += prof.stage_ms[st]
		}
		prof_sum.total_gpu_ms += prof.total_gpu_ms
		prof_cnt += 1
		prof_tok = nt
	}
	gen_measured := max(n_gen - 1, 1)
	tok_per_s := f64(gen_measured) / max(decode_ms / 1000.0, 1e-9)
	run_peak_ws := peak_ws_mib()

	fmt.printf("Model: %s | %.2f MiB VRAM (%d slabs) | header=%.1f ms upload=%.1f ms load_peak_ws=%.1f MiB run_peak_ws=%.1f MiB\n",
		m.config.name, f64(m.uploaded_bytes) / (1024.0 * 1024.0), len(m.slabs), hdr_ms, upload_ms, load_peak_ws, run_peak_ws)
	fmt.printf("Prompt (%d tok): %q -> prefill %.2f ms (%.1f tok/s)\n",
		len(prompt_ids), prompt, prefill_ms, f64(len(prompt_ids)) / max(prefill_ms / 1000.0, 1e-9))
	fmt.printf("Decode (%d tok): %.2f ms -> %.2f tok/s (%.3f ms/tok) | val_errs=%d\n",
		n_gen, decode_ms, tok_per_s, decode_ms / f64(gen_measured), bl.vk_validation_errors())
	if prof_cnt > 0 {
		avg_gpu := prof_sum.total_gpu_ms / f64(prof_cnt)
		fmt.printf("GPU breakdown (avg over %d tokens, total=%.3f ms = %.2f tok/s):\n", prof_cnt, avg_gpu, 1000.0 / max(avg_gpu, 1e-6))
		for st in bl.Timing_Stage {
			if st == .Count do continue
			v := prof_sum.stage_ms[st] / f64(prof_cnt)
			if v > 0.0005 do fmt.printf("  %-20s %7.3f ms (%5.1f%%)\n", bl.TIMING_STAGE_NAMES[st], v, (v / max(avg_gpu, 1e-6)) * 100.0)
		}
	}
	fmt.printf("Generated IDs: [")
	for id, i in gen_ids {
		if i > 0 do fmt.print(", ")
		fmt.printf("%d", id)
	}
	fmt.println("]")
	fmt.printf("Generated Text: %q\n", string(text_buf[:]))
	_ = t_total

	if len(json_out) > 0 {
		sb := strings.builder_make(context.temp_allocator)
		avg_gpu := prof_cnt > 0 ? prof_sum.total_gpu_ms / f64(prof_cnt) : 0
		fmt.sbprintf(&sb, "{{\n  \"model\": %q,\n  \"arch\": %q,\n  \"uploaded_bytes\": %d,\n  \"slabs\": %d,\n", m.config.name, m.config.arch, m.uploaded_bytes, len(m.slabs))
		fmt.sbprintf(&sb, "  \"gpu\": %q,\n  \"subgroup_size\": %d,\n  \"coop_matrix\": %v,\n  \"validation_errors\": %d,\n", bl.vk_caps_device_name(&ctx.caps), ctx.caps.subgroup_size, ctx.caps.coop_matrix, bl.vk_validation_errors())
		fmt.sbprintf(&sb, "  \"header_ms\": %.3f,\n  \"upload_ms\": %.3f,\n  \"load_peak_ws_mib\": %.2f,\n  \"run_peak_ws_mib\": %.2f,\n", hdr_ms, upload_ms, load_peak_ws, run_peak_ws)
		fmt.sbprintf(&sb, "  \"prompt\": %q,\n  \"prompt_tokens\": %d,\n  \"prefill_ms\": %.3f,\n", prompt, len(prompt_ids), prefill_ms)
		fmt.sbprintf(&sb, "  \"gen_tokens\": %d,\n  \"decode_ms\": %.3f,\n  \"tok_per_s\": %.3f,\n  \"ms_per_tok\": %.3f,\n  \"gpu_total_ms\": %.3f,\n", n_gen, decode_ms, tok_per_s, decode_ms / f64(gen_measured), avg_gpu)
		fmt.sbprintf(&sb, "  \"gpu_stages_ms\": {{\n")
		first := true
		for st in bl.Timing_Stage {
			if st == .Count do continue
			if !first do strings.write_string(&sb, ",\n")
			first = false
			v := prof_cnt > 0 ? prof_sum.stage_ms[st] / f64(prof_cnt) : 0
			fmt.sbprintf(&sb, "    %q: %.4f", bl.TIMING_STAGE_NAMES[st], v)
		}
		fmt.sbprintf(&sb, "\n  }},\n  \"prompt_ids\": [")
		for id, i in prompt_ids {
			if i > 0 do strings.write_string(&sb, ", ")
			fmt.sbprintf(&sb, "%d", id)
		}
		fmt.sbprintf(&sb, "],\n  \"gen_ids\": [")
		for id, i in gen_ids {
			if i > 0 do strings.write_string(&sb, ", ")
			fmt.sbprintf(&sb, "%d", id)
		}
		fmt.sbprintf(&sb, "],\n  \"generated_text\": %q\n}}\n", string(text_buf[:]))
		f, ferr := os.open(json_out, {.Write, .Create, .Trunc})
		if ferr == nil {
			os.write(f, transmute([]u8)strings.to_string(sb))
			os.close(f)
		}
	}
}

main :: proc() {
	if len(os.args) < 2 {
		fmt.println("Usage: bionic-llm probe | info <gguf> | tokenize <gguf> <text> | bench <gguf> <prompt> <n_gen> [--validate] [--json <path>]")
		os.exit(1)
	}
	cmd := os.args[1]
	switch cmd {
	case "probe":
		cmd_probe()
	case "info":
		if len(os.args) < 3 { os.exit(1) }
		cmd_info(os.args[2])
	case "tokenize":
		if len(os.args) < 4 { os.exit(1) }
		cmd_tokenize(os.args[2], os.args[3])
	case "generate", "bench":
		if len(os.args) < 5 { os.exit(1) }
		n_gen, ok := strconv.parse_int(os.args[4])
		if !ok || n_gen <= 0 do n_gen = 32
		enable_val := false
		json_out := ""
		for i := 5; i < len(os.args); i += 1 {
			if os.args[i] == "--validate" do enable_val = true
			else if os.args[i] == "--json" && i + 1 < len(os.args) {
				json_out = os.args[i + 1]
				i += 1
			}
		}
		cmd_run(os.args[2], os.args[3], n_gen, enable_val, json_out)
	case:
		fmt.eprintf("unknown command: %s\n", cmd)
		os.exit(1)
	}
}
