//! GR-03 construction inducer, A1 slice: typed anti-unification over pre-grouped demonstrations
//! (induction calculus, section 2, steps 2 to 4).
//!
//! Scope of this slice: one segmentation per demonstration (the one given by the envelope's own
//! occurrence order), positional alignment, lexical and participant positions, and variable sharing.
//! Not yet implemented: alternative segmentations, the program side of structural supervision,
//! restriction by observations, enumeration, identity and equivalence, outcomes, and any
//! publication. Nothing here publishes or authorises anything.
#![forbid(unsafe_code)]

use grimoire_construction::envelope::{Envelope, Occurrence};

/// One position of an induced pattern.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Item {
    /// The same lexical lemma at this position in every demonstration.
    Lex(String),
    /// A participant of one category. `var` is shared only with positions whose referents coincide
    /// in every demonstration (step 4).
    Slot { category: String, var: usize },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Failure {
    /// Demonstrations of one candidate pattern must have equal length (step 2).
    Unequal,
    /// The position is neither a lexical item shared by all demonstrations nor a participant of one
    /// category in all of them (step 3). Holds the position index.
    Mixed(usize),
    /// No demonstrations were given.
    Empty,
}

const PARTICIPANT: &str = "entity";

fn ordered(env: &Envelope) -> Vec<&Occurrence> {
    let mut v: Vec<&Occurrence> = env.occurrences.iter().collect();
    v.sort_by_key(|o| o.from);
    v
}

/// The referent of a participant occurrence: its first listed entity.
fn referent(o: &Occurrence) -> Option<(&str, &str)> {
    if o.category.as_deref() != Some(PARTICIPANT) {
        return None;
    }
    o.entities.first().map(|e| (PARTICIPANT, e.as_str()))
}

/// The lemma of a lexical occurrence: an anchor with no category.
fn lemma(o: &Occurrence) -> Option<&str> {
    if o.category.is_some() {
        return None;
    }
    o.anchor.as_ref().map(|a| a.lemma.as_str())
}

