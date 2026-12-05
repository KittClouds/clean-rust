//! O1 closeout: live workspace allocation (net requested bytes) at engine build, workspace
//! creation and after warm-up, on the same SCALE corpora as osel_alloc. Diagnostic only.
//!
//! A counting global allocator (this binary only) measures heap allocation calls and requested bytes
//! separately for (a) the retrieval path (`acquire_score`) and (b) the comprehensive observation path
//! (`v3_inventory_into`). Usage: osel_alloc <regime|r23> <seed> <ndocs> <out.json>
//! Corpus and query generators are copied verbatim from `osel_timing.rs`.

use std::alloc::{GlobalAlloc, Layout, System};
use std::cell::{Cell, RefCell};
use std::fs::{self, OpenOptions};
use std::io::{BufWriter, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};

use anyhow::{anyhow, bail, Context, Result};
use gen_engine::{CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, QueryWorkspace, TelemetryOff, V3Config};
use gen_engine::ig01m_output::{ExpectedPopulation, Observation, PopulationWriter};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use hashbrown::{HashMap, HashSet};
use gen_engine::ig01m_atlas::{ExactRecordStream, StreamKind, StreamReceipt};
use gen_engine::pos_store::{encode_span, put_varint};
use gen_engine::direct_runtime::DensePos;

const CANDIDATE_LIMIT: usize = 150;

struct Counting;
static ALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static ALLOC_BYTES: AtomicU64 = AtomicU64::new(0);
static LIVE: std::sync::atomic::AtomicI64 = std::sync::atomic::AtomicI64::new(0);
static PEAK_LIVE: std::sync::atomic::AtomicI64 = std::sync::atomic::AtomicI64::new(0);

#[inline]
fn record_live_delta(delta: i64) {
    let live = LIVE.fetch_add(delta, Relaxed) + delta;
    PEAK_LIVE.fetch_max(live, Relaxed);
}

unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        ALLOC_CALLS.fetch_add(1, Relaxed);
        ALLOC_BYTES.fetch_add(layout.size() as u64, Relaxed);
        let ptr = System.alloc(layout);
        if !ptr.is_null() {
            record_live_delta(layout.size() as i64);
        }
        ptr
    }
    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        ALLOC_CALLS.fetch_add(1, Relaxed);
        ALLOC_BYTES.fetch_add(layout.size() as u64, Relaxed);
        let ptr = System.alloc_zeroed(layout);
        if !ptr.is_null() {
            record_live_delta(layout.size() as i64);
        }
        ptr
    }
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        ALLOC_CALLS.fetch_add(1, Relaxed);
        ALLOC_BYTES.fetch_add(new_size as u64, Relaxed);
        let new_ptr = System.realloc(ptr, layout, new_size);
        if !new_ptr.is_null() {
            record_live_delta(new_size as i64 - layout.size() as i64);
        }
        new_ptr
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        LIVE.fetch_sub(layout.size() as i64, Relaxed);
        System.dealloc(ptr, layout)
    }
}

#[global_allocator]
static GLOBAL: Counting = Counting;

fn snap() -> (u64, u64) {
    (ALLOC_CALLS.load(Relaxed), ALLOC_BYTES.load(Relaxed))
}

struct Rng(u64);
impl Rng {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E3779B97F4A7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58476D1CE4E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D049BB133111EB);
        z ^ (z >> 31)
    }
    fn unit(&mut self) -> f64 {
        (self.next() >> 11) as f64 / (1u64 << 53) as f64
    }
}

const VOCAB: usize = 50_000;

fn term(id: usize) -> String {
    let mut n = id;
    let mut s = String::from("t");
    let digits = b"0123456789abcdefghijklmnopqrstuvwxyz";
    let mut buf = Vec::new();
    loop {
        buf.push(digits[n % 36]);
        n /= 36;
        if n == 0 {
            break;
        }
    }
    buf.reverse();
    s.push_str(std::str::from_utf8(&buf).unwrap());
    s
}

fn sample_id(regime: &str, rng: &mut Rng) -> usize {
    let u = rng.unit();
    let v = VOCAB as f64;
    match regime {
        "ubiquitous" => (100f64.powf(u)) as usize,
        "moderate" => (100.0 * 50f64.powf(u)) as usize,
        "rare" => 5_000 + (u * (v - 5_000.0)) as usize,
        _ => (v.powf(u)) as usize,
    }
    .min(VOCAB - 1)
}

