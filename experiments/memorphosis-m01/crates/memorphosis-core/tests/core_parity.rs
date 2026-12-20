use std::path::Path;

use memorphosis_core::{
    GgmlType, GgufFile, apply_hadamard_signs_1024, apply_inverse_hadamard_signs_1024,
    dequantize_ptq1_0_row, fwht_1024_normalized, repack_ptq1_0_warp_coalesced,
};

const MODEL_PATH: &str =
    r"D:\models\bonsai-2.5-heretic\Ternary-Bonsai-2.5-27B-Uncensored-Heretic-PTQ1_0-mtp.gguf";

#[test]
fn fwht_1024_involutive_and_exact() {
    let mut x: Vec<f32> = (0..1024).map(|i| ((i as f32) * 0.173).sin() * 1.5).collect();
    let orig = x.clone();
    fwht_1024_normalized(&mut x).unwrap();
    // Normalized Sylvester WHT is symmetric & orthonormal: H * H = I
    fwht_1024_normalized(&mut x).unwrap();
    for (a, b) in orig.iter().zip(x.iter()) {
        assert!((a - b).abs() < 1e-4, "FWHT not involutive: {a} vs {b}");
    }
}

#[test]
fn ptq1_0_and_hadamard_match_prism_eval_callback() {
    let path = Path::new(MODEL_PATH);
    if !path.exists() {
        eprintln!("skipping live GGUF parity check (model missing)");
        return;
    }
    let gguf = GgufFile::open(path).expect("open gguf");
    assert_eq!(gguf.tensors.len(), 866);
    assert_eq!(gguf.hadamard.block_size, 1024);
    assert_eq!(gguf.hadamard.weight_names.len(), 401);

    // Reference prompt tokens from llama-tokenize ("The quick brown fox jumps over"):
    // [760, 3841, 13477, 37550, 33075, 888]
    // Verify node_0 (raw PTQ1_0 rows sum = -4.180771), node_3 (FWHT = -1.667480), model.input_embed (signs*FWHT = +2.217886)!
    let tok_info = gguf.tensor("token_embd.weight").unwrap();
    assert_eq!(tok_info.ggml_type, GgmlType::Ptq1_0);
    let raw_emb = gguf.tensor_bytes(tok_info);
    let row_bytes = (5120 / 128) * 28;
    let tokens = [760usize, 3841, 13477, 37550, 33075, 888];
    let signs = gguf.hadamard.sign_values_by_width.get(&5120).expect("5120 signs");

    let mut sum_node0 = 0.0f64;
    let mut sum_node3 = 0.0f64;
    let mut sum_embed = 0.0f64;
    let mut token0_raw = vec![0.0f32; 5120];
    let mut token0_embed = vec![0.0f32; 5120];

    for (idx, &tid) in tokens.iter().enumerate() {
        let mut row = vec![0.0f32; 5120];
        dequantize_ptq1_0_row(&raw_emb[tid * row_bytes..(tid + 1) * row_bytes], &mut row).unwrap();
        sum_node0 += row.iter().map(|&v| v as f64).sum::<f64>();
        if idx == 0 {
            token0_raw.copy_from_slice(&row);
        }
        fwht_1024_normalized(&mut row).unwrap();
        sum_node3 += row.iter().map(|&v| v as f64).sum::<f64>();

        for (v, &s) in row.iter_mut().zip(signs.iter()) {
            *v *= s as f32;
        }
        sum_embed += row.iter().map(|&v| v as f64).sum::<f64>();
        if idx == 0 {
            token0_embed.copy_from_slice(&row);
        }
    }

    assert!((sum_node0 - (-4.180771)).abs() < 1e-3, "node_0 sum mismatch: {sum_node0}");
    assert!((sum_node3 - (-1.667480)).abs() < 1e-3, "node_3 sum mismatch: {sum_node3}");
    assert!((sum_embed - 2.217886).abs() < 1e-3, "model.input_embed sum mismatch: {sum_embed}");

    // Also verify first 3 values of token 0 raw & embed against ref_eval_callback.txt!
    assert!((token0_raw[0] - (-0.0128)).abs() < 2e-4);
    assert!(token0_raw[1].abs() < 1e-6);
    assert!((token0_raw[2] - (-0.0128)).abs() < 2e-4);
    assert!((token0_embed[0] - 0.0194).abs() < 2e-4);
    assert!((token0_embed[1] - 0.0011).abs() < 2e-4);
    assert!((token0_embed[2] - 0.0023).abs() < 2e-4);

    // Check inverse + forward helper + coalesced bit-sliced PTQ1_0 parity
    let mut roundtrip = token0_raw.clone();
    apply_inverse_hadamard_signs_1024(&mut roundtrip, signs).unwrap();
    for (a, b) in roundtrip.iter().zip(token0_embed.iter()) {
        assert!((a - b).abs() < 1e-5);
    }
    let mut act = vec![0.1f32; 5120];
    apply_hadamard_signs_1024(&mut act, signs).unwrap();

    // Repack 4 rows of blk.0.attn_gate.weight and confirm bit-exact decode!
    let gate_bytes = gguf.tensor_bytes_by_name("blk.0.attn_gate.weight").unwrap();
    let (pos, neg, scales) = repack_ptq1_0_warp_coalesced(gate_bytes, 4, 5120).unwrap();
    let nb = 5120 / 128;
    for r in 0..4 {
        let mut ref_row = vec![0.0f32; 5120];
        dequantize_ptq1_0_row(&gate_bytes[r * row_bytes..(r + 1) * row_bytes], &mut ref_row).unwrap();
        for b in 0..nb {
            let d = half::f16::from_bits(scales[r * nb + b]).to_f32();
            for e in 0..128 {
                let w_p = (pos[(r * nb + b) * 4 + (e >> 5)] >> (e & 31)) & 1;
                let w_n = (neg[(r * nb + b) * 4 + (e >> 5)] >> (e & 31)) & 1;
                let val = ((w_p as i32) - (w_n as i32)) as f32 * d;
                assert!((val - ref_row[b * 128 + e]).abs() < 1e-6);
            }
        }
    }
}
