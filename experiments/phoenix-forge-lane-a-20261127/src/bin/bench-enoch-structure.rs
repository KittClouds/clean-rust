use anyhow::{bail, ensure, Context, Result};
use blake3::Hasher;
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
const WARMUP_PAIRS: usize = 5;
const MEASURED_PAIRS: usize = 251;
const BOOTSTRAP_RESAMPLES: usize = 10_000;
const WIN_THRESHOLD_PERCENT: f64 = 5.0;

type ParseResult<T> = Result<T>;

fn invalid(message: impl Into<String>) -> anyhow::Error {
    anyhow::anyhow!(message.into())
}

#[derive(Serialize)]
struct CandidateSummary {
    name: &'static str,
    median_ns: u64,
    p95_ns: u64,
    min_ns: u64,
    max_ns: u64,
}

#[derive(Serialize)]
struct Receipt {
    schema: &'static str,
    benchmark_id: &'static str,
    status: &'static str,
    claim_scope: &'static str,
    benchmark: BuildSummary,
    source: SourceSummary,
    operation: &'static str,
    structure: StructureSummary,
    correctness: CorrectnessSummary,
    reference: CandidateSummary,
    candidate: CandidateSummary,
    paired_candidate_speedups_percent: Vec<f64>,
    median_candidate_speedup_percent: f64,
    paired_bootstrap_95_percent_interval: [f64; 2],
    bootstrap_resamples: usize,
    winner: &'static str,
    winner_rule: &'static str,
}

