package main

import "core:fmt"
import "core:math"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import ba "../src"

DEFAULT_OUT_DIR     :: "G:\\bionic-audio-a001-target"
DEFAULT_QWEN_TOK    :: "C:\\phoenix-tts\\qwen3-tts-0.6b\\qwen-tokenizer-12hz-Q8_0.gguf"
DEFAULT_QWEN_TALKER :: "C:\\phoenix-tts\\qwen3-tts-0.6b\\qwen-talker-0.6b-base-Q8_0.gguf"
DEFAULT_BREEZE      :: "C:\\phoenix-tts\\breeze-native-20260906\\breeze-tts-2-q8_0.gguf"
DEFAULT_VOICE_QWEN  :: "C:\\phoenix-tts\\reader-storage\\voices\\ed74203dd3be06aad3ca1ea731e89d57e7fa7b0b24e94e35fa7ec5903a31e653.qwen"
DEFAULT_VOICE_BRZV  :: "C:\\phoenix-tts\\reader-storage\\voices\\29650c9fb37cad39debf7519b3b577c0e01157beb20c4f1822c54847940ecd8b.breeze"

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
	max_frames := 64
	do_play := false

	for i := 1; i < len(os.args); i += 1 {
		arg := os.args[i]
		if arg == "--play" {
			do_play = true
		} else if arg == "--out-dir" && i + 1 < len(os.args) {
			out_dir = os.args[i + 1]; i += 1
		} else if arg == "--voice" && i + 1 < len(os.args) {
			voice_path = os.args[i + 1]; i += 1
		} else if arg == "--breeze-voice" {
			voice_path = DEFAULT_VOICE_BRZV
		}
	}

	_ = os.make_directory(out_dir)

	// 1. Deterministic GGUF audio schema audit (BA1-G3)
	audit_path := fmt.tprintf("%s\\GGUF-AUDIO-SCHEMA-AUDIT-A001.json", out_dir)
	if aerr := ba.audit_local_audio_ggufs(DEFAULT_QWEN_TOK, DEFAULT_QWEN_TALKER, DEFAULT_BREEZE, audit_path); aerr != .None {
		fmt.eprintf("audit_local_audio_ggufs failed: %v\n", aerr)
		os.exit(1)
	}
	audit_bytes, _ := os.read_entire_file_from_path(audit_path, context.temp_allocator)
	audit_b3 := ba.blake3_sum_256(audit_bytes)
	audit_hex_buf: [64]u8
	audit_hex := ba.blake3_to_hex(audit_b3, &audit_hex_buf)

	// 2. Parse real enrolled voice asset (BA1-G2)
	va, verr := ba.voice_open_file(voice_path)
	if verr != .None {
		fmt.eprintf("voice_open_file(%s) failed: %v\n", voice_path, verr)
		os.exit(1)
	}
	defer ba.voice_asset_destroy(&va)
	v_hex_buf: [64]u8
	v_hex := ba.blake3_to_hex(va.hash, &v_hex_buf)

	n_frames := min(va.frames, max_frames)
	codes := make([]i32, n_frames * 16)
	defer delete(codes)
	_ = ba.voice_to_canonical_frame_major(&va, codes, n_frames)

	// 3. Init raw Vulkan 1.3 compute context (validation ON, coopmat2 OFF)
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

	t_load := time.tick_now()
	eng, eerr := ba.vocoder_init(ctx, pipes, DEFAULT_QWEN_TOK, u32(max_frames))
	if eerr != .None {
		fmt.eprintf("vocoder_init failed: %v\n", eerr)
		os.exit(1)
	}
	defer ba.vocoder_destroy(eng)
	load_ms := time.duration_milliseconds(time.tick_since(t_load))

	n_samples := n_frames * ba.HOP_LENGTH
	pcm_full := make([]i16, n_samples)
	f32_full := make([]f32, n_samples)
	pcm_str  := make([]i16, n_samples)
	f32_str  := make([]f32, n_samples)
	defer { delete(pcm_full); delete(f32_full); delete(pcm_str); delete(f32_str) }

	// Single-pass decode
	if rerr := ba.vocoder_reset_state(eng); rerr != .None { os.exit(1) }
	t_full := time.tick_now()
	full_prof: ba.Chunk_Profile
	if derr := ba.vocoder_decode_chunk(eng, codes, n_frames, pcm_full, f32_full, &full_prof); derr != .None {
		fmt.eprintf("full decode failed: %v\n", derr)
		os.exit(1)
	}
	full_wall_ms := time.duration_milliseconds(time.tick_since(t_full))

	// 4-frame causal streaming decode (BA1-G5)
	if rerr := ba.vocoder_reset_state(eng); rerr != .None { os.exit(1) }
	t_str := time.tick_now()
	str_gpu_sum: ba.Chunk_Profile
	n_chunks := 0
	for f0 := 0; f0 < n_frames; f0 += ba.MAX_CHUNK_FRAMES {
		cnt := min(ba.MAX_CHUNK_FRAMES, n_frames - f0)
		s0 := f0 * ba.HOP_LENGTH
		s1 := (f0 + cnt) * ba.HOP_LENGTH
		cprof: ba.Chunk_Profile
		if derr := ba.vocoder_decode_chunk(eng, codes[f0 * 16:], cnt, pcm_str[s0:s1], f32_str[s0:s1], &cprof); derr != .None {
			fmt.eprintf("stream chunk %d failed: %v\n", f0, derr)
			os.exit(1)
		}
		for st in ba.Timing_Stage {
			if st == .Count do continue
			str_gpu_sum.stage_ms[st] += cprof.stage_ms[st]
		}
		str_gpu_sum.total_gpu_ms += cprof.total_gpu_ms
		n_chunks += 1
	}
	str_wall_ms := time.duration_milliseconds(time.tick_since(t_str))

	// Validate finiteness, RMS, SNR
	non_finite := 0
	for s in f32_full do if math.is_nan(s) || math.is_inf(s) do non_finite += 1
	for s in f32_str do if math.is_nan(s) || math.is_inf(s) do non_finite += 1
	rms_full := ba.compute_rms_f32(f32_full)
	rms_str  := ba.compute_rms_f32(f32_str)
	snr_db   := ba.compute_snr_db(f32_full, f32_str)

	wav_full_path := fmt.tprintf("%s\\reconstructed_voice_a001.wav", out_dir)
	wav_str_path  := fmt.tprintf("%s\\reconstructed_voice_a001_streamed.wav", out_dir)
	if ba.wav_write_s16_mono(wav_full_path, pcm_full) != .None || ba.wav_write_s16_mono(wav_str_path, pcm_str) != .None {
		fmt.eprintln("wav write failed")
		os.exit(1)
	}
	wav_full_b, _ := os.read_entire_file_from_path(wav_full_path, context.temp_allocator)
	wav_str_b, _  := os.read_entire_file_from_path(wav_str_path, context.temp_allocator)
	wf_hex_buf, ws_hex_buf: [64]u8
	wf_hex := ba.blake3_to_hex(ba.blake3_sum_256(wav_full_b), &wf_hex_buf)
	ws_hex := ba.blake3_to_hex(ba.blake3_sum_256(wav_str_b), &ws_hex_buf)

	// Measure 100 warm 4-frame streaming chunks under tracking allocator (BA1-G6)
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	prev_alloc := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	warm_pcm := make([]i16, ba.MAX_CHUNK_FRAMES * ba.HOP_LENGTH, prev_alloc)
	defer delete(warm_pcm, prev_alloc)
	t_warm := time.tick_now()
	for _ in 0 ..< 100 {
		if derr := ba.vocoder_decode_chunk(eng, codes, ba.MAX_CHUNK_FRAMES, warm_pcm); derr != .None {
			context.allocator = prev_alloc
			fmt.eprintf("warm chunk failed: %v\n", derr)
			os.exit(1)
		}
	}
	warm_wall_ms := time.duration_milliseconds(time.tick_since(t_warm))
	context.allocator = prev_alloc

	// Deterministic receipt (NO timings or random IDs -> byte-identical across runs!)
	sb := strings.builder_make(context.temp_allocator)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"bionic-audio.receipt.v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	strings.write_string(&sb, "  \"attempt\": \"bionic-audio-a001\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"review_kind\": \"ai_only\",\n")
	fmt.sbprintf(&sb, "  \"gpu\": %q,\n", ba.vk_caps_device_name(&ctx.caps))
	fmt.sbprintf(&sb, "  \"subgroup_size\": %d,\n", ctx.caps.subgroup_size)
	fmt.sbprintf(&sb, "  \"coop_matrix2_enabled\": %v,\n", ctx.caps.coop_matrix2_enabled)
	fmt.sbprintf(&sb, "  \"shader_count\": %d,\n", int(ba.Shader_Kind.Count))
	fmt.sbprintf(&sb, "  \"validation_errors\": %d,\n", ba.vk_validation_errors())
	fmt.sbprintf(&sb, "  \"vocoder_uploaded_bytes\": %d,\n", eng.w.uploaded_bytes)
	fmt.sbprintf(&sb, "  \"audit_json_bytes\": %d,\n", len(audit_bytes))
	fmt.sbprintf(&sb, "  \"audit_json_blake3\": %q,\n", audit_hex)
	strings.write_string(&sb, "  \"voice\": {\n")
	fmt.sbprintf(&sb, "    \"path\": %q,\n", voice_path)
	fmt.sbprintf(&sb, "    \"engine\": %q,\n", va.engine == .Qwen_QWNV ? "QWNV" : "BRZV")
	fmt.sbprintf(&sb, "    \"total_frames\": %d,\n", va.frames)
	fmt.sbprintf(&sb, "    \"decoded_frames\": %d,\n", n_frames)
	fmt.sbprintf(&sb, "    \"speaker_dim\": %d,\n", va.speaker_dim)
	fmt.sbprintf(&sb, "    \"blake3\": %q\n", v_hex)
	strings.write_string(&sb, "  },\n")
	strings.write_string(&sb, "  \"reconstruction\": {\n")
	fmt.sbprintf(&sb, "    \"sample_rate\": %d,\n", ba.SAMPLE_RATE)
	fmt.sbprintf(&sb, "    \"samples\": %d,\n", n_samples)
	fmt.sbprintf(&sb, "    \"non_finite\": %d,\n", non_finite)
	fmt.sbprintf(&sb, "    \"rms_full\": %.6f,\n", rms_full)
	fmt.sbprintf(&sb, "    \"rms_streamed\": %.6f,\n", rms_str)
	fmt.sbprintf(&sb, "    \"stream_vs_full_snr_db\": %.4f,\n", snr_db)
	fmt.sbprintf(&sb, "    \"wav_full_bytes\": %d,\n", len(wav_full_b))
	fmt.sbprintf(&sb, "    \"wav_full_blake3\": %q,\n", wf_hex)
	fmt.sbprintf(&sb, "    \"wav_streamed_bytes\": %d,\n", len(wav_str_b))
	fmt.sbprintf(&sb, "    \"wav_streamed_blake3\": %q\n", ws_hex)
	strings.write_string(&sb, "  },\n")
	strings.write_string(&sb, "  \"warm_streaming_100_chunks\": {\n")
	fmt.sbprintf(&sb, "    \"chunk_frames\": %d,\n", ba.MAX_CHUNK_FRAMES)
	fmt.sbprintf(&sb, "    \"allocs\": %d,\n", track.total_allocation_count)
	fmt.sbprintf(&sb, "    \"leaks\": %d,\n", len(track.allocation_map))
	fmt.sbprintf(&sb, "    \"bad_frees\": %d\n", len(track.bad_free_array))
	strings.write_string(&sb, "  }\n}\n")

	rcpt_path := fmt.tprintf("%s\\BIONIC-AUDIO-A001-RECEIPT.json", out_dir)
	rcpt_bytes := transmute([]u8)strings.to_string(sb)
	if !write_bytes(rcpt_path, rcpt_bytes) {
		fmt.eprintln("receipt write failed")
		os.exit(1)
	}

	// Separate timing sidecar (non-deterministic wall & GPU timestamps)
	ms_per_frame_gpu := str_gpu_sum.total_gpu_ms / f64(max(n_frames, 1))
	ms_per_frame_wall := str_wall_ms / f64(max(n_frames, 1))
	warm_ms_per_frame := warm_wall_ms / 400.0
	tsb := strings.builder_make(context.temp_allocator)
	strings.write_string(&tsb, "{\n")
	fmt.sbprintf(&tsb, "  \"schema\": \"bionic-audio.timing-sidecar.v1\",\n")
	fmt.sbprintf(&tsb, "  \"gpu\": %q,\n", ba.vk_caps_device_name(&ctx.caps))
	fmt.sbprintf(&tsb, "  \"vocoder_load_ms\": %.3f,\n", load_ms)
	fmt.sbprintf(&tsb, "  \"full_64f_wall_ms\": %.3f,\n", full_wall_ms)
	fmt.sbprintf(&tsb, "  \"full_64f_gpu_ms\": %.3f,\n", full_prof.total_gpu_ms)
	fmt.sbprintf(&tsb, "  \"stream_4f_wall_ms\": %.3f,\n", str_wall_ms)
	fmt.sbprintf(&tsb, "  \"stream_4f_gpu_ms\": %.3f,\n", str_gpu_sum.total_gpu_ms)
	fmt.sbprintf(&tsb, "  \"stream_gpu_ms_per_frame\": %.4f,\n", ms_per_frame_gpu)
	fmt.sbprintf(&tsb, "  \"stream_gpu_rtf\": %.3f,\n", ms_per_frame_gpu > 0 ? 80.0 / ms_per_frame_gpu : 0)
	fmt.sbprintf(&tsb, "  \"stream_wall_ms_per_frame\": %.4f,\n", ms_per_frame_wall)
	fmt.sbprintf(&tsb, "  \"stream_wall_rtf\": %.3f,\n", ms_per_frame_wall > 0 ? 80.0 / ms_per_frame_wall : 0)
	fmt.sbprintf(&tsb, "  \"warm_100x4f_wall_ms\": %.3f,\n", warm_wall_ms)
	fmt.sbprintf(&tsb, "  \"warm_ms_per_frame\": %.4f,\n", warm_ms_per_frame)
	fmt.sbprintf(&tsb, "  \"warm_rtf\": %.3f,\n", warm_ms_per_frame > 0 ? 80.0 / warm_ms_per_frame : 0)
	strings.write_string(&tsb, "  \"stream_gpu_stages_ms\": {\n")
	for st in ba.Timing_Stage {
		if st == .Count do continue
		comma := st != .DAC_Post_PCM ? "," : ""
		fmt.sbprintf(&tsb, "    %q: %.4f%s\n", ba.TIMING_STAGE_NAMES[st], str_gpu_sum.stage_ms[st], comma)
	}
	strings.write_string(&tsb, "  }\n}\n")
	_ = write_bytes(fmt.tprintf("%s\\TIMING-SIDECAR-A001.json", out_dir), transmute([]u8)strings.to_string(tsb))

	fmt.printf("bionic-audio-a001 OK | voice=%s (%d/%d frames) | rms=%.5f | SNR=%.2f dB | load=%.1f ms | stream GPU=%.3f ms/f (RTF=%.2fx) | warm=%.3f ms/f (RTF=%.2fx) | allocs=%d | val_errs=%d\n",
		va.engine == .Qwen_QWNV ? "QWNV" : "BRZV", n_frames, va.frames, rms_str, snr_db, load_ms,
		ms_per_frame_gpu, ms_per_frame_gpu > 0 ? 80.0 / ms_per_frame_gpu : 0,
		warm_ms_per_frame, warm_ms_per_frame > 0 ? 80.0 / warm_ms_per_frame : 0,
		track.total_allocation_count, ba.vk_validation_errors())

	if do_play {
		fmt.println("Playing reconstructed_voice_a001_streamed.wav via WASAPI...")
		if perr2 := ba.wasapi_play_pcm_s16_mono(pcm_str); perr2 != .None {
			fmt.eprintf("WASAPI play failed: %v\n", perr2)
		}
	}
}
