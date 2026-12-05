//! Exploratory CV-02D/CV-03 diagnostics. This module is enabled only in diagnostic builds.

use std::time::Instant;

use super::{cv_winner_kind, DenseIndex, DensePosting, WinnerKind};

const BATCH_WIDTHS: [usize; 4] = [16, 32, 64, 128];

struct ModeSamples {
    name: &'static str,
    width: usize,
    workspace_bytes: usize,
    elapsed_ns: Vec<u64>,
    checksums: Vec<u64>,
    operations: u64,
}

impl ModeSamples {
    fn new(name: &'static str, width: usize, workspace_bytes: usize, repetitions: usize) -> Self {
        Self {
            name,
            width,
            workspace_bytes,
            elapsed_ns: Vec::with_capacity(repetitions),
            checksums: Vec::with_capacity(repetitions),
            operations: 0,
        }
    }
}

#[inline(always)]
fn cv_accumulate(
    document: u32,
    impact_bits: u32,
    query_weight: f32,
    epoch: u32,
    scores: &mut [f32],
    stamps: &mut [u32],
    touched: &mut Vec<u32>,
) {
    let slot = document as usize;
    if stamps[slot] != epoch {
        stamps[slot] = epoch;
        scores[slot] = 0.0;
        touched.push(document);
    }
    let candidate = f32::from_bits(impact_bits) * query_weight;
    if candidate > scores[slot] {
        scores[slot] = candidate;
    }
}

impl DenseIndex {
    /// Compare immediate scalar consumption with bounded exact-pair reconstruction.
    /// Buffers and consumer scratch are allocated before the timed passes and then reused.
    pub fn cv_execution_rescue(&self, repetitions: usize) -> Result<serde_json::Value, String> {
        if repetitions == 0 {
            return Err("CV-03 repetitions must be nonzero".into());
        }
        let modes = [
            ("scalar_fused", 0usize),
            ("batch_16", BATCH_WIDTHS[0]),
            ("batch_32", BATCH_WIDTHS[1]),
            ("batch_64", BATCH_WIDTHS[2]),
            ("batch_128", BATCH_WIDTHS[3]),
        ];
        let mut samples: Vec<_> = modes
            .iter()
            .map(|(name, width)| {
                ModeSamples::new(name, *width, width.saturating_mul(8), repetitions)
            })
            .collect();
        let mut buffers: Vec<(Vec<u32>, Vec<u32>)> = BATCH_WIDTHS
            .iter()
            .map(|&width| (vec![0; width], vec![0; width]))
            .collect();
        let mut empty_docs = Vec::<u32>::new();
        let mut empty_impacts = Vec::<u32>::new();
        let documents = self.external_ids.len();
        let postings = self.total_postings();
        let mut scores = vec![0.0f32; documents];
        let mut stamps = vec![0u32; documents];
        let mut touched = Vec::with_capacity(documents);
        let mut epoch = 0u32;

        // Pass zero is an untimed warmup. Measured pass order alternates forward/reverse.
        for pass in 0..=repetitions {
            for step in 0..modes.len() {
                let mode = if pass % 2 == 0 { step } else { modes.len() - 1 - step };
                let width = modes[mode].1;
                epoch = epoch
                    .checked_add(1)
                    .ok_or_else(|| "CV-03 epoch overflow".to_owned())?;
                let (doc_buffer, impact_buffer): (&mut [u32], &mut [u32]) = if mode == 0 {
                    (empty_docs.as_mut_slice(), empty_impacts.as_mut_slice())
                } else {
                    let pair = &mut buffers[mode - 1];
                    (pair.0.as_mut_slice(), pair.1.as_mut_slice())
                };
                let (elapsed_ns, checksum, operations) = self.cv_rescue_consumer_pass(
                    width,
                    epoch,
                    doc_buffer,
                    impact_buffer,
                    &mut scores,
                    &mut stamps,
                    &mut touched,
                )?;
                if pass > 0 {
                    samples[mode].elapsed_ns.push(elapsed_ns);
                    samples[mode].checksums.push(checksum);
                    samples[mode].operations = operations;
                }
            }
        }

        let reference = &samples[0].checksums;
        let modes_json: Vec<_> = samples
            .iter()
            .map(|sample| {
                let stable_checksum = sample.checksums.first().is_some_and(|first| {
                    sample.checksums.iter().all(|checksum| checksum == first)
                });
                let parity_mismatches = sample
                    .checksums
                    .iter()
                    .zip(reference)
                    .filter(|(left, right)| left != right)
                    .count();
                serde_json::json!({
                    "mode": sample.name,
                    "batch_width": sample.width,
                    "operations_per_pass": sample.operations,
                    "elapsed_ns": sample.elapsed_ns,
                    "output_checksums": sample.checksums,
                    "stable_checksum_across_repetitions": stable_checksum,
                    "checksum_mismatches_vs_scalar": parity_mismatches,
                    "logical_pair_buffer_bytes": sample.workspace_bytes,
                    "actual_pair_buffer_capacity_bytes": if sample.width == 0 { 0 } else {
                        let (docs, impacts) = &buffers[sample.width.trailing_zeros() as usize - 4];
                        docs.capacity() * std::mem::size_of::<u32>()
                            + impacts.capacity() * std::mem::size_of::<u32>()
                    },
                    "timed_pass_allocations": "none_expected_by_preallocation; not allocator-instrumented"
                })
            })
            .collect();

        Ok(serde_json::json!({
            "schema": "genesis.convergence.cv03-bounded-pair/v1",
            "arm": cv_arm_name(),
            "repetitions": repetitions,
            "warmup_passes_per_mode": 1,
            "document_count": documents,
            "posting_count": postings,
            "consumer": "diagnostic max-pool: f32::from_bits(bits) * q; strict greater-than; canonical document scratch",
            "consumer_is_complete_native_grouped_accumulator": false,
            "workspace": {
                "score_bytes": scores.capacity() * std::mem::size_of::<f32>(),
                "stamp_bytes": stamps.capacity() * std::mem::size_of::<u32>(),
                "touched_bytes": touched.capacity() * std::mem::size_of::<u32>(),
                "maximum_pair_buffer_bytes": BATCH_WIDTHS[3] * 2 * std::mem::size_of::<u32>()
            },
            "modes": modes_json
        }))
    }