#[derive(Serialize)]
struct BuildSummary {
    benchmark_source_sha256: String,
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
struct StructureSummary {
    books: usize,
    chapters: usize,
    physical_lines: usize,
    preamble_bytes: usize,
    source_bytes_covered: usize,
    fingerprint_blake3: String,
}

#[derive(Serialize)]
struct CorrectnessSummary {
    exact_structure_parity_all_trials: bool,
    source_ranges_valid: bool,
    all_book_ranges_contiguous: bool,
    every_book_chapter_range_contiguous: bool,
}

fn main() -> Result<()> {
    let args: Vec<_> = std::env::args_os().skip(1).map(PathBuf::from).collect();
    if args.len() != 2 {
        bail!("usage: bench-enoch-structure SOURCE OUTPUT_JSON");
    }
    let source_path = &args[0];
    let output_path = &args[1];
    ensure!(source_path.is_file(), "selected Enoch source is missing");
    let source = fs::read(source_path).context("read frozen Enoch source")?;
    ensure!(source.len() == SOURCE_BYTES, "source byte count changed");
    let source_sha256 = hex(&Sha256::digest(&source));
    ensure!(source_sha256 == SOURCE_SHA256, "source SHA-256 changed");
    let text = std::str::from_utf8(&source).context("source is not valid UTF-8")?;
    let executable_path = std::env::current_exe().context("resolve benchmark executable")?;
    let executable = fs::read(&executable_path).context("read benchmark executable for hash")?;
    let executable_sha256 = hex(&Sha256::digest(&executable));
    let benchmark_source_sha256 = hex(&Sha256::digest(include_bytes!("bench-enoch-structure.rs")));

    let reference_structure = enoch_structure::parse_reference(text)?;
    let candidate_structure = enoch_structure::parse_memchr(text)?;
    ensure!(
        reference_structure == candidate_structure,
        "reference and memchr structures differ before timing"
    );
    ensure!(
        reference_structure.books.len() == EXPECTED_BOOKS
            && reference_structure.chapters.len() == EXPECTED_CHAPTERS,
        "the frozen Enoch structure count changed"
    );
    enoch_structure::validate_structure(text, &reference_structure)?;
    let source_ranges_valid = validate_utf8_ranges(text, &reference_structure);
    ensure!(
        source_ranges_valid,
        "a parsed range is not a valid UTF-8 boundary"
    );
    let all_book_ranges_contiguous = validate_book_coverage(text.len(), &reference_structure);
    ensure!(
        all_book_ranges_contiguous,
        "book ranges do not cover the source tail"
    );
    let every_book_chapter_range_contiguous = validate_chapter_coverage(&reference_structure);
    ensure!(
        every_book_chapter_range_contiguous,
        "chapter ranges do not cover their books"
    );
    let fingerprint = structure_fingerprint(&reference_structure);

    let mut warmup_equal = true;
    for pair in 0..WARMUP_PAIRS {
        let order = pair_order(pair);
        for candidate in order {
            let parsed = parse_candidate(candidate, text)?;
            warmup_equal &= parsed == reference_structure;
            black_box(parsed);
        }
    }
    ensure!(warmup_equal, "warmup structure parity failed");

    let mut reference_ns = Vec::with_capacity(MEASURED_PAIRS);
    let mut candidate_ns = Vec::with_capacity(MEASURED_PAIRS);
    let mut exact_parity = true;
    for pair in 0..MEASURED_PAIRS {
        for which in pair_order(pair) {
            let started = Instant::now();
            let parsed = parse_candidate(which, text)?;
            let elapsed = started.elapsed().as_nanos().min(u64::MAX as u128) as u64;
            exact_parity &= parsed == reference_structure;
            black_box(&parsed);
            if which == 0 {
                reference_ns.push(elapsed);
            } else {
                candidate_ns.push(elapsed);
            }
        }
    }
    ensure!(
        exact_parity,
        "exact structure parity failed during measured trials"
    );

    let speedups: Vec<f64> = reference_ns
        .iter()
        .zip(&candidate_ns)
        .map(|(&reference, &candidate)| {
            (reference as f64 - candidate as f64) * 100.0 / reference.max(1) as f64
        })
        .collect();
    let median_speedup = median_f64(&speedups);
    let confidence =
        bootstrap_median_interval(&speedups, 0x454e_4f43_485f_4331, BOOTSTRAP_RESAMPLES);
    let candidate_wins = median_speedup >= WIN_THRESHOLD_PERCENT && confidence[0] > 0.0;
    let winner = if candidate_wins {
        "memchr_byte_scan"
    } else {
        "no_qualified_candidate_winner"
    };

    let receipt = Receipt {
        schema: "phoenix_forge_enoch_structure_b03_v01",
        benchmark_id: "PHOENIX_FORGE_ENOCH_B03_STRUCTURAL_PARSER",
        status: "PASS",
        claim_scope: "single-source in-memory structural parse parity and latency; no semantic-quality or corpus-scale claim",
        benchmark: BuildSummary {
            benchmark_source_sha256,
            executable_basename: executable_path
                .file_name()
                .and_then(|name| name.to_str())
                .unwrap_or("bench-enoch-structure.exe")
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
        operation: "parse five-book, 25-chapter structure from a resident UTF-8 source buffer; file read and correctness validation are outside timed regions",
        structure: StructureSummary {
            books: reference_structure.books.len(),
            chapters: reference_structure.chapters.len(),
            physical_lines: reference_structure.physical_lines,
            preamble_bytes: reference_structure.preamble_bytes,
            source_bytes_covered: source.len(),
            fingerprint_blake3: fingerprint,
        },
        correctness: CorrectnessSummary {
            exact_structure_parity_all_trials: exact_parity,
            source_ranges_valid,
            all_book_ranges_contiguous,
            every_book_chapter_range_contiguous,
        },
        reference: summarize("std_split_inclusive_reference", reference_ns),
        candidate: summarize("memchr_byte_scan", candidate_ns),
        paired_candidate_speedups_percent: speedups.clone(),
        median_candidate_speedup_percent: median_speedup,
        paired_bootstrap_95_percent_interval: confidence,
        bootstrap_resamples: BOOTSTRAP_RESAMPLES,
        winner,
        winner_rule: "candidate must improve median paired latency by at least 5 percent and have a paired bootstrap 95 percent interval wholly above zero; exact structure parity is mandatory",
    };

    let parent = output_path
        .parent()
        .context("receipt path has no parent directory")?;
    fs::create_dir_all(parent)?;
    let mut output = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(output_path)
        .context("refusing to overwrite an existing receipt")?;
    serde_json::to_writer_pretty(&mut output, &receipt)?;
    output.write_all(b"\n")?;
    output.flush()?;
    println!(
        "{} books={} chapters={} reference_p50_ns={} candidate_p50_ns={} median_speedup_pct={:.3} ci95=[{:.3},{:.3}] winner={}",
        receipt.status,
        receipt.structure.books,
        receipt.structure.chapters,
        receipt.reference.median_ns,
        receipt.candidate.median_ns,
        receipt.median_candidate_speedup_percent,
        receipt.paired_bootstrap_95_percent_interval[0],
        receipt.paired_bootstrap_95_percent_interval[1],
        receipt.winner
    );
    Ok(())
}

fn parse_candidate(which: usize, text: &str) -> ParseResult<enoch_structure::Structure> {
    match which {
        0 => enoch_structure::parse_reference(text),
        1 => enoch_structure::parse_memchr(text),
        _ => bail!("unknown parser candidate"),
    }
}

fn pair_order(pair: usize) -> [usize; 2] {
    if pair.is_multiple_of(2) {
        [0, 1]
    } else {
        [1, 0]
    }
}

fn validate_utf8_ranges(text: &str, structure: &enoch_structure::Structure) -> bool {
    structure.books.iter().all(|book| {
        book.start < book.end
            && text.is_char_boundary(book.start)
            && text.is_char_boundary(book.end)
    }) && structure.chapters.iter().all(|chapter| {
        chapter.heading_start < chapter.body_start
            && chapter.body_start < chapter.end
            && text.is_char_boundary(chapter.heading_start)
            && text.is_char_boundary(chapter.body_start)
            && text.is_char_boundary(chapter.end)
    })
}

fn validate_book_coverage(source_len: usize, structure: &enoch_structure::Structure) -> bool {
    let Some(first) = structure.books.first() else {
        return false;
    };
    first.start == structure.preamble_bytes
        && structure
            .books
            .last()
            .is_some_and(|book| book.end == source_len)
        && structure
            .books
            .windows(2)
            .all(|pair| pair[0].end == pair[1].start)
}

fn validate_chapter_coverage(structure: &enoch_structure::Structure) -> bool {
    structure.books.iter().all(|book| {
        let end = book.first_chapter.saturating_add(book.chapter_count);
        let Some(chapters) = structure.chapters.get(book.first_chapter..end) else {
            return false;
        };
        chapters
            .first()
            .is_some_and(|first| first.heading_start >= book.start)
            && chapters
                .windows(2)
                .all(|pair| pair[0].end == pair[1].heading_start)
            && chapters.last().is_some_and(|last| last.end == book.end)
    })
}

fn structure_fingerprint(structure: &enoch_structure::Structure) -> String {
    let mut hasher = Hasher::new();
    hasher.update(b"phoenix-forge/enoch-structure/v1\0");
    for book in &structure.books {
        hasher.update(&book.number.to_le_bytes());
        hasher.update(&(book.start as u64).to_le_bytes());
        hasher.update(&(book.end as u64).to_le_bytes());
        hasher.update(&(book.first_chapter as u64).to_le_bytes());
        hasher.update(&(book.chapter_count as u64).to_le_bytes());
    }
    for chapter in &structure.chapters {
        hasher.update(&chapter.book.to_le_bytes());
        hasher.update(&chapter.number.to_le_bytes());
        hasher.update(&(chapter.heading_start as u64).to_le_bytes());
        hasher.update(&(chapter.body_start as u64).to_le_bytes());
        hasher.update(&(chapter.end as u64).to_le_bytes());
    }
    hasher.finalize().to_hex().to_string()
}

fn summarize(name: &'static str, mut values: Vec<u64>) -> CandidateSummary {
    values.sort_unstable();
    let len = values.len();
    CandidateSummary {
        name,
        median_ns: values[len / 2],
        p95_ns: values[(len * 95).div_ceil(100).saturating_sub(1)],
        min_ns: values[0],
        max_ns: values[len - 1],
    }
}

fn median_f64(values: &[f64]) -> f64 {
    let mut sorted = values.to_vec();
    sorted.sort_by(f64::total_cmp);
    if sorted.len().is_multiple_of(2) {
        (sorted[sorted.len() / 2 - 1] + sorted[sorted.len() / 2]) / 2.0
    } else {
        sorted[sorted.len() / 2]
    }
}

fn bootstrap_median_interval(values: &[f64], seed: u64, resamples: usize) -> [f64; 2] {
    let mut state = seed;
    let mut sample = Vec::with_capacity(values.len());
    let mut medians = Vec::with_capacity(resamples);
    for _ in 0..resamples {
        sample.clear();
        for _ in 0..values.len() {
            sample.push(values[(next_random(&mut state) as usize) % values.len()]);
        }
        medians.push(median_f64(&sample));
    }
    medians.sort_by(f64::total_cmp);
    [medians[resamples / 40], medians[resamples * 39 / 40]]
}

fn next_random(state: &mut u64) -> u64 {
    *state = state.wrapping_add(0x9e37_79b9_7f4a_7c15);
    let mut value = *state;
    value = (value ^ (value >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
    value = (value ^ (value >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
    value ^ (value >> 31)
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

#[cfg(test)]
mod tests {
    use super::{bootstrap_median_interval, pair_order, validate_book_coverage};

    #[test]
    fn paired_order_balances_first_candidate() {
        assert_eq!(pair_order(0), [0, 1]);
        assert_eq!(pair_order(1), [1, 0]);
    }

    #[test]
    fn bootstrap_is_seeded_and_repeatable() {
        let values = [1.0, 2.0, 3.0, 4.0, 5.0];
        assert_eq!(
            bootstrap_median_interval(&values, 7, 100),
            bootstrap_median_interval(&values, 7, 100)
        );
    }

    #[test]
    fn empty_structure_is_not_full_coverage() {
        assert!(!validate_book_coverage(
            10,
            &super::enoch_structure::Structure {
                books: Vec::new(),
                chapters: Vec::new(),
                physical_lines: 0,
                preamble_bytes: 0,
            }
        ));
    }
}
