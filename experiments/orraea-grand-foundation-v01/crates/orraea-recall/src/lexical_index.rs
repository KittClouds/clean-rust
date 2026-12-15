use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, OnceLock};

use hashbrown::HashMap;
use orraea_foundation::{
    AccessTier, ContextualIndexDoc, Database, DatabaseRepresentationExt, EligibleContextQuery,
    Family, MemberRole, RequestActor, StoredContextualEntry,
    passes_perspective_and_temporal_eligibility,
};
use sha2::{Digest, Sha256};

use crate::contract::{AcquisitionOrgan, RecallCandidate, RecallError};
use crate::organs::candidate_from_contextual;
use crate::planner::{for_each_bm25_token, tokenize_lower};

const SIDECAR_MAGIC: &[u8; 8] = b"ORRXLEX3";
const TOKENIZER_VERSION: &str = "bm25f-compound-v2";
const MIN_DOCS_FOR_SIDECAR: usize = 256;
const MAX_CACHED_GENERATIONS: usize = 6;
const MAX_CACHED_ELIGIBILITY_SETS: usize = 16;

#[repr(C)]
#[derive(Clone, Copy, Debug)]
struct Posting {
    doc_id: u32,
    tf_ctx: u32,
    tf_body: u32,
}

#[derive(Clone, Debug)]
struct IndexedDocMeta {
    entry_id: String,
    resource_id: String,
    revision_id: String,
    local_id: String,
    byte_start: u64,
    dl: u32,
    family: Family,
    access_tier: AccessTier,
    branch_id: Option<String>,
    epistemic_layer: Option<String>,
    holder_id: Option<String>,
    disclosure_ordinal: Option<i64>,
    owner_principal_id: String,
    temporal_min: Option<i64>,
    temporal_max: Option<i64>,
}

pub struct GenerationInvertedIndex {
    docs: Vec<IndexedDocMeta>,
    postings_data: Vec<Posting>,
    terms: HashMap<String, (u32, u32)>,
    has_epistemic_layers: bool,
}

impl GenerationInvertedIndex {
    fn from_docs(domain_id: &str, generation_id: &str, raw_docs: Vec<ContextualIndexDoc>) -> Self {
        let mut docs = Vec::with_capacity(raw_docs.len());
        let mut term_postings: HashMap<String, Vec<Posting>> = HashMap::new();
        let mut has_epistemic_layers = false;
        let mut per_doc_tf: HashMap<String, (u32, u32)> = HashMap::new();

        for (idx, doc) in raw_docs.into_iter().enumerate() {
            let doc_id = idx as u32;
            if doc.epistemic_layer.is_some() {
                has_epistemic_layers = true;
            }
            per_doc_tf.clear();
            let mut dl: u32 = 0;

            for_each_bm25_token(&doc.title, |tok| {
                dl = dl.saturating_add(2);
                if let Some(slot) = per_doc_tf.get_mut(tok) {
                    slot.0 = slot.0.saturating_add(1);
                } else {
                    per_doc_tf.insert(tok.to_owned(), (1, 0));
                }
            });
            for_each_bm25_token(&doc.contextual_keys_text, |tok| {
                dl = dl.saturating_add(2);
                if let Some(slot) = per_doc_tf.get_mut(tok) {
                    slot.0 = slot.0.saturating_add(1);
                } else {
                    per_doc_tf.insert(tok.to_owned(), (1, 0));
                }
            });
            for_each_bm25_token(&doc.body_text, |tok| {
                dl = dl.saturating_add(1);
                if let Some(slot) = per_doc_tf.get_mut(tok) {
                    slot.1 = slot.1.saturating_add(1);
                } else {
                    per_doc_tf.insert(tok.to_owned(), (0, 1));
                }
            });

            for (term, (tf_ctx, tf_body)) in per_doc_tf.drain() {
                term_postings.entry(term).or_default().push(Posting {
                    doc_id,
                    tf_ctx,
                    tf_body,
                });
            }

            docs.push(IndexedDocMeta {
                entry_id: doc.entry_id,
                resource_id: doc.resource_id,
                revision_id: doc.revision_id,
                local_id: doc.local_id,
                byte_start: doc.byte_start,
                dl,
                family: doc.family,
                access_tier: doc.access_tier,
                branch_id: doc.branch_id,
                epistemic_layer: doc.epistemic_layer,
                holder_id: doc.holder_id,
                disclosure_ordinal: doc.disclosure_ordinal,
                owner_principal_id: doc.owner_principal_id,
                temporal_min: doc.temporal_min,
                temporal_max: doc.temporal_max,
            });
        }

        let total_postings: usize = term_postings.values().map(Vec::len).sum();
        let mut postings_data = Vec::with_capacity(total_postings);
        let mut terms = HashMap::with_capacity(term_postings.len());
        for (term, list) in term_postings {
            let start = postings_data.len() as u32;
            let len = list.len() as u32;
            postings_data.extend(list);
            terms.insert(term, (start, len));
        }

        let _ = (domain_id, generation_id);
        Self {
            docs,
            postings_data,
            terms,
            has_epistemic_layers,
        }
    }

