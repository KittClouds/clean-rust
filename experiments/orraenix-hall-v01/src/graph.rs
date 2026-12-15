use super::*;
use std::collections::{HashSet, VecDeque};

pub(crate) fn inspect(db: &Database, actor: &RequestActor, r: &RecordRef) -> Outcome<Value> {
    let mut value = out(db.inspect_record(actor, r)?)?;
    if let Some(m) = value.as_object_mut() {
        // Native relation counts may include reference-only targets. The host's graph is stricter.
        m.remove("outgoing_relation_count");
        m.remove("external_reference_count");
        m.remove("authority_history");
    }
    Ok(value)
}

impl Workspace {
    pub(super) fn graph(&self, actor: &RequestActor, args: &Value, r03: bool) -> Outcome<Value> {
        let max = match opt::<usize>(args, "max_nodes")? {
            Some(max) if (1..=96).contains(&max) => max,
            Some(_) => return Err("max_nodes must be 1 to 96".into()),
            None => limit(args, 32, 96)?,
        };
        let max_edges = match opt::<usize>(args, "max_edges")? {
            Some(max_edges) if (1..=384).contains(&max_edges) => max_edges,
            Some(_) => return Err("max_edges must be 1 to 384".into()),
            None => max.saturating_mul(4),
        };
        let direction: String = opt(args, "direction")?.unwrap_or_else(|| "both".into());
        if !matches!(direction.as_str(), "both" | "outgoing" | "incoming") {
            return Err("direction must be both, outgoing, or incoming".into());
        }
        let hops = opt::<usize>(args, "hops")?.unwrap_or(1);
        if hops > 3 {
            return Err("graph depth exceeds 3".into());
        }
        let roots: Vec<RecordRef> = match opt(args, "roots")? {
            Some(roots) => roots,
            None => {
                let mut seeded: Vec<RecordRef> = self
                    .db
                    .list_records(actor, &actor.domain_id, Some(Family::Scientific), None, max)?
                    .into_iter()
                    .map(|r| RecordRef {
                        key: r.key,
                        revision_id: r.revision_id,
                    })
                    .collect();
                if seeded.is_empty() {
                    seeded = self
                        .db
                        .list_relation_seed_records(actor, &actor.domain_id, max)?;
                }
                seeded
            }
        };
        if roots.len() > max {
            return Err("root count exceeds node budget".into());
        }
        let kinds: BTreeSet<String> = opt(args, "kinds")?.unwrap_or_default();
        let mut queue = VecDeque::new();
        let mut nodes = Vec::with_capacity(max);
        let mut seen = HashSet::with_capacity(max);
        let mut edges = Vec::new();
        let mut edge_ids = HashSet::new();
        let mut partial = false;
        let mut examined_edges = 0usize;
        for r in roots {
            self.check_domain(&r.key.domain_id)?;
            let v = inspect(&self.db, actor, &r)?;
            if seen.insert(r.clone()) {
                nodes.push(v);
                queue.push_back((r, 0));
            }
        }
        while let Some((r, depth)) = queue.pop_front() {
            if depth == hops {
                continue;
            }
            let mut links = match direction.as_str() {
                "outgoing" => self.db.relations_from_record(actor, &r)?,
                "incoming" => self.db.relations_to_record(actor, &r)?,
                _ => {
                    let mut links = self.db.relations_from_record(actor, &r)?;
                    links.extend(self.db.relations_to_record(actor, &r)?);
                    links
                }
            };
            if r03 && direction == "both" {
                links.sort_by(|a, b| a.relation_id.cmp(&b.relation_id));
                links.dedup_by(|a, b| a.relation_id == b.relation_id);
            }
            for link in links {
                if r03 {
                    if examined_edges == max_edges {
                        partial = true;
                        break;
                    }
                    examined_edges += 1;
                }
                if !kinds.is_empty() && !kinds.contains(&link.relation_kind) {
                    continue;
                }
                if edge_ids.contains(&link.relation_id) {
                    continue;
                }
                let other = if link.from == r { &link.to } else { &link.from };
                if self.check_domain(&other.key.domain_id).is_err() {
                    continue;
                }
                let Ok(other_info) = inspect(&self.db, actor, other) else {
                    continue;
                };
                if !r03 && edges.len() >= max * 4 {
                    partial = true;
                    break;
                }
                if !seen.contains(other) {
                    if nodes.len() == max {
                        partial = true;
                        continue;
                    }
                    seen.insert(other.clone());
                    nodes.push(other_info);
                    queue.push_back((other.clone(), depth + 1));
                }
                edge_ids.insert(link.relation_id.clone());
                // Persistence certifies that the link was recorded. Its rationale supplies its meaning.
                edges.push(json!({"relation":link,"origin":"recorded"}));
            }
        }
        if r03 {
            Ok(json!({"nodes":nodes,"edges":edges,"truncated":partial,
                "completeness":if partial {"partial_budget_exhausted"} else {"complete"},
                "direction":direction,"depth":hops,"edges_examined":examined_edges,
                "max_edges":max_edges,"max_nodes":max}))
        } else {
            Ok(json!({"nodes":nodes,"edges":edges,"truncated":partial,"depth":hops}))
        }
    }

