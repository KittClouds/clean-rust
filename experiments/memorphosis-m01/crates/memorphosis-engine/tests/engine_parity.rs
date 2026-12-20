use std::path::Path;

use memorphosis_engine::{AttentionBackend, BonsaiEngine, EngineConfig};

fn tensor_metrics(a: &[f32], b: &[f32]) -> (f64, f64, f64) {
    assert_eq!(a.len(), b.len());
    let mut max_abs = 0.0f64;
    let mut diff_sq = 0.0f64;
    let mut norm_a_sq = 0.0f64;
    let mut norm_b_sq = 0.0f64;
    let mut dot = 0.0f64;
    for (&x, &y) in a.iter().zip(b.iter()) {
        let xd = x as f64;
        let yd = y as f64;
        let d = (xd - yd).abs();
        if d > max_abs {
            max_abs = d;
        }
        diff_sq += (xd - yd) * (xd - yd);
        norm_a_sq += xd * xd;
        norm_b_sq += yd * yd;
        dot += xd * yd;
    }
    let l2_rel = diff_sq.sqrt() / norm_a_sq.sqrt().max(1e-12);
    let cos = dot / (norm_a_sq.sqrt() * norm_b_sq.sqrt()).max(1e-12);
    (max_abs, l2_rel, cos)
}

const MODEL_PATH: &str =
    r"D:\models\bonsai-2.5-heretic\Ternary-Bonsai-2.5-27B-Uncensored-Heretic-PTQ1_0-mtp.gguf";

