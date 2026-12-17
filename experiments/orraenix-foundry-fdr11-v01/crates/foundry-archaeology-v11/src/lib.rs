use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};
use serde_json::Value;
use sha2::{Digest as ShaDigest, Sha256};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ProvenanceKind {
    VerifiedBuildProvenance,
    DocumentedAncestry,
    InferredSimilarity,
    EvidenceUnavailable,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct GroundedEvidenceRecord {
    pub campaign_id: String,
    pub provenance_kind: ProvenanceKind,
    pub verified_hash_chain: bool,
    pub manifest_path: Option<String>,
    pub manifest_sha256: Option<String>,
    pub artifact_path: String,
    pub artifact_sha256: Option<String>,
    pub recorded_sha256: Option<String>,
    pub title: String,
    pub excerpt: String,
    pub failed_or_negative_notes: Vec<String>,
    pub uncertainty_note: Option<String>,
}

/// Grounded FDR-08 / Stage 11-02 computational archaeology index built directly by scanning
/// admitted experiment directories, release freeze manifests, receipts, and negative ledgers.
/// Never claims `VerifiedBuildProvenance` without an actually recomputed SHA-256 match on disk!
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct GroundedArchaeologyIndex {
    records: Vec<GroundedEvidenceRecord>,
    pub campaigns_indexed: usize,
    pub verified_hash_chains: usize,
    pub broken_or_unverified_chains: usize,
}

impl GroundedArchaeologyIndex {
    pub fn load_or_build_cached(experiments_root: &Path, cache_path: &Path) -> Self {
        if cache_path.exists()
            && let Ok(raw) = fs::read(cache_path)
            && let Ok(idx) = serde_json::from_slice::<Self>(&raw)
            && idx.campaigns_indexed > 0
        {
            return idx;
        }
        let built = Self::build_from_experiments_root(experiments_root);
        if built.campaigns_indexed > 0 {
            if let Ok(bytes) = serde_json::to_vec(&built) {
                let _ = fs::write(cache_path, bytes);
            }
        }
        built
    }

    pub fn build_from_experiments_root(experiments_root: &Path) -> Self {
        let mut records = Vec::new();
        let mut campaigns = BTreeMap::new();
        let mut verified_chains = 0usize;
        let mut unverified_chains = 0usize;

        if let Ok(rd) = fs::read_dir(experiments_root) {
            let mut dirs: Vec<PathBuf> = rd.filter_map(Result::ok).map(|e| e.path()).filter(|p| p.is_dir()).collect();
            dirs.sort();

            for exp_dir in dirs {
                let camp = exp_dir
                    .file_name()
                    .and_then(|s| s.to_str())
                    .unwrap_or("unknown")
                    .to_owned();
                let mut found_in_camp = 0usize;

                // 1. Scan manifests/*FREEZE*.json for verifiable artifact SHA-256 chains
                let manifests_dir = exp_dir.join("manifests");
                if manifests_dir.is_dir()
                    && let Ok(mrd) = fs::read_dir(&manifests_dir)
                {
                    let mut mfiles: Vec<PathBuf> = mrd.filter_map(Result::ok).map(|e| e.path()).collect();
                    mfiles.sort();
                    for mf in mfiles {
                        let fname = mf.file_name().and_then(|s| s.to_str()).unwrap_or("");
                        if !fname.ends_with(".json") {
                            continue;
                        }
                        if let Ok(raw) = fs::read(&mf)
                            && let Ok(val) = serde_json::from_slice::<Value>(
                                raw.strip_prefix(&[0xEF, 0xBB, 0xBF]).unwrap_or(&raw),
                            )
                        {
                            let m_sha = sha256_hex(&raw);
                            if let Some(arts) = val.get("artifacts").and_then(Value::as_array) {
                                for a in arts {
                                    let Some(ap) = a.get("path").and_then(Value::as_str) else {
                                        continue;
                                    };
                                    let rec_sha = a
                                        .get("client_sha256")
                                        .or_else(|| a.get("sha256"))
                                        .and_then(Value::as_str)
                                        .map(str::to_ascii_lowercase);
                                    let actual_sha = fs::read(ap).ok().map(|b| sha256_hex(&b));
                                    let verified = rec_sha.is_some() && rec_sha == actual_sha;
                                    if verified {
                                        verified_chains += 1;
                                    } else {
                                        unverified_chains += 1;
                                    }
                                    records.push(GroundedEvidenceRecord {
                                        campaign_id: camp.clone(),
                                        provenance_kind: if verified {
                                            ProvenanceKind::VerifiedBuildProvenance
                                        } else {
                                            ProvenanceKind::DocumentedAncestry
                                        },
                                        verified_hash_chain: verified,
                                        manifest_path: Some(mf.display().to_string()),
                                        manifest_sha256: Some(m_sha.clone()),
                                        artifact_path: ap.to_owned(),
                                        artifact_sha256: actual_sha,
                                        recorded_sha256: rec_sha,
                                        title: format!("{camp} :: {}", a["rel_path"].as_str().unwrap_or(ap)),
                                        excerpt: format!("Freeze manifest {fname} artifact entry (verified={verified})"),
                                        failed_or_negative_notes: Vec::new(),
                                        uncertainty_note: if verified {
                                            None
                                        } else {
                                            Some("Artifact missing or SHA-256 differs from freeze manifest".into())
                                        },
                                    });
                                    found_in_camp += 1;
                                }
                            } else {
                                // Non-freeze manifest (e.g. INHERITANCE / BASELINE / ACTIVATION)
                                records.push(GroundedEvidenceRecord {
                                    campaign_id: camp.clone(),
                                    provenance_kind: ProvenanceKind::DocumentedAncestry,
                                    verified_hash_chain: false,
                                    manifest_path: Some(mf.display().to_string()),
                                    manifest_sha256: Some(m_sha.clone()),
                                    artifact_path: mf.display().to_string(),
                                    artifact_sha256: Some(m_sha),
                                    recorded_sha256: None,
                                    title: format!("{camp} :: {fname}"),
                                    excerpt: compact_json_summary(&val, 240),
                                    failed_or_negative_notes: Vec::new(),
                                    uncertainty_note: Some("Manifest record without verified artifact-to-source freeze chain".into()),
                                });
                                found_in_camp += 1;
                            }
                        }
                    }
                }

                // 2. Scan reports/*.md, deliverables/*, receipts/* & top-level *.md / *.json receipts
                for sub in ["reports", "deliverables", "receipts", ""] {
                    let dir_p = if sub.is_empty() { exp_dir.clone() } else { exp_dir.join(sub) };
                    if !dir_p.is_dir() {
                        continue;
                    }
                    if let Ok(rrd) = fs::read_dir(&dir_p) {
                        let mut rfiles: Vec<PathBuf> = rrd.filter_map(Result::ok).map(|e| e.path()).filter(|p| p.is_file()).collect();
                        rfiles.sort();
                        for rf in rfiles.into_iter().take(6) {
                            let fname = rf.file_name().and_then(|s| s.to_str()).unwrap_or("");
                            if !(fname.ends_with(".md") || fname.ends_with(".json")) {
                                continue;
                            }
                            if let Ok(raw) = fs::read(&rf) {
                                let head = String::from_utf8_lossy(&raw[..raw.len().min(600)]).into_owned();
                                let clean_excerpt: String = head
                                    .lines()
                                    .map(str::trim)
                                    .filter(|l| !l.is_empty())
                                    .take(4)
                                    .collect::<Vec<_>>()
                                    .join(" | ");
                                let neg = if fname.to_ascii_lowercase().contains("negative") || fname.to_ascii_lowercase().contains("limit") {
                                    vec![clean_excerpt.clone()]
                                } else {
                                    Vec::new()
                                };
                                records.push(GroundedEvidenceRecord {
                                    campaign_id: camp.clone(),
                                    provenance_kind: ProvenanceKind::DocumentedAncestry,
                                    verified_hash_chain: false,
                                    manifest_path: None,
                                    manifest_sha256: None,
                                    artifact_path: rf.display().to_string(),
                                    artifact_sha256: Some(sha256_hex(&raw)),
                                    recorded_sha256: None,
                                    title: format!("{camp} :: {fname}"),
                                    excerpt: truncate_str(&clean_excerpt, 280),
                                    failed_or_negative_notes: neg,
                                    uncertainty_note: Some("Documented report/receipt; verify against freeze manifest for build provenance".into()),
                                });
                                found_in_camp += 1;
                            }
                        }
                    }
                }

                if found_in_camp > 0 {
                    campaigns.insert(camp, found_in_camp);
                }
            }
        }

        Self {
            records,
            campaigns_indexed: campaigns.len(),
            verified_hash_chains: verified_chains,
            broken_or_unverified_chains: unverified_chains,
        }
    }

    /// Queries grounded records across ANY seen or unseen topic. If no documented/verified match
    /// exists, explicitly returns an `EvidenceUnavailable` sentinel explaining the missing chain.
    pub fn query(
        &self,
        query: &str,
        path_hint: Option<&str>,
        limit: usize,
        allow_path: impl Fn(&str) -> bool,
    ) -> Vec<GroundedEvidenceRecord> {
        let q_tokens: Vec<String> = query
            .to_ascii_lowercase()
            .split(|c: char| !c.is_alphanumeric() && c != '_' && c != '-')
            .filter(|s| s.len() >= 2)
            .map(str::to_owned)
            .collect();
        let p_low = path_hint.unwrap_or("").to_ascii_lowercase();

        let mut scored: Vec<(i32, GroundedEvidenceRecord)> = Vec::new();
        for rec in &self.records {
            if !allow_path(&rec.artifact_path) {
                continue;
            }
            let hay = format!(
                "{} {} {} {}",
                rec.campaign_id, rec.title, rec.artifact_path, rec.excerpt
            )
            .to_ascii_lowercase();
            let mut sc = 0i32;
            if !p_low.is_empty() && rec.artifact_path.to_ascii_lowercase().contains(&p_low) {
                sc += 15;
            }
            for t in &q_tokens {
                if rec.campaign_id.to_ascii_lowercase().contains(t) {
                    sc += 6;
                }
                if hay.contains(t) {
                    sc += 3;
                }
            }
            if sc > 0 {
                if rec.verified_hash_chain {
                    sc += 4;
                }
                scored.push((sc, rec.clone()));
            }
        }

        scored.sort_by(|a, b| {
            b.0.cmp(&a.0)
                .then_with(|| b.1.verified_hash_chain.cmp(&a.1.verified_hash_chain))
                .then_with(|| a.1.title.cmp(&b.1.title))
        });

        let mut out: Vec<GroundedEvidenceRecord> = scored
            .into_iter()
            .take(limit.max(1))
            .map(|(sc, mut r)| {
                if !r.verified_hash_chain && sc <= 3 {
                    r.provenance_kind = ProvenanceKind::InferredSimilarity;
                    r.uncertainty_note = Some("Weak lexical overlap only; no verified source-to-artifact hash chain".into());
                }
                r
            })
            .collect();

        if out.is_empty() {
            out.push(GroundedEvidenceRecord {
                campaign_id: "none".into(),
                provenance_kind: ProvenanceKind::EvidenceUnavailable,
                verified_hash_chain: false,
                manifest_path: None,
                manifest_sha256: None,
                artifact_path: String::new(),
                artifact_sha256: None,
                recorded_sha256: None,
                title: format!("No verified evidence chain found for '{query}'"),
                excerpt: "Searched admitted experiment manifests, receipts, and reports on disk.".into(),
                failed_or_negative_notes: Vec::new(),
                uncertainty_note: Some("Missing provenance chain; no fabricated evidence synthesized".into()),
            });
        }
        out
    }

    pub fn total_records(&self) -> usize {
        self.records.len()
    }
}

fn sha256_hex(bytes: &[u8]) -> String {
    let mut h = Sha256::new();
    h.update(bytes);
    let out = h.finalize();
    let mut s = String::with_capacity(64);
    for b in out {
        use std::fmt::Write;
        let _ = write!(&mut s, "{b:02x}");
    }
    s
}

fn truncate_str(s: &str, max_bytes: usize) -> String {
    if s.len() <= max_bytes {
        return s.to_owned();
    }
    let mut e = max_bytes;
    while e > 0 && !s.is_char_boundary(e) {
        e -= 1;
    }
    s[..e].to_owned()
}

fn compact_json_summary(val: &Value, max_bytes: usize) -> String {
    let raw = serde_json::to_string(val).unwrap_or_default();
    truncate_str(&raw, max_bytes)
}
