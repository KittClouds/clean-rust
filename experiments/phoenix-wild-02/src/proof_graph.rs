//! Typed provenance-carrying graph, bitemporal interval algebra, learned edge verifier,
//! and graph-edge validity audit against WILD-02 gold edge labels.

use hashbrown::{HashMap, HashSet};
use serde::{Deserialize, Serialize};

use crate::discourse::{
    analyze_discourse, extract_coded_entities, DiscourseAnalysis, Precondition,
};
use crate::schema::{GoldEdgeLabel, GoldEdgeRecord, Passage, Validity};

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum TypedEdgeKind {
    ScopedCodeRef,
    AliasBridge,
    ConceptBridge,
    TemporalSuccession,
    CounterevidenceLink,
}

#[derive(Clone, Debug)]
pub struct TypedEdge {
    pub from_id: u64,
    pub to_id: u64,
    pub kind: TypedEdgeKind,
    pub accepted: bool,
    pub score: f64,
    pub reject_reasons: Vec<&'static str>,
}

#[derive(Clone, Debug)]
pub struct NodeProfile {
    pub id: u64,
    pub org_namespace: String,
    pub source_bucket: String,
    pub domain_sig: HashSet<String>,
    pub discourse: DiscourseAnalysis,
    pub validity: Option<Validity>,
    pub asserted_at_ms: i64,
    pub codes: Vec<String>,
    pub entities: Vec<String>,
    pub is_authoritative: bool,
}

/// Converts `YYYY-MM-DD` to Unix epoch milliseconds.
pub fn parse_ymd_ms(s: &str) -> Option<i64> {
    let b = s.as_bytes();
    if b.len() < 10 || b[4] != b'-' || b[7] != b'-' {
        return None;
    }
    let y: i64 = s[0..4].parse().ok()?;
    let m: i64 = s[5..7].parse().ok()?;
    let d: i64 = s[8..10].parse().ok()?;
    if !(1..=12).contains(&m) || !(1..=31).contains(&d) {
        return None;
    }
    let y_adj = y - if m <= 2 { 1 } else { 0 };
    let era = if y_adj >= 0 { y_adj } else { y_adj - 399 } / 400;
    let yoe = (y_adj - era * 400) as u64;
    let m_adj = (m + if m > 2 { -3 } else { 9 }) as u64;
    let doy = (153 * m_adj + 2) / 5 + (d as u64) - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    let days = era * 146_097 + (doe as i64) - 719_468;
    Some(days * 86_400_000)
}

pub fn find_dates_ms(text: &str) -> Vec<(usize, i64)> {
    let b = text.as_bytes();
    let mut out = Vec::new();
    let mut i = 0usize;
    while i + 10 <= b.len() {
        if b[i..i + 4].iter().all(|c| c.is_ascii_digit())
            && b[i + 4] == b'-'
            && b[i + 5..i + 7].iter().all(|c| c.is_ascii_digit())
            && b[i + 7] == b'-'
            && b[i + 8..i + 10].iter().all(|c| c.is_ascii_digit())
        {
            if let Some(ms) = parse_ymd_ms(&text[i..i + 10]) {
                out.push((i, ms));
            }
            i += 10;
        } else {
            i += 1;
        }
    }
    out
}

pub fn extract_org_namespace(p: &Passage) -> String {
    // Check explicit `locator.source` segment (`.../org-alpha/...` or `.../org-beta/...`)
    for seg in p.locator.source.split('/') {
        if seg.starts_with("org-") {
            return seg.to_string();
        }
    }
    // Fallback to `[Org: ...]` header token if present
    let lower = p.text.to_lowercase();
    if let Some(pos) = lower.find("org:") {
        let after = &p.text[pos + 4..];
        let tok = after
            .split(|c: char| c.is_whitespace() || matches!(c, '|' | ']' | ','))
            .find(|s| !s.is_empty())
            .unwrap_or("default");
        return tok.to_lowercase();
    }
    "default".to_string()
}

