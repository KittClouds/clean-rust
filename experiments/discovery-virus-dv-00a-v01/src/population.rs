//! Deterministic benchmark pattern populations P16 / P64 / P256.
//!
//! The populations are derived once from the pinned Shortrun corpus, sealed as
//! artifacts, and then reused as compiled input. They are experimenter-frozen
//! pattern inventories -- not learned supervision -- and their composition is
//! reported so a favourable score cannot hide behind a convenient population.
//!
//! Composition is round-robin across three anchor stress groups:
//! * `rare`         -- anchor corpus frequency <= 6;
//! * `common`       -- both literals are common (anchor frequency >= 400);
//! * `concentrated` -- many patterns share one moderate-frequency anchor.
//!
//! P16, P64 and P256 are nested prefixes of one deterministic master ordering.
//!
//! The pinned corpus is a single document, so true document frequency is
//! degenerate (1 for every present token). The instrument therefore uses corpus
//! token frequency as the anchor-rarity statistic and names it accordingly in
//! every receipt.

use std::collections::{BTreeSet, HashMap};

use crate::json::Json;
use crate::pattern::{build_pattern, Item, Pattern};
use crate::sha256;
use crate::token::{TokenSpan, Vocab};

pub struct Corpus {
    pub vocab: Vocab,
    pub tokens: Vec<TokenSpan>,
    pub sentences: Vec<(u32, u32)>,
    /// Corpus token frequency per (base) token id.
    pub freq: Vec<u32>,
}

pub fn analyze_corpus(text: &str) -> Corpus {
    let mut vocab = Vocab::from_tokens(Vec::new());
    let (tokens, sentences) = crate::token::tokenize(text, &mut vocab);
    vocab.seal_base();
    let base_len = vocab.base_len() as usize;
    let mut freq = vec![0u32; base_len];
    for token in &tokens {
        if (token.norm_id as usize) < base_len {
            freq[token.norm_id as usize] += 1;
        }
    }
    Corpus {
        vocab,
        tokens,
        sentences,
        freq,
    }
}

impl Corpus {
    pub fn freq_map(&self) -> HashMap<u32, u32> {
        self.freq
            .iter()
            .enumerate()
            .filter(|(_, &count)| count > 0)
            .map(|(id, &count)| (id as u32, count))
            .collect()
    }

    pub fn vocab_len(&self) -> u32 {
        self.vocab.base_len()
    }

