use orraea_foundation::*;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::{path::PathBuf, process::Command};
type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;
fn digest(s: &str) -> String {
    format!("{:x}", Sha256::digest(s.as_bytes()))
}
fn main() -> Result<()> {
    let key = std::env::args().nth(1).ok_or("R08 run key required")?;
    if !key.starts_with("research:run:phoenix-r08:") || key.len() > 180 {
        return Err("wrong campaign".into());
    }
    let out = Command::new(r"C:\Program Files\KammiV3\local-agent-v03\kammi.exe")
        .args(["library", "receipt", &key])
        .output()?;
    if !out.status.success() {
        return Err("V3 receipt unavailable".into());
    }
    let receipt: Value = serde_json::from_slice(&out.stdout)?;
    let run = &receipt["run"];
    let meta = &run["metadata"];
    if run["key"] != key
        || run["active"] != true
        || run["authority_status"] != "proposed"
        || meta["campaign"] != "phoenix-r08"
        || !matches!(meta["status"].as_str(), Some("failed" | "succeeded"))
    {
        return Err("not a terminal proposed R08 run".into());
    }
    let mut items = vec![];
    for a in receipt["artifacts"]
        .as_array()
        .ok_or("missing artifact list")?
    {
        let hash = a["sha256"].as_str().ok_or("digest absent")?;
        if hash.len() != 64
            || !hash.bytes().all(|b| b.is_ascii_hexdigit())
            || a["key"] != format!("research:artifact:sha256:{hash}")
        {
            return Err("wrong artifact identity".into());
        }
        items.push(json!({"key":a["key"],"sha256":hash,"bytes":a["bytes"],"label":a["label"],"media_type":a["media_type"]}));
    }
    let body = json!({"schema":"phoenix.r08.v3-receipt/v1","key":key,"title":run["title"],"status":meta["status"],"review":meta["review"]["kind"],"authority":"proposed","run_digest":run["content_sha256"],"artifacts":items});
    let payload = serde_json::to_vec(&body)?;
    if payload.len() > 65536 {
        return Err("receipt oversized".into());
    }
    let actor = RequestActor {
        domain_id: "library".into(),
        principal_id: "orraenix-local-owner".into(),
    };
    let mut db = Database::open(PathBuf::from("D:/orraenix-workbench-r02/orraenix.sqlite"))?;
    let k = RecordKey::new("library", &key);
    let id = digest(&key);
    let rev = format!("r-r08-v3-receipt-{}-v1", &id[..24]);
    let r = RecordRef {
        key: k.clone(),
        revision_id: rev.clone(),
    };
    if let Some(existing) = db.get_resource(&k.physical_id())? {
        if existing.current_revision_id != rev || db.read_record(&actor, &r)?.payload != payload {
            return Err("different existing record, refused".into());
        }
        println!("verified existing");
        return Ok(());
    }
    let op = format!("r08-receipt-{id}");
    let record = RecordMutation {
        key: k.clone(),
        revision_id: rev,
        expected_current_revision_id: None,
        format_id: "application/json".into(),
        schema_id: "phoenix/r08-v3-receipt/v1".into(),
        payload: payload.clone(),
        envelope: RecordEnvelope {
            schema_version: 1,
            lifecycle: Lifecycle::Proposed,
            access_tier: AccessTier::DomainShared,
            owner_principal_id: actor.principal_id.clone(),
            branch_id: None,
            title: run["title"].as_str().ok_or("title")?.into(),
            family_data: FamilyData::Scientific {
                kind: ScientificKind::Experiment,
                canonical_key: Some(key.clone()),
                program_id: None,
                campaign_id: Some("phoenix-r08".into()),
                experiment_id: Some(key.clone()),
                attempt_id: None,
                status: "proposed".into(),
                source_manifest_digest: None,
                configuration_digest: None,
                result_digest: Some(run["content_sha256"].as_str().ok_or("run digest")?.into()),
                negative_reason: None,
            },
            authority_evidence: None,
            authority_rationale: None,
        },
        source_bindings: vec![],
        temporal_coordinates: vec![],
    };
    db.publish(
        &actor,
        &TypedChangeSet {
            commit_id: format!("c-{op}"),
            idempotency_key: op,
            records: vec![record],
            relations: vec![],
            cross_domain_grants: vec![],
            external_references: vec![],
            legacy_mappings: vec![LegacyMapping {
                source_system: "kammi_v3".into(),
                source_key: key,
                target: k,
                status: "exact".into(),
                rationale: "Kammi V3 run identity, receipt metadata only".into(),
            }],
        },
    )?;
    if db.read_record(&actor, &r)?.payload != payload {
        return Err("readback mismatch".into());
    }
    println!("verified new receipt with {} references", items.len());
    Ok(())
}