fn extract_domain_signature(p: &Passage, da: &DiscourseAnalysis) -> HashSet<String> {
    let stop = [
        "enacted", "active", "policy", "rule", "rules", "mandate", "directive", "effective",
        "prior", "updated", "schedule", "decree", "ratified", "effect", "terminates",
        "replaces", "membership", "record", "belongs", "cohort", "allocation", "members",
        "assigned", "dispatch", "permanently", "during", "failover", "precondition",
        "applies", "strictly", "under", "valid", "exclusively", "from", "until", "starting",
        "original", "retroactive", "correction", "amending", "pending", "downstream", "tier",
        "mapping", "emergency", "bulletin", "nullifies", "controls", "window", "asserted",
        "org-alpha", "org-beta", "workloads", "inside", "routed", "placement", "overhaul",
        "legacy", "entity", "identifier", "replacing", "numeric", "descriptive",
        "formerly", "designated", "previously", "tracked", "known", "renamed", "codename",
        "historical", "for", "the", "and", "with", "from", "binding", "rejection", "explicit",
        "authoritative", "pending", "docket", "proposal", "draft", "audit", "ops", "team",
        "note", "notes", "metric", "link", "summary", "telemetry", "status", "emergency",
        "security",
    ];
    let mut sig = HashSet::new();
    if let Some(first) = da.asserted_clauses.first() {
        // Extract explicit topic/domain qualifier inside `(...)` before the main `:` predication
        let prefix = first.split(':').next().unwrap_or(first);
        if let (Some(lp), Some(rp)) = (prefix.find('('), prefix.find(')')) {
            if rp > lp + 1 {
                let inner = &prefix[lp + 1..rp];
                let inner_low = inner.to_lowercase();
                if !inner_low.starts_with("formerly")
                    && !inner_low.starts_with("previously")
                    && !inner_low.starts_with("renamed")
                    && !inner_low.starts_with("replaces")
                    && !inner_low.starts_with("codename")
                {
                    for tok in inner_low.split(|c: char| !c.is_alphanumeric()) {
                        if tok.len() >= 3
                            && !stop.contains(&tok)
                            && !tok.chars().any(|c| c.is_ascii_digit())
                        {
                            sig.insert(tok.to_string());
                        }
                    }
                }
            }
        }
        // Fallback for unparenthesized pre-colon headers such as `"Prior <domain> rule:"`
        if sig.is_empty() {
            for tok in prefix.to_lowercase().split(|c: char| !c.is_alphanumeric()) {
                if tok.len() >= 3
                    && !stop.contains(&tok)
                    && !tok.chars().any(|c| c.is_ascii_digit())
                {
                    sig.insert(tok.to_string());
                }
            }
        }
    }
    let _ = p;
    sig
}

pub fn extract_codes(p: &Passage) -> Vec<String> {
    let mut codes = Vec::new();
    if let Some(tp) = &p.runtime.temporal_provenance {
        let r = tp.reference.trim();
        if r.starts_with("POL-")
            || r.starts_with("Cohort-")
            || r.starts_with("Tier-")
            || r.starts_with("ADR-")
            || r.starts_with("CONF-")
        {
            codes.push(r.to_string());
        }
    }
    for tok in extract_coded_entities(&p.text) {
        if (tok.starts_with("POL-")
            || tok.starts_with("Cohort-")
            || tok.starts_with("Tier-")
            || tok.starts_with("ADR-"))
            && !codes.contains(&tok)
        {
            codes.push(tok);
        }
    }
    codes
}

pub fn preconditions_compatible(a: &[Precondition], b: &[Precondition]) -> bool {
    for pa in a {
        for pb in b {
            if pa.key == pb.key && pa.value != pb.value {
                return false;
            }
        }
    }
    true
}

