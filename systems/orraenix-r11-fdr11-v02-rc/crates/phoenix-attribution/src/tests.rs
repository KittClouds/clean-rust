use super::*;
use phoenix_alex::Entry;

const RYAN: u64 = 1;
const BARMAN: u64 = 2;
const KAI: u64 = 3;
const JAMIE: u64 = 4;

fn lexicon() -> Lexicon {
    let entry = |id, label: &str, aliases: &[&str], kind| Entry {
        id,
        label: label.into(),
        aliases: aliases.iter().map(|a| (*a).into()).collect(),
        kind,
    };
    Lexicon::build(&[
        entry(RYAN, "Ryan", &["Quicksave"], EntityKind::Character),
        entry(BARMAN, "Renesco", &[], EntityKind::Npc),
        entry(KAI, "Kai", &[], EntityKind::Character),
        entry(JAMIE, "Jamie", &["Zanbato"], EntityKind::Character),
        entry(8, "Ghoul", &[], EntityKind::Character),
        entry(9, "Ghoul", &[], EntityKind::Creature),
        entry(10, "New Rome", &[], EntityKind::Location),
    ])
    .unwrap()
}

fn speakers(text: &str) -> Vec<Attribution> {
    attribute(text, &lexicon())
        .into_iter()
        .map(|u| u.attribution)
        .collect()
}

#[test]
fn direct_attribution_either_order() {
    assert_eq!(speakers("Ryan said, “Hello.”"), [Attribution::Direct(RYAN)]);
    assert_eq!(speakers("“Hello,” said Ryan."), [Attribution::Direct(RYAN)]);
    assert_eq!(
        speakers("“Hello,” Ryan quickly said."),
        [Attribution::Direct(RYAN)]
    );
    // The object of a mid-clause verb is not the speaker.
    assert_eq!(
        speakers("“A license?” one of the guards asked Ryan."),
        [Attribution::Unresolved]
    );
    assert_eq!(
        speakers("“I wish,” she admitted, Ryan sensing bitterness."),
        [Attribution::Unresolved]
    );
    // An alias speaks as its entity.
    assert_eq!(
        speakers("“Hello,” Quicksave said."),
        [Attribution::Direct(RYAN)]
    );
}

#[test]
fn split_quote_binds_both_halves() {
    assert_eq!(
        speakers("“Run,” said Kai, “now.”"),
        [Attribution::Direct(KAI), Attribution::Direct(KAI)]
    );
}

#[test]
fn action_beats_bind_only_a_lone_named_subject() {
    assert_eq!(
        speakers("Ryan leaned on the counter. “Is this the Jolie Wrangler?”"),
        [Attribution::ActionBeat(RYAN)]
    );
    assert_eq!(
        speakers("“Hello, local humans!” Ryan waved at the room. “Is this it?”"),
        [Attribution::ActionBeat(RYAN), Attribution::ActionBeat(RYAN)]
    );
    // A lone beat after a quote is often the listener reacting.
    assert_eq!(
        speakers("“Nah, I beat him.” Wyvern made a strange face."),
        [Attribution::Unresolved]
    );
    // The named character is the object, not the subject.
    assert_eq!(
        speakers("“What do you want?” The barman looked at Ryan."),
        [Attribution::Unresolved]
    );
    // Two characters in the beat: the subject may be the listener's cue.
    assert_eq!(
        speakers("Ryan frowned at Kai. “Really?”"),
        [Attribution::Unresolved]
    );
}

#[test]
fn direct_outranks_beats_and_conflicts_stay_ambiguous() {
    assert_eq!(
        speakers("Kai sighed. “Fine,” Ryan said."),
        [Attribution::Direct(RYAN)]
    );
    // Each quote keeps its own tag.
    assert_eq!(
        speakers("“Yes,” Ryan said. “No,” Kai said."),
        [Attribution::Direct(RYAN), Attribution::Direct(KAI)]
    );
}

#[test]
fn pronouns_and_ambiguous_names_fall_back_to_the_narrator() {
    assert_eq!(speakers("“Sure,” he said."), [Attribution::Unresolved]);
    // A pronoun attribution means a beat subject is not proof.
    assert_eq!(
        speakers("Ryan frowned. “Sure,” she said."),
        [Attribution::Unresolved]
    );
    // Two registry entities named Ghoul: never pick one.
    assert_eq!(speakers("“Boo,” said Ghoul."), [Attribution::Unresolved]);
    // An unnamed tag speaker blocks the beat subject from taking the line.
    assert_eq!(
        speakers("Ryan sighed. “What?” the glass manipulator asked. “Why?”"),
        [Attribution::Unresolved, Attribution::Unresolved]
    );
    // Places don't speak.
    assert_eq!(
        speakers("New Rome glittered. “Wow.”"),
        [Attribution::Unresolved]
    );
}

