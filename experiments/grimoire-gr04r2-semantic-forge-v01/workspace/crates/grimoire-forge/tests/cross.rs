//! The study's selection must be the inherited one wherever both are defined.

use grimoire_abstraction::select::greedy_description;
use grimoire_forge::cross::{history_from, select};

fn ids(l: &grimoire_abstraction::def::Library) -> Vec<String> {
    l.defs().iter().map(|d| d.id.clone()).collect()
}

#[test]
fn selection_matches_the_inherited_greedy_and_ignores_the_thread_count() {
    let h = grimoire_gr04r::history(0x6704_8001);
    let inherited = greedy_description(&h.programs, &h.candidates, 4, &h.tables, &h.signatures);
    let one = select(&h, &[], &h.candidates, 4, 1);
    let many = select(&h, &[], &h.candidates, 4, 7);
    assert_eq!(ids(&one.library), ids(&inherited.library));
    assert_eq!(ids(&many.library), ids(&inherited.library));
    assert_eq!(one.bits_after, inherited.score);
}

#[test]
fn held_definitions_are_kept_and_not_bought_again() {
    let h = grimoire_gr04r::history(0x6704_8001);
    let first = select(&h, &[], &h.candidates, 2, 4);
    let next = select(&h, first.library.defs(), &h.candidates, usize::MAX, 4);
    assert!(ids(&first.library).iter().all(|i| ids(&next.library).contains(i)));
    assert!(next.new.iter().all(|d| first.library.get(&d.id).is_none()));
    assert_eq!(next.bits_before, first.bits_after);
}

#[test]
fn a_history_rebuilt_from_its_programs_finds_the_same_candidates() {
    let h = grimoire_gr04r::history(0x6704_8001);
    let again = history_from(&h.programs);
    let of = |d: &[grimoire_abstraction::def::Def]| d.iter().map(|d| d.id.clone()).collect::<Vec<_>>();
    assert_eq!(of(&again.candidates), of(&h.candidates));
}
