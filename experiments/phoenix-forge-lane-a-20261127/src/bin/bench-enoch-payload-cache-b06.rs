//! B06 transient structural payload-cache qualification for Complete Enoch.
//!
//! The source is read once and held only in memory. Cache entries are Arc-backed
//! chapter range/hash products. No source text or parsed payload is written.

use anyhow::{ensure, Context};
use hashbrown::HashMap;
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::{
    fs::{self, OpenOptions},
    io::Write,
    path::{Path, PathBuf},
    sync::Arc,
    time::Instant,
};

#[path = "../enoch_structure.rs"]
mod enoch_structure;

const SOURCE_DEFAULT: &str = r"D:\phoenix-forge-enoch-bench-20261128\THE COMPLETE Enoch.txt";
const SOURCE_ID: &str = "enoch:complete";
const SOURCE_BYTES: usize = 329_220;
const SOURCE_SHA256: &str = "1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df";
const EDIT_MARKER: &[u8] = b"\n[PHOENIX FORGE SYNTHETIC CACHE EDIT B06]\n";
const LOOKUP_ROUNDS: usize = 200_000;
const STRUCTURE_CONFIG: &[u8] = b"chapter-source-ranges-v1";

type Result<T> = anyhow::Result<T>;
type ForgeResult<T> = Result<T>;

fn invalid(message: impl Into<String>) -> anyhow::Error {
    anyhow::anyhow!(message.into())
}

#[derive(Clone, Debug, Eq, PartialEq, Hash)]
struct DocumentKey {
    source_id: &'static str,
    revision: [u8; 32],
    parser: [u8; 32],
    config: [u8; 32],
}

#[derive(Clone, Debug, Eq, PartialEq, Hash)]
struct ChapterKey {
    source_id: &'static str,
    parser: [u8; 32],
    config: [u8; 32],
    book: u32,
    chapter: u32,
    content: [u8; 32],
}

#[derive(Clone, Debug, Eq, PartialEq)]
struct ChapterPayload {
    book: u32,
    chapter: u32,
    content_len: usize,
    content_blake3: [u8; 32],
}

#[derive(Clone, Debug, Eq, PartialEq)]
struct ChapterBinding {
    heading_start: usize,
    body_start: usize,
    end: usize,
    payload: Arc<ChapterPayload>,
}

struct SourceSnapshot {
    source: Arc<[u8]>,
    structure: Arc<enoch_structure::Structure>,
    chapters: Vec<ChapterBinding>,
}

#[derive(Default)]
struct PayloadCache {
    documents: HashMap<DocumentKey, Arc<SourceSnapshot>>,
    chapters: HashMap<ChapterKey, Arc<ChapterPayload>>,
}

struct BuildOutcome {
    snapshot: Arc<SourceSnapshot>,
    document_hit: bool,
    chapter_reuses: usize,
    chapter_creates: usize,
}

impl PayloadCache {
    fn document_key(
        source_id: &'static str,
        source: &[u8],
        parser: [u8; 32],
        config: [u8; 32],
    ) -> DocumentKey {
        DocumentKey {
            source_id,
            revision: *blake3::hash(source).as_bytes(),
            parser,
            config,
        }
    }

    fn lookup_document(&self, key: &DocumentKey) -> Option<Arc<SourceSnapshot>> {
        self.documents.get(key).cloned()
    }

