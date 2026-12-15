use crate::correctness::{count_view_tokens, feed_plain_semantics, LoopOutput};
use crate::source::{verify_content, with_source, Access, Corpus};
use crate::variants::{plan_plain_memchr, plan_plain_preallocated, plan_plain_source_view};
use crate::{hex, invalid, Candidate, RunResult};
use blake3::Hasher as Blake3;
use phoenix_reader_session::{plan_plain_chapter, DocumentBinding, MappingRun, Segment};

pub(crate) fn run_b01(corpus: &Corpus, candidate: Candidate) -> RunResult<LoopOutput> {
    if !matches!(
        candidate,
        Candidate::ExistingPlainPlanner
            | Candidate::PreallocatedPlainPlanner
            | Candidate::MemchrPlainPlanner
            | Candidate::BorrowedSourceViews
    ) {
        return Err(invalid("B01 received a non-planner candidate"));
    }
    let mut plan_output = Blake3::new_derive_key("phoenix-forge-lane-a/b01-plan-semantics/v2");
    let mut output = Blake3::new_derive_key("phoenix-forge-lane-a/b01-output/v3");
    let mut bytes_total = 0_u64;
    let mut line_total = 0_u64;
    let mut token_total = 0_u64;
    let mut segment_total = 0_u64;
    let mut derived_payload_total = 0_u64;
    for (index, file) in corpus.files.iter().enumerate() {
        with_source(file, Access::OwnedRead, |bytes| {
            verify_content(file, bytes)?;
            let source = std::str::from_utf8(bytes)?;
            let binding = DocumentBinding {
                workspace: [0x4b; 32],
                entry: index as u64 + 1,
                revision: 1,
                content: file.blake3,
            };
            let (line_count, tokens, segments, derived_payload_bytes) = match candidate {
                Candidate::ExistingPlainPlanner => {
                    let line_count = count_lines(bytes);
                    let plan = plan_plain_chapter(source, binding)?;
                    let spec = plan.spec();
                    feed_plain_semantics(
                        &mut plan_output,
                        source,
                        binding,
                        spec.spoken.len(),
                        &spec.mappings,
                        &spec.segments,
                    );
                    (
                        line_count,
                        count_view_tokens(source, &spec.mappings),
                        spec.segments.len(),
                        plan_payload_bytes(
                            spec.spoken.len(),
                            spec.mappings.len(),
                            spec.segments.len(),
                        ),
                    )
                }
                Candidate::PreallocatedPlainPlanner => {
                    let line_count = count_lines(bytes);
                    let plan = plan_plain_preallocated(source, binding, line_count)?;
                    let spec = plan.spec();
                    feed_plain_semantics(
                        &mut plan_output,
                        source,
                        binding,
                        spec.spoken.len(),
                        &spec.mappings,
                        &spec.segments,
                    );
                    (
                        line_count,
                        count_view_tokens(source, &spec.mappings),
                        spec.segments.len(),
                        plan_payload_bytes(
                            spec.spoken.len(),
                            spec.mappings.len(),
                            spec.segments.len(),
                        ),
                    )
                }
                Candidate::MemchrPlainPlanner => {
                    let (plan, line_count) = plan_plain_memchr(source, binding)?;
                    let spec = plan.spec();
                    feed_plain_semantics(
                        &mut plan_output,
                        source,
                        binding,
                        spec.spoken.len(),
                        &spec.mappings,
                        &spec.segments,
                    );
                    (
                        line_count,
                        count_view_tokens(source, &spec.mappings),
                        spec.segments.len(),
                        plan_payload_bytes(
                            spec.spoken.len(),
                            spec.mappings.len(),
                            spec.segments.len(),
                        ),
                    )
                }
                Candidate::BorrowedSourceViews => {
                    let view = plan_plain_source_view(source);
                    feed_plain_semantics(
                        &mut plan_output,
                        source,
                        binding,
                        view.spoken_len,
                        &view.mappings,
                        &view.segments,
                    );
                    (
                        view.line_count,
                        count_view_tokens(source, &view.mappings),
                        view.segments.len(),
                        (view.mappings.capacity() * std::mem::size_of::<MappingRun>()
                            + view.segments.capacity() * std::mem::size_of::<Segment>())
                            as u64,
                    )
                }
                _ => unreachable!("validated planner candidate"),
            };
            output.update(&(line_count as u64).to_le_bytes());
            bytes_total += bytes.len() as u64;
            line_total += line_count as u64;
            token_total += tokens;
            segment_total += segments as u64;
            derived_payload_total += derived_payload_bytes;
            Ok(())
        })?;
    }
    let plan_signature = plan_output.finalize();
    output.update(plan_signature.as_bytes());
    output.update(&bytes_total.to_le_bytes());
    output.update(&line_total.to_le_bytes());
    output.update(&token_total.to_le_bytes());
    output.update(&segment_total.to_le_bytes());
    Ok(LoopOutput {
        signature_blake3: hex(output.finalize().as_bytes()),
        plan_signature_blake3: hex(plan_signature.as_bytes()),
        files: corpus.files.len() as u64,
        bytes: bytes_total,
        lines: line_total,
        whitespace_tokens: token_total,
        segments: segment_total,
        derived_payload_bytes: derived_payload_total,
    })
}

fn count_lines(bytes: &[u8]) -> usize {
    memchr::memchr_iter(b'\n', bytes).count()
        + usize::from(!bytes.is_empty() && bytes.last() != Some(&b'\n'))
}

fn plan_payload_bytes(spoken: usize, mappings: usize, segments: usize) -> u64 {
    (spoken
        + mappings * std::mem::size_of::<MappingRun>()
        + segments * std::mem::size_of::<Segment>()) as u64
}
