use anyhow::{ensure, Result};
use hashbrown::HashMap;
use serde::{Deserialize, Serialize};

pub const ROLE_NAMES: [&str; 6] = ["action", "prior", "later", "time", "reason", "negative"];
const ACTION: u8 = 1 << 0;
const PRIOR: u8 = 1 << 1;
const LATER: u8 = 1 << 2;
const TIME: u8 = 1 << 3;
const REASON: u8 = 1 << 4;
const NEGATIVE: u8 = 1 << 5;

// Conservative English lexical probe. Unicode word boundaries, ASCII case
// normalization, no stemming or claim of entity linking or factual authority.
fn words(text: &str) -> impl Iterator<Item = &str> {
    text.split(|c: char| !(c.is_alphanumeric() || c == '_'))
        .filter(|w| !w.is_empty())
}

fn lower<'a>(word: &'a str, scratch: &'a mut [u8; 128]) -> Option<&'a [u8]> {
    let bytes = word.as_bytes();
    if !bytes.iter().any(u8::is_ascii_uppercase) {
        return Some(bytes);
    }
    let output = scratch.get_mut(..bytes.len())?;
    for (out, byte) in output.iter_mut().zip(bytes) {
        *out = byte.to_ascii_lowercase();
    }
    Some(output)
}

fn asked(word: &[u8]) -> u8 {
    match word {
        b"decide" | b"decided" | b"decision" | b"decisions" | b"choose" | b"chose" | b"chosen"
        | b"adopt" | b"adopted" | b"approve" | b"approved" | b"require" | b"required" | b"rule"
        | b"policy" | b"requirement" => ACTION,
        b"previous" | b"previously" | b"prior" | b"original" | b"originally" | b"earlier"
        | b"before" | b"initial" => PRIOR,
        b"later" | b"after" | b"current" | b"replace" | b"replaced" | b"replacement"
        | b"changed" | b"change" | b"transition" | b"supersede" | b"superseded" => ACTION | LATER,
        b"when" | b"date" | b"effective" | b"timeline" => TIME,
        b"why" | b"reason" | b"rationale" | b"motivation" => REASON,
        b"not" | b"reject" | b"rejected" | b"exclude" | b"excluded" | b"disable" | b"disabled"
        | b"prohibit" | b"prohibited" | b"blocked" | b"failed" => NEGATIVE,
        _ => 0,
    }
}

fn cue(word: &[u8]) -> u8 {
    match word {
        b"decided" | b"decision" | b"adopted" | b"approved" | b"chose" | b"chosen"
        | b"requires" | b"required" | b"must" | b"settled" | b"enabled" | b"implemented"
        | b"accepted" | b"retained" | b"remains" => ACTION,
        b"initial" | b"initially" | b"earlier" | b"previous" | b"previously" | b"prior"
        | b"original" | b"originally" | b"before" => PRIOR,
        b"current" | b"later" | b"after" | b"subsequent" | b"superseded" | b"replaced"
        | b"replacement" | b"changed" | b"transitioned" => LATER,
        b"effective" | b"dated" | b"january" | b"february" | b"march" | b"april" | b"june"
        | b"july" | b"august" | b"september" | b"october" | b"november" | b"december" => TIME,
        b"because" | b"reason" | b"rationale" | b"therefore" | b"prevent" => REASON,
        b"not" | b"never" | b"without" | b"rejected" | b"blocked" | b"failed" | b"disabled"
        | b"excluded" | b"prohibited" => NEGATIVE,
        [b'1', b'9', x, y] | [b'2', b'0', x, y] if x.is_ascii_digit() && y.is_ascii_digit() => TIME,
        _ => 0,
    }
}

fn stop(word: &[u8]) -> bool {
    matches!(
        word,
        b"a" | b"an"
            | b"and"
            | b"are"
            | b"as"
            | b"at"
            | b"be"
            | b"by"
            | b"can"
            | b"could"
            | b"did"
            | b"do"
            | b"does"
            | b"for"
            | b"from"
            | b"had"
            | b"has"
            | b"have"
            | b"how"
            | b"in"
            | b"is"
            | b"it"
            | b"its"
            | b"of"
            | b"on"
            | b"or"
            | b"should"
            | b"that"
            | b"the"
            | b"their"
            | b"them"
            | b"then"
            | b"these"
            | b"they"
            | b"this"
            | b"those"
            | b"to"
            | b"was"
            | b"we"
            | b"were"
            | b"what"
            | b"which"
            | b"who"
            | b"with"
            | b"would"
            | b"you"
    )
}

