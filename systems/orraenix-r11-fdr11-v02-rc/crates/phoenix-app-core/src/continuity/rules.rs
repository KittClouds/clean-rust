use super::source::{from_range, NameEvidence, ResolvedFact, SentenceSpans};
use super::*;
use crate::appearances::{Appearance, AppearanceIndex, AppearanceKind, CharacterAppearances};
use phoenix_graph_generation_v2::SpeakerClass;

pub(super) fn evaluate(
    facts: &HashMap<u64, Vec<ResolvedFact<'_>>>,
    registry: &EntityRegistry,
    presence: Option<&AppearanceIndex>,
    spans: &SentenceSpans,
    active_order: usize,
    names: &[NameEvidence],
    ambiguous: &[Box<[u64]>],
) -> Vec<Finding> {
    let mut output = Vec::new();
    for (&id, facts) in facts {
        fact_conflicts(id, facts, &mut output);
        if let Some(character) = presence.and_then(|index| index.character(id)) {
            end_states(character, facts, spans, active_order, &mut output);
        }
    }
    name_variants(registry, names, ambiguous, &mut output);
    if let Some(index) = presence {
        for character in &index.characters {
            long_absences(character, index, spans, &mut output);
        }
    }
    output.sort_unstable_by_key(|item| {
        (
            item.reason.rule(),
            item.a.lease.entry_id.0,
            item.a.start,
            item.b.lease.entry_id.0,
            item.b.start,
            item.entity,
            item.id,
        )
    });
    output
}

