use anyhow::{Result, bail};
use half::f16;

pub const PTQ1_0_BLOCK_ELEMS: usize = 128;
pub const PTQ1_0_BLOCK_BYTES: usize = 28;
pub const Q4_0_BLOCK_ELEMS: usize = 32;
pub const Q4_0_BLOCK_BYTES: usize = 18;
pub const Q8_1_BLOCK_ELEMS: usize = 32;
pub const Q8_1_BLOCK_BYTES: usize = 36;

/// Exact PrismML `PTQ1_0` trit unpacking matching `ggml-quants.c::dequantize_row_ptq1_0`.
/// Layout per 28-byte block (`128` ternary values):
/// - `qs[0..24]`: 5 base-3 trits/byte across stages `{16, 8}` (`16*5 + 8*5 = 120` elements)
/// - `qh[0..2]`:  4 base-3 trits/byte (`4*2 = 8` elements)
/// - `d[0..2]`:   IEEE binary16 scale (`bytes 26..28`)
pub fn dequantize_ptq1_0_row(src: &[u8], dst: &mut [f32]) -> Result<()> {
    let k = dst.len();
    if !k.is_multiple_of(PTQ1_0_BLOCK_ELEMS) {
        bail!("PTQ1_0 row length {k} not divisible by {PTQ1_0_BLOCK_ELEMS}");
    }
    let nb = k / PTQ1_0_BLOCK_ELEMS;
    if src.len() < nb * PTQ1_0_BLOCK_BYTES {
        bail!("PTQ1_0 src len {} < {}", src.len(), nb * PTQ1_0_BLOCK_BYTES);
    }

    const POW3: [u8; 5] = [1, 3, 9, 27, 81];
    const STAGES: [usize; 2] = [16, 8];

    let mut out_idx = 0usize;
    for b in 0..nb {
        let blk = &src[b * PTQ1_0_BLOCK_BYTES..(b + 1) * PTQ1_0_BLOCK_BYTES];
        let qs = &blk[0..24];
        let qh = &blk[24..26];
        let d = f16::from_le_bytes([blk[26], blk[27]]).to_f32();

        let mut j = 0usize;
        for &c in &STAGES {
            while j + c <= qs.len() {
                for &p3 in &POW3 {
                    for m in 0..c {
                        let q = qs[j + m].wrapping_mul(p3);
                        let xi = ((q as u16) * 3) >> 8;
                        dst[out_idx] = ((xi as i32 - 1) as f32) * d;
                        out_idx += 1;
                    }
                }
                j += c;
            }
        }
        for &p3 in &POW3[..4] {
            for &b_h in qh {
                let q = b_h.wrapping_mul(p3);
                let xi = ((q as u16) * 3) >> 8;
                dst[out_idx] = ((xi as i32 - 1) as f32) * d;
                out_idx += 1;
            }
        }
    }
    Ok(())
}

/// Exact normalized `PTQ1_0` row dot product against `f32` activation slice (reference check).
pub fn dot_ptq1_0_f32_scalar(src_row: &[u8], act: &[f32]) -> Result<f32> {
    let k = act.len();
    if !k.is_multiple_of(PTQ1_0_BLOCK_ELEMS) {
        bail!("PTQ1_0 dot length {k} not multiple of {PTQ1_0_BLOCK_ELEMS}");
    }
    let nb = k / PTQ1_0_BLOCK_ELEMS;
    const POW3: [u8; 5] = [1, 3, 9, 27, 81];
    const STAGES: [usize; 2] = [16, 8];

    let mut acc = 0.0f32;
    let mut a_idx = 0usize;
    for b in 0..nb {
        let blk = &src_row[b * PTQ1_0_BLOCK_BYTES..(b + 1) * PTQ1_0_BLOCK_BYTES];
        let qs = &blk[0..24];
        let qh = &blk[24..26];
        let d = f16::from_le_bytes([blk[26], blk[27]]).to_f32();

        let mut blk_sum = 0.0f32;
        let mut j = 0usize;
        for &c in &STAGES {
            while j + c <= qs.len() {
                for &p3 in &POW3 {
                    for m in 0..c {
                        let q = qs[j + m].wrapping_mul(p3);
                        let xi = (((q as u16) * 3) >> 8) as i32 - 1;
                        if xi != 0 {
                            blk_sum += (xi as f32) * act[a_idx];
                        }
                        a_idx += 1;
                    }
                }
                j += c;
            }
        }
        for &p3 in &POW3[..4] {
            for &b_h in qh {
                let q = b_h.wrapping_mul(p3);
                let xi = (((q as u16) * 3) >> 8) as i32 - 1;
                if xi != 0 {
                    blk_sum += (xi as f32) * act[a_idx];
                }
                a_idx += 1;
            }
        }
        acc += blk_sum * d;
    }
    Ok(acc)
}