#[test]
fn full_model_64_layer_and_rollback_parity() {
    let model = Path::new(MODEL_PATH);
    if !model.exists() {
        println!("Skipping full model test: {MODEL_PATH} missing");
        return;
    }

    let mut engine = BonsaiEngine::load(
        model,
        EngineConfig {
            max_gpu_kv_cells: 1024,
            enable_mtp: true,
            enable_gpu_stage: true,
            cpu_prefix_format: None,
            attention_backend: AttentionBackend::MonoidEmpiricalA5,
        },
    )
    .expect("load 27B Bonsai engine");
    println!(
        "Loaded 27B engine in {:.1} ms | weights VRAM {:.2} GiB | state VRAM {:.2} MiB | free VRAM {:.2} GiB",
        engine.load_ms,
        engine.weights.vram_weights_bytes as f64 / (1024.0 * 1024.0 * 1024.0),
        engine.state.total_state_vram_bytes as f64 / (1024.0 * 1024.0),
        engine.vram_free_after_load_bytes as f64 / (1024.0 * 1024.0 * 1024.0),
    );

    // 1. Verify BPE tokenization of pinned prompt
    let prompt = "The quick brown fox jumps over";
    let ids = engine.tokenizer.encode(prompt);
    assert_eq!(ids, vec![760, 3841, 13477, 37550, 33075, 888], "BPE encoding mismatch: {ids:?}");

    // 2. Prefill & verify checkpoints against pinned llama-eval-callback trace
    let (top1, trace_opt) = engine.prefill_and_trace(&ids, true).expect("prefill_and_trace");
    let tr = trace_opt.unwrap();
    println!("Trace checkpoints: {tr:#?}");
    println!("Top1 next token: {top1} ({:?})", engine.tokenizer.decode_token(top1));

    let checks: &[(&str, f64, f64, f64)] = &[
        ("node_0_emb_sum", tr.node_0_emb_sum, -4.180771, 0.05),
        ("input_embed_sum", tr.input_embed_sum, 2.217886, 0.05),
        ("attn_norm_0_sum", tr.attn_norm_0_sum, 172.187149, 0.2),
        ("qkv_0_sum", tr.qkv_0_sum, -613.255249, 1.0),
        ("conv_silu_0_sum", tr.conv_silu_0_sum, 3914.429199, 2.0),
        ("new_state_0_sum", tr.new_state_0_sum, 1240.883545, 2.0),
        ("gdn_out_0_sum", tr.gdn_out_0_sum, 15.266025, 0.2),
        ("l_out_0_sum", tr.l_out_0_sum, 68.601654, 0.5),
        ("attn_norm_3_sum", tr.attn_norm_3_sum, 397.276459, 0.5),
        ("qcur_full_3_sum", tr.qcur_full_3_sum, -162370.328125, 50.0),
        ("kcur_3_sum", tr.kcur_3_sum, 28.196856, 0.5),
        ("attn_out_3_sum", tr.attn_out_3_sum, 50.097366, 0.5),
        ("l_out_3_sum", tr.l_out_3_sum, 135.007629, 1.0),
        ("l_out_63_sum", tr.l_out_63_sum, 353.426483, 5.0),
        ("result_norm_sum", tr.result_norm_sum, 26.877258, 2.0),
        ("result_output_sum", tr.result_output_sum, -924364.562500, 1500.0),
    ];
    for &(name, got, expected, tol) in checks {
        let diff = (got - expected).abs();
        println!("CHECK {name:<22}: got={got:>14.6} expected={expected:>14.6} diff={diff:.6}");
        assert!(diff <= tol, "PARITY FAILURE on {name}: got {got}, expected {expected}, diff {diff} > tol {tol}");
    }

    // 3. Eager AR vs CUDA Graph AR token parity across 6 tokens
    let mut eager_seq = vec![top1];
    let mut tok = top1;
    for _ in 0..5 {
        tok = engine.forward_token(tok, false, None).unwrap();
        eager_seq.push(tok);
    }
    println!("Eager AR 6 tokens: {eager_seq:?} => {:?}", engine.tokenizer.decode(&eager_seq));

    engine.prefill_and_trace(&ids, false).unwrap();
    let mut graph_seq = vec![top1];
    let mut gtok = top1;
    for _ in 0..5 {
        gtok = engine.step_decode_graph(gtok).unwrap();
        graph_seq.push(gtok);
    }
    assert_eq!(eager_seq, graph_seq, "CUDA Graph decode diverged from eager forward!");

    // 4. Transactional speculative rollback parity under forced full rejection (drafts=[1, 2, 3])
    engine.prefill_and_trace(&ids, false).unwrap();
    let v = engine
        .speculative_verify_eager_with_rollback(top1, &[1, 2, 3])
        .unwrap();
    assert_eq!(v.accepted_drafts, 0);
    assert!(v.used_rollback);
    assert_eq!(v.committed_tokens, vec![eager_seq[1]]);
    let mut after_rb = vec![top1, eager_seq[1]];
    let mut rtok = eager_seq[1];
    for _ in 0..4 {
        rtok = engine.step_decode_graph(rtok).unwrap();
        after_rb.push(rtok);
    }
    assert_eq!(after_rb, eager_seq, "Transactional rollback corrupted DeltaNet/Conv/KV state!");

    // 5. Partial-accept (accepted = 1) rollback check: [eager_seq[1], 9999]
    engine.prefill_and_trace(&ids, false).unwrap();
    let v_part = engine
        .speculative_verify_eager_with_rollback(top1, &[eager_seq[1], 9999])
        .unwrap();
    assert_eq!(v_part.accepted_drafts, 1);
    assert!(v_part.used_rollback);
    assert_eq!(v_part.committed_tokens, vec![eager_seq[1], eager_seq[2]]);
    let next3 = engine.step_decode_graph(eager_seq[2]).unwrap();
    assert_eq!(next3, eager_seq[3], "Partial-accept rollback corrupted state!");

    // 6. Session suspend/restore parity (export_host_snapshot -> reset -> import_host_snapshot)
    engine.prefill_and_trace(&ids, false).unwrap();
    let snap = engine.state.export_host_snapshot(&engine.ctx.stream).unwrap();
    engine.reset_session().unwrap();
    engine.state.import_host_snapshot(&snap, &engine.ctx.stream).unwrap();
    let mut restored_seq = vec![top1];
    let mut s_tok = top1;
    for _ in 0..5 {
        s_tok = engine.step_decode_graph(s_tok).unwrap();
        restored_seq.push(s_tok);
    }
    assert_eq!(restored_seq, eager_seq, "Host session snapshot restore diverged!");

    // 7. MTP draft sanity check
    engine.prefill_and_trace(&ids, false).unwrap();
    let draft = engine.mtp_draft_next_token(top1, engine.state.pos).unwrap();
    println!(
        "MTP draft after {top1} ({:?}) => {draft} ({:?}) | AR ground truth={}",
        engine.tokenizer.decode_token(top1),
        engine.tokenizer.decode_token(draft),
        eager_seq[1]
    );

    // 8. Hybrid GPU-suffix + CPU-L3-prefix attention LSE merge parity!
    drop(engine);
    let mut h_engine = BonsaiEngine::load(
        model,
        EngineConfig {
            max_gpu_kv_cells: 1024,
            enable_mtp: false,
            enable_gpu_stage: false,
            cpu_prefix_format: Some(memorphosis_cpu::CpuKvFormat::Fp16),
            attention_backend: AttentionBackend::MonoidEmpiricalA5,
        },
    )
    .expect("load hybrid engine");
    let (h_top1, _) = h_engine.prefill_and_trace(&ids, false).unwrap();
    assert_eq!(h_top1, top1);
    h_engine.offload_prefix_to_cpu(4).unwrap();
    let mut hyb_seq = vec![h_top1];
    let mut htok = h_top1;
    for _ in 0..5 {
        htok = h_engine.step_decode_hybrid_cpu_prefix(htok).unwrap();
        hyb_seq.push(htok);
    }
    assert_eq!(hyb_seq, eager_seq, "Hybrid CPU-prefix + GPU-suffix attention diverged!");
    drop(h_engine);
}

