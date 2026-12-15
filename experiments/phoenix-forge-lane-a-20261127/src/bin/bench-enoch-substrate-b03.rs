use anyhow::{ensure, Context, Result};
use blake3::Hasher;
use phoenix_chunker_native::{build_structural_substrate, ChunkerConfig, StructuralSubstrate};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::{
    fs::{self, OpenOptions},
    hint::black_box,
    io::Write,
    path::PathBuf,
    time::Instant,
};

#[allow(dead_code)]
#[path = "../enoch_structure.rs"]
mod enoch_structure;

const SOURCE_BYTES: usize = 329_220;
const SOURCE_SHA256: &str = "1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df";
const EXPECTED_BOOKS: usize = 5;
const EXPECTED_CHAPTERS: usize = 25;
const WARMUP_RUNS: usize = 1;
const MEASURED_RUNS: usize = 3;
const CHUNKER_STRUCTURAL_SOURCE: &[u8] =
    include_bytes!("../../../../rust-native/phoenix/crates/phoenix-chunker/src/structural.rs");
const CHUNKER_SENTENCE_SOURCE: &[u8] =
    include_bytes!("../../../../rust-native/phoenix/crates/phoenix-chunker/src/sentence.rs");
const CHUNKER_LIB_SOURCE: &[u8] =
    include_bytes!("../../../../rust-native/phoenix/crates/phoenix-chunker/src/lib.rs");
const CHUNKER_MANIFEST: &[u8] =
    include_bytes!("../../../../rust-native/phoenix/crates/phoenix-chunker/Cargo.toml");

fn invalid(message: impl Into<String>) -> anyhow::Error {
    anyhow::anyhow!(message.into())
}

#[derive(Serialize)]
struct Receipt {
    schema: &'static str,
    benchmark_id: &'static str,
    status: &'static str,
    claim_scope: &'static str,
    benchmark: BuildSummary,
    source: SourceSummary,
    chunker: ChunkerSummary,
    correctness: CorrectnessSummary,
    warmup_micros: u64,
    measured_micros: Vec<u64>,
    median_micros: u64,
    output_fingerprint_blake3: String,
    deterministic_output: bool,
}

#[derive(Serialize)]
struct FailureReceipt {
    schema: &'static str,
    benchmark_id: &'static str,
    status: &'static str,
    failure_stage: &'static str,
    failure_message: String,
    benchmark: BuildSummary,
    source: SourceSummary,
    chunker: ChunkerSummary,
    correctness: CorrectnessSummary,
    structural_output_fingerprint_blake3: String,
    warmup_micros: u64,
    measured_runs: usize,
    parsed_document_data_persisted: bool,
}

#[derive(Serialize)]
struct BuildSummary {
    benchmark_source_sha256: String,
    chunker_structural_source_sha256: String,
    chunker_sentence_source_sha256: String,
    chunker_library_source_sha256: String,
    chunker_manifest_sha256: String,
    cargo_lock_sha256: String,
    executable_basename: String,
    executable_bytes: usize,
    executable_sha256: String,
}

#[derive(Serialize)]
struct SourceSummary {
    basename: String,
    bytes: usize,
    sha256: String,
    source_text_persisted: bool,
    parsed_document_data_persisted: bool,
}

#[derive(Serialize)]
struct ChunkerSummary {
    implementation: &'static str,
    chunk_size_bytes: usize,
    overlap_bytes: usize,
    books: usize,
    chapters: usize,
    paragraphs: usize,
    sentences: usize,
    base_chunks: usize,
    total_chunk_bytes: u64,
    maximum_chunk_bytes: usize,
}

