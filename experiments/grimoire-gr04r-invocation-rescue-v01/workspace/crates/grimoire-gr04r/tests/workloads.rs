//! The domain-size generator is the GR-04 generator when the domain size is GR-04's.

use grimoire_gr04_harness::tasks_w4;
use grimoire_gr04r::stress::{DEEP_SIZE, deep, deep7, dual7, w4_domain};

#[test]
fn three_fresh_entities_reproduce_w4() {
    let (a, b) = (tasks_w4(0x6704_0002, 32, 48, 5), w4_domain(0x6704_0002, 32, 3));
    assert_eq!(a.len(), b.len());
    for (a, b) in a.iter().zip(&b) {
        assert_eq!(a.id, b.id);
        assert_eq!(a.hidden.encode(), b.hidden.encode());
        assert_eq!(a.observed, b.observed, "{}", a.id);
    }
}

#[test]
fn deep_targets_are_inside_the_universe() {
    let tasks = deep(0x6704_5104, 16);
    assert_eq!(tasks.len(), 80);
    assert!(tasks.iter().all(|t| t.hidden.cost() <= DEEP_SIZE));
    assert!(tasks.iter().filter(|t| t.hidden.cost() >= 5).count() >= 40);
}

#[test]
fn union_targets_have_size_seven() {
    let mut tasks = deep7(0x6704_5105, 16);
    tasks.extend(dual7(0x6704_5106, 16));
    assert_eq!(tasks.len(), 160);
    assert!(tasks.iter().all(|t| t.hidden.cost() == 7), "{:?}", tasks.iter().map(|t| t.hidden.cost()).collect::<Vec<_>>());
}
