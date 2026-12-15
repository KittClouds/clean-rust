use orraea_foundation::*;
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::{fs, path::PathBuf};
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Row {
    id: String,
    rev: String,
    title: String,
    sha: String,
    uri: String,
    #[serde(default)]
    previous: Option<String>,
    #[serde(default)]
    withdrawn: bool,
}
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let mut args = std::env::args_os().skip(1);
    let mut db = Database::open(PathBuf::from(args.next().unwrap()))?;
    let root = PathBuf::from(args.next().unwrap());
    let manifest = fs::read(root.join("rows.json"))?;
    let stamp = format!("hall-v1-{:x}", Sha256::digest(&manifest));
    let actor = RequestActor {
        domain_id: "foxglove".into(),
        principal_id: "orraenix-local-owner".into(),
    };
    let rows: Vec<Row> = serde_json::from_slice(&manifest)?;
    let mut records = Vec::new();
    for row in &rows {
        assert!(
            row.id.starts_with("hall-")
                && row
                    .id
                    .bytes()
                    .all(|c| c.is_ascii_alphanumeric() || b"-.".contains(&c))
        );
        let payload = fs::read(root.join("payload").join(&row.id))?;
        std::str::from_utf8(&payload)?;
        assert_eq!(format!("{:x}", Sha256::digest(&payload)), row.sha);
        records.push(RecordMutation {
            key: RecordKey::new("foxglove", &row.id),
            revision_id: row.rev.clone(),
            expected_current_revision_id: row.previous.clone(),
            format_id: "text/utf-8".into(),
            schema_id: "foxglove/hall/v1".into(),
            payload,
            envelope: RecordEnvelope {
                schema_version: 1,
                lifecycle: Lifecycle::Proposed,
                access_tier: if row.withdrawn {
                    AccessTier::Private
                } else {
                    AccessTier::DomainShared
                },
                owner_principal_id: actor.principal_id.clone(),
                branch_id: Some("main".into()),
                title: row.title.clone(),
                family_data: FamilyData::Source {
                    kind: SourceKind::Document,
                    media_type: "text/plain".into(),
                    external_key: Some(row.id.clone()),
                    source_uri: Some(row.uri.clone()),
                    source_digest: Some(row.sha.clone()),
                    parent: None,
                },
                authority_evidence: None,
                authority_rationale: None,
            },
            source_bindings: vec![],
            temporal_coordinates: vec![],
        });
    }
    db.publish(
        &actor,
        &TypedChangeSet {
            commit_id: stamp.clone(),
            idempotency_key: stamp.clone(),
            records,
            relations: vec![],
            cross_domain_grants: vec![],
            external_references: vec![],
            legacy_mappings: vec![],
        },
    )?;
    let reader = RequestActor {
        domain_id: actor.domain_id,
        principal_id: "orraenix-website-agent".into(),
    };
    for row in &rows {
        if row.withdrawn {
            continue;
        }
        let info = db.inspect_record(
            &reader,
            &RecordRef {
                key: RecordKey::new("foxglove", &row.id),
                revision_id: row.rev.clone(),
            },
        )?;
        assert!(info.is_current && info.payload_digest == row.sha);
    }
    println!("{} current authorized records {}", rows.len(), stamp);
    Ok(())
}
