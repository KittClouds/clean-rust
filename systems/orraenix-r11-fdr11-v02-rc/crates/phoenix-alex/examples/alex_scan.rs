//! Scans a document with the lexicon built from a workspace's entity registry.
//! Read-only: the registry is never saved.
//! alex_scan <workspace.json> <document> [Label=Alias ...]
use phoenix_alex::{Entry, Lexicon, Resolution};
use phoenix_workspace::EntityRegistry;
use std::collections::BTreeMap;
use std::path::Path;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 3 {
        return Err("usage: alex_scan <workspace.json> <document> [Label=Alias ...]".into());
    }
    let registry = EntityRegistry::load_or_empty(Path::new(&args[1]))?;
    let text = std::fs::read_to_string(&args[2])?;
    let mut entries = registry
        .entities()
        .iter()
        .map(|e| Entry {
            id: e.id,
            label: e.label.clone(),
            aliases: e.aliases.clone(),
            kind: e.kind,
        })
        .collect::<Vec<_>>();
    for extra in &args[3..] {
        let (label, alias) = extra.split_once('=').ok_or("expected Label=Alias")?;
        let entry = entries
            .iter_mut()
            .find(|e| e.label.eq_ignore_ascii_case(label))
            .ok_or_else(|| format!("no entity labelled {label}"))?;
        entry.aliases.push(alias.to_owned());
        // A folded identity stops being its own entity.
        let folded = alias.to_owned();
        entries.retain(|e| !e.label.eq_ignore_ascii_case(&folded));
    }
    let started = std::time::Instant::now();
    let lexicon = Lexicon::build(&entries)?;
    let built = started.elapsed();
    let started = std::time::Instant::now();
    let hits = lexicon.scan(&text);
    let scanned = started.elapsed();
    let label = entries
        .iter()
        .map(|e| (e.id, e.label.as_str()))
        .collect::<BTreeMap<_, _>>();
    let mut per_entity = BTreeMap::<&str, usize>::new();
    let mut ambiguous = BTreeMap::<String, usize>::new();
    for hit in &hits {
        match &hit.resolution {
            Resolution::Unique(id) => *per_entity.entry(label[id]).or_default() += 1,
            Resolution::Ambiguous(ids) => {
                let names = ids
                    .iter()
                    .map(|id| label[id])
                    .collect::<Vec<_>>()
                    .join(" | ");
                let surface = &text[hit.start as usize..hit.end as usize];
                *ambiguous
                    .entry(format!("{surface} -> {names}"))
                    .or_default() += 1;
            }
        }
    }
    println!(
        "{} entities, {} surfaces, build {:?}; {} bytes scanned in {:?}; {} hits ({} ambiguous)",
        lexicon.entry_count(),
        lexicon.surface_count(),
        built,
        text.len(),
        scanned,
        hits.len(),
        ambiguous.values().sum::<usize>()
    );
    let mut top = per_entity.into_iter().collect::<Vec<_>>();
    top.sort_by_key(|&(_, n)| std::cmp::Reverse(n));
    for (name, n) in top.iter().take(25) {
        println!("  {n:6}  {name}");
    }
    for (what, n) in &ambiguous {
        println!("  ambiguous {n:4}  {what}");
    }
    Ok(())
}