    pub(super) fn graph_snapshot(&self, args: &Value) -> Outcome<Value> {
        let domains: Vec<String> = arg(args, "domains")?;
        if domains.is_empty()
            || domains.len() > 8
            || domains.iter().collect::<BTreeSet<_>>().len() != domains.len()
        {
            return Err("supply 1 to 8 distinct domains".into());
        }
        for d in &domains {
            self.check_domain(d)?;
            let _ = self.actor(d)?;
        }
        let kinds: Vec<String> = opt(args, "kinds")?.unwrap_or_default();
        let max_nodes = match opt::<usize>(args, "max_nodes")? {
            Some(v) if (1..=16_384).contains(&v) => v,
            Some(_) => return Err("max_nodes must be 1 to 16384".into()),
            None => 16_384,
        };
        let max_edges = match opt::<usize>(args, "max_edges")? {
            Some(v) if (1..=32_768).contains(&v) => v,
            Some(_) => return Err("max_edges must be 1 to 32768".into()),
            None => 32_768,
        };
        let node_offset = opt::<usize>(args, "node_offset")?.unwrap_or(0);
        let check_commit_only = opt::<bool>(args, "check_commit_only")?.unwrap_or(false);
        let known_commit_id: Option<String> = opt(args, "known_commit_id")?;

        if let Some(known) = known_commit_id.as_deref() {
            let head = self.db.query_graph_snapshot(
                &self.config.principal,
                &domains,
                &kinds,
                max_nodes,
                max_edges,
                node_offset,
                true,
            )?;
            if head.generation_commit_id == known {
                return Ok(json!({
                    "schema": "orraenix.graph_snapshot/v1",
                    "unchanged": true,
                    "generation_commit_id": head.generation_commit_id,
                    "domains": head.domains,
                    "semantics": "recorded_relations_not_entailment",
                    "total_authorized_nodes": 0,
                    "total_authorized_edges": 0,
                    "node_offset": node_offset,
                    "truncated": false,
                    "families": [],
                    "record_kinds": [],
                    "lifecycles": [],
                    "access_tiers": [],
                    "relation_kinds": [],
                    "commit_ids": [],
                    "nodes": [],
                    "edges": []
                }));
            }
        }

        let snap = self.db.query_graph_snapshot(
            &self.config.principal,
            &domains,
            &kinds,
            max_nodes,
            max_edges,
            node_offset,
            check_commit_only,
        )?;

        let mut dom_tbl: Vec<String> = snap.domains.clone();
        let mut dom_idx: std::collections::HashMap<String, usize> = dom_tbl
            .iter()
            .enumerate()
            .map(|(i, s)| (s.clone(), i))
            .collect();
        let intern = |tbl: &mut Vec<String>,
                          map: &mut std::collections::HashMap<String, usize>,
                          val: &str|
         -> usize {
            if let Some(&i) = map.get(val) {
                i
            } else {
                let i = tbl.len();
                tbl.push(val.to_owned());
                map.insert(val.to_owned(), i);
                i
            }
        };

        let mut fam_tbl = Vec::new();
        let mut fam_map = std::collections::HashMap::new();
        let mut rkind_tbl = Vec::new();
        let mut rkind_map = std::collections::HashMap::new();
        let mut lc_tbl = Vec::new();
        let mut lc_map = std::collections::HashMap::new();
        let mut tier_tbl = Vec::new();
        let mut tier_map = std::collections::HashMap::new();
        let mut relkind_tbl = Vec::new();
        let mut relkind_map = std::collections::HashMap::new();
        let mut commit_tbl = Vec::new();
        let mut commit_map = std::collections::HashMap::new();

        let mut nodes_out = Vec::with_capacity(snap.nodes.len());
        for n in &snap.nodes {
            let d = intern(&mut dom_tbl, &mut dom_idx, &n.domain_id);
            let f = intern(&mut fam_tbl, &mut fam_map, n.family.as_str());
            let rk = intern(&mut rkind_tbl, &mut rkind_map, &n.record_kind);
            let lc = intern(&mut lc_tbl, &mut lc_map, n.lifecycle.as_str());
            let tr = intern(&mut tier_tbl, &mut tier_map, n.access_tier.as_str());
            nodes_out.push(json!([
                d,
                n.local_id,
                n.revision_id,
                n.is_current,
                f,
                rk,
                lc,
                tr,
                n.title,
                n.payload_digest,
                n.payload_length
            ]));
        }

        let mut edges_out = Vec::with_capacity(snap.edges.len());
        for e in &snap.edges {
            let rk = intern(&mut relkind_tbl, &mut relkind_map, &e.relation_kind);
            let cm = intern(&mut commit_tbl, &mut commit_map, &e.created_commit_id);
            edges_out.push(json!([
                e.from_idx,
                e.to_idx,
                rk,
                e.relation_id,
                e.rationale,
                cm
            ]));
        }

        Ok(json!({
            "schema": "orraenix.graph_snapshot/v1",
            "unchanged": false,
            "generation_commit_id": snap.generation_commit_id,
            "domains": dom_tbl,
            "semantics": "recorded_relations_not_entailment",
            "total_authorized_nodes": snap.total_authorized_nodes,
            "total_authorized_edges": snap.total_authorized_edges,
            "node_offset": snap.node_offset,
            "truncated": snap.truncated,
            "families": fam_tbl,
            "record_kinds": rkind_tbl,
            "lifecycles": lc_tbl,
            "access_tiers": tier_tbl,
            "relation_kinds": relkind_tbl,
            "commit_ids": commit_tbl,
            "nodes": nodes_out,
            "edges": edges_out
        }))
    }

