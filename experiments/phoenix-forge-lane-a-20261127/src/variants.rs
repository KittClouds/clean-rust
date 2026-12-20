use memchr::memchr_iter;
use phoenix_reader_session::{
    ByteRange, Chapter, DocumentBinding, MappingKind, MappingRun, NarrationPlan, PlanSpec, Result,
    Segment,
};

pub(crate) struct PlainSourceView {
    pub(crate) mappings: Vec<MappingRun>,
    pub(crate) segments: Vec<Segment>,
    pub(crate) spoken_len: usize,
    pub(crate) line_count: usize,
}

/// Experimental representation: retain only source offsets for copied spans.
/// The caller keeps the original source buffer and reconstructs text by slicing
/// it, so no second spoken-text buffer is created.
pub(crate) fn plan_plain_source_view(source: &str) -> PlainSourceView {
    let mut mappings = Vec::new();
    let mut segments = Vec::new();
    let mut source_at = 0;
    let mut spoken_at = 0;
    let mut line_count = 0;
    for line in source.split_inclusive('\n') {
        line_count += 1;
        let trimmed = line.trim();
        let lead = line.len() - line.trim_start().len();
        let body_start = source_at + lead;
        let body_end = body_start + trimmed.len();
        let end = source_at + line.len();
        if trimmed.is_empty() {
            push(
                &mut mappings,
                source_at,
                end,
                spoken_at,
                spoken_at,
                MappingKind::Omit,
            );
        } else {
            push(
                &mut mappings,
                source_at,
                body_start,
                spoken_at,
                spoken_at,
                MappingKind::Omit,
            );
            let first = spoken_at;
            spoken_at += trimmed.len();
            push(
                &mut mappings,
                body_start,
                body_end,
                first,
                spoken_at,
                MappingKind::Copy,
            );
            push(
                &mut mappings,
                body_end,
                end,
                spoken_at,
                spoken_at,
                MappingKind::Omit,
            );
            segments.push(Segment {
                chapter: 0,
                sentence: segments.len() as u32,
                source: range(body_start, body_end),
                spoken: range(first, spoken_at),
            });
        }
        source_at = end;
    }
    PlainSourceView {
        mappings,
        segments,
        spoken_len: spoken_at,
        line_count,
    }
}

/// Experimental variant: use the already-counted line census to reserve exact
/// upper bounds for the mappings and paragraph segments before constructing
/// the same validated Phoenix plan.
pub(crate) fn plan_plain_preallocated(
    source: &str,
    document: DocumentBinding,
    line_count: usize,
) -> Result<NarrationPlan> {
    let mut spoken = String::with_capacity(source.len());
    let mut mappings = Vec::with_capacity(line_count.saturating_mul(3));
    let mut segments = Vec::with_capacity(line_count);
    let mut source_at = 0;
    for line in source.split_inclusive('\n') {
        let trimmed = line.trim();
        let lead = line.len() - line.trim_start().len();
        let body_start = source_at + lead;
        let body_end = body_start + trimmed.len();
        let end = source_at + line.len();
        if trimmed.is_empty() {
            push(
                &mut mappings,
                source_at,
                end,
                spoken.len(),
                spoken.len(),
                MappingKind::Omit,
            );
        } else {
            push(
                &mut mappings,
                source_at,
                body_start,
                spoken.len(),
                spoken.len(),
                MappingKind::Omit,
            );
            let first = spoken.len();
            spoken.push_str(trimmed);
            push(
                &mut mappings,
                body_start,
                body_end,
                first,
                spoken.len(),
                MappingKind::Copy,
            );
            push(
                &mut mappings,
                body_end,
                end,
                spoken.len(),
                spoken.len(),
                MappingKind::Omit,
            );
            segments.push(Segment {
                chapter: 0,
                sentence: segments.len() as u32,
                source: range(body_start, body_end),
                spoken: range(first, spoken.len()),
            });
        }
        source_at = end;
    }
    NarrationPlan::new(
        source,
        PlanSpec {
            document,
            planner: *blake3::hash(b"phoenix.plain-chapter/trim-paragraph-edges/v1").as_bytes(),
            pronunciation: *blake3::hash(b"phoenix.pronunciation/identity-v1").as_bytes(),
            rules: vec![*blake3::hash(b"unicode-edge-whitespace-omit/v1").as_bytes()].into(),
            spoken: spoken.into_boxed_str(),
            mappings: mappings.into(),
            chapters: vec![Chapter {
                source: range(0, source.len()),
            }]
            .into(),
            segments: segments.into(),
        },
    )
}