    fn save_sidecar(&self, path: &Path, domain_id: &str, generation_id: &str) {
        if self.docs.len() < MIN_DOCS_FOR_SIDECAR {
            return;
        }
        let Some(parent) = path.parent() else {
            return;
        };
        if fs::create_dir_all(parent).is_err() {
            return;
        }
        let mut body = Vec::with_capacity(
            self.postings_data.len() * 12 + self.terms.len() * 24 + self.docs.len() * 96,
        );
        write_str(&mut body, domain_id);
        write_str(&mut body, generation_id);
        write_str(&mut body, TOKENIZER_VERSION);
        body.push(u8::from(self.has_epistemic_layers));
        write_u32(&mut body, self.docs.len() as u32);
        for d in &self.docs {
            write_str(&mut body, &d.entry_id);
            write_str(&mut body, &d.resource_id);
            write_str(&mut body, &d.revision_id);
            write_str(&mut body, &d.local_id);
            write_u64(&mut body, d.byte_start);
            write_u32(&mut body, d.dl);
            write_str(&mut body, d.family.as_str());
            write_str(&mut body, d.access_tier.as_str());
            write_opt_str(&mut body, d.branch_id.as_deref());
            write_opt_str(&mut body, d.epistemic_layer.as_deref());
            write_opt_str(&mut body, d.holder_id.as_deref());
            write_opt_i64(&mut body, d.disclosure_ordinal);
            write_str(&mut body, &d.owner_principal_id);
            write_opt_i64(&mut body, d.temporal_min);
            write_opt_i64(&mut body, d.temporal_max);
        }
        write_u32(&mut body, self.postings_data.len() as u32);
        for p in &self.postings_data {
            write_u32(&mut body, p.doc_id);
            write_u32(&mut body, p.tf_ctx);
            write_u32(&mut body, p.tf_body);
        }
        write_u32(&mut body, self.terms.len() as u32);
        for (term, &(off, len)) in &self.terms {
            write_str(&mut body, term);
            write_u32(&mut body, off);
            write_u32(&mut body, len);
        }

        let digest = Sha256::digest(&body);
        let mut out = Vec::with_capacity(SIDECAR_MAGIC.len() + 32 + body.len());
        out.extend_from_slice(SIDECAR_MAGIC);
        out.extend_from_slice(&digest);
        out.extend_from_slice(&body);

        let tmp = path.with_extension(format!("tmp.{}", std::process::id()));
        if fs::write(&tmp, &out).is_ok() {
            let _ = fs::rename(&tmp, path).or_else(|_| {
                let _ = fs::remove_file(&tmp);
                Ok::<(), std::io::Error>(())
            });
        }
    }