    pub fn token_text(&self, id: u32) -> &str {
        self.vocab.token(id).unwrap_or("")
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Group {
    Rare,
    Common,
    Concentrated,
}

impl Group {
    fn as_str(self) -> &'static str {
        match self {
            Self::Rare => "rare",
            Self::Common => "common",
            Self::Concentrated => "concentrated",
        }
    }
}

struct Skeleton {
    a: u32,
    b: u32,
    /// Number of tokens between `a` and `b` observed in the corpus.
    gap: u8,
    count: u32,
    group: Group,
}

/// Build the deterministic master ordering and take the first `size` patterns.
pub fn benchmark_population(corpus: &Corpus, size: usize) -> Vec<Pattern> {
    let freq = corpus.freq_map();
    let mut rare = Vec::new();
    let mut common = Vec::new();
    let mut concentrated = Vec::new();

    // Pair observations at token distance 2..=4.
    let mut pair_counts: HashMap<(u32, u32, u8), u32> = HashMap::new();
    let capacity = corpus.tokens.len();
    for (i, token) in corpus.tokens.iter().enumerate() {
        if (token.norm_id as usize) >= corpus.vocab_len() as usize {
            continue;
        }
        for gap in 2u8..=4 {
            let j = i + gap as usize;
            if j >= capacity {
                break;
            }
            let other = corpus.tokens[j].norm_id;
            if (other as usize) >= corpus.vocab_len() as usize {
                continue;
            }
            *pair_counts.entry((token.norm_id, other, gap)).or_insert(0) += 1;
        }
    }
    let mut pairs = pair_counts.into_iter().collect::<Vec<_>>();
    pairs.sort_unstable_by(|(a, ac), (b, bc)| {
        ac.cmp(bc)
            .then(a.0.cmp(&b.0))
            .then(a.1.cmp(&b.1))
            .then(a.2.cmp(&b.2))
    });
    pairs.reverse();

    for &((a, b, gap), count) in &pairs {
        let (da, db) = (freq[&a], freq[&b]);
        if da.min(db) <= 6 && da.max(db) <= 2_000 && count >= 1 {
            rare.push(Skeleton {
                a,
                b,
                gap,
                count,
                group: Group::Rare,
            });
        }
        if da >= 400 && db >= 400 && count >= 2 {
            common.push(Skeleton {
                a,
                b,
                gap,
                count,
                group: Group::Common,
            });
        }
    }

    // Concentrated: one moderate-frequency anchor with several distinct
    // suffixes at least as frequent as the anchor, so it stays the anchor.
    let mut by_anchor: HashMap<u32, Vec<(u32, u8, u32)>> = HashMap::new();
    for &((a, b, gap), count) in &pairs {
        let (da, db) = (freq[&a], freq[&b]);
        if (20..=300).contains(&da) && db >= da && count >= 1 {
            by_anchor.entry(a).or_default().push((b, gap, count));
        }
    }
    let mut anchors = by_anchor.into_iter().collect::<Vec<_>>();
    anchors.sort_unstable_by_key(|(anchor, _)| *anchor);
    for (anchor, mut suffixes) in anchors {
        suffixes.sort_unstable_by(|x, y| x.0.cmp(&y.0).then(x.1.cmp(&y.1)));
        for (b, gap, count) in suffixes.into_iter().take(4) {
            concentrated.push(Skeleton {
                a: anchor,
                b,
                gap,
                count,
                group: Group::Concentrated,
            });
        }
    }

    // Deterministic ordering inside each group.
    rare.sort_unstable_by(|x, y| {
        freq[&x.a]
            .min(freq[&x.b])
            .cmp(&freq[&y.a].min(freq[&y.b]))
            .then(x.a.cmp(&y.a))
            .then(x.b.cmp(&y.b))
            .then(x.gap.cmp(&y.gap))
    });
    common.sort_unstable_by(|x, y| {
        y.count
            .cmp(&x.count)
            .then(x.a.cmp(&y.a))
            .then(x.b.cmp(&y.b))
            .then(x.gap.cmp(&y.gap))
    });
    concentrated.sort_unstable_by(|x, y| x.a.cmp(&y.a).then(x.b.cmp(&y.b)).then(x.gap.cmp(&y.gap)));

    // Round-robin 1:2:2 so every inventory carries all three stress groups.
    let mut master = Vec::with_capacity(size);
    let (mut ri, mut ci, mut si) = (0usize, 0usize, 0usize);
    let mut seen = BTreeSet::new();
    let mut turn = 0usize;
    while master.len() < size && (ri < rare.len() || ci < common.len() || si < concentrated.len()) {
        let pick = match turn % 5 {
            0 => take(&rare, &mut ri),
            1 | 2 => take(&common, &mut ci),
            _ => take(&concentrated, &mut si),
        };
        turn += 1;
        let Some(skeleton) = pick else {
            continue;
        };
        let slot = if skeleton.gap <= 2 {
            "*{1}".to_string()
        } else {
            format!("*{{1..{}}}", skeleton.gap - 1)
        };
        let spec = format!(
            "{} {} {}",
            corpus.token_text(skeleton.a),
            slot,
            corpus.token_text(skeleton.b)
        );
        if !seen.insert(spec.clone()) {
            continue;
        }
        let pattern = build_pattern(
            master.len() as u32,
            &spec,
            skeleton.group.as_str(),
            None,
            &|token| corpus.vocab.id(token),
        )
        .expect("corpus-derived pattern must resolve");
        master.push(pattern);
    }
    master
}

fn take<'a, T>(items: &'a [T], cursor: &mut usize) -> Option<&'a T> {
    let item = items.get(*cursor);
    if item.is_some() {
        *cursor += 1;
    }
    item
}

/// Seal an inventory: canonical manifest plus identity hash.
pub fn manifest(inventory: &str, patterns: &[Pattern], corpus: &Corpus) -> Json {
    let freq = corpus.freq_map();
    let mut entries = Vec::with_capacity(patterns.len());
    let mut canonical = String::new();
    let mut group_counts: HashMap<&str, u64> = HashMap::new();
    for pattern in patterns {
        *group_counts.entry(pattern.group).or_insert(0) += 1;
        let anchor_id = pattern.anchor_token;
        let anchor_text = corpus.token_text(anchor_id).to_string();
        let anchor_frequency = freq.get(&anchor_id).copied().unwrap_or(0);
        canonical.push_str(&format!(
            "{}\t{}\t{}\t{}\t{}\n",
            pattern.id, pattern.spec, pattern.group, anchor_text, anchor_frequency
        ));
        entries.push(
            Json::obj()
                .put("pattern_id", pattern.id as u64)
                .put("spec", pattern.spec.clone())
                .put("group", pattern.group)
                .put("anchor", anchor_text)
                .put("anchor_token_id", anchor_id as u64)
                .put("anchor_frequency", anchor_frequency as u64)
                .put("item_count", pattern.items.len() as u64)
                .put(
                    "slot_items",
                    pattern.items.iter().filter(|i| i.is_slot()).count() as u64,
                ),
        );
    }
    let mut groups = group_counts.into_iter().collect::<Vec<_>>();
    groups.sort_unstable();
    let group_json = groups
        .into_iter()
        .fold(Json::obj(), |acc, (name, count)| acc.put(name, count));
    Json::obj()
        .put("inventory", inventory)
        .put("pattern_count", patterns.len() as u64)
        .put("group_counts", group_json)
        .put(
            "canonical_sha256",
            sha256::hex(&sha256::digest(canonical.as_bytes())),
        )
        .put("patterns", Json::Arr(entries))
}

pub fn literal_count(pattern: &Pattern) -> usize {
    pattern
        .items
        .iter()
        .filter(|item| matches!(item, Item::Literal(_)))
        .count()
}