#[derive(Clone, Serialize, PartialEq, Eq)]
struct CorrectnessSummary {
    all_ranges_valid_utf8: bool,
    all_content_hashes_match_source: bool,
    chapter_count_matches_enoch_reference: bool,
    chapter_starts_match_enoch_reference: bool,
    chapter_ends_match_enoch_reference: bool,
    all_chapter_titles_nonempty: bool,
    paragraph_and_sentence_chapter_membership_matches_ranges: bool,
    paragraphs_outside_enoch_chapters: usize,
    paragraphs_crossing_enoch_chapters: usize,
    sentences_outside_enoch_chapters: usize,
    sentences_crossing_enoch_chapters: usize,
    every_sentence_reached_by_chunk: bool,
    source_text_not_persisted: bool,
}

fn main() -> Result<()> {
    let args: Vec<_> = std::env::args_os().skip(1).map(PathBuf::from).collect();
    ensure!(
        args.len() == 2,
        "usage: bench-enoch-substrate-b03 SOURCE OUTPUT_JSON"
    );
    let source_path = &args[0];
    let output_path = &args[1];
    ensure!(source_path.is_file(), "selected Enoch source is missing");
    let source = fs::read(source_path).context("read frozen Enoch source")?;
    ensure!(source.len() == SOURCE_BYTES, "source byte count changed");
    let source_sha256 = hex(&Sha256::digest(&source));
    ensure!(source_sha256 == SOURCE_SHA256, "source SHA-256 changed");
    let text = std::str::from_utf8(&source).context("source is not valid UTF-8")?;

    let executable_path = std::env::current_exe().context("resolve benchmark executable")?;
    let executable = fs::read(&executable_path).context("hash benchmark executable")?;
    let executable_sha256 = hex(&Sha256::digest(&executable));
    let benchmark_source_sha256 = hex(&Sha256::digest(include_bytes!(
        "bench-enoch-substrate-b03.rs"
    )));
    let manifest_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let cargo_lock =
        fs::read(manifest_dir.join("Cargo.lock")).context("read lockfile for benchmark binding")?;

    let reference = enoch_structure::parse_reference(text)?;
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
    let mut warmup_micros = Vec::with_capacity(WARMUP_RUNS);
    let mut baseline: Option<(ChunkerSummary, CorrectnessSummary, String)> = None;
    for _ in 0..WARMUP_RUNS {
        let started = Instant::now();
        let substrate = build_structural_substrate(text, &config);
        let elapsed = elapsed_micros(started);
        warmup_micros.push(elapsed);
        let validated = validate_output(text, &reference, &substrate)?;
        if let Err(error) = validate_correctness(&validated.1) {
            let failure = FailureReceipt {
                schema: "phoenix_forge_enoch_substrate_b03_failure_v01",
                benchmark_id: "PHOENIX_FORGE_ENOCH_B03_STRUCTURAL_SUBSTRATE",
                status: "FAIL",
                failure_stage: "structural_validation",
                failure_message: error.to_string(),
                benchmark: BuildSummary {
                    benchmark_source_sha256: benchmark_source_sha256.clone(),
                    chunker_structural_source_sha256: hex(&Sha256::digest(
                        CHUNKER_STRUCTURAL_SOURCE,
                    )),
                    chunker_sentence_source_sha256: hex(&Sha256::digest(CHUNKER_SENTENCE_SOURCE)),
                    chunker_library_source_sha256: hex(&Sha256::digest(CHUNKER_LIB_SOURCE)),
                    chunker_manifest_sha256: hex(&Sha256::digest(CHUNKER_MANIFEST)),
                    cargo_lock_sha256: hex(&Sha256::digest(&cargo_lock)),
                    executable_basename: executable_path
                        .file_name()
                        .and_then(|name| name.to_str())
                        .unwrap_or("bench-enoch-substrate-b03.exe")
                        .to_owned(),
                    executable_bytes: executable.len(),
                    executable_sha256: executable_sha256.clone(),
                },
                source: SourceSummary {
                    basename: source_path
                        .file_name()
                        .and_then(|name| name.to_str())
                        .unwrap_or("THE COMPLETE Enoch.txt")
                        .to_owned(),
                    bytes: source.len(),
                    sha256: source_sha256.clone(),
                    source_text_persisted: false,
                    parsed_document_data_persisted: false,
                },
                chunker: validated.0,
                correctness: validated.1,
                structural_output_fingerprint_blake3: validated.2,
                warmup_micros: elapsed,
                measured_runs: 0,
                parsed_document_data_persisted: false,
            };
            write_new_json(output_path, &failure)?;
            return Err(error);
        }
        baseline = Some(validated);
        black_box(substrate);
    }
    let warmup_micros = warmup_micros.into_iter().max().unwrap_or_default();
    let (summary, correctness, fingerprint) = baseline.context("no warmup result")?;

    let mut measured_micros = Vec::with_capacity(MEASURED_RUNS);
    let mut deterministic = true;
    for _ in 0..MEASURED_RUNS {
        let started = Instant::now();
        let substrate = build_structural_substrate(text, &config);
        let elapsed = elapsed_micros(started);
        let (_, trial_correctness, trial_fingerprint) =
            validate_output(text, &reference, &substrate)?;
        deterministic &= trial_fingerprint == fingerprint && trial_correctness == correctness;
        measured_micros.push(elapsed);
        black_box(substrate);
    }
    ensure!(
        deterministic,
        "structural substrate changed across measured runs"
    );
    let mut sorted = measured_micros.clone();
    sorted.sort_unstable();
    let median_micros = sorted[sorted.len() / 2];

    let receipt = Receipt {
        schema: "phoenix_forge_enoch_substrate_b03_v01",
        benchmark_id: "PHOENIX_FORGE_ENOCH_B03_STRUCTURAL_SUBSTRATE",
        status: "PASS",
        claim_scope: "single-source existing structural chunker correctness and latency; not semantic-quality or corpus-scale qualification",
        benchmark: BuildSummary {
            benchmark_source_sha256,
            chunker_structural_source_sha256: hex(&Sha256::digest(CHUNKER_STRUCTURAL_SOURCE)),
            chunker_sentence_source_sha256: hex(&Sha256::digest(CHUNKER_SENTENCE_SOURCE)),
            chunker_library_source_sha256: hex(&Sha256::digest(CHUNKER_LIB_SOURCE)),
            chunker_manifest_sha256: hex(&Sha256::digest(CHUNKER_MANIFEST)),
            cargo_lock_sha256: hex(&Sha256::digest(&cargo_lock)),
            executable_basename: executable_path
                .file_name()
                .and_then(|name| name.to_str())
                .unwrap_or("bench-enoch-substrate-b03.exe")
                .to_owned(),
            executable_bytes: executable.len(),
            executable_sha256,
        },
        source: SourceSummary {
            basename: source_path
                .file_name()
                .and_then(|name| name.to_str())
                .unwrap_or("THE COMPLETE Enoch.txt")
                .to_owned(),
            bytes: source.len(),
            sha256: source_sha256,
            source_text_persisted: false,
            parsed_document_data_persisted: false,
        },
        chunker: summary,
        correctness,
        warmup_micros,
        measured_micros: measured_micros.clone(),
        median_micros,
        output_fingerprint_blake3: fingerprint,
        deterministic_output: deterministic,
    };

    write_new_json(output_path, &receipt)?;
    println!(
        "{} chapters={} paragraphs={} sentences={} chunks={} warmup_us={} median_us={} deterministic={} all_ranges_valid={}",
        receipt.status,
        receipt.chunker.chapters,
        receipt.chunker.paragraphs,
        receipt.chunker.sentences,
        receipt.chunker.base_chunks,
        receipt.warmup_micros,
        receipt.median_micros,
        receipt.deterministic_output,
        receipt.correctness.all_ranges_valid_utf8
    );
    Ok(())
}