pub struct QuerySignal {
    anchors: HashMap<Box<[u8]>, u128>,
    requested: u8,
}

impl QuerySignal {
    pub fn new(text: &str, shape: &str, explicit_time: bool) -> Result<Self> {
        let mut requested = match shape {
            "transition" => PRIOR | LATER,
            "conflict" => ACTION | NEGATIVE,
            _ => 0,
        };
        if explicit_time {
            requested |= TIME;
        }
        let mut anchors = HashMap::new();
        let mut scratch = [0; 128];
        for word in words(text) {
            let Some(word) = lower(word, &mut scratch) else {
                continue;
            };
            let role = asked(word);
            requested |= role;
            if role != 0 || stop(word) || word.len() < 2 || anchors.contains_key(word) {
                continue;
            }
            ensure!(anchors.len() < 128, "query exceeds diagnostic anchor mask");
            anchors.insert(Box::<[u8]>::from(word), 1u128 << anchors.len());
        }
        Ok(Self { anchors, requested })
    }

    pub fn requested(&self) -> u8 {
        self.requested
    }

    pub fn extract(&self, text: &str) -> Evidence {
        let mut evidence = Evidence::default();
        let mut scratch = [0; 128];
        for frame in text.split(['.', '!', '?', ';', '\r', '\n']) {
            let (mut anchors, mut cues) = (0, 0);
            for word in words(frame) {
                let Some(word) = lower(word, &mut scratch) else {
                    continue;
                };
                anchors |= self.anchors.get(word).copied().unwrap_or(0);
                cues |= cue(word);
            }
            evidence.anchors |= anchors;
            if anchors == 0 {
                continue;
            }
            let mut requested_cues = cues & self.requested;
            while requested_cues != 0 {
                let bit = requested_cues.trailing_zeros();
                evidence.roles[bit as usize] |= anchors;
                requested_cues &= requested_cues - 1;
            }
        }
        evidence
    }
}

#[derive(Clone, Copy, Default)]
pub struct Evidence {
    pub anchors: u128,
    pub roles: [u128; 6],
}

impl Evidence {
    pub fn union(self, other: Self) -> Self {
        Self {
            anchors: self.anchors | other.anchors,
            roles: std::array::from_fn(|i| self.roles[i] | other.roles[i]),
        }
    }

    pub fn delta(self, baseline: Self) -> Delta {
        Delta {
            anchors_lost: (baseline.anchors & !self.anchors).count_ones(),
            roles_added: std::array::from_fn(|i| (self.roles[i] & !baseline.roles[i]).count_ones()),
            roles_lost: std::array::from_fn(|i| (baseline.roles[i] & !self.roles[i]).count_ones()),
        }
    }
}

#[derive(Debug, PartialEq, Eq, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Delta {
    pub anchors_lost: u32,
    pub roles_added: [u32; 6],
    pub roles_lost: [u32; 6],
}

impl Delta {
    pub fn gain(&self) -> u32 {
        self.roles_added.iter().sum()
    }

    pub fn accepts(&self) -> bool {
        self.anchors_lost == 0 && self.roles_lost == [0; 6] && self.gain() > 0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn recognizes_requested_anchored_transition_and_reason_not_unrelated_ones() -> Result<()> {
        let query = QuerySignal::new("Why and when did the compiler change?", "transition", false)?;
        let baseline = query.extract("The compiler changed. Because other sources failed.");
        let complement =
            query.extract("Previously the COMPILER retained the policy because memory was scarce.");
        let next = baseline.union(complement);
        assert_eq!(next.delta(baseline).roles_added, [1, 1, 0, 0, 1, 0]);
        assert_eq!(next.union(complement).delta(next).gain(), 0);
        assert_eq!(query.extract("The compiler was disabled.").roles[5], 0);
        Ok(())
    }

    #[test]
    fn refusing_to_trade_an_existing_role_is_not_just_net_gain() -> Result<()> {
        let query = QuerySignal::new("When and why did the compiler change?", "transition", false)?;
        let base = query.extract("Previously the compiler operated.");
        let next = query.extract("After 2024 the compiler changed because of memory.");
        let delta = next.delta(base);
        assert!(delta.gain() > 0);
        assert!(!delta.accepts());
        Ok(())
    }
}
