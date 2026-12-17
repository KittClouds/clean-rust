//! Dictionary behaviour: envelope refusals, explicit completion status under a work budget and
//! a result cap, persisted and buffered paths, batch consistency, and removal.

use dragonfly_lev::{LevError, Policy, Radius, MAX_QUERY_SCALARS};
use dragonfly_lev_chrysalis::{
    ApproximateDictionary, DictError, FstChangeType, Incompleteness, Limits, Query, Status,
    MAX_BATCH_QUERIES, MAX_KEY_BYTES,
};

fn q(text: &str, policy: Policy, k: u8) -> Query<'_> {
    Query {
        text,
        policy,
        radius: Radius::new(k).unwrap(),
    }
}

fn populated(n: usize) -> ApproximateDictionary {
    let dict = ApproximateDictionary::new().unwrap();
    for i in 0..n {
        dict.insert(&format!("k{i:03}"), i as u64).unwrap();
    }
    dict
}

#[test]
fn keys_at_the_byte_limit_are_admitted_and_one_byte_more_is_refused() {
    let dict = ApproximateDictionary::new().unwrap();
    let exact = "a".repeat(MAX_KEY_BYTES);
    dict.insert(&exact, 1).unwrap();
    assert_eq!(dict.get(&exact).unwrap(), Some(1));

    let over = "a".repeat(MAX_KEY_BYTES + 1);
    match dict.insert(&over, 2) {
        Err(DictError::Lev(LevError::KeyTooLong { bytes, limit })) => {
            assert_eq!((bytes, limit), (MAX_KEY_BYTES + 1, MAX_KEY_BYTES));
        }
        other => panic!("expected KeyTooLong, got {other:?}"),
    }
    assert_eq!(
        dict.get(&over).unwrap(),
        None,
        "a refused key is not stored"
    );
}

#[test]
fn batches_are_refused_whole_above_the_limit_and_admitted_at_it() {
    let dict = populated(3);
    let over = vec![q("a", Policy::Osa, 1); MAX_BATCH_QUERIES + 1];
    match dict.search_batch(&over, Limits::ENVELOPE) {
        Err(DictError::Lev(LevError::BatchTooLarge { queries, limit })) => {
            assert_eq!((queries, limit), (MAX_BATCH_QUERIES + 1, MAX_BATCH_QUERIES));
        }
        other => panic!("expected BatchTooLarge, got {other:?}"),
    }
    let at = vec![q("a", Policy::Osa, 1); MAX_BATCH_QUERIES];
    assert_eq!(
        dict.search_batch(&at, Limits::ENVELOPE).unwrap().len(),
        MAX_BATCH_QUERIES
    );
}

#[test]
fn one_invalid_query_refuses_the_whole_batch_before_any_search_runs() {
    let dict = populated(3);
    let long = "a".repeat(MAX_QUERY_SCALARS + 1);
    let batch = [q("k00", Policy::Osa, 1), q(&long, Policy::Osa, 1)];
    match dict.search_batch(&batch, Limits::ENVELOPE) {
        Err(DictError::Lev(LevError::QueryTooLong { scalars, limit })) => {
            assert_eq!((scalars, limit), (MAX_QUERY_SCALARS + 1, MAX_QUERY_SCALARS));
        }
        other => panic!("expected QueryTooLong, got {other:?}"),
    }
}

#[test]
fn batch_answers_equal_the_single_query_answers() {
    let dict = populated(40);
    let batch = [
        q("k05", Policy::Osa, 2),
        q("k19", Policy::Levenshtein, 1),
        q("", Policy::Osa, 2),
    ];
    let answers = dict.search_batch(&batch, Limits::ENVELOPE).unwrap();
    for (query, answer) in batch.iter().zip(&answers) {
        assert_eq!(&dict.search(*query, Limits::ENVELOPE).unwrap(), answer);
    }
}

