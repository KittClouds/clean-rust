package main

import "core:fmt"
import "core:math"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import win "core:sys/windows"
import bn "../src"

DEFAULT_OUT_DIR  :: "G:\\bionic-nli-a001-target"
DEFAULT_ARM_A    :: "G:\\bionic-nli-a001-target\\ultrabert-nli-allq4.ubrt01"
DEFAULT_ARM_B    :: "G:\\bionic-nli-a001-target\\ultrabert-nli-bookendq8.ubrt01"
DEFAULT_GOLDEN   :: "G:\\bionic-nli-a001-target\\golden_fp32_eval.bin"
DEFAULT_AUDIT    :: "G:\\bionic-nli-a001-target\\FIDELITY-AUDIT-A001.json"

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

write_bytes :: proc(path: string, data: []u8) -> bool {
	f, err := os.open(path, {.Write, .Create, .Trunc})
	if err != nil do return false
	defer os.close(f)
	n, werr := os.write(f, data)
	return werr == nil && n == len(data)
}

label_str :: proc "contextless" (l: bn.Nli_Label) -> string {
	switch l {
	case .Entailment:    return "entailment"
	case .Neutral:       return "neutral"
	case .Contradiction: return "contradiction"
	}
	return "unknown"
}

detect_primary_arm :: proc() -> (arm_name, path: string) {
	raw, err := os.read_entire_file_from_path(DEFAULT_AUDIT, context.temp_allocator)
	if err == nil {
		s := string(raw)
		if strings.contains(s, "\"selected_primary_arm\": \"arm_a\"") {
			return "arm_a", DEFAULT_ARM_A
		}
	}
	return "arm_b", DEFAULT_ARM_B
}

