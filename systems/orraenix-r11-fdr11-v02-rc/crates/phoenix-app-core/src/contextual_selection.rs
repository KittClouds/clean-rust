//! Which entity pairs earn a contextual edge, and the evidence behind each.
//!
//! One record per entity pair, never one per window. A pair qualifies through
//! evidence that two entities are actually involved with each other:
//!
//! - **Talks with:** consecutive resolved speaker turns by the two characters
//!   within [`TALK_PARAGRAPH_SPAN`] paragraphs.
//! - **Same sentence:** named together in at least [`MIN_SHARED_SENTENCES`]
//!   sentences.
//! - **Same paragraph, above chance:** at least two shared paragraphs and a
//!   Dunning log-likelihood of at least [`G2_THRESHOLD`] (p < .001) given how
//!   often each entity appears. This keeps a protagonist who is everywhere
//!   from linking to everything.
//!
//! Scores combine the three; each entity then keeps its [`PER_ENTITY_CAP`]
//! strongest links. Each kept pair is represented by its closest pair of
//! mentions inside one chunk, which is what the generation topology binds.

use hashbrown::HashMap;
use phoenix_graph_generation_v2::ContextualEvidenceRecord;
use std::collections::{BTreeMap, BTreeSet};

/// Names cached semantic generations. Bump when this selection or the story
/// producer's rules change (3: keyword relationships are sentence-bound).
pub(crate) const CONTEXTUAL_VERSION: u32 = 3;

const TALK_PARAGRAPH_SPAN: usize = 2;
const MIN_SHARED_SENTENCES: u32 = 2;
const MIN_SHARED_PARAGRAPHS: u32 = 2;
const G2_THRESHOLD: f64 = 10.83;
const TALK_WEIGHT: f64 = 10.0;
const SENTENCE_WEIGHT: f64 = 5.0;
const PER_ENTITY_CAP: usize = 6;

/// Evidence kinds carried in `ContextualEvidenceRecord::flags`.
pub(crate) const FLAG_TALKS_WITH: u32 = 1;
pub(crate) const FLAG_SAME_SENTENCE: u32 = 1 << 1;
pub(crate) const FLAG_SAME_PARAGRAPH: u32 = 1 << 2;

#[derive(Clone, Copy, Debug)]
pub(crate) struct MentionRow {
    pub id: u64,
    pub entity_id: u64,
    pub chunk_id: u64,
    pub start: u32,
    pub end: u32,
    pub sentence: u32,
}

#[derive(Clone, Copy, Debug)]
pub(crate) struct SpeakerTurn {
    pub entity_id: u64,
    pub quote_start: u32,
}

pub(crate) struct ContextInput<'a> {
    pub mentions: &'a [MentionRow],
    /// Paragraph ordinal of each sentence, indexed by sentence ordinal.
    pub sentence_paragraph: &'a [u32],
    /// Byte ranges of paragraphs, in order.
    pub paragraphs: &'a [(u32, u32)],
    /// Resolved speaker turns ordered by quote start.
    pub turns: &'a [SpeakerTurn],
}

type Pair = (u64, u64);

fn pair(a: u64, b: u64) -> Pair {
    if a < b {
        (a, b)
    } else {
        (b, a)
    }
}

#[derive(Default, Clone, Copy)]
struct Evidence {
    sentences: u32,
    paragraphs: u32,
    turns: u32,
}

/// Dunning log-likelihood for a 2x2 contingency table.
fn g2(k11: f64, k12: f64, k21: f64, k22: f64) -> f64 {
    let n = k11 + k12 + k21 + k22;
    let cell = |k: f64, row: f64, column: f64| {
        if k <= 0.0 || row <= 0.0 || column <= 0.0 {
            0.0
        } else {
            k * (k * n / (row * column)).ln()
        }
    };
    2.0 * (cell(k11, k11 + k12, k11 + k21)
        + cell(k12, k11 + k12, k12 + k22)
        + cell(k21, k21 + k22, k11 + k21)
        + cell(k22, k21 + k22, k12 + k22))
}

