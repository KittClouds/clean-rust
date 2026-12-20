use rayon::prelude::*;

use crate::format::{QuantizedFormat, BLOCK_VECTORS};
use crate::{EncodedVectors, LloydMaxCodebook, Result, Rotation, TurboQuantError};

/// Direct-final-layout encoder for TQ-R01-EQ1. Row arithmetic and order are
/// copied from the frozen encoder; only ownership and destination layout vary.
pub fn encode_vectors_direct(
    vectors: &[f32],
    row_count: usize,
    dimension: usize,
    bits: u8,
) -> Result<EncodedVectors> {
    let format = QuantizedFormat::new(bits)?;
    if dimension == 0 || !dimension.is_multiple_of(8) {
        return Err(TurboQuantError::InvalidDimension(dimension));
    }
    let expected = row_count
        .checked_mul(dimension)
        .ok_or(TurboQuantError::Overflow)?;
    if vectors.len() != expected {
        return Err(TurboQuantError::InvalidVectorLength {
            actual: vectors.len(),
            rows: row_count,
            dimension,
        });
    }
    for (flat, value) in vectors.iter().copied().enumerate() {
        if !value.is_finite() {
            return Err(TurboQuantError::NonFinite {
                row: flat / dimension,
                coordinate: flat % dimension,
            });
        }
    }

    let rotation = Rotation::new(dimension)?;
    let codebook = LloydMaxCodebook::new(bits, dimension)?;
    let groups = dimension / format.coordinates_per_byte();
    let padded_count = row_count.next_multiple_of(BLOCK_VECTORS);
    let mut codes = vec![0u8; padded_count * groups];
    let mut scales = vec![0.0f32; row_count];
    let block_bytes = groups * BLOCK_VECTORS;

    codes
        .par_chunks_mut(block_bytes)
        .zip(scales.par_chunks_mut(BLOCK_VECTORS))
        .enumerate()
        .for_each_init(
            || (vec![0.0f32; dimension], vec![0.0f32; dimension]),
            |(rotated, scratch), (block, (output, block_scales))| {
                let first_row = block * BLOCK_VECTORS;
                for (lane, scale) in block_scales.iter_mut().enumerate() {
                    let row = first_row + lane;
                    encode_row_to_block(
                        &vectors[row * dimension..(row + 1) * dimension],
                        output,
                        lane,
                        bits,
                        groups,
                        &rotation,
                        &codebook,
                        rotated,
                        scratch,
                        scale,
                    );
                }
            },
        );

    Ok(EncodedVectors {
        format,
        dimension,
        row_count,
        padded_count,
        codes,
        scales,
        codebook,
        rotation,
    })
}

#[allow(clippy::too_many_arguments)]
fn encode_row_to_block(
    source: &[f32],
    block_output: &mut [u8],
    row_lane: usize,
    bits: u8,
    groups: usize,
    rotation: &Rotation,
    codebook: &LloydMaxCodebook,
    rotated: &mut [f32],
    scratch: &mut [f32],
    scale: &mut f32,
) {
    let norm = source
        .iter()
        .map(|value| f64::from(*value) * f64::from(*value))
        .sum::<f64>()
        .sqrt();
    if norm <= 1e-12 {
        for group in 0..groups {
            block_output[group * BLOCK_VECTORS + row_lane] = 0;
        }
        *scale = 0.0;
        return;
    }
    let inverse = (1.0 / norm) as f32;
    for ((output, input), temporary) in rotated.iter_mut().zip(source).zip(scratch.iter_mut()) {
        *output = *input * inverse;
        *temporary = 0.0;
    }
    rotation.apply(rotated, scratch);
    let mut reconstructed_dot = 0.0f64;
    let coordinates_per_byte = format_coordinates_per_byte(bits);
    for group in 0..groups {
        let mut packed = 0u8;
        let coordinate_start = group * coordinates_per_byte;
        for lane in 0..coordinates_per_byte {
            let coordinate = coordinate_start + lane;
            let code = codebook.quantize(rotated[coordinate]);
            packed |= code << (lane * bits as usize);
            reconstructed_dot +=
                f64::from(rotated[coordinate]) * f64::from(codebook.centroids()[code as usize]);
        }
        block_output[group * BLOCK_VECTORS + row_lane] = packed;
    }
    *scale = if reconstructed_dot > 1e-12 {
        (norm / reconstructed_dot) as f32
    } else {
        0.0
    };
}

const fn format_coordinates_per_byte(bits: u8) -> usize {
    8 / bits as usize
}