    fn load_sidecar(
        path: &Path,
        domain_id: &str,
        generation_id: &str,
        expected_docs: usize,
    ) -> Option<Self> {
        let raw = fs::read(path).ok()?;
        if raw.len() <= SIDECAR_MAGIC.len() + 32 {
            return None;
        }
        if &raw[..SIDECAR_MAGIC.len()] != SIDECAR_MAGIC {
            return None;
        }
        let stored_digest = &raw[SIDECAR_MAGIC.len()..SIDECAR_MAGIC.len() + 32];
        let body = &raw[SIDECAR_MAGIC.len() + 32..];
        let actual_digest = Sha256::digest(body);
        if actual_digest.as_slice() != stored_digest {
            return None;
        }
        let mut rd = BinReader::new(body);
        if rd.read_str()? != domain_id
            || rd.read_str()? != generation_id
            || rd.read_str()? != TOKENIZER_VERSION
        {
            return None;
        }
        let has_epistemic_layers = rd.read_u8()? != 0;
        let doc_count = rd.read_u32()? as usize;
        if doc_count != expected_docs {
            return None;
        }
        let mut docs = Vec::with_capacity(doc_count);
        for _ in 0..doc_count {
            let entry_id = rd.read_str()?.to_owned();
            let resource_id = rd.read_str()?.to_owned();
            let revision_id = rd.read_str()?.to_owned();
            let local_id = rd.read_str()?.to_owned();
            let byte_start = rd.read_u64()?;
            let dl = rd.read_u32()?;
            let family = parse_family_str(rd.read_str()?)?;
            let access_tier = parse_access_str(rd.read_str()?)?;
            let branch_id = rd.read_opt_str()?;
            let epistemic_layer = rd.read_opt_str()?;
            let holder_id = rd.read_opt_str()?;
            let disclosure_ordinal = rd.read_opt_i64()?;
            let owner_principal_id = rd.read_str()?.to_owned();
            let temporal_min = rd.read_opt_i64()?;
            let temporal_max = rd.read_opt_i64()?;
            docs.push(IndexedDocMeta {
                entry_id,
                resource_id,
                revision_id,
                local_id,
                byte_start,
                dl,
                family,
                access_tier,
                branch_id,
                epistemic_layer,
                holder_id,
                disclosure_ordinal,
                owner_principal_id,
                temporal_min,
                temporal_max,
            });
        }
        let posting_count = rd.read_u32()? as usize;
        let mut postings_data = Vec::with_capacity(posting_count);
        for _ in 0..posting_count {
            postings_data.push(Posting {
                doc_id: rd.read_u32()?,
                tf_ctx: rd.read_u32()?,
                tf_body: rd.read_u32()?,
            });
        }
        let term_count = rd.read_u32()? as usize;
        let mut terms = HashMap::with_capacity(term_count);
        for _ in 0..term_count {
            let term = rd.read_str()?.to_owned();
            let off = rd.read_u32()?;
            let len = rd.read_u32()?;
            if (off as usize).saturating_add(len as usize) > postings_data.len() {
                return None;
            }
            terms.insert(term, (off, len));
        }
        if !rd.is_eof() {
            return None;
        }
        Some(Self {
            docs,
            postings_data,
            terms,
            has_epistemic_layers,
        })
    }
}

fn parse_access_str(s: &str) -> Option<AccessTier> {
    match s {
        "private" => Some(AccessTier::Private),
        "domain_shared" => Some(AccessTier::DomainShared),
        "sealed" => Some(AccessTier::Sealed),
        _ => None,
    }
}

#[inline]
fn write_u32(buf: &mut Vec<u8>, v: u32) {
    buf.extend_from_slice(&v.to_le_bytes());
}
#[inline]
fn write_u64(buf: &mut Vec<u8>, v: u64) {
    buf.extend_from_slice(&v.to_le_bytes());
}
#[inline]
fn write_str(buf: &mut Vec<u8>, s: &str) {
    write_u32(buf, s.len() as u32);
    buf.extend_from_slice(s.as_bytes());
}
#[inline]
fn write_opt_str(buf: &mut Vec<u8>, s: Option<&str>) {
    match s {
        Some(v) => {
            buf.push(1);
            write_str(buf, v);
        }
        None => buf.push(0),
    }
}
#[inline]
fn write_opt_i64(buf: &mut Vec<u8>, v: Option<i64>) {
    match v {
        Some(x) => {
            buf.push(1);
            buf.extend_from_slice(&x.to_le_bytes());
        }
        None => buf.push(0),
    }
}

