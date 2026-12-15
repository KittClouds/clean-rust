use crate::Error;
use hashbrown::HashMap;
use serde::Deserialize;
use sha2::{Digest, Sha256};

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct Dependency {
    pub name: String,
    pub resolution: Option<String>,
    pub value_digest: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct ComputationKey {
    pub operation_version: String,
    pub source_digest: String,
    pub config_digest: String,
    pub dependencies: Vec<Dependency>,
    pub scope: String,
}

impl ComputationKey {
    pub fn canonicalize(&mut self) {
        self.dependencies
            .sort_unstable_by(|a, b| a.name.cmp(&b.name));
    }

    fn canonical_digest(&self) -> String {
        fn put(h: &mut Sha256, value: &str) {
            h.update((value.len() as u64).to_le_bytes());
            h.update(value.as_bytes());
        }
        fn put_option(h: &mut Sha256, value: Option<&str>) {
            match value {
                Some(value) => {
                    h.update([1]);
                    put(h, value);
                }
                None => h.update([0]),
            }
        }
        let mut h = Sha256::new();
        put(&mut h, &self.operation_version);
        put(&mut h, &self.source_digest);
        put(&mut h, &self.config_digest);
        put(&mut h, &self.scope);
        h.update((self.dependencies.len() as u64).to_le_bytes());
        for dependency in &self.dependencies {
            put(&mut h, &dependency.name);
            put_option(&mut h, dependency.resolution.as_deref());
            put_option(&mut h, dependency.value_digest.as_deref());
        }
        format!("{:x}", h.finalize())
    }

    fn validate(&self) -> Result<(), Error> {
        if self.operation_version.is_empty()
            || self.source_digest.is_empty()
            || self.config_digest.is_empty()
            || self.scope.is_empty()
            || self.dependencies.iter().any(|d| d.name.is_empty())
            || self.dependencies.windows(2).any(|w| w[0].name == w[1].name)
        {
            return Err(Error::InvalidFixture("ambiguous computation key"));
        }
        Ok(())
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ContentEntry {
    pub output_digest: String,
    pub output_bytes: u64,
    pub computation_digest: String,
    pub source_digest: String,
}

#[derive(Debug, Default)]
pub struct ContentCache {
    entries: HashMap<ComputationKey, ContentEntry>,
}

impl ContentCache {
    pub fn insert(
        &mut self,
        mut key: ComputationKey,
        output: &[u8],
    ) -> Result<ContentEntry, Error> {
        key.canonicalize();
        key.validate()?;
        let entry = ContentEntry {
            output_digest: digest(output),
            output_bytes: output.len() as u64,
            computation_digest: key.canonical_digest(),
            source_digest: key.source_digest.clone(),
        };
        self.entries.insert(key, entry.clone());
        Ok(entry)
    }

    pub fn lookup(&self, mut key: ComputationKey) -> Option<&ContentEntry> {
        key.canonicalize();
        if key.validate().is_err() {
            return None;
        }
        self.entries.get(&key)
    }

    pub fn len(&self) -> usize {
        self.entries.len()
    }
}

#[derive(Debug, Deserialize)]
struct DependencyFixture {
    schema: String,
    records: Vec<DependencyControl>,
}

#[derive(Debug, Deserialize)]
struct DependencyControl {
    case: String,
    source: Option<String>,
    config_before: Option<String>,
    config_after: Option<String>,
    dependency_before: Option<String>,
    dependency_after: Option<String>,
    output_equal: Option<bool>,
    evidence_before: Option<String>,
    evidence_after: Option<String>,
    permission_before: Option<String>,
    permission_after: Option<String>,
    distance_equal: Option<bool>,
    old_witness: Option<String>,
    new_witness: Option<String>,
}

#[derive(Debug, Default, Clone, serde::Serialize)]
pub struct BranchDependencyReceipt {
    pub cases_checked: usize,
    pub distinct_cases: Vec<String>,
    pub configuration_changes_refused_reuse: bool,
    pub dependency_changes_refused_reuse: usize,
    pub equivalent_outputs_kept_distinct_computation_keys: bool,
    pub evidence_rebound_without_recomputation: bool,
    pub revoked_permission_refused: bool,
    pub absent_lookup_becoming_present_refused_reuse: bool,
    pub disclosures_checked: usize,
    pub branch_root_publication_supported: bool,
    pub limitation: &'static str,
}

pub fn evaluate_dependency_controls(
    root: &std::path::Path,
) -> Result<BranchDependencyReceipt, Error> {
    let bytes = crate::read_limited(
        &root.join("data/gf05-frozen/dependency-controls.json"),
        crate::MAX_FIXTURE_BYTES,
    )?;
    let fixture: DependencyFixture = serde_json::from_slice(&bytes)
        .map_err(|_| Error::InvalidFixture("dependency controls JSON"))?;
    if fixture.schema != "gf05.dependency.fixture.v1" || fixture.records.len() != 6 {
        return Err(Error::InvalidFixture("dependency controls contract"));
    }
    let by_case: hashbrown::HashMap<&str, &DependencyControl> = fixture
        .records
        .iter()
        .map(|record| (record.case.as_str(), record))
        .collect();
    if by_case.len() != fixture.records.len() {
        return Err(Error::InvalidFixture("duplicate dependency control"));
    }
    let record = |name: &str| {
        by_case
            .get(name)
            .copied()
            .ok_or(Error::InvalidFixture("missing dependency control"))
    };
    let parse_dependency = |value: &str| -> Result<Dependency, Error> {
        let (name, binding) = value
            .split_once('=')
            .ok_or(Error::InvalidFixture("dependency control syntax"))?;
        let at = name
            .rfind('@')
            .ok_or(Error::InvalidFixture("dependency revision missing"))?;
        let symbol = &name[..at];
        let revision = &name[at + 1..];
        if binding == "missing" {
            Ok(Dependency {
                name: symbol.to_owned(),
                resolution: None,
                value_digest: None,
            })
        } else if let Some(value) = binding.strip_prefix("present:") {
            Ok(Dependency {
                name: symbol.to_owned(),
                resolution: Some(format!("{symbol}@{revision}")),
                value_digest: Some(digest(value.as_bytes())),
            })
        } else {
            Err(Error::InvalidFixture("dependency state"))
        }
    };

    let config = record("identical source different config")?;
    let mut config_cache = ContentCache::default();
    let config_source = config.source.as_deref().ok_or(Error::Integrity)?;
    let before_config = config.config_before.as_deref().ok_or(Error::Integrity)?;
    let after_config = config.config_after.as_deref().ok_or(Error::Integrity)?;
    let config_key = key(
        config_source.as_bytes(),
        "op-v1",
        before_config,
        "fixture-scope",
        vec![],
    );
    config_cache.insert(config_key, b"same-output")?;
    let configuration_changes_refused_reuse = config_cache
        .lookup(key(
            config_source.as_bytes(),
            "op-v1",
            after_config,
            "fixture-scope",
            vec![],
        ))
        .is_none();

    let resolution = record("dependency resolution changed")?;
    let mut resolution_cache = ContentCache::default();
    let before = parse_dependency(
        resolution
            .dependency_before
            .as_deref()
            .ok_or(Error::Integrity)?,
    )?;
    let after = parse_dependency(
        resolution
            .dependency_after
            .as_deref()
            .ok_or(Error::Integrity)?,
    )?;
    let source = resolution.source.as_deref().ok_or(Error::Integrity)?;
    let prior = resolution_cache.insert(
        key(source.as_bytes(), "op-v1", "cfg", "scope", vec![before]),
        b"0",
    )?;
    let next_key = key(source.as_bytes(), "op-v1", "cfg", "scope", vec![after]);
    let absent_lookup_becoming_present_refused_reuse =
        resolution_cache.lookup(next_key.clone()).is_none();
    let current = resolution_cache.insert(next_key, b"0")?;
    let equivalent_outputs_kept_distinct_computation_keys = resolution.output_equal == Some(true)
        && prior.output_digest == current.output_digest
        && prior.computation_digest != current.computation_digest;

    let changed = record("dependency value changed")?;
    let mut value_cache = ContentCache::default();
    let old_dep = parse_dependency(
        changed
            .dependency_before
            .as_deref()
            .ok_or(Error::Integrity)?,
    )?;
    let new_dep = parse_dependency(
        changed
            .dependency_after
            .as_deref()
            .ok_or(Error::Integrity)?,
    )?;
    let value_source = changed.source.as_deref().ok_or(Error::Integrity)?;
    let old_key = key(
        value_source.as_bytes(),
        "op-v1",
        "cfg",
        "scope",
        vec![old_dep],
    );
    value_cache.insert(old_key, b"old-output")?;
    let new_key = key(
        value_source.as_bytes(),
        "op-v1",
        "cfg",
        "scope",
        vec![new_dep],
    );
    let dependency_value_refused = value_cache.lookup(new_key).is_none();

    let evidence = record("evidence changed output equal")?;
    let mut evidence_cache = ContentCache::default();
    let evidence_source = evidence.source.as_deref().ok_or(Error::Integrity)?;
    let computation = key(evidence_source.as_bytes(), "op-v1", "cfg", "scope", vec![]);
    let content = evidence_cache.insert(computation, b"same-output")?;
    let evidence_before = evidence
        .evidence_before
        .as_deref()
        .ok_or(Error::Integrity)?;
    let evidence_after = evidence.evidence_after.as_deref().ok_or(Error::Integrity)?;
    let permit = Permit {
        principal: "synthetic".into(),
        generation: "g1".into(),
        scope: "scope".into(),
        policy_epoch: 1,
        allowed: true,
    };
    let evidence_receipt = |id: &str| EvidenceReceipt {
        evidence_id: id.into(),
        source_revision: id.into(),
        source_digest: content.source_digest.clone(),
        span_digest: digest(id.as_bytes()),
        generation: "g1".into(),
        scope: "scope".into(),
    };
    let first = authorize_disclosure(
        &content,
        &evidence_receipt(evidence_before),
        &permit,
        &permit,
        1,
    )?;
    let rebound = authorize_disclosure(
        &content,
        &evidence_receipt(evidence_after),
        &permit,
        &permit,
        1,
    )?;
    let evidence_rebound_without_recomputation = first.computation_digest
        == rebound.computation_digest
        && first.evidence_id != rebound.evidence_id
        && evidence_cache
            .lookup(key(
                evidence_source.as_bytes(),
                "op-v1",
                "cfg",
                "scope",
                vec![],
            ))
            .is_some();

    let permission = record("permission revoked")?;
    let permission_before = permission
        .permission_before
        .as_deref()
        .ok_or(Error::Integrity)?;
    let permission_after = permission
        .permission_after
        .as_deref()
        .ok_or(Error::Integrity)?;
    let mut permission_permit = permit.clone();
    permission_permit.allowed = permission_before == "granted";
    let mut revoked = permission_permit.clone();
    revoked.allowed = permission_after == "granted";
    let revoked_permission_refused = authorize_disclosure(
        &content,
        &evidence_receipt("e2"),
        &permission_permit,
        &revoked,
        1,
    )
    .is_err();

    let witness = record("witness replaced equal distance")?;
    let witness_control_valid = witness.distance_equal == Some(true)
        && witness.old_witness.as_deref() != witness.new_witness.as_deref();
    let mut receipt = BranchDependencyReceipt {
        cases_checked: fixture.records.len(),
        distinct_cases: by_case.keys().map(|x| (*x).to_owned()).collect(),
        configuration_changes_refused_reuse,
        dependency_changes_refused_reuse: (if dependency_value_refused { 1 } else { 0 })
            + (if absent_lookup_becoming_present_refused_reuse { 1 } else { 0 }),
        equivalent_outputs_kept_distinct_computation_keys,
        evidence_rebound_without_recomputation,
        revoked_permission_refused,
        absent_lookup_becoming_present_refused_reuse,
        disclosures_checked: 3,
        branch_root_publication_supported: false,
        limitation: "dependency keys and evidence rebinding were exercised on synthetic records; branched generation publication and TOCTOU-linearized permission revocation were not implemented",
    };
    receipt.distinct_cases.sort_unstable();
    if !receipt.configuration_changes_refused_reuse
        || receipt.dependency_changes_refused_reuse != 2
        || !receipt.equivalent_outputs_kept_distinct_computation_keys
        || !receipt.evidence_rebound_without_recomputation
        || !receipt.revoked_permission_refused
        || !witness_control_valid
    {
        return Err(Error::InvalidAuthority);
    }
    Ok(receipt)
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct EvidenceReceipt {
    pub evidence_id: String,
    pub source_revision: String,
    pub source_digest: String,
    pub span_digest: String,
    pub generation: String,
    pub scope: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Permit {
    pub principal: String,
    pub generation: String,
    pub scope: String,
    pub policy_epoch: u64,
    pub allowed: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DisclosureReceipt {
    pub computation_digest: String,
    pub evidence_id: String,
    pub generation: String,
    pub policy_epoch: u64,
    pub delivered_bytes: u64,
}

pub fn authorize_disclosure(
    cached: &ContentEntry,
    evidence: &EvidenceReceipt,
    pinned: &Permit,
    current: &Permit,
    delivered_bytes: u64,
) -> Result<DisclosureReceipt, Error> {
    if !pinned.allowed
        || !current.allowed
        || pinned.principal != current.principal
        || pinned.generation != current.generation
        || pinned.scope != current.scope
        || pinned.policy_epoch != current.policy_epoch
        || evidence.scope != current.scope
        || evidence.generation != current.generation
        || evidence.source_digest != cached.source_digest
        || evidence.source_revision.is_empty()
        || evidence.span_digest.is_empty()
    {
        return Err(Error::InvalidAuthority);
    }
    Ok(DisclosureReceipt {
        computation_digest: cached.computation_digest.clone(),
        evidence_id: evidence.evidence_id.clone(),
        generation: current.generation.clone(),
        policy_epoch: current.policy_epoch,
        delivered_bytes,
    })
}

pub fn digest(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}

pub fn key(
    source: &[u8],
    operation: &str,
    config: &str,
    scope: &str,
    dependencies: Vec<Dependency>,
) -> ComputationKey {
    let mut key = ComputationKey {
        operation_version: operation.to_owned(),
        source_digest: digest(source),
        config_digest: digest(config.as_bytes()),
        dependencies,
        scope: scope.to_owned(),
    };
    key.canonicalize();
    key
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn content_and_computation_reuse_do_not_reuse_authority_or_evidence() {
        let d0 = Dependency {
            name: "symbol:x".into(),
            resolution: None,
            value_digest: None,
        };
        let d1 = Dependency {
            name: "symbol:x".into(),
            resolution: Some("present@r2".into()),
            value_digest: Some(digest(b"0")),
        };
        let mut cache = ContentCache::default();
        let a = key(b"source", "op-v1", "feature-a", "workspace", vec![d0]);
        let old = cache.insert(a.clone(), b"same-output").unwrap();
        assert!(cache
            .lookup(key(b"source", "op-v1", "feature-b", "workspace", vec![]))
            .is_none());
        assert!(cache
            .lookup(key(
                b"changed source",
                "op-v1",
                "feature-a",
                "workspace",
                vec![]
            ))
            .is_none());
        assert!(cache
            .lookup(key(b"source", "op-v1", "feature-a", "workspace", vec![d1]))
            .is_none());

        let evidence_old = EvidenceReceipt {
            evidence_id: "e1".into(),
            source_revision: "r1".into(),
            source_digest: digest(b"source"),
            span_digest: digest(b"span1"),
            generation: "g1".into(),
            scope: "workspace".into(),
        };
        let evidence_new = EvidenceReceipt {
            evidence_id: "e2".into(),
            source_revision: "r2".into(),
            source_digest: digest(b"source"),
            span_digest: digest(b"span2"),
            generation: "g1".into(),
            scope: "workspace".into(),
        };
        let permit = Permit {
            principal: "p".into(),
            generation: "g1".into(),
            scope: "workspace".into(),
            policy_epoch: 1,
            allowed: true,
        };
        let receipt = authorize_disclosure(&old, &evidence_new, &permit, &permit, 10).unwrap();
        assert_eq!(receipt.evidence_id, "e2");
        assert!(authorize_disclosure(
            &old,
            &evidence_old,
            &permit,
            &Permit {
                allowed: false,
                ..permit.clone()
            },
            10
        )
        .is_err());
        assert!(authorize_disclosure(
            &old,
            &evidence_old,
            &permit,
            &Permit {
                policy_epoch: 2,
                ..permit.clone()
            },
            10
        )
        .is_err());
    }

    #[test]
    fn negative_lookup_becoming_present_with_default_value_invalidates() {
        let missing = Dependency {
            name: "x".into(),
            resolution: None,
            value_digest: None,
        };
        let present_zero = Dependency {
            name: "x".into(),
            resolution: Some("x@r".into()),
            value_digest: Some(digest(b"0")),
        };
        let mut cache = ContentCache::default();
        cache
            .insert(key(b"s", "op", "cfg", "scope", vec![missing]), b"0")
            .unwrap();
        assert!(cache
            .lookup(key(b"s", "op", "cfg", "scope", vec![present_zero]))
            .is_none());
    }

    #[test]
    fn equivalent_output_does_not_erase_dependency_or_evidence_identity() {
        let missing = Dependency {
            name: "symbol:x".into(),
            resolution: None,
            value_digest: None,
        };
        let present = Dependency {
            name: "symbol:x".into(),
            resolution: Some("symbol:x@r2".into()),
            value_digest: Some(digest(b"0")),
        };
        let mut cache = ContentCache::default();
        let absent_key = key(b"source", "op-v1", "cfg-v1", "scope", vec![missing]);
        let absent = cache.insert(absent_key, b"0").unwrap();
        let present_key = key(b"source", "op-v1", "cfg-v1", "scope", vec![present]);
        let present_value = cache.insert(present_key.clone(), b"0").unwrap();
        assert_eq!(absent.output_digest, present_value.output_digest);
        assert_ne!(absent.computation_digest, present_value.computation_digest);
        assert!(cache.lookup(present_key).is_some());
    }

    #[test]
    fn duplicate_dependency_names_fail_closed() {
        let dep = Dependency {
            name: "symbol:x".into(),
            resolution: None,
            value_digest: None,
        };
        let mut cache = ContentCache::default();
        assert!(cache
            .insert(
                key(
                    b"source",
                    "op-v1",
                    "cfg-v1",
                    "scope",
                    vec![dep.clone(), dep]
                ),
                b"value"
            )
            .is_err());
    }

    #[test]
    fn frozen_dependency_evidence_controls_are_consumed_and_verified() {
        let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
        let receipt = evaluate_dependency_controls(&root).unwrap();
        assert_eq!(receipt.cases_checked, 6);
        assert!(receipt.configuration_changes_refused_reuse);
        assert_eq!(receipt.dependency_changes_refused_reuse, 2);
        assert!(receipt.equivalent_outputs_kept_distinct_computation_keys);
        assert!(receipt.evidence_rebound_without_recomputation);
        assert!(receipt.revoked_permission_refused);
        assert!(!receipt.branch_root_publication_supported);
    }
}
