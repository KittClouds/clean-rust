//! Synthetic First Breath corpus. Every source revision, relation, occurrence and vector is built
//! here from fixed inputs, so the ground truth is known.
//!
//! The numerical geometry is a construction: each topic is a random unit direction, and each
//! revision is that direction plus role-specific noise. It stands for no embedding model. No model
//! is loaded, and nothing here is evidence about real material.

use memory_ascent_bc1::{
    ChangeSet, RelationInput, RelationKind, ResourceMutation, RevisionInput, RevisionRef,
};
use memory_ascent_vector::{Metric, Normalization, NumericalSpace, OccurrenceInput, Role};
use sha2::{Digest, Sha256};

pub const TOPICS: usize = 12;
pub const ROLES: [&str; 5] = ["a", "b", "c", "e", "x"];
pub const DIMENSION: u32 = 32;
pub const FORMAT_ID: &str = "text/utf-8";
pub const SCHEMA_ID: &str = "memory-ascent.first-breath.evidence.v1";
pub const WORDS: [&str; TOPICS] = [
    "amberglass",
    "brackenfall",
    "cindermoor",
    "dunevale",
    "embercrest",
    "fathomreach",
    "glimmerwell",
    "harrowgate",
    "ironveil",
    "juniperkeep",
    "kelpstrand",
    "lanternmere",
];

/// One position in a generation: a source revision whose first line is the occurrence.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Entry {
    pub topic: usize,
    pub role: &'static str,
    pub revision: u32,
}

pub fn resource(topic: usize, role: &str) -> String {
    format!("t{topic:02}-{role}")
}

pub fn reference(topic: usize, role: &str, revision: u32) -> RevisionRef {
    let resource = resource(topic, role);
    RevisionRef::new(resource.clone(), format!("{resource}-r{revision}"))
}

pub fn text(topic: usize, role: &str, revision: u32) -> String {
    let t = topic;
    let word = WORDS[topic];
    match (role, revision) {
        ("a", 1) => format!("Evidence: The {word} protocol governs lot {t:02} intake.\nAdministrative note for lot {t:02}.\n"),
        ("b", 1) => format!("Evidence: Retention window for lot {t:02} is ninety days.\nRetention annex for lot {t:02}.\n"),
        ("b", 2) => format!(
            "Evidence: Retention window for lot {t:02} is one hundred twenty days after supersession.\nRetention annex for lot {t:02}, revision two.\n"
        ),
        ("c", 1) => format!("Evidence: Audit sign-off for lot {t:02} was recorded by the review board.\nReview minutes for lot {t:02}.\n"),
        ("e", 1) => format!("Evidence: The {word}relay label names lot {t:02} under an alternate surface form.\nAlias record for lot {t:02}.\n"),
        ("x", 1) => format!("Evidence: Decoy record for lot {t:02} asserts the opposite intake rule.\nDecoy minutes for lot {t:02}.\n"),
        _ => panic!("the corpus defines no text for role {role} at revision {revision}"),
    }
}

fn relation(id: String, kind: RelationKind, from: RevisionRef, to: RevisionRef) -> RelationInput {
    RelationInput {
        relation_id: id,
        kind,
        from,
        to,
    }
}

/// The base corpus: every revision once, with `a depends_on b`, `b depends_on c` and
/// `a contradicts x` for every topic.
pub fn base_changeset() -> ChangeSet {
    let mut resources = Vec::new();
    let mut relations = Vec::new();
    for topic in 0..TOPICS {
        for role in ROLES {
            let reference = reference(topic, role, 1);
            resources.push(ResourceMutation {
                resource_id: reference.resource_id.clone(),
                expected_current: None,
                revision: RevisionInput {
                    revision_id: reference.revision_id.clone(),
                    format_id: FORMAT_ID.into(),
                    schema_id: SCHEMA_ID.into(),
                    payload: text(topic, role, 1).into_bytes(),
                },
            });
        }
        relations.push(relation(
            format!("rel:t{topic:02}:a-depends-b"),
            RelationKind::DependsOn,
            reference(topic, "a", 1),
            reference(topic, "b", 1),
        ));
        relations.push(relation(
            format!("rel:t{topic:02}:b-depends-c"),
            RelationKind::DependsOn,
            reference(topic, "b", 1),
            reference(topic, "c", 1),
        ));
        relations.push(relation(
            format!("rel:t{topic:02}:a-contradicts-x"),
            RelationKind::Contradicts,
            reference(topic, "a", 1),
            reference(topic, "x", 1),
        ));
    }
    ChangeSet {
        commit_id: "first-breath-base-v01".into(),
        idempotency_key: "first-breath-base-v01:corpus".into(),
        resources,
        relations,
    }
}

