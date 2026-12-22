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

DEFAULT_OUT_DIR     :: "G:\\bionic-audio-a003-target"
DEFAULT_BREEZE_GGUF :: "C:\\phoenix-tts\\breeze-native-20260906\\breeze-tts-2-q8_0.gguf"
DEFAULT_VOICE_BRZV  :: "C:\\phoenix-tts\\reader-storage\\voices\\29650c9fb37cad39debf7519b3b577c0e01157beb20c4f1822c54847940ecd8b.breeze"
DEFAULT_SENTENCE    :: "The glass remembers every path the light has taken, and returns it without a single lost note."
DEFAULT_INSTRUCTION :: "A warm, steady, clear narrator voice with natural pacing."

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

Audio_Summary :: struct {
	dur_s:      f64,
	rms:        f64,
	peak:       f32,
	clip_pct:   f64,
	zcr:        f64,
	non_finite: int,
	wav_bytes:  int,
	wav_hex:    string,
	code_bytes: int,
	code_hex:   string,
	allocs:     i64,
	leaks:      int,
	bad_frees:  int,
}

summarize_and_write :: proc(cap: ^Capture_State, wav_path, codes_path: string, wh_buf, ch_buf: ^[64]u8) -> (s: Audio_Summary, ok: bool) {
	s.dur_s = f64(len(cap.pcm)) / f64(ba.SAMPLE_RATE)
	s.rms = ba.compute_rms_f32(cap.f32s[:])
	clipped := 0
	zc := 0
	for v, i in cap.f32s {
		if math.is_nan(v) || math.is_inf(v) { s.non_finite += 1; continue }
		a := abs(v)
		if a > s.peak do s.peak = a
		if a >= 0.999 do clipped += 1
		if i > 0 && ((cap.f32s[i - 1] >= 0) != (v >= 0)) do zc += 1
	}
	s.clip_pct = f64(clipped) * 100.0 / f64(max(len(cap.f32s), 1))
	s.zcr = f64(zc) / f64(max(len(cap.f32s), 1))

	if ba.wav_write_s16_mono(wav_path, cap.pcm[:]) != .None do return s, false
	cbytes := mem.slice_to_bytes(cap.codes[:])
	if !write_bytes(codes_path, cbytes) do return s, false
	wbytes, werr := os.read_entire_file_from_path(wav_path, context.temp_allocator)
	if werr != nil do return s, false
	s.wav_bytes = len(wbytes)
	s.wav_hex = ba.blake3_to_hex(ba.blake3_sum_256(wbytes), wh_buf)
	s.code_bytes = len(cbytes)
	s.code_hex = ba.blake3_to_hex(ba.blake3_sum_256(cbytes), ch_buf)
	return s, true
}

run_tracked :: proc(
	eng: ^ba.Breeze_Engine,
	voc: ^ba.Vocoder_Engine,
	p: ba.Breeze_Synth_Params,
	cap: ^Capture_State,
	st: ^ba.Breeze_Synth_Stats,
) -> (allocs: i64, leaks, bad_frees: int, err: ba.Audio_Error) {
	clear(&cap.pcm); clear(&cap.f32s); clear(&cap.codes)
	nc, nu, enc_ms, perr := ba.breeze_prepare_prompts(eng, p)
	if perr != .None do return 0, 0, 0, perr

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	prev := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	err = ba.breeze_synthesize_prepared_streamed(eng, voc, nc, nu, p, capture_chunk_cb, cap, st)
	context.allocator = prev
	st.encoder_ms = enc_ms
	st.ttfa_ms += enc_ms
	st.total_wall_ms += enc_ms
	return track.total_allocation_count, len(track.allocation_map), len(track.bad_free_array), err
}

