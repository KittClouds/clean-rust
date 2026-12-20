//! Reports the speaker evidence in a generation file (read-only).
//! speaker_report <generation.pgg2> [document.txt] [samples]
use phoenix_graph_generation_v2::{
    effective_speakers, EntityRecord, EvidenceRecord, EvidenceRole, PageKind, SpeakerClass,
    SpeakerEvidence, VerifiedGraphGenerationV2, VerifiedTopologyV2,
};
use std::collections::BTreeMap;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<String> = std::env::args().collect();
    let generation = VerifiedGraphGenerationV2::open(args.get(1).ok_or("generation path")?)?;
    VerifiedTopologyV2::open(&generation)?;
    let text = args.get(2).map(std::fs::read_to_string).transpose()?;
    let samples: usize = args.get(3).and_then(|s| s.parse().ok()).unwrap_or(0);
    let header = generation.header();
    println!(
        "document {} revision {} registry {} generation {} (topology verified)",
        header.native_document_id,
        header.document_revision,
        header.registry_revision,
        header.published_generation
    );
    let entities: &[EntityRecord] = generation.typed_page(PageKind::Entities)?;
    let labels = entities
        .iter()
        .map(|e| Ok((e.id, generation.resolve_string(e.label)?.to_owned())))
        .collect::<Result<BTreeMap<_, _>, Box<dyn std::error::Error>>>()?;
    let evidence: &[EvidenceRecord] = generation.typed_page(PageKind::Evidence)?;
    let mut roles = BTreeMap::<String, usize>::new();
    for record in evidence {
        let role = EvidenceRole::from_raw(record.role)
            .map_or_else(|| format!("unknown({})", record.role), |r| format!("{r:?}"));
        *roles.entry(role).or_default() += 1;
    }
    println!("{} entities; evidence by role: {roles:?}", entities.len());
    let speakers = evidence
        .iter()
        .filter_map(SpeakerEvidence::from_record)
        .collect::<Vec<_>>();
    let mut classes = BTreeMap::<String, usize>::new();
    let mut versions = BTreeMap::<u32, usize>::new();
    for s in &speakers {
        *classes.entry(format!("{:?}", s.class)).or_default() += 1;
        *versions.entry(s.attribution_version).or_default() += 1;
    }
    let malformed = evidence
        .iter()
        .filter(|r| r.role == EvidenceRole::Speaker as u16)
        .count()
        - speakers.len();
    println!(
        "speaker rows {} (malformed {malformed}); classes {classes:?}; attribution versions {versions:?}",
        speakers.len()
    );
    let effective = effective_speakers(evidence);
    let mut by_entity = BTreeMap::<&str, usize>::new();
    for e in &effective {
        let label = labels.get(&e.entity_id).map_or("<missing entity>", String::as_str);
        *by_entity.entry(label).or_default() += 1;
    }
    let mut top = by_entity.into_iter().collect::<Vec<_>>();
    top.sort_by_key(|&(_, n)| std::cmp::Reverse(n));
    println!("effective speakers: {} quotes; {:?}", effective.len(), &top[..top.len().min(12)]);
    if let (Some(text), true) = (&text, samples > 0) {
        let step = (speakers.len() / samples).max(1);
        for s in speakers.iter().step_by(step).take(samples) {
            let slice = |(a, b): (u32, u32)| text.get(a as usize..b as usize).unwrap_or("<out of range>");
            let class = match s.class {
                SpeakerClass::Direct => "direct",
                SpeakerClass::ActionBeat => "beat",
                SpeakerClass::CarryForward => "carry",
                SpeakerClass::Assigned => "assigned",
            };
            let quote: String = slice(s.quote).chars().take(90).collect();
            let cue: String = s.cue.map(slice).unwrap_or("").chars().take(90).collect();
            println!(
                "  [{class} → {}] {quote}\n      cue: {cue}",
                labels.get(&s.entity_id).map_or("?", String::as_str)
            );
        }
    }
    Ok(())
}
