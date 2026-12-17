//! Writes every attribution in a document as JSON lines (for fixture building).
//! attribution_export <workspace.json> <document> [Label=Alias ...]
use phoenix_alex::{Entry, Lexicon};
use phoenix_attribution::{attribute, Attribution};
use phoenix_workspace::EntityRegistry;
use std::path::Path;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<String> = std::env::args().collect();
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
            .ok_or("no such label")?;
        entry.aliases.push(alias.to_owned());
        entries.retain(|e| !e.label.eq_ignore_ascii_case(alias));
    }
    let lexicon = Lexicon::build(&entries)?;
    let label = |id: u64| {
        entries
            .iter()
            .find(|e| e.id == id)
            .map(|e| e.label.clone())
            .unwrap_or_default()
    };
    for u in attribute(&text, &lexicon) {
        let (class, speaker) = match &u.attribution {
            Attribution::Direct(id) => ("direct", label(*id)),
            Attribution::ActionBeat(id) => ("action_beat", label(*id)),
            Attribution::CarryForward(id) => ("carry_forward", label(*id)),
            Attribution::Ambiguous(ids) => (
                "ambiguous",
                ids.iter().map(|i| label(*i)).collect::<Vec<_>>().join("|"),
            ),
            Attribution::Unresolved => ("unresolved", String::new()),
        };
        println!(
            "{}",
            serde_json::json!({
                "start": u.start, "end": u.end, "class": class, "speaker": speaker,
                "evidence": u.evidence.map(|(s, e)| [s, e]),
            })
        );
    }
    let registry_out = entries
        .iter()
        .map(|e| serde_json::json!({"id": e.id, "label": e.label, "aliases": e.aliases, "kind": e.kind as u8}))
        .collect::<Vec<_>>();
    eprintln!("{}", serde_json::to_string(&registry_out)?);
    Ok(())
}