struct BinReader<'a> {
    data: &'a [u8],
    pos: usize,
}
impl<'a> BinReader<'a> {
    fn new(data: &'a [u8]) -> Self {
        Self { data, pos: 0 }
    }
    fn is_eof(&self) -> bool {
        self.pos == self.data.len()
    }
    fn read_u8(&mut self) -> Option<u8> {
        let b = *self.data.get(self.pos)?;
        self.pos += 1;
        Some(b)
    }
    fn read_u32(&mut self) -> Option<u32> {
        let slice = self.data.get(self.pos..self.pos + 4)?;
        self.pos += 4;
        Some(u32::from_le_bytes(slice.try_into().ok()?))
    }
    fn read_u64(&mut self) -> Option<u64> {
        let slice = self.data.get(self.pos..self.pos + 8)?;
        self.pos += 8;
        Some(u64::from_le_bytes(slice.try_into().ok()?))
    }
    fn read_i64(&mut self) -> Option<i64> {
        let slice = self.data.get(self.pos..self.pos + 8)?;
        self.pos += 8;
        Some(i64::from_le_bytes(slice.try_into().ok()?))
    }
    fn read_str(&mut self) -> Option<&'a str> {
        let len = self.read_u32()? as usize;
        let slice = self.data.get(self.pos..self.pos + len)?;
        self.pos += len;
        std::str::from_utf8(slice).ok()
    }
    fn read_opt_str(&mut self) -> Option<Option<String>> {
        match self.read_u8()? {
            0 => Some(None),
            1 => Some(Some(self.read_str()?.to_owned())),
            _ => None,
        }
    }
    fn read_opt_i64(&mut self) -> Option<Option<i64>> {
        match self.read_u8()? {
            0 => Some(None),
            1 => Some(Some(self.read_i64()?)),
            _ => None,
        }
    }
}

fn parse_family_str(s: &str) -> Option<Family> {
    match s {
        "governance" => Some(Family::Governance),
        "source" => Some(Family::Source),
        "identity" => Some(Family::Identity),
        "observation" => Some(Family::Observation),
        "epistemic" => Some(Family::Epistemic),
        "evidential" => Some(Family::Evidential),
        "temporal" => Some(Family::Temporal),
        "experiential" => Some(Family::Experiential),
        "functional" => Some(Family::Functional),
        "organizational" => Some(Family::Organizational),
        "computational" => Some(Family::Computational),
        "operational" => Some(Family::Operational),
        "scientific" => Some(Family::Scientific),
        "collaborative" => Some(Family::Collaborative),
        "narrative" => Some(Family::Narrative),
        "spatial" => Some(Family::Spatial),
        "custodial" => Some(Family::Custodial),
        "continuity" => Some(Family::Continuity),
        _ => None,
    }
}

#[derive(Clone)]
struct CachedEligibility {
    data_version: i64,
    local_changes: u64,
    role: MemberRole,
    bitset: Arc<Vec<u64>>,
    eligible_count: usize,
    total_dl: usize,
}

#[derive(Clone, Eq, Hash, PartialEq)]
struct GenCacheKey {
    db_key: String,
    domain_id: String,
    generation_id: String,
}

#[derive(Clone, Eq, Hash, PartialEq)]
struct EligCacheKey {
    db_key: String,
    domain_id: String,
    generation_id: String,
    principal_id: String,
    allow_non_current: bool,
}

struct ProcessLexicalCache {
    generations: HashMap<GenCacheKey, Arc<GenerationInvertedIndex>>,
    eligibility: HashMap<EligCacheKey, CachedEligibility>,
}

fn cache() -> &'static Mutex<ProcessLexicalCache> {
    static CACHE: OnceLock<Mutex<ProcessLexicalCache>> = OnceLock::new();
    CACHE.get_or_init(|| {
        Mutex::new(ProcessLexicalCache {
            generations: HashMap::new(),
            eligibility: HashMap::new(),
        })
    })
}

fn canonical_db_key(path: &Path) -> String {
    fs::canonicalize(path)
        .unwrap_or_else(|_| path.to_path_buf())
        .to_string_lossy()
        .into_owned()
}