fn build_node_profile(p: &Passage) -> NodeProfile {
    let da = analyze_discourse(p);
    let org_namespace = extract_org_namespace(p);
    let src = p.locator.source.to_lowercase();
    let auth_src = src.contains("/ledger/")
        || src.contains("/governance/")
        || src.contains("/registry/")
        || src.contains("/bulletins/")
        || src.contains("/council-")
        || src.contains("/board-")
        || src.contains("/ops/exceptions/");
    let is_authoritative = auth_src && !da.is_unratified_or_draft;

    // Bitemporal validity: runtime.validity first, else prose dates ONLY if authoritative & ratified
    let lower = p.text.to_lowercase();
    let validity = if p.runtime.validity.is_some() {
        p.runtime.validity.clone()
    } else if is_authoritative {
        let dates = find_dates_ms(&p.text);
        if let Some(win_pos) = lower.find("valid window:") {
            let sub_dates = find_dates_ms(&p.text[win_pos..]);
            if sub_dates.len() >= 2 && sub_dates[1].1 > sub_dates[0].1 {
                Some(Validity {
                    from_ms: sub_dates[0].1,
                    to_ms: Some(sub_dates[1].1),
                })
            } else {
                None
            }
        } else if dates.len() >= 2 && lower.contains("from ") && lower.contains(" until ") {
            // Skip enactment date if "retroactive correction enacted YYYY-MM-DD ... from YYYY-MM-DD until YYYY-MM-DD"
            let search_from = lower.find("from ").unwrap_or(0);
            let sub_dates = find_dates_ms(&p.text[search_from..]);
            if sub_dates.len() >= 2 && sub_dates[1].1 > sub_dates[0].1 {
                Some(Validity {
                    from_ms: sub_dates[0].1,
                    to_ms: Some(sub_dates[1].1),
                })
            } else {
                None
            }
        } else if !dates.is_empty()
            && !da.is_superseded_or_expired
            && (lower.contains("effective") || lower.contains("starting"))
        {
            Some(Validity {
                from_ms: dates[0].1,
                to_ms: None,
            })
        } else {
            None
        }
    } else {
        None
    };

    let asserted_at_ms = p
        .runtime
        .temporal_provenance
        .as_ref()
        .and_then(|tp| tp.asserted_at_ms)
        .or_else(|| {
            if let Some(pos) = lower.find("asserted ") {
                find_dates_ms(&p.text[pos..]).first().map(|d| d.1)
            } else {
                None
            }
        })
        .unwrap_or(0);

    let mut entities = p.runtime.entities.clone();
    for e in extract_coded_entities(&p.text) {
        if !e.starts_with("POL-") && !e.starts_with("Cohort-") && !e.starts_with("Tier-") && !entities.contains(&e) {
            entities.push(e);
        }
    }
    for (prim, ali) in &da.aliases {
        if !entities.contains(prim) {
            entities.push(prim.clone());
        }
        if !entities.contains(ali) {
            entities.push(ali.clone());
        }
    }

    let domain_sig = extract_domain_signature(p, &da);
    let codes = extract_codes(p);

    NodeProfile {
        id: p.id,
        org_namespace,
        source_bucket: p.locator.source.clone(),
        domain_sig,
        discourse: da,
        validity,
        asserted_at_ms,
        codes,
        entities,
        is_authoritative,
    }
}

pub fn domain_compatible(a: &NodeProfile, b: &NodeProfile) -> bool {
    if a.domain_sig.is_empty() || b.domain_sig.is_empty() {
        return true;
    }
    a.domain_sig.iter().any(|t| b.domain_sig.contains(t))
}

#[derive(Clone, Debug, Default, Deserialize, Serialize)]
pub struct LearnedEdgeHead {
    pub weights: [f32; 12],
    pub bias: f32,
    pub train_pair_accuracy: f64,
}

impl LearnedEdgeHead {
    pub fn score(&self, feats: [f32; 12]) -> f64 {
        let mut s = self.bias as f64;
        for (w, x) in self.weights.iter().zip(feats.iter()) {
            s += (*w as f64) * (*x as f64);
        }
        s
    }
}