    fn cv_rescue_consumer_pass(
        &self,
        width: usize,
        epoch: u32,
        doc_buffer: &mut [u32],
        impact_buffer: &mut [u32],
        scores: &mut [f32],
        stamps: &mut [u32],
        touched: &mut Vec<u32>,
    ) -> Result<(u64, u64, u64), String> {
        let channels: [(&Vec<Vec<DensePosting>>, usize); 5] = [
            (&self.lit_postings, 0),
            (&self.alias_postings, 1),
            (&self.morph_postings, 2),
            (&self.stem_postings, 3),
            (&self.compound_postings, 4),
        ];
        if width > 0 && (doc_buffer.len() != width || impact_buffer.len() != width) {
            return Err("CV-03 pair buffer does not match its frozen width".into());
        }
        touched.clear();
        let started = Instant::now();
        for (lists, channel) in channels {
            for (term, list) in lists.iter().enumerate() {
                let kind = cv_winner_kind(channel, term as u32);
                let query_weight = 1.0f32 + ((term as u32 * 13 + channel as u32) % 17) as f32 / 32.0;
                #[cfg(feature = "ct1_ef")]
                let mut document_cursor = self
                    .document_cursor(kind)
                    .map_err(|error| format!("CV-03 cursor init failed: {error}"))?;
                #[cfg(feature = "idx_p2_alchemist")]
                let impact_decoder = self.posting_decoder(kind, list.len());

                if width == 0 {
                    for (ordinal, posting) in list.iter().enumerate() {
                        #[cfg(feature = "ct1_ef")]
                        let document = document_cursor
                            .next_checked()
                            .map_err(|error| format!("CV-03 identifier decode failed: {error}"))?
                            .ok_or_else(|| "CV-03 identifier stream ended early".to_owned())?
                            .1;
                        #[cfg(not(feature = "ct1_ef"))]
                        let document = posting.doc;
                        #[cfg(feature = "idx_p2_alchemist")]
                        let impact_bits = impact_decoder
                            .decode(ordinal)
                            .map_err(|error| format!("CV-03 impact decode failed: {error}"))?;
                        #[cfg(not(feature = "idx_p2_alchemist"))]
                        let impact_bits = posting.impact.to_bits();
                        cv_accumulate(
                            document, impact_bits, query_weight, epoch, scores, stamps, touched,
                        );
                    }
                } else {
                    let mut offset = 0usize;
                    while offset < list.len() {
                        let batch_len = width.min(list.len() - offset);
                        for batch_index in 0..batch_len {
                            let ordinal = offset + batch_index;
                            let posting = &list[ordinal];
                            #[cfg(feature = "ct1_ef")]
                            let document = document_cursor
                                .next_checked()
                                .map_err(|error| format!("CV-03 batched identifier decode failed: {error}"))?
                                .ok_or_else(|| "CV-03 batched identifier stream ended early".to_owned())?
                                .1;
                            #[cfg(not(feature = "ct1_ef"))]
                            let document = posting.doc;
                            #[cfg(feature = "idx_p2_alchemist")]
                            let impact_bits = impact_decoder
                                .decode(ordinal)
                                .map_err(|error| format!("CV-03 batched impact decode failed: {error}"))?;
                            #[cfg(not(feature = "idx_p2_alchemist"))]
                            let impact_bits = posting.impact.to_bits();
                            doc_buffer[batch_index] = document;
                            impact_buffer[batch_index] = impact_bits;
                        }
                        for batch_index in 0..batch_len {
                            cv_accumulate(
                                doc_buffer[batch_index],
                                impact_buffer[batch_index],
                                query_weight,
                                epoch,
                                scores,
                                stamps,
                                touched,
                            );
                        }
                        offset += batch_len;
                    }
                }
            }
        }
        let elapsed_ns = started.elapsed().as_nanos().min(u64::MAX as u128) as u64;
        let mut checksum = 0xCBF2_9CE4_8422_2325u64;
        for &document in touched.iter() {
            checksum = checksum.rotate_left(7)
                ^ ((u64::from(document) << 32) | u64::from(scores[document as usize].to_bits()));
        }
        Ok((elapsed_ns, std::hint::black_box(checksum), self.total_postings() as u64))
    }

