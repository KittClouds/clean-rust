use std::collections::BTreeSet;

use memory_ascent_first_breath::{chrysalis::ChrysalisLane, consumer::EvidenceConsumer, corpus};
use memory_ascent_graph::{LexicalLayer, Universe};
use memory_ascent_vector::NativeVectorOrgan;

#[test]
fn chrysalis_shadow_preserves_consumer_and_filters_revoked_or_stale_candidates() {
    let temp = tempfile::tempdir().unwrap();
    let mut organ = NativeVectorOrgan::open(temp.path().join("shadow.sqlite")).unwrap();
    organ.database_mut().apply_change(&corpus::base_changeset()).unwrap();
    let universe = Universe::build(organ.database(), &corpus::base_references()).unwrap();
    let lexical = LexicalLayer::build(&universe).unwrap();
    let permitted = corpus::reference(0, "a", 1);
    let denied = corpus::reference(0, "b", 1);
    let word = corpus::WORDS[0];
    let lane = ChrysalisLane::build(
        "synthetic-v1".into(),
        vec![
            (word.into(), vec![permitted.clone(), denied.clone()]),
            ("zzsyntheticalias".into(), vec![denied.clone()]),
        ],
        &universe,
    ).unwrap();

    let exercise = |organ: &NativeVectorOrgan, expected| {
        let consumer = EvidenceConsumer {
            organ, space: corpus::space().id().unwrap(), generation: &permitted,
            universe: &universe, lexical: &lexical,
        };
        let gate = BTreeSet::from([denied.resource_id.clone()]);
        let baseline = consumer.answer(word, &[], 0, &gate).unwrap();
        let result = consumer.answer_with_chrysalis(&lane, "synthetic-v1", word, &[], 0, &gate).unwrap();
        assert_eq!(result.chrysalis.current_candidates, expected);
        let alias = consumer.answer_with_chrysalis(
            &lane, "synthetic-v1", "zzsyntheticalias", &[], 0, &BTreeSet::new(),
        ).unwrap();
        assert_eq!(alias.chrysalis.current_candidates, vec![denied.clone()]);
        assert_eq!(serde_json::to_value(baseline).unwrap(), serde_json::to_value(result.answer).unwrap());
        assert!(consumer.answer_with_chrysalis(&lane, "wrong", word, &[], 0, &gate).is_err());
    };
    exercise(&organ, vec![permitted.clone()]);
    organ.database_mut().apply_change(&corpus::supersession_changeset(0)).unwrap();
    // The alias appears only in the supplied lexicon, so GENESIS has no stale hit to resolve.
    let consumer = EvidenceConsumer {
        organ: &organ, space: corpus::space().id().unwrap(), generation: &permitted,
        universe: &universe, lexical: &lexical,
    };
    let result = consumer.answer_with_chrysalis(&lane, "synthetic-v1", "zzsyntheticalias", &[], 0, &BTreeSet::new());
    assert!(result.unwrap().chrysalis.current_candidates.is_empty());
}
