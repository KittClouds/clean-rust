//! FIC-03 G-S probe: is the structural substrate region-separable?
//!
//! Compares the whole-document `build_structural_substrate` with the
//! concatenation of per-segment substrates (rebased), under two segment
//! partitions. No model is run. Receipt is metadata only.

use anyhow::{bail, ensure, Result};
use forge_core::{pins, structure::{is_book_heading, is_chapter_heading}, util::{elapsed_micros, write_receipt_new}};
use phoenix_chunker_native::{build_structural_substrate, ChunkerConfig, StructuralSubstrate};
use serde_json::json;
use std::{collections::BTreeSet, path::PathBuf, time::Instant};

type Key = (usize, usize, u64, usize);

fn keys(s: &StructuralSubstrate, base: usize) -> (BTreeSet<Key>, BTreeSet<Key>) {
    (
        s.sentences.iter().map(|x| (x.start + base, x.end + base, x.content_hash, x.token_count)).collect(),
        s.base_chunks.iter().map(|x| (x.start + base, x.end + base, x.content_hash, x.token_count)).collect(),
    )
}

fn heading_starts(source: &str, chapters_only: bool) -> Vec<usize> {
    let mut out = Vec::new();
    let mut offset = 0;
    for raw in source.split_inclusive('\n') {
        let line = raw.trim_end_matches(['\r', '\n']);
        if is_chapter_heading(line) || (!chapters_only && is_book_heading(line)) {
            out.push(offset);
        }
        offset += raw.len();
    }
    out
}

fn main() -> Result<()> {
    let args = std::env::args_os().skip(1).map(PathBuf::from).collect::<Vec<_>>();
    if args.len() != 2 {
        bail!("usage: fic03-substrate-separability SOURCE OUTPUT");
    }
    ensure!(!args[1].exists(), "refusing to overwrite an existing receipt");
    let source = pins::read_pinned_source(&args[0])?;
    let config = ChunkerConfig::default();
    let started = Instant::now();
    let whole = build_structural_substrate(&source, &config);
    let whole_micros = elapsed_micros(started);
    let (ws, wc) = keys(&whole, 0);
    let mut partitions = Vec::new();
    for (name, chapters_only) in [("chapter_heading_blocks", true), ("every_structural_heading", false)] {
        let mut cuts = heading_starts(&source, chapters_only);
        cuts.insert(0, 0);
        cuts.push(source.len());
        cuts.dedup();
        let (mut ps, mut pc) = (BTreeSet::new(), BTreeSet::new());
        let mut max_segment_micros = 0u64;
        let started = Instant::now();
        for pair in cuts.windows(2) {
            let t = Instant::now();
            let sub = build_structural_substrate(&source[pair[0]..pair[1]], &config);
            max_segment_micros = max_segment_micros.max(elapsed_micros(t));
            let (s, c) = keys(&sub, pair[0]);
            ps.extend(s);
            pc.extend(c);
        }
        let total_micros = elapsed_micros(started);
        partitions.push(json!({
            "partition": name,
            "segments": cuts.len() - 1,
            "sentences": {"whole": ws.len(), "segmented": ps.len(), "shared": ws.intersection(&ps).count(),
                "only_whole": ws.difference(&ps).count(), "only_segmented": ps.difference(&ws).count(), "exact": ws == ps},
            "base_chunks": {"whole": wc.len(), "segmented": pc.len(), "shared": wc.intersection(&pc).count(),
                "only_whole": wc.difference(&pc).count(), "only_segmented": pc.difference(&wc).count(), "exact": wc == pc},
            "all_segments_micros": total_micros,
            "max_single_segment_micros": max_segment_micros,
        }));
    }
    write_receipt_new(&args[1], &json!({
        "schema": "phoenix_forge_fic03_substrate_separability_v01",
        "status": "MEASURED",
        "question": "does whole-document structural substrate equal the rebased union of per-segment substrates (sentence and base-chunk spans, content hashes, token counts)?",
        "source": {"basename": pins::SOURCE_BASENAME, "sha256": pins::SOURCE_SHA256, "text_persisted": false},
        "chunker_config": {"chunk_size": config.chunk_size, "overlap": config.overlap},
        "whole_document_micros": whole_micros,
        "partitions": partitions,
        "retention": {"source_text_persisted": false, "substrate_persisted": false, "receipt_contains_only_counts_and_timings": true},
    }))?;
    println!("done");
    Ok(())
}