    /// Raw CV0 split-stream layout control; compressed profiles refuse this control explicitly.
    pub fn cv_raw_split_layout(&self, repetitions: usize) -> Result<serde_json::Value, String> {
        if repetitions == 0 {
            return Err("CV-02D repetitions must be nonzero".into());
        }
        #[cfg(any(feature = "ct1_ef", feature = "idx_p2_alchemist"))]
        {
            let _ = repetitions;
            return Err("CV-02D split-stream control is defined only for raw CV0".into());
        }
        #[cfg(not(any(feature = "ct1_ef", feature = "idx_p2_alchemist")))]
        {
            self.cv_raw_split_layout_raw(repetitions)
        }
    }

    #[cfg(not(any(feature = "ct1_ef", feature = "idx_p2_alchemist")))]
    fn cv_raw_split_layout_raw(&self, repetitions: usize) -> Result<serde_json::Value, String> {
        let channels: [(&Vec<Vec<DensePosting>>, usize); 5] = [
            (&self.lit_postings, 0),
            (&self.alias_postings, 1),
            (&self.morph_postings, 2),
            (&self.stem_postings, 3),
            (&self.compound_postings, 4),
        ];
        let postings = self.total_postings();
        let list_count: usize = channels.iter().map(|(lists, _)| lists.len()).sum();
        let build_started = Instant::now();
        let mut split_docs = Vec::with_capacity(postings);
        let mut split_bits = Vec::with_capacity(postings);
        let mut ranges = Vec::with_capacity(list_count);
        for (lists, channel) in channels {
            for (term, list) in lists.iter().enumerate() {
                let start = split_docs.len();
                split_docs.extend(list.iter().map(|posting| posting.doc));
                split_bits.extend(list.iter().map(|posting| posting.impact.to_bits()));
                ranges.push((channel, term, start, split_docs.len()));
            }
        }
        let preparation_ns = build_started.elapsed().as_nanos().min(u64::MAX as u128) as u64;
        let split_capacity_bytes = split_docs.capacity() * std::mem::size_of::<u32>()
            + split_bits.capacity() * std::mem::size_of::<u32>()
            + ranges.capacity() * std::mem::size_of::<(usize, usize, usize, usize)>();
        let documents = self.external_ids.len();
        let mut scores = vec![0.0f32; documents];
        let mut stamps = vec![0u32; documents];
        let mut touched = Vec::with_capacity(documents);
        let mut level_samples: Vec<_> = (0..4)
            .map(|_| LayoutSamples::new(repetitions))
            .collect();
        let mut epoch = 0u32;

        for repetition in 0..repetitions {
            for level in 0..4 {
                let split_first = repetition % 2 == 1;
                let (interleaved, split) = if split_first {
                    epoch += 1;
                    let split = cv_layout_pass::<true>(
                        level, &channels, &ranges, &split_docs, &split_bits, epoch,
                        &mut scores, &mut stamps, &mut touched,
                    );
                    epoch += 1;
                    let interleaved = cv_layout_pass::<false>(
                        level, &channels, &ranges, &split_docs, &split_bits, epoch,
                        &mut scores, &mut stamps, &mut touched,
                    );
                    (interleaved, split)
                } else {
                    epoch += 1;
                    let interleaved = cv_layout_pass::<false>(
                        level, &channels, &ranges, &split_docs, &split_bits, epoch,
                        &mut scores, &mut stamps, &mut touched,
                    );
                    epoch += 1;
                    let split = cv_layout_pass::<true>(
                        level, &channels, &ranges, &split_docs, &split_bits, epoch,
                        &mut scores, &mut stamps, &mut touched,
                    );
                    (interleaved, split)
                };
                level_samples[level].interleaved_ns.push(interleaved.0);
                level_samples[level].interleaved_checksums.push(interleaved.1);
                level_samples[level].split_ns.push(split.0);
                level_samples[level].split_checksums.push(split.1);
            }
        }

        let names = [
            "level_1_identifier_traversal",
            "level_2_impact_bit_traversal",
            "level_3_paired_reconstruction",
            "level_4_max_pool_consumer",
        ];
        let levels: Vec<_> = level_samples
            .iter()
            .zip(names)
            .map(|(sample, name)| {
                let checksums_match = sample.interleaved_checksums == sample.split_checksums;
                serde_json::json!({
                    "level": name,
                    "operations_per_pass": postings,
                    "interleaved_elapsed_ns": sample.interleaved_ns,
                    "split_elapsed_ns": sample.split_ns,
                    "interleaved_checksums": sample.interleaved_checksums,
                    "split_checksums": sample.split_checksums,
                    "checksums_match_by_repetition": checksums_match
                })
            })
            .collect();
        Ok(serde_json::json!({
            "schema": "genesis.convergence.cv02d-raw-split-layout/v1",
            "arm": "CV0",
            "repetitions": repetitions,
            "document_count": documents,
            "posting_count": postings,
            "list_range_count": list_count,
            "preparation_elapsed_ns": preparation_ns,
            "split_stream_capacity_bytes": split_capacity_bytes,
            "document_stream_capacity_bytes": split_docs.capacity() * std::mem::size_of::<u32>(),
            "impact_stream_capacity_bytes": split_bits.capacity() * std::mem::size_of::<u32>(),
            "range_directory_capacity_bytes": ranges.capacity() * std::mem::size_of::<(usize, usize, usize, usize)>(),
            "consumer_is_complete_native_grouped_accumulator": false,
            "levels": levels
        }))
    }
}

