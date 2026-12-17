use std::{env, fs, path::PathBuf};

use memory_ascent_bc1::{ChangeSet, ResourceMutation, RevisionInput, RevisionRef};
use memory_ascent_vector::{
    GenerationInput, NativeVectorOrgan, NumericalSpace, OccurrenceInput, Retention,
    build_generation, publish_generation,
};
use orraea_foundation::{Database, DatabaseMemoryExt, RecordRef, RequestActor};
use orraea_recall::{PlugConfig, PlugConnection};
use serde::Deserialize;
use serde_json::{Map, json};
use sha2::{Digest, Sha256};

#[derive(Deserialize)]
struct Config {
    database: PathBuf,
    principal: String,
    domains: Vec<String>,
    numerical_pipe: String,
}

#[derive(Deserialize)]
struct Population {
    domains: std::collections::BTreeMap<String, Vec<RecordRef>>,
}

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = env::args_os().skip(1).collect();
    let [host, selection, destination] = args.as_slice() else {
        return Err("usage: prepare_r03_store <host-config> <selection> <new-destination>".into());
    };
    let cfg: Config = serde_json::from_slice(&fs::read(host)?)?;
    let selection: Population = serde_json::from_slice(&fs::read(selection)?)?;
    let destination = PathBuf::from(destination);
    fs::create_dir(&destination)?;
    let mut plug = PlugConnection::connect(&PlugConfig {
        pipe_name: cfg.numerical_pipe,
        ..Default::default()
    })?;
    let space: NumericalSpace = serde_json::from_str(&plug.passport_json)?;
    if space.id()?.to_hex() != plug.space_id_hex {
        return Err("encoder and native vector space identities disagree".into());
    }
    let db = Database::open(&cfg.database)?;
    let mut generations = Map::new();
    for (domain, references) in selection.domains {
        if !cfg.domains.contains(&domain) || references.len() > 4096 {
            return Err("selection outside configured domain or row bounds".into());
        }
        let actor = RequestActor {
            domain_id: domain.clone(),
            principal_id: cfg.principal.clone(),
        };
        let mut occurrences = Vec::with_capacity(references.len());
        let mut resources = Vec::with_capacity(references.len());
        // Every payload is authenticated against the live registry before export.
        for reference in references {
            if reference.key.domain_id != domain {
                return Err("source domain differs from population domain".into());
            }
            let info = db.inspect_record(&actor, &reference)?;
            if !info.is_current || info.payload_length == 0 || info.payload_length > 4096 {
                return Err("stale source or source outside byte admission".into());
            }
            let physical_id = reference.key.physical_id();
            let original = db.get_revision(&orraea_foundation::RevisionRef::new(
                physical_id.clone(),
                reference.revision_id.clone(),
            ))?;
            if format!("{:x}", Sha256::digest(&original.payload)) != info.payload_digest {
                return Err("source bytes do not match the inspected digest".into());
            }
            std::str::from_utf8(&original.payload)?;
            occurrences.push(OccurrenceInput {
                occurrence_id: format!("occ-{}", occurrences.len()),
                kind: "document".into(),
                source: RevisionRef::new(physical_id.clone(), reference.revision_id.clone()),
                start: 0,
                end: info.payload_length,
            });
            resources.push(ResourceMutation {
                resource_id: physical_id,
                expected_current: None,
                revision: RevisionInput {
                    revision_id: reference.revision_id,
                    format_id: original.format_id,
                    schema_id: original.schema_id,
                    payload: original.payload,
                },
            });
        }
        if resources.is_empty() {
            continue;
        }
        let count = resources.len();
        let store = destination.join(format!("first-breath-{domain}.sqlite"));
        let mut organ = NativeVectorOrgan::open(&store)?;
        let mut vectors = Vec::with_capacity(count * space.dimension as usize);
        for batch in resources.chunks(16) {
            let texts: Vec<_> = batch
                .iter()
                .map(|r| std::str::from_utf8(&r.revision.payload))
                .collect::<Result<_, _>>()?;
            vectors.extend(plug.embed_documents(&texts)?.into_iter().flatten());
        }
        organ.database_mut().apply_change(&ChangeSet {
            commit_id: format!("r03-source-import-{domain}"),
            idempotency_key: format!("r03-source-import-{domain}-v1"),
            resources,
            relations: Vec::new(),
        })?;
        let input = GenerationInput {
            label: format!("orraenix-r03-{domain}"),
            space: space.clone(),
            bits: 4,
            retention: Retention::ExactBacked,
            occurrences,
            vectors,
        };
        let built = build_generation(organ.database(), &input, &destination.join(&domain))?;
        let publication = publish_generation(organ.database_mut(), &built)?;
        let inspection = organ.inspect(&publication.generation)?;
        let passport = inspection.passport.ok_or("published passport unavailable")?;
        generations.insert(domain, json!({
            "resource_id": publication.generation.resource_id,
            "revision_id": publication.generation.revision_id,
            "generation_id": passport.generation_id,
            "space_id": plug.space_id_hex,
            "profile": "refined",
            "store_path": store,
        }));
    }
    println!("{}", json!({"generations":generations}));
    Ok(())
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    run()
}
