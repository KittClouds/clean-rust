//! Standalone consumer: the kernel alone, with no dictionary (DL-00 sections 2 and 6).
//!
//! Run: `cargo run -p dragonfly-lev --example standalone`

use dragonfly_lev::{Matcher, Policy, Radius};

/// The distance of `candidate` from `query`, if it is within radius two.
fn within_two(query: &str, candidate: &str, policy: Policy) -> Option<u8> {
    Matcher::new(query, policy, Radius::TWO)
        .expect("query within the envelope")
        .distance(candidate)
}

fn cell(distance: Option<u8>) -> String {
    distance.map_or_else(|| "> 2".to_owned(), |d| d.to_string())
}

fn main() {
    // The discriminating pairs from DL-00 section 2. A distance above the radius shows as "> 2".
    let pairs = [
        ("dragonfly", "dragonfly"),
        ("dragonfly", "dragonfy"),
        ("dragonfly", "drgaonfly"),
        ("CA", "AC"),
        ("CA", "ABC"),
    ];
    println!("{:<12}{:<12}{:>6}{:>6}", "query", "candidate", "lev", "osa");
    for (query, candidate) in pairs {
        println!(
            "{:<12}{:<12}{:>6}{:>6}",
            query,
            candidate,
            cell(within_two(query, candidate, Policy::Levenshtein)),
            cell(within_two(query, candidate, Policy::Osa)),
        );
    }

    // A small word list at radius one.
    let words = ["dragonfly", "dragonfy", "dragon", "flyer", "Dragonfly"];
    let matcher = Matcher::new("dragonfly", Policy::Osa, Radius::ONE).expect("within the envelope");
    let admitted: Vec<(&str, u8)> = words
        .iter()
        .filter_map(|word| matcher.distance(word).map(|d| (*word, d)))
        .collect();
    println!("radius 1 admits: {admitted:?}");

    // Streaming: stop as soon as the state can no longer reach an accepting state.
    let mut state = matcher.start();
    let mut consumed: usize = 0;
    for c in "zzzzzzzzzz".chars() {
        state = matcher.step(&state, c);
        consumed += 1;
        if !matcher.verdict(&state).viable {
            break;
        }
    }
    println!("pruned after {consumed} scalars of a non-matching stream");
}