/// Experimental variant: find newline boundaries directly in the borrowed
/// UTF-8 bytes with `memchr`, then build the same source-mapped plan.
pub(crate) fn plan_plain_memchr(
    source: &str,
    document: DocumentBinding,
) -> Result<(NarrationPlan, usize)> {
    let mut spoken = String::with_capacity(source.len());
    let mut mappings = Vec::new();
    let mut segments = Vec::new();
    let mut source_at = 0;
    let mut line_count = 0;
    for newline in memchr_iter(b'\n', source.as_bytes()) {
        let end = newline + 1;
        line_count += 1;
        append_line(
            &source[source_at..end],
            source_at,
            &mut spoken,
            &mut mappings,
            &mut segments,
        );
        source_at = end;
    }
    if source_at < source.len() {
        line_count += 1;
        append_line(
            &source[source_at..],
            source_at,
            &mut spoken,
            &mut mappings,
            &mut segments,
        );
    }
    let plan = NarrationPlan::new(
        source,
        PlanSpec {
            document,
            planner: *blake3::hash(b"phoenix.plain-chapter/trim-paragraph-edges/v1").as_bytes(),
            pronunciation: *blake3::hash(b"phoenix.pronunciation/identity-v1").as_bytes(),
            rules: vec![*blake3::hash(b"unicode-edge-whitespace-omit/v1").as_bytes()].into(),
            spoken: spoken.into_boxed_str(),
            mappings: mappings.into(),
            chapters: vec![Chapter {
                source: range(0, source.len()),
            }]
            .into(),
            segments: segments.into(),
        },
    )?;
    Ok((plan, line_count))
}

fn append_line(
    line: &str,
    source_at: usize,
    spoken: &mut String,
    mappings: &mut Vec<MappingRun>,
    segments: &mut Vec<Segment>,
) {
    let trimmed = line.trim();
    let lead = line.len() - line.trim_start().len();
    let body_start = source_at + lead;
    let body_end = body_start + trimmed.len();
    let end = source_at + line.len();
    if trimmed.is_empty() {
        push(
            mappings,
            source_at,
            end,
            spoken.len(),
            spoken.len(),
            MappingKind::Omit,
        );
        return;
    }
    push(
        mappings,
        source_at,
        body_start,
        spoken.len(),
        spoken.len(),
        MappingKind::Omit,
    );
    let first = spoken.len();
    spoken.push_str(trimmed);
    push(
        mappings,
        body_start,
        body_end,
        first,
        spoken.len(),
        MappingKind::Copy,
    );
    push(
        mappings,
        body_end,
        end,
        spoken.len(),
        spoken.len(),
        MappingKind::Omit,
    );
    segments.push(Segment {
        chapter: 0,
        sentence: segments.len() as u32,
        source: range(body_start, body_end),
        spoken: range(first, spoken.len()),
    });
}

fn range(start: usize, end: usize) -> ByteRange {
    ByteRange {
        start: start as u32,
        end: end as u32,
    }
}

fn push(
    out: &mut Vec<MappingRun>,
    source_start: usize,
    source_end: usize,
    spoken_start: usize,
    spoken_end: usize,
    kind: MappingKind,
) {
    if source_start != source_end {
        out.push(MappingRun {
            source: range(source_start, source_end),
            spoken: range(spoken_start, spoken_end),
            kind,
            rule: if kind == MappingKind::Copy { 0 } else { 1 },
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use phoenix_reader_session::plan_plain_chapter;

    #[test]
    fn preallocation_preserves_existing_plan_identity_and_all_ranges() {
        let cases = [
            "A short line.\n",
            "\tIndented prose.\r\n\r\n\u{2003}Unicode stays.  ",
            "One\n\nTwo\n  Three  \n",
            "A final line without newline",
        ];
        for (index, source) in cases.iter().enumerate() {
            let binding = DocumentBinding {
                workspace: [0x4b; 32],
                entry: index as u64 + 1,
                revision: 1,
                content: *blake3::hash(source.as_bytes()).as_bytes(),
            };
            let line_count = source.split_inclusive('\n').count();
            let baseline = plan_plain_chapter(source, binding).unwrap();
            let candidate = plan_plain_preallocated(source, binding, line_count).unwrap();
            let (memchr_candidate, memchr_lines) = plan_plain_memchr(source, binding).unwrap();
            let view = plan_plain_source_view(source);
            assert_eq!(memchr_lines, line_count);
            assert_eq!(view.line_count, line_count);
            assert_eq!(candidate.id(), baseline.id());
            assert_eq!(memchr_candidate.id(), baseline.id());
            assert_eq!(candidate.spec().spoken, baseline.spec().spoken);
            assert_eq!(memchr_candidate.spec().spoken, baseline.spec().spoken);
            assert_eq!(candidate.spec().mappings, baseline.spec().mappings);
            assert_eq!(memchr_candidate.spec().mappings, baseline.spec().mappings);
            assert_eq!(candidate.spec().segments, baseline.spec().segments);
            assert_eq!(memchr_candidate.spec().segments, baseline.spec().segments);
            assert_eq!(view.mappings.as_slice(), baseline.spec().mappings.as_ref());
            assert_eq!(view.segments.as_slice(), baseline.spec().segments.as_ref());
            assert_eq!(view.spoken_len, baseline.spec().spoken.len());
            let mut reconstructed = String::with_capacity(view.spoken_len);
            for mapping in &view.mappings {
                if mapping.kind == MappingKind::Copy {
                    reconstructed.push_str(
                        &source[mapping.source.start as usize..mapping.source.end as usize],
                    );
                }
            }
            assert_eq!(reconstructed, baseline.spec().spoken.as_ref());
            assert_eq!(
                crate::correctness::count_view_tokens(source, &view.mappings),
                baseline.spec().spoken.split_whitespace().count() as u64
            );
        }
    }
}