fn count_pairs<K: Ord>(sets: &BTreeMap<K, BTreeSet<u64>>, mut add: impl FnMut(Pair)) {
    for set in sets.values() {
        let items = set.iter().copied().collect::<Vec<_>>();
        for (index, a) in items.iter().enumerate() {
            for b in &items[index + 1..] {
                add(pair(*a, *b));
            }
        }
    }
}

pub(crate) fn select(input: &ContextInput<'_>) -> Vec<ContextualEvidenceRecord> {
    let mut evidence = BTreeMap::<Pair, Evidence>::new();

    let mut by_sentence = BTreeMap::<u32, BTreeSet<u64>>::new();
    let mut by_paragraph = BTreeMap::<u32, BTreeSet<u64>>::new();
    for mention in input.mentions {
        by_sentence
            .entry(mention.sentence)
            .or_default()
            .insert(mention.entity_id);
        if let Some(paragraph) = input.sentence_paragraph.get(mention.sentence as usize) {
            by_paragraph
                .entry(*paragraph)
                .or_default()
                .insert(mention.entity_id);
        }
    }
    count_pairs(&by_sentence, |p| evidence.entry(p).or_default().sentences += 1);
    count_pairs(&by_paragraph, |p| evidence.entry(p).or_default().paragraphs += 1);

    let paragraph_of = |byte: u32| {
        let index = input.paragraphs.partition_point(|(start, _)| *start <= byte);
        index
            .checked_sub(1)
            .filter(|index| byte < input.paragraphs[*index].1)
    };
    for window in input.turns.windows(2) {
        let (first, second) = (window[0], window[1]);
        if first.entity_id == second.entity_id {
            continue;
        }
        if let (Some(a), Some(b)) = (
            paragraph_of(first.quote_start),
            paragraph_of(second.quote_start),
        ) {
            if b.abs_diff(a) <= TALK_PARAGRAPH_SPAN {
                evidence
                    .entry(pair(first.entity_id, second.entity_id))
                    .or_default()
                    .turns += 1;
            }
        }
    }

    let mut paragraph_frequency = HashMap::<u64, u32>::new();
    for set in by_paragraph.values() {
        for entity in set {
            *paragraph_frequency.entry(*entity).or_default() += 1;
        }
    }
    let n = input.paragraphs.len() as f64;
    let mut scored = BTreeMap::<Pair, (f64, u32)>::new();
    for (&(a, b), e) in &evidence {
        let mut score = 0.0;
        let mut flags = 0;
        if e.turns > 0 {
            score += TALK_WEIGHT * f64::from(e.turns);
            flags |= FLAG_TALKS_WITH;
        }
        if e.sentences >= MIN_SHARED_SENTENCES {
            score += SENTENCE_WEIGHT * f64::from(e.sentences);
            flags |= FLAG_SAME_SENTENCE;
        }
        if e.paragraphs >= MIN_SHARED_PARAGRAPHS {
            let pa = f64::from(paragraph_frequency.get(&a).copied().unwrap_or(0));
            let pb = f64::from(paragraph_frequency.get(&b).copied().unwrap_or(0));
            let k = f64::from(e.paragraphs);
            let lift = k * n / (pa * pb).max(1.0);
            let significance = g2(k, pa - k, pb - k, n - pa - pb + k);
            if lift > 1.0 && significance >= G2_THRESHOLD {
                score += significance;
                flags |= FLAG_SAME_PARAGRAPH;
            }
        }
        if score > 0.0 {
            scored.insert((a, b), (score, flags));
        }
    }

    let mut ranked = BTreeMap::<u64, Vec<(f64, Pair)>>::new();
    for (&p, &(score, _)) in &scored {
        ranked.entry(p.0).or_default().push((score, p));
        ranked.entry(p.1).or_default().push((score, p));
    }
    let mut kept = BTreeSet::new();
    for list in ranked.values_mut() {
        list.sort_by(|x, y| y.0.total_cmp(&x.0).then(x.1.cmp(&y.1)));
        kept.extend(list.iter().take(PER_ENTITY_CAP).map(|(_, p)| *p));
    }
    let max_score = kept
        .iter()
        .map(|p| scored[p].0)
        .fold(0.0_f64, f64::max)
        .max(f64::MIN_POSITIVE);

    let mut by_chunk_entity = BTreeMap::<(u64, u64), Vec<&MentionRow>>::new();
    for mention in input.mentions {
        by_chunk_entity
            .entry((mention.chunk_id, mention.entity_id))
            .or_default()
            .push(mention);
    }
    let mut chunks_of = HashMap::<u64, BTreeSet<u64>>::new();
    for (chunk, entity) in by_chunk_entity.keys() {
        chunks_of.entry(*entity).or_default().insert(*chunk);
    }

    let mut output = Vec::with_capacity(kept.len());
    for (a, b) in kept {
        let (score, flags) = scored[&(a, b)];
        let (Some(chunks_a), Some(chunks_b)) = (chunks_of.get(&a), chunks_of.get(&b)) else {
            continue;
        };
        let mut best: Option<(u32, &MentionRow, &MentionRow)> = None;
        for chunk in chunks_a.intersection(chunks_b) {
            for x in &by_chunk_entity[&(*chunk, a)] {
                for y in &by_chunk_entity[&(*chunk, b)] {
                    let distance = if x.end <= y.start {
                        y.start - x.end
                    } else {
                        x.start.saturating_sub(y.end)
                    };
                    if best.is_none_or(|(d, bx, by)| {
                        (distance, x.id, y.id) < (d, bx.id, by.id)
                    }) {
                        best = Some((distance, x, y));
                    }
                }
            }
        }
        // A pair that only talks, never named in one chunk, has no mention
        // pair the topology can bind; it is left out rather than invented.
        let Some((distance, source, target)) = best else {
            continue;
        };
        output.push(ContextualEvidenceRecord {
            source_entity_id: a,
            target_entity_id: b,
            source_mention_id: source.id,
            target_mention_id: target.id,
            chunk_id: source.chunk_id,
            weight_bits: ((score / max_score) as f32).max(0.05).to_bits(),
            byte_distance: distance,
            flags,
            reserved: 0,
        });
    }
    output.sort_unstable_by_key(|row| (row.chunk_id, row.source_mention_id, row.target_mention_id));
    output
}

