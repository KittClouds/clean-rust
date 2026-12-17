use super::*;

fn entry(id: u64, label: &str, aliases: &[&str], kind: EntityKind) -> Entry {
    Entry {
        id,
        label: label.into(),
        aliases: aliases.iter().map(|a| (*a).into()).collect(),
        kind,
    }
}

fn surfaces(lexicon: &Lexicon, text: &str) -> Vec<(String, Option<u64>)> {
    lexicon
        .scan(text)
        .into_iter()
        .map(|h| {
            (
                text[h.start as usize..h.end as usize].to_owned(),
                h.resolution.unique(),
            )
        })
        .collect()
}

#[test]
fn aliases_bind_a_secret_identity_to_one_entity() {
    let lexicon = Lexicon::build(&[
        entry(1, "Ryan", &["Quicksave"], EntityKind::Character),
        entry(2, "Jamie", &["Zanbato"], EntityKind::Character),
    ])
    .unwrap();
    let text = "Quicksave waved. Ryan’s grin widened while Zanbato and Jamie argued.";
    assert_eq!(
        surfaces(&lexicon, text),
        [
            ("Quicksave".into(), Some(1)),
            ("Ryan".into(), Some(1)),
            ("Zanbato".into(), Some(2)),
            ("Jamie".into(), Some(2)),
        ]
    );
}

#[test]
fn explicit_surfaces_outrank_derived_short_forms() {
    let lexicon = Lexicon::build(&[
        entry(1, "Jamie", &[], EntityKind::Character),
        entry(2, "Jamie and Ki-jung", &[], EntityKind::Character),
        entry(3, "Enrique Manada", &[], EntityKind::Character),
    ])
    .unwrap();
    assert_eq!(
        surfaces(&lexicon, "Jamie met Manada. Jamie and Ki-jung left."),
        [
            ("Jamie".into(), Some(1)),
            ("Manada".into(), Some(3)),
            ("Jamie and Ki-jung".into(), Some(2)),
        ]
    );
}

#[test]
fn shared_surfaces_stay_ambiguous() {
    let lexicon = Lexicon::build(&[
        entry(7, "Alex Mercer", &[], EntityKind::Character),
        entry(9, "Dana Mercer", &[], EntityKind::Character),
    ])
    .unwrap();
    let hits = lexicon.scan("Mercer shrugged.");
    assert_eq!(hits.len(), 1);
    assert_eq!(hits[0].resolution, Resolution::Ambiguous(vec![7, 9].into()));
    assert!(hits[0].resolution.unique().is_none());
}

#[test]
fn matches_whole_words_only() {
    let lexicon = Lexicon::build(&[
        entry(1, "Ryan", &[], EntityKind::Character),
        entry(2, "Jean", &[], EntityKind::Character),
    ])
    .unwrap();
    assert!(surfaces(&lexicon, "Bryant and Ryanair met Jean-Luc.").is_empty());
    assert_eq!(surfaces(&lexicon, "Ask Ryan.").len(), 1);
}

#[test]
fn len_has_no_span_inside_challenge() {
    let lexicon = Lexicon::build(&[entry(1, "Len", &[], EntityKind::Character)]).unwrap();
    assert_eq!(
        surfaces(&lexicon, "The courier accepted the challenge. Len replied."),
        [("Len".into(), Some(1))],
    );
}

#[test]
fn proper_names_need_a_capital_in_the_text() {
    let lexicon = Lexicon::build(&[
        entry(1, "Dad", &[], EntityKind::Character),
        entry(2, "mask", &[], EntityKind::Concept),
    ])
    .unwrap();
    assert_eq!(
        surfaces(
            &lexicon,
            "His dad laughed. Dad nodded behind the Mask and the mask."
        ),
        [
            ("Dad".into(), Some(1)),
            ("Mask".into(), Some(2)),
            ("mask".into(), Some(2)),
        ]
    );
}

#[test]
fn lookup_and_fingerprint_are_deterministic() {
    let a = [
        entry(2, "Jamie", &["Zanbato"], EntityKind::Character),
        entry(1, "Ryan", &["Quicksave"], EntityKind::Character),
    ];
    let mut b = a.clone();
    b.reverse();
    let (x, y) = (Lexicon::build(&a).unwrap(), Lexicon::build(&b).unwrap());
    assert_eq!(x.fingerprint(), y.fingerprint());
    assert_eq!(x.lookup("quicksave's").unwrap().0.unique(), Some(1));
    assert!(x.lookup("nobody").is_none());
    let changed = Lexicon::build(&[entry(1, "Ryan", &[], EntityKind::Character)]).unwrap();
    assert_ne!(changed.fingerprint(), x.fingerprint());
}

#[test]
fn byte_ranges_survive_multibyte_text() {
    let lexicon = Lexicon::build(&[entry(1, "Renesco", &[], EntityKind::Character)]).unwrap();
    let text = "“Then you must be Renesco!” Ryan said — “Renesco’s bar.”";
    let hits = lexicon.scan(text);
    assert_eq!(hits.len(), 2);
    for hit in hits {
        assert_eq!(&text[hit.start as usize..hit.end as usize], "Renesco");
    }
}
