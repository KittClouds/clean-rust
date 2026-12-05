use std::time::Instant;

use rayon::prelude::*;

use crate::format::{QuantizedFormat, BLOCK_VECTORS};
use crate::{EncodedVectors, LloydMaxCodebook, Result, Rotation, TurboQuantError};

#[derive(Clone, Copy, Debug, Default)]
pub struct PhaseTimes {
    pub validation_ns: u128,
    pub rotation_codebook_ns: u128,
    pub row_encode_and_row_major_pack_ns: u128,
    pub final_allocation_and_serial_transpose_ns: u128,
    pub total_ns: u128,
}

/// Diagnostic twin of the frozen encoder with clocks around major phases.
/// Its outputs must match `encode_vectors`; its timings are never used as the
/// clean performance result.
pub fn encode_vectors_profiled(
    vectors: &[f32],
    row_count: usize,
    dimension: usize,
    bits: u8,
) -> Result<(EncodedVectors, PhaseTimes)> {
    let total = Instant::now();
    let phase = Instant::now();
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
    let validation_ns = phase.elapsed().as_nanos();

    let phase = Instant::now();
    let rotation = Rotation::new(dimension)?;
    let codebook = LloydMaxCodebook::new(bits, dimension)?;
    let groups = dimension / format.coordinates_per_byte();
    let rotation_codebook_ns = phase.elapsed().as_nanos();

    let phase = Instant::now();
    let mut row_codes = vec![0u8; row_count * groups];
    let mut scales = vec![0.0f32; row_count];
    row_codes
        .par_chunks_mut(groups)
        .zip(scales.par_iter_mut())
        .enumerate()
        .for_each_init(
            || (vec![0.0f32; dimension], vec![0.0f32; dimension]),
            |(rotated, scratch), (row_index, (encoded, scale))| {
                let source = &vectors[row_index * dimension..(row_index + 1) * dimension];
                let norm = source
                    .iter()
                    .map(|value| f64::from(*value) * f64::from(*value))
                    .sum::<f64>()
                    .sqrt();
                if norm <= 1e-12 {
                    encoded.fill(0);
                    *scale = 0.0;
                    return;
                }
                let inverse = (1.0 / norm) as f32;
                for ((output, input), temporary) in
                    rotated.iter_mut().zip(source).zip(scratch.iter_mut())
                {
                    *output = *input * inverse;
                    *temporary = 0.0;
                }
                rotation.apply(rotated, scratch);
                let mut reconstructed_dot = 0.0f64;
                let coordinates_per_byte = format.coordinates_per_byte();
                for (group, output) in encoded.iter_mut().enumerate() {
                    let mut packed = 0u8;
                    let coordinate_start = group * coordinates_per_byte;
                    for lane in 0..coordinates_per_byte {
                        let coordinate = coordinate_start + lane;
                        let code = codebook.quantize(rotated[coordinate]);
                        packed |= code << (lane * bits as usize);
                        reconstructed_dot += f64::from(rotated[coordinate])
                            * f64::from(codebook.centroids()[code as usize]);
                    }
                    *output = packed;
                }
                *scale = if reconstructed_dot > 1e-12 {
                    (norm / reconstructed_dot) as f32
                } else {
                    0.0
                };
            },
        );
    let row_encode_and_row_major_pack_ns = phase.elapsed().as_nanos();

    let phase = Instant::now();
    let padded_count = row_count.next_multiple_of(BLOCK_VECTORS);
    let mut codes = vec![0u8; padded_count * groups];
    for row in 0..row_count {
        let block = row / BLOCK_VECTORS;
        let lane = row % BLOCK_VECTORS;
        for group in 0..groups {
            codes[(block * groups + group) * BLOCK_VECTORS + lane] =
                row_codes[row * groups + group];
        }
    }
    let final_allocation_and_serial_transpose_ns = phase.elapsed().as_nanos();
    let total_ns = total.elapsed().as_nanos();
    Ok((
        EncodedVectors {
            format,
            dimension,
            row_count,
            padded_count,
            codes,
            scales,
            codebook,
            rotation,
        },
        PhaseTimes {
            validation_ns,
            rotation_codebook_ns,
            row_encode_and_row_major_pack_ns,
            final_allocation_and_serial_transpose_ns,
            total_ns,
        },
    ))
}
