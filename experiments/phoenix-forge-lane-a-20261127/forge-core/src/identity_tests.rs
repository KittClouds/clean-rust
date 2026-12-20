//! Model-free identity reconciliation tests on synthetic documents.

use crate::cache::{LocalMention, RegionPayload};
use crate::identity::{genesis, reconcile, IdentityState, ReconcileReport, RegionLink};
use crate::keys::{ner_dependency, NerConfig};
use crate::pins::RuntimePins;
use crate::revision::{build_revision, Revision};
use std::sync::Arc;

fn dep() -> crate::keys::NerDependency {
    ner_dependency(
        &RuntimePins {
            model_manifest_sha256: "m".into(),
            model_asset_count: 1,
            model_asset_bytes: 1,
            onnxruntime_sha256: "o".into(),
            onnxruntime_version: "t",
            b08_receipt_sha256: "b".into(),
            extractor_source_sha256: "e".into(),
        },
        &NerConfig::reference(4),
    )
}

fn rev(text: &str) -> Revision {
    build_revision(Arc::from(text), &dep(), 384, 64).unwrap()
}

/// Fake NER: one mention on the first word of every non-blank line.
fn payloads(r: &Revision) -> Vec<Arc<RegionPayload>> {
    r.regions
        .iter()
        .map(|region| {
            let body = &r.source[region.start..region.end];
            let mut offset = 0u32;
            let mut mentions = Vec::new();
            for line in body.split_inclusive('\n') {
                if let Some(word) = line.split_whitespace().next() {
                    let s = offset + line.find(word).unwrap() as u32;
                    mentions.push(LocalMention {
                        char_start: s,
                        char_end: s + word.len() as u32,
                        word_start: 0,
                        word_end: 1,
                        logit: 0.0,
                        score: 0.9,
                        query_id: 0,
                        label_index: 0,
                    });
                }
                offset += line.len() as u32;
            }
            Arc::new(RegionPayload { windows: 1, mentions: mentions.into_boxed_slice() })
        })
        .collect()
}

fn chapter(n: usize) -> String {
    format!("Chapter {n}\nAlpha{n} walked.\nBeta{n} spoke.\nGamma{n} left.\nDelta{n} slept.\n")
}

fn doc(order: &[usize]) -> String {
    let mut s = String::from("Preface text.\nBook 1: One\n");
    for &n in order {
        s.push_str(&chapter(n));
    }
    s
}

fn start(text: &str) -> (IdentityState, Revision) {
    let r = rev(text);
    let p = payloads(&r);
    (genesis([9; 16], &r, &p), r)
}

fn step(prev: &IdentityState, text: &str) -> (IdentityState, ReconcileReport, Revision) {
    let r = rev(text);
    let p = payloads(&r);
    let (s, rep) = reconcile(prev, &r, &p);
    (s, rep, r)
}

fn ids(s: &IdentityState) -> Vec<[u8; 16]> {
    s.regions.iter().map(|r| r.id).collect()
}

#[test]
fn unchanged_carries_everything() {
    let (g, _) = start(&doc(&[1, 2, 3]));
    let (s, rep, _) = step(&g, &doc(&[1, 2, 3]));
    assert_eq!(ids(&s), ids(&g));
    assert_eq!(rep.mention_ids_born, 0);
    assert_eq!(rep.mention_ids_retired, 0);
    assert_eq!(rep.duplicate_ids, 0);
}

#[test]
fn move_keeps_ids_and_mentions() {
    let (g, _) = start(&doc(&[1, 2, 3, 4]));
    let (s, rep, _) = step(&g, &doc(&[1, 3, 4, 2]));
    let gi = ids(&g);
    assert_eq!(ids(&s), vec![gi[0], gi[1], gi[3], gi[4], gi[2]]);
    assert_eq!(rep.mention_ids_born, 0);
    assert!(matches!(rep.per_region[4], RegionLink::Exact { moved: true, .. }));
}

#[test]
fn deletion_retires_only_the_deleted_region() {
    let (g, _) = start(&doc(&[1, 2, 3]));
    let (s, rep, _) = step(&g, &doc(&[1, 3]));
    assert_eq!(rep.region_ids_retired, 1);
    assert_eq!(rep.mention_ids_retired, 4);
    assert_eq!(s.regions.len(), 3);
}

#[test]
fn duplicate_insertion_keeps_original_and_births_copy() {
    let (g, _) = start(&doc(&[1, 2, 3, 4]));
    let (s, rep, _) = step(&g, &doc(&[1, 2, 3, 2, 4]));
    let gi = ids(&g);
    assert_eq!(s.regions[2].id, gi[2], "original keeps id via neighbours");
    assert!(matches!(rep.per_region[4], RegionLink::DuplicateNew));
    assert_ne!(s.regions[4].id, gi[2]);
    assert_eq!(rep.mention_ids_born, 4, "copy starts a fresh mention lineage");
    assert_eq!(rep.duplicate_ids, 0);
}

#[test]
fn ambiguous_duplicate_relocation_is_reported() {
    // Two identical chapters, then both vanish and one copy appears elsewhere
    // with no neighbour evidence.
    let (g, _) = start(&doc(&[1, 2, 3, 2, 4]));
    let (_, rep, _) = step(&g, &doc(&[2, 1, 3, 4]));
    assert_eq!(rep.ambiguous_regions, 1);
    assert_eq!(rep.ambiguity_candidates, 2);
}