fn corpus(docs: usize, len: usize, regime: &str, burst: f64, id_rate: f64, seed: u64) -> (Vec<String>, usize) {
    let mut rng = Rng(seed);
    let mut out = Vec::with_capacity(docs);
    let mut ids_docs = 0usize;
    for d in 0..docs {
        let mut toks: Vec<String> = (0..len).map(|_| term(sample_id(regime, &mut rng))).collect();
        if rng.unit() < burst {
            let t = term(sample_id(regime, &mut rng));
            for _ in 0..4 {
                let p = (rng.next() as usize) % len;
                toks[p] = t.clone();
            }
        }
        if rng.unit() < id_rate {
            let p = (rng.next() as usize) % len;
            toks[p] = format!("c{}-{}", d % 997, (rng.next() % 90) + 10);
            ids_docs += 1;
        }
        out.push(toks.join(" "));
    }
    (out, ids_docs)
}

fn queries(corp: &[String], groups: usize, n: usize, seed: u64) -> Vec<String> {
    let mut rng = Rng(seed ^ 0xABCD_EF01);
    (0..n)
        .map(|_| {
            let d = (rng.next() as usize) % corp.len();
            let words: Vec<&str> = corp[d].split(' ').collect();
            (0..groups).map(|_| words[(rng.next() as usize) % words.len()].to_string()).collect::<Vec<_>>().join(" ")
        })
        .collect()
}

fn plan(query: &str) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(CANDIDATE_LIMIT),
        menu_depth: 24,
        budget: DeliveryBudget { items: 24, bytes: 32_768, tokens: Some(1_500) },
    }
}

fn passage(id: u64, title: String, text: String) -> PassageRecord {
    PassageRecord {
        id,
        title,
        text,
        attachment_bytes: 0,
        validity_from_ms: None,
        validity_to_ms: None,
        revision_group: None,
        is_stale_revision: false,
    }
}

fn passage_source_sha256(passages: &[PassageRecord]) -> String {
    let mut hash = Sha256::new();
    for passage in passages {
        hash.update(passage.id.to_le_bytes());
        hash.update((passage.title.len() as u64).to_le_bytes());
        hash.update(passage.title.as_bytes());
        hash.update((passage.text.len() as u64).to_le_bytes());
        hash.update(passage.text.as_bytes());
    }
    format!("{:x}", hash.finalize())
}

struct TermStats {
    channel: u8,
    term_id: u32,
    term_digest: [u8; 32],
    posting_count: u32,
    stored_df: Option<u32>,
    docs: HashSet<u64>,
    patterns: HashMap<u32, u32>,
    min_gap: u64,
    max_gap: u64,
    gap_sum: u128,
    gap_count: u64,
    xor_widths: [u64; 33],
    previous_impact: Option<u32>,
}

impl Default for TermStats {
    fn default() -> Self {
        Self {
            channel: 0,
            term_id: 0,
            term_digest: [0; 32],
            posting_count: 0,
            stored_df: None,
            docs: HashSet::new(),
            patterns: HashMap::new(),
            min_gap: 0,
            max_gap: 0,
            gap_sum: 0,
            gap_count: 0,
            xor_widths: [0; 33],
            previous_impact: None,
        }
    }
}

fn digest_hex(value: &[u8]) -> String {
    let mut out = String::with_capacity(value.len() * 2);
    for byte in value {
        use std::fmt::Write as _;
        let _ = write!(out, "{byte:02x}");
    }
    out
}

fn sidecar(path: &Path, suffix: &str) -> PathBuf {
    let mut value = path.as_os_str().to_os_string();
    value.push(suffix);
    PathBuf::from(value)
}

fn receipt_json(receipt: &StreamReceipt) -> Value {
    json!({
        "path": receipt.path,
        "role": format!("{:?}", receipt.role),
        "kind": format!("{:?}", receipt.kind),
        "source_sha256": receipt.source_sha256,
        "record_count": receipt.record_count,
        "data_bytes": receipt.data_bytes,
        "records_sha256": receipt.records_sha256,
        "exact_match": receipt.exact_match,
        "mismatch_count": receipt.mismatch_count,
        "first_mismatch_record": receipt.first_mismatch_record,
    })
}