    fn build_or_reuse(
        &mut self,
        source_id: &'static str,
        source: Arc<[u8]>,
        parser: [u8; 32],
        config: [u8; 32],
    ) -> ForgeResult<BuildOutcome> {
        let key = Self::document_key(source_id, &source, parser, config);
        if let Some(snapshot) = self.lookup_document(&key) {
            return Ok(BuildOutcome {
                snapshot,
                document_hit: true,
                chapter_reuses: 0,
                chapter_creates: 0,
            });
        }
        let text = std::str::from_utf8(&source).context("source is not UTF-8")?;
        let structure = enoch_structure::parse_reference(text)?;
        ensure!(
            structure == enoch_structure::parse_memchr(text)?,
            "independent structural parsers disagree"
        );
        enoch_structure::validate_structure(text, &structure)?;
        let structure = Arc::new(structure);
        let mut chapters = Vec::with_capacity(structure.chapters.len());
        let mut chapter_reuses = 0;
        let mut chapter_creates = 0;
        for span in &structure.chapters {
            let bytes = text
                .as_bytes()
                .get(span.heading_start..span.end)
                .ok_or_else(|| invalid("chapter span is outside source buffer"))?;
            let content = *blake3::hash(bytes).as_bytes();
            let chapter_key = ChapterKey {
                source_id,
                parser,
                config,
                book: span.book,
                chapter: span.number,
                content,
            };
            if let Some(cached) = self.chapters.get(&chapter_key) {
                ensure!(
                    cached.book == span.book
                        && cached.chapter == span.number
                        && cached.content_len == bytes.len()
                        && cached.content_blake3 == content,
                    "chapter cache hit has incompatible content identity"
                );
                chapters.push(ChapterBinding {
                    heading_start: span.heading_start,
                    body_start: span.body_start,
                    end: span.end,
                    payload: Arc::clone(cached),
                });
                chapter_reuses += 1;
            } else {
                let payload = Arc::new(ChapterPayload {
                    book: span.book,
                    chapter: span.number,
                    content_len: bytes.len(),
                    content_blake3: content,
                });
                self.chapters.insert(chapter_key, Arc::clone(&payload));
                chapters.push(ChapterBinding {
                    heading_start: span.heading_start,
                    body_start: span.body_start,
                    end: span.end,
                    payload,
                });
                chapter_creates += 1;
            }
        }
        let snapshot = Arc::new(SourceSnapshot {
            source,
            structure,
            chapters,
        });
        self.documents.insert(key, Arc::clone(&snapshot));
        Ok(BuildOutcome {
            snapshot,
            document_hit: false,
            chapter_reuses,
            chapter_creates,
        })
    }
}

#[derive(Serialize)]
struct Receipt {
    receipt_id: &'static str,
    status: &'static str,
    source_id: &'static str,
    source_bytes: usize,
    source_sha256: String,
    source_read_count: u32,
    corpus_scope: &'static str,
    cache_payload: &'static str,
    persistent_parsed_data_written: bool,
    chapter_count: usize,
    cold_build_micros: u64,
    unchanged_lookup_rounds: usize,
    unchanged_document_cache_hits: usize,
    same_snapshot_arc_reused: bool,
    unchanged_lookup_micros: u64,
    edited_chapter_count: usize,
    edited_cache_miss: bool,
    edited_chapter_payloads_reused: usize,
    edited_chapter_payloads_created: usize,
    unchanged_chapter_arc_identity_verified: bool,
    edited_chapter_arc_identity_changed: bool,
    shifted_unchanged_ranges_rebound: bool,
    full_rebuild_payload_parity: bool,
    source_identity_isolation_verified: bool,
    parser_config_invalidation_verified: bool,
    qualification_limit: &'static str,
}

fn sha256(bytes: &[u8]) -> String {
    let mut hex = String::with_capacity(64);
    for byte in Sha256::digest(bytes) {
        use std::fmt::Write as _;
        let _ = write!(hex, "{byte:02x}");
    }
    hex
}

fn parser_hash() -> ForgeResult<[u8; 32]> {
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("src/enoch_structure.rs");
    Ok(*blake3::hash(&fs::read(path)?).as_bytes())
}

fn make_edit(source: &[u8]) -> ForgeResult<Arc<[u8]>> {
    let text = std::str::from_utf8(source).context("source is not UTF-8")?;
    let structure = enoch_structure::parse_reference(text)?;
    let insertion = structure
        .chapters
        .first()
        .context("source has no first chapter")?
        .end;
    let mut edited = Vec::with_capacity(source.len() + EDIT_MARKER.len());
    edited.extend_from_slice(&source[..insertion]);
    edited.extend_from_slice(EDIT_MARKER);
    edited.extend_from_slice(&source[insertion..]);
    Ok(Arc::from(edited))
}

