//! DA-06 bounded compatibility check: the R05 Phoenix Alex path against the Dragonfly exact path, on the
//! same registry and the same text. No Dynamic NER or NLI runs. The comparison is limited to label and
//! alias surfaces that begin with a capital letter and resolve to one entity on each side. That is the
//! acceptance rule the R05 probe itself applies, so the two sides are compared under one rule.
//!
//! Derived surfaces are counted but not compared. R05 derives short forms that Dragonfly derives only by
//! its own kind rules, and that difference is a documented divergence, not a match-level disagreement.
//!
//! Usage: `dragonfly-r05-compat <registry-root> <text-file>`, where the registry root contains the
//! byte-identical copy of `entity-registry-v1.json` from the R05 data directory.

use std::collections::{BTreeMap, BTreeSet};
use std::path::PathBuf;

use dragonfly_alex::{EntityKind as DfKind, IdMode, LexiconInput, ScopeKey, SurfaceSource as DfSource};
use dragonfly_chrysalis::{BuildLimits, Generation, LexiconStore};
use phoenix_alex::{Entry, Lexicon, Resolution, SurfaceSource};
use phoenix_scene_contract::EntityKind as R05Kind;
use phoenix_workspace::EntityRegistry;
use serde_json::{json, Value};

fn map_kind(kind: R05Kind) -> DfKind {
    match kind {
        R05Kind::Character => DfKind::Character,
        R05Kind::Location => DfKind::Location,
        R05Kind::Npc => DfKind::Npc,
        R05Kind::Faction => DfKind::Faction,
        R05Kind::Event => DfKind::Event,
        R05Kind::Concept => DfKind::Concept,
        // The R05 kinds with no Dragonfly counterpart are mapped to Other. Kind only changes derived
        // surfaces, which this check does not compare.
        _ => DfKind::Other,
    }
}

fn capitalized_at(text: &str, start: usize) -> bool {
    text.get(start..)
        .and_then(|rest| rest.chars().next())
        .is_some_and(char::is_uppercase)
}

