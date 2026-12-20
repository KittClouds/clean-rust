use std::env;
use std::fmt::Write as _;
use std::time::Instant;

use phoenix_chunker_native::{
    build_lens_chunks, build_structural_substrate, ChunkerConfig, LensChunkHint, LensChunkHintKind,
    LensChunkHintSource, LensChunkInput, LensChunkerConfig, LensMention, LensMentionGraph,
    LensMentionKind, LensVoteReason,
};
use phoenix_types::TextRange;

fn build_fixture(chapters: usize, paras_per_ch: usize) -> String {
    let mut s = String::with_capacity(chapters * paras_per_ch * 220);
    for ch in 0..chapters {
        let _ = writeln!(s, "## Chapter {}: Harbor Elan\n", ch + 1);
        for p in 0..paras_per_ch {
            let _ = writeln!(
                s,
                "Paragraph {} in cafe section. \"Aella, wait,\" Dr. Kai trusted Rowan before dawn because the treaty held [{}]. Meanwhile the guild carried a crystal elixir across the district in 2026. She is member of the silver order and arrived at the harbor.\n",
                p,
                (p % 9) + 1
            );
        }
    }
    s
}

fn build_mentions_from_text(text: &str) -> (Vec<LensMention>, Vec<LensChunkHint>) {
    let mut mentions = Vec::new();
    let mut hints = Vec::new();
    let bytes = text.as_bytes();
    let target = b"Aella";
    let mut id = 1u64;
    let mut i = 0usize;
    let mut sent_est = 0u32;
    while i + target.len() <= bytes.len() {
        if &bytes[i..i + target.len()] == target {
            mentions.push(LensMention {
                mention_id: id,
                range: TextRange {
                    start: i as u32,
                    end: (i + target.len()) as u32,
                },
                sentence_index: sent_est,
                surface: "Aella".to_owned(),
                normalized: "aella".to_owned(),
                mention_kind: LensMentionKind::Named,
                vote_reasons: vec![LensVoteReason::CapSpan],
            });
            hints.push(LensChunkHint {
                id: format!("h{}", id),
                kind: LensChunkHintKind::EntityPair,
                source: LensChunkHintSource::SurfaceRouter,
                range: TextRange {
                    start: i as u32,
                    end: (i + target.len()) as u32,
                },
                sentence_start: sent_est,
                sentence_end: sent_est + 1,
                mention_ids: vec![id],
                surfaces: vec!["Aella".to_owned()],
                score_millis: 900,
            });
            id += 1;
            i += target.len();
        } else {
            if bytes[i] == b'.' || bytes[i] == b'!' {
                sent_est += 1;
            }
            i += 1;
        }
    }
    (mentions, hints)
}

fn main() {
    let args: Vec<String> = env::args().collect();
    let workload = args.get(1).map(|s| s.as_str()).unwrap_or("P1_narrative_64kb");
    let iters: usize = args
        .get(2)
        .and_then(|s| s.parse::<usize>().ok())
        .unwrap_or(5);

    if workload == "blake3_check" {
        let mut buf = vec![0u8; 1025];
        for (i, b) in buf.iter_mut().enumerate() {
            *b = (i % 251) as u8;
        }
        println!("{}", blake3::hash(&buf).to_hex());
        return;
    }

    let text = match workload {
        "P1_narrative_64kb" => build_fixture(8, 36),
        "P2_heavy_256kb" => build_fixture(16, 65),
        other => panic!("Unknown workload: {}", other),
    };
    let (mentions, hints) = build_mentions_from_text(&text);
    let mgraph = LensMentionGraph::default();
    let ccfg = ChunkerConfig::default();
    let lcfg = LensChunkerConfig::default();

    // Warmup
    let sub0 = build_structural_substrate(&text, &ccfg);
    let lens0 = build_lens_chunks(
        &LensChunkInput {
            text: &text,
            base_chunks: &sub0.base_chunks,
            mentions: &mentions,
            ner_hints: &hints,
            mention_graph: &mgraph,
            surface_hits: &[],
        },
        &lcfg,
    );

    let mut struct_ms_vec = Vec::with_capacity(iters);
    let mut lens_ms_vec = Vec::with_capacity(iters);
    let mut total_ms_vec = Vec::with_capacity(iters);

    for _ in 0..iters {
        let t0 = Instant::now();
        let sub = build_structural_substrate(&text, &ccfg);
        let t1 = Instant::now();
        let lens = build_lens_chunks(
            &LensChunkInput {
                text: &text,
                base_chunks: &sub.base_chunks,
                mentions: &mentions,
                ner_hints: &hints,
                mention_graph: &mgraph,
                surface_hits: &[],
            },
            &lcfg,
        );
        let t2 = Instant::now();
        assert_eq!(sub.sentences.len(), sub0.sentences.len());
        assert_eq!(lens.len(), lens0.len());
        struct_ms_vec.push((t1 - t0).as_secs_f64() * 1000.0);
        lens_ms_vec.push((t2 - t1).as_secs_f64() * 1000.0);
        total_ms_vec.push((t2 - t0).as_secs_f64() * 1000.0);
    }

    let med = |v: &Vec<f64>| -> f64 {
        let mut c = v.clone();
        c.sort_by(|a, b| a.partial_cmp(b).unwrap());
        c[c.len() / 2]
    };

    // Uncovered bytes in base_chunks
    let mut covered = 0usize;
    let mut cur_s = 0usize;
    let mut cur_e = 0usize;
    let mut first = true;
    for bc in &sub0.base_chunks {
        if first {
            cur_s = bc.start;
            cur_e = bc.end;
            first = false;
        } else if bc.start <= cur_e {
            cur_e = cur_e.max(bc.end);
        } else {
            covered += cur_e - cur_s;
            cur_s = bc.start;
            cur_e = bc.end;
        }
    }
    if !first {
        covered += cur_e - cur_s;
    }
    let uncovered = text.len().saturating_sub(covered);

    println!(
        "{{\"engine\":\"rust_phoenix_chunker\",\"workload\":\"{}\",\"bytes\":{},\"sentences\":{},\"paragraphs\":{},\"chapters\":{},\"base_chunks\":{},\"lens_chunks\":{},\"uncovered_bytes\":{},\"struct_median_ms\":{:.6},\"lens_median_ms\":{:.6},\"total_median_ms\":{:.6}}}",
        workload,
        text.len(),
        sub0.sentences.len(),
        sub0.paragraphs.len(),
        sub0.chapters.len(),
        sub0.base_chunks.len(),
        lens0.len(),
        uncovered,
        med(&struct_ms_vec),
        med(&lens_ms_vec),
        med(&total_ms_vec)
    );
}