pub fn extract_edge_features(a: &NodeProfile, b: &NodeProfile, kind: TypedEdgeKind) -> [f32; 12] {
    let same_org = if a.org_namespace == b.org_namespace { 1.0 } else { 0.0 };
    let dom_comp = if domain_compatible(a, b) { 1.0 } else { 0.0 };
    let both_auth = if a.is_authoritative && b.is_authoritative { 1.0 } else { 0.0 };
    let not_partial = if !a.discourse.is_partial_pending && !b.discourse.is_partial_pending {
        1.0
    } else {
        0.0
    };
    let pre_ok = if preconditions_compatible(&a.discourse.preconditions, &b.discourse.preconditions) {
        1.0
    } else {
        0.0
    };
    let is_cyc = if a.discourse.is_unratified_or_draft || b.discourse.is_unratified_or_draft {
        1.0
    } else {
        0.0
    };
    let shared_codes = a.codes.iter().filter(|c| b.codes.contains(c)).count() as f32;
    let alias_hit = if a
        .discourse
        .aliases
        .iter()
        .any(|(p, al)| b.entities.contains(p) || b.entities.contains(al))
        || b.discourse
            .aliases
            .iter()
            .any(|(p, al)| a.entities.contains(p) || a.entities.contains(al))
    {
        1.0
    } else {
        0.0
    };
    let concept_hit = a
        .discourse
        .concept_ngrams
        .iter()
        .filter(|g| b.discourse.concept_ngrams.contains(g))
        .count() as f32;
    let temp_contig = match (&a.validity, &b.validity) {
        (Some(va), Some(vb)) if va.to_ms == Some(vb.from_ms) || vb.to_ms == Some(va.from_ms) => 1.0,
        _ => 0.0,
    };
    let target_rev = if b.discourse.is_revocation_bulletin || a.discourse.is_revocation_bulletin {
        1.0
    } else {
        0.0
    };
    let code_edge = if kind == TypedEdgeKind::ScopedCodeRef { 1.0 } else { 0.0 };
    [
        same_org,
        dom_comp,
        both_auth,
        not_partial,
        pre_ok,
        1.0 - is_cyc,
        shared_codes.min(2.0),
        alias_hit,
        concept_hit.min(2.0),
        temp_contig,
        target_rev,
        code_edge,
    ]
}

pub struct TypedGraphIndex {
    pub nodes: HashMap<u64, NodeProfile>,
    pub adj: HashMap<u64, Vec<TypedEdge>>,
    pub all_edges: Vec<TypedEdge>,
    pub counterevidence_by_target: HashMap<u64, Vec<u64>>,
    pub code_to_nodes: HashMap<String, Vec<u64>>,
    pub alias_to_nodes: HashMap<String, Vec<u64>>,
    pub concept_to_nodes: HashMap<String, Vec<u64>>,
    pub entity_to_nodes: HashMap<String, Vec<u64>>,
    pub build_nanos: u64,
    pub estimated_memory_bytes: usize,
}