fn flush_term<W: Write>(writer: &mut W, term: TermStats, channel_masks: &HashMap<[u8; 32], u8>, doc_count: usize) -> std::io::Result<()> {
    let mut patterns: Vec<_> = term.patterns.into_iter().collect();
    patterns.sort_unstable_by_key(|(bits, _)| *bits);
    let mask = channel_masks.get(&term.term_digest).copied().unwrap_or(0);
    write!(writer, "{{\"channel\":{},\"term_id\":{},\"term_sha256\":\"{}\",\"posting_count\":{},\"stored_df\":{},\"computed_df\":{},\"density\":{:.12},\"logical_record_bytes\":{},\"gap_min\":{},\"gap_max\":{},\"gap_mean\":{:.6},\"cross_channel_mask\":{},\"impact_patterns\":[",
        term.channel, term.term_id, digest_hex(&term.term_digest), term.posting_count,
        term.stored_df.map_or_else(|| "null".to_string(), |n| n.to_string()),
        term.docs.len(), if doc_count == 0 { 0.0 } else { term.docs.len() as f64 / doc_count as f64 },
        u64::from(term.posting_count) * 8, term.min_gap, term.max_gap,
        if term.gap_count == 0 { 0.0 } else { term.gap_sum as f64 / term.gap_count as f64 }, mask)?;
    for (index, (bits, count)) in patterns.iter().enumerate() {
        if index != 0 { writer.write_all(b",")?; }
        write!(writer, "[{},{}]", bits, count)?;
    }
    writer.write_all(b"],\"impact_pattern_count\":")?;
    write!(writer, "{},\"adjacent_impact_xor_widths\":[", patterns.len())?;
    for (index, width_count) in term.xor_widths.iter().enumerate() {
        if index != 0 { writer.write_all(b",")?; }
        write!(writer, "{}", width_count)?;
    }
    writer.write_all(b"]}\n")
}

