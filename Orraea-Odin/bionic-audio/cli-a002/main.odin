package main

import "core:fmt"
import "core:math"
import "core:mem"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import win "core:sys/windows"
import ba "../src"

DEFAULT_OUT_DIR     :: "G:\\bionic-audio-a002-target"
DEFAULT_QWEN_TOK    :: "C:\\phoenix-tts\\qwen3-tts-0.6b\\qwen-tokenizer-12hz-Q8_0.gguf"
DEFAULT_QWEN_TALKER :: "C:\\phoenix-tts\\qwen3-tts-0.6b\\qwen-talker-0.6b-base-Q8_0.gguf"
DEFAULT_VOICE_QWEN  :: "C:\\phoenix-tts\\reader-storage\\voices\\ed74203dd3be06aad3ca1ea731e89d57e7fa7b0b24e94e35fa7ec5903a31e653.qwen"
DEFAULT_SENTENCE    :: "The glass remembers every path the light has taken, and returns it without a single lost note."

foreign import psapi "system:Psapi.lib"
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
@(default_calling_convention = "system")
foreign psapi {
	GetProcessMemoryInfo :: proc(Process: win.HANDLE, ppsmemCounters: ^PROCESS_MEMORY_COUNTERS, cb: win.DWORD) -> win.BOOL ---
}

Capture_State :: struct {
	pcm:   [dynamic]i16,
	f32s:  [dynamic]f32,
	codes: [dynamic]i32,
}

capture_chunk_cb :: proc(ud: rawptr, pcm_s16: []i16, pcm_f32: []f32, codes_chunk: []i32, n_frames: int) {
	_ = n_frames
	cs := (^Capture_State)(ud)
	append(&cs.pcm, ..pcm_s16)
	append(&cs.f32s, ..pcm_f32)
	append(&cs.codes, ..codes_chunk)
}

write_bytes :: proc(path: string, data: []u8) -> bool {
	f, err := os.open(path, {.Write, .Create, .Trunc})
	if err != nil do return false
	defer os.close(f)
	n, werr := os.write(f, data)
	return werr == nil && n == len(data)
}

