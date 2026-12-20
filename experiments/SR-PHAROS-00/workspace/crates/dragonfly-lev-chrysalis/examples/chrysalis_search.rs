//! Chrysalis consumer: approximate search over a mutable, persisted dictionary (DL-00 sections 10 and 12).
//!
//! Run: `cargo run -p dragonfly-lev-chrysalis --example chrysalis_search`

use dragonfly_lev_chrysalis::{ApproximateDictionary, DictError, Limits, Policy, Query, Radius};

fn main() -> Result<(), DictError> {
    let dict = ApproximateDictionary::new()?;
    dict.insert_all([
        ("dragonfly", 1),
        ("dragonfy", 2),
        ("drgaonfly", 3),
        ("dragon", 4),
    ])?;
    dict.insert("flyer", 5)?;

    let query = Query {
        text: "dragonfly",
        policy: Policy::Osa,
        radius: Radius::ONE,
    };
    let answer = dict.search(query, Limits::ENVELOPE)?;
    println!(
        "live search: status {:?}, snapshot {:?}",
        answer.status, answer.snapshot
    );
    for m in &answer.matches {
        println!("  {:<10} value {} distance {}", m.key, m.value, m.distance);
    }

    // A snapshot keeps reading the state it was taken at, whatever later happens to the live map.
    let snapshot = dict.snapshot()?;
    dict.remove("dragonfy")?;
    let live = dict.search(query, Limits::ENVELOPE)?;
    let frozen = snapshot.search(query, Limits::ENVELOPE)?;
    println!(
        "after removing dragonfy: live still has it = {}, snapshot {:?} still has it = {}",
        live.matches.iter().any(|m| m.key == "dragonfy"),
        snapshot.id(),
        frozen.matches.iter().any(|m| m.key == "dragonfy"),
    );

    // A work budget bounds traversal. The answer is explicitly incomplete, and every match is genuine.
    let limited = dict.search(
        query,
        Limits {
            work: 3,
            results: 10_000,
        },
    )?;
    println!(
        "work budget 3: status {:?}, {} genuine matches",
        limited.status,
        limited.matches.len()
    );
    Ok(())
}