fn posting_census(engine: &GenEngine, source_sha: &str, output: &Path, role: &str, reference: Option<&Path>, doc_count: usize) -> Result<Value> {
    let postings_path = sidecar(output, ".postings.ig01m.bin");
    let terms_path = sidecar(output, ".terms.ig01m.jsonl");
    let cross_path = sidecar(output, ".cross-channel.ig01m.json");
    let mut channel_masks: HashMap<[u8; 32], u8> = HashMap::new();
    engine.ig01m_visit_postings(
        |channel, _, term, _, _| {
            if let Some(term) = term {
                let digest: [u8; 32] = Sha256::digest(term.as_bytes()).into();
                *channel_masks.entry(digest).or_insert(0) |= 1_u8 << channel;
            }
        },
        |_, _, _, _, _| {},
    );
    let stream = match role {
        "reference" => ExactRecordStream::reference(&postings_path, StreamKind::Postings, source_sha)?,
        "compare" => ExactRecordStream::compare(reference.context("posting reference required")?, StreamKind::Postings, source_sha)?,
        _ => bail!("role must be reference or compare"),
    };
    let stream = RefCell::new(stream);
    let write_terms = role == "reference";
    let term_file = if write_terms {
        Some(BufWriter::new(OpenOptions::new().write(true).create_new(true).open(&terms_path)?))
    } else {
        None
    };
    let terms = RefCell::new(term_file);
    let current: RefCell<Option<TermStats>> = RefCell::new(None);
    let callback_error: RefCell<Option<anyhow::Error>> = RefCell::new(None);
    let total_postings = Cell::new(0_u64);
    let total_terms = Cell::new(0_u64);
    let descriptor = RefCell::new(Vec::with_capacity(42));
    let record = RefCell::new(Vec::with_capacity(26));
    engine.ig01m_visit_postings(
        |channel, term_id, term_text, posting_count, stored_df| {
            if let Some(previous) = current.borrow_mut().take() {
                if let Some(writer) = terms.borrow_mut().as_mut() {
                    if let Err(error) = flush_term(writer, previous, &channel_masks, doc_count) {
                        *callback_error.borrow_mut() = Some(error.into());
                    }
                }
            }
            let digest: [u8; 32] = term_text.map_or([0; 32], |text| Sha256::digest(text.as_bytes()).into());
            let mut descriptor = descriptor.borrow_mut();
            descriptor.clear();
            descriptor.push(0x10);
            descriptor.push(channel);
            descriptor.extend_from_slice(&term_id.to_le_bytes());
            descriptor.extend_from_slice(&posting_count.to_le_bytes());
            descriptor.extend_from_slice(&stored_df.unwrap_or(u32::MAX).to_le_bytes());
            descriptor.extend_from_slice(&digest);
            if callback_error.borrow().is_none() {
                if let Err(error) = stream.borrow_mut().push(&descriptor) { *callback_error.borrow_mut() = Some(error.into()); }
            }
            total_terms.set(total_terms.get() + 1);
            *current.borrow_mut() = write_terms.then(|| TermStats {
                channel, term_id, term_digest: digest, posting_count, stored_df,
                min_gap: u64::MAX, ..TermStats::default()
            });
        },
        |channel, term_id, external_doc, gap, impact_bits| {
            total_postings.set(total_postings.get() + 1);
            if callback_error.borrow().is_none() {
                let mut record = record.borrow_mut();
                record.clear();
                record.extend_from_slice(&[0x11, channel]);
                put_varint(&mut record, u64::from(term_id));
                put_varint(&mut record, external_doc);
                put_varint(&mut record, gap);
                record.extend_from_slice(&impact_bits.to_le_bytes());
                if let Err(error) = stream.borrow_mut().push(&record) { *callback_error.borrow_mut() = Some(error.into()); }
            }
            if let Some(term) = current.borrow_mut().as_mut() {
                term.docs.insert(external_doc);
                term.patterns.entry(impact_bits).and_modify(|n| *n += 1).or_insert(1);
                term.min_gap = term.min_gap.min(gap);
                term.max_gap = term.max_gap.max(gap);
                term.gap_sum += u128::from(gap);
                term.gap_count += 1;
                if let Some(previous) = term.previous_impact {
                    let width = 32 - (previous ^ impact_bits).leading_zeros();
                    term.xor_widths[width as usize] += 1;
                }
                term.previous_impact = Some(impact_bits);
            }
        },
    );
    if let Some(term) = current.into_inner() {
        if let Some(writer) = terms.borrow_mut().as_mut() {
            flush_term(writer, term, &channel_masks, doc_count)?;
        }
    }
    if let Some(error) = callback_error.into_inner() { return Err(error); }
    if let Some(mut terms) = terms.into_inner() {
        terms.flush()?;
        terms.get_ref().sync_all()?;
    }
    let posting_receipt = stream.into_inner().finish()?;
    let mut channel_summary = [0_u64; 5];
    for mask in channel_masks.values() {
        channel_summary[mask.count_ones().saturating_sub(1) as usize] += 1;
    }
    let cross = json!({
        "unique_term_surfaces": channel_masks.len(),
        "present_in_1_channel": channel_summary[0],
        "present_in_2_channels": channel_summary[1],
        "present_in_3_channels": channel_summary[2],
        "present_in_4_channels": channel_summary[3],
        "present_in_5_channels": channel_summary[4]
    });
    if role == "reference" {
        fs::write(&cross_path, serde_json::to_vec_pretty(&cross)?)?;
    }
    Ok(json!({
        "terms_path": if write_terms { Some(terms_path) } else { None::<PathBuf> },
        "cross_channel_path": if role == "reference" { Some(cross_path) } else { None::<PathBuf> },
        "term_count": total_terms.get(),
        "posting_count": total_postings.get(),
        "ordered_stream": receipt_json(&posting_receipt),
        "cross_channel_summary": cross,
    }))
}

#[derive(Default)]
struct NamespaceStats {
    spans: u64,
    occurrences: u64,
    field_counts: [u64; 2],
    min_position: u32,
    max_position: u32,
    min_segment: u16,
    max_segment: u16,
    nonmonotone_positions: u64,
    adjacent_duplicate_occurrences: u64,
}

