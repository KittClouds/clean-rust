use blake3::Hasher;
use phoenix_lexical_qps_ascii::{
    DocumentInput, FieldConfig, QpsBuilder, QpsConfig, QpsIndex, SearchHit, SearchScratch,
};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::error::Error;
use std::fs::{self, File, OpenOptions};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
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
    ReferenceCopy,
    MemchrBorrowed,
}

impl Candidate {
    fn name(self) -> &'static str {
        match self {
            Self::ReferenceCopy => "reference_line_parser_copy_chapters_qps",
            Self::MemchrBorrowed => "memchr_line_parser_borrow_chapters_qps",
        }
    }
}

struct Indexed {
    structure: Structure,
    index: QpsIndex,
    copied_chapter_bytes: u64,
}

#[derive(Clone, Copy, Serialize)]
struct IndexSummary {
    documents: usize,
    terms: usize,
    posting_rows: usize,
    positions: usize,
    estimated_bytes: usize,
}

#[derive(Serialize)]
struct CandidateSummary {
    name: &'static str,
    p50_ns: u128,
    p95_ns: u128,
    min_ns: u128,
    max_ns: u128,
    median_decimal_mb_per_second: f64,
    copied_chapter_bytes: u64,
    stage_p50_ns: StageTimes,
    index: IndexSummary,
}

#[derive(Clone, Copy, Default, Serialize)]
struct StageTimes {
    parse_ns: u128,
    chapter_materialize_ns: u128,
    qps_setup_ns: u128,
    qps_insert_ns: u128,
    qps_finalize_ns: u128,
    uninstrumented_ns: u128,
}

#[derive(Serialize)]
struct Pair {
    pair: usize,
    first: &'static str,
    reference_ns: u128,
    borrowed_ns: u128,
    borrowed_speedup_percent: f64,
    reference_stages: StageTimes,
    borrowed_stages: StageTimes,
}