#[cfg(test)]
mod tests {
    use super::*;

    fn mention(id: u64, entity: u64, sentence: u32, start: u32) -> MentionRow {
        MentionRow {
            id,
            entity_id: entity,
            chunk_id: 900 + u64::from(sentence / 4),
            start,
            end: start + 4,
            sentence,
        }
    }

    /// Paragraph p holds sentence p; bytes 100p..100p+99.
    fn layout(count: u32) -> (Vec<u32>, Vec<(u32, u32)>) {
        (
            (0..count).collect(),
            (0..count).map(|p| (p * 100, p * 100 + 99)).collect(),
        )
    }

    #[test]
    fn one_record_per_pair_with_the_closest_mentions() {
        let (sentence_paragraph, paragraphs) = layout(40);
        let mentions = vec![
            mention(1, 10, 0, 0),
            mention(2, 20, 0, 50),
            mention(3, 10, 1, 100),
            mention(4, 20, 1, 108),
        ];
        let records = select(&ContextInput {
            mentions: &mentions,
            sentence_paragraph: &sentence_paragraph,
            paragraphs: &paragraphs,
            turns: &[],
        });
        assert_eq!(records.len(), 1);
        let record = records[0];
        assert_eq!((record.source_mention_id, record.target_mention_id), (3, 4));
        assert_eq!(record.byte_distance, 4);
        assert_ne!(record.flags & FLAG_SAME_SENTENCE, 0);
    }