main :: proc() {
	out_dir := DEFAULT_OUT_DIR
	voice_path := DEFAULT_VOICE_QWEN
	text := DEFAULT_SENTENCE
	seed: u64 = 42
	max_frames := 250
	custom_out_wav := ""
	custom_temp := f32(-1.0) // < 0 means use GGUF default
	do_play := false

	for i := 1; i < len(os.args); i += 1 {
		arg := os.args[i]
		if arg == "--play" {
			do_play = true
		} else if arg == "--out-dir" && i + 1 < len(os.args) {
			out_dir = os.args[i + 1]; i += 1
		} else if arg == "--voice" && i + 1 < len(os.args) {
			voice_path = os.args[i + 1]; i += 1
		} else if arg == "--text" && i + 1 < len(os.args) {
			text = os.args[i + 1]; i += 1
		} else if arg == "--seed" && i + 1 < len(os.args) {
			v, ok := strconv.parse_u64(os.args[i + 1])
			if ok do seed = v
			i += 1
		} else if arg == "--max-frames" && i + 1 < len(os.args) {
			v, ok := strconv.parse_int(os.args[i + 1])
			if ok && v > 0 do max_frames = v
			i += 1
		} else if arg == "--temp" && i + 1 < len(os.args) {
			v, ok := strconv.parse_f32(os.args[i + 1])
			if ok do custom_temp = v
			i += 1
		} else if arg == "--out" && i + 1 < len(os.args) {
			custom_out_wav = os.args[i + 1]; i += 1
		}
	}

	_ = os.make_directory(out_dir)

	va, verr := ba.voice_open_file(voice_path)
	if verr != .None {
		fmt.eprintf("voice_open_file(%s) failed: %v\n", voice_path, verr)
		os.exit(1)
	}
	defer ba.voice_asset_destroy(&va)
	v_hex_buf: [64]u8
	v_hex := ba.blake3_to_hex(va.hash, &v_hex_buf)

	t_init := time.tick_now()
	ctx, cerr := ba.vk_context_init(true)
	if cerr != .None {
		fmt.eprintf("vk_context_init failed: %v\n", cerr)
		os.exit(1)
	}
	defer ba.vk_context_destroy(ctx)
	pipes, perr := ba.pipelines_init(ctx)
	if perr != .None {
		fmt.eprintf("pipelines_init failed: %v\n", perr)
		os.exit(1)
	}
	defer ba.pipelines_destroy(ctx, &pipes)

	voc, voc_err := ba.vocoder_init(ctx, pipes, DEFAULT_QWEN_TOK, 16)
	if voc_err != .None {
		fmt.eprintf("vocoder_init failed: %v\n", voc_err)
		os.exit(1)
	}
	defer ba.vocoder_destroy(voc)

	eng, eng_err := ba.qwen_tts_init(ctx, pipes, DEFAULT_QWEN_TALKER, ba.QWEN_MAX_CTX)
	if eng_err != .None {
		fmt.eprintf("qwen_tts_init failed: %v\n", eng_err)
		os.exit(1)
	}
	defer ba.qwen_tts_destroy(eng)
	load_ms := time.duration_milliseconds(time.tick_since(t_init))

	prompt, pr_err := ba.qwen_tts_build_prompt(eng, text, &va)
	if pr_err != .None {
		fmt.eprintf("qwen_tts_build_prompt failed: %v\n", pr_err)
		os.exit(1)
	}
	defer ba.qwen_icl_prompt_destroy(&prompt)

	temp := custom_temp >= 0 ? custom_temp : eng.tok.specials.temperature
	params := ba.Qwen_Synth_Params{
		seed            = seed,
		max_frames      = max_frames,
		temperature     = temp,
		top_k           = int(eng.tok.specials.top_k),
		top_p           = eng.tok.specials.top_p,
		rep_penalty     = eng.tok.specials.rep_penalty,
		sub_temperature = temp <= 0 ? f32(0) : eng.tok.specials.sub_temperature,
		sub_top_k       = int(eng.tok.specials.sub_top_k),
		use_gpu_cp_samp = true,
	}

	cap: Capture_State
	reserve(&cap.pcm, max_frames * ba.HOP_LENGTH)
	reserve(&cap.f32s, max_frames * ba.HOP_LENGTH)
	reserve(&cap.codes, max_frames * ba.NUM_CODEBOOKS)
	defer { delete(cap.pcm); delete(cap.f32s); delete(cap.codes) }

	// Measure entire live synthesis loop under Tracking_Allocator for BA2-G5!
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	prev_alloc := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	stats: ba.Qwen_Synth_Stats
	serr := ba.qwen_tts_synthesize_streamed(eng, voc, &prompt, params, capture_chunk_cb, &cap, &stats)
	context.allocator = prev_alloc
	if serr != .None {
		fmt.eprintf("qwen_tts_synthesize_streamed failed: %v\n", serr)
		os.exit(1)
	}

	// Audio stats
	dur_s := f64(len(cap.pcm)) / f64(ba.SAMPLE_RATE)
	rms := ba.compute_rms_f32(cap.f32s[:])
	peak := f32(0)
	clipped := 0
	zc := 0
	non_finite := 0
	for s, i in cap.f32s {
		if math.is_nan(s) || math.is_inf(s) { non_finite += 1; continue }
		a := abs(s)
		if a > peak do peak = a
		if a >= 0.999 do clipped += 1
		if i > 0 && ((cap.f32s[i - 1] >= 0) != (s >= 0)) do zc += 1
	}
	clip_pct := f64(clipped) * 100.0 / f64(max(len(cap.f32s), 1))
	zcr := f64(zc) / f64(max(len(cap.f32s), 1))

	wav_path := len(custom_out_wav) > 0 ? custom_out_wav : fmt.tprintf("%s\\qwen3_tts_live_a002.wav", out_dir)
	if ba.wav_write_s16_mono(wav_path, cap.pcm[:]) != .None {
		fmt.eprintln("wav write failed")
		os.exit(1)
	}
	codes_path := fmt.tprintf("%s\\generated_codes_a002.bin", out_dir)
	codes_bytes := mem.slice_to_bytes(cap.codes[:])
	if !write_bytes(codes_path, codes_bytes) {
		fmt.eprintln("codes write failed")
		os.exit(1)
	}
	wav_bytes, _ := os.read_entire_file_from_path(wav_path, context.temp_allocator)
	wh_buf, ch_buf: [64]u8
	wav_hex := ba.blake3_to_hex(ba.blake3_sum_256(wav_bytes), &wh_buf)
	codes_hex := ba.blake3_to_hex(ba.blake3_sum_256(codes_bytes), &ch_buf)

	pmc: PROCESS_MEMORY_COUNTERS
	pmc.cb = size_of(pmc)
	_ = GetProcessMemoryInfo(win.GetCurrentProcess(), &pmc, pmc.cb)
	peak_ws_mib := f64(pmc.PeakWorkingSetSize) / (1024.0 * 1024.0)

	// Deterministic receipt (NO timings -> byte-identical across runs!)
	sb := strings.builder_make(context.temp_allocator)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"bionic-audio.receipt.v2\",\n")
	strings.write_string(&sb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	strings.write_string(&sb, "  \"attempt\": \"bionic-audio-a002\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"review_kind\": \"ai_only\",\n")
	fmt.sbprintf(&sb, "  \"gpu\": %q,\n", ba.vk_caps_device_name(&ctx.caps))
	fmt.sbprintf(&sb, "  \"subgroup_size\": %d,\n", ctx.caps.subgroup_size)
	fmt.sbprintf(&sb, "  \"coop_matrix2_enabled\": %v,\n", ctx.caps.coop_matrix2_enabled)
	fmt.sbprintf(&sb, "  \"validation_errors\": %d,\n", ba.vk_validation_errors())
	fmt.sbprintf(&sb, "  \"talker_uploaded_bytes\": %d,\n", eng.w.uploaded_bytes)
	fmt.sbprintf(&sb, "  \"vocoder_uploaded_bytes\": %d,\n", voc.w.uploaded_bytes)
	fmt.sbprintf(&sb, "  \"text\": %q,\n", text)
	fmt.sbprintf(&sb, "  \"seed\": %d,\n", seed)
	fmt.sbprintf(&sb, "  \"temperature\": %.4f,\n", temp)
	fmt.sbprintf(&sb, "  \"top_k\": %d,\n", params.top_k)
	fmt.sbprintf(&sb, "  \"repetition_penalty\": %.4f,\n", params.rep_penalty)
	strings.write_string(&sb, "  \"voice\": {\n")
	fmt.sbprintf(&sb, "    \"path\": %q,\n", voice_path)
	fmt.sbprintf(&sb, "    \"engine\": %q,\n", "QWNV")
	fmt.sbprintf(&sb, "    \"frames\": %d,\n", va.frames)
	fmt.sbprintf(&sb, "    \"speaker_dim\": %d,\n", va.speaker_dim)
	fmt.sbprintf(&sb, "    \"blake3\": %q\n", v_hex)
	strings.write_string(&sb, "  },\n")
	strings.write_string(&sb, "  \"synthesis\": {\n")
	fmt.sbprintf(&sb, "    \"prompt_ctx_tokens\": %d,\n", stats.prompt_ctx_tokens)
	fmt.sbprintf(&sb, "    \"prompt_trailing_len\": %d,\n", stats.prompt_trailing_len)
	fmt.sbprintf(&sb, "    \"generated_frames\": %d,\n", stats.generated_frames)
	fmt.sbprintf(&sb, "    \"stopped_on_eos\": %v,\n", stats.stopped_on_eos)
	fmt.sbprintf(&sb, "    \"nan_inf_detected\": %v,\n", stats.nan_inf_detected)
	fmt.sbprintf(&sb, "    \"sample_rate\": %d,\n", ba.SAMPLE_RATE)
	fmt.sbprintf(&sb, "    \"samples\": %d,\n", len(cap.pcm))
	fmt.sbprintf(&sb, "    \"duration_s\": %.4f,\n", dur_s)
	fmt.sbprintf(&sb, "    \"non_finite\": %d,\n", non_finite)
	fmt.sbprintf(&sb, "    \"rms\": %.6f,\n", rms)
	fmt.sbprintf(&sb, "    \"peak\": %.6f,\n", peak)
	fmt.sbprintf(&sb, "    \"clipped_pct\": %.4f,\n", clip_pct)
	fmt.sbprintf(&sb, "    \"zero_crossing_rate\": %.6f,\n", zcr)
	fmt.sbprintf(&sb, "    \"codes_bytes\": %d,\n", len(codes_bytes))
	fmt.sbprintf(&sb, "    \"codes_blake3\": %q,\n", codes_hex)
	fmt.sbprintf(&sb, "    \"wav_bytes\": %d,\n", len(wav_bytes))
	fmt.sbprintf(&sb, "    \"wav_blake3\": %q\n", wav_hex)
	strings.write_string(&sb, "  },\n")
	strings.write_string(&sb, "  \"warm_loop_allocs\": {\n")
	fmt.sbprintf(&sb, "    \"allocs\": %d,\n", track.total_allocation_count)
	fmt.sbprintf(&sb, "    \"leaks\": %d,\n", len(track.allocation_map))
	fmt.sbprintf(&sb, "    \"bad_frees\": %d\n", len(track.bad_free_array))
	strings.write_string(&sb, "  }\n}\n")

	rcpt_path := fmt.tprintf("%s\\BIONIC-AUDIO-A002-RECEIPT.json", out_dir)
	if !write_bytes(rcpt_path, transmute([]u8)strings.to_string(sb)) {
		fmt.eprintln("receipt write failed")
		os.exit(1)
	}

	// Non-deterministic timing sidecar
	nf := f64(max(stats.generated_frames, 1))
	audio_ms := dur_s * 1000.0
	tsb := strings.builder_make(context.temp_allocator)
	strings.write_string(&tsb, "{\n")
	strings.write_string(&tsb, "  \"schema\": \"bionic-audio.timing-sidecar.v2\",\n")
	fmt.sbprintf(&tsb, "  \"gpu\": %q,\n", ba.vk_caps_device_name(&ctx.caps))
	fmt.sbprintf(&tsb, "  \"load_ms\": %.3f,\n", load_ms)
	fmt.sbprintf(&tsb, "  \"prefill_ms\": %.3f,\n", stats.prefill_ms)
	fmt.sbprintf(&tsb, "  \"ttfa_ms\": %.3f,\n", stats.ttfa_ms)
	fmt.sbprintf(&tsb, "  \"total_wall_ms\": %.3f,\n", stats.total_wall_ms)
	fmt.sbprintf(&tsb, "  \"audio_ms\": %.3f,\n", audio_ms)
	fmt.sbprintf(&tsb, "  \"e2e_rtf\": %.4f,\n", stats.total_wall_ms > 0 ? audio_ms / stats.total_wall_ms : 0)
	fmt.sbprintf(&tsb, "  \"talker_ms_per_frame_wall\": %.4f,\n", stats.talker_wall_ms_sum / nf)
	fmt.sbprintf(&tsb, "  \"talker_ms_per_frame_gpu\": %.4f,\n", stats.talker_gpu_ms_sum / nf)
	fmt.sbprintf(&tsb, "  \"code_pred_ms_per_frame_wall\": %.4f,\n", stats.code_pred_wall_ms_sum / nf)
	fmt.sbprintf(&tsb, "  \"code_pred_ms_per_frame_gpu\": %.4f,\n", stats.code_pred_gpu_ms_sum / nf)
	fmt.sbprintf(&tsb, "  \"vocoder_ms_per_frame_wall\": %.4f,\n", stats.vocoder_wall_ms_sum / nf)
	fmt.sbprintf(&tsb, "  \"vocoder_ms_per_frame_gpu\": %.4f,\n", stats.vocoder_gpu_ms_sum / nf)
	fmt.sbprintf(&tsb, "  \"host_sample_ms_per_frame\": %.4f,\n", stats.host_sample_ms_sum / nf)
	fmt.sbprintf(&tsb, "  \"peak_working_set_mib\": %.3f\n", peak_ws_mib)
	strings.write_string(&tsb, "}\n")
	_ = write_bytes(fmt.tprintf("%s\\TIMING-SIDECAR-A002.json", out_dir), transmute([]u8)strings.to_string(tsb))

	fmt.printf("bionic-audio-a002 OK | frames=%d eos=%v dur=%.2fs | rms=%.4f peak=%.4f clip=%.3f%% zcr=%.4f | load=%.1fms pf=%.1fms ttfa=%.1fms total=%.1fms (RTF=%.2fx) | peakWS=%.1fMiB | allocs=%d val_errs=%d\n",
		stats.generated_frames, stats.stopped_on_eos, dur_s, rms, peak, clip_pct, zcr,
		load_ms, stats.prefill_ms, stats.ttfa_ms, stats.total_wall_ms,
		stats.total_wall_ms > 0 ? audio_ms / stats.total_wall_ms : 0,
		peak_ws_mib, track.total_allocation_count, ba.vk_validation_errors())

	if do_play {
		fmt.println("Playing synthesized speech via WASAPI...")
		if perr2 := ba.wasapi_play_pcm_s16_mono(cap.pcm[:]); perr2 != .None {
			fmt.eprintf("WASAPI play failed: %v\n", perr2)
		}
	}
}
