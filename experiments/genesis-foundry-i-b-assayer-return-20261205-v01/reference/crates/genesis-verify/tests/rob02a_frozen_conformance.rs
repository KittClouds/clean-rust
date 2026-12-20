use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

use genesis_types::{
    AuthorityTier, Blake3Digest, EntityId, EvidenceSpanId, RelationType, RevisionId, SourceBinding,
    SourceByteSpan,
};
use genesis_verify::{
    evaluate_witness, reduce_witness_bundle, AuthorityOperand, BearingState, DecisionReason,
    DomainAuthority, Modality, Polarity, PredicateId, QueryRelationContract, QuerySlot,
    ScopeContext, TypedWitness, VariableId,
};
use serde_json::Value;

fn repo_root() -> PathBuf {
    let relative = Path::new(
        "experiments/genesis-gen-04/gen-engine/gen-v4-rob-02a/inputs/rob02a_instrument.json",
    );
    std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .ancestors()
        .find(|ancestor| ancestor.join(relative).is_file())
        .expect("frozen ROB-02A instrument exists in the checkout")
        .to_path_buf()
}

fn intern(map: &mut BTreeMap<String, u64>, text: &str) -> u64 {
    let next = map.len() as u64 + 1;
    *map.entry(text.to_owned()).or_insert(next)
}

fn predicate(value: &str) -> PredicateId {
    match value {
        "depends_on" => RelationType::DependsOn,
        "implements" => RelationType::Implements,
        "supersedes" => RelationType::Supersedes,
        "derived_from" => RelationType::DerivedFrom,
        "member_of" => RelationType::MemberOf,
        "merged_into" => RelationType::MergedInto,
        "same_entity" => RelationType::SameEntity,
        "canonical_key_equivalence" => RelationType::CanonicalKeyEquivalence,
        _ => RelationType::Unknown(1),
    }
}

fn authority(value: Option<&str>) -> Option<DomainAuthority> {
    match value? {
        "pypa-name-normalization" => Some(DomainAuthority::PypaNameNormalization),
        "unicode-PropertyValueAliases" => Some(DomainAuthority::UnicodePropertyValueAliases),
        "rfc9562-representation" => Some(DomainAuthority::Rfc9562Representation),
        _ => Some(DomainAuthority::Unknown),
    }
}

fn revision(value: Option<&str>, ids: &mut BTreeMap<String, u64>) -> Option<RevisionId> {
    value.map(|value| RevisionId(intern(ids, value)))
}

fn query_scope<'a>(query: &'a Value, revisions: &mut BTreeMap<String, u64>) -> ScopeContext<'a> {
    let granularity = query["granularity"].as_array();
    ScopeContext {
        context_key: query["sigma"].as_str(),
        operand_granularity: [
            granularity
                .and_then(|pair| pair.first())
                .and_then(Value::as_str),
            granularity
                .and_then(|pair| pair.get(1))
                .and_then(Value::as_str),
        ],
        revision: revision(query["t"].as_str(), revisions),
    }
}

fn witness_scope<'a>(
    witness: &'a Value,
    revisions: &mut BTreeMap<String, u64>,
) -> ScopeContext<'a> {
    ScopeContext {
        context_key: witness["sigma"].as_str(),
        operand_granularity: [
            witness["a1"]["gran"].as_str(),
            witness["a2"]["gran"].as_str(),
        ],
        revision: revision(witness["t"].as_str(), revisions),
    }
}

fn slot(
    value: &str,
    entities: &mut BTreeMap<String, u64>,
    vars: &mut BTreeMap<String, u64>,
) -> QuerySlot {
    if let Some(name) = value.strip_prefix('?') {
        let id = intern(vars, name) as u16;
        QuerySlot::Variable(VariableId(id))
    } else {
        QuerySlot::Constant(EntityId(intern(entities, value)))
    }
}

fn entity(value: &Value, entities: &mut BTreeMap<String, u64>) -> EntityId {
    EntityId(intern(entities, value["id"].as_str().unwrap_or_default()))
}

fn evidence(values: &[Value], ids: &mut BTreeMap<String, u64>) -> Vec<EvidenceSpanId> {
    values
        .iter()
        .filter_map(Value::as_str)
        .map(|value| EvidenceSpanId(intern(ids, value)))
        .collect()
}

fn frozen_state(value: BearingState) -> &'static str {
    match value {
        BearingState::Support => "SUPPORT",
        BearingState::Oppose => "OPPOSE",
        BearingState::Conflict => "CONFLICT",
        BearingState::PredicateMismatch => "PREDICATE_MISMATCH",
        BearingState::BindingMismatch => "BINDING_MISMATCH",
        BearingState::Unresolved => "UNRESOLVED",
    }
}

fn expected_reason(value: &str) -> DecisionReason {
    match value {
        "applicable" => DecisionReason::Applicable,
        "unsupported_predicate" => DecisionReason::UnsupportedPredicate,
        "entity_absent" => DecisionReason::EntityAbsent,
        "predicate_mismatch" => DecisionReason::PredicateMismatch,
        "order_unknown" => DecisionReason::OrderUnknown,
        "repeated_variable" => DecisionReason::RepeatedVariable,
        "reversed" => DecisionReason::Reversed,
        "binding_mismatch" => DecisionReason::BindingMismatch,
        "scope_unknown" => DecisionReason::ScopeUnknown,
        "scope_mismatch" => DecisionReason::ScopeMismatch,
        "granularity_mismatch" => DecisionReason::GranularityMismatch,
        "time_unknown" => DecisionReason::TimeUnknown,
        "time_mismatch" => DecisionReason::TimeMismatch,
        "hypothetical" => DecisionReason::Hypothetical,
        "provenance_missing" => DecisionReason::ProvenanceMissing,
        "provenance_invalid" => DecisionReason::ProvenanceInvalid,
        "authority_missing" => DecisionReason::AuthorityMissing,
        "authority_unknown" => DecisionReason::AuthorityUnknown,
        "authority_rejects" => DecisionReason::AuthorityRejects,
        "authority_contradicts" => DecisionReason::AuthorityContradicts,
        "conflict_same_binding" => DecisionReason::ConflictSameBinding,
        "revision_ambiguous" => DecisionReason::RevisionAmbiguous,
        other => panic!("unexpected frozen reason {other}"),
    }
}