fn occurrence_census(engine: &GenEngine, source_sha: &str, output: &Path, role: &str, reference: Option<&Path>) -> Result<Value> {
    let stream_path = sidecar(output, ".occurrences.ig01m.bin");
    let stats_path = sidecar(output, ".occurrence-stats.ig01m.json");
    let mut stream = match role {
        "reference" => ExactRecordStream::reference(&stream_path, StreamKind::Occurrences, source_sha)?,
        "compare" => ExactRecordStream::compare(reference.context("occurrence reference required")?, StreamKind::Occurrences, source_sha)?,
        _ => bail!("role must be reference or compare"),
    };
    let mut stats: [NamespaceStats; 5] = std::array::from_fn(|_| NamespaceStats::default());
    let mut callback_error: Option<anyhow::Error> = None;
    let mut encoded = Vec::new();
    let mut record = Vec::new();
    engine.ig01m_visit_occurrence_spans(|namespace, doc, term_id, rows: &[DensePos]| {
        encoded.clear();
        record.clear();
        if encoded.capacity() < rows.len().saturating_mul(3).saturating_add(4) {
            encoded.reserve(rows.len().saturating_mul(3).saturating_add(4));
        }
        if record.capacity() < rows.len().saturating_mul(3).saturating_add(20) {
            record.reserve(rows.len().saturating_mul(3).saturating_add(20));
        }
        record.extend_from_slice(&[0x20, namespace]);
        put_varint(&mut record, doc);
        put_varint(&mut record, u64::from(term_id));
        if let Err(error) = encode_span(rows, &mut encoded) {
            callback_error = Some(anyhow!("occurrence span encoding failed: {error:?}"));
            return;
        }
        put_varint(&mut record, encoded.len() as u64);
        record.extend_from_slice(&encoded);
        if callback_error.is_none() {
            if let Err(error) = stream.push(&record) { callback_error = Some(error.into()); }
        }
        let entry = &mut stats[namespace as usize];
        entry.spans += 1;
        let had_prior_occurrences = entry.occurrences != 0;
        entry.occurrences += rows.len() as u64;
        let mut prev: Option<DensePos> = None;
        for (row_index, row) in rows.iter().enumerate() {
            if row.field < 2 { entry.field_counts[row.field as usize] += 1; }
            entry.min_position = if !had_prior_occurrences && row_index == 0 { row.pos } else { entry.min_position.min(row.pos) };
            entry.max_position = entry.max_position.max(row.pos);
            entry.min_segment = if !had_prior_occurrences && row_index == 0 { row.seg } else { entry.min_segment.min(row.seg) };
            entry.max_segment = entry.max_segment.max(row.seg);
            if let Some(previous) = prev {
                if row.pos < previous.pos { entry.nonmonotone_positions += 1; }
                if *row == previous { entry.adjacent_duplicate_occurrences += 1; }
            }
            prev = Some(*row);
        }
    }).map_err(|error| anyhow!("native occurrence traversal failed: {error:?}"))?;
    if let Some(error) = callback_error { return Err(error); }
    let receipt = stream.finish()?;
    let rows: Vec<_> = stats.iter().enumerate().map(|(namespace, value)| json!({
        "namespace": namespace,
        "spans": value.spans,
        "occurrences": value.occurrences,
        "field_counts": value.field_counts,
        "position_min": value.min_position,
        "position_max": value.max_position,
        "segment_min": value.min_segment,
        "segment_max": value.max_segment,
        "nonmonotone_positions": value.nonmonotone_positions,
        "adjacent_duplicate_occurrences": value.adjacent_duplicate_occurrences
    })).collect();
    fs::write(&stats_path, serde_json::to_vec_pretty(&json!({"namespaces": rows}))?)?;
    Ok(json!({"stats_path": stats_path, "ordered_stream": receipt_json(&receipt), "namespaces": rows}))
}

