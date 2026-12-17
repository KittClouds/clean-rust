use abyss_contract::{
    AuthorizedScope, BodyId, Digest32, Evaluation, GenerationId, NamespaceId, ObjectId,
    PermissionState, RelationDirection, RelationType, RepresentationGeneration, RevisionId,
    SourceBinding, SourceByteSpan, TypedRelation,
};
use abyss_reference::{
    boolean_transitive_closure, exact_dyadic_dot, exact_reachability,
    strongly_connected_components, GraphCompleteness, GraphSnapshot, ReachabilitySemantics,
    RootedForest, TraversalDirection, TreeEdge,
};
use std::collections::BTreeMap;

const OBJECT_NAMESPACE: NamespaceId = NamespaceId(0xAB05);
const SOURCE_NAMESPACE: NamespaceId = NamespaceId(0xAB06);
const PARENT: RelationType = RelationType(1);
const CROSS: RelationType = RelationType(2);
const OTHER: RelationType = RelationType(3);
const SCOPE_BASE: u64 = 0x4746_3031;

#[derive(Clone, Debug)]
pub struct PopulationFixture {
    pub name: &'static str,
    pub lineage: &'static str,
    pub object_base: u64,
    pub graph: GraphSnapshot,
    pub scope: AuthorizedScope,
    pub revisions: Vec<(ObjectId, u64)>,
    pub inserted: u32,
    pub revised: u32,
    pub withdrawn: u32,
}

impl PopulationFixture {
    pub fn object_count(&self) -> usize {
        self.graph.nodes.len()
    }

    pub fn relation_counts(&self) -> BTreeMap<u16, usize> {
        let mut counts = BTreeMap::new();
        for edge in &self.graph.edges {
            *counts.entry(edge.kind.0).or_insert(0) += 1;
        }
        counts
    }
}

fn object(base: u64, local: usize) -> ObjectId {
    ObjectId {
        namespace: OBJECT_NAMESPACE,
        local: base + local as u64,
    }
}

#[derive(Clone, Copy)]
struct PopulationIdentity {
    seed: u8,
    object_base: u64,
    source_base: u64,
    relation_base: u64,
    scope_id: u64,
    generation_id: u64,
}

fn relation(
    identity: PopulationIdentity,
    relation_id: u64,
    from: usize,
    kind: RelationType,
    to: usize,
) -> TypedRelation {
    let source = ObjectId {
        namespace: SOURCE_NAMESPACE,
        local: identity.source_base + 10_000 + relation_id,
    };
    let content_byte = identity.seed.wrapping_add((relation_id % 251) as u8);
    TypedRelation {
        relation_id: identity.relation_base + relation_id,
        from: object(identity.object_base, from),
        kind,
        to: object(identity.object_base, to),
        direction: RelationDirection::Directed,
        scope_id: identity.scope_id,
        provenance: SourceBinding {
            source,
            revision: RevisionId {
                object: source,
                sequence: 1,
            },
            content_digest: Digest32([content_byte; 32]),
            byte_len: 2_048,
        },
        span: SourceByteSpan {
            start: relation_id % 2_047,
            end: relation_id % 2_047 + 1,
        },
    }
}

struct PopulationSpec<'a> {
    name: &'static str,
    lineage: &'static str,
    identity: PopulationIdentity,
    node_count: usize,
    parent_pairs: &'a [(usize, usize)],
    cross_pairs: &'a [(usize, usize)],
    other_pairs: &'a [(usize, usize)],
    extra_revisions: &'a [usize],
    inserted: u32,
    revised: u32,
    withdrawn: u32,
}