#[test]
fn port_matches_all_frozen_dev_and_audit_decisions() {
    let root = repo_root();
    let path = root
        .join("experiments/genesis-gen-04/gen-engine/gen-v4-rob-02a/inputs/rob02a_instrument.json");
    let instrument: Value = serde_json::from_slice(&std::fs::read(path).unwrap()).unwrap();
    let mut entity_ids = BTreeMap::new();
    let mut variable_ids = BTreeMap::new();
    let mut evidence_ids = BTreeMap::new();
    let mut revision_ids = BTreeMap::new();
    let mut checked = 0usize;

    for split_name in ["dev", "audit"] {
        let roots = instrument["splits"][split_name]["roots"]
            .as_array()
            .unwrap();
        for root in roots {
            let grounded = evidence(
                root["grounded_spans"].as_array().unwrap(),
                &mut evidence_ids,
            );
            for query in root["queries"].as_array().unwrap() {
                let slots = query["slots"].as_array().unwrap();
                let query_claim = QueryRelationContract {
                    predicate: predicate(query["pred"].as_str().unwrap()),
                    slots: [
                        slot(
                            slots[0].as_str().unwrap(),
                            &mut entity_ids,
                            &mut variable_ids,
                        ),
                        slot(
                            slots[1].as_str().unwrap(),
                            &mut entity_ids,
                            &mut variable_ids,
                        ),
                    ],
                    scope: query_scope(query, &mut revision_ids),
                    grounded_evidence: &grounded,
                };
                let menu = query["menu"].as_array().unwrap();
                let provenance: Vec<_> = menu
                    .iter()
                    .map(|witness| evidence(witness["rho"].as_array().unwrap(), &mut evidence_ids))
                    .collect();
                let typed: Vec<_> = menu
                    .iter()
                    .zip(&provenance)
                    .map(|(witness, provenance)| {
                        let wid = witness["wid"].as_str().unwrap();
                        let witness_id = intern(&mut variable_ids, wid);
                        let polarity = match witness["p"].as_str().unwrap() {
                            "asserted" => Polarity::Positive,
                            "negated" => Polarity::ExplicitDenial,
                            other => panic!("unexpected polarity {other}"),
                        };
                        let modality = match witness["m"].as_str().unwrap() {
                            "established" => Modality::Established,
                            "hypothetical" => Modality::Hypothetical,
                            other => panic!("unexpected modality {other}"),
                        };
                        let auth_operands = ["a1", "a2"].map(|key| AuthorityOperand {
                            surface: witness[key]["id"].as_str().unwrap(),
                            kind: witness[key]["kind"].as_str().unwrap(),
                            property: witness[key]["property"].as_str(),
                        });
                        let revision = revision(witness["t"].as_str(), &mut revision_ids);
                        TypedWitness {
                            witness_id,
                            binding: SourceBinding {
                                doc_id: witness_id,
                                revision_id: revision.map_or(0, |revision| revision.0),
                                content_blake3: Blake3Digest([0; 32]),
                                span: SourceByteSpan::new(0, 0).unwrap(),
                            },
                            additional_bindings: &[],
                            predicate: predicate(witness["pred"].as_str().unwrap()),
                            ordered_operands: [
                                entity(&witness["a1"], &mut entity_ids),
                                entity(&witness["a2"], &mut entity_ids),
                            ],
                            operand_kinds: [
                                witness["a1"]["kind"].as_str(),
                                witness["a2"]["kind"].as_str(),
                            ],
                            order_known: witness["order"].as_str() != Some("unordered"),
                            scope: witness_scope(witness, &mut revision_ids),
                            polarity,
                            modality,
                            authority_tier: AuthorityTier::Proposed,
                            domain_authority: authority(witness["alpha"].as_str()),
                            authority_operands: Some(auth_operands),
                            provenance,
                        }
                    })
                    .collect();
                let local_assessments = typed
                    .iter()
                    .map(|witness| evaluate_witness(&query_claim, witness))
                    .collect();
                let actual = reduce_witness_bundle(&query_claim, local_assessments);
                assert_eq!(actual.witness_assessments.len(), menu.len());
                for (result, witness) in actual.witness_assessments.iter().zip(menu) {
                    assert_eq!(
                        frozen_state(result.state),
                        witness["reference"]["state"].as_str().unwrap(),
                        "state mismatch: split={split_name}, query={}, witness={}",
                        query["qid"].as_str().unwrap(),
                        witness["wid"].as_str().unwrap()
                    );
                    assert_eq!(
                        result.reason,
                        expected_reason(witness["reference"]["reason"].as_str().unwrap()),
                        "reason mismatch: split={split_name}, query={}, witness={}",
                        query["qid"].as_str().unwrap(),
                        witness["wid"].as_str().unwrap()
                    );
                    checked += 1;
                }
            }
        }
    }
    assert_eq!(checked, 2_442);
}