#[cfg(feature = "idx_p2")]
fn p2_header_census(engine: &GenEngine, source_sha: &str, output: &Path) -> Result<Value> {
    let stream_path = sidecar(output, ".p2-headers.ig01m.bin");
    let summary_path = sidecar(output, ".p2-header-stats.ig01m.json");
    let stream = RefCell::new(ExactRecordStream::standalone(&stream_path, StreamKind::P2Headers, source_sha)?);
    let blocks = Cell::new(0_u64);
    let headers = Cell::new(0_u64);
    let block_bytes = Cell::new(0_u64);
    let prefix_widths = RefCell::new([0_u64; 6]);
    let header_widths = RefCell::new([0_u64; 11]);
    let payload_widths = RefCell::new([0_u64; 33]);
    let zero_key_deltas = Cell::new(0_u64);
    let max_key_delta = Cell::new(0_u32);
    let header_bytes = Cell::new(0_u64);
    let payload_bytes = Cell::new(0_u64);
    let blocks_incomplete = Cell::new(false);
    let block_record = RefCell::new(Vec::with_capacity(24));
    let header_record = RefCell::new(Vec::with_capacity(40));
    engine.ig01m_visit_stream_headers(|block| {
        blocks.set(blocks.get() + 1);
        block_bytes.set(block_bytes.get() + u64::from(block.end.saturating_sub(block.start)));
        let width = usize::from(block.count_prefix_bytes).min(prefix_widths.borrow().len() - 1);
        prefix_widths.borrow_mut()[width] += 1;
        let mut block_record = block_record.borrow_mut();
        block_record.clear();
        block_record.push(0x30);
        put_varint(&mut block_record, u64::from(block.doc));
        block_record.push(block.namespace);
        put_varint(&mut block_record, u64::from(block.start));
        put_varint(&mut block_record, u64::from(block.end));
        put_varint(&mut block_record, u64::from(block.span_count));
        block_record.push(block.count_prefix_bytes);
        if stream.borrow_mut().push(&block_record).is_err() { blocks_incomplete.set(true); }
    }, |header| {
        headers.set(headers.get() + 1);
        header_bytes.set(header_bytes.get() + u64::from(header.header_bytes));
        payload_bytes.set(payload_bytes.get() + u64::from(header.encoded_payload_bytes));
        if header.key_delta == 0 { zero_key_deltas.set(zero_key_deltas.get() + 1); }
        max_key_delta.set(max_key_delta.get().max(header.key_delta));
        let hw = usize::from(header.header_bytes).min(header_widths.borrow().len() - 1);
        header_widths.borrow_mut()[hw] += 1;
        let pw = (u32::BITS - header.encoded_payload_bytes.leading_zeros()) as usize;
        let width_index = pw.min(payload_widths.borrow().len() - 1);
        payload_widths.borrow_mut()[width_index] += 1;
        let mut header_record = header_record.borrow_mut();
        header_record.clear();
        header_record.push(0x31);
        put_varint(&mut header_record, u64::from(header.doc));
        header_record.push(header.namespace);
        put_varint(&mut header_record, u64::from(header.ordinal));
        put_varint(&mut header_record, u64::from(header.header_start));
        put_varint(&mut header_record, u64::from(header.payload_start));
        put_varint(&mut header_record, u64::from(header.payload_end));
        put_varint(&mut header_record, u64::from(header.key_before));
        put_varint(&mut header_record, u64::from(header.key_delta));
        put_varint(&mut header_record, u64::from(header.key_after));
        put_varint(&mut header_record, u64::from(header.encoded_payload_bytes));
        header_record.push(header.header_bytes);
        if stream.borrow_mut().push(&header_record).is_err() { blocks_incomplete.set(true); }
    }).map_err(|error| anyhow!("P2 header traversal failed: {error:?}"))?;
    if blocks_incomplete.get() { bail!("P2 header sidecar write failed"); }
    let receipt = stream.into_inner().finish()?;
    let prefix_widths = prefix_widths.into_inner();
    let header_widths = header_widths.into_inner();
    let payload_widths = payload_widths.into_inner();
    let block_bytes = block_bytes.get();
    let header_bytes = header_bytes.get();
    let payload_bytes = payload_bytes.get();
    let stats = json!({
        "block_count": blocks.get(),
        "header_count": headers.get(),
        "stream_block_bytes": block_bytes,
        "header_bytes": header_bytes,
        "payload_bytes": payload_bytes,
        "header_plus_payload_reconciles": header_bytes + payload_bytes == block_bytes - prefix_widths.iter().enumerate().map(|(w,n)| (w as u64) * n).sum::<u64>(),
        "count_prefix_width_histogram": prefix_widths,
        "header_width_histogram": header_widths,
        "payload_length_value_bits_histogram": payload_widths.to_vec(),
        "zero_key_delta_count": zero_key_deltas.get(),
        "maximum_key_delta": max_key_delta.get(),
        "restart_state_required": ["document_id", "namespace_id", "stream_block_end", "span_ordinal", "previous_term_key", "payload_start_and_length"]
    });
    fs::write(&summary_path, serde_json::to_vec_pretty(&stats)?)?;
    Ok(json!({"stats_path": summary_path, "ordered_stream": receipt_json(&receipt), "stats": stats}))
}