fn validate_output(
    text: &str,
    reference: &enoch_structure::Structure,
    substrate: &StructuralSubstrate,
) -> Result<(ChunkerSummary, CorrectnessSummary, String)> {
    let all_ranges_valid_utf8 = substrate.base_chunks.iter().all(|chunk| {
        valid_range(text, chunk.start, chunk.end)
            && chunk.sentence_start <= chunk.sentence_end
            && chunk.sentence_end <= substrate.sentences.len()
            && chunk.paragraph_start <= chunk.paragraph_end
            && chunk.paragraph_end <= substrate.paragraphs.len()
            && chunk
                .chapter_index
                .is_none_or(|index| index < substrate.chapters.len())
    }) && substrate.sentences.iter().all(|span| {
        valid_range(text, span.start, span.end)
            && span.paragraph_index < substrate.paragraphs.len()
            && span.chapter_index < substrate.chapters.len()
    }) && substrate.paragraphs.iter().all(|span| {
        valid_range(text, span.start, span.end)
            && span.chapter_index < substrate.chapters.len()
            && span.sentence_start <= span.sentence_end
            && span.sentence_end <= substrate.sentences.len()
    }) && substrate.chapters.iter().all(|span| {
        valid_range(text, span.start, span.end)
            && span.paragraph_start <= span.paragraph_end
            && span.paragraph_end <= substrate.paragraphs.len()
            && span.sentence_start <= span.sentence_end
            && span.sentence_end <= substrate.sentences.len()
    });
    ensure!(
        all_ranges_valid_utf8,
        "structural chunker returned an invalid range or membership"
    );

    let all_content_hashes_match_source = substrate
        .base_chunks
        .iter()
        .all(|chunk| fnv64(&text.as_bytes()[chunk.start..chunk.end]) == chunk.content_hash)
        && substrate
            .sentences
            .iter()
            .all(|span| fnv64(&text.as_bytes()[span.start..span.end]) == span.content_hash)
        && substrate
            .paragraphs
            .iter()
            .all(|span| fnv64(&text.as_bytes()[span.start..span.end]) == span.content_hash)
        && substrate
            .chapters
            .iter()
            .all(|span| fnv64(&text.as_bytes()[span.start..span.end]) == span.content_hash);

    let chapter_count_matches_enoch_reference =
        substrate.chapters.len() == reference.chapters.len();
    let chapter_starts_match_enoch_reference = chapter_count_matches_enoch_reference
        && substrate
            .chapters
            .iter()
            .zip(&reference.chapters)
            .all(|(actual, expected)| actual.start == expected.heading_start);
    let chapter_ends_match_enoch_reference = chapter_count_matches_enoch_reference
        && substrate
            .chapters
            .iter()
            .zip(&reference.chapters)
            .all(|(actual, expected)| {
                actual.end <= expected.end
                    && text
                        .get(actual.end..expected.end)
                        .is_some_and(|suffix| suffix.trim().is_empty())
            });
    let all_chapter_titles_nonempty = substrate
        .chapters
        .iter()
        .all(|chapter| !chapter.title.trim().is_empty());
    let paragraph_and_sentence_chapter_membership_matches_ranges = substrate
        .chapters
        .iter()
        .enumerate()
        .all(|(chapter_index, chapter)| {
            substrate.paragraphs[chapter.paragraph_start..chapter.paragraph_end]
                .iter()
                .all(|paragraph| {
                    paragraph.chapter_index == chapter_index
                        && paragraph.start >= chapter.start
                        && paragraph.end <= chapter.end
                })
                && substrate.sentences[chapter.sentence_start..chapter.sentence_end]
                    .iter()
                    .all(|sentence| {
                        sentence.chapter_index == chapter_index
                            && sentence.start >= chapter.start
                            && sentence.end <= chapter.end
                    })
        });
    let mut paragraphs_outside_enoch_chapters = 0;
    let mut paragraphs_crossing_enoch_chapters = 0;
    for paragraph in &substrate.paragraphs {
        let (outside, crossing) =
            classify_range(paragraph.start, paragraph.end, &reference.chapters);
        paragraphs_outside_enoch_chapters += usize::from(outside);
        paragraphs_crossing_enoch_chapters += usize::from(crossing);
    }
    let mut sentences_outside_enoch_chapters = 0;
    let mut sentences_crossing_enoch_chapters = 0;
    for sentence in &substrate.sentences {
        let (outside, crossing) = classify_range(sentence.start, sentence.end, &reference.chapters);
        sentences_outside_enoch_chapters += usize::from(outside);
        sentences_crossing_enoch_chapters += usize::from(crossing);
    }
    let every_sentence_reached_by_chunk = substrate.sentences.iter().all(|sentence| {
        substrate
            .base_chunks
            .iter()
            .any(|chunk| sentence.start >= chunk.start && sentence.end <= chunk.end)
    });

    let mut total_chunk_bytes = 0_u64;
    let mut maximum_chunk_bytes = 0;
    let mut hasher = Hasher::new();
    hasher.update(b"phoenix-forge/enoch-structural-substrate/v1\0");
    for chunk in &substrate.base_chunks {
        let length = chunk.end - chunk.start;
        total_chunk_bytes = total_chunk_bytes.saturating_add(length as u64);
        maximum_chunk_bytes = maximum_chunk_bytes.max(length);
        hash_usize(&mut hasher, chunk.start);
        hash_usize(&mut hasher, chunk.end);
        hash_usize(&mut hasher, chunk.sentence_start);
        hash_usize(&mut hasher, chunk.sentence_end);
        hash_usize(&mut hasher, chunk.paragraph_start);
        hash_usize(&mut hasher, chunk.paragraph_end);
        hash_usize(&mut hasher, chunk.chapter_index.unwrap_or(usize::MAX));
        hash_usize(&mut hasher, chunk.token_count);
        hasher.update(&chunk.content_hash.to_le_bytes());
        hash_dialogue_hint(&mut hasher, chunk.dialogue_hint);
    }
    for span in &substrate.sentences {
        hash_usize(&mut hasher, span.start);
        hash_usize(&mut hasher, span.end);
        hash_usize(&mut hasher, span.paragraph_index);
        hash_usize(&mut hasher, span.chapter_index);
        hash_usize(&mut hasher, span.token_count);
        hasher.update(&span.content_hash.to_le_bytes());
        hash_sentence_quality(&mut hasher, span.quality);
        hash_dialogue_hint(&mut hasher, span.dialogue_hint);
    }
    for span in &substrate.paragraphs {
        hash_usize(&mut hasher, span.start);
        hash_usize(&mut hasher, span.end);
        hash_usize(&mut hasher, span.chapter_index);
        hash_usize(&mut hasher, span.sentence_start);
        hash_usize(&mut hasher, span.sentence_end);
        hash_usize(&mut hasher, span.token_count);
        hasher.update(&span.content_hash.to_le_bytes());
        hash_dialogue_hint(&mut hasher, span.dialogue_hint);
    }
    for span in &substrate.chapters {
        hash_usize(&mut hasher, span.start);
        hash_usize(&mut hasher, span.end);
        hash_usize(&mut hasher, span.paragraph_start);
        hash_usize(&mut hasher, span.paragraph_end);
        hash_usize(&mut hasher, span.sentence_start);
        hash_usize(&mut hasher, span.sentence_end);
        hash_usize(&mut hasher, span.token_count);
        hasher.update(&span.content_hash.to_le_bytes());
        hasher.update(&(span.title.len() as u64).to_le_bytes());
        hasher.update(span.title.as_bytes());
    }

    Ok((
        ChunkerSummary {
            implementation: "phoenix-chunker::build_structural_substrate",
            chunk_size_bytes: 500,
            overlap_bytes: 100,
            books: reference.books.len(),
            chapters: substrate.chapters.len(),
            paragraphs: substrate.paragraphs.len(),
            sentences: substrate.sentences.len(),
            base_chunks: substrate.base_chunks.len(),
            total_chunk_bytes,
            maximum_chunk_bytes,
        },
        CorrectnessSummary {
            all_ranges_valid_utf8,
            all_content_hashes_match_source,
            chapter_count_matches_enoch_reference,
            chapter_starts_match_enoch_reference,
            chapter_ends_match_enoch_reference,
            all_chapter_titles_nonempty,
            paragraph_and_sentence_chapter_membership_matches_ranges,
            paragraphs_outside_enoch_chapters,
            paragraphs_crossing_enoch_chapters,
            sentences_outside_enoch_chapters,
            sentences_crossing_enoch_chapters,
            every_sentence_reached_by_chunk,
            source_text_not_persisted: true,
        },
        hasher.finalize().to_hex().to_string(),
    ))
}