    #[test]
    fn a_single_shared_sentence_is_not_enough() {
        let (sentence_paragraph, paragraphs) = layout(40);
        let mentions = vec![mention(1, 10, 0, 0), mention(2, 20, 0, 50)];
        let records = select(&ContextInput {
            mentions: &mentions,
            sentence_paragraph: &sentence_paragraph,
            paragraphs: &paragraphs,
            turns: &[],
        });
        assert!(records.is_empty());
    }

    #[test]
    fn talking_links_a_pair_named_together_once() {
        let (sentence_paragraph, paragraphs) = layout(40);
        let mentions = vec![mention(1, 10, 0, 0), mention(2, 20, 0, 50)];
        let turns = [
            SpeakerTurn { entity_id: 10, quote_start: 210 },
            SpeakerTurn { entity_id: 20, quote_start: 310 },
            SpeakerTurn { entity_id: 10, quote_start: 410 },
        ];
        let records = select(&ContextInput {
            mentions: &mentions,
            sentence_paragraph: &sentence_paragraph,
            paragraphs: &paragraphs,
            turns: &turns,
        });
        assert_eq!(records.len(), 1);
        assert_ne!(records[0].flags & FLAG_TALKS_WITH, 0);
    }

    #[test]
    fn a_frequent_entity_does_not_link_to_everything() {
        // Entity 1 is in every paragraph; entities 2..=9 each appear in two
        // paragraphs, always beside it but never in its sentence.
        let (sentence_paragraph, paragraphs) = layout(200);
        let mut mentions = Vec::new();
        let mut id = 0;
        for p in 0..200u32 {
            id += 1;
            mentions.push(mention(id, 1, p, p * 100));
        }
        // Different sentences in the same paragraph are modelled by giving
        // the partner its own sentence index mapped to the same paragraph.
        let mut sentence_paragraph = sentence_paragraph;
        for other in 2..=9u64 {
            for k in 0..2u32 {
                let paragraph = (other as u32) * 10 + k;
                let sentence = sentence_paragraph.len() as u32;
                sentence_paragraph.push(paragraph);
                id += 1;
                mentions.push(MentionRow {
                    id,
                    entity_id: other,
                    chunk_id: 900 + u64::from(paragraph / 4),
                    start: paragraph * 100 + 60,
                    end: paragraph * 100 + 64,
                    sentence,
                });
            }
        }
        let records = select(&ContextInput {
            mentions: &mentions,
            sentence_paragraph: &sentence_paragraph,
            paragraphs: &paragraphs,
            turns: &[],
        });
        assert!(records.is_empty(), "co-presence with a ubiquitous entity is chance");
    }

    #[test]
    fn each_entity_keeps_only_its_strongest_links() {
        let (sentence_paragraph, paragraphs) = layout(100);
        let mut mentions = Vec::new();
        let mut id = 0;
        // Hub 1 shares 2..=11 sentences with partners 2..=11.
        let mut sentence = 0;
        for partner in 2..=11u64 {
            for _ in 0..partner {
                id += 1;
                mentions.push(mention(id, 1, sentence, sentence * 100));
                id += 1;
                mentions.push(mention(id, partner, sentence, sentence * 100 + 10));
                sentence += 1;
            }
        }
        let (sentence_paragraph, paragraphs) = if sentence as usize > sentence_paragraph.len() {
            layout(sentence)
        } else {
            (sentence_paragraph, paragraphs)
        };
        let records = select(&ContextInput {
            mentions: &mentions,
            sentence_paragraph: &sentence_paragraph,
            paragraphs: &paragraphs,
            turns: &[],
        });
        // Partners each have one link, so every link survives through them;
        // the cap bounds what the hub alone would keep, not the union.
        assert_eq!(records.len(), 10);
        assert!(records.iter().all(|r| r.source_entity_id == 1));
    }
}