/// Representation-Native Coalesced Bit-Sliced Ternary Block (`M-H02` hypothesis candidate):
/// Instead of 28-byte non-power-of-two blocks requiring base-3 multiply shifts, repacks 128 trits
/// into sequential 128-bit positive mask (`u32[4]`), 128-bit negative mask (`u32[4]`), plus FP16 scale + pad (`u16 + u16` = `36 B`),
/// or separate SoA planes (`pos: u32[4]`, `neg: u32[4]`, `d: u16`) enabling aligned `uint4` coalesced SM 8.6 warp loads
/// and branchless bitwise/dp4a accumulation (`__popc` / `bit_dot`).
pub fn repack_ptq1_0_warp_coalesced(
    src_rows: &[u8],
    n_rows: usize,
    k_cols: usize,
) -> Result<(Vec<u32>, Vec<u32>, Vec<u16>)> {
    if !k_cols.is_multiple_of(PTQ1_0_BLOCK_ELEMS) {
        bail!("k_cols {k_cols} not divisible by 128");
    }
    let nb = k_cols / PTQ1_0_BLOCK_ELEMS;
    let total_blks = n_rows * nb;
    let mut pos_planes = vec![0u32; total_blks * 4];
    let mut neg_planes = vec![0u32; total_blks * 4];
    let mut scales = vec![0u16; total_blks];
    let mut tmp = vec![0.0f32; k_cols];

    const POW3: [u8; 5] = [1, 3, 9, 27, 81];
    const STAGES: [usize; 2] = [16, 8];

    let row_bytes = nb * PTQ1_0_BLOCK_BYTES;
    if src_rows.len() < n_rows * row_bytes {
        bail!("src_rows too short");
    }
    let _ = &mut tmp;

    for r in 0..n_rows {
        let row = &src_rows[r * row_bytes..(r + 1) * row_bytes];
        for b in 0..nb {
            let blk = &row[b * PTQ1_0_BLOCK_BYTES..(b + 1) * PTQ1_0_BLOCK_BYTES];
            let qs = &blk[0..24];
            let qh = &blk[24..26];
            let d_bits = u16::from_le_bytes([blk[26], blk[27]]);

            let mut p_words = [0u32; 4];
            let mut n_words = [0u32; 4];
            let mut elem = 0usize;
            let mut j = 0usize;
            for &c in &STAGES {
                while j + c <= qs.len() {
                    for &p3 in &POW3 {
                        for m in 0..c {
                            let q = qs[j + m].wrapping_mul(p3);
                            let xi = (((q as u16) * 3) >> 8) as i32 - 1;
                            if xi > 0 {
                                p_words[elem >> 5] |= 1u32 << (elem & 31);
                            } else if xi < 0 {
                                n_words[elem >> 5] |= 1u32 << (elem & 31);
                            }
                            elem += 1;
                        }
                    }
                    j += c;
                }
            }
            for &p3 in &POW3[..4] {
                for &b_h in qh {
                    let q = b_h.wrapping_mul(p3);
                    let xi = (((q as u16) * 3) >> 8) as i32 - 1;
                    if xi > 0 {
                        p_words[elem >> 5] |= 1u32 << (elem & 31);
                    } else if xi < 0 {
                        n_words[elem >> 5] |= 1u32 << (elem & 31);
                    }
                    elem += 1;
                }
            }
            let out_blk = r * nb + b;
            pos_planes[out_blk * 4..(out_blk + 1) * 4].copy_from_slice(&p_words);
            neg_planes[out_blk * 4..(out_blk + 1) * 4].copy_from_slice(&n_words);
            scales[out_blk] = d_bits;
        }
    }
    Ok((pos_planes, neg_planes, scales))
}

/// Normalized 1024-point Sylvester-Walsh-Hadamard transform (`H / sqrt(1024) = H / 32`), in-place per 1024 chunk.
/// Matches `prism.hadamard.1024` (`MUL_MAT(prism.hadamard.1024, x)`).
pub fn fwht_1024_normalized(vec_f32: &mut [f32]) -> Result<()> {
    if !vec_f32.len().is_multiple_of(1024) {
        bail!("FWHT-1024 len {} not divisible by 1024", vec_f32.len());
    }
    let scale = 1.0f32 / 32.0f32;
    for chunk in vec_f32.chunks_exact_mut(1024) {
        let mut h = 1usize;
        while h < 1024 {
            for start in (0..1024).step_by(h * 2) {
                for i in start..start + h {
                    let x = chunk[i];
                    let y = chunk[i + h];
                    chunk[i] = x + y;
                    chunk[i + h] = x - y;
                }
            }
            h <<= 1;
        }
        for v in chunk.iter_mut() {
            *v *= scale;
        }
    }
    Ok(())
}

/// Forward explicit-sign Hadamard transform: `x -> FWHT_1024(signs * x)`.
pub fn apply_hadamard_signs_1024(x: &mut [f32], signs: &[i32]) -> Result<()> {
    if x.len() != signs.len() {
        bail!("sign length mismatch: {} vs {}", x.len(), signs.len());
    }
    for (v, &s) in x.iter_mut().zip(signs.iter()) {
        *v *= s as f32;
    }
    fwht_1024_normalized(x)
}