fn bindings_match_source(snapshot: &SourceSnapshot) -> bool {
    let Ok(text) = std::str::from_utf8(&snapshot.source) else {
        return false;
    };
    snapshot
        .chapters
        .iter()
        .zip(&snapshot.structure.chapters)
        .all(|(binding, span)| {
            if binding.heading_start != span.heading_start
                || binding.body_start != span.body_start
                || binding.end != span.end
            {
                return false;
            }
            let Some(bytes) = text.as_bytes().get(binding.heading_start..binding.end) else {
                return false;
            };
            bytes.len() == binding.payload.content_len
                && blake3::hash(bytes).as_bytes() == &binding.payload.content_blake3
        })
}

fn run(source_path: &Path, output_path: &Path) -> ForgeResult<()> {
    let source_bytes = fs::read(source_path).context("read authorized Complete Enoch once")?;
    ensure!(
        source_bytes.len() == SOURCE_BYTES,
        "Complete Enoch byte count changed"
    );
    let source_sha256 = sha256(&source_bytes);
    ensure!(
        source_sha256 == SOURCE_SHA256,
        "Complete Enoch SHA-256 changed"
    );
    let parser = parser_hash()?;
    let config = *blake3::hash(STRUCTURE_CONFIG).as_bytes();
    let source: Arc<[u8]> = Arc::from(source_bytes);
    let mut cache = PayloadCache::default();

    let cold_started = Instant::now();
    let cold = cache.build_or_reuse(SOURCE_ID, Arc::clone(&source), parser, config)?;
    let cold_build_micros = elapsed_micros(cold_started);
    ensure!(
        !cold.document_hit && cold.chapter_creates == 25,
        "cold build did not create all chapter payloads"
    );
    ensure!(
        cold.snapshot.structure.books.len() == 5,
        "book inventory mismatch"
    );
    ensure!(
        cold.snapshot.structure.chapters.len() == 25,
        "chapter inventory mismatch"
    );
    ensure!(
        Arc::ptr_eq(&cold.snapshot.source, &source),
        "snapshot copied the canonical source buffer"
    );

    let key = PayloadCache::document_key(SOURCE_ID, &source, parser, config);
    let unchanged_started = Instant::now();
    let mut unchanged_hits = 0;
    let mut same_snapshot_arc_reused = true;
    for _ in 0..LOOKUP_ROUNDS {
        let hit = cache
            .lookup_document(&key)
            .context("unchanged document cache miss")?;
        same_snapshot_arc_reused &= Arc::ptr_eq(&hit, &cold.snapshot);
        std::hint::black_box(&hit);
        unchanged_hits += 1;
    }
    let unchanged_lookup_micros = elapsed_micros(unchanged_started);
    ensure!(
        unchanged_hits == LOOKUP_ROUNDS && same_snapshot_arc_reused,
        "unchanged payload was not reused exactly"
    );

    let edited_source = make_edit(&source)?;
    let edited = cache.build_or_reuse(SOURCE_ID, Arc::clone(&edited_source), parser, config)?;
    ensure!(
        !edited.document_hit,
        "changed source revision incorrectly hit document cache"
    );
    ensure!(
        edited.chapter_reuses == 24 && edited.chapter_creates == 1,
        "expected 24 reused chapter payloads and one new payload"
    );
    let unchanged_chapter_arc_identity_verified = cold
        .snapshot
        .chapters
        .iter()
        .skip(1)
        .zip(edited.snapshot.chapters.iter().skip(1))
        .all(|(old, new)| Arc::ptr_eq(&old.payload, &new.payload));
    let edited_chapter_arc_identity_changed = !Arc::ptr_eq(
        &cold
            .snapshot
            .chapters
            .first()
            .context("no baseline chapter")?
            .payload,
        &edited
            .snapshot
            .chapters
            .first()
            .context("no edited chapter")?
            .payload,
    );
    let shifted_unchanged_ranges_rebound = cold.snapshot.chapters[1].heading_start
        < edited.snapshot.chapters[1].heading_start
        && edited.snapshot.chapters[1].heading_start
            == edited.snapshot.structure.chapters[1].heading_start
        && bindings_match_source(&edited.snapshot);
    ensure!(
        unchanged_chapter_arc_identity_verified
            && edited_chapter_arc_identity_changed
            && shifted_unchanged_ranges_rebound,
        "chapter Arc reuse identity check failed"
    );

    let mut fresh = PayloadCache::default();
    let full_rebuild =
        fresh.build_or_reuse(SOURCE_ID, Arc::clone(&edited_source), parser, config)?;
    let full_rebuild_payload_parity = full_rebuild.snapshot.structure == edited.snapshot.structure
        && full_rebuild.snapshot.chapters.as_slice() == edited.snapshot.chapters.as_slice();
    ensure!(
        full_rebuild_payload_parity,
        "cached edit differs from an independent full structure rebuild"
    );

    let isolated = cache.build_or_reuse(
        "enoch:other-logical-source",
        Arc::clone(&source),
        parser,
        config,
    )?;
    let source_identity_isolation_verified =
        !isolated.document_hit && isolated.chapter_creates == 25;
    ensure!(
        source_identity_isolation_verified,
        "different logical source reused Enoch payloads"
    );

    let changed_config = *blake3::hash(b"chapter-source-ranges-v2").as_bytes();
    let config_invalidated =
        cache.build_or_reuse(SOURCE_ID, Arc::clone(&source), parser, changed_config)?;
    let parser_config_invalidation_verified =
        !config_invalidated.document_hit && config_invalidated.chapter_creates == 25;
    ensure!(
        parser_config_invalidation_verified,
        "parser configuration change did not invalidate structural payloads"
    );

    let receipt = Receipt {
        receipt_id: "PHOENIX_FORGE_ENOCH_B06_PAYLOAD_CACHE_R4",
        status: "PASS_TRANSIENT_STRUCTURAL_PAYLOAD_CACHE",
        source_id: SOURCE_ID,
        source_bytes: source.len(),
        source_sha256,
        source_read_count: 1,
        corpus_scope: "THE COMPLETE Enoch.txt only; no Bible or manuscript/story corpus opened",
        cache_payload: "Arc-backed chapter content identity; current-revision source ranges are rebound separately; canonical source is shared by Arc",
        persistent_parsed_data_written: false,
        chapter_count: cold.snapshot.chapters.len(),
        cold_build_micros,
        unchanged_lookup_rounds: LOOKUP_ROUNDS,
        unchanged_document_cache_hits: unchanged_hits,
        same_snapshot_arc_reused,
        unchanged_lookup_micros,
        edited_chapter_count: 1,
        edited_cache_miss: !edited.document_hit,
        edited_chapter_payloads_reused: edited.chapter_reuses,
        edited_chapter_payloads_created: edited.chapter_creates,
        unchanged_chapter_arc_identity_verified,
        edited_chapter_arc_identity_changed,
        shifted_unchanged_ranges_rebound,
        full_rebuild_payload_parity,
        source_identity_isolation_verified,
        parser_config_invalidation_verified,
        qualification_limit: "Structural chapter payload reuse only; no QPS/NER/graph payload cache, durable reuse, rename/delete, permission change, or publication claim.",
    };
    if let Some(parent) = output_path.parent() {
        fs::create_dir_all(parent)?;
    }
    let mut output = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(output_path)
        .with_context(|| {
            format!(
                "receipt path already exists or cannot be created: {}",
                output_path.display()
            )
        })?;
    output.write_all(&serde_json::to_vec_pretty(&receipt)?)?;
    output.write_all(b"\n")?;
    output.sync_all()?;
    println!("{}: {}/{} chapter payloads reused after edit; {} unchanged payload hits; parsed data remained in memory; receipt={}", receipt.status, receipt.edited_chapter_payloads_reused, receipt.chapter_count, receipt.unchanged_document_cache_hits, output_path.display());
    Ok(())
}