fn sample(text: &str, start: u32, end: u32, id: u64, labels: &BTreeMap<u64, String>) -> Value {
    json!({
        "start": start,
        "end": end,
        "surface": text.get(start as usize..end as usize).unwrap_or(""),
        "entity_id": id,
        "entity_label": labels.get(&id).cloned().unwrap_or_default(),
    })
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() != 3 {
        eprintln!("usage: dragonfly-r05-compat <registry-root> <text-file>");
        std::process::exit(2);
    }
    let root = PathBuf::from(&args[1]);
    let text = std::fs::read_to_string(&args[2]).expect("read text");

    let registry = EntityRegistry::load_or_empty(&root.join("workspace-v1.json")).expect("registry");
    let entities = registry.entities();
    let labels: BTreeMap<u64, String> = entities
        .iter()
        .map(|entity| (entity.id, entity.label.clone()))
        .collect();

    // R05 path: the probe's deterministic lexicon build and scan.
    let entries: Vec<Entry> = entities
        .iter()
        .map(|entity| Entry {
            id: entity.id,
            label: entity.label.clone(),
            aliases: entity.aliases.clone(),
            kind: entity.kind,
        })
        .collect();
    let r05 = Lexicon::build(&entries).expect("R05 lexicon");
    let r05_hits = r05.scan(&text);
    let mut r05_explicit: BTreeSet<(u32, u32, u64)> = BTreeSet::new();
    let mut r05_derived = 0usize;
    let mut r05_ambiguous = 0usize;
    for hit in &r05_hits {
        match hit.source {
            SurfaceSource::Label | SurfaceSource::Alias => match &hit.resolution {
                Resolution::Unique(id) => {
                    if capitalized_at(&text, hit.start as usize) {
                        r05_explicit.insert((hit.start, hit.end, *id));
                    }
                }
                Resolution::Ambiguous(_) => r05_ambiguous += 1,
            },
            SurfaceSource::Derived => r05_derived += 1,
        }
    }

    // Dragonfly path: the same entries, one batch, the consumer limits, the exact scan.
    let inputs: Vec<LexiconInput> = entities
        .iter()
        .map(|entity| LexiconInput {
            entity_id: entity.id.to_string(),
            label: entity.label.clone(),
            aliases: entity.aliases.clone(),
            kind: Some(map_kind(entity.kind)),
            scope: ScopeKey::default(),
        })
        .collect();
    let store = LexiconStore::new().expect("store");
    let report = store.bulk_upsert(inputs).expect("bulk load");
    let refused = report.refused.len();
    let snapshot = store.snapshot().expect("snapshot");
    let generation = Generation::build(&snapshot, BuildLimits::CONSUMER).expect("generation");
    let df_matches = dragonfly_alex::scan(
        generation.automaton(),
        generation.inventory(),
        &text,
        &ScopeKey::default(),
        IdMode::Stable,
    )
    .expect("scan");
    let mut df_explicit: BTreeSet<(u32, u32, u64)> = BTreeSet::new();
    let mut df_ambiguous = 0usize;
    let mut df_auto = 0usize;
    for found in &df_matches {
        match found.kind {
            DfSource::Canonical | DfSource::Alias => {
                let start = found.source_span.0;
                if !capitalized_at(&text, start) {
                    continue;
                }
                if found.entity_ids.len() != 1 {
                    df_ambiguous += 1;
                    continue;
                }
                let id: u64 = found.entity_ids[0].parse().expect("numeric entity id");
                df_explicit.insert((found.source_span.0 as u32, found.source_span.1 as u32, id));
            }
            DfSource::AutoAlias => df_auto += 1,
        }
    }

    let common: BTreeSet<_> = r05_explicit.intersection(&df_explicit).copied().collect();
    let only_r05: Vec<_> = r05_explicit.difference(&df_explicit).copied().collect();
    let only_df: Vec<_> = df_explicit.difference(&r05_explicit).copied().collect();

    // Overlap classification: a span on one side that another match on the other side covers.
    let overlaps = |span: (u32, u32), others: &BTreeSet<(u32, u32, u64)>| {
        others
            .iter()
            .any(|(start, end, _)| *start < span.1 && span.0 < *end)
    };
    let df_all_spans: BTreeSet<(u32, u32, u64)> = df_matches
        .iter()
        .map(|found| (found.source_span.0 as u32, found.source_span.1 as u32, 0))
        .collect();
    let r05_all_spans: BTreeSet<(u32, u32, u64)> = r05_hits
        .iter()
        .map(|hit| (hit.start, hit.end, 0))
        .collect();
    let only_r05_overlapped = only_r05
        .iter()
        .filter(|(start, end, _)| overlaps((*start, *end), &df_all_spans))
        .count();
    let only_df_overlapped = only_df
        .iter()
        .filter(|(start, end, _)| overlaps((*start, *end), &r05_all_spans))
        .count();

    let only_r05_samples: Vec<Value> = only_r05
        .iter()
        .take(12)
        .map(|(start, end, id)| {
            let mut value = sample(&text, *start, *end, *id, &labels);
            let covering: Vec<Value> = df_matches
                .iter()
                .filter(|found| (found.source_span.0 as u32) < *end && *start < (found.source_span.1 as u32))
                .map(|found| json!({
                    "start": found.source_span.0,
                    "end": found.source_span.1,
                    "surface": text.get(found.source_span.0..found.source_span.1).unwrap_or(""),
                    "kind": format!("{:?}", found.kind),
                    "entity_ids": found.entity_ids,
                }))
                .collect();
            value["dragonfly_overlapping"] = Value::Array(covering);
            value
        })
        .collect();
    // Per Dragonfly-only sample: whether the R05 lexicon holds the surface at all, and what it resolves
    // to. A surface that is present but unreported points at R05 scan suppression or boundary/capital
    // rules; an absent surface points at R05 admission or normalization.
    let only_df_samples: Vec<Value> = only_df
        .iter()
        .map(|(start, end, id)| {
            let mut value = sample(&text, *start, *end, *id, &labels);
            let surface = text.get(*start as usize..*end as usize).unwrap_or("");
            value["r05_lexicon_lookup"] = match r05.lookup(surface) {
                Some((resolution, source)) => json!(format!("{resolution:?} via {source:?}")),
                None => json!("absent"),
            };
            // R05 hits within 60 bytes of the span, with their spans: shows what R05 reported beside it.
            let nearby: Vec<Value> = r05_hits
                .iter()
                .filter(|hit| (hit.start as usize) < (*end as usize) + 60 && (*start as usize) < (hit.end as usize) + 60)
                .map(|hit| json!({
                    "start": hit.start,
                    "end": hit.end,
                    "surface": text.get(hit.start as usize..hit.end as usize).unwrap_or(""),
                    "resolution": format!("{:?}", hit.resolution),
                    "source": format!("{:?}", hit.source),
                }))
                .collect();
            value["r05_hits_nearby"] = Value::Array(nearby);
            value
        })
        .collect();

    // Divergence classes, counted. A same-span Dragonfly match with two or more entity identifiers is
    // the authority case: R05 resolves one identifier by label-over-alias and derived-form order, while
    // Dragonfly's exact path reports every identifier sharing the surface.
    let mut only_r05_same_span_multi = 0usize;
    let mut only_r05_same_span_other = 0usize;
    let mut only_r05_no_exact_span = 0usize;
    for (start, end, _) in &only_r05 {
        let same: Vec<&dragonfly_alex::KnownMatch> = df_matches
            .iter()
            .filter(|found| {
                (found.source_span.0 as u32, found.source_span.1 as u32) == (*start, *end)
            })
            .collect();
        if same.iter().any(|found| found.entity_ids.len() > 1) {
            only_r05_same_span_multi += 1;
        } else if !same.is_empty() {
            only_r05_same_span_other += 1;
        } else {
            only_r05_no_exact_span += 1;
        }
    }
    // Dragonfly-only spans: is the surface present in the R05 lexicon, and does the source text
    // violate an R05 whole-word rule (approximation of R05 boundary rules on the source characters).
    let mut only_df_surface_in_r05 = 0usize;
    let mut only_df_boundary_violation = 0usize;
    for (start, end, _) in &only_df {
        let surface = text.get(*start as usize..*end as usize).unwrap_or("");
        if r05.lookup(surface).is_some() {
            only_df_surface_in_r05 += 1;
        }
        let before = text.get(..*start as usize).and_then(|s| s.chars().next_back());
        let after = text.get(*end as usize..).and_then(|s| s.chars().next());
        let violation = before.is_some_and(|c| c.is_alphanumeric() || "-'\u{2018}\u{2019}./_\u{00B7}#&".contains(c))
            || after.is_some_and(|c| c.is_alphanumeric() || "-/_#&\u{00B7}".contains(c));
        if violation {
            only_df_boundary_violation += 1;
        }
    }

    let output = json!({
        "registry_entities": entities.len(),
        "registry_sha256_check": "see DA06-R05-COMPATIBILITY-V01.md",
        "text_bytes": text.len(),
        "r05": {
            "surfaces": r05.surface_count(),
            "hits_total": r05_hits.len(),
            "explicit_capitalized_unique": r05_explicit.len(),
            "derived_hits_not_compared": r05_derived,
            "ambiguous_explicit_hits_not_compared": r05_ambiguous,
        },
        "dragonfly": {
            "surfaces": generation.surface_count(),
            "refused_at_admission": refused,
            "matches_total": df_matches.len(),
            "explicit_capitalized_unique": df_explicit.len(),
            "auto_alias_matches_not_compared": df_auto,
            "ambiguous_explicit_matches_not_compared": df_ambiguous,
        },
        "comparison": {
            "common": common.len(),
            "only_r05": only_r05.len(),
            "only_dragonfly": only_df.len(),
            "only_r05_covered_by_a_dragonfly_match": only_r05_overlapped,
            "only_dragonfly_covered_by_an_r05_hit": only_df_overlapped,
            "only_r05_same_span_dragonfly_multi_entity": only_r05_same_span_multi,
            "only_r05_same_span_dragonfly_other_entity": only_r05_same_span_other,
            "only_r05_no_exact_dragonfly_span": only_r05_no_exact_span,
            "only_dragonfly_surface_present_in_r05_lexicon": only_df_surface_in_r05,
            "only_dragonfly_source_word_boundary_violation": only_df_boundary_violation,
            "only_r05_samples": only_r05_samples,
            "only_dragonfly_samples": only_df_samples,
        },
    });
    println!("{}", serde_json::to_string_pretty(&output).expect("json"));
}