fn build_population(spec: PopulationSpec<'_>) -> PopulationFixture {
    let PopulationSpec {
        name,
        lineage,
        identity,
        node_count,
        parent_pairs,
        cross_pairs,
        other_pairs,
        extra_revisions,
        inserted,
        revised,
        withdrawn,
    } = spec;
    let nodes: Vec<_> = (0..node_count)
        .map(|local| object(identity.object_base, local))
        .collect();
    let mut edges = Vec::with_capacity(parent_pairs.len() + cross_pairs.len() + other_pairs.len());
    let mut next_id = 1_u64;
    for &(from, to) in parent_pairs {
        edges.push(relation(identity, next_id, from, PARENT, to));
        next_id += 1;
    }
    for &(from, to) in cross_pairs {
        edges.push(relation(identity, next_id, from, CROSS, to));
        next_id += 1;
    }
    for &(from, to) in other_pairs {
        edges.push(relation(identity, next_id, from, OTHER, to));
        next_id += 1;
    }
    let source_snapshot = Digest32([identity.seed; 32]);
    let generation = RepresentationGeneration {
        body: BodyId(identity.generation_id as u32),
        generation: GenerationId(identity.generation_id),
        source_snapshot,
        configuration: Digest32([identity.seed.wrapping_add(1); 32]),
    };
    let graph = GraphSnapshot::new(
        generation,
        nodes.clone(),
        edges,
        GraphCompleteness::Complete,
    )
    .expect("checked-in synthetic population must be internally valid");
    let scope = AuthorizedScope {
        scope_id: identity.scope_id,
        namespace: OBJECT_NAMESPACE,
        source_snapshot,
        authority_snapshot: Some(Digest32([identity.seed.wrapping_add(2); 32])),
        permission: PermissionState::Granted,
        allowed_relations: vec![PARENT, CROSS, OTHER],
    };
    let mut revisions: Vec<_> = nodes.into_iter().map(|node| (node, 1)).collect();
    for &index in extra_revisions {
        revisions.push((object(identity.object_base, index), 2));
    }
    PopulationFixture {
        name,
        lineage,
        object_base: identity.object_base,
        graph,
        scope,
        revisions,
        inserted,
        revised,
        withdrawn,
    }
}

