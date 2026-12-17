pub mod codebook;
pub mod quantize;
pub mod rotation;

pub use codebook::{CodebookKind, ScalarCodebook};
pub use quantize::{
    distribution_stats, group_packed_bytes, pack_group_codes, quantize_linear_matrix,
    MatrixQuantStats, QuantConfig, QuantizedLinear, ScaleOptMode,
};
pub use rotation::{
    SignedBlockHadamard, SplitMix64, ALT_ROTATION_SEED_1, ALT_ROTATION_SEED_2,
    DEFAULT_ROTATION_SEED,
};

#[cfg(test)]
mod tests {
    use super::*;
    use crystallis_core::F32LinearWeight;

    #[test]
    fn rotation_exact_fp64_orthogonality_and_projection_parity() {
        for &dim in &[64usize, 128, 256, 768, 3072] {
            let blk = dim.min(256);
            let rot = SignedBlockHadamard::new(dim, blk, DEFAULT_ROTATION_SEED);
            let w: Vec<f64> = (0..dim).map(|i| ((i * 31 % 97) as f64 - 48.0) * 0.05).collect();
            let x: Vec<f64> = (0..dim).map(|i| ((i * 17 % 89) as f64 - 44.0) * 0.03).collect();
            let exact_dot: f64 = w.iter().zip(&x).map(|(a, b)| a * b).sum();

            let mut w_rot = w.clone();
            let mut x_rot = x.clone();
            rot.forward_f64(&mut w_rot);
            rot.forward_f64(&mut x_rot);
            let rot_dot: f64 = w_rot.iter().zip(&x_rot).map(|(a, b)| a * b).sum();
            let rel_err = (rot_dot - exact_dot).abs() / exact_dot.abs().max(1e-12);
            assert!(rel_err < 1e-13, "dim={dim} rel_err={rel_err}");

            // Also verify forward then inverse recovers original to < 1e-14
            rot.inverse_f64(&mut w_rot);
            let inv_err = w_rot
                .iter()
                .zip(&w)
                .map(|(a, b)| (a - b).abs())
                .fold(0.0f64, f64::max);
            assert!(inv_err < 1e-13, "inv_err={inv_err}");
        }
    }

    #[test]
    fn avx2_forward_256_matches_scalar_fp64() {
        let rot = SignedBlockHadamard::new(768, 256, DEFAULT_ROTATION_SEED);
        let src: Vec<f32> = (0..768).map(|i| ((i * 41 % 113) as f32 - 56.0) * 0.07).collect();
        let mut f64_vec: Vec<f64> = src.iter().map(|&v| v as f64).collect();
        rot.forward_f64(&mut f64_vec);

        let mut f32_vec = src;
        rot.forward_f32(&mut f32_vec);
        let max_diff = f32_vec
            .iter()
            .zip(&f64_vec)
            .map(|(&a, &b)| (a as f64 - b).abs())
            .fold(0.0f64, f64::max);
        assert!(max_diff < 2e-5, "avx2 vs fp64 max_diff={max_diff}");
    }

    #[test]
    fn gaussian_lloyd_max_2bit_matches_theoretical_constants() {
        let cb2 = ScalarCodebook::gaussian_lloyd_max(2);
        let expected = [-1.51042, -0.45278, 0.45278, 1.51042];
        for (a, b) in cb2.centroids_f64.iter().zip(expected) {
            assert!((a - b).abs() < 2e-4, "cb2={:?}", cb2.centroids_f64);
        }
        assert!((cb2.theoretical_mse - 0.11748).abs() < 5e-4, "mse={}", cb2.theoretical_mse);
        let cb3 = ScalarCodebook::gaussian_lloyd_max(3);
        assert!((cb3.theoretical_mse - 0.03455).abs() < 5e-4, "mse3={}", cb3.theoretical_mse);
        let cb4 = ScalarCodebook::gaussian_lloyd_max(4);
        assert!((cb4.theoretical_mse - 0.00950).abs() < 3e-4, "mse4={}", cb4.theoretical_mse);
    }

    #[test]
    fn symmetric_2bit_bitplane_algebra_identity() {
        let w_data: Vec<f32> = (0..256 * 256)
            .map(|i| ((i * 53 % 127) as f32 - 63.0) * 0.02)
            .collect();
        let w = F32LinearWeight {
            out_dim: 256,
            in_dim: 256,
            data: w_data,
        };
        let rot = SignedBlockHadamard::new(256, 256, DEFAULT_ROTATION_SEED);
        let cfg = QuantConfig {
            bits: 2,
            group_size: 256,
            rotate: true,
            codebook_kind: CodebookKind::GaussianLloydMax,
            scale_mode: ScaleOptMode::AlternatingMse,
            opt_iters: 8,
            qjl_residual: false,
            round_scale_to_f16: true,
            seed: DEFAULT_ROTATION_SEED,
        };
        let q = quantize_linear_matrix(&w, &cfg, Some(&rot), ScalarCodebook::gaussian_lloyd_max(2), None, None);
        let (sign_neg, mag, a, b_minus_a) = q.extract_2bit_bitplanes();
        let x: Vec<f32> = (0..256).map(|i| ((i * 19 % 71) as f32 - 35.0) * 0.04).collect();
        let mut decoded_row = vec![0.0f32; 256];
        for row in 0..8 {
            q.decode_row_into(row, &mut decoded_row);
            let dot_lut: f32 = decoded_row.iter().zip(&x).map(|(wi, xi)| wi * xi).sum();
            let scale = half::f16::from_bits(q.scales_f16[row]).to_f32();
            let mut s0 = 0.0f32;
            let mut s1 = 0.0f32;
            let w_off = row * 4;
            for widx in 0..4 {
                let sw = sign_neg[w_off + widx];
                let mw = mag[w_off + widx];
                for bit in 0..64 {
                    let s = if ((sw >> bit) & 1) == 1 { -1.0f32 } else { 1.0f32 };
                    let xi = x[widx * 64 + bit];
                    s0 += s * xi;
                    if ((mw >> bit) & 1) == 1 {
                        s1 += s * xi;
                    }
                }
            }
            let dot_plane = scale * (a * s0 + b_minus_a * s1);
            assert!((dot_lut - dot_plane).abs() < 1e-4, "lut={dot_lut} plane={dot_plane}");
        }
    }

    #[test]
    fn handles_zero_and_nonfinite_weight_groups_cleanly() {
        let mut w_data = vec![0.0f32; 4 * 256];
        w_data[512] = f32::NAN;
        w_data[513] = f32::INFINITY;
        let w = F32LinearWeight { out_dim: 4, in_dim: 256, data: w_data };
        let cfg = QuantConfig {
            bits: 4,
            group_size: 256,
            rotate: false,
            codebook_kind: CodebookKind::GaussianLloydMax,
            scale_mode: ScaleOptMode::AlternatingMse,
            opt_iters: 4,
            qjl_residual: true,
            round_scale_to_f16: true,
            seed: DEFAULT_ROTATION_SEED,
        };
        let q = quantize_linear_matrix(&w, &cfg, None, ScalarCodebook::gaussian_lloyd_max(4), None, None);
        assert_eq!(q.stats.zero_groups, 4);
        assert_eq!(q.stats.nonfinite_inputs, 2);
        for &s in &q.scales_f16 {
            assert_eq!(half::f16::from_bits(s).to_f32(), 0.0);
        }
    }
}
