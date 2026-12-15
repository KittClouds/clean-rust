use std::path::Path;

use memorphosis_engine::{BonsaiEngine, EngineConfig};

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
