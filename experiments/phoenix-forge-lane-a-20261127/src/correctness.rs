use blake3::Hasher;
use phoenix_reader_session::{DocumentBinding, MappingKind, MappingRun, Segment};
use phoenix_text_analytics::{analyze, LensKind, LensSummary, TextAnalytics};
use serde::Serialize;
use std::collections::BTreeSet;

#[derive(Clone)]
pub(crate) struct LoopOutput {
    pub(crate) signature_blake3: String,
    pub(crate) plan_signature_blake3: String,
    pub(crate) files: u64,
    pub(crate) bytes: u64,
    pub(crate) lines: u64,
    pub(crate) whitespace_tokens: u64,
    pub(crate) segments: u64,
    pub(crate) derived_payload_bytes: u64,
}

#[derive(Serialize)]
pub(crate) struct AnalyzerProbe {
    pub(crate) analyses_per_document: usize,
    pub(crate) documents: usize,
    pub(crate) documents_with_output_variation: usize,
    pub(crate) documents_with_scalar_variation: usize,
    pub(crate) raw_variation_by_lens: std::collections::BTreeMap<String, usize>,
    pub(crate) selected_values_changed_by_lens: std::collections::BTreeMap<String, usize>,
    pub(crate) interpretation: &'static str,
}

#[derive(Default)]
pub(crate) struct AnalyzerProbeCounts {
    pub(crate) documents_with_output_variation: usize,
    pub(crate) documents_with_scalar_variation: usize,
    pub(crate) raw_variation_by_lens: std::collections::BTreeMap<String, usize>,
    pub(crate) selected_values_changed_by_lens: std::collections::BTreeMap<String, usize>,
}

pub(crate) fn feed_plain_semantics(
    hasher: &mut Hasher,
    source: &str,
    binding: DocumentBinding,
    spoken_len: usize,
    mappings: &[MappingRun],
    segments: &[Segment],
) {
    hasher.update(b"phoenix-forge-lane-a/plain-plan-semantic-view/v1\0");
    hasher.update(&binding.workspace);
    hasher.update(&binding.entry.to_le_bytes());
    hasher.update(&binding.revision.to_le_bytes());
    hasher.update(&binding.content);
    hasher.update(&(source.len() as u64).to_le_bytes());
    hasher.update(&(spoken_len as u64).to_le_bytes());
    hasher.update(&(mappings.len() as u64).to_le_bytes());
    for mapping in mappings {
        hasher.update(&mapping.source.start.to_le_bytes());
        hasher.update(&mapping.source.end.to_le_bytes());
        hasher.update(&mapping.spoken.start.to_le_bytes());
        hasher.update(&mapping.spoken.end.to_le_bytes());
        hasher.update(&[mapping.kind as u8]);
        hasher.update(&mapping.rule.to_le_bytes());
        if mapping.kind == MappingKind::Copy {
            let start = mapping.source.start as usize;
            let end = mapping.source.end as usize;
            hasher.update(
                source
                    .get(start..end)
                    .expect("validated source mapping")
                    .as_bytes(),
            );
        }
    }
    hasher.update(&(segments.len() as u64).to_le_bytes());
    for segment in segments {
        hasher.update(&segment.chapter.to_le_bytes());
        hasher.update(&segment.sentence.to_le_bytes());
        hasher.update(&segment.source.start.to_le_bytes());
        hasher.update(&segment.source.end.to_le_bytes());
        hasher.update(&segment.spoken.start.to_le_bytes());
        hasher.update(&segment.spoken.end.to_le_bytes());
    }
}

pub(crate) fn count_view_tokens(source: &str, mappings: &[MappingRun]) -> u64 {
    let mut tokens = 0_u64;
    let mut in_word = false;
    for mapping in mappings {
        if mapping.kind != MappingKind::Copy {
            continue;
        }
        let start = mapping.source.start as usize;
        let end = mapping.source.end as usize;
        for character in source[start..end].chars() {
            if character.is_whitespace() {
                in_word = false;
            } else if !in_word {
                tokens += 1;
                in_word = true;
            }
        }
    }
    tokens
}