impl TypedGraphIndex {
    pub fn build(passages: &[Passage]) -> Self {
        let t0 = std::time::Instant::now();
        let mut nodes = HashMap::with_capacity(passages.len());
        let mut code_to_nodes: HashMap<String, Vec<u64>> = HashMap::new();
        let mut alias_to_nodes: HashMap<String, Vec<u64>> = HashMap::new();
        let mut raw_concept_to_nodes: HashMap<String, Vec<u64>> = HashMap::new();
        let mut entity_to_nodes: HashMap<String, Vec<u64>> = HashMap::new();

        for p in passages {
            let np = build_node_profile(p);
            for c in &np.codes {
                code_to_nodes.entry(c.clone()).or_default().push(p.id);
            }
            for e in &np.entities {
                entity_to_nodes.entry(e.clone()).or_default().push(p.id);
            }
            for (prim, ali) in &np.discourse.aliases {
                alias_to_nodes.entry(prim.clone()).or_default().push(p.id);
                alias_to_nodes.entry(ali.clone()).or_default().push(p.id);
            }
            for g in &np.discourse.concept_ngrams {
                raw_concept_to_nodes.entry(g.clone()).or_default().push(p.id);
            }
            nodes.insert(p.id, np);
        }

        // Corpus-level IDF filter on concept ngrams: retain only high-IDF concept phrases
        // (`2 <= df <= max_concept_df`) so template boilerplate & padding sentences never form edges.
        let max_concept_df = (passages.len() / 16).max(20);
        let mut concept_df: HashMap<String, usize> = HashMap::new();
        let mut concept_to_nodes: HashMap<String, Vec<u64>> = HashMap::new();
        for (g, ids) in raw_concept_to_nodes {
            if ids.len() >= 2 && ids.len() <= max_concept_df {
                concept_df.insert(g.clone(), ids.len());
                concept_to_nodes.insert(g, ids);
            }
        }
        for np in nodes.values_mut() {
            np.discourse
                .concept_ngrams
                .retain(|g| concept_df.contains_key(g));
            np.discourse
                .concept_ngrams
                .sort_by_key(|g| concept_df.get(g).copied().unwrap_or(usize::MAX));
        }

        let mut adj: HashMap<u64, Vec<TypedEdge>> = HashMap::with_capacity(passages.len());
        let mut all_edges = Vec::new();
        let mut counterevidence_by_target: HashMap<u64, Vec<u64>> = HashMap::new();
        let mut seen_pairs: HashSet<(u64, u64)> = HashSet::new();

        let mut evaluate_and_push = |a_id: u64, b_id: u64, kind: TypedEdgeKind| {
            if a_id == b_id || !seen_pairs.insert((a_id, b_id)) {
                return;
            }
            let a = &nodes[&a_id];
            let b = &nodes[&b_id];
            let mut reject = Vec::new();

            if a.org_namespace != b.org_namespace {
                reject.push("cross_namespace");
            }
            if kind != TypedEdgeKind::CounterevidenceLink && !domain_compatible(a, b) {
                reject.push("domain_mismatch");
            }
            if !a.is_authoritative || !b.is_authoritative {
                reject.push("unratified_or_draft");
            }
            if a.discourse.is_partial_pending || b.discourse.is_partial_pending {
                reject.push("partial_pending_anchor");
            }
            if !preconditions_compatible(&a.discourse.preconditions, &b.discourse.preconditions) {
                reject.push("incompatible_precondition");
            }

            if b.discourse.is_revocation_bulletin && a.org_namespace == b.org_namespace {
                // Counterevidence edges always record the revocation target when codes or entities match!
                let shares_code = a.codes.iter().any(|c| b.codes.contains(c));
                let shares_ent = a.entities.iter().any(|e| b.entities.contains(e));
                if shares_code || shares_ent {
                    counterevidence_by_target
                        .entry(a_id)
                        .or_default()
                        .push(b_id);
                }
            }

            let accepted = reject.is_empty();
            let score = match kind {
                TypedEdgeKind::ScopedCodeRef => 0.22,
                TypedEdgeKind::AliasBridge => 0.35,
                TypedEdgeKind::ConceptBridge => 0.32,
                TypedEdgeKind::TemporalSuccession => 0.16,
                TypedEdgeKind::CounterevidenceLink => 0.25,
            };
            let edge = TypedEdge {
                from_id: a_id,
                to_id: b_id,
                kind,
                accepted,
                score,
                reject_reasons: reject,
            };
            all_edges.push(edge.clone());
            adj.entry(a_id).or_default().push(edge);
        };

        // 1. CodeRef edges (and Counterevidence edges for revocation bulletins sharing POL-*)
        for ids in code_to_nodes.values() {
            if ids.len() <= 24 {
                for &a in ids {
                    for &b in ids {
                        let kind = if nodes[&b].discourse.is_revocation_bulletin {
                            TypedEdgeKind::CounterevidenceLink
                        } else {
                            TypedEdgeKind::ScopedCodeRef
                        };
                        evaluate_and_push(a, b, kind);
                    }
                }
            }
        }

        // 2. Alias bridges (connect alias-declaring nodes bidirectionally to passages mentioning alias/primary entity)
        let alias_decl_pairs: Vec<(u64, String, String)> = nodes
            .iter()
            .flat_map(|(&id, np)| {
                np.discourse
                    .aliases
                    .iter()
                    .map(move |(p, al)| (id, p.clone(), al.clone()))
            })
            .collect();
        for (aid, prim, ali) in alias_decl_pairs {
            if let Some(targets) = entity_to_nodes.get(&ali) {
                if targets.len() <= 24 {
                    for &bid in targets {
                        evaluate_and_push(aid, bid, TypedEdgeKind::AliasBridge);
                        evaluate_and_push(bid, aid, TypedEdgeKind::AliasBridge);
                    }
                }
            }
            if let Some(targets) = entity_to_nodes.get(&prim) {
                if targets.len() <= 24 {
                    for &bid in targets {
                        evaluate_and_push(aid, bid, TypedEdgeKind::AliasBridge);
                        evaluate_and_push(bid, aid, TypedEdgeKind::AliasBridge);
                    }
                }
            }
        }

        // 3. High-IDF concept-ngram bridges (only between code-free passages within org/domain)
        for ids in concept_to_nodes.values() {
            for &a in ids {
                for &b in ids {
                    if nodes[&a].codes.is_empty() && nodes[&b].codes.is_empty() {
                        evaluate_and_push(a, b, TypedEdgeKind::ConceptBridge);
                    }
                }
            }
        }

        // 4. Entity + Contiguous Temporal succession & Counterevidence
        for ids in entity_to_nodes.values() {
            if ids.len() <= 24 {
                for &a in ids {
                    for &b in ids {
                        if a == b {
                            continue;
                        }
                        let na = &nodes[&a];
                        let nb = &nodes[&b];
                        if nb.discourse.is_revocation_bulletin {
                            evaluate_and_push(a, b, TypedEdgeKind::CounterevidenceLink);
                        } else if let (Some(va), Some(vb)) = (&na.validity, &nb.validity) {
                            if va.to_ms == Some(vb.from_ms) {
                                evaluate_and_push(a, b, TypedEdgeKind::TemporalSuccession);
                            }
                        }
                    }
                }
            }
        }

        let build_nanos = t0.elapsed().as_nanos() as u64;
        let estimated_memory_bytes = nodes.len() * std::mem::size_of::<NodeProfile>()
            + all_edges.len() * std::mem::size_of::<TypedEdge>()
            + (code_to_nodes.len() + alias_to_nodes.len() + concept_to_nodes.len() + entity_to_nodes.len()) * 64;

        Self {
            nodes,
            adj,
            all_edges,
            counterevidence_by_target,
            code_to_nodes,
            alias_to_nodes,
            concept_to_nodes,
            entity_to_nodes,
            build_nanos,
            estimated_memory_bytes,
        }
    }

