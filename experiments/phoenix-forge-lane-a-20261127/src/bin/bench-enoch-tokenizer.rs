use blake3::Hasher;
use compact_str::CompactString;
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

#[derive(Clone, Debug, PartialEq, Eq)]
struct Occurrence {
    token: CompactString,
    position: u32,
    segment: u32,
}

#[derive(Clone, Copy)]
enum Candidate {
    PhoenixCharsReference,
    AsciiByteFastPath,
}

impl Candidate {
    fn name(self) -> &'static str {
        match self {
            Self::PhoenixCharsReference => "phoenix_chars_tokenizer_reference",
            Self::AsciiByteFastPath => "ascii_byte_fast_path_unicode_fallback",
        }
    }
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
    token_count: usize,
    output_signatures_equal: bool,
    output_signature_blake3: String,
    cache_state: &'static str,
    timed_region: &'static str,
    unscored_warmup_pairs: usize,
    paired_trials: usize,
    fast_path_median_speedup_percent: f64,
    paired_bootstrap_95_percent_interval: [f64; 2],
    bootstrap_resamples: usize,
    winner: String,
    winner_rule: &'static str,
    reference_p50_ns: u128,
    reference_p95_ns: u128,
    fast_path_p50_ns: u128,
    fast_path_p95_ns: u128,
    raw_pairs: Vec<Pair>,
    source_text_persisted: bool,
    token_data_persisted: bool,
}

