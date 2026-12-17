//! Attributes every quote in a document using a workspace's entity registry.
//! Read-only. attribution_scan <workspace.json> <document> [samples] [Label=Alias ...]
use phoenix_alex::{Entry, Lexicon};
use phoenix_attribution::{attribute, Attribution};
use phoenix_workspace::EntityRegistry;
use std::collections::BTreeMap;
use std::path::Path;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 3 {
        return Err(
            "usage: attribution_scan <workspace.json> <document> [samples] [Label=Alias ...]"
                .into(),
        );
    }
    let registry = EntityRegistry::load_or_empty(Path::new(&args[1]))?;
    let text = std::fs::read_to_string(&args[2])?;
    let samples: usize = args.get(3).and_then(|s| s.parse().ok()).unwrap_or(0);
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
    for extra in args.iter().skip(4) {
        let (label, alias) = extra.split_once('=').ok_or("expected Label=Alias")?;
        let entry = entries
            .iter_mut()
            .find(|e| e.label.eq_ignore_ascii_case(label))
            .ok_or_else(|| format!("no entity labelled {label}"))?;
        entry.aliases.push(alias.to_owned());
        entries.retain(|e| !e.label.eq_ignore_ascii_case(alias));
    }
    let names = entries
        .iter()
        .map(|e| (e.id, e.label.clone()))
        .collect::<BTreeMap<_, _>>();
    let lexicon = Lexicon::build(&entries)?;
    let started = std::time::Instant::now();
    let utterances = attribute(&text, &lexicon);
    let took = started.elapsed();
    let class = |a: &Attribution| match a {
        Attribution::Direct(_) => "direct",
        Attribution::ActionBeat(_) => "action-beat",
        Attribution::CarryForward(_) => "carry-forward",
        Attribution::Ambiguous(_) => "ambiguous",
        Attribution::Unresolved => "unresolved",
    };
    let mut counts = BTreeMap::<&str, usize>::new();
    let mut by_speaker = BTreeMap::<String, usize>::new();
    for u in &utterances {
        *counts.entry(class(&u.attribution)).or_default() += 1;
        if let Some(id) = u.attribution.speaker() {
            *by_speaker.entry(names[&id].clone()).or_default() += 1;
        }
    }
    println!("{} quotes in {:?}: {:?}", utterances.len(), took, counts);
    let mut top = by_speaker.into_iter().collect::<Vec<_>>();
    top.sort_by_key(|&(_, n)| std::cmp::Reverse(n));
    println!("speakers: {:?}", &top[..top.len().min(12)]);
    if let Some(samples) = std::num::NonZeroUsize::new(samples) {
        let samples = samples.get();
        for want in ["direct", "action-beat", "carry-forward", "ambiguous"] {
            let picked = utterances
                .iter()
                .filter(|u| class(&u.attribution) == want)
                .collect::<Vec<_>>();
            let step = picked.len().div_ceil(samples).max(1);
            for u in picked.iter().step_by(step).take(samples) {
                let who = match &u.attribution {
                    Attribution::Ambiguous(ids) => ids
                        .iter()
                        .map(|i| names[i].as_str())
                        .collect::<Vec<_>>()
                        .join("|"),
                    a => a.speaker().map(|i| names[&i].clone()).unwrap_or_default(),
                };
                let line_start = text[..u.start as usize].rfind('\n').map_or(0, |i| i + 1);
                let line_end = text[u.end as usize..]
                    .find('\n')
                    .map_or(text.len(), |i| u.end as usize + i);
                let line = &text[line_start..line_end];
                let clip: String = line.chars().take(260).collect();
                println!("\n[{want} → {who}] {clip}");
            }
        }
    }
    Ok(())
}
