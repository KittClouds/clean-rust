//! Logical-model verification (DL-G09, DL-G10). The Chrysalis dictionary is compared against a
//! model map and the independent reference oracle, across buffered and persisted entries,
//! across snapshots, and across checkpoint restoration.

#[path = "../../dragonfly-lev/tests/support/reference.rs"]
mod reference;

use std::collections::BTreeMap;

use dragonfly_lev::{Policy, Radius};
use dragonfly_lev_chrysalis::{
    Answer, ApproximateDictionary, FstChangeType, Limits, Query, Status,
};
use reference::{Kind, Rng, KINDS};

const ALPHABET: [char; 4] = ['a', 'b', '\u{e9}', '\u{20ac}'];

type Model = BTreeMap<String, u64>;
type Expected = Vec<(String, u64, u8)>;

fn policy_of(kind: Kind) -> Policy {
    match kind {
        Kind::Levenshtein => Policy::Levenshtein,
        Kind::Osa => Policy::Osa,
    }
}

fn random_text(rng: &mut Rng, max_len: usize) -> String {
    let len = rng.below(max_len + 1);
    (0..len)
        .map(|_| ALPHABET[rng.below(ALPHABET.len())])
        .collect()
}

/// The logical answer: every model entry the reference oracle admits, in key order.
fn expected(model: &Model, kind: Kind, query: &str, k: u8) -> Expected {
    let qc: Vec<char> = query.chars().collect();
    model
        .iter()
        .filter_map(|(key, value)| {
            let kc: Vec<char> = key.chars().collect();
            reference::bounded(kind, &qc, &kc, k).map(|d| (key.clone(), *value, d))
        })
        .collect()
}

fn observed(answer: &Answer) -> Expected {
    answer
        .matches
        .iter()
        .map(|m| (m.key.clone(), m.value, m.distance))
        .collect()
}

fn query(text: &str, kind: Kind, k: u8) -> Query<'_> {
    Query {
        text,
        policy: policy_of(kind),
        radius: Radius::new(k).unwrap(),
    }
}

#[test]
fn live_search_equals_the_logical_model_across_buffered_and_persisted_entries() {
    let dict = ApproximateDictionary::new().unwrap();
    let mut model = Model::new();
    let mut rng = Rng::new(0xD1C7_0001);
    for round in 0..40 {
        for _ in 0..25 {
            if !model.is_empty() && rng.below(4) == 0 {
                let victim = model.keys().nth(rng.below(model.len())).unwrap().clone();
                dict.remove(&victim).unwrap();
                model.remove(&victim);
            } else {
                let key = random_text(&mut rng, 6);
                let value = rng.next_u64() % 1000;
                dict.insert(&key, value).unwrap();
                model.insert(key, value);
            }
        }
        if round % 5 == 1 {
            // A bulk load, which may override keys already present.
            let batch: Model = (0..12)
                .map(|_| (random_text(&mut rng, 6), rng.next_u64() % 1000))
                .collect();
            dict.insert_all(batch.iter().map(|(key, value)| (key.as_str(), *value)))
                .unwrap();
            model.extend(batch);
        }
        if round % 7 == 3 {
            assert_eq!(dict.force_rebuild().unwrap(), FstChangeType::FstRebuilt);
        }
        assert_eq!(dict.entry_count().unwrap(), model.len(), "round {round}");
        for _ in 0..6 {
            let text = random_text(&mut rng, 5);
            for kind in KINDS {
                for k in 0..=2u8 {
                    let answer = dict
                        .search(query(&text, kind, k), Limits::ENVELOPE)
                        .unwrap();
                    assert_eq!(answer.status, Status::Complete, "{kind:?} k={k} {text:?}");
                    assert_eq!(answer.snapshot, None);
                    assert_eq!(
                        observed(&answer),
                        expected(&model, kind, &text, k),
                        "round {round} {kind:?} k={k} {text:?}"
                    );
                }
            }
        }
    }
}

#[test]
fn snapshot_is_immutable_and_carries_its_identity() {
    let dict = ApproximateDictionary::new().unwrap();
    let mut model = Model::new();
    let mut rng = Rng::new(0xD1C7_0002);
    for _ in 0..60 {
        let key = random_text(&mut rng, 5);
        let value = rng.next_u64() % 100;
        dict.insert(&key, value).unwrap();
        model.insert(key, value);
    }
    let frozen = model.clone();
    let snapshot = dict.snapshot().unwrap();
    let id = snapshot.id();

    // The live dictionary moves on: inserts, removals and a rebuild.
    for _ in 0..80 {
        let key = random_text(&mut rng, 5);
        if rng.below(3) == 0 {
            dict.remove(&key).unwrap();
            model.remove(&key);
        } else {
            let value = rng.next_u64() % 100;
            dict.insert(&key, value).unwrap();
            model.insert(key, value);
        }
    }
    assert_eq!(dict.force_rebuild().unwrap(), FstChangeType::FstRebuilt);

    for text in ["", "a", "ab", "\u{e9}a", "bb\u{20ac}"] {
        for kind in KINDS {
            for k in 0..=2u8 {
                let frozen_answer = snapshot
                    .search(query(text, kind, k), Limits::ENVELOPE)
                    .unwrap();
                assert_eq!(frozen_answer.snapshot, Some(id));
                assert_eq!(frozen_answer.status, Status::Complete);
                assert_eq!(
                    observed(&frozen_answer),
                    expected(&frozen, kind, text, k),
                    "snapshot {kind:?} k={k} {text:?}"
                );

                let live = dict.search(query(text, kind, k), Limits::ENVELOPE).unwrap();
                assert_eq!(live.snapshot, None);
                assert_eq!(
                    observed(&live),
                    expected(&model, kind, text, k),
                    "live {kind:?} k={k} {text:?}"
                );
            }
        }
    }
    assert!(
        id.revision > 0,
        "a populated dictionary has a non-zero revision"
    );
}

#[test]
fn checkpoint_restore_round_trips_the_logical_state() {
    let dict = ApproximateDictionary::new().unwrap();
    let mut model = Model::new();
    let mut rng = Rng::new(0xD1C7_0003);
    for i in 0..40u64 {
        let key = random_text(&mut rng, 6);
        dict.insert(&key, i).unwrap();
        model.insert(key, i);
    }
    assert_eq!(dict.force_rebuild().unwrap(), FstChangeType::FstRebuilt);
    let victim = model.keys().next().unwrap().clone();
    dict.remove(&victim).unwrap();
    model.remove(&victim);

    let restored = ApproximateDictionary::restore(dict.checkpoint()).unwrap();
    for text in ["a", "ab", "b\u{e9}", ""] {
        for kind in KINDS {
            for k in 0..=2u8 {
                let answer = restored
                    .search(query(text, kind, k), Limits::ENVELOPE)
                    .unwrap();
                assert_eq!(answer.status, Status::Complete);
                assert_eq!(
                    observed(&answer),
                    expected(&model, kind, text, k),
                    "{kind:?} k={k} {text:?}"
                );
            }
        }
    }
}
