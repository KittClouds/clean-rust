//! Speaker evidence: a quote span bound to the entity that speaks it.
//!
//! A speaker binding is stored as an `EvidenceRecord` with role `Speaker`, so
//! every consumer that follows evidence (source scope, Reader Glow, the scene
//! compiler) sees the speaker without special cases. Its provenance rides in
//! fields a speaker row does not otherwise use; only this module reads or
//! writes that layout:
//!
//! - `start..end`: the quote, including its quotation marks
//! - `mention_id`: the cue — the narration that decided it — as
//!   `start << 32 | end` (0 when the source has no cue)
//! - `flags`: bits 8..12 the class, bits 12..16 the source
//! - `reserved`: the attribution rules version
//!
//! Evidence is never rewritten or deleted to change who speaks. A correction
//! is new evidence from a higher source; `effective_speakers` decides.

use crate::{EvidenceRecord, EvidenceRole};

/// Where a speaker binding came from. Sources are separate authorities:
/// resolution ranks `User` over `Attribution`, and never lets `Learned`
/// share a tier with either (it is ignored until it has its own policy).
#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd)]
#[repr(u16)]
pub enum SpeakerSource {
    /// phoenix-attribution: deterministic rules over Alex identities.
    Attribution = 1,
    /// An explicit user assignment.
    User = 2,
    /// Reserved for a learned resolver.
    Learned = 3,
}

/// How an attribution-sourced binding was decided, strongest first.
#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd)]
#[repr(u16)]
pub enum SpeakerClass {
    Direct = 1,
    ActionBeat = 2,
    CarryForward = 3,
    /// The class of a user assignment.
    Assigned = 4,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct SpeakerEvidence {
    pub id: u64,
    pub entity_id: u64,
    pub chunk_id: u64,
    pub quote: (u32, u32),
    pub cue: Option<(u32, u32)>,
    pub source: SpeakerSource,
    pub class: SpeakerClass,
    pub attribution_version: u32,
    /// Base evidence flags (e.g. graph authority) kept alongside the layout.
    pub base_flags: u8,
}

const CLASS_SHIFT: u16 = 8;
const SOURCE_SHIFT: u16 = 12;

impl SpeakerEvidence {
    pub fn to_record(&self) -> EvidenceRecord {
        EvidenceRecord {
            id: self.id,
            entity_id: self.entity_id,
            mention_id: self
                .cue
                .map_or(0, |(s, e)| (u64::from(s) << 32) | u64::from(e)),
            chunk_id: self.chunk_id,
            start: self.quote.0,
            end: self.quote.1,
            role: EvidenceRole::Speaker as u16,
            flags: u16::from(self.base_flags)
                | ((self.class as u16) << CLASS_SHIFT)
                | ((self.source as u16) << SOURCE_SHIFT),
            reserved: self.attribution_version,
        }
    }

    /// `None` for evidence that is not a well-formed speaker binding.
    pub fn from_record(record: &EvidenceRecord) -> Option<Self> {
        if record.role != EvidenceRole::Speaker as u16 || record.start >= record.end {
            return None;
        }
        let class = match (record.flags >> CLASS_SHIFT) & 0xF {
            1 => SpeakerClass::Direct,
            2 => SpeakerClass::ActionBeat,
            3 => SpeakerClass::CarryForward,
            4 => SpeakerClass::Assigned,
            _ => return None,
        };
        let source = match (record.flags >> SOURCE_SHIFT) & 0xF {
            1 => SpeakerSource::Attribution,
            2 => SpeakerSource::User,
            3 => SpeakerSource::Learned,
            _ => return None,
        };
        let cue = (record.mention_id != 0).then(|| {
            (
                (record.mention_id >> 32) as u32,
                (record.mention_id & 0xFFFF_FFFF) as u32,
            )
        });
        Some(Self {
            id: record.id,
            entity_id: record.entity_id,
            chunk_id: record.chunk_id,
            quote: (record.start, record.end),
            cue,
            source,
            class,
            attribution_version: record.reserved,
            base_flags: (record.flags & 0xFF) as u8,
        })
    }