#[derive(Serialize)]
struct Receipt {
    schema: &'static str,
    run_id: String,
    status: &'static str,
    source_path: String,
    source_bytes: u64,
    source_sha256: String,
    cache_state: &'static str,
    profiling_scope: &'static str,
    qps_implementation: &'static str,
    physical_lines: usize,
    preamble_bytes: usize,
    books: usize,
    chapters: usize,
    output_signatures_equal: bool,
    output_signature_blake3: String,
    unscored_warmup_pairs: usize,
    paired_trials: usize,
    borrowed_median_speedup_percent: f64,
    paired_bootstrap_95_percent_interval: [f64; 2],
    bootstrap_resamples: usize,
    winner: String,
    winner_rule: &'static str,
    reference_copy: CandidateSummary,
    memchr_borrowed: CandidateSummary,
    raw_pairs: Vec<Pair>,
    source_text_persisted: bool,
    parsed_data_persisted: bool,
    explicitly_unmeasured: [&'static str; 5],
}

#[derive(Serialize)]
struct FailureReceipt {
    schema: &'static str,
    run_id: String,
    status: &'static str,
    source_path: String,
    error: String,
    source_text_persisted: bool,
    parsed_data_persisted: bool,
}

struct Args {
    source: PathBuf,
    expected_bytes: u64,
    expected_sha256: String,
    trials: usize,
    output: PathBuf,
}

fn main() {
    let args = match parse_args() {
        Ok(args) => args,
        Err(error) => {
            eprintln!("argument error: {error}");
            std::process::exit(2);
        }
    };
    let run_id = format!("forge-enoch-lanea-{}", unix_ns());
    match execute(&args, &run_id) {
        Ok(receipt) => match write_new_json(&args.output, &receipt) {
            Ok(()) => {
                println!("status=PASS run_id={}", receipt.run_id);
                println!("receipt={}", args.output.display());
                println!(
                    "books={} chapters={} bytes={} output_equal={}",
                    receipt.books,
                    receipt.chapters,
                    receipt.source_bytes,
                    receipt.output_signatures_equal
                );
                println!(
                    "winner={} borrowed_speedup={:.2}% ci95=[{:.2}%,{:.2}%]",
                    receipt.winner,
                    receipt.borrowed_median_speedup_percent,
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
            let failed = FailureReceipt {
                schema: "phoenix-forge-enoch-lanea-failure-v2",
                run_id,
                status: "FAILED",
                source_path: args.source.display().to_string(),
                error: error.to_string(),
                source_text_persisted: false,
                parsed_data_persisted: false,
            };
            let _ = write_new_json(&args.output, &failed);
            eprintln!("status=FAILED");
            eprintln!("reason={error}");
            eprintln!("failure_receipt={}", args.output.display());
            std::process::exit(1);
        }
    }
}

fn execute(args: &Args, run_id: &str) -> Result<Receipt> {
    if !(9..=200).contains(&args.trials) {
        return Err(invalid("trials must be between 9 and 200"));
    }
    if args.expected_sha256.len() != 64
        || !args
            .expected_sha256
            .bytes()
            .all(|byte| byte.is_ascii_hexdigit())
    {
        return Err(invalid(
            "expected SHA-256 must contain 64 hexadecimal characters",
        ));
    }
    let (source_bytes, _source_guard) = read_frozen_source(args)?;
    let source = std::str::from_utf8(&source_bytes)?;
    let reference_structure = parse_reference(source)?;
    let borrowed_structure = parse_memchr(source)?;
    if reference_structure != borrowed_structure {
        return Err(invalid("reference and memchr structure ranges differ"));
    }
    validate_structure(source, &reference_structure)?;
    if reference_structure.books.len() != 5 || reference_structure.chapters.len() != 25 {
        return Err(invalid(format!(
            "frozen Enoch structure mismatch: expected 5 books/25 chapters; found {}/{}",
            reference_structure.books.len(),
            reference_structure.chapters.len()
        )));
    }
    let queries = make_queries(source, &reference_structure);
    let preflight_reference = build_index(
        source,
        reference_structure.clone(),
        Candidate::ReferenceCopy,
    )?;
    let preflight_borrowed = build_index(source, borrowed_structure, Candidate::MemchrBorrowed)?;
    let reference_copy_bytes = preflight_reference.copied_chapter_bytes;
    let borrowed_copy_bytes = preflight_borrowed.copied_chapter_bytes;
    let expected_signature = fingerprint(source, &preflight_reference, &queries)?;
    let borrowed_signature = fingerprint(source, &preflight_borrowed, &queries)?;
    if expected_signature != borrowed_signature {
        return Err(invalid("preflight QPS or structural signatures differ"));
    }
    let expected_summary = index_summary(&preflight_reference.index);
    if expected_summary.documents != 25 {
        return Err(invalid(
            "QPS preflight did not build one document per chapter",
        ));
    }
    drop(preflight_reference);
    drop(preflight_borrowed);

    let mut reference_times = Vec::with_capacity(args.trials);
    let mut borrowed_times = Vec::with_capacity(args.trials);
    let mut reference_measurements = Vec::with_capacity(args.trials);
    let mut borrowed_measurements = Vec::with_capacity(args.trials);
    let mut raw_pairs = Vec::with_capacity(args.trials);
    for pair_index in 0..WARMUP_PAIRS + args.trials {
        let (first, second) = if pair_index % 2 == 0 {
            (Candidate::ReferenceCopy, Candidate::MemchrBorrowed)
        } else {
            (Candidate::MemchrBorrowed, Candidate::ReferenceCopy)
        };
        let first_measurement = measure(source, first, &queries, &expected_signature)?;
        let second_measurement = measure(source, second, &queries, &expected_signature)?;
        if pair_index < WARMUP_PAIRS {
            continue;
        }
        let (reference_measurement, borrowed_measurement) =
            if matches!(first, Candidate::ReferenceCopy) {
                (first_measurement, second_measurement)
            } else {
                (second_measurement, first_measurement)
            };
        let reference_ns = reference_measurement.elapsed_ns;
        let borrowed_ns = borrowed_measurement.elapsed_ns;
        reference_times.push(reference_ns);
        borrowed_times.push(borrowed_ns);
        reference_measurements.push(reference_measurement);
        borrowed_measurements.push(borrowed_measurement);
        raw_pairs.push(Pair {
            pair: pair_index - WARMUP_PAIRS + 1,
            first: first.name(),
            reference_ns,
            borrowed_ns,
            borrowed_speedup_percent: speedup(reference_ns, borrowed_ns),
            reference_stages: reference_measurement.stages,
            borrowed_stages: borrowed_measurement.stages,
        });
    }
    let speedups: Vec<f64> = reference_times
        .iter()
        .zip(&borrowed_times)
        .map(|(&a, &b)| speedup(a, b))
        .collect();
    let median_speedup = median_f64(&speedups);
    let interval = bootstrap_interval(&speedups, sha_seed(&args.expected_sha256));
    let winner = if median_speedup >= WIN_THRESHOLD_PERCENT && interval[0] > 0.0 {
        Candidate::MemchrBorrowed.name().to_owned()
    } else if median_speedup <= -WIN_THRESHOLD_PERCENT && interval[1] < 0.0 {
        Candidate::ReferenceCopy.name().to_owned()
    } else {
        "no_supported_winner".to_owned()
    };
    let source_sha256 = hex(&Sha256::digest(&source_bytes));
    let receipt = Receipt {
        schema: "phoenix-forge-enoch-lanea-index-receipt-v3",
        run_id: run_id.to_owned(),
        status: "PASS",
        source_path: args.source.display().to_string(),
        source_bytes: source_bytes.len() as u64,
        source_sha256,
        cache_state: "source resident in memory; cold-cache and disk-read time excluded",
        profiling_scope: "parse, chapter materialization, QPS setup, insertion, and finalize; output fingerprint is outside the timed interval",
        qps_implementation: "benchmark-only isolated QPS copy with the parity-verified ASCII fast tokenizer",
        physical_lines: reference_structure.physical_lines,
        preamble_bytes: reference_structure.preamble_bytes,
        books: reference_structure.books.len(),
        chapters: reference_structure.chapters.len(),
        output_signatures_equal: true,
        output_signature_blake3: expected_signature,
        unscored_warmup_pairs: WARMUP_PAIRS,
        paired_trials: args.trials,
        borrowed_median_speedup_percent: median_speedup,
        paired_bootstrap_95_percent_interval: interval,
        bootstrap_resamples: RESAMPLES,
        winner,
        winner_rule:
            "at least 5% median speedup and paired 95% bootstrap interval wholly beyond zero",
        reference_copy: candidate_summary(
            Candidate::ReferenceCopy,
            &reference_measurements,
            args.expected_bytes,
            reference_copy_bytes,
            &expected_summary,
        ),
        memchr_borrowed: candidate_summary(
            Candidate::MemchrBorrowed,
            &borrowed_measurements,
            args.expected_bytes,
            borrowed_copy_bytes,
            &expected_summary,
        ),
        raw_pairs,
        source_text_persisted: false,
        parsed_data_persisted: false,
        explicitly_unmeasured: [
            "disk read and hashing time",
            "cold-cache behavior",
            "peak RSS and allocator volume",
            "NER, dynamic chunking, graph construction, dense indexing, and publication",
            "retrieval relevance quality beyond structural/index parity probes",
        ],
    };
    Ok(receipt)
}

fn measure(
    source: &str,
    candidate: Candidate,
    queries: &[String],
    expected_signature: &str,
) -> Result<Measurement> {
    let started = Instant::now();
    let parse_started = Instant::now();
    let structure = match candidate {
        Candidate::ReferenceCopy => parse_reference(source)?,
        Candidate::MemchrBorrowed => parse_memchr(source)?,
    };
    let parse_ns = parse_started.elapsed().as_nanos();
    let (indexed, mut stages) = build_index_profile(source, structure, candidate)?;
    let elapsed_ns = started.elapsed().as_nanos();
    stages.parse_ns = parse_ns;
    let accounted_ns = stages.parse_ns
        + stages.chapter_materialize_ns
        + stages.qps_setup_ns
        + stages.qps_insert_ns
        + stages.qps_finalize_ns;
    stages.uninstrumented_ns = elapsed_ns.saturating_sub(accounted_ns);
    let signature = fingerprint(source, &indexed, queries)?;
    if signature != expected_signature {
        return Err(invalid(format!("{} output mismatch", candidate.name())));
    }
    Ok(Measurement { elapsed_ns, stages })
}

#[derive(Clone, Copy)]
struct Measurement {
    elapsed_ns: u128,
    stages: StageTimes,
}

fn build_index(source: &str, structure: Structure, candidate: Candidate) -> Result<Indexed> {
    Ok(build_index_profile(source, structure, candidate)?.0)
}

fn build_index_profile(
    source: &str,
    structure: Structure,
    candidate: Candidate,
) -> Result<(Indexed, StageTimes)> {
    let mut stages = StageTimes::default();
    let materialize_started = Instant::now();
    let copied = if matches!(candidate, Candidate::ReferenceCopy) {
        Some(
            structure
                .chapters
                .iter()
                .map(|chapter| source[chapter.body_start..chapter.end].to_owned())
                .collect::<Vec<_>>(),
        )
    } else {
        None
    };
    let copied_chapter_bytes = copied
        .as_ref()
        .map_or(0, |texts| texts.iter().map(|text| text.len() as u64).sum());
    stages.chapter_materialize_ns = materialize_started.elapsed().as_nanos();
    let setup_started = Instant::now();
    let fields = [FieldConfig::new("chapter", 1.0, 0.75, 0.0)];
    let mut builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), QpsConfig::default())?;
    stages.qps_setup_ns = setup_started.elapsed().as_nanos();
    let insert_started = Instant::now();
    for (ordinal, chapter) in structure.chapters.iter().enumerate() {
        let text = copied.as_ref().map_or_else(
            || &source[chapter.body_start..chapter.end],
            |texts| texts[ordinal].as_str(),
        );
        let field_texts = [text];
        let external_id = (u64::from(chapter.book) << 32) | u64::from(chapter.number);
        builder.insert(DocumentInput {
            external_id,
            fields: &field_texts,
        })?;
    }
    stages.qps_insert_ns = insert_started.elapsed().as_nanos();
    let finalize_started = Instant::now();
    let index = builder.build()?;
    stages.qps_finalize_ns = finalize_started.elapsed().as_nanos();
    Ok((
        Indexed {
            structure,
            index,
            copied_chapter_bytes,
        },
        stages,
    ))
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

fn fingerprint(source: &str, indexed: &Indexed, queries: &[String]) -> Result<String> {
    let mut hash = Hasher::new_derive_key("phoenix-forge/enoch-lanea-structure-qps/v2");
    for book in &indexed.structure.books {
        hash.update(&book.number.to_le_bytes());
        hash.update(&(book.start as u64).to_le_bytes());
        hash.update(&(book.end as u64).to_le_bytes());
        hash.update(&(book.first_chapter as u64).to_le_bytes());
        hash.update(&(book.chapter_count as u64).to_le_bytes());
    }
    for chapter in &indexed.structure.chapters {
        hash.update(&chapter.book.to_le_bytes());
        hash.update(&chapter.number.to_le_bytes());
        hash.update(&(chapter.heading_start as u64).to_le_bytes());
        hash.update(&(chapter.body_start as u64).to_le_bytes());
        hash.update(&(chapter.end as u64).to_le_bytes());
        hash.update(blake3::hash(&source.as_bytes()[chapter.body_start..chapter.end]).as_bytes());
    }
    let stats = index_summary(&indexed.index);
    for value in [
        stats.documents,
        stats.terms,
        stats.posting_rows,
        stats.positions,
        stats.estimated_bytes,
    ] {
        hash.update(&(value as u64).to_le_bytes());
    }
    let mut scratch = SearchScratch::with_document_capacity(stats.documents, 32);
    let mut hits: Vec<SearchHit> = Vec::with_capacity(5);
    for query in queries {
        hash.update(blake3::hash(query.as_bytes()).as_bytes());
        hits.clear();
        indexed
            .index
            .search_into(query, 5, &mut scratch, &mut hits)?;
        hash.update(&(hits.len() as u64).to_le_bytes());
        for hit in &hits {
            hash.update(&hit.document.get().to_le_bytes());
            hash.update(&hit.external_id.to_le_bytes());
            hash.update(&hit.score.to_bits().to_le_bytes());
            hash.update(&hit.v2_score.to_bits().to_le_bytes());
            hash.update(&hit.lexical_score.to_bits().to_le_bytes());
        }
    }
    Ok(hex(hash.finalize().as_bytes()))
}

fn candidate_summary(
    candidate: Candidate,
    measurements: &[Measurement],
    bytes: u64,
    copied_chapter_bytes: u64,
    index: &IndexSummary,
) -> CandidateSummary {
    let times: Vec<u128> = measurements
        .iter()
        .map(|measurement| measurement.elapsed_ns)
        .collect();
    let mut sorted = times.to_vec();
    sorted.sort_unstable();
    let p50_ns = percentile_u128(&sorted, 50, 100);
    let p95_ns = percentile_u128(&sorted, 95, 100);
    let median_seconds = p50_ns as f64 / 1_000_000_000.0;
    CandidateSummary {
        name: candidate.name(),
        p50_ns,
        p95_ns,
        min_ns: *sorted.first().unwrap_or(&0),
        max_ns: *sorted.last().unwrap_or(&0),
        median_decimal_mb_per_second: if median_seconds > 0.0 {
            bytes as f64 / median_seconds / 1_000_000.0
        } else {
            0.0
        },
        copied_chapter_bytes,
        stage_p50_ns: StageTimes {
            parse_ns: median_stage(measurements, |stages| stages.parse_ns),
            chapter_materialize_ns: median_stage(measurements, |stages| {
                stages.chapter_materialize_ns
            }),
            qps_setup_ns: median_stage(measurements, |stages| stages.qps_setup_ns),
            qps_insert_ns: median_stage(measurements, |stages| stages.qps_insert_ns),
            qps_finalize_ns: median_stage(measurements, |stages| stages.qps_finalize_ns),
            uninstrumented_ns: median_stage(measurements, |stages| stages.uninstrumented_ns),
        },
        index: *index,
    }
}

fn median_stage(measurements: &[Measurement], select: fn(StageTimes) -> u128) -> u128 {
    let mut values: Vec<u128> = measurements
        .iter()
        .map(|measurement| select(measurement.stages))
        .collect();
    values.sort_unstable();
    percentile_u128(&values, 50, 100)
}

fn index_summary(index: &QpsIndex) -> IndexSummary {
    let stats = index.stats();
    IndexSummary {
        documents: stats.documents,
        terms: stats.terms,
        posting_rows: stats.posting_rows,
        positions: stats.positions,
        estimated_bytes: stats.estimated_bytes,
    }
}

fn speedup(reference_ns: u128, borrowed_ns: u128) -> f64 {
    (reference_ns as f64 - borrowed_ns as f64) / reference_ns as f64 * 100.0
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
    let index = ((values.len() - 1) * numerator) / denominator;
    values[index]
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
    let file_len = file.metadata()?.len();
    if file_len != args.expected_bytes {
        return Err(invalid(
            "source byte length differs from the frozen receipt",
        ));
    }
    let mut bytes = Vec::with_capacity(file_len as usize);
    file.read_to_end(&mut bytes)?;
    if bytes.len() as u64 != args.expected_bytes {
        return Err(invalid("source changed while being read"));
    }
    let sha256 = hex(&Sha256::digest(&bytes));
    if !sha256.eq_ignore_ascii_case(&args.expected_sha256) {
        return Err(invalid("source SHA-256 differs from the frozen receipt"));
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

fn write_new_json(path: &Path, value: &impl Serialize) -> Result<()> {
    if let Some(parent) = path
        .parent()
        .filter(|parent| !parent.as_os_str().is_empty())
    {
        fs::create_dir_all(parent)?;
    }
    let data = serde_json::to_vec_pretty(value)?;
    let mut file = OpenOptions::new().write(true).create_new(true).open(path)?;
    file.write_all(&data)?;
    file.sync_all()?;
    Ok(())
}

fn sha_seed(sha: &str) -> u64 {
    u64::from_le_bytes(sha.as_bytes()[..8].try_into().unwrap_or([1; 8])).max(1)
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
    for byte in bytes {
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
