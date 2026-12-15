//! Run against a private copy of the Phoenix shortrun workspace.
use std::collections::HashMap;
use std::hint::black_box;
use std::path::PathBuf;
use std::time::Instant;

use memchr::memmem::Finder;
use phoenix_app_core::workspace_search::{SearchKind, SearchScope, WorkspaceSearchIndex};
use phoenix_workspace::{open_document, EntryKind, WorkspaceDocument};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let manifest = PathBuf::from(std::env::args_os().nth(1).expect("pass workspace.json"));
    let workspace = WorkspaceDocument::load(&manifest)?;
    let leases: HashMap<_, _> = workspace
        .entries()
        .iter()
        .filter(|entry| entry.kind == EntryKind::Note)
        .map(|entry| open_document(&manifest, &workspace, entry.id).map(|lease| (entry.id, lease)))
        .collect::<Result<_, _>>()?;
    let literal_corpus: Vec<_> = workspace
        .entries()
        .iter()
        .filter(|entry| entry.kind == EntryKind::Note)
        .map(|entry| {
            (
                entry.name.as_str(),
                entry.name.to_lowercase(),
                leases[&entry.id].content.to_lowercase(),
            )
        })
        .collect();

    let started = Instant::now();
    let mut index = WorkspaceSearchIndex::build(&manifest, &workspace, SearchScope::Workspace)?;
    let cold = started.elapsed();
    println!(
        "notes={} rows={} cold_ms={:.3}",
        leases.len(),
        index.row_count(),
        cold.as_secs_f64() * 1000.0
    );
    assert!(cold.as_millis() < 500);

    let cases = [
        (
            "Native graph renderer",
            "Native graph renderer",
            "",
            SearchKind::Note,
        ),
        (
            "Reader final check",
            "Reader final check",
            "",
            SearchKind::Note,
        ),
        (
            "Story Branching",
            "Welcome",
            "Story Branching",
            SearchKind::Heading,
        ),
        ("Rust Town", "Welcome", "Rust Town", SearchKind::Heading),
        (
            "Heroes & Villains",
            "Welcome",
            "Heroes & Villains",
            SearchKind::Heading,
        ),
        (
            "traffic accidents",
            "Welcome",
            "traffic accidents",
            SearchKind::Passage,
        ),
        (
            "Hercules Elixir",
            "Welcome",
            "Hercules Elixir",
            SearchKind::Passage,
        ),
        (
            "Jolie Wrangler",
            "Welcome",
            "Jolie Wrangler",
            SearchKind::Passage,
        ),
        (
            "Mara folded letter",
            "Reader final check",
            "Mara",
            SearchKind::Passage,
        ),
        (
            "platform clock",
            "Reader final check",
            "platform clock",
            SearchKind::Passage,
        ),
        (
            "train rounding bend",
            "Reader final check",
            "train",
            SearchKind::Passage,
        ),
    ];
    let mut literal_hits = 0;
    for (query, note, anchor, kind) in cases {
        let lower_query = query.to_lowercase();
        let finder = Finder::new(lower_query.as_bytes());
        let exact = literal_corpus.iter().any(|(name, title, body)| {
            *name == note
                && (finder.find(title.as_bytes()).is_some()
                    || finder.find(body.as_bytes()).is_some())
        });
        literal_hits += usize::from(exact);
        let hits = index.search(query)?;
        for hit in &hits {
            let saved = &leases[&hit.lease.entry_id];
            assert_eq!(hit.lease, saved.token());
            if let Some(range) = &hit.source {
                assert!(saved
                    .content
                    .get(range.start as usize..range.end as usize)
                    .is_some_and(|text| !text.is_empty()));
            }
        }
        let rank = hits
            .iter()
            .position(|hit| {
                hit.note.as_ref() == note
                    && hit.kind == kind
                    && (anchor.is_empty()
                        || hit.snippet.to_lowercase().contains(&anchor.to_lowercase()))
            })
            .map(|offset| offset + 1);
        println!("{query:?}: rank={rank:?} literal_on_target_note={exact}");
        assert!(rank.is_some_and(|rank| rank <= if kind == SearchKind::Passage { 5 } else { 3 }));
    }
    let missing = "zqxphxneverseen";
    assert!(index.search(missing)?.is_empty());
    let note_id = workspace
        .entries()
        .iter()
        .find(|entry| entry.name == "Reader final check")
        .unwrap()
        .id;
    let mut scoped =
        WorkspaceSearchIndex::build(&manifest, &workspace, SearchScope::Note(note_id))?;
    assert!(scoped.search("Hercules Elixir")?.is_empty());
    assert_eq!(scoped.search("platform clock")?[0].lease.entry_id, note_id);

    // Lowercase queries once for the literal scan control.
    let lower_queries: Vec<_> = cases.iter().map(|case| case.0.to_lowercase()).collect();
    let queries = cases.len();
    let prepared: Vec<_> = lower_queries
        .iter()
        .map(|query| Finder::new(query.as_bytes()))
        .collect();
    let mut lexical_ms = Vec::with_capacity(queries * 100);
    let mut literal_ms = Vec::with_capacity(queries * 100);
    for _ in 0..100 {
        for ((query, _, _, _), finder) in cases.iter().zip(&prepared) {
            let started = Instant::now();
            black_box(index.search(black_box(query))?);
            lexical_ms.push(started.elapsed().as_secs_f64() * 1000.0);
            let started = Instant::now();
            let matches = literal_corpus
                .iter()
                .filter(|(_, title, body)| {
                    finder.find(title.as_bytes()).is_some()
                        || finder.find(body.as_bytes()).is_some()
                })
                .count();
            black_box(matches);
            literal_ms.push(started.elapsed().as_secs_f64() * 1000.0);
        }
    }
    lexical_ms.sort_by(f64::total_cmp);
    literal_ms.sort_by(f64::total_cmp);
    let p50 = |times: &[f64]| times[times.len() / 2];
    let p99 = |times: &[f64]| times[times.len() * 99 / 100];
    println!(
        "literal_target_notes={literal_hits}/{}; {} warm queries",
        cases.len(),
        lexical_ms.len()
    );
    println!(
        "QPS+snippets ms p50={:.3} p99={:.3}",
        p50(&lexical_ms),
        p99(&lexical_ms)
    );
    println!(
        "literal scan ms p50={:.3} p99={:.3}",
        p50(&literal_ms),
        p99(&literal_ms)
    );
    assert!(p99(&lexical_ms) < 20.0);
    Ok(())
}