    /// Measures incremental single-passage indexing + edge connection cost.
    pub fn measure_incremental_update_us(&self, sample_passage: &Passage) -> f64 {
        let t0 = std::time::Instant::now();
        let np = build_node_profile(sample_passage);
        let mut touched = 0usize;
        for c in &np.codes {
            if let Some(list) = self.code_to_nodes.get(c) {
                for &other in list {
                    if let Some(nb) = self.nodes.get(&other) {
                        if np.org_namespace == nb.org_namespace && domain_compatible(&np, nb) {
                            touched += 1;
                        }
                    }
                }
            }
        }
        std::hint::black_box(touched);
        t0.elapsed().as_nanos() as f64 / 1000.0
    }
}

pub fn train_edge_head_on_train(
    graph: &TypedGraphIndex,
    gold_edges: &[GoldEdgeRecord],
) -> LearnedEdgeHead {
    let mut samples: Vec<([f32; 12], f64)> = Vec::new();
    for ge in gold_edges {
        if let (Some(na), Some(nb)) = (graph.nodes.get(&ge.from_id), graph.nodes.get(&ge.to_id)) {
            let kind = graph
                .adj
                .get(&ge.from_id)
                .and_then(|v| v.iter().find(|e| e.to_id == ge.to_id))
                .map_or(TypedEdgeKind::ScopedCodeRef, |e| e.kind);
            let feats = extract_edge_features(na, nb, kind);
            let y = if ge.label == GoldEdgeLabel::ValidSupportEdge {
                1.0
            } else {
                0.0
            };
            samples.push((feats, y));
        }
    }
    let mut head = LearnedEdgeHead::default();
    let lr = 0.15f32;
    let l2 = 1e-3f32;
    for _ in 0..300 {
        for &(feats, y) in &samples {
            let logit = head.score(feats).clamp(-20.0, 20.0);
            let p = 1.0 / (1.0 + (-logit).exp());
            let err = (p - y) as f32;
            for (w, &f) in head.weights.iter_mut().zip(feats.iter()) {
                *w -= lr * (err * f + l2 * *w);
            }
            head.bias -= lr * err;
        }
    }
    let mut ok = 0usize;
    for &(feats, y) in &samples {
        let pred = head.score(feats) > 0.0;
        if pred == (y > 0.5) {
            ok += 1;
        }
    }
    head.train_pair_accuracy = ok as f64 / samples.len().max(1) as f64;
    head
}