fn validate_correctness(correctness: &CorrectnessSummary) -> Result<()> {
    ensure!(correctness.all_ranges_valid_utf8, "invalid UTF-8 range");
    ensure!(
        correctness.all_content_hashes_match_source,
        "content hash mismatch"
    );
    ensure!(
        correctness.chapter_count_matches_enoch_reference
            && correctness.chapter_starts_match_enoch_reference
            && correctness.chapter_ends_match_enoch_reference,
        "structural chapter boundary mismatch: count={} starts={} ends={}; paragraphs outside/crossing={}/{}; sentences outside/crossing={}/{}",
        correctness.chapter_count_matches_enoch_reference,
        correctness.chapter_starts_match_enoch_reference,
        correctness.chapter_ends_match_enoch_reference,
        correctness.paragraphs_outside_enoch_chapters,
        correctness.paragraphs_crossing_enoch_chapters,
        correctness.sentences_outside_enoch_chapters,
        correctness.sentences_crossing_enoch_chapters
    );
    ensure!(
        correctness.paragraph_and_sentence_chapter_membership_matches_ranges,
        "paragraph or sentence chapter membership is inconsistent"
    );
    ensure!(
        correctness.all_chapter_titles_nonempty,
        "a structural chapter title is empty"
    );
    ensure!(
        correctness.every_sentence_reached_by_chunk,
        "a sentence was not chunked"
    );
    Ok(())
}