fn elapsed_micros(started: Instant) -> u64 {
    started.elapsed().as_micros().min(u64::MAX as u128) as u64
}

fn main() -> ForgeResult<()> {
    let mut args = std::env::args_os().skip(1);
    let source = args
        .next()
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(SOURCE_DEFAULT));
    let output = args
        .next()
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("receipts/forge-enoch-payload-cache-b06-r4.json"));
    ensure!(
        args.next().is_none(),
        "usage: bench-enoch-payload-cache-b06 [SOURCE_PATH] [RECEIPT_PATH]"
    );
    run(&source, &output)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn unchanged_source_returns_the_same_cached_snapshot() -> ForgeResult<()> {
        let source: Arc<[u8]> = Arc::from(b"Book 1: First\nChapter 1\nbody\n".as_slice());
        let parser = [1; 32];
        let config = [2; 32];
        let mut cache = PayloadCache::default();
        let first = cache.build_or_reuse(SOURCE_ID, Arc::clone(&source), parser, config)?;
        let second = cache.build_or_reuse(SOURCE_ID, Arc::clone(&source), parser, config)?;
        assert!(!first.document_hit);
        assert!(second.document_hit);
        assert!(Arc::ptr_eq(&first.snapshot, &second.snapshot));
        assert!(Arc::ptr_eq(&source, &first.snapshot.source));
        Ok(())
    }

    #[test]
    fn one_chapter_edit_reuses_only_unchanged_chapter_payloads() -> ForgeResult<()> {
        let source: Arc<[u8]> =
            Arc::from(b"Book 1: First\nChapter 1\nfirst\nChapter 2\nsecond\n".as_slice());
        let edited = make_edit(&source)?;
        let mut cache = PayloadCache::default();
        let first = cache.build_or_reuse(SOURCE_ID, Arc::clone(&source), [3; 32], [4; 32])?;
        let changed = cache.build_or_reuse(SOURCE_ID, edited, [3; 32], [4; 32])?;
        assert_eq!(changed.chapter_reuses, 1);
        assert_eq!(changed.chapter_creates, 1);
        assert!(!Arc::ptr_eq(
            &first.snapshot.chapters[0].payload,
            &changed.snapshot.chapters[0].payload
        ));
        assert!(Arc::ptr_eq(
            &first.snapshot.chapters[1].payload,
            &changed.snapshot.chapters[1].payload
        ));
        assert!(
            changed.snapshot.chapters[1].heading_start > first.snapshot.chapters[1].heading_start
        );
        assert!(bindings_match_source(&changed.snapshot));
        Ok(())
    }

    #[test]
    fn source_parser_and_config_are_part_of_cache_identity() -> ForgeResult<()> {
        let source: Arc<[u8]> = Arc::from(b"Book 1: First\nChapter 1\nbody\n".as_slice());
        let mut cache = PayloadCache::default();
        assert!(
            !cache
                .build_or_reuse(SOURCE_ID, Arc::clone(&source), [5; 32], [6; 32])?
                .document_hit
        );
        assert!(
            !cache
                .build_or_reuse("enoch:other", Arc::clone(&source), [5; 32], [6; 32])?
                .document_hit
        );
        assert!(
            !cache
                .build_or_reuse(SOURCE_ID, Arc::clone(&source), [7; 32], [6; 32])?
                .document_hit
        );
        assert!(
            !cache
                .build_or_reuse(SOURCE_ID, Arc::clone(&source), [5; 32], [8; 32])?
                .document_hit
        );
        Ok(())
    }

    #[test]
    fn source_digest_changes_on_synthetic_edit() -> ForgeResult<()> {
        let source = b"Book 1: First\nChapter 1\nbody\n";
        let edited = make_edit(source)?;
        assert_ne!(
            PayloadCache::document_key(SOURCE_ID, source, [1; 32], [2; 32]),
            PayloadCache::document_key(SOURCE_ID, &edited, [1; 32], [2; 32])
        );
        Ok(())
    }
}