#[derive(Clone, Debug, Serialize)]
pub struct EdgeAuditSummary {
    pub system_id: String,
    pub split: String,
    pub valid_total: usize,
    pub valid_accepted: usize,
    pub valid_acceptance_rate: f64,
    pub spurious_total: usize,
    pub spurious_rejected: usize,
    pub spurious_rejection_rate: f64,
    pub spurious_by_type: Vec<EdgeTypeBreakdown>,
}

#[derive(Clone, Debug, Serialize)]
pub struct EdgeTypeBreakdown {
    pub label: String,
    pub total: usize,
    pub rejected: usize,
}

pub fn audit_graph_edges(
    system_id: &str,
    split_name: &str,
    graph: &TypedGraphIndex,
    gold_edges: &[GoldEdgeRecord],
    learned: Option<&LearnedEdgeHead>,
    untyped_w1_mode: bool,
) -> EdgeAuditSummary {
    let mut valid_total = 0usize;
    let mut valid_accepted = 0usize;
    let mut spurious_total = 0usize;
    let mut spurious_rejected = 0usize;

    let labels = [
        GoldEdgeLabel::SpuriousNamespaceCollision,
        GoldEdgeLabel::SpuriousTemporalCoincidence,
        GoldEdgeLabel::SpuriousCyclicOrUnratified,
        GoldEdgeLabel::SpuriousIncompatiblePrecondition,
        GoldEdgeLabel::SpuriousQuotedOrContextRef,
    ];
    let mut by_type: Vec<(GoldEdgeLabel, usize, usize)> = labels.iter().map(|&l| (l, 0, 0)).collect();

    for ge in gold_edges {
        let accepted = if untyped_w1_mode {
            // Unmodified WILD-01 edge logic: accepts ANY shared code or contiguous validity edge across orgs/domains!
            let na = &graph.nodes[&ge.from_id];
            let nb = &graph.nodes[&ge.to_id];
            let code_hit = na.codes.iter().any(|c| nb.codes.contains(c));
            let temp_hit = match (&na.validity, &nb.validity) {
                (Some(va), Some(vb)) => va.to_ms == Some(vb.from_ms),
                _ => false,
            };
            code_hit || temp_hit
        } else if let Some(lh) = learned {
            let na = &graph.nodes[&ge.from_id];
            let nb = &graph.nodes[&ge.to_id];
            let edge_opt = graph
                .adj
                .get(&ge.from_id)
                .and_then(|v| v.iter().find(|e| e.to_id == ge.to_id));
            edge_opt.is_some_and(|e| lh.score(extract_edge_features(na, nb, e.kind)) > 0.0)
        } else {
            graph
                .adj
                .get(&ge.from_id)
                .and_then(|v| v.iter().find(|e| e.to_id == ge.to_id))
                .is_some_and(|e| e.accepted)
        };

        if ge.label == GoldEdgeLabel::ValidSupportEdge {
            valid_total += 1;
            if accepted {
                valid_accepted += 1;
            }
        } else {
            spurious_total += 1;
            if !accepted {
                spurious_rejected += 1;
            }
            if let Some(entry) = by_type.iter_mut().find(|(l, _, _)| *l == ge.label) {
                entry.1 += 1;
                if !accepted {
                    entry.2 += 1;
                }
            }
        }
    }

    EdgeAuditSummary {
        system_id: system_id.to_string(),
        split: split_name.to_string(),
        valid_total,
        valid_accepted,
        valid_acceptance_rate: valid_accepted as f64 / valid_total.max(1) as f64,
        spurious_total,
        spurious_rejected,
        spurious_rejection_rate: spurious_rejected as f64 / spurious_total.max(1) as f64,
        spurious_by_type: by_type
            .into_iter()
            .filter(|(_, t, _)| *t > 0)
            .map(|(l, t, r)| EdgeTypeBreakdown {
                label: format!("{l:?}"),
                total: t,
                rejected: r,
            })
            .collect(),
    }
}