/// One timed sample: acquisition, select, pack (microseconds) and the stage marks of the acquisition.

fn main() -> Result<()> {
    use std::sync::atomic::Ordering::Relaxed as R;
    let a: Vec<String> = std::env::args().skip(1).collect();
    let regime = a.first().context("regime")?.clone();
    let seed: u64 = a.get(1).context("seed")?.parse()?;
    let ndocs: usize = a.get(2).context("ndocs")?.parse()?;
    let out = PathBuf::from(a.get(3).context("out")?);
    let attempt_id = a.get(4).cloned().unwrap_or_else(|| {
        format!("ig01m-a003-idx-anatomy-{regime}-{seed}-{ndocs}")
    });
    let atlas_role = a.get(5).filter(|role| role.as_str() != "none").map(String::as_str);
    let posting_reference = a.get(6).map(PathBuf::from);
    let occurrence_reference = a.get(7).map(PathBuf::from);
    let treatment = a.get(8).map(String::as_str).unwrap_or("none");
    if !matches!(treatment, "none" | "exact_capacity") {
        bail!("treatment must be none or exact_capacity");
    }
    let (corp, _) = corpus(ndocs, 64, &regime, 0.1, 0.05, seed);
    let passages: Vec<PassageRecord> = corp.iter().enumerate().map(|(i, s)| passage(i as u64, String::new(), s.clone())).collect();
    let source_sha256 = passage_source_sha256(&passages);
    let base = LIVE.load(R);
    PEAK_LIVE.store(base, R);
    let build_alloc_before = snap();
    let mut e = GenEngine::build_v3(&passages, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)?;
    let build_alloc_after = snap();
    let engine_live = LIVE.load(R) - base;
    let construction_peak_extra = PEAK_LIVE.load(R).saturating_sub(base);
    let pre_capacity_components = if treatment == "exact_capacity" {
        Some(e.allocation_anatomy())
    } else {
        None
    };
    let compaction_live_before = LIVE.load(R);
    let compaction_alloc_before = snap();
    let compaction_started = std::time::Instant::now();
    if treatment == "exact_capacity" {
        e.compact_exact_capacities();
    }
    let compaction_elapsed_ns = compaction_started.elapsed().as_nanos() as u64;
    let compaction_alloc_after = snap();
    let compaction_live_after = LIVE.load(R);
    let treatment_peak_extra = PEAK_LIVE.load(R).saturating_sub(base);
    let rows = e.allocation_anatomy();
    let len_sum: usize = rows.iter().map(|r| r.1).sum();
    let cap_sum: usize = rows.iter().map(|r| r.2).sum();
    let comps: Vec<serde_json::Value> = rows.iter().map(|(n, l, c)| json!({"component": n, "len_bytes": l, "capacity_bytes": c, "slack_bytes": c - l})).collect();
    let pre_comps: Option<Vec<serde_json::Value>> = pre_capacity_components.map(|pre| {
        pre.into_iter().map(|(n, l, c)| json!({"component": n, "len_bytes": l, "capacity_bytes": c, "slack_bytes": c - l})).collect()
    });
    drop(rows);
    let census_live_delta = LIVE.load(R) - compaction_live_after;
    let atlas = if let Some(role) = atlas_role {
        let postings = posting_census(&e, &source_sha256, &out, role, posting_reference.as_deref(), ndocs)?;
        let occurrences = occurrence_census(&e, &source_sha256, &out, role, occurrence_reference.as_deref())?;
        #[cfg(feature = "idx_p2")]
        let p2_headers = Some(p2_header_census(&e, &source_sha256, &out)?);
        #[cfg(not(feature = "idx_p2"))]
        let p2_headers: Option<Value> = None;
        Some(json!({"postings": postings, "occurrences": occurrences, "p2_headers": p2_headers}))
    } else {
        None
    };
    let census_alloc_after = snap();
    drop(e);
    let after_engine_drop = LIVE.load(R) - base;
    let export_alloc_before = snap();
    let doc = json!({
        "schema": "genesis_idx_cold_01.anatomy/v2",
        "regime": regime, "seed": seed, "docs": ndocs,
        "treatment": treatment,
        "source_sha256": source_sha256,
        "pre_build_baseline_live_bytes": base,
        "construction_peak_extra_bytes": construction_peak_extra,
        "construction_gross_alloc_calls": build_alloc_after.0 - build_alloc_before.0,
        "construction_gross_requested_bytes": build_alloc_after.1 - build_alloc_before.1,
        "engine_live_bytes": engine_live,
        "engine_live_after_capacity_treatment_bytes": compaction_live_after - base,
        "capacity_treatment": {
            "treatment": treatment,
            "elapsed_ns": compaction_elapsed_ns,
            "gross_allocation_calls": compaction_alloc_after.0 - compaction_alloc_before.0,
            "gross_requested_bytes": compaction_alloc_after.1 - compaction_alloc_before.1,
            "live_delta_bytes": compaction_live_after - compaction_live_before,
            "peak_extra_from_baseline_bytes": treatment_peak_extra,
            "before_components": pre_comps,
            "after_components": comps
        },
        "census_gross_alloc_calls": census_alloc_after.0 - build_alloc_after.0,
        "census_gross_requested_bytes": census_alloc_after.1 - build_alloc_after.1,
        "census_net_live_bytes": census_live_delta,
        "post_engine_drop_live_delta_bytes": after_engine_drop,
        "modelled_len_bytes_sum": len_sum,
        "modelled_capacity_bytes_sum": cap_sum,
        "unattributed_vs_capacity_bytes": engine_live as i64 - cap_sum as i64,
        "unattributed_vs_len_bytes": engine_live as i64 - len_sum as i64,
        "components": comps,
        "exact_information_atlas": atlas,
    });
    let report_bytes = serde_json::to_vec_pretty(&doc)?;
    let serialized = snap();
    fs::write(&out, &report_bytes)?;

    // Keep the historical single-document JSON report shape, while adding an
    // append-only, independently verifiable completion stream beside it.
    let report_sha256 = format!("{:x}", Sha256::digest(&report_bytes));
    let mut observation_path = out.as_os_str().to_os_string();
    observation_path.push(".ig01m.jsonl");
    let expected = ExpectedPopulation {
        attempt_id: attempt_id.clone(),
        workload_id: format!("idx_anatomy:{regime}:seed={seed}:docs={ndocs}"),
        source_sha256: source_sha256.clone(),
        observation_count: 1,
    };
    let mut writer = PopulationWriter::create(PathBuf::from(observation_path), expected.clone())?;
    writer.append(&Observation {
        attempt_id,
        workload_id: expected.workload_id.clone(),
        source_sha256,
        sequence: 0,
        payload: json!({
            "report_path": out,
            "report_sha256": report_sha256,
            "report": doc,
        }),
    }).map_err(anyhow::Error::msg)?;
    let receipt = writer.finish().map_err(anyhow::Error::msg)?;
    let export_alloc_after = snap();
    println!("wrote {}", out.display());
    println!("lifecycle baseline={} build_peak_extra={} engine_live={} census_net={} post_drop_delta={}", base, construction_peak_extra, engine_live, census_live_delta, after_engine_drop);
    println!("census_alloc_calls={} census_requested_bytes={} doc_serialize_alloc_calls={} doc_serialize_requested_bytes={} output_binding_alloc_calls={} output_binding_requested_bytes={}",
        census_alloc_after.0 - build_alloc_after.0, census_alloc_after.1 - build_alloc_after.1,
        serialized.0 - export_alloc_before.0, serialized.1 - export_alloc_before.1,
        export_alloc_after.0 - serialized.0, export_alloc_after.1 - serialized.1);
    println!("verified {} observation record(s), sha256={}", receipt.observation_count, receipt.observation_sha256);
    Ok(())
}
