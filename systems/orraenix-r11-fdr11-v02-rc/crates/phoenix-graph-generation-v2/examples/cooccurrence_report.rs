//! Measures the contextual co-occurrence edges in a generation and compares
//! model-free alternatives on the same mentions (read-only).
//!
//! cooccurrence_report <generation.pgg2> [top] [document.txt] [samples]
use phoenix_graph_generation_v2::{
    effective_speakers, ChunkRecord, ContextualEvidenceRecord, EntityRecord, EvidenceRecord,
    MentionRecord, PageKind, ParagraphRecord, SentenceRecord, VerifiedGraphGenerationV2,
};
use std::collections::{BTreeMap, BTreeSet, HashMap};

type Pair = (u64, u64);

fn pair(a: u64, b: u64) -> Pair {
    if a < b {
        (a, b)
    } else {
        (b, a)
    }
}

fn kind_name(kind: u16) -> &'static str {
    match kind {
        1 => "Character",
        2 => "Location",
        3 => "Npc",
        4 => "Faction",
        5 => "Event",
        6 => "Concept",
        7 => "Network",
        8 => "Creature",
        _ => "Custom",
    }
}

fn histogram(values: impl Iterator<Item = u64>, edges: &[u64]) -> String {
    let mut buckets = vec![0usize; edges.len() + 1];
    for value in values {
        let index = edges.iter().position(|edge| value < *edge).unwrap_or(edges.len());
        buckets[index] += 1;
    }
    let mut parts = Vec::new();
    for (index, count) in buckets.iter().enumerate() {
        let label = match index {
            0 => format!("<{}", edges[0]),
            i if i == edges.len() => format!(">={}", edges[i - 1]),
            i => format!("{}-{}", edges[i - 1], edges[i] - 1),
        };
        parts.push(format!("{label}: {count}"));
    }
    parts.join("  ")
}

/// Dunning log-likelihood for a 2x2 contingency table.
fn g2(k11: f64, k12: f64, k21: f64, k22: f64) -> f64 {
    let n = k11 + k12 + k21 + k22;
    let cell = |k: f64, row: f64, col: f64| {
        if k <= 0.0 {
            0.0
        } else {
            k * (k * n / (row * col)).ln()
        }
    };
    2.0 * (cell(k11, k11 + k12, k11 + k21)
        + cell(k12, k11 + k12, k12 + k22)
        + cell(k21, k21 + k22, k11 + k21)
        + cell(k22, k21 + k22, k12 + k22))
}

struct Graph<'a> {
    name: &'a str,
    edges: BTreeMap<Pair, f64>,
}