#[derive(Serialize)]
struct Pair {
    pair: usize,
    first: &'static str,
    reference_ns: u128,
    fast_path_ns: u128,
    fast_path_speedup_percent: f64,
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
    let run_id = format!("forge-enoch-tokenizer-{}", unix_ns());
    match execute(&args, &run_id) {
        Ok(receipt) => match write_new_json(&args.output, &receipt) {
            Ok(()) => {
                println!("status=PASS run_id={}", receipt.run_id);
                println!("receipt={}", args.output.display());
                println!(
                    "tokens={} chapters={} equal={} winner={} speedup={:.2}% ci95=[{:.2}%,{:.2}%]",
                    receipt.token_count,
                    receipt.chapters,
                    receipt.output_signatures_equal,
                    receipt.winner,
                    receipt.fast_path_median_speedup_percent,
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
    let reference_output = tokenize_corpus(source, &structure, Candidate::PhoenixCharsReference);
    let fast_output = tokenize_corpus(source, &structure, Candidate::AsciiByteFastPath);
    let expected_signature = signature(&reference_output);
    if expected_signature != signature(&fast_output) {
        return Err(invalid("token occurrence parity failed before timing"));
    }
    let token_count = reference_output.iter().map(Vec::len).sum();
    drop(reference_output);
    drop(fast_output);

    let mut reference_ns = Vec::with_capacity(args.trials);
    let mut fast_path_ns = Vec::with_capacity(args.trials);
    let mut raw_pairs = Vec::with_capacity(args.trials);
    for pair_index in 0..WARMUP_PAIRS + args.trials {
        let (first, second) = if pair_index % 2 == 0 {
            (
                Candidate::PhoenixCharsReference,
                Candidate::AsciiByteFastPath,
            )
        } else {
            (
                Candidate::AsciiByteFastPath,
                Candidate::PhoenixCharsReference,
            )
        };
        let first_elapsed = measure(source, &structure, first, &expected_signature)?;
        let second_elapsed = measure(source, &structure, second, &expected_signature)?;
        if pair_index < WARMUP_PAIRS {
            continue;
        }
        let (reference, fast) = if matches!(first, Candidate::PhoenixCharsReference) {
            (first_elapsed, second_elapsed)
        } else {
            (second_elapsed, first_elapsed)
        };
        reference_ns.push(reference);
        fast_path_ns.push(fast);
        raw_pairs.push(Pair {
            pair: pair_index - WARMUP_PAIRS + 1,
            first: first.name(),
            reference_ns: reference,
            fast_path_ns: fast,
            fast_path_speedup_percent: speedup(reference, fast),
        });
    }
    let speedups: Vec<f64> = reference_ns
        .iter()
        .zip(&fast_path_ns)
        .map(|(&reference, &fast)| speedup(reference, fast))
        .collect();
    let median_speedup = median_f64(&speedups);
    let interval = bootstrap_interval(&speedups, sha_seed(&args.expected_sha256));
    let winner = if median_speedup >= WIN_THRESHOLD_PERCENT && interval[0] > 0.0 {
        Candidate::AsciiByteFastPath.name().to_owned()
    } else if median_speedup <= -WIN_THRESHOLD_PERCENT && interval[1] < 0.0 {
        Candidate::PhoenixCharsReference.name().to_owned()
    } else {
        "no_supported_winner".to_owned()
    };
    Ok(Receipt {
        schema: "phoenix-forge-enoch-tokenizer-receipt-v1",
        run_id: run_id.to_owned(),
        status: "PASS",
        source_sha256: hex(&Sha256::digest(&bytes)),
        source_bytes: bytes.len(),
        books: structure.books.len(),
        chapters: structure.chapters.len(),
        token_count,
        output_signatures_equal: true,
        output_signature_blake3: expected_signature,
        cache_state: "source resident in memory before timing; cold-cache and disk-read time excluded",
        timed_region: "token occurrence generation only; structure parse, signature checks, and index insertion excluded",
        unscored_warmup_pairs: WARMUP_PAIRS,
        paired_trials: args.trials,
        fast_path_median_speedup_percent: median_speedup,
        paired_bootstrap_95_percent_interval: interval,
        bootstrap_resamples: RESAMPLES,
        winner,
        winner_rule: "at least 5% median speedup and paired 95% bootstrap interval wholly beyond zero",
        reference_p50_ns: percentile_u128(&reference_ns, 50, 100),
        reference_p95_ns: percentile_u128(&reference_ns, 95, 100),
        fast_path_p50_ns: percentile_u128(&fast_path_ns, 50, 100),
        fast_path_p95_ns: percentile_u128(&fast_path_ns, 95, 100),
        raw_pairs,
        source_text_persisted: false,
        token_data_persisted: false,
    })
}

fn measure(
    source: &str,
    structure: &Structure,
    candidate: Candidate,
    expected_signature: &str,
) -> Result<u128> {
    let started = Instant::now();
    let output = tokenize_corpus(source, structure, candidate);
    let elapsed = started.elapsed().as_nanos();
    if signature(&output) != expected_signature {
        return Err(invalid(format!("{} output mismatch", candidate.name())));
    }
    Ok(elapsed)
}

fn tokenize_corpus(
    source: &str,
    structure: &Structure,
    candidate: Candidate,
) -> Vec<Vec<Occurrence>> {
    structure
        .chapters
        .iter()
        .map(|chapter| {
            let text = &source[chapter.body_start..chapter.end];
            match candidate {
                Candidate::PhoenixCharsReference => tokenize_chars_reference(text),
                Candidate::AsciiByteFastPath => tokenize_ascii_fast(text),
            }
        })
        .collect()
}

fn tokenize_chars_reference(text: &str) -> Vec<Occurrence> {
    let mut output = Vec::with_capacity(text.len() / 6);
    let mut token = String::with_capacity(24);
    let mut position = 0_u32;
    let mut segment = 0_u32;
    for character in text.chars() {
        if character.is_alphanumeric() || character == '_' {
            token.extend(character.to_lowercase());
            continue;
        }
        flush(&mut token, &mut output, &mut position, segment);
        if matches!(character, '.' | '!' | '?' | '\n' | '\r') {
            segment = segment.saturating_add(1);
        }
    }
    flush(&mut token, &mut output, &mut position, segment);
    output
}

fn tokenize_ascii_fast(text: &str) -> Vec<Occurrence> {
    let bytes = text.as_bytes();
    let mut output = Vec::with_capacity(text.len() / 6);
    let mut token = String::with_capacity(24);
    let mut position = 0_u32;
    let mut segment = 0_u32;
    let mut cursor = 0;
    while cursor < bytes.len() {
        let byte = bytes[cursor];
        if byte.is_ascii() {
            if byte.is_ascii_alphanumeric() || byte == b'_' {
                token.push((byte as char).to_ascii_lowercase());
            } else {
                flush(&mut token, &mut output, &mut position, segment);
                if matches!(byte, b'.' | b'!' | b'?' | b'\n' | b'\r') {
                    segment = segment.saturating_add(1);
                }
            }
            cursor += 1;
            continue;
        }
        let character = text[cursor..]
            .chars()
            .next()
            .expect("cursor remains on a UTF-8 boundary");
        if character.is_alphanumeric() || character == '_' {
            token.extend(character.to_lowercase());
        } else {
            flush(&mut token, &mut output, &mut position, segment);
            if matches!(character, '.' | '!' | '?' | '\n' | '\r') {
                segment = segment.saturating_add(1);
            }
        }
        cursor += character.len_utf8();
    }
    flush(&mut token, &mut output, &mut position, segment);
    output
}

fn flush(token: &mut String, output: &mut Vec<Occurrence>, position: &mut u32, segment: u32) {
    if token.is_empty() {
        return;
    }
    output.push(Occurrence {
        token: CompactString::from(token.as_str()),
        position: *position,
        segment,
    });
    *position = position.saturating_add(1);
    token.clear();
}

fn signature(output: &[Vec<Occurrence>]) -> String {
    let mut hash = Hasher::new_derive_key("phoenix-forge/enoch-tokenizer-parity/v1");
    for (chapter_index, tokens) in output.iter().enumerate() {
        hash.update(&(chapter_index as u64).to_le_bytes());
        hash.update(&(tokens.len() as u64).to_le_bytes());
        for occurrence in tokens {
            hash.update(&(occurrence.token.len() as u64).to_le_bytes());
            hash.update(occurrence.token.as_bytes());
            hash.update(&occurrence.position.to_le_bytes());
            hash.update(&occurrence.segment.to_le_bytes());
        }
    }
    hex(hash.finalize().as_bytes())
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
    let mut trials = 25;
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
    use super::{tokenize_ascii_fast, tokenize_chars_reference};

    #[test]
    fn ascii_fast_path_matches_reference_for_enoch_style_text() {
        let text = "CHAPTER 1\r\nIn the beginning, Enoch walked. Names_42 and O'Neil!\n";
        assert_eq!(tokenize_ascii_fast(text), tokenize_chars_reference(text));
    }

    #[test]
    fn unicode_fallback_preserves_expanding_lowercase_and_positions() {
        let text = "Straße İSTANBUL Καλημέρα 中文.";
        assert_eq!(tokenize_ascii_fast(text), tokenize_chars_reference(text));
    }
}