#[test]
fn exhausted_work_budget_reports_work_and_returns_only_genuine_matches() {
    let dict = populated(120);
    let query = q("k055", Policy::Osa, 2);
    let full = dict.search(query, Limits::ENVELOPE).unwrap();
    assert_eq!(full.status, Status::Complete);
    assert!(!full.matches.is_empty());

    for work in [0u64, 1, 3, 10, 40] {
        let partial = dict
            .search(
                query,
                Limits {
                    work,
                    results: 10_000,
                },
            )
            .unwrap();
        assert_eq!(
            partial.status,
            Status::Incomplete(Incompleteness::Work),
            "work {work}"
        );
        for m in &partial.matches {
            assert!(
                full.matches.contains(m),
                "work {work}: {m:?} is not a genuine match"
            );
        }
    }
}

#[test]
fn result_cap_keeps_the_first_matches_in_key_order_and_reports_results() {
    let dict = populated(50);
    let query = q("k0", Policy::Levenshtein, 2);
    let full = dict.search(query, Limits::ENVELOPE).unwrap();
    assert_eq!(full.status, Status::Complete);
    assert!(full.matches.len() > 5);

    let capped = dict
        .search(
            query,
            Limits {
                work: 20_000_000,
                results: 5,
            },
        )
        .unwrap();
    assert_eq!(capped.status, Status::Incomplete(Incompleteness::Results));
    assert_eq!(capped.matches, full.matches[..5].to_vec());

    let exact = dict
        .search(
            query,
            Limits {
                work: 20_000_000,
                results: full.matches.len(),
            },
        )
        .unwrap();
    assert_eq!(
        exact.status,
        Status::Complete,
        "a cap equal to the count is not a truncation"
    );
}

#[test]
fn bulk_load_is_equivalent_to_single_inserts() {
    let entries: Vec<(String, u64)> = (0..300u64)
        .map(|i| (format!("w{:03}", i * 7 % 300), i))
        .collect();
    let single = ApproximateDictionary::new().unwrap();
    for (key, value) in &entries {
        single.insert(key, *value).unwrap();
    }
    let bulk = ApproximateDictionary::new().unwrap();
    bulk.insert_all(entries.iter().map(|(key, value)| (key.as_str(), *value)))
        .unwrap();
    for query in [q("w050", Policy::Osa, 2), q("w", Policy::Levenshtein, 1)] {
        assert_eq!(
            bulk.search(query, Limits::ENVELOPE).unwrap(),
            single.search(query, Limits::ENVELOPE).unwrap()
        );
    }
    let refused = ApproximateDictionary::new().unwrap();
    let over = "b".repeat(MAX_KEY_BYTES + 1);
    assert!(refused.insert_all([("ok", 1), (over.as_str(), 2)]).is_err());
    assert_eq!(
        refused.entry_count().unwrap(),
        0,
        "a refused bulk load writes nothing"
    );
}

#[test]
fn persisted_and_buffered_entries_answer_identically_and_removal_hides_both() {
    let dict = populated(60);
    let query = q("k01", Policy::Osa, 2);
    let buffered = dict.search(query, Limits::ENVELOPE).unwrap();
    assert_eq!(dict.force_rebuild().unwrap(), FstChangeType::FstRebuilt);
    let persisted = dict.search(query, Limits::ENVELOPE).unwrap();
    assert_eq!(buffered, persisted);

    let k010 = buffered
        .matches
        .iter()
        .find(|m| m.key == "k010")
        .expect("k010 is within one insertion of k01");
    assert_eq!(k010.distance, 1);

    dict.remove("k010").unwrap();
    let after = dict
        .search(q("k010", Policy::Osa, 0), Limits::ENVELOPE)
        .unwrap();
    assert!(after.matches.iter().all(|m| m.key != "k010"));

    dict.insert("k011x", 7).unwrap();
    let fresh = dict
        .search(q("k011", Policy::Osa, 1), Limits::ENVELOPE)
        .unwrap();
    assert!(fresh
        .matches
        .iter()
        .any(|m| m.key == "k011x" && m.value == 7));
}