fn valid_range(text: &str, start: usize, end: usize) -> bool {
    start < end && end <= text.len() && text.is_char_boundary(start) && text.is_char_boundary(end)
}

fn classify_range(
    start: usize,
    end: usize,
    chapters: &[enoch_structure::ChapterSpan],
) -> (bool, bool) {
    let contained = chapters
        .iter()
        .any(|chapter| start >= chapter.heading_start && end <= chapter.end);
    let overlaps = chapters
        .iter()
        .any(|chapter| start < chapter.end && chapter.heading_start < end);
    (!contained && !overlaps, !contained && overlaps)
}

fn fnv64(bytes: &[u8]) -> u64 {
    let mut hash = 0xcbf29ce484222325_u64;
    for byte in bytes {
        hash ^= u64::from(*byte);
        hash = hash.wrapping_mul(0x100000001b3);
    }
    hash
}

fn hash_usize(hasher: &mut Hasher, value: usize) {
    hasher.update(&(value as u64).to_le_bytes());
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

fn hash_dialogue_hint(hasher: &mut Hasher, hint: phoenix_chunker_native::DialogueBoundaryHint) {
    use phoenix_chunker_native::DialogueBoundaryHint;
    let tag: u8 = match hint {
        DialogueBoundaryHint::None => 0,
        DialogueBoundaryHint::OpensQuote => 1,
        DialogueBoundaryHint::ClosesQuote => 2,
        DialogueBoundaryHint::QuotedSentence => 3,
        DialogueBoundaryHint::DialogueLine => 4,
    };
    hasher.update(&[tag]);
}

fn hash_sentence_quality(hasher: &mut Hasher, quality: phoenix_chunker_native::SentenceQuality) {
    use phoenix_chunker_native::SentenceQuality;
    let tag: u8 = match quality {
        SentenceQuality::Empty => 0,
        SentenceQuality::Fragment => 1,
        SentenceQuality::Complete => 2,
        SentenceQuality::RunOn => 3,
        SentenceQuality::NoTerminalPunctuation => 4,
    };
    hasher.update(&[tag]);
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
