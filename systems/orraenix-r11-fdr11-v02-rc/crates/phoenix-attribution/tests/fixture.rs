//! Frozen, hand-labelled attribution fixture (200 stratified quotes).
//! False bindings — a voice given to the wrong speaker — must not increase.
//! Run with `--nocapture` to see the full report.
use phoenix_alex::{Entry, Lexicon};
use phoenix_attribution::{attribute, Attribution};
use phoenix_scene_contract::EntityKind;
use std::collections::BTreeMap;

/// Frozen at ATTRIBUTION_VERSION 1. Lower it when attribution improves;
/// never raise it to make a change pass.
const MAX_FALSE_BINDINGS: usize = 1;

fn kind(code: u64) -> EntityKind {
    EntityKind::TOOLBAR
        .into_iter()
        .find(|k| *k as u64 == code)
        .expect("fixture kind")
}

#[derive(Default)]
struct Tally {
    total: usize,
    bound: usize,
    correct: usize,
    false_bindings: usize,
}

impl Tally {
    fn add(&mut self, bound: bool, correct: bool) {
        self.total += 1;
        self.bound += usize::from(bound);
        self.correct += usize::from(bound && correct);
        self.false_bindings += usize::from(bound && !correct);
    }
    fn line(&self) -> String {
        let pct = |n: usize, d: usize| {
            if d == 0 {
                0.0
            } else {
                100.0 * n as f64 / d as f64
            }
        };
        format!(
            "{:3} quotes | bound {:3} ({:5.1}%) | precision {:5.1}% | false bindings {:2} ({:4.1}%) | narrator {:5.1}%",
            self.total,
            self.bound,
            pct(self.bound, self.total),
            pct(self.correct, self.bound),
            self.false_bindings,
            pct(self.false_bindings, self.total),
            pct(self.total - self.bound, self.total),
        )
    }
}

#[test]
fn frozen_attribution_fixture() {
    let fixture: serde_json::Value =
        serde_json::from_str(include_str!("fixtures/attribution-v1.json")).expect("fixture");
    let entries = fixture["registry"]
        .as_array()
        .expect("registry")
        .iter()
        .map(|e| Entry {
            id: e["id"].as_str().expect("id").parse().expect("id"),
            label: e["label"].as_str().expect("label").into(),
            aliases: e["aliases"]
                .as_array()
                .expect("aliases")
                .iter()
                .map(|a| a.as_str().expect("alias").into())
                .collect(),
            kind: kind(e["kind"].as_u64().expect("kind")),
        })
        .collect::<Vec<_>>();
    let labels = entries
        .iter()
        .map(|e| (e.id, e.label.clone()))
        .collect::<BTreeMap<_, _>>();
    let lexicon = Lexicon::build(&entries).expect("lexicon");

    let mut all = Tally::default();
    let mut by_class = BTreeMap::<&str, Tally>::new();
    let mut by_stratum = BTreeMap::<String, Tally>::new();
    let mut failures = Vec::new();
    for item in fixture["items"].as_array().expect("items") {
        let context = item["context"].as_str().expect("context");
        let range = item["quote"].as_array().expect("quote");
        let (start, end) = (
            range[0].as_u64().unwrap() as u32,
            range[1].as_u64().unwrap() as u32,
        );
        let gold = item["gold"].as_str().expect("gold");
        let utterance = attribute(context, &lexicon)
            .into_iter()
            .find(|u| u.start == start && u.end == end)
            .unwrap_or_else(|| panic!("{}: quote not detected", item["id"]));
        let class = match utterance.attribution {
            Attribution::Direct(_) => "direct",
            Attribution::ActionBeat(_) => "action_beat",
            Attribution::CarryForward(_) => "carry_forward",
            Attribution::Ambiguous(_) => "ambiguous",
            Attribution::Unresolved => "unresolved",
        };
        let speaker = utterance
            .attribution
            .speaker()
            .map(|id| labels[&id].as_str());
        let correct = speaker == Some(gold);
        all.add(speaker.is_some(), correct);
        by_class
            .entry(class)
            .or_default()
            .add(speaker.is_some(), correct);
        by_stratum
            .entry(item["stratum"].as_str().expect("stratum").to_owned())
            .or_default()
            .add(speaker.is_some(), correct);
        if speaker.is_some() && !correct {
            failures.push(format!(
                "{} [{}] bound {:?}, gold {gold}: {}",
                item["id"],
                class,
                speaker.unwrap_or_default(),
                &context[start as usize..end as usize]
            ));
        }
    }
    println!("ALL        {}", all.line());
    for (class, tally) in &by_class {
        println!("class {class:14} {}", tally.line());
    }
    for (stratum, tally) in &by_stratum {
        println!("stratum {stratum:18} {}", tally.line());
    }
    for failure in &failures {
        println!("FALSE BINDING {failure}");
    }
    assert!(
        all.false_bindings <= MAX_FALSE_BINDINGS,
        "false bindings rose to {} (frozen at {MAX_FALSE_BINDINGS})",
        all.false_bindings
    );
}