pub fn populations() -> Vec<PopulationFixture> {
    let dev_parent = [
        (0, 1),
        (0, 2),
        (1, 3),
        (1, 4),
        (2, 5),
        (2, 6),
        (7, 8),
        (8, 9),
    ];
    let dev_cross = [(3, 5), (4, 8), (9, 1), (5, 10)];
    let dev_other = [(10, 11)];
    let dev = build_population(PopulationSpec {
        name: "DEV",
        lineage: "abyss-our-space-gf-01-v01/dev-generator-v1",
        identity: PopulationIdentity {
            seed: 11,
            object_base: 0,
            source_base: 0,
            relation_base: 0,
            scope_id: SCOPE_BASE,
            generation_id: 1,
        },
        node_count: 12,
        parent_pairs: &dev_parent,
        cross_pairs: &dev_cross,
        other_pairs: &dev_other,
        extra_revisions: &[1, 3, 8],
        inserted: 1,
        revised: 2,
        withdrawn: 1,
    });

    let select_parent: Vec<_> = (1..16).map(|child| ((child - 1) / 2, child)).collect();
    let select_cross = [(2, 7), (3, 8), (4, 9), (6, 11), (12, 2)];
    let select = build_population(PopulationSpec {
        name: "SELECT",
        lineage: "abyss-our-space-gf-01-v01/select-generator-v1",
        identity: PopulationIdentity {
            seed: 29,
            object_base: 1_000,
            source_base: 1_000,
            relation_base: 1_000,
            scope_id: SCOPE_BASE + 1,
            generation_id: 2,
        },
        node_count: 16,
        parent_pairs: &select_parent,
        cross_pairs: &select_cross,
        other_pairs: &[],
        extra_revisions: &[4, 12],
        inserted: 0,
        revised: 1,
        withdrawn: 0,
    });

    let stress_parent: Vec<_> = (1..32).map(|child| (child - 1, child)).collect();
    let mut stress_cross = Vec::new();
    for from in 0..32 {
        for to in (from + 2)..32 {
            stress_cross.push((from, to));
        }
    }
    let stress_other = [(31, 0)];
    let stress = build_population(PopulationSpec {
        name: "STRESS",
        lineage: "abyss-our-space-gf-01-v01/stress-generator-v1",
        identity: PopulationIdentity {
            seed: 71,
            object_base: 2_000,
            source_base: 2_000,
            relation_base: 2_000,
            scope_id: SCOPE_BASE + 2,
            generation_id: 3,
        },
        node_count: 32,
        parent_pairs: &stress_parent,
        cross_pairs: &stress_cross,
        other_pairs: &stress_other,
        extra_revisions: &[31],
        inserted: 2,
        revised: 4,
        withdrawn: 3,
    });
    vec![dev, select, stress]
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CensusSummary {
    pub name: &'static str,
    pub lineage: &'static str,
    pub canonical_objects: usize,
    pub object_revisions: usize,
    pub typed_relations: BTreeMap<u16, usize>,
    pub undirected_components: usize,
    pub strongly_connected_components: usize,
    pub nontrivial_sccs: usize,
    pub maximum_tree_depth: usize,
    pub maximum_tree_branching: usize,
    pub multiparent_objects: usize,
    pub cross_edge_count: usize,
    pub evidence_bindings: usize,
    pub inserted: u32,
    pub revised: u32,
    pub withdrawn: u32,
    pub numerical_payloads: usize,
}

pub fn census(fixture: &PopulationFixture) -> CensusSummary {
    let n = fixture.graph.nodes.len();
    let mut union_parent: Vec<_> = (0..n).collect();
    fn find(parent: &mut [usize], mut node: usize) -> usize {
        while parent[node] != node {
            let grandparent = parent[parent[node]];
            parent[node] = grandparent;
            node = grandparent;
        }
        node
    }
    for edge in &fixture.graph.edges {
        let from = dense_index(fixture, edge.from);
        let to = dense_index(fixture, edge.to);
        let root_from = find(&mut union_parent, from);
        let root_to = find(&mut union_parent, to);
        if root_from != root_to {
            union_parent[root_to] = root_from;
        }
    }
    let mut components = (0..n)
        .map(|node| find(&mut union_parent, node))
        .collect::<Vec<_>>();
    components.sort_unstable();
    components.dedup();

    let all_kinds = [PARENT, CROSS, OTHER];
    let all_sccs = match strongly_connected_components(&fixture.graph, &fixture.scope, &all_kinds)
        .expect("synthetic complete fixture")
    {
        Evaluation::Exact(components) => components,
        result => panic!("synthetic fixture unexpectedly unavailable: {result:?}"),
    };
    let mut incoming = vec![0_usize; n];
    let mut parent_outgoing = vec![0_usize; n];
    let mut tree_edges = Vec::new();
    for edge in &fixture.graph.edges {
        let from = dense_index(fixture, edge.from);
        let to = dense_index(fixture, edge.to);
        incoming[to] += 1;
        if edge.kind == PARENT {
            parent_outgoing[from] += 1;
            tree_edges.push(TreeEdge {
                parent: from,
                child: to,
                weight: 1.0,
            });
        }
    }
    let _validated_tree =
        RootedForest::new(n, &tree_edges).expect("parent relation is a forest fixture");
    let mut depth = vec![0_usize; n];
    for (node, node_depth) in depth.iter_mut().enumerate() {
        let mut cursor = node;
        while let Some(parent) = tree_parent(&tree_edges, cursor) {
            *node_depth += 1;
            cursor = parent;
        }
    }
    let maximum_tree_depth = depth.iter().copied().max().unwrap_or(0);
    let maximum_tree_branching = parent_outgoing.iter().copied().max().unwrap_or(0);
    let multiparent_objects = incoming.iter().filter(|count| **count > 1).count();
    let cross_edge_count = fixture
        .graph
        .edges
        .iter()
        .filter(|edge| edge.kind != PARENT)
        .count();
    CensusSummary {
        name: fixture.name,
        lineage: fixture.lineage,
        canonical_objects: n,
        object_revisions: fixture.revisions.len(),
        typed_relations: fixture.relation_counts(),
        undirected_components: components.len(),
        strongly_connected_components: all_sccs.len(),
        nontrivial_sccs: all_sccs
            .iter()
            .filter(|component| component.len() > 1)
            .count(),
        maximum_tree_depth,
        maximum_tree_branching,
        multiparent_objects,
        cross_edge_count,
        evidence_bindings: fixture.graph.edges.len(),
        inserted: fixture.inserted,
        revised: fixture.revised,
        withdrawn: fixture.withdrawn,
        numerical_payloads: 0,
    }
}

fn dense_index(fixture: &PopulationFixture, object: ObjectId) -> usize {
    usize::try_from(object.local - fixture.object_base)
        .expect("synthetic object identity fits the host index")
}

fn tree_parent(edges: &[TreeEdge], child: usize) -> Option<usize> {
    edges
        .iter()
        .find(|edge| edge.child == child)
        .map(|edge| edge.parent)
}

pub fn verify_populations() -> (usize, usize, usize) {
    let mut pairs_checked = 0;
    let mut mismatches = 0;
    let mut edges_examined = 0;
    for fixture in populations() {
        let edges: Vec<_> = fixture
            .graph
            .edges
            .iter()
            .map(|edge| {
                (
                    dense_index(&fixture, edge.from),
                    dense_index(&fixture, edge.to),
                )
            })
            .collect();
        let closure = boolean_transitive_closure(
            fixture.graph.nodes.len(),
            &edges,
            false,
            ReachabilitySemantics::Reflexive,
        )
        .expect("bounded synthetic closure");
        for (from, start) in fixture.graph.nodes.iter().enumerate() {
            for (to, target) in fixture.graph.nodes.iter().enumerate() {
                let observation = exact_reachability(
                    &fixture.graph,
                    &fixture.scope,
                    *start,
                    *target,
                    &[PARENT, CROSS, OTHER],
                    TraversalDirection::FollowTypedDirection,
                    ReachabilitySemantics::Reflexive,
                )
                .expect("valid synthetic graph");
                let Evaluation::Exact(value) = observation.result else {
                    mismatches += 1;
                    continue;
                };
                pairs_checked += 1;
                edges_examined += value.edges_examined;
                if value.reachable != closure[from * fixture.graph.nodes.len() + to] {
                    mismatches += 1;
                }
            }
        }
    }
    (pairs_checked, mismatches, edges_examined)
}

pub fn render_census_json() -> String {
    let mut output = String::from("{\"schema\":\"abyss.gf00.census.v1\",\"source_population\":\"synthetic_only\",\"populations\":[");
    for (index, fixture) in populations().iter().enumerate() {
        if index != 0 {
            output.push(',');
        }
        let summary = census(fixture);
        let relations = summary
            .typed_relations
            .iter()
            .map(|(kind, count)| format!("\"{kind}\":{count}"))
            .collect::<Vec<_>>()
            .join(",");
        output.push_str(&format!(
            "{{\"name\":\"{}\",\"lineage\":\"{}\",\"canonical_objects\":{},\"object_revisions\":{},\"typed_relations\":{{{}}},\"undirected_components\":{},\"strongly_connected_components\":{},\"nontrivial_sccs\":{},\"maximum_tree_depth\":{},\"maximum_tree_branching\":{},\"multiparent_objects\":{},\"cross_edges\":{},\"evidence_bindings\":{},\"updates\":{{\"inserted\":{},\"revised\":{},\"withdrawn\":{}}},\"numerical_payloads\":{},\"source_access\":\"complete_synthetic_fixture\"}}",
            summary.name, summary.lineage, summary.canonical_objects, summary.object_revisions, relations,
            summary.undirected_components, summary.strongly_connected_components, summary.nontrivial_sccs,
            summary.maximum_tree_depth, summary.maximum_tree_branching, summary.multiparent_objects,
            summary.cross_edge_count, summary.evidence_bindings, summary.inserted, summary.revised,
            summary.withdrawn, summary.numerical_payloads
        ));
    }
    output.push_str("]}");
    output
}

pub fn render_fixture_bundle_json() -> String {
    let mut output = String::from("{\"schema\":\"abyss.gf00.population-fixtures.v1\",\"namespace\":43781,\"source_namespace\":43782,\"populations\":[");
    for (population_index, fixture) in populations().iter().enumerate() {
        if population_index != 0 {
            output.push(',');
        }
        output.push_str(&format!(
            "{{\"name\":\"{}\",\"lineage\":\"{}\",\"nodes\":[",
            fixture.name, fixture.lineage
        ));
        for (index, node) in fixture.graph.nodes.iter().enumerate() {
            if index != 0 {
                output.push(',');
            }
            output.push_str(&format!(
                "{{\"namespace\":{},\"local\":{}}}",
                node.namespace.0, node.local
            ));
        }
        output.push_str("],\"revisions\":[");
        for (index, (node, revision)) in fixture.revisions.iter().enumerate() {
            if index != 0 {
                output.push(',');
            }
            output.push_str(&format!(
                "{{\"namespace\":{},\"local\":{},\"revision\":{}}}",
                node.namespace.0, node.local, revision
            ));
        }
        output.push_str("],\"relations\":[");
        for (index, edge) in fixture.graph.edges.iter().enumerate() {
            if index != 0 {
                output.push(',');
            }
            output.push_str(&format!(
                "{{\"id\":{},\"from\":{},\"type\":{},\"to\":{},\"source\":{},\"source_revision\":{},\"source_digest_byte\":{},\"source_byte_len\":{},\"span\":[{},{}]}}",
                edge.relation_id, edge.from.local, edge.kind.0, edge.to.local,
                edge.provenance.source.local, edge.provenance.revision.sequence,
                edge.provenance.content_digest.0[0], edge.provenance.byte_len,
                edge.span.start, edge.span.end
            ));
        }
        output.push_str(&format!(
            "],\"source_snapshot_byte\":{},\"authority_snapshot_byte\":{},\"updates\":{{\"inserted\":{},\"revised\":{},\"withdrawn\":{}}}}}",
            fixture.graph.generation.source_snapshot.0[0], fixture.scope.authority_snapshot.unwrap().0[0],
            fixture.inserted, fixture.revised, fixture.withdrawn
        ));
    }
    output.push_str("]}");
    output
}

pub fn render_exact_control_json() -> String {
    struct Case<'a> {
        name: &'static str,
        left: &'a [f64],
        right: &'a [f64],
    }
    let subnormal_left = [f64::from_bits(1)];
    let subnormal_right = [2.0];
    let cases = [
        Case {
            name: "cancellation",
            left: &[1.0, 1.0, 1.0],
            right: &[1.0e16, 1.0, -1.0e16],
        },
        Case {
            name: "subnormal",
            left: &subnormal_left,
            right: &subnormal_right,
        },
        Case {
            name: "maximum_finite_product",
            left: &[f64::MAX],
            right: &[f64::MAX],
        },
        Case {
            name: "signed_mixed",
            left: &[-0.5, 3.0],
            right: &[2.0, -1.0],
        },
        Case {
            name: "zero",
            left: &[0.0, -0.0],
            right: &[f64::MAX, 1.0],
        },
    ];
    let mut output = String::from(
        "{\"schema\":\"abyss.gf01.exact-dyadic.v1\",\"scale_exponent\":-2148,\"cases\":[",
    );
    for (index, case) in cases.iter().enumerate() {
        if index != 0 {
            output.push(',');
        }
        let exact = exact_dyadic_dot(case.left, case.right).expect("finite bounded exact case");
        let left = case
            .left
            .iter()
            .map(|value| format!("{:?}", value))
            .collect::<Vec<_>>()
            .join(",");
        let right = case
            .right
            .iter()
            .map(|value| format!("{:?}", value))
            .collect::<Vec<_>>()
            .join(",");
        output.push_str(&format!(
            "{{\"name\":\"{}\",\"left\":[{}],\"right\":[{}],\"negative\":{},\"scaled_integer_hex\":\"{}\"}}",
            case.name, left, right, exact.is_negative(), exact.scaled_integer_hex()
        ));
    }
    output.push_str("]}");
    output
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn populations_are_stable_and_have_expected_shape() {
        let all = populations();
        assert_eq!(
            all.iter()
                .map(PopulationFixture::object_count)
                .collect::<Vec<_>>(),
            [12, 16, 32]
        );
        assert_eq!(all[0].graph.edges.len(), 13);
        assert_eq!(all[1].graph.edges.len(), 20);
        assert_eq!(all[2].graph.edges.len(), 497);
        assert_eq!(census(&all[2]).cross_edge_count, 466);
        assert_eq!(census(&all[0]).object_revisions, 15);
    }

    #[test]
    fn fixture_snapshots_are_read_only_complete_and_permission_bound() {
        for fixture in populations() {
            assert_eq!(fixture.graph.completeness, GraphCompleteness::Complete);
            assert_eq!(fixture.scope.permission, PermissionState::Granted);
            assert!(fixture.scope.authority_snapshot.is_some());
            assert!(fixture
                .graph
                .edges
                .iter()
                .all(|edge| edge.provenance.validate_span(edge.span).is_ok()));
        }
    }

    #[test]
    fn population_identities_are_disjoint() {
        let all = populations();
        for left_index in 0..all.len() {
            for right_index in (left_index + 1)..all.len() {
                let left = &all[left_index];
                let right = &all[right_index];
                assert!(left
                    .graph
                    .nodes
                    .iter()
                    .all(|node| !right.graph.nodes.contains(node)));
                assert!(left.graph.edges.iter().all(|edge| right
                    .graph
                    .edges
                    .iter()
                    .all(|other| edge.relation_id != other.relation_id
                        && edge.provenance.source != other.provenance.source)));
                assert_ne!(left.scope.scope_id, right.scope.scope_id);
                assert_ne!(left.graph.generation, right.graph.generation);
            }
        }
    }
}
