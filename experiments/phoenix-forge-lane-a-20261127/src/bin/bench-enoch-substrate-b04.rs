use anyhow::{ensure, Context, Result};
use blake3::Hasher;
use phoenix_chunker_native::{build_chunks, split_sentence_ranges, ChunkerConfig};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::{
    fs::{self, OpenOptions},
    hint::black_box,
    io::Write,
    path::PathBuf,
    time::Instant,
};

#[path = "../enoch_structure.rs"]
mod enoch_structure;

const SOURCE_BYTES: usize = 329_220;
const SOURCE_SHA256: &str = "1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df";
const EXPECTED_BOOKS: usize = 5;
const EXPECTED_CHAPTERS: usize = 25;
const WARMUP_RUNS: usize = 2;
const MEASURED_RUNS: usize = 9;

fn invalid(message: impl Into<String>) -> anyhow::Error {
    anyhow::anyhow!(message.into())
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Span {
    start: usize,
    end: usize,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum RegionKind {
    Preamble,
    BookHeader,
    ChapterHeader,
    ChapterBody,
}

impl RegionKind {
    fn tag(self) -> u8 {
        match self {
            Self::Preamble => 0,
            Self::BookHeader => 1,
            Self::ChapterHeader => 2,
            Self::ChapterBody => 3,
        }
    }

    fn has_body_content(self) -> bool {
        matches!(self, Self::Preamble | Self::ChapterBody)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Region {
    span: Span,
    kind: RegionKind,
    book_index: Option<usize>,
    chapter_index: Option<usize>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct IndexedSpan {
    span: Span,
    region_index: usize,
}

#[derive(Default)]
struct Candidate {
    books: Vec<Span>,
    chapters: Vec<Span>,
    lines: Vec<Span>,
    regions: Vec<Region>,
    sentences: Vec<IndexedSpan>,
    chunks: Vec<IndexedSpan>,
}

#[derive(Serialize)]
struct Receipt {
    schema: &'static str,
    benchmark_id: &'static str,
    status: &'static str,
    claim_scope: &'static str,
    source: SourceSummary,
    build: BuildSummary,
    config: ConfigSummary,
    output: OutputSummary,
    correctness: CorrectnessSummary,
    warmup_micros: Vec<u64>,
    measured_micros: Vec<u64>,
    median_micros: u64,
    output_fingerprint_blake3: String,
    deterministic_output: bool,
    source_text_persisted: bool,
    parsed_document_data_persisted: bool,
}

#[derive(Serialize)]
struct SourceSummary {
    basename: String,
    bytes: usize,
    sha256: String,
}

#[derive(Serialize)]
struct BuildSummary {
    benchmark_source_sha256: String,
    executable_basename: String,
    executable_bytes: usize,
    executable_sha256: String,
    cargo_lock_sha256: String,
    phoenix_chunker_lib_sha256: String,
    phoenix_chunker_sentence_sha256: String,
    phoenix_chunker_manifest_sha256: String,
}

#[derive(Serialize)]
struct ConfigSummary {
    chunk_size_bytes: usize,
    overlap_bytes: usize,
    warmup_runs: usize,
    measured_runs: usize,
    read_and_hash_included: bool,
    reference_parse_included: bool,
    validation_in_timed_region: bool,
}

#[derive(Serialize, PartialEq, Eq)]
struct OutputSummary {
    books: usize,
    chapters: usize,
    physical_lines: usize,
    blank_lines: usize,
    regions: usize,
    preamble_regions: usize,
    book_header_regions: usize,
    chapter_header_regions: usize,
    chapter_body_regions: usize,
    sentences: usize,
    chunks: usize,
    total_chunk_bytes: u64,
    maximum_chunk_bytes: usize,
}

#[derive(Clone, Serialize, PartialEq, Eq)]
struct CorrectnessSummary {
    independent_book_parser_agrees: bool,
    line_scanners_agree: bool,
    line_ranges_cover_source: bool,
    line_ranges_are_utf8_valid: bool,
    book_ranges_match_reference: bool,
    chapter_ranges_match_reference: bool,
    regions_partition_source: bool,
    sentence_ranges_are_utf8_valid_and_region_bounded: bool,
    chunks_are_utf8_valid_and_region_bounded: bool,
    every_sentence_is_covered_by_a_chunk: bool,
}

fn main() -> Result<()> {
    let args: Vec<_> = std::env::args_os().skip(1).map(PathBuf::from).collect();
    ensure!(
        args.len() == 2,
        "usage: bench-enoch-substrate-b04 SOURCE OUTPUT_JSON"
    );
    let source_path = &args[0];
    let output_path = &args[1];
    ensure!(source_path.is_file(), "selected Enoch source is missing");

    let source = fs::read(source_path).context("read frozen Enoch source")?;
    ensure!(source.len() == SOURCE_BYTES, "source byte count changed");
    let source_sha256 = hex(&Sha256::digest(&source));
    ensure!(source_sha256 == SOURCE_SHA256, "source SHA-256 changed");
    let text = std::str::from_utf8(&source).context("source is not valid UTF-8")?;

    let reference = enoch_structure::parse_reference(text)?;
    let independent_scan = enoch_structure::parse_memchr(text)?;
    ensure!(
        reference == independent_scan,
        "independent book/chapter parsers disagree"
    );
    ensure!(
        reference.books.len() == EXPECTED_BOOKS,
        "book count changed"
    );
    ensure!(
        reference.chapters.len() == EXPECTED_CHAPTERS,
        "chapter count changed"
    );
    enoch_structure::validate_structure(text, &reference)?;

    let config = ChunkerConfig {
        chunk_size: 500,
        overlap: 100,
    };
    let reference_lines = line_ranges_reference(text);
    let build_source_sha256 = hex(&Sha256::digest(include_bytes!(
        "bench-enoch-substrate-b04.rs"
    )));
    let executable_path = std::env::current_exe().context("resolve benchmark executable")?;
    let executable = fs::read(&executable_path).context("hash benchmark executable")?;
    let build = BuildSummary {
        benchmark_source_sha256: build_source_sha256,
        executable_basename: executable_path
            .file_name()
            .and_then(|name| name.to_str())
            .unwrap_or("bench-enoch-substrate-b04.exe")
            .to_owned(),
        executable_bytes: executable.len(),
        executable_sha256: hex(&Sha256::digest(&executable)),
        cargo_lock_sha256: file_sha256(
            &PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("Cargo.lock"),
        )?,
        phoenix_chunker_lib_sha256: bytes_sha256(include_bytes!(
            "../../../../rust-native/phoenix/crates/phoenix-chunker/src/lib.rs"
        )),
        phoenix_chunker_sentence_sha256: bytes_sha256(include_bytes!(
            "../../../../rust-native/phoenix/crates/phoenix-chunker/src/sentence.rs"
        )),
        phoenix_chunker_manifest_sha256: bytes_sha256(include_bytes!(
            "../../../../rust-native/phoenix/crates/phoenix-chunker/Cargo.toml"
        )),
    };

    let mut warmup_micros = Vec::with_capacity(WARMUP_RUNS);
    let mut baseline: Option<(Candidate, OutputSummary, CorrectnessSummary, String)> = None;
    for _ in 0..WARMUP_RUNS {
        let started = Instant::now();
        let candidate = build_candidate(text, &reference, &config)?;
        warmup_micros.push(elapsed_micros(started));
        let validated = validate_candidate(text, &reference, &reference_lines, &candidate)?;
        validate_correctness(&validated.1)?;
        baseline = Some((candidate, validated.0, validated.1, validated.2));
    }
    let (warm_candidate, output, correctness, fingerprint) =
        baseline.context("warmup did not produce a candidate")?;
    drop(warm_candidate);

    let mut measured_micros = Vec::with_capacity(MEASURED_RUNS);
    let mut deterministic = true;
    for _ in 0..MEASURED_RUNS {
        let started = Instant::now();
        let candidate = build_candidate(text, &reference, &config)?;
        measured_micros.push(elapsed_micros(started));
        let (trial_output, trial_correctness, trial_fingerprint) =
            validate_candidate(text, &reference, &reference_lines, &candidate)?;
        deterministic &= trial_output_equal(&trial_output, &output)
            && trial_correctness == correctness
            && trial_fingerprint == fingerprint;
        black_box(candidate);
    }
    ensure!(deterministic, "Enoch substrate output drifted across runs");

    let mut sorted = measured_micros.clone();
    sorted.sort_unstable();
    let receipt = Receipt {
        schema: "phoenix_forge_enoch_substrate_b04_v01",
        benchmark_id: "PHOENIX_FORGE_ENOCH_B04_BOOK_AWARE_SUBSTRATE",
        status: "PASS",
        claim_scope: "single-source Enoch-aware source-backed structure, sentence, and chunk construction; no comparative performance winner or semantic-quality claim",
        source: SourceSummary {
            basename: source_path
                .file_name()
                .and_then(|name| name.to_str())
                .unwrap_or("THE COMPLETE Enoch.txt")
                .to_owned(),
            bytes: source.len(),
            sha256: source_sha256,
        },
        build,
        config: ConfigSummary {
            chunk_size_bytes: config.chunk_size,
            overlap_bytes: config.overlap,
            warmup_runs: WARMUP_RUNS,
            measured_runs: MEASURED_RUNS,
            read_and_hash_included: false,
            reference_parse_included: false,
            validation_in_timed_region: false,
        },
        output,
        correctness,
        warmup_micros,
        measured_micros,
        median_micros: sorted[sorted.len() / 2],
        output_fingerprint_blake3: fingerprint,
        deterministic_output: deterministic,
        source_text_persisted: false,
        parsed_document_data_persisted: false,
    };
    write_new_json(output_path, &receipt)?;
    println!(
        "{} books={} chapters={} lines={} regions={} sentences={} chunks={} median_us={} deterministic={}",
        receipt.status,
        receipt.output.books,
        receipt.output.chapters,
        receipt.output.physical_lines,
        receipt.output.regions,
        receipt.output.sentences,
        receipt.output.chunks,
        receipt.median_micros,
        receipt.deterministic_output
    );
    Ok(())
}

fn build_candidate(
    text: &str,
    reference: &enoch_structure::Structure,
    config: &ChunkerConfig,
) -> Result<Candidate> {
    let mut candidate = Candidate {
        books: reference
            .books
            .iter()
            .map(|book| Span {
                start: book.start,
                end: book.end,
            })
            .collect(),
        chapters: reference
            .chapters
            .iter()
            .map(|chapter| Span {
                start: chapter.heading_start,
                end: chapter.end,
            })
            .collect(),
        lines: line_ranges_memchr(text),
        ..Candidate::default()
    };
    candidate.regions = build_regions(reference)?;

    for (region_index, region) in candidate.regions.iter().enumerate() {
        if !region.kind.has_body_content() {
            continue;
        }
        let region_text = &text[region.span.start..region.span.end];
        for (start, end) in split_sentence_ranges(region_text) {
            candidate.sentences.push(IndexedSpan {
                span: Span {
                    start: region.span.start + start,
                    end: region.span.start + end,
                },
                region_index,
            });
        }
        for chunk in build_chunks(region_text, config) {
            candidate.chunks.push(IndexedSpan {
                span: Span {
                    start: region.span.start + chunk.start,
                    end: region.span.start + chunk.end,
                },
                region_index,
            });
        }
    }
    Ok(candidate)
}

fn build_regions(reference: &enoch_structure::Structure) -> Result<Vec<Region>> {
    let mut regions = Vec::with_capacity(reference.chapters.len() * 2 + reference.books.len() + 1);
    if reference.preamble_bytes > 0 {
        regions.push(Region {
            span: Span {
                start: 0,
                end: reference.preamble_bytes,
            },
            kind: RegionKind::Preamble,
            book_index: None,
            chapter_index: None,
        });
    }

    for (book_index, book) in reference.books.iter().enumerate() {
        let first_chapter = reference
            .chapters
            .get(book.first_chapter)
            .context("book references a missing first chapter")?;
        if book.start < first_chapter.heading_start {
            regions.push(Region {
                span: Span {
                    start: book.start,
                    end: first_chapter.heading_start,
                },
                kind: RegionKind::BookHeader,
                book_index: Some(book_index),
                chapter_index: None,
            });
        }

        let chapter_end = book.first_chapter + book.chapter_count;
        let chapters = reference
            .chapters
            .get(book.first_chapter..chapter_end)
            .context("book chapter slice is out of bounds")?;
        for (local_index, chapter) in chapters.iter().enumerate() {
            let chapter_index = book.first_chapter + local_index;
            regions.push(Region {
                span: Span {
                    start: chapter.heading_start,
                    end: chapter.body_start,
                },
                kind: RegionKind::ChapterHeader,
                book_index: Some(book_index),
                chapter_index: Some(chapter_index),
            });
            regions.push(Region {
                span: Span {
                    start: chapter.body_start,
                    end: chapter.end,
                },
                kind: RegionKind::ChapterBody,
                book_index: Some(book_index),
                chapter_index: Some(chapter_index),
            });
        }
    }
    Ok(regions)
}

fn validate_candidate(
    text: &str,
    reference: &enoch_structure::Structure,
    reference_lines: &[Span],
    candidate: &Candidate,
) -> Result<(OutputSummary, CorrectnessSummary, String)> {
    let line_ranges_are_utf8_valid = candidate.lines.iter().all(|line| valid_span(text, *line))
        && reference_lines.iter().all(|line| valid_span(text, *line));
    let line_ranges_cover_source = contiguous_cover(&candidate.lines, text.len());
    let line_scanners_agree = candidate.lines == reference_lines;
    let book_ranges_match_reference = candidate.books.len() == reference.books.len()
        && candidate
            .books
            .iter()
            .zip(&reference.books)
            .all(|(actual, expected)| actual.start == expected.start && actual.end == expected.end);
    let chapter_ranges_match_reference = candidate.chapters.len() == reference.chapters.len()
        && candidate
            .chapters
            .iter()
            .zip(&reference.chapters)
            .all(|(actual, expected)| {
                actual.start == expected.heading_start && actual.end == expected.end
            });
    let regions_partition_source = candidate.regions.first().is_some_and(|r| r.span.start == 0)
        && candidate
            .regions
            .last()
            .is_some_and(|r| r.span.end == text.len())
        && candidate
            .regions
            .windows(2)
            .all(|pair| pair[0].span.end == pair[1].span.start)
        && candidate
            .regions
            .iter()
            .all(|region| valid_span(text, region.span));
    let sentence_ranges_are_utf8_valid_and_region_bounded = candidate
        .sentences
        .iter()
        .all(|sentence| span_in_region(text, candidate, sentence));
    let chunks_are_utf8_valid_and_region_bounded = candidate
        .chunks
        .iter()
        .all(|chunk| span_in_region(text, candidate, chunk));
    let every_sentence_is_covered_by_a_chunk = candidate.sentences.iter().all(|sentence| {
        candidate.chunks.iter().any(|chunk| {
            sentence.region_index == chunk.region_index
                && sentence.span.start >= chunk.span.start
                && sentence.span.end <= chunk.span.end
        })
    });
    let correctness = CorrectnessSummary {
        independent_book_parser_agrees: true,
        line_scanners_agree,
        line_ranges_cover_source,
        line_ranges_are_utf8_valid,
        book_ranges_match_reference,
        chapter_ranges_match_reference,
        regions_partition_source,
        sentence_ranges_are_utf8_valid_and_region_bounded,
        chunks_are_utf8_valid_and_region_bounded,
        every_sentence_is_covered_by_a_chunk,
    };

    let mut blank_lines = 0;
    let mut max_chunk_bytes = 0;
    let mut total_chunk_bytes = 0_u64;
    let mut hasher = Hasher::new();
    hasher.update(b"phoenix-forge/enoch-book-aware-substrate/v1\0");
    for book in &candidate.books {
        hash_span(&mut hasher, text, *book, 0);
    }
    for chapter in &candidate.chapters {
        hash_span(&mut hasher, text, *chapter, 1);
    }
    for region in &candidate.regions {
        hasher.update(&[region.kind.tag()]);
        hash_usize(&mut hasher, region.book_index.unwrap_or(usize::MAX));
        hash_usize(&mut hasher, region.chapter_index.unwrap_or(usize::MAX));
        hash_span(&mut hasher, text, region.span, 2);
    }
    for line in &candidate.lines {
        blank_lines += usize::from(text[line.start..line.end].trim().is_empty());
        hash_span(&mut hasher, text, *line, 3);
    }
    for sentence in &candidate.sentences {
        hash_usize(&mut hasher, sentence.region_index);
        hash_span(&mut hasher, text, sentence.span, 4);
    }
    for chunk in &candidate.chunks {
        let length = chunk.span.end - chunk.span.start;
        total_chunk_bytes = total_chunk_bytes.saturating_add(length as u64);
        max_chunk_bytes = max_chunk_bytes.max(length);
        hash_usize(&mut hasher, chunk.region_index);
        hash_span(&mut hasher, text, chunk.span, 5);
    }

    let output = OutputSummary {
        books: candidate.books.len(),
        chapters: candidate.chapters.len(),
        physical_lines: candidate.lines.len(),
        blank_lines,
        regions: candidate.regions.len(),
        preamble_regions: count_regions(candidate, RegionKind::Preamble),
        book_header_regions: count_regions(candidate, RegionKind::BookHeader),
        chapter_header_regions: count_regions(candidate, RegionKind::ChapterHeader),
        chapter_body_regions: count_regions(candidate, RegionKind::ChapterBody),
        sentences: candidate.sentences.len(),
        chunks: candidate.chunks.len(),
        total_chunk_bytes,
        maximum_chunk_bytes: max_chunk_bytes,
    };
    Ok((output, correctness, hasher.finalize().to_hex().to_string()))
}

fn validate_correctness(correctness: &CorrectnessSummary) -> Result<()> {
    ensure!(
        correctness.independent_book_parser_agrees,
        "independent book parser mismatch"
    );
    ensure!(correctness.line_scanners_agree, "line scanners disagree");
    ensure!(
        correctness.line_ranges_cover_source,
        "line ranges leave a gap"
    );
    ensure!(
        correctness.line_ranges_are_utf8_valid,
        "line range splits UTF-8"
    );
    ensure!(
        correctness.book_ranges_match_reference,
        "book ranges differ from reference parser"
    );
    ensure!(
        correctness.chapter_ranges_match_reference,
        "chapter ranges differ from reference parser"
    );
    ensure!(
        correctness.regions_partition_source,
        "structural regions do not exactly partition source"
    );
    ensure!(
        correctness.sentence_ranges_are_utf8_valid_and_region_bounded,
        "sentence range is invalid or crosses a structural region"
    );
    ensure!(
        correctness.chunks_are_utf8_valid_and_region_bounded,
        "chunk range is invalid or crosses a structural region"
    );
    ensure!(
        correctness.every_sentence_is_covered_by_a_chunk,
        "a sentence is not covered by a chunk in its own region"
    );
    Ok(())
}

fn line_ranges_memchr(text: &str) -> Vec<Span> {
    let mut ranges = Vec::new();
    let mut start = 0;
    for newline in memchr::memchr_iter(b'\n', text.as_bytes()) {
        ranges.push(Span {
            start,
            end: newline + 1,
        });
        start = newline + 1;
    }
    if start < text.len() {
        ranges.push(Span {
            start,
            end: text.len(),
        });
    }
    ranges
}

fn line_ranges_reference(text: &str) -> Vec<Span> {
    let mut ranges = Vec::new();
    let mut start = 0;
    for line in text.split_inclusive('\n') {
        let end = start + line.len();
        ranges.push(Span { start, end });
        start = end;
    }
    ranges
}

fn span_in_region(text: &str, candidate: &Candidate, span: &IndexedSpan) -> bool {
    candidate
        .regions
        .get(span.region_index)
        .is_some_and(|region| {
            span.span.start >= region.span.start
                && span.span.end <= region.span.end
                && valid_span(text, span.span)
        })
}

fn valid_span(text: &str, span: Span) -> bool {
    span.start < span.end
        && span.end <= text.len()
        && text.is_char_boundary(span.start)
        && text.is_char_boundary(span.end)
}

fn contiguous_cover(ranges: &[Span], source_len: usize) -> bool {
    ranges.first().is_some_and(|range| range.start == 0)
        && ranges.last().is_some_and(|range| range.end == source_len)
        && ranges.windows(2).all(|pair| pair[0].end == pair[1].start)
}

fn hash_span(hasher: &mut Hasher, text: &str, span: Span, kind: u8) {
    hasher.update(&[kind]);
    hash_usize(hasher, span.start);
    hash_usize(hasher, span.end);
    hasher.update(&text.as_bytes()[span.start..span.end]);
}

fn hash_usize(hasher: &mut Hasher, value: usize) {
    hasher.update(&(value as u64).to_le_bytes());
}

fn count_regions(candidate: &Candidate, kind: RegionKind) -> usize {
    candidate
        .regions
        .iter()
        .filter(|region| region.kind == kind)
        .count()
}

fn trial_output_equal(left: &OutputSummary, right: &OutputSummary) -> bool {
    left == right
}

fn file_sha256(path: &std::path::Path) -> Result<String> {
    let bytes = fs::read(path).with_context(|| format!("read build input {}", path.display()))?;
    Ok(bytes_sha256(&bytes))
}

fn bytes_sha256(bytes: &[u8]) -> String {
    hex(&Sha256::digest(bytes))
}

fn elapsed_micros(started: Instant) -> u64 {
    started.elapsed().as_micros().min(u64::MAX as u128) as u64
}

fn hex(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut output = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        output.push(HEX[(byte >> 4) as usize] as char);
        output.push(HEX[(byte & 0x0f) as usize] as char);
    }
    output
}

fn write_new_json<T: Serialize>(path: &PathBuf, value: &T) -> Result<()> {
    let parent = path
        .parent()
        .context("receipt path has no parent directory")?;
    fs::create_dir_all(parent)?;
    let mut output = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(path)
        .context("refusing to overwrite an existing receipt")?;
    serde_json::to_writer_pretty(&mut output, value)?;
    output.write_all(b"\n")?;
    output.flush()?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{
        build_regions, contiguous_cover, line_ranges_memchr, line_ranges_reference, valid_span,
        Span,
    };
    use crate::enoch_structure;

    #[test]
    fn memchr_and_reference_line_ranges_match_utf8_crlf_and_final_tail() {
        let text = "Book 1: Café\r\nChapter 1\r\nVerse one.\nLast line";
        let fast = line_ranges_memchr(text);
        let reference = line_ranges_reference(text);
        assert_eq!(fast, reference);
        assert!(contiguous_cover(&fast, text.len()));
        assert!(fast
            .iter()
            .all(|span| { text.is_char_boundary(span.start) && text.is_char_boundary(span.end) }));
    }

    #[test]
    fn book_and_chapter_regions_partition_source_without_crossing() {
        let text = "Contents\nBook 1: First\nChapter 1\nAlpha.\nChapter 2\nBeta.\nBook 2: Second\nChapter 1\nGamma.";
        let structure = enoch_structure::parse_reference(text).unwrap();
        let regions = build_regions(&structure).unwrap();
        let spans: Vec<_> = regions.iter().map(|region| region.span).collect();
        assert!(contiguous_cover(&spans, text.len()));
        assert_eq!(structure.books.len(), 2);
        assert_eq!(structure.chapters.len(), 3);
    }

    #[test]
    fn utf8_span_checks_reject_empty_ranges() {
        let text = "Café";
        assert!(valid_span(text, Span { start: 0, end: 5 }));
        assert!(valid_span(text, Span { start: 3, end: 5 }));
        assert!(!valid_span(text, Span { start: 4, end: 5 }));
        assert!(!valid_span(text, Span { start: 2, end: 2 }));
    }
}