#[test]
fn m01_monoid_full_tensor_and_long_context_parity() {
    let model = Path::new(MODEL_PATH);
    if !model.exists() {
        println!("Skipping M01 full tensor parity test: {MODEL_PATH} missing");
        return;
    }

    let mut engine = BonsaiEngine::load(
        model,
        EngineConfig {
            max_gpu_kv_cells: 2560,
            enable_mtp: false,
            enable_gpu_stage: true,
            cpu_prefix_format: None,
            attention_backend: AttentionBackend::M00BaselineA0,
        },
    )
    .expect("load 27B engine");

    let prompts: &[(&str, &str)] = &[
        ("prose", "The quick brown fox jumps over"),
        ("json", r#"{"campaign":"memorphosis-m01","organ":"monoid_attention","tiles":[64,128],"#),
        ("rust", "fn monoid_merge(a: f32, b: f32) -> f32 { let m = a.max(b); (a - m).exp() }"),
    ];

    for &(label, prompt) in prompts {
        let ids = engine.tokenizer.encode(prompt);
        engine.set_attention_backend(AttentionBackend::M00BaselineA0);
        let a0 = engine.prefill_and_capture_tensors(&ids).unwrap();

        engine.set_attention_backend(AttentionBackend::MonoidEmpiricalA5);
        let a5 = engine.prefill_and_capture_tensors(&ids).unwrap();

        assert_eq!(a0.top1_token, a5.top1_token, "top1 mismatch on prompt {label}");
        let (max_attn, l2_attn, cos_attn) = tensor_metrics(&a0.attn_out_raw_blk3, &a5.attn_out_raw_blk3);
        let (max_l3, _l2_l3, cos_l3) = tensor_metrics(&a0.l_out_blk3, &a5.l_out_blk3);
        let (max_l63, l2_l63, cos_l63) = tensor_metrics(&a0.l_out_63, &a5.l_out_63);
        let (max_log, l2_log, cos_log) = tensor_metrics(&a0.logits, &a5.logits);
        println!(
            "PARITY [{label:<5}] len={:<2} top1={} | blk3_attn(max={:.3e}, l2={:.3e}, cos={:.8}) | blk3_out(max={:.3e}, cos={:.8}) | l63(max={:.3e}, l2={:.3e}, cos={:.8}) | logits(max={:.3e}, l2={:.3e}, cos={:.8})",
            ids.len(),
            a5.top1_token,
            max_attn,
            l2_attn,
            cos_attn,
            max_l3,
            cos_l3,
            max_l63,
            l2_l63,
            cos_l63,
            max_log,
            l2_log,
            cos_log
        );
        assert!(max_attn < 5e-5, "blk3 attn max diff too large on {label}: {max_attn}");
        assert!(l2_attn < 5e-5, "blk3 attn l2 rel too large on {label}: {l2_attn}");
        assert!(cos_attn > 0.999999, "blk3 attn cos too low on {label}: {cos_attn}");
        assert!(cos_l63 > 0.99999, "l63 cos too low on {label}: {cos_l63}");
        assert!(cos_log > 0.99999, "logits cos too low on {label}: {cos_log}");
    }

    // Long-context (`L >= 2048`) bucket transition + graph vs eager + A0 vs A5 tensor parity!
    engine.set_attention_backend(AttentionBackend::MonoidEmpiricalA5);
    engine.reset_session().unwrap();
    let mut tok = 760u32;
    let target_len = 2050usize;
    let mut seq = Vec::with_capacity(target_len);
    for step in 0..target_len {
        let in_tok = 760 + ((step % 113) as u32);
        tok = if step == 0 {
            engine.forward_token(in_tok, false, None).unwrap()
        } else {
            engine.step_decode_graph(in_tok).unwrap()
        };
        if step == 254 || step == 255 || step == 256 || step == 511 || step == 512 || step == 1023 || step == 1024 {
            println!("  bucket boundary step={} cached_buckets={:?}", step + 1, engine.cached_monoid_buckets());
        }
        seq.push(in_tok);
    }
    assert_eq!(engine.cached_monoid_buckets(), vec![256, 512, 1024, 2048, 4096]);

    let snap_2050 = engine.state.export_host_snapshot(&engine.ctx.stream).unwrap();
    // Next token A5 Graph vs A5 Eager vs A0 Eager at L=2050
    let g_next = engine.step_decode_graph(tok).unwrap();
    engine.state.import_host_snapshot(&snap_2050, &engine.ctx.stream).unwrap();
    let cap_a5 = engine.capture_next_step_tensors(tok).unwrap();
    assert_eq!(g_next, cap_a5.top1_token, "A5 Graph vs A5 Eager diverged at L=2050!");

    engine.state.import_host_snapshot(&snap_2050, &engine.ctx.stream).unwrap();
    engine.set_attention_backend(AttentionBackend::M00BaselineA0);
    let g_a0 = engine.step_decode_graph(tok).unwrap();
    engine.state.import_host_snapshot(&snap_2050, &engine.ctx.stream).unwrap();
    let cap_a0 = engine.capture_next_step_tensors(tok).unwrap();
    assert_eq!(g_a0, cap_a0.top1_token, "A0 fallback graph vs A0 eager diverged at L=2050!");
    assert_eq!(cap_a0.top1_token, cap_a5.top1_token, "A0 vs A5 top1 diverged at L=2050!");

    let (max_attn_l, l2_attn_l, cos_attn_l) = tensor_metrics(&cap_a0.attn_out_raw_blk3, &cap_a5.attn_out_raw_blk3);
    let (max_l3_l, l2_l3_l, cos_l3_l) = tensor_metrics(&cap_a0.l_out_blk3, &cap_a5.l_out_blk3);
    let (max_l63_l, l2_l63_l, cos_l63_l) = tensor_metrics(&cap_a0.l_out_63, &cap_a5.l_out_63);
    let (max_log_l, l2_log_l, cos_log_l) = tensor_metrics(&cap_a0.logits, &cap_a5.logits);
    println!(
        "PARITY [L=2051] top1={} | blk3_attn(max={:.3e}, l2={:.3e}, cos={:.8}) | blk3_out(max={:.3e}, l2={:.3e}, cos={:.8}) | l63(max={:.3e}, l2={:.3e}, cos={:.8}) | logits(max={:.3e}, l2={:.3e}, cos={:.8})",
        cap_a5.top1_token,
        max_attn_l,
        l2_attn_l,
        cos_attn_l,
        max_l3_l,
        l2_l3_l,
        cos_l3_l,
        max_l63_l,
        l2_l63_l,
        cos_l63_l,
        max_log_l,
        l2_log_l,
        cos_log_l
    );
    assert!(max_attn_l < 1e-4, "L=2051 blk3 attn max diff too large: {max_attn_l}");
    assert!(l2_attn_l < 1e-4, "L=2051 blk3 attn l2 rel too large: {l2_attn_l}");
    assert!(cos_attn_l > 0.999999, "L=2051 blk3 attn cos too low: {cos_attn_l}");
    assert!(cos_l63_l > 0.9999, "L=2051 l63 cos too low: {cos_l63_l}");
    assert!(cos_log_l > 0.9999, "L=2051 logits cos too low: {cos_log_l}");
    let _ = seq;
}