    pub(super) fn perspective(&self, actor: &RequestActor, args: &Value) -> Outcome<Value> {
        let branch = arg::<String>(args, "branch")?;
        let holder = opt::<String>(args, "holder")?;
        let chapter = opt(args, "chapter")?;
        let include_world_truth = opt(args, "include_world_truth")?.unwrap_or(false);
        if include_world_truth && holder.is_some() {
            return Err("world-truth mode and a holder perspective are separate".into());
        }
        let records = self.db.foxglove_perspective(
            actor,
            &FoxglovePerspectiveQuery {
                domain_id: &actor.domain_id,
                branch_id: &branch,
                holder_id: holder.as_deref(),
                include_world_truth,
                max_chapter: chapter,
                limit: limit(args, 24, 96)?,
            },
        )?;
        let refs: HashSet<_> = records
            .iter()
            .map(|x| RecordRef {
                key: x.key.clone(),
                revision_id: x.revision_id.clone(),
            })
            .collect();
        let mut nodes = Vec::new();
        let mut edges = Vec::new();
        for r in &refs {
            nodes.push(inspect(&self.db, actor, r)?);
            for edge in self.db.relations_from_record(actor, r)? {
                if refs.contains(&edge.to) && edges.len() < 384 {
                    edges.push(edge);
                }
            }
        }
        nodes.sort_by_key(|n| n["key"]["local_id"].as_str().unwrap_or_default().to_owned());
        edges.sort_by(|a, b| a.relation_id.cmp(&b.relation_id));
        Ok(json!({"nodes":nodes,"edges":edges,"branch":branch,"chapter":chapter,"holder":holder}))
    }
}