#[test]
fn edit_keeps_region_and_untouched_mentions() {
    let (g, _) = start(&doc(&[1, 2, 3]));
    let edited = doc(&[1, 2, 3]).replace("Beta2 spoke.", "Beta2 spoke loudly.");
    let (s, rep, _) = step(&g, &edited);
    assert_eq!(ids(&s), ids(&g));
    assert!(matches!(rep.per_region[2], RegionLink::Edited { .. }));
    // 13 mentions (preface + 3x4); the edited line's mention is reborn.
    assert_eq!(rep.mention_ids_carried, 12);
    assert_eq!(rep.mention_ids_born, 1);
}

#[test]
fn line_insertion_shifts_but_carries_mentions() {
    let (g, _) = start(&doc(&[1, 2, 3]));
    let edited = doc(&[1, 2, 3]).replace("Gamma2 left.\n", "Inserted line here.\nGamma2 left.\n");
    let (s, rep, _) = step(&g, &edited);
    assert_eq!(ids(&s), ids(&g));
    assert_eq!(rep.mention_ids_carried, 13);
    assert_eq!(rep.mention_ids_born, 1);
}

#[test]
fn split_inherits_on_larger_child_and_carries_all_mentions() {
    let (g, _) = start(&doc(&[1, 2, 3]));
    let split = doc(&[1, 2, 3]).replace("Delta2 slept.\n", "Chapter 9\nDelta2 slept.\n");
    let (s, rep, _) = step(&g, &split);
    assert_eq!(s.regions.len(), 5);
    assert!(matches!(rep.per_region[2], RegionLink::SplitInherit { children: 2 }));
    assert!(matches!(rep.per_region[3], RegionLink::SplitChild));
    assert_eq!(s.regions[2].id, ids(&g)[2]);
    assert_eq!(rep.mention_ids_born, 0);
    assert_eq!(rep.duplicate_ids, 0);
}

#[test]
fn merge_inherits_from_larger_parent() {
    let (g, _) = start(&doc(&[1, 2, 3]));
    let merged = doc(&[1, 2, 3]).replace("Chapter 3\n", "");
    let (s, rep, _) = step(&g, &merged);
    assert_eq!(s.regions.len(), 3);
    assert!(matches!(rep.per_region[2], RegionLink::MergeInherit { absorbed: 1 }));
    assert_eq!(s.regions[2].id, ids(&g)[2], "equal parents: earliest continues");
    assert_eq!(rep.ties_broken_by_position, 1);
    assert_eq!(rep.region_ids_absorbed_by_merge, 1);
    assert_eq!(rep.mention_ids_born, 0, "both parents' mentions continue");
}

#[test]
fn new_chapter_is_born() {
    let (g, _) = start(&doc(&[1, 2]));
    let (_, rep, _) = step(&g, &doc(&[1, 7, 2]));
    assert_eq!(rep.links.get("new"), Some(&1));
    assert_eq!(rep.region_ids_born, 1);
}

/// Regression (FIC-02/03a r1): mentions spanning a line break were reborn in
/// every revision, even when their region was unchanged.
#[test]
fn multi_line_mentions_are_carried() {
    let text = doc(&[1, 2, 3]);
    let with_span = |r: &Revision| -> Vec<Arc<RegionPayload>> {
        let mut out = payloads(r);
        for (region, payload) in r.regions.iter().zip(out.iter_mut()) {
            let body = &r.source[region.start..region.end];
            if let Some(nl) = body.find("walked.\n") {
                let s = nl as u32;
                let e = s + "walked.\nBeta".len() as u32;
                let mut ms = payload.mentions.to_vec();
                ms.push(LocalMention { char_start: s, char_end: e, word_start: 0, word_end: 2, logit: 0.0, score: 0.9, query_id: 0, label_index: 1 });
                *payload = Arc::new(RegionPayload { windows: 1, mentions: ms.into_boxed_slice() });
            }
        }
        out
    };
    let r0 = rev(&text);
    let g = genesis([9; 16], &r0, &with_span(&r0));
    // Unchanged.
    let r1 = rev(&text);
    let (_, rep) = reconcile(&g, &r1, &with_span(&r1));
    assert_eq!(rep.mention_ids_born, 0);
    assert_eq!(rep.mentions_carried_in_exact_regions, rep.mentions_in_exact_regions);
    // Edited elsewhere in the region: the spanning mention still carries.
    let edited = text.replace("Delta2 slept.", "Delta2 slept soundly.");
    let r2 = rev(&edited);
    let (_, rep) = reconcile(&g, &r2, &with_span(&r2));
    assert_eq!(rep.mention_ids_born, 1, "only the edited line's mention is reborn");
}

#[test]
fn history_dependence_is_explicit() {
    // Same final text via two histories: semantic content identical, ids may differ.
    let (g, _) = start(&doc(&[1, 2, 3]));
    let (a, _, _) = step(&g, &doc(&[1, 3, 2]));
    let (fresh, _) = start(&doc(&[1, 3, 2]));
    assert_ne!(ids(&a), ids(&fresh));
    let sha = |s: &IdentityState| s.regions.iter().map(|r| r.content_sha256).collect::<Vec<_>>();
    assert_eq!(sha(&a), sha(&fresh));
}