fn describe(
    graph: &Graph<'_>,
    labels: &BTreeMap<u64, String>,
    kinds: &BTreeMap<u64, u16>,
    entity_total: usize,
    top: usize,
) {
    let mut degree = BTreeMap::<u64, usize>::new();
    for (a, b) in graph.edges.keys() {
        *degree.entry(*a).or_default() += 1;
        *degree.entry(*b).or_default() += 1;
    }
    let possible = entity_total * entity_total.saturating_sub(1) / 2;
    let mut degrees = degree.values().copied().collect::<Vec<_>>();
    degrees.sort_unstable();
    let median = degrees.get(degrees.len() / 2).copied().unwrap_or(0);
    let max = degrees.last().copied().unwrap_or(0);
    let mut kind_pairs = BTreeMap::<(&str, &str), usize>::new();
    for (a, b) in graph.edges.keys() {
        let mut names = [
            kind_name(kinds.get(a).copied().unwrap_or(0)),
            kind_name(kinds.get(b).copied().unwrap_or(0)),
        ];
        names.sort_unstable();
        *kind_pairs.entry((names[0], names[1])).or_default() += 1;
    }
    let mut kind_pairs = kind_pairs.into_iter().collect::<Vec<_>>();
    kind_pairs.sort_by(|a, b| b.1.cmp(&a.1));
    println!(
        "\n== {} ==\n  edges {} · density {:.1}% of {} possible · entities connected {}/{} · degree median {} max {}",
        graph.name,
        graph.edges.len(),
        100.0 * graph.edges.len() as f64 / possible.max(1) as f64,
        possible,
        degree.len(),
        entity_total,
        median,
        max
    );
    println!(
        "  kinds: {}",
        kind_pairs
            .iter()
            .take(6)
            .map(|((a, b), n)| format!("{a}-{b} {n}"))
            .collect::<Vec<_>>()
            .join(" · ")
    );
    let mut hubs = degree.iter().collect::<Vec<_>>();
    hubs.sort_by(|a, b| b.1.cmp(a.1));
    println!(
        "  hubs: {}",
        hubs.iter()
            .take(6)
            .map(|(id, d)| format!("{} {d}", labels.get(id).map_or("?", String::as_str)))
            .collect::<Vec<_>>()
            .join(" · ")
    );
    let mut strongest = graph.edges.iter().collect::<Vec<_>>();
    strongest.sort_by(|a, b| b.1.total_cmp(a.1));
    for ((a, b), score) in strongest.iter().take(top) {
        println!(
            "    {:>7.1}  {} — {}",
            score,
            labels.get(a).map_or("?", String::as_str),
            labels.get(b).map_or("?", String::as_str)
        );
    }
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<String> = std::env::args().collect();
    let generation = VerifiedGraphGenerationV2::open(args.get(1).ok_or("generation path")?)?;
    let top: usize = args.get(2).and_then(|s| s.parse().ok()).unwrap_or(12);
    let text = args.get(3).map(std::fs::read_to_string).transpose()?;
    let samples: usize = args.get(4).and_then(|s| s.parse().ok()).unwrap_or(0);
    let candidate_pages = [
        PageKind::IdentityCandidates,
        PageKind::TypedRelationshipCandidates,
        PageKind::Events,
        PageKind::TemporalCandidates,
        PageKind::CausalCandidates,
        PageKind::MemoryStateCandidates,
        PageKind::ContextualEvidence,
    ];
    println!(
        "candidate pages: {}",
        candidate_pages
            .iter()
            .map(|kind| format!("{kind:?} {}", generation.descriptor(*kind).count))
            .collect::<Vec<_>>()
            .join(" · ")
    );
    let entities: &[EntityRecord] = generation.typed_page(PageKind::Entities)?;
    let paragraphs: &[ParagraphRecord] = generation.typed_page(PageKind::Paragraphs)?;
    let sentences: &[SentenceRecord] = generation.typed_page(PageKind::Sentences)?;
    let chunks: &[ChunkRecord] = generation.typed_page(PageKind::Chunks)?;
    let mentions: &[MentionRecord] = generation.typed_page(PageKind::Mentions)?;
    let contextual: &[ContextualEvidenceRecord] =
        generation.typed_page(PageKind::ContextualEvidence)?;
    let evidence: &[EvidenceRecord] = generation.typed_page(PageKind::Evidence)?;

    let labels = entities
        .iter()
        .map(|e| Ok((e.id, generation.resolve_string(e.label)?.to_owned())))
        .collect::<Result<BTreeMap<_, _>, Box<dyn std::error::Error>>>()?;
    let kinds = entities.iter().map(|e| (e.id, e.kind)).collect::<BTreeMap<_, _>>();
    let paragraph_ordinal = paragraphs
        .iter()
        .enumerate()
        .map(|(i, p)| (p.id, i))
        .collect::<HashMap<_, _>>();
    let sentence_paragraph = |sentence: u32| -> Option<usize> {
        sentences
            .get(sentence as usize)
            .and_then(|s| paragraph_ordinal.get(&s.paragraph_id).copied())
    };
    let mention_by_id = mentions.iter().map(|m| (m.id, m)).collect::<HashMap<_, _>>();
    let chunk_by_id = chunks.iter().map(|c| (c.id, c)).collect::<HashMap<_, _>>();

    // ---- Structure -------------------------------------------------------
    let chunk_sentences = chunks
        .iter()
        .map(|c| u64::from(c.sentence_end - c.sentence_start))
        .collect::<Vec<_>>();
    let mut sentence_cover = vec![0u32; sentences.len()];
    for chunk in chunks {
        for s in chunk.sentence_start..chunk.sentence_end.min(sentences.len() as u32) {
            sentence_cover[s as usize] += 1;
        }
    }
    let overlapped = sentence_cover.iter().filter(|c| **c > 1).count();
    println!(
        "structure: {} paragraphs · {} sentences · {} chunks · {} mentions · {} entities",
        paragraphs.len(),
        sentences.len(),
        chunks.len(),
        mentions.len(),
        entities.len()
    );
    println!(
        "  chunk size: {:.1} sentences avg ({}), {:.0} bytes avg · sentences covered by >1 chunk: {overlapped}",
        chunk_sentences.iter().sum::<u64>() as f64 / chunks.len().max(1) as f64,
        histogram(chunk_sentences.iter().copied(), &[4, 8, 16, 32]),
        chunks.iter().map(|c| f64::from(c.end - c.start)).sum::<f64>() / chunks.len().max(1) as f64,
    );
    let mut entities_per_chunk = HashMap::<u64, BTreeSet<u64>>::new();
    for m in mentions {
        entities_per_chunk.entry(m.chunk_id).or_default().insert(m.entity_id);
    }
    println!(
        "  distinct entities per chunk: {}",
        histogram(
            entities_per_chunk.values().map(|s| s.len() as u64),
            &[2, 4, 8, 12, 16]
        )
    );

    // ---- Current contextual co-occurrence ----------------------------------
    let mut per_pair = BTreeMap::<Pair, Vec<&ContextualEvidenceRecord>>::new();
    for record in contextual {
        per_pair
            .entry(pair(record.source_entity_id, record.target_entity_id))
            .or_default()
            .push(record);
    }
    println!(
        "\ncurrent: {} records (each drawn as its own midpoint node + 2 edges) over {} distinct pairs",
        contextual.len(),
        per_pair.len()
    );
    println!(
        "  records per pair: {}",
        histogram(per_pair.values().map(|v| v.len() as u64), &[2, 4, 10, 30])
    );
    println!(
        "  stored byte distance (first mention to first mention): {}",
        histogram(
            contextual.iter().map(|r| u64::from(r.byte_distance)),
            &[64, 256, 1024, 4096]
        )
    );
    // How far apart the pair really is inside the chunk: closest mentions.
    let mut chunk_mentions = HashMap::<(u64, u64), Vec<&MentionRecord>>::new();
    for m in mentions {
        chunk_mentions.entry((m.chunk_id, m.entity_id)).or_default().push(m);
    }
    let mut same_sentence = 0usize;
    let mut same_paragraph = 0usize;
    let mut sentence_gaps = Vec::new();
    for record in contextual {
        let a = chunk_mentions
            .get(&(record.chunk_id, record.source_entity_id))
            .map(Vec::as_slice)
            .unwrap_or_default();
        let b = chunk_mentions
            .get(&(record.chunk_id, record.target_entity_id))
            .map(Vec::as_slice)
            .unwrap_or_default();
        let mut best_gap = u64::MAX;
        let mut shares_paragraph = false;
        for x in a {
            for y in b {
                best_gap = best_gap.min(u64::from(x.sentence_index.abs_diff(y.sentence_index)));
                shares_paragraph |= sentence_paragraph(x.sentence_index).is_some()
                    && sentence_paragraph(x.sentence_index) == sentence_paragraph(y.sentence_index);
            }
        }
        if best_gap == 0 {
            same_sentence += 1;
        }
        if shares_paragraph {
            same_paragraph += 1;
        }
        sentence_gaps.push(best_gap);
    }
    println!(
        "  closest mentions: same sentence {same_sentence} · same paragraph {same_paragraph} · of {}",
        contextual.len()
    );
    println!(
        "  closest sentence gap: {}",
        histogram(sentence_gaps.iter().copied(), &[1, 2, 4, 8, 16])
    );
    let _ = (&mention_by_id, &chunk_by_id);
    describe(
        &Graph {
            name: "current: any shared chunk (distinct pairs, score = records)",
            edges: per_pair.iter().map(|(p, v)| (*p, v.len() as f64)).collect(),
        },
        &labels,
        &kinds,
        entities.len(),
        top,
    );

    // ---- Alternatives from all mentions -------------------------------------
    let mut sentence_sets = BTreeMap::<u32, BTreeSet<u64>>::new();
    let mut paragraph_sets = BTreeMap::<u32, BTreeSet<u64>>::new();
    for m in mentions {
        sentence_sets.entry(m.sentence_index).or_default().insert(m.entity_id);
        if let Some(p) = sentence_paragraph(m.sentence_index) {
            paragraph_sets.entry(p as u32).or_default().insert(m.entity_id);
        }
    }
    let count_pairs = |sets: &BTreeMap<_, BTreeSet<u64>>| {
        let mut counts = BTreeMap::<Pair, u32>::new();
        for set in sets.values() {
            let items = set.iter().copied().collect::<Vec<_>>();
            for i in 0..items.len() {
                for j in (i + 1)..items.len() {
                    *counts.entry(pair(items[i], items[j])).or_default() += 1;
                }
            }
        }
        counts
    };
    let sentence_pairs = count_pairs(&sentence_sets);
    let paragraph_pairs = count_pairs(&paragraph_sets);
    let mut paragraph_freq = BTreeMap::<u64, u32>::new();
    for set in paragraph_sets.values() {
        for e in set {
            *paragraph_freq.entry(*e).or_default() += 1;
        }
    }
    let n = paragraphs.len() as f64;
    println!(
        "\nsentence co-occurrence: {} pairs · shared sentences per pair: {}",
        sentence_pairs.len(),
        histogram(sentence_pairs.values().map(|v| u64::from(*v)), &[2, 3, 5, 10])
    );
    println!(
        "paragraph co-occurrence: {} pairs · shared paragraphs per pair: {}",
        paragraph_pairs.len(),
        histogram(paragraph_pairs.values().map(|v| u64::from(*v)), &[2, 3, 5, 10])
    );

    let significance = |(a, b): Pair, k: u32| {
        let pa = f64::from(paragraph_freq.get(&a).copied().unwrap_or(0));
        let pb = f64::from(paragraph_freq.get(&b).copied().unwrap_or(0));
        let k = f64::from(k);
        let lift = k * n / (pa * pb).max(1.0);
        let score = g2(k, pa - k, pb - k, n - pa - pb + k);
        (lift, score)
    };

    describe(
        &Graph {
            name: "A: same sentence, at least 2 times (score = shared sentences)",
            edges: sentence_pairs
                .iter()
                .filter(|(_, k)| **k >= 2)
                .map(|(p, k)| (*p, f64::from(*k)))
                .collect(),
        },
        &labels,
        &kinds,
        entities.len(),
        top,
    );

    let significant = paragraph_pairs
        .iter()
        .filter_map(|(p, k)| {
            let (lift, score) = significance(*p, *k);
            (*k >= 2 && lift > 1.0 && score >= 10.83).then_some((*p, score))
        })
        .collect::<BTreeMap<_, _>>();
    describe(
        &Graph {
            name: "B: paragraph co-occurrence, >=2 paragraphs, above chance (G2 >= 10.83, p<.001)",
            edges: significant.clone(),
        },
        &labels,
        &kinds,
        entities.len(),
        top,
    );

    // Conversation: consecutive resolved speakers, different people, close by.
    let speakers = effective_speakers(evidence);
    let quote_paragraph = |start: u32| {
        paragraphs
            .iter()
            .position(|p| p.start <= start && start < p.end)
    };
    let mut talks = BTreeMap::<Pair, f64>::new();
    for window in speakers.windows(2) {
        let (x, y) = (&window[0], &window[1]);
        if x.entity_id == y.entity_id {
            continue;
        }
        if let (Some(px), Some(py)) = (quote_paragraph(x.quote.0), quote_paragraph(y.quote.0)) {
            if py.saturating_sub(px) <= 2 {
                *talks.entry(pair(x.entity_id, y.entity_id)).or_default() += 1.0;
            }
        }
    }
    println!(
        "\nresolved speaker lines: {} · conversation pairs: {} · exchanges per pair: {}",
        speakers.len(),
        talks.len(),
        histogram(talks.values().map(|v| *v as u64), &[2, 3, 5, 10])
    );
    describe(
        &Graph {
            name: "C: talks with (consecutive speaker turns within 2 paragraphs)",
            edges: talks.clone(),
        },
        &labels,
        &kinds,
        entities.len(),
        top,
    );

    // Combined backbone: significant paragraph links or repeated same-sentence
    // links or conversation, keeping each entity's strongest few.
    let mut combined = BTreeMap::<Pair, f64>::new();
    for (p, score) in &significant {
        *combined.entry(*p).or_default() += score;
    }
    for (p, k) in &sentence_pairs {
        if *k >= 2 {
            *combined.entry(*p).or_default() += 5.0 * f64::from(*k);
        }
    }
    for (p, k) in &talks {
        *combined.entry(*p).or_default() += 10.0 * k;
    }
    for per_node in [6usize, 10] {
        let mut ranked = BTreeMap::<u64, Vec<(f64, Pair)>>::new();
        for (p, s) in &combined {
            ranked.entry(p.0).or_default().push((*s, *p));
            ranked.entry(p.1).or_default().push((*s, *p));
        }
        let mut keep = BTreeSet::new();
        for list in ranked.values_mut() {
            list.sort_by(|a, b| b.0.total_cmp(&a.0));
            keep.extend(list.iter().take(per_node).map(|(_, p)| *p));
        }
        describe(
            &Graph {
                name: &format!("D: A ∪ B ∪ C, each entity keeps its {per_node} strongest"),
                edges: combined
                    .iter()
                    .filter(|(p, _)| keep.contains(*p))
                    .map(|(p, s)| (*p, *s))
                    .collect(),
            },
            &labels,
            &kinds,
            entities.len(),
            top,
        );
    }
    println!(
        "\ncurrent pairs also kept by D(k=6)-style union before pruning: {} of {}",
        per_pair.keys().filter(|p| combined.contains_key(*p)).count(),
        per_pair.len()
    );

    if let (Some(text), true) = (text.as_deref(), samples > 0) {
        let sentence_text = |index: u32| {
            sentences
                .get(index as usize)
                .and_then(|s| text.get(s.start as usize..s.end as usize))
                .unwrap_or("<out of range>")
                .split_whitespace()
                .collect::<Vec<_>>()
                .join(" ")
        };
        let clip = |s: String| {
            if s.chars().count() > 220 {
                format!("{}…", s.chars().take(220).collect::<String>())
            } else {
                s
            }
        };
        // Closest mention pair for a record inside its chunk.
        let closest = |record: &ContextualEvidenceRecord| {
            let a = chunk_mentions
                .get(&(record.chunk_id, record.source_entity_id))
                .map(Vec::as_slice)
                .unwrap_or_default();
            let b = chunk_mentions
                .get(&(record.chunk_id, record.target_entity_id))
                .map(Vec::as_slice)
                .unwrap_or_default();
            let mut best: Option<(u32, u32, u32)> = None;
            for x in a {
                for y in b {
                    let gap = x.sentence_index.abs_diff(y.sentence_index);
                    if best.is_none_or(|(g, _, _)| gap < g) {
                        best = Some((gap, x.sentence_index, y.sentence_index));
                    }
                }
            }
            best
        };
        let label = |id: &u64| labels.get(id).map_or("?", String::as_str).to_owned();
        println!("\n== samples: current pairs resting on one chunk, dropped by D ==");
        let dropped = per_pair
            .iter()
            .filter(|(p, v)| v.len() == 1 && !combined.contains_key(*p))
            .collect::<Vec<_>>();
        let stride = (dropped.len() / samples).max(1);
        for (p, records) in dropped.iter().step_by(stride).take(samples) {
            if let Some((gap, sa, sb)) = closest(records[0]) {
                println!(
                    "  {} — {}  (closest mentions {gap} sentences apart)",
                    label(&p.0),
                    label(&p.1)
                );
                println!("     · {}", clip(sentence_text(sa.min(sb))));
                if gap > 0 {
                    println!("     · {}", clip(sentence_text(sa.max(sb))));
                }
            }
        }
        println!("\n== samples: evidence for D edges ==");
        let kept = combined.keys().collect::<Vec<_>>();
        let stride = (kept.len() / samples).max(1);
        for p in kept.iter().step_by(stride).take(samples) {
            let shared = sentence_sets
                .iter()
                .find(|(_, set)| set.contains(&p.0) && set.contains(&p.1))
                .map(|(index, _)| *index);
            println!(
                "  {} — {}  (sentences {} · paragraphs {} · talks {})",
                label(&p.0),
                label(&p.1),
                sentence_pairs.get(*p).copied().unwrap_or(0),
                paragraph_pairs.get(*p).copied().unwrap_or(0),
                talks.get(*p).copied().unwrap_or(0.0)
            );
            if let Some(index) = shared {
                println!("     · {}", clip(sentence_text(index)));
            }
        }
    }
    Ok(())
}
