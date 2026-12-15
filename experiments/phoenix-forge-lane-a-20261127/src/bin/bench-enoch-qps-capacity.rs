use blake3::Hasher;
use phoenix_lexical_qps_ascii as qps;
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::error::Error;
use std::fs::{self, File, OpenOptions};
use std::io::{Read, Write};
use std::path::PathBuf;
use std::time::{Instant, SystemTime, UNIX_EPOCH};

#[path = "../enoch_structure.rs"]
mod enoch_structure;
use enoch_structure::{parse_memchr, parse_reference, validate_structure, Structure};

type Result<T> = std::result::Result<T, Box<dyn Error + Send + Sync>>;
const WARMUP_PAIRS: usize = 2;
const RESAMPLES: usize = 10_000;
const WIN_THRESHOLD_PERCENT: f64 = 5.0;

#[derive(Clone, Copy)]
enum Candidate {
    DefaultGrowth,
    ByteDerivedReserve,
}

impl Candidate {
    fn name(self) -> &'static str {
        match self {
            Self::DefaultGrowth => "fast_tokenizer_default_growth",
            Self::ByteDerivedReserve => "fast_tokenizer_byte_derived_capacity",
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
struct IndexSummary {
    documents: usize,
    terms: usize,
    posting_rows: usize,
    positions: usize,
    estimated_bytes: usize,
}

#[derive(Serialize)]
struct Receipt {
    schema: &'static str,
    run_id: String,
    status: &'static str,
    source_sha256: String,
    source_bytes: usize,
    books: usize,
    chapters: usize,
    query_count: usize,
    document_capacity_hint: usize,
    estimated_unique_term_capacity: usize,
    capacity_heuristic: &'static str,
    actual_unique_terms: usize,
    exact_index_and_search_signature_parity: bool,
    output_signature_blake3: String,
    index: IndexSummary,
    cache_state: &'static str,
    timed_region: &'static str,
    unscored_warmup_pairs: usize,
    paired_trials: usize,
    reserved_median_speedup_percent: f64,
    paired_bootstrap_95_percent_interval: [f64; 2],
    bootstrap_resamples: usize,
    winner: String,
    winner_rule: &'static str,
    default_p50_ns: u128,
    default_p95_ns: u128,
    reserved_p50_ns: u128,
    reserved_p95_ns: u128,
    raw_pairs: Vec<Pair>,
    source_text_persisted: bool,
    parsed_data_persisted: bool,
}

#[derive(Serialize)]
struct Pair {
    pair: usize,
    first: &'static str,
    default_ns: u128,
    reserved_ns: u128,
    reserved_speedup_percent: f64,
}

struct Args {
    source: PathBuf,
    expected_bytes: usize,
    expected_sha256: String,
    trials: usize,
    output: PathBuf,
}

fn main() {
    let args = parse_args().unwrap_or_else(|error| {
        eprintln!("argument error: {error}");
        std::process::exit(2);
    });
    let run_id = format!("forge-enoch-qps-capacity-{}", unix_ns());
    match execute(&args, &run_id) {
        Ok(receipt) => match write_new_json(&args.output, &receipt) {
            Ok(()) => {
                println!("status=PASS run_id={}", receipt.run_id);
                println!("receipt={}", args.output.display());
                println!(
                    "parity={} docs={} terms={} reserve={} winner={} speedup={:.2}% ci95=[{:.2}%,{:.2}%]",
                    receipt.exact_index_and_search_signature_parity,
                    receipt.index.documents,
                    receipt.index.terms,
                    receipt.estimated_unique_term_capacity,
                    receipt.winner,
                    receipt.reserved_median_speedup_percent,
                    receipt.paired_bootstrap_95_percent_interval[0],
                    receipt.paired_bootstrap_95_percent_interval[1]
                );
            }
            Err(error) => {
                eprintln!("benchmark completed but receipt write failed: {error}");
                std::process::exit(1);
            }
        },
        Err(error) => {
            eprintln!("status=FAILED reason={error}");
            std::process::exit(1);
        }
    }
}

fn execute(args: &Args, run_id: &str) -> Result<Receipt> {
    if !(9..=200).contains(&args.trials) {
        return Err(invalid("trials must be between 9 and 200"));
    }
    let (bytes, _source_guard) = read_frozen_source(args)?;
    let source = std::str::from_utf8(&bytes)?;
    let structure = parse_reference(source)?;
    if parse_memchr(source)? != structure {
        return Err(invalid("reference and byte-scanned chapter ranges differ"));
    }
    validate_structure(source, &structure)?;
    if structure.books.len() != 5 || structure.chapters.len() != 25 {
        return Err(invalid(
            "expected the frozen five-book, 25-chapter Enoch layout",
        ));
    }
    let queries = make_queries(source, &structure);
    let document_capacity_hint = structure.chapters.len();
    let estimated_unique_term_capacity = bytes.len() / 64;
    let default_index = build_index(source, &structure, Candidate::DefaultGrowth, 0, 0)?;
    let reserved_index = build_index(
        source,
        &structure,
        Candidate::ByteDerivedReserve,
        document_capacity_hint,
        estimated_unique_term_capacity,
    )?;
    let (expected_signature, index) = fingerprint(&default_index, &queries)?;
    let reserved_signature = fingerprint(&reserved_index, &queries)?.0;
    if expected_signature != reserved_signature {
        return Err(invalid("default and reserved QPS outputs differ"));
    }
    drop(default_index);
    drop(reserved_index);

    let mut default_times = Vec::with_capacity(args.trials);
    let mut reserved_times = Vec::with_capacity(args.trials);
    let mut raw_pairs = Vec::with_capacity(args.trials);
    for pair_index in 0..WARMUP_PAIRS + args.trials {
        let (first, second) = if pair_index % 2 == 0 {
            (Candidate::DefaultGrowth, Candidate::ByteDerivedReserve)
        } else {
            (Candidate::ByteDerivedReserve, Candidate::DefaultGrowth)
        };
        let first_elapsed = measure(
            source,
            &structure,
            &queries,
            first,
            document_capacity_hint,
            estimated_unique_term_capacity,
            &expected_signature,
        )?;
        let second_elapsed = measure(
            source,
            &structure,
            &queries,
            second,
            document_capacity_hint,
            estimated_unique_term_capacity,
            &expected_signature,
        )?;
        if pair_index < WARMUP_PAIRS {
            continue;
        }
        let (default_ns, reserved_ns) = if matches!(first, Candidate::DefaultGrowth) {
            (first_elapsed, second_elapsed)
        } else {
            (second_elapsed, first_elapsed)
        };
        default_times.push(default_ns);
        reserved_times.push(reserved_ns);
        raw_pairs.push(Pair {
            pair: pair_index - WARMUP_PAIRS + 1,
            first: first.name(),
            default_ns,
            reserved_ns,
            reserved_speedup_percent: speedup(default_ns, reserved_ns),
        });
    }
    let speedups: Vec<f64> = default_times
        .iter()
        .zip(&reserved_times)
        .map(|(&default, &reserved)| speedup(default, reserved))
        .collect();
    let median_speedup = median_f64(&speedups);
    let interval = bootstrap_interval(&speedups, sha_seed(&args.expected_sha256));
    let winner = if median_speedup >= WIN_THRESHOLD_PERCENT && interval[0] > 0.0 {
        Candidate::ByteDerivedReserve.name().to_owned()
    } else if median_speedup <= -WIN_THRESHOLD_PERCENT && interval[1] < 0.0 {
        Candidate::DefaultGrowth.name().to_owned()
    } else {
        "no_supported_winner".to_owned()
    };
    Ok(Receipt {
        schema: "phoenix-forge-enoch-qps-capacity-receipt-v1",
        run_id: run_id.to_owned(),
        status: "PASS",
        source_sha256: hex(&Sha256::digest(&bytes)),
        source_bytes: bytes.len(),
        books: structure.books.len(),
        chapters: structure.chapters.len(),
        query_count: queries.len(),
        document_capacity_hint,
        estimated_unique_term_capacity,
        capacity_heuristic: "unique-term capacity = source bytes / 64; document capacity = explicit chapter count; no content census or answer-derived value",
        actual_unique_terms: index.terms,
        exact_index_and_search_signature_parity: true,
        output_signature_blake3: expected_signature,
        index,
        cache_state: "source resident in memory before timing; cold-cache and disk-read time excluded",
        timed_region: "QPS builder setup, chapter insertion/tokenization, and immutable index finalize; query fingerprint excluded",
        unscored_warmup_pairs: WARMUP_PAIRS,
        paired_trials: args.trials,
        reserved_median_speedup_percent: median_speedup,
        paired_bootstrap_95_percent_interval: interval,
        bootstrap_resamples: RESAMPLES,
        winner,
        winner_rule: "at least 5% median speedup and paired 95% bootstrap interval wholly beyond zero",
        default_p50_ns: percentile_u128(&default_times, 50, 100),
        default_p95_ns: percentile_u128(&default_times, 95, 100),
        reserved_p50_ns: percentile_u128(&reserved_times, 50, 100),
        reserved_p95_ns: percentile_u128(&reserved_times, 95, 100),
        raw_pairs,
        source_text_persisted: false,
        parsed_data_persisted: false,
    })
}

fn measure(
    source: &str,
    structure: &Structure,
    queries: &[String],
    candidate: Candidate,
    document_capacity: usize,
    term_capacity: usize,
    expected_signature: &str,
) -> Result<u128> {
    let started = Instant::now();
    let index = build_index(
        source,
        structure,
        candidate,
        document_capacity,
        term_capacity,
    )?;
    let elapsed = started.elapsed().as_nanos();
    if fingerprint(&index, queries)?.0 != expected_signature {
        return Err(invalid(format!("{} output mismatch", candidate.name())));
    }
    Ok(elapsed)
}

fn build_index(
    source: &str,
    structure: &Structure,
    candidate: Candidate,
    document_capacity: usize,
    term_capacity: usize,
) -> Result<qps::QpsIndex> {
    let fields = [qps::FieldConfig::new("chapter", 1.0, 0.75, 0.0)];
    let mut builder = match candidate {
        Candidate::DefaultGrowth => qps::QpsBuilder::new(
            Vec::from(fields).into_boxed_slice(),
            qps::QpsConfig::default(),
        )?,
        Candidate::ByteDerivedReserve => qps::QpsBuilder::new_with_capacity(
            Vec::from(fields).into_boxed_slice(),
            qps::QpsConfig::default(),
            document_capacity,
            term_capacity,
        )?,
    };
    for chapter in &structure.chapters {
        let field_texts = [&source[chapter.body_start..chapter.end]];
        builder.insert(qps::DocumentInput {
            external_id: (u64::from(chapter.book) << 32) | u64::from(chapter.number),
            fields: &field_texts,
        })?;
    }
    Ok(builder.build()?)
}

fn make_queries(source: &str, structure: &Structure) -> Vec<String> {
    structure
        .chapters
        .iter()
        .map(|chapter| {
            source[chapter.body_start..chapter.end]
                .split_whitespace()
                .take(6)
                .collect::<Vec<_>>()
                .join(" ")
        })
        .collect()
}

fn fingerprint(index: &qps::QpsIndex, queries: &[String]) -> Result<(String, IndexSummary)> {
    let stats = index.stats();
    let summary = IndexSummary {
        documents: stats.documents,
        terms: stats.terms,
        posting_rows: stats.posting_rows,
        positions: stats.positions,
        estimated_bytes: stats.estimated_bytes,
    };
    let mut hash = Hasher::new_derive_key("phoenix-forge/enoch-qps-capacity/v1");
    for value in [
        summary.documents,
        summary.terms,
        summary.posting_rows,
        summary.positions,
        summary.estimated_bytes,
    ] {
        hash.update(&(value as u64).to_le_bytes());
    }
    let mut scratch = qps::SearchScratch::with_document_capacity(summary.documents, 32);
    let mut hits = Vec::<qps::SearchHit>::with_capacity(5);
    for query in queries {
        hits.clear();
        index.search_into(query, 5, &mut scratch, &mut hits)?;
        hash.update(format!("{hits:?}").as_bytes());
    }
    Ok((hex(hash.finalize().as_bytes()), summary))
}

fn read_frozen_source(args: &Args) -> Result<(Vec<u8>, File)> {
    let mut options = OpenOptions::new();
    options.read(true);
    #[cfg(windows)]
    {
        use std::os::windows::fs::OpenOptionsExt;
        options.share_mode(1);
    }
    let mut file = options.open(&args.source)?;
    if file.metadata()?.len() != args.expected_bytes as u64 {
        return Err(invalid(
            "source byte length differs from frozen expectation",
        ));
    }
    let mut bytes = Vec::with_capacity(args.expected_bytes);
    file.read_to_end(&mut bytes)?;
    if bytes.len() != args.expected_bytes
        || !hex(&Sha256::digest(&bytes)).eq_ignore_ascii_case(&args.expected_sha256)
    {
        return Err(invalid(
            "source length or SHA-256 differs from frozen expectation",
        ));
    }
    std::str::from_utf8(&bytes)?;
    Ok((bytes, file))
}

fn parse_args() -> Result<Args> {
    let mut source = None;
    let mut expected_bytes = None;
    let mut expected_sha256 = None;
    let mut trials = 15;
    let mut output = None;
    let mut args = std::env::args_os().skip(1);
    while let Some(flag) = args.next() {
        let value = args
            .next()
            .ok_or_else(|| invalid(format!("missing value for {}", flag.to_string_lossy())))?;
        match flag.to_string_lossy().as_ref() {
            "--source-file" => source = Some(PathBuf::from(value)),
            "--expected-bytes" => expected_bytes = Some(value.to_string_lossy().parse()?),
            "--expected-sha256" => expected_sha256 = Some(value.to_string_lossy().into_owned()),
            "--trials" => trials = value.to_string_lossy().parse()?,
            "--output" => output = Some(PathBuf::from(value)),
            other => return Err(invalid(format!("unknown argument {other}"))),
        }
    }
    Ok(Args {
        source: source.ok_or_else(|| invalid("--source-file is required"))?,
        expected_bytes: expected_bytes.ok_or_else(|| invalid("--expected-bytes is required"))?,
        expected_sha256: expected_sha256.ok_or_else(|| invalid("--expected-sha256 is required"))?,
        trials,
        output: output.ok_or_else(|| invalid("--output is required"))?,
    })
}

fn write_new_json(path: &PathBuf, value: &impl Serialize) -> Result<()> {
    if path.exists() {
        return Err(invalid(format!(
            "refusing to overwrite receipt {}",
            path.display()
        )));
    }
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }
    let mut file = OpenOptions::new().write(true).create_new(true).open(path)?;
    serde_json::to_writer_pretty(&mut file, value)?;
    file.write_all(b"\n")?;
    file.sync_all()?;
    Ok(())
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

fn bootstrap_interval(values: &[f64], seed: u64) -> [f64; 2] {
    let mut state = seed.max(1);
    let mut medians = Vec::with_capacity(RESAMPLES);
    let mut sample = Vec::with_capacity(values.len());
    for _ in 0..RESAMPLES {
        sample.clear();
        for _ in 0..values.len() {
            state ^= state << 13;
            state ^= state >> 7;
            state ^= state << 17;
            sample.push(values[(state as usize) % values.len()]);
        }
        medians.push(median_f64(&sample));
    }
    medians.sort_by(f64::total_cmp);
    [
        medians[RESAMPLES / 40],
        medians[(RESAMPLES * 39 / 40).min(RESAMPLES - 1)],
    ]
}

fn percentile_u128(values: &[u128], numerator: usize, denominator: usize) -> u128 {
    if values.is_empty() {
        return 0;
    }
    let mut sorted = values.to_vec();
    sorted.sort_unstable();
    sorted[((sorted.len() - 1) * numerator) / denominator]
}

fn speedup(reference_ns: u128, candidate_ns: u128) -> f64 {
    (reference_ns as f64 - candidate_ns as f64) / reference_ns as f64 * 100.0
}

fn sha_seed(value: &str) -> u64 {
    let digest = Sha256::digest(value.as_bytes());
    u64::from_le_bytes(digest[..8].try_into().expect("eight-byte prefix"))
}

fn unix_ns() -> u128 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_nanos()
}

fn hex(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut output = String::with_capacity(bytes.len() * 2);
    for &byte in bytes {
        output.push(HEX[(byte >> 4) as usize] as char);
        output.push(HEX[(byte & 0x0f) as usize] as char);
    }
    output
}

fn invalid(message: impl Into<String>) -> Box<dyn Error + Send + Sync> {
    Box::new(std::io::Error::new(
        std::io::ErrorKind::InvalidData,
        message.into(),
    ))
}

#[cfg(test)]
mod tests {
    use super::bootstrap_interval;

    #[test]
    fn bootstrap_interval_bounds_are_sorted() {
        let values = [7.0, -2.0, 5.0, 1.0, 9.0, 0.0, 4.0, -1.0, 3.0];
        let interval = bootstrap_interval(&values, 0x91a3_55d8_0a22_6701);
        assert!(interval[0] <= interval[1]);
    }
}