struct LayoutSamples {
    interleaved_ns: Vec<u64>,
    interleaved_checksums: Vec<u64>,
    split_ns: Vec<u64>,
    split_checksums: Vec<u64>,
}

impl LayoutSamples {
    fn new(repetitions: usize) -> Self {
        Self {
            interleaved_ns: Vec::with_capacity(repetitions),
            interleaved_checksums: Vec::with_capacity(repetitions),
            split_ns: Vec::with_capacity(repetitions),
            split_checksums: Vec::with_capacity(repetitions),
        }
    }
}

#[cfg(not(any(feature = "ct1_ef", feature = "idx_p2_alchemist")))]
#[inline(always)]
fn cv_layout_doc<const SPLIT: bool>(
    channels: &[(&Vec<Vec<DensePosting>>, usize); 5],
    ranges: &[(usize, usize, usize, usize)],
    docs: &[u32],
    range_index: usize,
    ordinal: usize,
) -> u32 {
    if SPLIT {
        let start = ranges[range_index].2;
        docs[start + ordinal]
    } else {
        let (channel, term, _, _) = ranges[range_index];
        channels[channel].0[term][ordinal].doc
    }
}

#[cfg(not(any(feature = "ct1_ef", feature = "idx_p2_alchemist")))]
#[inline(always)]
fn cv_layout_bits<const SPLIT: bool>(
    channels: &[(&Vec<Vec<DensePosting>>, usize); 5],
    ranges: &[(usize, usize, usize, usize)],
    bits: &[u32],
    range_index: usize,
    ordinal: usize,
) -> u32 {
    if SPLIT {
        let start = ranges[range_index].2;
        bits[start + ordinal]
    } else {
        let (channel, term, _, _) = ranges[range_index];
        channels[channel].0[term][ordinal].impact.to_bits()
    }
}

