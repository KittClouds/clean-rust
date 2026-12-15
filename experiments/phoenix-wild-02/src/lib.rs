pub mod autopsy;
pub mod benchmark;
pub mod campaign;
pub mod discourse;
pub mod hunter_v2;
pub mod proof_graph;
pub mod schema;

#[cfg(test)]
mod tests {
    use crate::autopsy::run_wild01_autopsy;
    use crate::benchmark::generate_all_wild02_splits;
    use crate::discourse::{
        analyze_discourse, assess_clause_scoped_role, compile_query_v2, extract_aliases,
        extract_preconditions,
    };
    use crate::proof_graph::{preconditions_compatible, TypedEdgeKind, TypedGraphIndex};
    use crate::schema::{validate_contract, Facts, Hints, Locator, Passage, Query, Shape};

    fn make_passage(id: u64, source: &str, text: &str) -> Passage {
        Passage {
            id,
            locator: Locator {
                source: source.to_string(),
                version: "v1".to_string(),
                session: None,
                start_byte: 0,
            },
            text: text.to_string(),
            attachment_bytes: 0,
            runtime: Facts::default(),
            development: Facts::default(),
        }
    }

    #[test]
    fn splits_are_valid_and_disjoint() {
        let (train, dev, term) = generate_all_wild02_splits().expect("splits build cleanly");
        for sp in [&train, &dev, &term] {
            validate_contract(&sp.workload, &sp.witnesses).expect("contract validates");
            assert!(
                !sp.gold_edges.is_empty(),
                "split {:?} should expose gold edges",
                sp.split
            );
        }
        assert!(train.family_vocab.is_disjoint(&dev.family_vocab));
        assert!(train.family_vocab.is_disjoint(&term.family_vocab));
        assert!(dev.family_vocab.is_disjoint(&term.family_vocab));

        assert!(train.entity_vocab.is_disjoint(&dev.entity_vocab));
        assert!(train.entity_vocab.is_disjoint(&term.entity_vocab));
        assert!(dev.entity_vocab.is_disjoint(&term.entity_vocab));

        assert!(train.source_vocab.is_disjoint(&dev.source_vocab));
        assert!(train.source_vocab.is_disjoint(&term.source_vocab));
        assert!(dev.source_vocab.is_disjoint(&term.source_vocab));

        assert!(train.template_vocab.is_disjoint(&dev.template_vocab));
        assert!(train.template_vocab.is_disjoint(&term.template_vocab));
        assert!(dev.template_vocab.is_disjoint(&term.template_vocab));
    }

    #[test]
    fn reproduces_exact_four_wild01_false_offers() {
        let report = run_wild01_autopsy().expect("WILD-01 autopsy completes");
        assert_eq!(report.wild01_dev_false_offers_reproduced, 4);
        assert!(report.minimal_counterexample_w1_false_offer);
    }

    #[test]
    fn discourse_and_precondition_guards() {
        let quoted = make_passage(
            1,
            "docs/org-alpha/docket.md",
            "Draft minutes note the erroneous proposal that claimed \"Orion-7 routes to Vega-2\". Under ratified directive, Orion-7 is governed by Lyra-9.",
        );
        let da = analyze_discourse(&quoted);
        assert_eq!(da.refuted_or_quoted_clauses.len(), 1);
        assert!(da.asserted_clauses.iter().any(|s| s.contains("Lyra-9")));

        let nested_passive = make_passage(
            2,
            "docs/org-alpha/rule.md",
            "Although Cygnus-3 inspected Rigel-1, Orion-7 is governed by Lyra-9 under enclave_profile=sealed-v4.",
        );
        let da_np = analyze_discourse(&nested_passive);
        let q = Query {
            id: "q_role".to_string(),
            family: "f_test".to_string(),
            text: "Does Orion-7 govern Lyra-9 or is Orion-7 governed by Lyra-9?".to_string(),
            shape: Shape::SingleState,
            hints: Hints {
                entity: None,
                source: None,
                session: None,
                as_of_ms: None,
            },
        };
        let cq = compile_query_v2(&q);
        let ra = assess_clause_scoped_role(&cq, &da_np);
        assert!(ra.score > 0.0, "expected positive clause-scoped alignment score");
        assert!(ra.aligned);
        assert!(!ra.reversed);
        assert!(!ra.bystander);
        assert!(!ra.wrong_rel);

        let p_seal = extract_preconditions("Condition enclave_profile=sealed-v4 must hold.");
        let p_perm = extract_preconditions("Condition enclave_profile=permissive-v1 only.");
        assert!(!preconditions_compatible(&p_seal, &p_perm));

        let aliases = extract_aliases(
            "Directive activates Kestrel-11 (formerly designated Falcon-3) for edge routing.",
        );
        assert_eq!(
            aliases,
            vec![("Kestrel-11".to_string(), "Falcon-3".to_string())]
        );
    }

    #[test]
    fn typed_graph_rejects_cross_org_chimera_and_accepts_counterevidence() {
        let p1 = make_passage(
            10,
            "docs/org-alpha/ledger/f1/a.md",
            "[Org: org-alpha | Domain: storage] Cohort-Drift-14 anchors Orion-7.",
        );
        let p2 = make_passage(
            11,
            "docs/org-beta/ledger/f9/b.md",
            "[Org: org-beta | Domain: billing] Cohort-Drift-14 finalizes Nova-4.",
        );
        let p3 = make_passage(
            12,
            "docs/org-alpha/governance/bulletins/f1/c.md",
            "[Org: org-alpha | Domain: storage] Security bulletin rescinds Orion-7 approval effective immediately.",
        );
        let graph = TypedGraphIndex::build(&[p1, p2, p3]);
        assert!(
            !graph
                .all_edges
                .iter()
                .any(|e| e.accepted && ((e.from_id == 10 && e.to_id == 11) || (e.from_id == 11 && e.to_id == 10))),
            "cross-org Cohort collision edge must be rejected"
        );
        assert!(
            graph.all_edges.iter().any(|e| {
                e.accepted && e.kind == TypedEdgeKind::CounterevidenceLink && e.from_id == 10 && e.to_id == 12
            }),
            "same-org revocation bulletin must connect as CounterevidenceLink"
        );
    }
}