write_timing_obj :: proc(sb: ^strings.Builder, name: string, st: ^ba.Breeze_Synth_Stats, dur_s: f64, trailing_comma: bool) {
	nf := f64(max(st.generated_frames, 1))
	audio_ms := dur_s * 1000.0
	fmt.sbprintf(sb, "  %q: ", name)
	strings.write_string(sb, "{\n")
	fmt.sbprintf(sb, "    \"encoder_ms\": %.3f,\n", st.encoder_ms)
	fmt.sbprintf(sb, "    \"prefill_ms\": %.3f,\n", st.prefill_ms)
	fmt.sbprintf(sb, "    \"ttfa_ms\": %.3f,\n", st.ttfa_ms)
	fmt.sbprintf(sb, "    \"total_wall_ms\": %.3f,\n", st.total_wall_ms)
	fmt.sbprintf(sb, "    \"audio_ms\": %.3f,\n", audio_ms)
	fmt.sbprintf(sb, "    \"e2e_rtf\": %.4f,\n", st.total_wall_ms > 0 ? audio_ms / st.total_wall_ms : 0)
	fmt.sbprintf(sb, "    \"backbone_ms_per_frame_wall\": %.4f,\n", st.backbone_wall_ms_sum / nf)
	fmt.sbprintf(sb, "    \"backbone_ms_per_frame_gpu\": %.4f,\n", st.backbone_gpu_ms_sum / nf)
	fmt.sbprintf(sb, "    \"depth_ms_per_frame_wall\": %.4f,\n", st.depth_wall_ms_sum / nf)
	fmt.sbprintf(sb, "    \"depth_ms_per_frame_gpu\": %.4f,\n", st.depth_gpu_ms_sum / nf)
	fmt.sbprintf(sb, "    \"vocoder_ms_per_frame_wall\": %.4f,\n", st.vocoder_wall_ms_sum / nf)
	fmt.sbprintf(sb, "    \"vocoder_ms_per_frame_gpu\": %.4f,\n", st.vocoder_gpu_ms_sum / nf)
	fmt.sbprintf(sb, "    \"host_sample_ms_per_frame\": %.4f\n", st.host_sample_ms_sum / nf)
	if trailing_comma { strings.write_string(sb, "  },\n") } else { strings.write_string(sb, "  }\n") }
}

write_mode_rcpt :: proc(sb: ^strings.Builder, name: string, st: ^ba.Breeze_Synth_Stats, sum: ^Audio_Summary, cfg_scale: f32, trailing_comma: bool) {
	fmt.sbprintf(sb, "  %q: ", name)
	strings.write_string(sb, "{\n")
	fmt.sbprintf(sb, "    \"cfg_scale\": %.2f,\n", cfg_scale)
	fmt.sbprintf(sb, "    \"prompt_cond_tokens\": %d,\n", st.prompt_cond_tokens)
	fmt.sbprintf(sb, "    \"prompt_unc_tokens\": %d,\n", st.prompt_unc_tokens)
	fmt.sbprintf(sb, "    \"generated_frames\": %d,\n", st.generated_frames)
	fmt.sbprintf(sb, "    \"skipped_pad_frames\": %d,\n", st.skipped_pad_frames)
	fmt.sbprintf(sb, "    \"stopped_on_eos\": %v,\n", st.stopped_on_eos)
	fmt.sbprintf(sb, "    \"nan_inf_detected\": %v,\n", st.nan_inf_detected)
	fmt.sbprintf(sb, "    \"samples\": %d,\n", int(math.round(sum.dur_s * f64(ba.SAMPLE_RATE))))
	fmt.sbprintf(sb, "    \"duration_s\": %.4f,\n", sum.dur_s)
	fmt.sbprintf(sb, "    \"non_finite\": %d,\n", sum.non_finite)
	fmt.sbprintf(sb, "    \"rms\": %.6f,\n", sum.rms)
	fmt.sbprintf(sb, "    \"peak\": %.6f,\n", sum.peak)
	fmt.sbprintf(sb, "    \"clipped_pct\": %.4f,\n", sum.clip_pct)
	fmt.sbprintf(sb, "    \"zero_crossing_rate\": %.6f,\n", sum.zcr)
	fmt.sbprintf(sb, "    \"codes_bytes\": %d,\n", sum.code_bytes)
	fmt.sbprintf(sb, "    \"codes_blake3\": %q,\n", sum.code_hex)
	fmt.sbprintf(sb, "    \"wav_bytes\": %d,\n", sum.wav_bytes)
	fmt.sbprintf(sb, "    \"wav_blake3\": %q,\n", sum.wav_hex)
	fmt.sbprintf(sb, "    \"warm_allocs\": %d,\n", sum.allocs)
	fmt.sbprintf(sb, "    \"warm_leaks\": %d,\n", sum.leaks)
	fmt.sbprintf(sb, "    \"warm_bad_frees\": %d\n", sum.bad_frees)
	if trailing_comma { strings.write_string(sb, "  },\n") } else { strings.write_string(sb, "  }\n") }
}