#[cfg(test)]
pub(crate) fn feed_analytics(hasher: &mut Hasher, value: &TextAnalytics) {
    hasher.update(&value.source_hash.to_le_bytes());
    hasher.update(&value.word_count.to_le_bytes());
    hasher.update(&value.character_count.to_le_bytes());
    hasher.update(&value.sentence_count.to_le_bytes());
    hasher.update(&value.paragraph_count.to_le_bytes());
    hasher.update(&value.average_sentence_length.to_bits().to_le_bytes());
    feed_str(hasher, &value.reading_grade);
    hasher.update(&value.reading_seconds.to_le_bytes());
    hasher.update(&value.speaking_seconds.to_le_bytes());
    hasher.update(&[
        value.flow_score,
        value.variety_score,
        u8::from(value.has_monotony),
    ]);
    hasher.update(&value.longest_monotony_run.to_le_bytes());
    for band in &value.sentence_bands {
        feed_str(hasher, band.label);
        hasher.update(&band.count.to_le_bytes());
        hasher.update(&[band.percent]);
    }
    hasher.update(&(value.sentence_spans.len() as u64).to_le_bytes());
    for span in value.sentence_spans.iter() {
        hasher.update(&[span.band]);
        hasher.update(&span.span.start.to_le_bytes());
        hasher.update(&span.span.end.to_le_bytes());
    }
    hasher.update(&(value.lenses.len() as u64).to_le_bytes());
    for lens in value.lenses.iter() {
        feed_lens(hasher, lens);
    }
}

fn feed_lens(hasher: &mut Hasher, lens: &LensSummary) {
    feed_str(hasher, lens.kind.label());
    hasher.update(&lens.count.to_le_bytes());
    let mut items: Vec<_> = lens.items.iter().collect();
    if matches!(lens.kind, LensKind::Phrases | LensKind::Cadence) {
        items.sort_by(|left, right| {
            right
                .count
                .cmp(&left.count)
                .then_with(|| left.label.cmp(&right.label))
                .then_with(|| left.detail.cmp(&right.detail))
        });
    }
    hasher.update(&(items.len() as u64).to_le_bytes());
    for item in items {
        feed_str(hasher, &item.label);
        hasher.update(&item.count.to_le_bytes());
        feed_str(hasher, &item.detail);
        hasher.update(&(item.spans.len() as u64).to_le_bytes());
        for span in item.spans.iter() {
            hasher.update(&span.start.to_le_bytes());
            hasher.update(&span.end.to_le_bytes());
        }
    }
}

fn feed_str(hasher: &mut Hasher, value: &str) {
    hasher.update(&(value.len() as u64).to_le_bytes());
    hasher.update(value.as_bytes());
}

pub(crate) fn compare_repeated_analysis(
    source: &str,
) -> (bool, BTreeSet<String>, BTreeSet<String>) {
    let first = analyze(source);
    let second = analyze(source);
    let scalar_changed = !same_non_lens_fields(&first, &second);
    let mut raw_variations = BTreeSet::new();
    let mut selected_value_variations = BTreeSet::new();
    for (left, right) in first.lenses.iter().zip(second.lenses.iter()) {
        if left != right {
            raw_variations.insert(left.kind.label().to_owned());
            if lens_signature(left) != lens_signature(right) {
                selected_value_variations.insert(left.kind.label().to_owned());
            }
        }
    }
    (scalar_changed, raw_variations, selected_value_variations)
}

fn same_non_lens_fields(left: &TextAnalytics, right: &TextAnalytics) -> bool {
    left.source_hash == right.source_hash
        && left.word_count == right.word_count
        && left.character_count == right.character_count
        && left.sentence_count == right.sentence_count
        && left.paragraph_count == right.paragraph_count
        && left.average_sentence_length.to_bits() == right.average_sentence_length.to_bits()
        && left.reading_grade == right.reading_grade
        && left.reading_seconds == right.reading_seconds
        && left.speaking_seconds == right.speaking_seconds
        && left.flow_score == right.flow_score
        && left.variety_score == right.variety_score
        && left.has_monotony == right.has_monotony
        && left.longest_monotony_run == right.longest_monotony_run
        && left.sentence_bands == right.sentence_bands
        && left.sentence_spans == right.sentence_spans
}

fn lens_signature(lens: &LensSummary) -> String {
    let mut hasher = Hasher::new_derive_key("phoenix-forge-lane-a/lens-probe/v1");
    feed_lens(&mut hasher, lens);
    super::hex(hasher.finalize().as_bytes())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn canonical_analytics_digest_is_stable_for_phrase_ties() {
        let source = "red fox meets blue whale; red fox meets blue whale. Green owl sees gold fish; green owl sees gold fish.";
        let first = analyze(source);
        let mut expected = Hasher::new_derive_key("phoenix-forge-lane-a/test-analytics/v1");
        feed_analytics(&mut expected, &first);
        let expected = super::super::hex(expected.finalize().as_bytes());
        for _ in 0..64 {
            let current = analyze(source);
            let mut hasher = Hasher::new_derive_key("phoenix-forge-lane-a/test-analytics/v1");
            feed_analytics(&mut hasher, &current);
            assert_eq!(super::super::hex(hasher.finalize().as_bytes()), expected);
        }
    }

    #[test]
    fn repeated_analysis_probe_does_not_report_scalar_drift_for_fixed_text() {
        let source = "The same sentence remains exactly the same. Another sentence follows.";
        let (scalar_changed, _, _) = compare_repeated_analysis(source);
        assert!(!scalar_changed);
    }
}
