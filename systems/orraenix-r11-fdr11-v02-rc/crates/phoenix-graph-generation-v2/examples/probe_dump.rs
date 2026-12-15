//! Dumps a generation's mentions and typed relationship candidates as JSONL
//! for offline scoring (read-only).
//! probe_dump <generation.pgg2>
use phoenix_graph_generation_v2::{
    EntityRecord, MentionRecord, PageKind, TypedRelationshipCandidateRecord,
    VerifiedGraphGenerationV2,
};
use std::collections::BTreeMap;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let path = std::env::args().nth(1).ok_or("generation path")?;
    let generation = VerifiedGraphGenerationV2::open(path)?;
    let entities: &[EntityRecord] = generation.typed_page(PageKind::Entities)?;
    let names = entities
        .iter()
        .map(|e| Ok((e.id, (generation.resolve_string(e.label)?.to_owned(), e.kind))))
        .collect::<Result<BTreeMap<_, _>, Box<dyn std::error::Error>>>()?;
    let mentions: &[MentionRecord] = generation.typed_page(PageKind::Mentions)?;
    for m in mentions {
        let (label, kind) = names.get(&m.entity_id).cloned().unwrap_or_default();
        println!(
            "{}",
            serde_json_line(&[
                ("row", "\"mention\"".into()),
                ("start", m.start.to_string()),
                ("end", m.end.to_string()),
                ("entity", quote(&label)),
                ("kind", kind.to_string()),
            ])
        );
    }
    let relations: &[TypedRelationshipCandidateRecord] =
        generation.typed_page(PageKind::TypedRelationshipCandidates)?;
    for r in relations {
        let source = names.get(&r.source_entity_id).map_or("", |n| n.0.as_str());
        let target = names.get(&r.target_entity_id).map_or("", |n| n.0.as_str());
        println!(
            "{}",
            serde_json_line(&[
                ("row", "\"relation\"".into()),
                ("head", quote(source)),
                ("tail", quote(target)),
                ("relation", r.relation.to_string()),
                ("premise_start", r.premise_start.to_string()),
                ("premise_end", r.premise_end.to_string()),
            ])
        );
    }
    Ok(())
}

fn quote(value: &str) -> String {
    let mut out = String::from("\"");
    for c in value.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

fn serde_json_line(fields: &[(&str, String)]) -> String {
    let body = fields
        .iter()
        .map(|(key, value)| format!("\"{key}\":{value}"))
        .collect::<Vec<_>>()
        .join(",");
    format!("{{{body}}}")
}