/// One pair per additional distinct value for each key, instead of all pairs.
fn fact_conflicts(entity: u64, facts: &[ResolvedFact<'_>], output: &mut Vec<Finding>) {
    let mut ordered: Vec<_> = facts.iter().collect();
    ordered.sort_unstable_by_key(|fact| (fact.document_order, fact.evidence.start, fact.id));
    let mut first: HashMap<String, (&ResolvedFact<'_>, HashSet<String>)> = HashMap::new();
    for fact in ordered {
        let key = normalized_value(fact.key);
        let value = normalized_value(fact.value);
        let (reference, values) = first.entry(key).or_insert_with(|| (fact, HashSet::new()));
        if values.insert(value) && reference.id != fact.id {
            output.push(Finding::new(
                entity,
                Reason::ConflictingFacts {
                    key: reference.key.to_owned(),
                    a: reference.value.to_owned(),
                    b: fact.value.to_owned(),
                },
                reference.evidence,
                fact.evidence,
                &[(reference.id, reference.revision), (fact.id, fact.revision)],
            ));
        }
    }
}

fn normalized_value(value: &str) -> String {
    let mut result = String::with_capacity(value.len());
    for word in value.split_whitespace() {
        if !result.is_empty() {
            result.push(' ');
        }
        result.extend(word.chars().flat_map(char::to_lowercase));
    }
    result
}

fn end_states(
    character: &CharacterAppearances,
    facts: &[ResolvedFact<'_>],
    spans: &SentenceSpans,
    active_order: usize,
    output: &mut Vec<Finding>,
) {
    let dialogue = character.dialogue();
    for fact in facts {
        if !fact.key.eq_ignore_ascii_case("status")
            || !["dead", "gone"]
                .iter()
                .any(|value| fact.value.eq_ignore_ascii_case(value))
            || fact.document_order > active_order
        {
            continue;
        }
        let index = if fact.document_order == active_order {
            dialogue.partition_point(|line| line.start < fact.source_end)
        } else {
            0
        };
        let next = dialogue[index..]
            .iter()
            .filter(|line| {
                matches!(
                    line.kind,
                    AppearanceKind::Dialogue(SpeakerClass::Assigned | SpeakerClass::Direct)
                )
            })
            .filter_map(|line| appearance_evidence(spans, line))
            .find(|next| *next != fact.evidence);
        if let Some(next) = next {
            output.push(Finding::new(
                character.id,
                Reason::EndState {
                    value: fact.value.to_owned(),
                },
                fact.evidence,
                next,
                &[(fact.id, fact.revision)],
            ));
        }
    }
}

fn normalized_name(name: &str) -> String {
    let lower = normalized_value(name);
    let apostrophes = lower.replace('\u{2019}', "'");
    apostrophes
        .strip_suffix("'s")
        .or_else(|| apostrophes.strip_suffix("'"))
        .unwrap_or(&apostrophes)
        .to_owned()
}

fn name_variants(
    registry: &EntityRegistry,
    names: &[NameEvidence],
    ambiguous: &[Box<[u64]>],
    output: &mut Vec<Finding>,
) {
    let labels: HashMap<_, _> = registry
        .entities()
        .iter()
        .map(|entity| (entity.id, entity.label.as_str()))
        .collect();
    let anchored: HashMap<_, _> = names.iter().map(|row| (row.entity, row)).collect();
    let mut groups: HashMap<String, Vec<u64>> = HashMap::new();
    for row in names {
        if let Some(label) = labels.get(&row.entity) {
            let name = normalized_name(label);
            if !name.is_empty() {
                groups.entry(name).or_default().push(row.entity);
            }
        }
    }
    let mut pairs = HashSet::new();
    let mut pair_group = |ids: &[u64]| {
        // Large ambiguous groups get one witness per entity, with a common first entry.
        let mut witnesses = ids.iter().filter_map(|id| anchored.get(id).copied());
        let Some(first) = witnesses.next() else {
            return;
        };
        for second in witnesses {
            let (a, b) = if first.entity < second.entity {
                (first, second)
            } else {
                (second, first)
            };
            if a.entity == b.entity || a.raw == b.raw || !pairs.insert((a.entity, b.entity)) {
                continue;
            }
            let (left, right) = if a.sentence == b.sentence {
                (a.raw, b.raw)
            } else {
                (a.sentence, b.sentence)
            };
            output.push(Finding::new(
                a.entity,
                Reason::NameVariant { other: b.entity },
                left,
                right,
                &[],
            ));
        }
    };
    for ids in groups.values() {
        pair_group(ids);
    }
    for ids in ambiguous {
        pair_group(ids);
    }
}

fn appearance_evidence(spans: &SentenceSpans, row: &Appearance) -> Option<Evidence> {
    from_range(spans.lease, row.start, row.end).map(|evidence| spans.expand(evidence))
}

fn long_absences(
    character: &CharacterAppearances,
    index: &AppearanceIndex,
    spans: &SentenceSpans,
    output: &mut Vec<Finding>,
) {
    let mut occupied: HashMap<usize, (&Appearance, &Appearance)> = HashMap::new();
    for row in character.mentions().iter().chain(character.dialogue()) {
        if let Some(chapter) = index.chapter_at(row.start) {
            let (first, last) = occupied.entry(chapter).or_insert((row, row));
            if (row.start, row.end) < (first.start, first.end) {
                *first = row;
            }
            if (row.start, row.end) > (last.start, last.end) {
                *last = row;
            }
        }
    }
    if occupied.len() < MAJOR_CHARACTER_CHAPTERS {
        return;
    }
    let mut occupied: Vec<_> = occupied.into_iter().collect();
    occupied.sort_unstable_by_key(|(chapter, _)| *chapter);
    for pair in occupied.windows(2) {
        let [(before, (_, prior)), (after, (next, _))] = pair else {
            continue;
        };
        let missed_chapters = after - before - 1;
        if missed_chapters < ABSENT_CHAPTERS {
            continue;
        }
        if let Some((a, b)) =
            appearance_evidence(spans, prior).zip(appearance_evidence(spans, next))
        {
            output.push(Finding::new(
                character.id,
                Reason::LongAbsence { missed_chapters },
                a,
                b,
                &[],
            ));
        }
    }
}
