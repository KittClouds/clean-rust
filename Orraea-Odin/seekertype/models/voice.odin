package seeker_models

// Reader voice: R08's Listen (phoenix-breeze-voices-worker) on bionic-audio a003, Bionic
// Breeze 2 on raw Vulkan 1.3, cloning an enrolled reader voice (BRZV). Synthesis streams
// 24 kHz PCM in 4-frame chunks (320 ms) through a callback. Runs on the app's Vulkan worker
// thread only, beside bionic-nli: see vkshare.odin.

import "core:os"
import "core:strings"
import "core:time"
import ba "../../bionic-audio/src"

BREEZE_GGUF :: `C:\phoenix-tts\breeze-native-20260906\breeze-tts-2-q8_0.gguf`
READER_VOICE :: `C:\phoenix-tts\reader-storage\voices\29650c9fb37cad39debf7519b3b577c0e01157beb20c4f1822c54847940ecd8b.breeze`
VOICE_RATE :: ba.SAMPLE_RATE

Voice_Chunk_Proc :: ba.Pcm_Chunk_Proc

Voice :: struct {
	ctx:      ^ba.Vk_Context,
	ps:       ba.Pipeline_Set,
	ps_ok:    bool,
	voc:      ^ba.Vocoder_Engine,
	eng:      ^ba.Breeze_Engine,
	asset:    ba.Voice_Asset,
	asset_ok: bool,
	path:     string, // the open asset (borrowed)
	ok:       bool,
	error:    string, // static
	load_ms:  f64,
	device:   string, // owned
	voice_id: string, // owned: first 12 hex of the voice's BLAKE3
	seed:     u64,
}

@(private = "file")
voice_release :: proc(v: ^Voice) {
	if v.ctx != nil do vk_bind(v.ctx.instance, v.ctx.device)
	if v.eng != nil do ba.breeze_destroy(v.eng)
	if v.voc != nil do ba.vocoder_destroy(v.voc)
	if v.ps_ok do ba.pipelines_destroy(v.ctx, &v.ps)
	if v.ctx != nil do ba.vk_context_destroy(v.ctx)
	v.eng, v.voc, v.ps_ok, v.ctx = nil, nil, false, nil
}

voice_open :: proc(v: ^Voice) -> bool {
	t0 := time.tick_now()
	if !os.exists(BREEZE_GGUF) {
		v.error = "The Breeze 2 model file is not on this machine."
		return false
	}
	if !os.exists(READER_VOICE) {
		v.error = "The enrolled reader voice is not on this machine."
		return false
	}
	ctx, cerr := ba.vk_context_init(false)
	if cerr != .None {
		v.error = "Vulkan did not start for the reader voice."
		return false
	}
	v.ctx = ctx
	vk_bound(ctx.device)
	ps, perr := ba.pipelines_init(ctx)
	if perr != .None {
		v.error = "The reader voice shaders did not build."
		return false
	}
	v.ps, v.ps_ok = ps, true
	voc, verr := ba.breeze_vocoder_init(ctx, ps, BREEZE_GGUF, 16)
	if verr != .None {
		v.error = "The Breeze 2 vocoder did not load."
		return false
	}
	v.voc = voc
	eng, eerr := ba.breeze_init(ctx, ps, BREEZE_GGUF, ba.BREEZE_MAX_SEQ)
	if eerr != .None {
		v.error = "The Breeze 2 model did not load."
		return false
	}
	v.eng = eng
	asset, aerr := ba.voice_open_file(READER_VOICE)
	if aerr != .None {
		v.error = "The enrolled reader voice failed its check."
		return false
	}
	v.asset, v.asset_ok, v.path = asset, true, READER_VOICE
	hb: [64]u8
	hex := ba.blake3_to_hex(asset.hash, &hb)
	v.voice_id = strings.clone(hex[:12])
	v.device = strings.clone(ba.vk_caps_device_name(&ctx.caps))
	v.seed = 42
	v.load_ms = time.duration_milliseconds(time.tick_since(t0))
	v.ok = true
	return true
}

voice_close :: proc(v: ^Voice) {
	if v.asset_ok do ba.voice_asset_destroy(&v.asset)
	dev := v.ctx != nil ? v.ctx.device : nil
	voice_release(v)
	vk_unbound(dev)
	delete(v.device)
	delete(v.voice_id)
	v^ = {}
}

// One passage, streamed. Deterministic per passage: the seed advances by passage index.
// `spec` picks the voice (its strings must outlive the Voice); nil keeps the one loaded.
voice_speak :: proc(v: ^Voice, text: string, passage: int, on_chunk: Voice_Chunk_Proc, ud: rawptr, spec: ^Voice_Spec = nil) -> (frames: int, ok: bool) {
	if !v.ok do return 0, false
	who, seed, instruction := &v.asset, v.seed, ""
	if spec != nil {
		seed, instruction = spec.seed, spec.instruction
		if spec.asset == "" do who = nil // designed from the instruction
		else if spec.asset != v.path {
			next, err := ba.voice_open_file(spec.asset, spec.hash, true)
			if err != .None do return 0, false
			ba.voice_asset_destroy(&v.asset)
			v.asset, v.path = next, spec.asset
		}
	}
	cfg := v.eng.tok.cfg
	p := ba.Breeze_Synth_Params{
		text = text, instruction = instruction, voice = who, cfg_scale = 1.0, seed = seed + u64(passage),
		temperature = cfg.temperature, top_k = int(cfg.top_k), top_p = cfg.top_p, rep_penalty = cfg.rep_penalty,
		dd_temperature = cfg.dd_temp, dd_top_k = int(cfg.dd_top_k),
	}
	st: ba.Breeze_Synth_Stats
	vk_bind(v.ctx.instance, v.ctx.device)
	err := ba.breeze_synthesize_streamed(v.eng, v.voc, p, on_chunk, ud, &st)
	return st.generated_frames, err == .None && !st.nan_inf_detected
}