main :: proc() {
	out_dir := DEFAULT_OUT_DIR
	arm_name, crystal_path := detect_primary_arm()
	custom_premise := ""
	custom_hyp := ""
	force_simt := false

	for i := 1; i < len(os.args); i += 1 {
		a := os.args[i]
		if a == "--out-dir" && i + 1 < len(os.args) {
			out_dir = os.args[i + 1]; i += 1
		} else if a == "--crystal" && i + 1 < len(os.args) {
			crystal_path = os.args[i + 1]; arm_name = "custom"; i += 1
		} else if a == "--premise" && i + 1 < len(os.args) {
			custom_premise = os.args[i + 1]; i += 1
		} else if a == "--hypothesis" && i + 1 < len(os.args) {
			custom_hyp = os.args[i + 1]; i += 1
		} else if a == "--simt" {
			force_simt = true
		}
	}
	_ = os.make_directory(out_dir)

	t_init := time.tick_now()
	ctx, cerr := bn.vk_context_init(true)
	if cerr != .None { fmt.eprintf("vk_context_init failed: %v\n", cerr); os.exit(1) }
	defer bn.vk_context_destroy(ctx)
	ps, perr := bn.pipelines_init(ctx)
	if perr != .None { fmt.eprintf("pipelines_init failed: %v\n", perr); os.exit(1) }
	defer bn.pipelines_destroy(ctx, &ps)
	eng, eerr := bn.nli_engine_init(ctx, ps, crystal_path, 4096, 64, force_simt)
	if eerr != .None { fmt.eprintf("nli_engine_init(%s) failed: %v\n", crystal_path, eerr); os.exit(1) }
	defer bn.nli_engine_destroy(eng)
	load_ms := time.duration_milliseconds(time.tick_since(t_init))

	// Interactive single-pair scoring mode
	if len(custom_premise) > 0 && len(custom_hyp) > 0 {
		j, jerr := bn.nli_judge_bidirectional(eng, custom_premise, custom_hyp)
		if jerr != .None { fmt.eprintf("score failed: %v\n", jerr); os.exit(1) }
		fmt.printf("label=%s belnap=%v | ent=%.4f neu=%.4f con=%.4f | rev_used=%v rev_ent=%.4f rev_con=%.4f\n",
			label_str(j.best_label), j.belnap, j.forward.entailment, j.forward.neutral, j.forward.contradiction,
			j.used_reverse, j.reverse.entailment, j.reverse.contradiction)
		return
	}

	gs, ok := bn.golden_load_file(DEFAULT_GOLDEN)
	if !ok { fmt.eprintln("golden_load_file failed"); os.exit(1) }
	defer bn.golden_destroy(&gs)

	// 1. Evaluate 24 golden fixtures against FP32 PyTorch oracle
	agree := 0
	kl_sum := f64(0)
	max_dp := f32(0)
	sc1: [1]bn.Nli_Scores
	lg1: [3]f32
	for fx in gs.evals {
		pair := [1]bn.Nli_Pair{{fx.premise, fx.hyp}}
		if err := bn.nli_score_pairs(eng, pair[:], sc1[:], lg1[:]); err != .None {
			fmt.eprintf("golden eval failed: %v\n", err); os.exit(1)
		}
		fp := bn.softmax3(fx.lg_fp32)
		gp := [3]f32{sc1[0].entailment, sc1[0].neutral, sc1[0].contradiction}
		fl := fp[0] >= fp[1] && fp[0] >= fp[2] ? 0 : (fp[1] >= fp[2] ? 1 : 2)
		gl := int(bn.nli_argmax_label(sc1[0]))
		if fl == gl do agree += 1
		for j in 0 ..< 3 {
			pr := max(f64(fp[j]), 1e-12)
			pg := max(f64(gp[j]), 1e-12)
			kl_sum += pr * (math.ln(pr) - math.ln(pg))
			if d := abs(fp[j] - gp[j]); d > max_dp do max_dp = d
		}
	}
	mean_kl := kl_sum / f64(max(len(gs.evals), 1))

	// 2. Evaluate 4 real H0-SCALE QS25-QS28 abstention probes
	sb_p := strings.builder_make(context.temp_allocator)
	strings.write_string(&sb_p, "[\n")
	for fx, i in gs.probes {
		pair := [1]bn.Nli_Pair{{fx.premise, fx.hyp}}
		if err := bn.nli_score_pairs(eng, pair[:], sc1[:], lg1[:]); err != .None {
			fmt.eprintf("probe eval failed: %v\n", err); os.exit(1)
		}
		fp := bn.softmax3(fx.lg_fp32)
		fl := fp[0] >= fp[1] && fp[0] >= fp[2] ? bn.Nli_Label.Entailment : (fp[1] >= fp[2] ? .Neutral : .Contradiction)
		gl := bn.nli_argmax_label(sc1[0])
		bl := bn.belnap_from_scores(sc1[0])
		strings.write_string(&sb_p, "    {\n")
		fmt.sbprintf(&sb_p, "      \"id\": %q,\n", fx.id)
		fmt.sbprintf(&sb_p, "      \"jina_top1_cosine\": %.4f,\n", fx.jina_sim)
		fmt.sbprintf(&sb_p, "      \"fp32_label\": %q,\n", label_str(fl))
		fmt.sbprintf(&sb_p, "      \"odin_label\": %q,\n", label_str(gl))
		fmt.sbprintf(&sb_p, "      \"belnap\": %q,\n", fmt.tprintf("%v", bl))
		fmt.sbprintf(&sb_p, "      \"entailment\": %.6f,\n", sc1[0].entailment)
		fmt.sbprintf(&sb_p, "      \"neutral\": %.6f,\n", sc1[0].neutral)
		fmt.sbprintf(&sb_p, "      \"contradiction\": %.6f\n", sc1[0].contradiction)
		strings.write_string(&sb_p, i + 1 < len(gs.probes) ? "    },\n" : "    }\n")
	}
	strings.write_string(&sb_p, "  ]")

	// 3. Throughput & latency benchmark (single-pair + B=16 batch + 100 warm B=8 zero-alloc!)
	bench_pairs := [16]bn.Nli_Pair{}
	for i in 0 ..< 16 {
		fx := gs.evals[i]
		bench_pairs[i] = bn.Nli_Pair{fx.premise, fx.hyp}
	}
	sc16: [16]bn.Nli_Scores
	tm1, tm16: bn.Nli_Timing
	// Warmup
	_ = bn.nli_score_pairs(eng, bench_pairs[:1], sc16[:1], nil, nil)
	_ = bn.nli_score_pairs(eng, bench_pairs[:], sc16[:], nil, nil)

	n_rep1 :: 20
	w1_sum, g1_sum: f64
	for _ in 0 ..< n_rep1 {
		_ = bn.nli_score_pairs(eng, bench_pairs[:1], sc16[:1], nil, &tm1)
		w1_sum += tm1.total_wall_ms
		g1_sum += tm1.total_gpu_ms
	}

	n_rep16 :: 20
	w16_sum, g16_sum, h2d16, emb16, trk16, hd16: f64
	tok16 := 0
	for _ in 0 ..< n_rep16 {
		_ = bn.nli_score_pairs(eng, bench_pairs[:], sc16[:], nil, &tm16)
		w16_sum += tm16.total_wall_ms
		g16_sum += tm16.total_gpu_ms
		h2d16 += tm16.h2d_ms
		emb16 += tm16.embed_norm_ms
		trk16 += tm16.trunk_gpu_ms
		hd16  += tm16.head_gpu_ms
		tok16 = tm16.tokens_processed
	}

	// 100 warm B=8 batches under Tracking_Allocator
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	prev := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	for _ in 0 ..< 100 {
		_ = bn.nli_score_pairs(eng, bench_pairs[:8], sc16[:8], nil, nil)
	}
	context.allocator = prev

	pmc: PROCESS_MEMORY_COUNTERS
	pmc.cb = size_of(pmc)
	_ = GetProcessMemoryInfo(win.GetCurrentProcess(), &pmc, pmc.cb)
	peak_ws_mib := f64(pmc.PeakWorkingSetSize) / (1024.0 * 1024.0)

	c_hex := string(eng.crystal.blake3_hex[:])
	// Deterministic receipt (NO timings -> byte-identical across runs!)
	sb := strings.builder_make(context.temp_allocator)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"bionic-nli.receipt.v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	strings.write_string(&sb, "  \"attempt\": \"bionic-nli-a001\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"review_kind\": \"ai_only\",\n")
	fmt.sbprintf(&sb, "  \"gpu\": %q,\n", bn.vk_caps_device_name(&ctx.caps))
	fmt.sbprintf(&sb, "  \"subgroup_size\": %d,\n", ctx.caps.subgroup_size)
	fmt.sbprintf(&sb, "  \"coop_matrix_16x16x16\": %v,\n", ctx.caps.coop_matrix_16x16x16)
	fmt.sbprintf(&sb, "  \"coop_matrix2_enabled\": %v,\n", ctx.caps.coop_matrix2_enabled)
	fmt.sbprintf(&sb, "  \"force_simt\": %v,\n", force_simt)
	fmt.sbprintf(&sb, "  \"validation_errors\": %d,\n", bn.vk_validation_errors())
	fmt.sbprintf(&sb, "  \"selected_arm\": %q,\n", arm_name)
	fmt.sbprintf(&sb, "  \"crystal_path\": %q,\n", crystal_path)
	fmt.sbprintf(&sb, "  \"crystal_blake3\": %q,\n", c_hex)
	fmt.sbprintf(&sb, "  \"bookend_q8_mask\": \"0x%x\",\n", eng.crystal.hdr.bookend_q8_mask)
	fmt.sbprintf(&sb, "  \"global_layer_mask\": \"0x%x\",\n", eng.crystal.hdr.global_layer_mask)
	fmt.sbprintf(&sb, "  \"vram_weights_bytes\": %d,\n", eng.vram_weights)
	fmt.sbprintf(&sb, "  \"vram_weights_mib\": %.3f,\n", f64(eng.vram_weights) / 1048576.0)
	fmt.sbprintf(&sb, "  \"host_vocab_q8_bytes\": %d,\n", len(eng.crystal.vocab_q8_i8) + len(eng.crystal.vocab_q8_sc) * 2)
	strings.write_string(&sb, "  \"golden_eval_vs_fp32\": ")
	strings.write_string(&sb, "{\n")
	fmt.sbprintf(&sb, "    \"count\": %d,\n", len(gs.evals))
	fmt.sbprintf(&sb, "    \"agree_count\": %d,\n", agree)
	fmt.sbprintf(&sb, "    \"agreement_pct\": %.4f,\n", f64(agree) * 100.0 / f64(max(len(gs.evals), 1)))
	fmt.sbprintf(&sb, "    \"mean_kl\": %.6f,\n", mean_kl)
	fmt.sbprintf(&sb, "    \"max_prob_delta\": %.6f\n", max_dp)
	strings.write_string(&sb, "  },\n")
	fmt.sbprintf(&sb, "  \"qs25_qs28_probes\": %s,\n", strings.to_string(sb_p))
	strings.write_string(&sb, "  \"warm_100x8_allocs\": ")
	strings.write_string(&sb, "{\n")
	fmt.sbprintf(&sb, "    \"allocs\": %d,\n", track.total_allocation_count)
	fmt.sbprintf(&sb, "    \"leaks\": %d,\n", len(track.allocation_map))
	fmt.sbprintf(&sb, "    \"bad_frees\": %d\n", len(track.bad_free_array))
	strings.write_string(&sb, "  }\n}\n")

	if !write_bytes(fmt.tprintf("%s\\BIONIC-NLI-A001-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb)) {
		fmt.eprintln("receipt write failed"); os.exit(1)
	}

	w16_avg := w16_sum / f64(n_rep16)
	tsb := strings.builder_make(context.temp_allocator)
	strings.write_string(&tsb, "{\n")
	strings.write_string(&tsb, "  \"schema\": \"bionic-nli.timing-sidecar.v1\",\n")
	fmt.sbprintf(&tsb, "  \"gpu\": %q,\n", bn.vk_caps_device_name(&ctx.caps))
	fmt.sbprintf(&tsb, "  \"selected_arm\": %q,\n", arm_name)
	fmt.sbprintf(&tsb, "  \"coopmat1_used\": %v,\n", !force_simt && ctx.caps.coop_matrix_16x16x16 && ctx.caps.subgroup_size == 32)
	fmt.sbprintf(&tsb, "  \"load_ms\": %.3f,\n", load_ms)
	fmt.sbprintf(&tsb, "  \"vram_weights_mib\": %.3f,\n", f64(eng.vram_weights) / 1048576.0)
	fmt.sbprintf(&tsb, "  \"peak_working_set_mib\": %.3f,\n", peak_ws_mib)
	fmt.sbprintf(&tsb, "  \"single_pair_wall_ms\": %.4f,\n", w1_sum / f64(n_rep1))
	fmt.sbprintf(&tsb, "  \"single_pair_gpu_ms\": %.4f,\n", g1_sum / f64(n_rep1))
	fmt.sbprintf(&tsb, "  \"batch16_tokens\": %d,\n", tok16)
	fmt.sbprintf(&tsb, "  \"batch16_wall_ms\": %.4f,\n", w16_avg)
	fmt.sbprintf(&tsb, "  \"batch16_gpu_ms\": %.4f,\n", g16_sum / f64(n_rep16))
	fmt.sbprintf(&tsb, "  \"batch16_h2d_gather_ms\": %.4f,\n", h2d16 / f64(n_rep16))
	fmt.sbprintf(&tsb, "  \"batch16_embed_norm_gpu_ms\": %.4f,\n", emb16 / f64(n_rep16))
	fmt.sbprintf(&tsb, "  \"batch16_trunk_gpu_ms\": %.4f,\n", trk16 / f64(n_rep16))
	fmt.sbprintf(&tsb, "  \"batch16_head_gpu_ms\": %.4f,\n", hd16 / f64(n_rep16))
	fmt.sbprintf(&tsb, "  \"batch16_pairs_per_sec\": %.2f,\n", w16_avg > 0 ? 16000.0 / w16_avg : 0)
	fmt.sbprintf(&tsb, "  \"batch16_tok_per_sec\": %.2f\n", w16_avg > 0 ? f64(tok16) * 1000.0 / w16_avg : 0)
	strings.write_string(&tsb, "}\n")
	_ = write_bytes(fmt.tprintf("%s\\TIMING-SIDECAR-A001.json", out_dir), transmute([]u8)strings.to_string(tsb))

	fmt.printf("bionic-nli-a001 OK | arm=%s vram=%.2fMiB load=%.1fms peakWS=%.1fMiB | golden=%d/%d (%.2f%%) kl=%.6f dp=%.6f | b1=%.2fms b16=%.2fms (%.1f pairs/s, %.0f tok/s) | allocs=%d val_errs=%d\n",
		arm_name, f64(eng.vram_weights) / 1048576.0, load_ms, peak_ws_mib,
		agree, len(gs.evals), f64(agree) * 100.0 / f64(len(gs.evals)), mean_kl, max_dp,
		w1_sum / f64(n_rep1), w16_avg, 16000.0 / w16_avg, f64(tok16) * 1000.0 / w16_avg,
		track.total_allocation_count, bn.vk_validation_errors())
}