#[test]
fn multi_paragraph_speech_carries_forward_only_when_left_open() {
    let text = "Jamie said, “First part.\n\n“Second part.”\n\n“Reply.”\n";
    assert_eq!(
        speakers(text),
        [
            Attribution::Direct(JAMIE),
            Attribution::CarryForward(JAMIE),
            Attribution::Unresolved
        ]
    );
}

#[test]
fn utterance_ranges_cover_the_quotation_marks() {
    let text = "Ryan: “Hi.” And then “Bye.”";
    let utterances = attribute(text, &lexicon());
    let quoted = utterances
        .iter()
        .map(|u| &text[u.start as usize..u.end as usize])
        .collect::<Vec<_>>();
    assert_eq!(quoted, ["“Hi.”", "“Bye.”"]);
}

#[test]
fn quotes_inherit_the_paragraph_speaker_only_across_clean_narration() {
    assert_eq!(
        speakers("Ryan leaned in. “First.” He paused for effect. “Second.”"),
        [
            Attribution::ActionBeat(RYAN),
            Attribution::CarryForward(RYAN)
        ]
    );
    // Another character is named in between: the second quote may be theirs.
    assert_eq!(
        speakers("“I like winning,” Ryan joked. Everyone laughed except Jamie. “Are you a team?”"),
        [Attribution::Direct(RYAN), Attribution::Unresolved]
    );
}

#[test]
fn a_reaction_after_a_quote_is_not_the_speakers_beat() {
    assert_eq!(
        speakers("“She calls herself the Underdiver.” Ryan never heard of that nickname."),
        [Attribution::Unresolved]
    );
    assert_eq!(
        speakers("“Oooh, business.” Ryan joined his hands. “How many?”"),
        [Attribution::ActionBeat(RYAN), Attribution::ActionBeat(RYAN)]
    );
}

#[test]
fn evidence_ranges_point_at_the_deciding_narration() {
    let text = "Ryan leaned in. “First.” He paused. “Second,” said Kai.";
    let utterances = attribute(text, &lexicon());
    let evidence = utterances
        .iter()
        .map(|u| u.evidence.map(|(s, e)| &text[s as usize..e as usize]))
        .collect::<Vec<_>>();
    assert_eq!(evidence, [Some("Ryan leaned in."), Some("said Kai.")]);
    let carried = attribute("Ryan leaned in. “First.” He paused. “Second.”", &lexicon());
    assert_eq!(carried[1].attribution, Attribution::CarryForward(RYAN));
    assert_eq!(carried[1].evidence, carried[0].evidence);
}

#[test]
fn descriptions_and_unknown_names_are_not_speakers() {
    // "the Genius" describes Vulcan; it is not the registry entity "Genius".
    let lexicon = Lexicon::build(&[
        Entry {
            id: 20,
            label: "Genius".into(),
            aliases: vec![],
            kind: EntityKind::Character,
        },
        Entry {
            id: RYAN,
            label: "Ryan".into(),
            aliases: vec![],
            kind: EntityKind::Character,
        },
    ])
    .unwrap();
    let got = |text: &str| {
        attribute(text, &lexicon)
            .into_iter()
            .map(|u| u.attribution)
            .collect::<Vec<_>>()
    };
    assert_eq!(
        got("“You must have a death wish,” the Genius said. “We're here.”"),
        [Attribution::Unresolved, Attribution::Unresolved]
    );
    assert_eq!(got("“Hi,” Genius said."), [Attribution::Direct(20)]);
    // An unregistered name tags the quote; a later beat in the paragraph is
    // not proof the next quote changed speaker.
    assert_eq!(
        got("“I read minds,” Psyshock ranted. Ryan ducked under the table. “I rewire them.”"),
        [Attribution::Unresolved, Attribution::Unresolved]
    );
    // Commas break the determiner link ("after that, Ryan said").
    assert_eq!(
        got("After that, Ryan said, “Go.”"),
        [Attribution::Direct(RYAN)]
    );
}