#[cfg(not(any(feature = "ct1_ef", feature = "idx_p2_alchemist")))]
fn cv_layout_pass<const SPLIT: bool>(
    level: usize,
    channels: &[(&Vec<Vec<DensePosting>>, usize); 5],
    ranges: &[(usize, usize, usize, usize)],
    docs: &[u32],
    bits: &[u32],
    epoch: u32,
    scores: &mut [f32],
    stamps: &mut [u32],
    touched: &mut Vec<u32>,
) -> (u64, u64) {
    let elapsed_start = Instant::now();
    let mut checksum = 0xCBF2_9CE4_8422_2325u64;
    match level {
        0 => {
            for (range_index, &(_, _, start, end)) in ranges.iter().enumerate() {
                for ordinal in 0..(end - start) {
                    let document = cv_layout_doc::<SPLIT>(channels, ranges, docs, range_index, ordinal);
                    checksum = checksum.rotate_left(5) ^ u64::from(document);
                }
            }
        }
        1 => {
            for (range_index, &(_, _, start, end)) in ranges.iter().enumerate() {
                for ordinal in 0..(end - start) {
                    let impact = cv_layout_bits::<SPLIT>(channels, ranges, bits, range_index, ordinal);
                    checksum = checksum.rotate_left(7) ^ u64::from(impact);
                }
            }
        }
        2 => {
            for (range_index, &(_, _, start, end)) in ranges.iter().enumerate() {
                for ordinal in 0..(end - start) {
                    let document = cv_layout_doc::<SPLIT>(channels, ranges, docs, range_index, ordinal);
                    let impact = cv_layout_bits::<SPLIT>(channels, ranges, bits, range_index, ordinal);
                    checksum = checksum.rotate_left(7)
                        ^ ((u64::from(document) << 32) | u64::from(impact));
                }
            }
        }
        3 => {
            touched.clear();
            for (range_index, &(channel, term, start, end)) in ranges.iter().enumerate() {
                let query_weight = 1.0f32 + ((term as u32 * 13 + channel as u32) % 17) as f32 / 32.0;
                for ordinal in 0..(end - start) {
                    let document = cv_layout_doc::<SPLIT>(channels, ranges, docs, range_index, ordinal);
                    let impact = cv_layout_bits::<SPLIT>(channels, ranges, bits, range_index, ordinal);
                    cv_accumulate(document, impact, query_weight, epoch, scores, stamps, touched);
                }
            }
        }
        _ => unreachable!("CV-02D levels are fixed to 0..4"),
    }
    let elapsed_ns = elapsed_start.elapsed().as_nanos().min(u64::MAX as u128) as u64;
    if level == 3 {
        for &document in touched.iter() {
            checksum = checksum.rotate_left(7)
                ^ ((u64::from(document) << 32) | u64::from(scores[document as usize].to_bits()));
        }
    }
    (elapsed_ns, std::hint::black_box(checksum))
}

fn cv_arm_name() -> &'static str {
    match (cfg!(feature = "ct1_ef"), cfg!(feature = "idx_p2_alchemist")) {
        (false, false) => "CV0",
        (false, true) => "CV1",
        (true, false) => "CV2",
        (true, true) => "CV3",
    }
}