/// Supersedes `b` of one topic with a second revision. The old `depends_on` edge from `a` still
/// names the first revision, so consumers must re-check it.
pub fn supersession_changeset(topic: usize) -> ChangeSet {
    let previous = reference(topic, "b", 1);
    let next = reference(topic, "b", 2);
    ChangeSet {
        commit_id: format!("first-breath-supersede-t{topic:02}-b-v01"),
        idempotency_key: format!("first-breath-supersede-t{topic:02}-b-v01:commit"),
        resources: vec![ResourceMutation {
            resource_id: previous.resource_id.clone(),
            expected_current: Some(previous.clone()),
            revision: RevisionInput {
                revision_id: next.revision_id.clone(),
                format_id: FORMAT_ID.into(),
                schema_id: SCHEMA_ID.into(),
                payload: text(topic, "b", 2).into_bytes(),
            },
        }],
        relations: vec![relation(
            format!("rel:t{topic:02}:b-r2-supersedes-b-r1"),
            RelationKind::Supersedes,
            next,
            previous,
        )],
    }
}

/// Every revision of the base corpus, in corpus order.
pub fn base_references() -> Vec<RevisionRef> {
    (0..TOPICS)
        .flat_map(|topic| ROLES.iter().map(move |role| reference(topic, role, 1)))
        .collect()
}

/// Corpus order, which is also generation ordinal order.
pub fn base_entries() -> Vec<Entry> {
    (0..TOPICS)
        .flat_map(|topic| {
            ROLES.iter().map(move |role| Entry {
                topic,
                role,
                revision: 1,
            })
        })
        .collect()
}

/// The base order with the `b` revision of `topic` replaced by its second revision.
pub fn superseded_entries(topic: usize) -> Vec<Entry> {
    base_entries()
        .into_iter()
        .map(|entry| {
            if entry.topic == topic && entry.role == "b" {
                Entry {
                    topic,
                    role: "b",
                    revision: 2,
                }
            } else {
                entry
            }
        })
        .collect()
}

/// Ordinal of one entry in a generation's order.
pub fn ordinal_of(entries: &[Entry], topic: usize, role: &str) -> Option<u32> {
    entries
        .iter()
        .position(|entry| entry.topic == topic && entry.role == role)
        .map(|index| index as u32)
}

/// One occurrence per entry: its first line, which is a stored `[0, newline)` interval.
pub fn occurrences(entries: &[Entry]) -> Vec<OccurrenceInput> {
    entries
        .iter()
        .map(|entry| {
            let reference = reference(entry.topic, entry.role, entry.revision);
            let first_line_end = text(entry.topic, entry.role, entry.revision)
                .find('\n')
                .expect("every corpus text has a first line")
                as u64;
            OccurrenceInput {
                occurrence_id: format!("occ:{}:first-line", reference.revision_id),
                kind: "evidence-line".into(),
                source: reference,
                start: 0,
                end: first_line_end,
            }
        })
        .collect()
}

/// Row-major vectors in entry order.
pub fn embeddings(entries: &[Entry]) -> Vec<f32> {
    entries
        .iter()
        .flat_map(|entry| embedding(entry.topic, entry.role, entry.revision))
        .collect()
}

/// The synthetic vector of one revision: topic direction plus role noise, normalized.
pub fn embedding(topic: usize, role: &str, revision: u32) -> Vec<f32> {
    let base = unit_from(&format!("topic:{topic}"));
    let noise = unit_from(&format!("role:{topic}:{role}:{revision}"));
    let mixed: Vec<f64> = base.iter().zip(&noise).map(|(b, n)| b + 0.35 * n).collect();
    let norm = mixed.iter().map(|value| value * value).sum::<f64>().sqrt();
    mixed
        .into_iter()
        .map(|value| (value / norm) as f32)
        .collect()
}

fn unit_from(label: &str) -> Vec<f64> {
    let digest = blake3::hash(label.as_bytes());
    let mut seed: [u8; 8] = [0; 8];
    seed.copy_from_slice(&digest.as_bytes()[..8]);
    let mut state = u64::from_le_bytes(seed);
    let mut out = Vec::with_capacity(DIMENSION as usize);
    for _ in 0..DIMENSION {
        state = splitmix(state);
        let unit = (state >> 11) as f64 / (1_u64 << 53) as f64;
        out.push(unit * 2.0 - 1.0);
    }
    let norm = out.iter().map(|value| value * value).sum::<f64>().sqrt();
    out.into_iter().map(|value| value / norm).collect()
}

fn splitmix(state: u64) -> u64 {
    let mut z = state.wrapping_add(0x9E37_79B9_7F4A_7C15);
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^ (z >> 31)
}

pub fn space() -> NumericalSpace {
    NumericalSpace {
        producer_id: "first-breath-synthetic-geometry-v01".into(),
        configuration_sha256: hex(&Sha256::digest(
            b"first-breath-synthetic-geometry-configuration-v01",
        )),
        dimension: DIMENSION,
        metric: Metric::InnerProductF32,
        normalization: Normalization::UnitL2,
        role: Role::Symmetric,
    }
}

/// SHA-256 over every base revision payload in corpus order, for the receipt.
pub fn corpus_digest() -> String {
    let mut hasher = Sha256::new();
    for entry in base_entries() {
        hasher.update(text(entry.topic, entry.role, 1).as_bytes());
    }
    hex(&hasher.finalize())
}

pub fn hex(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        out.push_str(&format!("{byte:02x}"));
    }
    out
}
