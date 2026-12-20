use super::*;
use orraea_recall::chrysalis::{ExactLexicon, MAX_KEYS};
use sha2::{Digest, Sha256};
use std::{collections::BTreeMap, fs::File, io::Read};

const MAX_SNAPSHOT_BYTES: u64 = 32 * 1024 * 1024;
const MAX_REFERENCES_PER_KEY: usize = 32;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SnapshotConfig {
    path: PathBuf,
    sha256: String,
    generation_id: String,
    revision_id: String,
    source_manifest_sha256: String,
}

impl SnapshotConfig {
    pub(crate) fn sha256(&self) -> &str {
        &self.sha256
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct SnapshotFile {
    schema: String,
    generation_id: String,
    revision_id: String,
    source_manifest_sha256: String,
    producer: String,
    permitted_domains: BTreeSet<String>,
    domains: BTreeMap<String, BTreeMap<String, Vec<RecordRef>>>,
}

pub(crate) struct Snapshot {
    generation_id: String,
    revision_id: String,
    source_manifest_sha256: String,
    domains: BTreeMap<String, ExactLexicon<Vec<RecordRef>>>,
}

impl Snapshot {
    fn open(config: &SnapshotConfig, admitted_domains: &BTreeSet<String>) -> Outcome<Self> {
        if !valid_digest(&config.sha256)
            || !valid_digest(&config.source_manifest_sha256)
            || config.generation_id.is_empty()
            || config.generation_id.len() > 256
            || config.revision_id.is_empty()
            || config.revision_id.len() > 256
        {
            return Err("Chrysalis host identity is incomplete or malformed".into());
        }
        let mut bytes = Vec::new();
        File::open(&config.path)?
            .take(MAX_SNAPSHOT_BYTES + 1)
            .read_to_end(&mut bytes)?;
        if bytes.len() as u64 > MAX_SNAPSHOT_BYTES
            || format!("{:x}", Sha256::digest(&bytes)) != config.sha256
        {
            return Err("Chrysalis snapshot size or digest mismatch".into());
        }
        let file: SnapshotFile = serde_json::from_slice(&bytes)?;
        if file.schema != "orraenix.chrysalis/v1"
            || file.generation_id != config.generation_id
            || file.revision_id != config.revision_id
            || file.source_manifest_sha256 != config.source_manifest_sha256
            || file.producer != "incremental-fst/0.1.0"
            || file.permitted_domains.is_empty()
            || !file.permitted_domains.is_subset(admitted_domains)
            || !file
                .domains
                .keys()
                .all(|domain| file.permitted_domains.contains(domain))
            || file.domains.keys().cloned().collect::<BTreeSet<_>>() != file.permitted_domains
            || file.domains.values().map(BTreeMap::len).sum::<usize>() > MAX_KEYS
        {
            return Err("Chrysalis snapshot outside host scope".into());
        }
        let mut domains = BTreeMap::new();
        for (domain, entries) in file.domains {
            if entries.iter().any(|(key, refs)| {
                key.is_empty()
                    || key.len() > 256
                    || refs.is_empty()
                    || refs.len() > MAX_REFERENCES_PER_KEY
                    || refs.iter().any(|r| {
                        r.key.domain_id != domain
                            || r.key.local_id.is_empty()
                            || r.key.local_id.len() > 256
                            || r.revision_id.is_empty()
                            || r.revision_id.len() > 256
                    })
            }) {
                return Err("Chrysalis candidate binding outside scope or size limit".into());
            }
            domains.insert(domain, ExactLexicon::build(entries.into_iter().collect())?);
        }
        Ok(Self {
            generation_id: file.generation_id,
            revision_id: file.revision_id,
            source_manifest_sha256: file.source_manifest_sha256,
            domains,
        })
    }
}

impl Workspace {
    pub(crate) fn lexical_lookup(&mut self, args: &Value) -> Outcome<Value> {
        let domain = arg::<String>(args, "domain")?;
        let actor = self.actor(&domain)?;
        let key = arg::<String>(args, "key")?;
        let requested = arg::<String>(args, "snapshot_sha256")?;
        #[derive(Deserialize)]
        #[serde(deny_unknown_fields)]
        struct Generation {
            generation_id: String,
            revision_id: String,
        }
        let generation: Generation = arg(args, "generation")?;
        let config = self
            .config
            .chrysalis
            .as_ref()
            .ok_or("Chrysalis snapshot unavailable")?;
        if requested != config.sha256
            || generation.generation_id != config.generation_id
            || generation.revision_id != config.revision_id
        {
            return Err("Chrysalis generation mismatch".into());
        }
        if self.lexical.is_none() {
            self.lexical = Some(Snapshot::open(config, &self.config.domains)?);
        }
        let snapshot = self
            .lexical
            .as_ref()
            .ok_or("Chrysalis snapshot unavailable")?;
        let index = snapshot
            .domains
            .get(&domain)
            .ok_or("Chrysalis snapshot unavailable for domain")?;
        let mut authorized = Vec::new();
        for reference in index.get(&key)?.into_iter().flatten() {
            // This lookup discloses handles only after checking current revision and access.
            match self.db.inspect_record(&actor, reference) {
                Ok(record) if record.is_current && !authorized.contains(&reference) => {
                    authorized.push(reference);
                }
                Ok(_)
                | Err(DatabaseError::PermissionDenied(_) | DatabaseError::TypedRecordNotFound) => {}
                Err(error) => return Err(error.into()),
            }
        }
        Ok(
            json!({"schema":"orraenix.lexical_lookup/v1","snapshot_sha256":requested,
            "generation":{"generation_id":snapshot.generation_id,"revision_id":snapshot.revision_id},
            "source_manifest_sha256":snapshot.source_manifest_sha256,
            "domain":domain,"status":"complete_for_exact_key","references":authorized}),
        )
    }
}

fn valid_digest(value: &str) -> bool {
    value.len() == 64
        && value
            .bytes()
            .all(|byte| byte.is_ascii_digit() || (b'a'..=b'f').contains(&byte))
}