main :: proc() {
	out_dir := DEFAULT_OUT_DIR
	voice_path := DEFAULT_VOICE_BRZV
	text := DEFAULT_SENTENCE
	instruction := DEFAULT_INSTRUCTION
	mode := "verify" // "verify" | "clone" | "design"
	cfg_scale := f32(1.0)
	seed: u64 = 42
	max_frames := 250
	custom_temp := f32(-1.0)
	custom_out := ""
	do_play := false

	for i := 1; i < len(os.args); i += 1 {
		arg := os.args[i]
		if arg == "--play" {
			do_play = true
		} else if arg == "--out-dir" && i + 1 < len(os.args) {
			out_dir = os.args[i + 1]; i += 1
		} else if arg == "--mode" && i + 1 < len(os.args) {
			mode = os.args[i + 1]; i += 1
		} else if arg == "--voice" && i + 1 < len(os.args) {
			voice_path = os.args[i + 1]; i += 1
		} else if arg == "--text" && i + 1 < len(os.args) {
			text = os.args[i + 1]; i += 1
		} else if arg == "--instruction" && i + 1 < len(os.args) {
			instruction = os.args[i + 1]; i += 1
		} else if arg == "--cfg" && i + 1 < len(os.args) {
			if v, ok := strconv.parse_f32(os.args[i + 1]); ok do cfg_scale = v
			i += 1
		} else if arg == "--seed" && i + 1 < len(os.args) {
			if v, ok := strconv.parse_u64(os.args[i + 1]); ok do seed = v
			i += 1
		} else if arg == "--max-frames" && i + 1 < len(os.args) {
			if v, ok := strconv.parse_int(os.args[i + 1]); ok && v > 0 do max_frames = v
			i += 1
		} else if arg == "--temp" && i + 1 < len(os.args) {
			if v, ok := strconv.parse_f32(os.args[i + 1]); ok do custom_temp = v
			i += 1
		} else if arg == "--out" && i + 1 < len(os.args) {
			custom_out = os.args[i + 1]; i += 1
		}
	}

	_ = os.make_directory(out_dir)

	t_init := time.tick_now()
	ctx, cerr := ba.vk_context_init(true)
	if cerr != .None { fmt.eprintf("vk_context_init failed: %v\n", cerr); os.exit(1) }
	defer ba.vk_context_destroy(ctx)
	pipes, perr := ba.pipelines_init(ctx)
	if perr != .None { fmt.eprintf("pipelines_init failed: %v\n", perr); os.exit(1) }
	defer ba.pipelines_destroy(ctx, &pipes)
	voc, voc_err := ba.breeze_vocoder_init(ctx, pipes, DEFAULT_BREEZE_GGUF, 16)
	if voc_err != .None { fmt.eprintf("breeze_vocoder_init failed: %v\n", voc_err); os.exit(1) }
	defer ba.vocoder_destroy(voc)
	eng, eng_err := ba.breeze_init(ctx, pipes, DEFAULT_BREEZE_GGUF, ba.BREEZE_MAX_SEQ)
	if eng_err != .None { fmt.eprintf("breeze_init failed: %v\n", eng_err); os.exit(1) }
	defer ba.breeze_destroy(eng)
	load_ms := time.duration_milliseconds(time.tick_since(t_init))

	temp := custom_temp >= 0 ? custom_temp : eng.tok.cfg.temperature
	dd_t := temp <= 0 ? f32(0) : eng.tok.cfg.dd_temp

	cap: Capture_State
	reserve(&cap.pcm, max_frames * ba.HOP_LENGTH)
	reserve(&cap.f32s, max_frames * ba.HOP_LENGTH)
	reserve(&cap.codes, max_frames * ba.NUM_CODEBOOKS)
	defer { delete(cap.pcm); delete(cap.f32s); delete(cap.codes) }

	// Interactive single-mode execution (--mode clone|design)
	if mode == "clone" || mode == "design" {
		va: ba.Voice_Asset
		has_va := false
		if mode == "clone" {
			v, verr := ba.voice_open_file(voice_path)
			if verr != .None { fmt.eprintf("voice_open_file failed: %v\n", verr); os.exit(1) }
			va = v; has_va = true
		}
		defer if has_va do ba.voice_asset_destroy(&va)

		p := ba.Breeze_Synth_Params{
			text           = text,
			instruction    = mode == "design" ? instruction : "",
			voice          = has_va ? &va : nil,
			cfg_scale      = cfg_scale,
			seed           = seed,
			max_frames     = max_frames,
			temperature    = temp,
			top_k          = int(eng.tok.cfg.top_k),
			top_p          = eng.tok.cfg.top_p,
			rep_penalty    = eng.tok.cfg.rep_penalty,
			dd_temperature = dd_t,
			dd_top_k       = int(eng.tok.cfg.dd_top_k),
		}
		st: ba.Breeze_Synth_Stats
		allocs, leaks, bf, serr := run_tracked(eng, voc, p, &cap, &st)
		if serr != .None { fmt.eprintf("synth failed: %v\n", serr); os.exit(1) }
		out_wav := len(custom_out) > 0 ? custom_out : fmt.tprintf("%s\\breeze2_%s.wav", out_dir, mode)
		if ba.wav_write_s16_mono(out_wav, cap.pcm[:]) != .None { fmt.eprintln("wav write failed"); os.exit(1) }
		dur_s := f64(len(cap.pcm)) / f64(ba.SAMPLE_RATE)
		fmt.printf("breeze2 %s OK | frames=%d eos=%v dur=%.2fs cfg=%.2f | enc=%.1fms pf=%.1fms ttfa=%.1fms total=%.1fms (RTF=%.2fx) | allocs=%d leaks=%d bf=%d val_errs=%d\n",
			mode, st.generated_frames, st.stopped_on_eos, dur_s, cfg_scale,
			st.encoder_ms, st.prefill_ms, st.ttfa_ms, st.total_wall_ms,
			st.total_wall_ms > 0 ? (dur_s * 1000.0) / st.total_wall_ms : 0,
			allocs, leaks, bf, ba.vk_validation_errors())
		if do_play {
			if perr2 := ba.wasapi_play_pcm_s16_mono(cap.pcm[:]); perr2 != .None {
				fmt.eprintf("WASAPI play failed: %v\n", perr2)
			}
		}
		return
	}

	// Default headless verification mode: Mode A (BRZV clone, cfg=1.0), Mode B (voice design, cfg=1.0),
	// plus guided CFG=2.0 timing/sanity verification pass (max_frames=32).
	va, verr := ba.voice_open_file(voice_path)
	if verr != .None { fmt.eprintf("voice_open_file(%s) failed: %v\n", voice_path, verr); os.exit(1) }
	defer ba.voice_asset_destroy(&va)
	vh_buf: [64]u8
	v_hex := ba.blake3_to_hex(va.hash, &vh_buf)

	p_clone := ba.Breeze_Synth_Params{
		text           = text,
		instruction    = "",
		voice          = &va,
		cfg_scale      = 1.0,
		seed           = seed,
		max_frames     = max_frames,
		temperature    = temp,
		top_k          = int(eng.tok.cfg.top_k),
		top_p          = eng.tok.cfg.top_p,
		rep_penalty    = eng.tok.cfg.rep_penalty,
		dd_temperature = dd_t,
		dd_top_k       = int(eng.tok.cfg.dd_top_k),
	}
	st_clone: ba.Breeze_Synth_Stats
	ca, cl, cbf, e1 := run_tracked(eng, voc, p_clone, &cap, &st_clone)
	if e1 != .None { fmt.eprintf("clone synth failed: %v\n", e1); os.exit(1) }
	cwh, cch: [64]u8
	sum_clone, ok1 := summarize_and_write(&cap, fmt.tprintf("%s\\breeze2_clone_a003.wav", out_dir), fmt.tprintf("%s\\breeze2_clone_codes_a003.bin", out_dir), &cwh, &cch)
	if !ok1 { fmt.eprintln("clone write failed"); os.exit(1) }
	sum_clone.allocs = ca; sum_clone.leaks = cl; sum_clone.bad_frees = cbf

	p_design := p_clone
	p_design.voice = nil
	p_design.instruction = instruction
	st_design: ba.Breeze_Synth_Stats
	da, dl, dbf, e2 := run_tracked(eng, voc, p_design, &cap, &st_design)
	if e2 != .None { fmt.eprintf("design synth failed: %v\n", e2); os.exit(1) }
	dwh, dch: [64]u8
	sum_design, ok2 := summarize_and_write(&cap, fmt.tprintf("%s\\breeze2_design_a003.wav", out_dir), fmt.tprintf("%s\\breeze2_design_codes_a003.bin", out_dir), &dwh, &dch)
	if !ok2 { fmt.eprintln("design write failed"); os.exit(1) }
	sum_design.allocs = da; sum_design.leaks = dl; sum_design.bad_frees = dbf

	// Guided CFG=2.0 verification & timing pass (design mode, max_frames=32)
	p_cfg2 := p_design
	p_cfg2.cfg_scale = 2.0
	p_cfg2.max_frames = 32
	st_cfg2: ba.Breeze_Synth_Stats
	ga, gl, gbf, e3 := run_tracked(eng, voc, p_cfg2, &cap, &st_cfg2)
	if e3 != .None { fmt.eprintf("cfg2 synth failed: %v\n", e3); os.exit(1) }
	gwh, gch: [64]u8
	sum_cfg2, ok3 := summarize_and_write(&cap, fmt.tprintf("%s\\breeze2_cfg2_probe_a003.wav", out_dir), fmt.tprintf("%s\\breeze2_cfg2_codes_a003.bin", out_dir), &gwh, &gch)
	if !ok3 { fmt.eprintln("cfg2 write failed"); os.exit(1) }
	sum_cfg2.allocs = ga; sum_cfg2.leaks = gl; sum_cfg2.bad_frees = gbf

	// Check CFG=2.0 prefill logits differ from cond-only logits
	lc := (cast([^]f32)eng.bb_logits_host[0].mapped)[:ba.BREEZE_BB_VOCAB]
	lu := (cast([^]f32)eng.bb_logits_host[1].mapped)[:ba.BREEZE_BB_VOCAB]
	cfg_diff := f32(0)
	for i in 0 ..< ba.BREEZE_BB_VOCAB {
		d := abs((lu[i] + 2.0 * (lc[i] - lu[i])) - lc[i])
		if d > cfg_diff do cfg_diff = d
	}

	pmc: PROCESS_MEMORY_COUNTERS
	pmc.cb = size_of(pmc)
	_ = GetProcessMemoryInfo(win.GetCurrentProcess(), &pmc, pmc.cb)
	peak_ws_mib := f64(pmc.PeakWorkingSetSize) / (1024.0 * 1024.0)

	// Deterministic receipt (NO timings -> byte-identical across runs!)
	sb := strings.builder_make(context.temp_allocator)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"bionic-audio.receipt.v3\",\n")
	strings.write_string(&sb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	strings.write_string(&sb, "  \"attempt\": \"bionic-audio-a003\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"review_kind\": \"ai_only\",\n")
	fmt.sbprintf(&sb, "  \"gpu\": %q,\n", ba.vk_caps_device_name(&ctx.caps))
	fmt.sbprintf(&sb, "  \"subgroup_size\": %d,\n", ctx.caps.subgroup_size)
	fmt.sbprintf(&sb, "  \"coop_matrix2_enabled\": %v,\n", ctx.caps.coop_matrix2_enabled)
	fmt.sbprintf(&sb, "  \"validation_errors\": %d,\n", ba.vk_validation_errors())
	fmt.sbprintf(&sb, "  \"breeze_uploaded_bytes\": %d,\n", eng.w.uploaded_bytes)
	fmt.sbprintf(&sb, "  \"vocoder_uploaded_bytes\": %d,\n", voc.w.uploaded_bytes)
	fmt.sbprintf(&sb, "  \"text\": %q,\n", text)
	fmt.sbprintf(&sb, "  \"instruction\": %q,\n", instruction)
	fmt.sbprintf(&sb, "  \"seed\": %d,\n", seed)
	fmt.sbprintf(&sb, "  \"temperature\": %.4f,\n", temp)
	fmt.sbprintf(&sb, "  \"top_k\": %d,\n", p_clone.top_k)
	fmt.sbprintf(&sb, "  \"repetition_penalty\": %.4f,\n", p_clone.rep_penalty)
	fmt.sbprintf(&sb, "  \"dd_temperature\": %.4f,\n", dd_t)
	fmt.sbprintf(&sb, "  \"dd_top_k\": %d,\n", p_clone.dd_top_k)
	fmt.sbprintf(&sb, "  \"cfg2_last_step_logit_max_diff\": %.6f,\n", cfg_diff)
	strings.write_string(&sb, "  \"voice\": {\n")
	fmt.sbprintf(&sb, "    \"path\": %q,\n", voice_path)
	fmt.sbprintf(&sb, "    \"engine\": %q,\n", "BRZV")
	fmt.sbprintf(&sb, "    \"frames\": %d,\n", va.frames)
	fmt.sbprintf(&sb, "    \"blake3\": %q\n", v_hex)
	strings.write_string(&sb, "  },\n")
	write_mode_rcpt(&sb, "mode_a_clone", &st_clone, &sum_clone, 1.0, true)
	write_mode_rcpt(&sb, "mode_b_design", &st_design, &sum_design, 1.0, true)
	write_mode_rcpt(&sb, "mode_cfg2_probe", &st_cfg2, &sum_cfg2, 2.0, false)
	strings.write_string(&sb, "}\n")

	if !write_bytes(fmt.tprintf("%s\\BIONIC-AUDIO-A003-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb)) {
		fmt.eprintln("receipt write failed"); os.exit(1)
	}

	tsb := strings.builder_make(context.temp_allocator)
	strings.write_string(&tsb, "{\n")
	strings.write_string(&tsb, "  \"schema\": \"bionic-audio.timing-sidecar.v3\",\n")
	fmt.sbprintf(&tsb, "  \"gpu\": %q,\n", ba.vk_caps_device_name(&ctx.caps))
	fmt.sbprintf(&tsb, "  \"load_ms\": %.3f,\n", load_ms)
	fmt.sbprintf(&tsb, "  \"peak_working_set_mib\": %.3f,\n", peak_ws_mib)
	write_timing_obj(&tsb, "mode_a_clone", &st_clone, sum_clone.dur_s, true)
	write_timing_obj(&tsb, "mode_b_design", &st_design, sum_design.dur_s, true)
	write_timing_obj(&tsb, "mode_cfg2_probe", &st_cfg2, sum_cfg2.dur_s, false)
	strings.write_string(&tsb, "}\n")
	_ = write_bytes(fmt.tprintf("%s\\TIMING-SIDECAR-A003.json", out_dir), transmute([]u8)strings.to_string(tsb))

	fmt.printf("bionic-audio-a003 OK | load=%.1fms peakWS=%.1fMiB val_errs=%d\n", load_ms, peak_ws_mib, ba.vk_validation_errors())
	fmt.printf("  Mode A clone : frames=%d eos=%v dur=%.2fs rms=%.4f peak=%.4f clip=%.3f%% zcr=%.4f enc=%.1fms pf=%.1fms ttfa=%.1fms total=%.1fms (RTF=%.2fx) allocs=%d\n",
		st_clone.generated_frames, st_clone.stopped_on_eos, sum_clone.dur_s, sum_clone.rms, sum_clone.peak, sum_clone.clip_pct, sum_clone.zcr,
		st_clone.encoder_ms, st_clone.prefill_ms, st_clone.ttfa_ms, st_clone.total_wall_ms,
		st_clone.total_wall_ms > 0 ? (sum_clone.dur_s * 1000.0) / st_clone.total_wall_ms : 0, sum_clone.allocs)
	fmt.printf("  Mode B design: frames=%d eos=%v dur=%.2fs rms=%.4f peak=%.4f clip=%.3f%% zcr=%.4f enc=%.1fms pf=%.1fms ttfa=%.1fms total=%.1fms (RTF=%.2fx) allocs=%d\n",
		st_design.generated_frames, st_design.stopped_on_eos, sum_design.dur_s, sum_design.rms, sum_design.peak, sum_design.clip_pct, sum_design.zcr,
		st_design.encoder_ms, st_design.prefill_ms, st_design.ttfa_ms, st_design.total_wall_ms,
		st_design.total_wall_ms > 0 ? (sum_design.dur_s * 1000.0) / st_design.total_wall_ms : 0, sum_design.allocs)
	fmt.printf("  CFG=2.0 probe: frames=%d dur=%.2fs rms=%.4f peak=%.4f diff=%.4f enc=%.1fms pf=%.1fms ttfa=%.1fms total=%.1fms (RTF=%.2fx) allocs=%d\n",
		st_cfg2.generated_frames, sum_cfg2.dur_s, sum_cfg2.rms, sum_cfg2.peak, cfg_diff,
		st_cfg2.encoder_ms, st_cfg2.prefill_ms, st_cfg2.ttfa_ms, st_cfg2.total_wall_ms,
		st_cfg2.total_wall_ms > 0 ? (sum_cfg2.dur_s * 1000.0) / st_cfg2.total_wall_ms : 0, sum_cfg2.allocs)
}