fn sidecar_path(db_path: &Path, domain_id: &str, generation_id: &str, entry_count: usize) -> Option<PathBuf> {
    let parent = db_path.parent()?;
    if parent.as_os_str().is_empty() {
        return None;
    }
    let db_name = db_path.file_name()?.to_string_lossy();
    let mut h = Sha256::new();
    h.update(db_name.as_bytes());
    h.update(b"|");
    h.update(domain_id.as_bytes());
    h.update(b"|");
    h.update(generation_id.as_bytes());
    h.update(b"|");
    h.update(entry_count.to_string().as_bytes());
    h.update(b"|");
    h.update(TOKENIZER_VERSION.as_bytes());
    let digest = format!("{:x}", h.finalize());
    Some(
        parent
            .join(".orraenix-lex-cache")
            .join(format!("v2-{}.lexidx", &digest[..32])),
    )
}

fn get_or_build_generation_index(
    db: &Database,
    actor: &RequestActor,
    domain_id: &str,
    generation_id: &str,
    expected_entry_count: usize,
) -> Result<Arc<GenerationInvertedIndex>, RecallError> {
    let db_key = canonical_db_key(db.path());
    let key = GenCacheKey {
        db_key,
        domain_id: domain_id.to_owned(),
        generation_id: generation_id.to_owned(),
    };
    if let Ok(guard) = cache().lock()
        && let Some(idx) = guard.generations.get(&key)
        && idx.docs.len() == expected_entry_count
    {
        return Ok(Arc::clone(idx));
    }

    let sc_path = sidecar_path(db.path(), domain_id, generation_id, expected_entry_count);
    let built = if let Some(ref p) = sc_path
        && expected_entry_count >= MIN_DOCS_FOR_SIDECAR
        && let Some(loaded) =
            GenerationInvertedIndex::load_sidecar(p, domain_id, generation_id, expected_entry_count)
    {
        loaded
    } else {
        let raw_docs =
            db.load_contextual_generation_for_indexing(actor, domain_id, generation_id)?;
        let idx = GenerationInvertedIndex::from_docs(domain_id, generation_id, raw_docs);
        if let Some(ref p) = sc_path {
            idx.save_sidecar(p, domain_id, generation_id);
        }
        idx
    };

    let arc = Arc::new(built);
    if let Ok(mut guard) = cache().lock() {
        if guard.generations.len() >= MAX_CACHED_GENERATIONS {
            guard.generations.clear();
            guard.eligibility.clear();
        }
        guard.generations.insert(key, Arc::clone(&arc));
    }
    Ok(arc)
}

fn get_or_refresh_eligibility(
    db: &Database,
    actor: &RequestActor,
    domain_id: &str,
    generation_id: &str,
    allow_non_current: bool,
    index: &GenerationInvertedIndex,
) -> Result<CachedEligibility, RecallError> {
    let data_version = db.data_version()?;
    let local_changes = db.local_changes();
    let key = EligCacheKey {
        db_key: canonical_db_key(db.path()),
        domain_id: domain_id.to_owned(),
        generation_id: generation_id.to_owned(),
        principal_id: actor.principal_id.clone(),
        allow_non_current,
    };
    if let Ok(guard) = cache().lock()
        && let Some(cached) = guard.eligibility.get(&key)
        && cached.data_version == data_version
        && cached.local_changes == local_changes
    {
        return Ok(cached.clone());
    }

    let (role, authorized_heads) = db.query_authorized_domain_heads(actor, domain_id)?;
    let is_custodian = role == MemberRole::Custodian;
    let n_words = index.docs.len().div_ceil(64);
    let mut bitset = vec![0u64; n_words];
    let mut eligible_count = 0usize;
    let mut total_dl = 0usize;
    for (doc_idx, meta) in index.docs.iter().enumerate() {
        let entry_allowed = match meta.access_tier {
            AccessTier::DomainShared => true,
            AccessTier::Private => meta.owner_principal_id == actor.principal_id,
            AccessTier::Sealed => is_custodian,
        };
        if !entry_allowed {
            continue;
        }
        let Some(cur_rev) = authorized_heads.get(&meta.resource_id) else {
            continue;
        };
        if !allow_non_current && cur_rev != &meta.revision_id {
            continue;
        }
        bitset[doc_idx >> 6] |= 1u64 << (doc_idx & 63);
        eligible_count += 1;
        total_dl += meta.dl as usize;
        if eligible_count >= 50_000 {
            break;
        }
    }
    let entry = CachedEligibility {
        data_version,
        local_changes,
        role,
        bitset: Arc::new(bitset),
        eligible_count,
        total_dl,
    };
    if let Ok(mut guard) = cache().lock() {
        if guard.eligibility.len() >= MAX_CACHED_ELIGIBILITY_SETS {
            guard.eligibility.clear();
        }
        guard.eligibility.insert(key, entry.clone());
    }
    Ok(entry)
}