/// Every admissible reading of the aligned demonstrations, in a fixed order, without duplicates.
///
/// Two readings are produced when a participant referent repeats across positions in every
/// demonstration: the merged reading shares one variable there, and the split reading keeps them
/// apart (step 4 keeps both). Otherwise the single reading is returned.
pub fn align(demos: &[Envelope]) -> Result<Vec<Vec<Item>>, Failure> {
    let first = demos.first().ok_or(Failure::Empty)?;
    let rows: Vec<Vec<&Occurrence>> = demos.iter().map(ordered).collect();
    let len = ordered(first).len();
    if rows.iter().any(|r| r.len() != len) {
        return Err(Failure::Unequal);
    }

    // Classify each position: lexical (same lemma everywhere) or participant (all participants).
    enum Column {
        Lex(String),
        Slot(Vec<(String, String)>),
    }
    let mut columns: Vec<Column> = Vec::with_capacity(len);
    for i in 0..len {
        let cells: Vec<&Occurrence> = rows.iter().map(|r| r[i]).collect();
        if let Some(l) = lemma(cells[0]) {
            if cells.iter().all(|c| lemma(c) == Some(l)) {
                columns.push(Column::Lex(l.to_string()));
                continue;
            }
            return Err(Failure::Mixed(i));
        }
        let refs: Option<Vec<(String, String)>> = cells
            .iter()
            .map(|c| referent(c).map(|(cat, id)| (cat.to_string(), id.to_string())))
            .collect();
        match refs {
            Some(r) => columns.push(Column::Slot(r)),
            None => return Err(Failure::Mixed(i)),
        }
    }

    // Merged reading: positions whose referent tuples are identical share one variable.
    let mut merged: Vec<Item> = Vec::with_capacity(len);
    let mut seen: Vec<(Vec<(String, String)>, usize)> = Vec::new();
    let mut split: Vec<Item> = Vec::with_capacity(len);
    let mut next_split = 0usize;
    for col in &columns {
        match col {
            Column::Lex(l) => {
                merged.push(Item::Lex(l.clone()));
                split.push(Item::Lex(l.clone()));
            }
            Column::Slot(tuple) => {
                let var = match seen.iter().find(|(t, _)| t == tuple) {
                    Some((_, v)) => *v,
                    None => {
                        let v = seen.len();
                        seen.push((tuple.clone(), v));
                        v
                    }
                };
                merged.push(Item::Slot { category: PARTICIPANT.into(), var });
                split.push(Item::Slot { category: PARTICIPANT.into(), var: next_split });
                next_split += 1;
            }
        }
    }

    let mut out = vec![merged];
    if !out.contains(&split) {
        out.push(split);
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    use grimoire_construction::envelope::{Anchor, Occurrence, Provenance, Source, SCHEMA};

    fn ent(i: usize, e: &str) -> Occurrence {
        Occurrence {
            id: format!("o{i}"),
            from: i,
            to: i + 1,
            anchor: None,
            category: Some(PARTICIPANT.into()),
            entities: vec![e.into()],
            concepts: vec![],
            predicates: vec![],
            literals: vec![],
            provenance: "test".into(),
        }
    }

    fn lex(i: usize, lemma: &str) -> Occurrence {
        Occurrence {
            id: format!("o{i}"),
            from: i,
            to: i + 1,
            anchor: Some(Anchor { lemma: lemma.into(), form: None, class: None }),
            category: None,
            entities: vec![],
            concepts: vec![],
            predicates: vec![],
            literals: vec![],
            provenance: "test".into(),
        }
    }

    fn demo(id: &str, occ: Vec<Occurrence>) -> Envelope {
        Envelope {
            schema: SCHEMA.into(),
            source: Source { id: id.into(), text: id.into(), sha256: "0".into() },
            tokens: vec![],
            occurrences: occ,
            completeness: "complete".into(),
            provenance: Provenance { regime: "R0".into(), producer: "test".into(), version: 1 },
        }
    }

    fn slot(var: usize) -> Item {
        Item::Slot { category: PARTICIPANT.into(), var }
    }

    #[test]
    fn distinct_participants_give_distinct_slots() {
        let d1 = demo("d1", vec![ent(0, "alice"), lex(1, "tek"), ent(2, "bob")]);
        let d2 = demo("d2", vec![ent(0, "carol"), lex(1, "tek"), ent(2, "dana")]);
        assert_eq!(align(&[d1, d2]).unwrap(), vec![vec![slot(0), Item::Lex("tek".into()), slot(1)]]);
    }

    #[test]
    fn repeated_referent_in_every_demonstration_yields_merged_and_split_readings() {
        let d1 = demo("d1", vec![ent(0, "alice"), lex(1, "tek"), ent(2, "alice")]);
        let d2 = demo("d2", vec![ent(0, "bob"), lex(1, "tek"), ent(2, "bob")]);
        let readings = align(&[d1, d2]).unwrap();
        assert_eq!(
            readings,
            vec![
                vec![slot(0), Item::Lex("tek".into()), slot(0)],
                vec![slot(0), Item::Lex("tek".into()), slot(1)],
            ]
        );
    }

    #[test]
    fn coincidence_in_one_demonstration_does_not_merge() {
        let d1 = demo("d1", vec![ent(0, "alice"), lex(1, "tek"), ent(2, "alice")]);
        let d2 = demo("d2", vec![ent(0, "carol"), lex(1, "tek"), ent(2, "dana")]);
        assert_eq!(align(&[d1, d2]).unwrap(), vec![vec![slot(0), Item::Lex("tek".into()), slot(1)]]);
    }

    #[test]
    fn unequal_length_has_no_common_pattern() {
        let d1 = demo("d1", vec![ent(0, "alice"), lex(1, "tek")]);
        let d2 = demo("d2", vec![ent(0, "bob"), lex(1, "tek"), ent(2, "dana")]);
        assert_eq!(align(&[d1, d2]), Err(Failure::Unequal));
    }

    #[test]
    fn mixed_position_fails_with_its_index() {
        let d1 = demo("d1", vec![ent(0, "alice"), lex(1, "tek")]);
        let d2 = demo("d2", vec![ent(0, "bob"), lex(1, "rut")]);
        assert_eq!(align(&[d1, d2]), Err(Failure::Mixed(1)));
    }

    #[test]
    fn no_demonstrations_is_an_error() {
        assert_eq!(align(&[]), Err(Failure::Empty));
    }
}
