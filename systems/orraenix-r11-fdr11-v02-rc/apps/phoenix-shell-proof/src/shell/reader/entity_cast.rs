//! Projects optional registry cast into an ordinary revision-bound Reader cast.
use super::{voices::VoiceSpec, Config};
use phoenix_reader_session::{
    ByteRange, CastMember, CastProfile, NarrationPlan, SpeakerAssignment, VoiceChoice,
};
use phoenix_workspace::EntityVoice;
use std::path::Path;

pub(crate) struct LinkedDialogue {
    pub(crate) range: ByteRange,
    pub(crate) entity: u64,
    pub(crate) voice: EntityVoice,
    pub(crate) character_name: Option<String>,
}

pub(crate) fn choice(voice: EntityVoice) -> VoiceChoice {
    VoiceChoice {
        id: voice.id,
        revision: voice.revision,
        fingerprint: voice.fingerprint,
    }
}

pub(crate) fn voice(choice: VoiceChoice) -> EntityVoice {
    EntityVoice {
        id: choice.id,
        revision: choice.revision,
        fingerprint: choice.fingerprint,
    }
}

pub(crate) fn catalog(path: &Path) -> anyhow::Result<Vec<(String, EntityVoice)>> {
    let mut config = Config::read(path)?;
    config.load_voices()?;
    config
        .voices
        .iter()
        .map(|spec| {
            Ok((
                spec.profile.name.clone(),
                voice(VoiceChoice::of(&spec.profile)?),
            ))
        })
        .collect()
}

pub(crate) fn overlay(
    plan: &NarrationPlan,
    source: &str,
    config: &Config,
    selected: Option<VoiceChoice>,
    lines: &[LinkedDialogue],
) -> anyhow::Result<Option<CastProfile>> {
    if lines.is_empty() {
        return Ok(None);
    }
    let fallback = config.cast.as_ref();
    let specs = &config.voices;
    let narrator = selected
        .or_else(|| fallback.map(|cast| cast.narrator))
        .unwrap_or(VoiceChoice::of(&specs[0].profile)?);
    let mut cast = fallback.cloned().unwrap_or(CastProfile {
        revision: 1,
        document: plan.spec().document,
        narrator,
        members: Vec::new(),
        assignments: Vec::new(),
    });
    cast.validate(source, plan)?;

    // Keep one GPU engine in the book, including explicit voices. Supertonic
    // can join either engine and is already isolated by the provider layer.
    let mut gpu = specs
        .iter()
        .filter(|spec| uses_voice(spec, narrator, fallback))
        .find(|spec| spec.supertonic_style.is_none())
        .map(|spec| spec.qwen);
    let voices: Vec<_> = specs
        .iter()
        .map(|spec| VoiceChoice::of(&spec.profile))
        .collect::<Result<_, _>>()?;
    let mut assignments = Vec::new();
    let mut first = 0;
    for segment in &plan.spec().segments {
        let range = segment.source;
        while lines
            .get(first)
            .is_some_and(|line| line.range.end <= range.start)
        {
            first += 1;
        }
        if overlaps(&cast.assignments, range) {
            continue;
        }
        let Some(line) = eligible(&lines[first..], range, source) else {
            continue;
        };
        let character_name = line.character_name.clone();
        let voice = choice(line.voice);
        let Some(spec) = voices
            .iter()
            .position(|candidate| *candidate == voice)
            .map(|id| &specs[id])
        else {
            continue;
        };
        if spec.supertonic_style.is_some() && config.supertonic.is_none() {
            continue;
        }
        if spec.supertonic_style.is_none() {
            if gpu.is_some_and(|qwen| qwen != spec.qwen) || (spec.qwen && config.qwen.is_none()) {
                continue;
            }
            gpu = Some(spec.qwen);
        }
        let character = entity_key(line.entity);
        if !cast
            .members
            .iter()
            .any(|member| member.character == character)
        {
            if cast.members.len() == 256 {
                continue;
            }
            cast.members.push(CastMember {
                character,
                name: character_name
                    .as_deref()
                    .filter(|n| !n.trim().is_empty())
                    .map_or_else(|| spec.profile.name.clone(), |n| format!("{n} ({})", spec.profile.name)),
                voice,
                delivery: String::new(),
            });
        }
        assignments.push(SpeakerAssignment {
            source: range,
            character,
        });
    }
    if assignments.is_empty() {
        return Ok(None);
    }
    cast.assignments.extend(assignments);
    cast.assignments
        .sort_unstable_by_key(|row| row.source.start);
    cast.validate(source, plan)?;
    Ok(Some(cast))
}

fn overlaps(assignments: &[SpeakerAssignment], range: ByteRange) -> bool {
    let at = assignments.partition_point(|row| row.source.end <= range.start);
    assignments
        .get(at)
        .is_some_and(|row| row.source.overlaps(range))
}

fn entity_key(entity: u64) -> [u8; 32] {
    blake3::derive_key("phoenix.reader.entity-character/v1", &entity.to_le_bytes())
}

fn uses_voice(spec: &VoiceSpec, narrator: VoiceChoice, cast: Option<&CastProfile>) -> bool {
    VoiceChoice::of(&spec.profile).ok().is_some_and(|choice| {
        choice == narrator
            || cast.is_some_and(|cast| cast.members.iter().any(|row| row.voice == choice))
    })
}

fn eligible<'a>(
    lines: &'a [LinkedDialogue],
    segment: ByteRange,
    source: &str,
) -> Option<&'a LinkedDialogue> {
    let mut overlaps = lines
        .iter()
        .take_while(|line| line.range.start < segment.end)
        .filter(|line| line.range.overlaps(segment));
    let line = overlaps.next()?;
    if overlaps.next().is_some() {
        return None;
    }
    // A quote can omit the surrounding quotation marks and Markdown wrapping.
    let padded = |start, end| {
        start >= end
            || source.get(start as usize..end as usize).is_some_and(|s| {
                s.chars()
                    .all(|c| c.is_whitespace() || "\"'“”‘’*_~`".contains(c))
            })
    };
    (padded(segment.start, line.range.start) && padded(line.range.end, segment.end)).then_some(line)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_unambiguous_speech_is_cast() {
        let source = "\"Go!\" Mara called.";
        let line = || LinkedDialogue {
            range: ByteRange { start: 1, end: 4 },
            entity: 42,
            voice: EntityVoice {
                id: [1; 32],
                revision: 1,
                fingerprint: [2; 32],
            },
            character_name: Some("Mara".into()),
        };
        assert!(eligible(&[line()], ByteRange { start: 0, end: 5 }, source).is_some());
        assert!(eligible(
            &[line()],
            ByteRange {
                start: 0,
                end: source.len() as u32
            },
            source
        )
        .is_none());
        assert!(eligible(&[line(), line()], ByteRange { start: 0, end: 5 }, source).is_none());
    }
}