#[inline]
fn bit_is_set(bitset: &[u64], doc_id: u32) -> bool {
    let w = (doc_id as usize) >> 6;
    w < bitset.len() && ((bitset[w] >> (doc_id & 63)) & 1) != 0
}

pub struct IndexedLexicalOutcome {
    pub candidates: Vec<RecallCandidate>,
    pub eligible_scanned: usize,
}

#[allow(clippy::too_many_arguments)]
pub fn search_lexical_generation_indexed(
    db: &Database,
    actor: &RequestActor,
    q: &EligibleContextQuery<'_>,
    generation_id: &str,
    expected_entry_count: usize,
    terms: &[String],
    identities: &[String],
    max_hits: usize,
) -> Result<IndexedLexicalOutcome, RecallError> {
    let index =
        get_or_build_generation_index(db, actor, q.domain_id, generation_id, expected_entry_count)?;
    let base_elig = get_or_refresh_eligibility(
        db,
        actor,
        q.domain_id,
        generation_id,
        q.allow_non_current,
        &index,
    )?;

    // Build final deduplicated query_terms identical to score_bm25f.
    let mut query_terms: Vec<String> = Vec::with_capacity(terms.len());
    for t in terms {
        if !query_terms.contains(t) {
            query_terms.push(t.clone());
        }
    }
    for id in identities {
        for t in tokenize_lower(id) {
            if !query_terms.contains(&t) {
                query_terms.push(t);
            }
        }
    }

    // Apply query-scoped filters (branch, family, temporal, epistemic/disclosure) on top of
    // live ACL bitset so df, n, and avg_dl match query_eligible_contextual_entries + score_bm25f
    // bit-for-bit.
    let needs_query_filter = q.branch_id.is_some()
        || !q.families.is_empty()
        || q.holder_id.is_some()
        || q.max_disclosure_ordinal.is_some()
        || q.temporal_min.is_some()
        || q.temporal_max.is_some()
        || index.has_epistemic_layers;

    let owned_filtered_bits: Option<Vec<u64>>;
    let (elig_bits, elig_n, total_dl): (&[u64], usize, usize) = if !needs_query_filter {
        (
            base_elig.bitset.as_slice(),
            base_elig.eligible_count,
            base_elig.total_dl,
        )
    } else {
        let mut bits = vec![0u64; base_elig.bitset.len()];
        let mut n = 0usize;
        let mut dl_sum = 0usize;
        for (doc_idx, meta) in index.docs.iter().enumerate() {
            let doc_id = doc_idx as u32;
            if !bit_is_set(&base_elig.bitset, doc_id) {
                continue;
            }
            if let Some(req_b) = q.branch_id
                && meta.branch_id.as_deref() != Some(req_b)
            {
                continue;
            }
            if !passes_perspective_and_temporal_eligibility(
                meta.family,
                meta.epistemic_layer.as_deref(),
                meta.holder_id.as_deref(),
                meta.disclosure_ordinal,
                &meta.owner_principal_id,
                meta.temporal_min,
                meta.temporal_max,
                base_elig.role,
                actor,
                q,
            ) {
                continue;
            }
            bits[doc_idx >> 6] |= 1u64 << (doc_idx & 63);
            n += 1;
            dl_sum += meta.dl as usize;
        }
        owned_filtered_bits = Some(bits);
        (owned_filtered_bits.as_deref().unwrap(), n, dl_sum)
    };

    if elig_n == 0 {
        return Ok(IndexedLexicalOutcome {
            candidates: Vec::new(),
            eligible_scanned: 0,
        });
    }

    if query_terms.is_empty() {
        let entries = db.query_eligible_contextual_entries(actor, q)?;
        let eligible_scanned = entries.len();
        let candidates = crate::organs::score_bm25f(&entries, &[], &[], max_hits);
        return Ok(IndexedLexicalOutcome {
            candidates,
            eligible_scanned,
        });
    }

    let n = elig_n as f64;
    let avg_dl = (total_dl as f64 / n).max(1.0);
    const K1: f64 = 1.2;
    const B: f64 = 0.75;

    // Accumulate exact BM25F scores touching ONLY posting lists for query_terms.
    let mut scores: HashMap<u32, f64> = HashMap::new();
    for term in &query_terms {
        let Some(&(start, len)) = index.terms.get(term.as_str()) else {
            continue;
        };
        let slice = &index.postings_data[start as usize..(start + len) as usize];
        // Pass 1: exact eligible document frequency df for this term.
        let mut df = 0usize;
        for p in slice {
            if bit_is_set(elig_bits, p.doc_id) {
                df += 1;
            }
        }
        if df == 0 {
            continue;
        }
        let doc_freq = df as f64;
        let idf = ((n - doc_freq + 0.5) / (doc_freq + 0.5) + 1.0).ln();
        // Pass 2: exact BM25F contribution for each eligible posting.
        for p in slice {
            if !bit_is_set(elig_bits, p.doc_id) {
                continue;
            }
            let tf = (p.tf_ctx as f64) * 2.0 + (p.tf_body as f64);
            if tf <= 0.0 {
                continue;
            }
            let dl_f = index.docs[p.doc_id as usize].dl as f64;
            let norm = tf * (K1 + 1.0) / (tf + K1 * (1.0 - B + B * dl_f / avg_dl));
            *scores.entry(p.doc_id).or_insert(0.0) += idf * norm;
        }
    }

    let mut scored: Vec<(u32, f64)> = scores.into_iter().filter(|&(_, s)| s > 0.0).collect();
    scored.sort_by(|a, b| {
        b.1.total_cmp(&a.1)
            .then_with(|| index.docs[a.0 as usize].local_id.cmp(&index.docs[b.0 as usize].local_id))
            .then_with(|| index.docs[a.0 as usize].byte_start.cmp(&index.docs[b.0 as usize].byte_start))
    });
    scored.truncate(max_hits);

    if scored.is_empty() {
        return Ok(IndexedLexicalOutcome {
            candidates: Vec::new(),
            eligible_scanned: elig_n,
        });
    }

    let top_ids: Vec<String> = scored
        .iter()
        .map(|&(doc_id, _)| index.docs[doc_id as usize].entry_id.clone())
        .collect();
    let fetched =
        db.fetch_contextual_entries_by_ids(actor, q.domain_id, generation_id, &top_ids)?;
    let mut by_id: HashMap<String, StoredContextualEntry> = fetched
        .into_iter()
        .map(|e| (e.entry_id.clone(), e))
        .collect();

    let mut candidates = Vec::with_capacity(scored.len());
    for (doc_id, score) in scored {
        let eid = &index.docs[doc_id as usize].entry_id;
        if let Some(entry) = by_id.remove(eid.as_str()) {
            let rank = candidates.len() + 1;
            candidates.push(candidate_from_contextual(
                entry,
                AcquisitionOrgan::ContextualLexical,
                score,
                rank,
                format!("Contextual BM25F score={score:.4}"),
            ));
        }
    }

    Ok(IndexedLexicalOutcome {
        candidates,
        eligible_scanned: elig_n,
    })
}

/// Clears the process-wide lexical index & eligibility cache (useful in tests).
pub fn clear_process_cache_for_tests() {
    if let Ok(mut guard) = cache().lock() {
        guard.generations.clear();
        guard.eligibility.clear();
    }
}