    /// Resolution rank, lower wins. Frozen: USER > DIRECT > ACTION_BEAT >
    /// CARRY_FORWARD. Learned evidence has no rank until it has a policy.
    pub fn rank(&self) -> Option<u8> {
        match (self.source, self.class) {
            (SpeakerSource::User, _) => Some(0),
            (SpeakerSource::Attribution, SpeakerClass::Direct) => Some(1),
            (SpeakerSource::Attribution, SpeakerClass::ActionBeat) => Some(2),
            (SpeakerSource::Attribution, SpeakerClass::CarryForward) => Some(3),
            (SpeakerSource::Attribution, SpeakerClass::Assigned) | (SpeakerSource::Learned, _) => {
                None
            }
        }
    }
}

/// The speaker consumers should use for one quote, and the evidence that won.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct EffectiveSpeaker {
    pub quote: (u32, u32),
    pub entity_id: u64,
    pub evidence_id: u64,
}

/// One effective speaker per quote span, ordered by quote start. The best
/// ranked evidence wins; a tie between different speakers at the best rank
/// leaves the quote unresolved (the narrator reads it).
pub fn effective_speakers(evidence: &[EvidenceRecord]) -> Vec<EffectiveSpeaker> {
    let mut rows = evidence
        .iter()
        .filter_map(SpeakerEvidence::from_record)
        .filter_map(|e| e.rank().map(|rank| (e.quote, rank, e)))
        .collect::<Vec<_>>();
    rows.sort_unstable_by_key(|(quote, rank, e)| (*quote, *rank, e.entity_id, e.id));
    let mut out = Vec::new();
    for group in rows.chunk_by(|a, b| a.0 == b.0) {
        let best = group[0].1;
        let winners = group.iter().take_while(|(_, rank, _)| *rank == best);
        let mut entities = winners.clone().map(|(_, _, e)| e.entity_id);
        let first = entities.next();
        if let Some(entity_id) = first.filter(|id| entities.all(|other| other == *id)) {
            out.push(EffectiveSpeaker {
                quote: group[0].0,
                entity_id,
                evidence_id: group[0].2.id,
            });
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn evidence(
        id: u64,
        entity: u64,
        quote: (u32, u32),
        source: SpeakerSource,
        class: SpeakerClass,
    ) -> EvidenceRecord {
        SpeakerEvidence {
            id,
            entity_id: entity,
            chunk_id: 9,
            quote,
            cue: Some((quote.1 + 1, quote.1 + 10)),
            source,
            class,
            attribution_version: 1,
            base_flags: 1,
        }
        .to_record()
    }

    #[test]
    fn layout_round_trips() {
        let record = evidence(
            7,
            42,
            (100, 140),
            SpeakerSource::Attribution,
            SpeakerClass::ActionBeat,
        );
        let back = SpeakerEvidence::from_record(&record).unwrap();
        assert_eq!(back.quote, (100, 140));
        assert_eq!(back.cue, Some((141, 150)));
        assert_eq!(back.class, SpeakerClass::ActionBeat);
        assert_eq!(back.source, SpeakerSource::Attribution);
        assert_eq!(back.attribution_version, 1);
        assert_eq!(back.base_flags, 1);
        let mut other = record;
        other.role = EvidenceRole::Subject as u16;
        assert!(SpeakerEvidence::from_record(&other).is_none());
    }

    #[test]
    fn a_user_correction_outranks_without_erasing_history() {
        use SpeakerClass::*;
        use SpeakerSource::*;
        let rows = [
            evidence(1, 10, (0, 5), Attribution, Direct),
            evidence(2, 20, (0, 5), User, Assigned),
            evidence(3, 10, (8, 12), Attribution, CarryForward),
            evidence(4, 30, (8, 12), Attribution, ActionBeat),
            evidence(5, 40, (20, 30), Learned, Direct),
            evidence(6, 10, (40, 50), Attribution, Direct),
            evidence(7, 20, (40, 50), Attribution, Direct),
        ];
        let effective = effective_speakers(&rows);
        assert_eq!(
            effective
                .iter()
                .map(|e| (e.quote, e.entity_id, e.evidence_id))
                .collect::<Vec<_>>(),
            [((0, 5), 20, 2), ((8, 12), 30, 4)]
        );
        // The original attribution is still there to explain the history.
        assert!(rows.iter().any(|r| r.id == 1));
    }
}