/// Inverse explicit-sign Hadamard transform (`token_embd.weight`): `z -> signs * FWHT_1024(z)`.
pub fn apply_inverse_hadamard_signs_1024(z: &mut [f32], signs: &[i32]) -> Result<()> {
    if z.len() != signs.len() {
        bail!("sign length mismatch: {} vs {}", z.len(), signs.len());
    }
    fwht_1024_normalized(z)?;
    for (v, &s) in z.iter_mut().zip(signs.iter()) {
        *v *= s as f32;
    }
    Ok(())
}

/// Exact GDN value head permutation before `ssm_out` Hadamard fold (`perm_hd=128, perm_nk=16, perm_rep=3`).
/// Input layout `[hd, nk, rep]` (GGML `[128, 16, 3]`) -> `[hd, rep, nk]` (`[128, 3, 16]`).
pub fn apply_gdn_v_perm(src: &[f32], dst: &mut [f32], hd: usize, nk: usize, rep: usize) -> Result<()> {
    let total = hd * nk * rep;
    if src.len() != total || dst.len() != total {
        bail!("GDN perm shape mismatch: expected {total}");
    }
    for r in 0..rep {
        for k in 0..nk {
            let src_off = (k * rep + r) * hd;
            let dst_off = (r * nk + k) * hd;
            dst[dst_off..dst_off + hd].copy_from_slice(&src[src_off..src_off + hd]);
        }
    }
    Ok(())
}

pub fn dequantize_q4_0_row(src: &[u8], dst: &mut [f32]) -> Result<()> {
    let k = dst.len();
    if !k.is_multiple_of(Q4_0_BLOCK_ELEMS) {
        bail!("Q4_0 length {k} not multiple of 32");
    }
    let nb = k / Q4_0_BLOCK_ELEMS;
    if src.len() < nb * Q4_0_BLOCK_BYTES {
        bail!("Q4_0 src too short");
    }
    for b in 0..nb {
        let blk = &src[b * Q4_0_BLOCK_BYTES..(b + 1) * Q4_0_BLOCK_BYTES];
        let d = f16::from_le_bytes([blk[0], blk[1]]).to_f32();
        for j in 0..16 {
            let byte = blk[2 + j];
            dst[b * 32 + j] = (((byte & 0x0f) as i32) - 8) as f32 * d;
            dst[b * 32 + j + 16] = ((((byte >> 4) & 0x0f) as i32) - 8) as f32 * d;
        }
    }
    Ok(())
}

pub fn quantize_q4_0_row(src: &[f32], dst: &mut [u8]) -> Result<()> {
    let k = src.len();
    if !k.is_multiple_of(Q4_0_BLOCK_ELEMS) {
        bail!("Q4_0 quant length {k} not multiple of 32");
    }
    let nb = k / Q4_0_BLOCK_ELEMS;
    if dst.len() < nb * Q4_0_BLOCK_BYTES {
        bail!("Q4_0 dst too short");
    }
    for b in 0..nb {
        let xs = &src[b * 32..(b + 1) * 32];
        let mut amax = 0.0f32;
        let mut max_v = 0.0f32;
        for &v in xs {
            if v.abs() > amax {
                amax = v.abs();
                max_v = v;
            }
        }
        let d = max_v / -8.0f32;
        let id = if d != 0.0 { 1.0f32 / d } else { 0.0 };
        let blk = &mut dst[b * Q4_0_BLOCK_BYTES..(b + 1) * Q4_0_BLOCK_BYTES];
        blk[0..2].copy_from_slice(&f16::from_f32(d).to_le_bytes());
        for j in 0..16 {
            let x0 = (xs[j] * id + 8.5f32).clamp(0.0, 15.0) as u8;
            let x1 = (xs[j + 16] * id + 8.5f32).clamp(0.0, 15.0) as u8;
            blk[2 + j] = (x0 & 0x0f) | ((x1 & 0x0f) << 4);
        }
    }
    Ok(())
}

pub fn quantize_q8_1_row(src: &[f32], dst: &mut [u8]) -> Result<()> {
    let k = src.len();
    if !k.is_multiple_of(Q8_1_BLOCK_ELEMS) {
        bail!("Q8_1 length {k} not multiple of 32");
    }
    let nb = k / Q8_1_BLOCK_ELEMS;
    if dst.len() < nb * Q8_1_BLOCK_BYTES {
        bail!("Q8_1 dst too short");
    }
    for b in 0..nb {
        let xs = &src[b * 32..(b + 1) * 32];
        let amax = xs.iter().fold(0.0f32, |m, &v| m.max(v.abs()));
        let d = amax / 127.0f32;
        let id = if d != 0.0 { 1.0f32 / d } else { 0.0 };
        let blk = &mut dst[b * Q8_1_BLOCK_BYTES..(b + 1) * Q8_1_BLOCK_BYTES];
        let mut sum_i = 0i32;
        for j in 0..32 {
            let q = (xs[j] * id).round().clamp(-127.0, 127.0) as i8;
            blk[4 + j] = q as u8;
            sum_i += q as i32;
        }
        let s = (sum_i as f32) * d;
        blk[0..2].copy_from_slice(&f16::from_f32(d).to_le_bytes());
        blk[2..4].copy_from_slice(&f16::from_f32(s).to_le_bytes());
    }
    Ok(())
}
