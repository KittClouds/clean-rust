//! Phoenix WILD-01: Witness-Set Hunter — Isolated Experimental Architecture Search.

pub mod baselines;
pub mod benchmark;
pub mod campaign;
pub mod eval;
pub mod relational;
pub mod schema;
pub mod solver;

#[cfg(test)]
mod tests {
    use hashbrown::HashMap;

    use crate::benchmark::generate_all_splits;
    use crate::eval::{pack_atomic, pack_std_proxy};
    use crate::relational::{assess_symbolic_role, compile_query_extended};
    use crate::schema::{
        validate_contract, Facts, Hints, Locator, Passage, Query, Shape, BYTE_BUDGET, ITEM_BUDGET,
    };
    use crate::solver::CorpusGraphIndex;

    #[test]
    fn splits_are_valid_and_disjoint() {
        let (train, dev, term) = generate_all_splits().expect("split generation failed");
        validate_contract(&train.workload, &train.witnesses).expect("train contract");
        validate_contract(&dev.workload, &dev.witnesses).expect("dev contract");
        validate_contract(&term.workload, &term.witnesses).expect("terminal contract");

        assert_eq!(train.family_vocab.len(), 36);
        assert_eq!(dev.family_vocab.len(), 36);
        assert_eq!(term.family_vocab.len(), 45);
        assert_eq!(dev.workload.queries.len(), 180);
        assert_eq!(term.workload.queries.len(), 225);

        for (a, b) in [(&train, &dev), (&train, &term), (&dev, &term)] {
            assert_eq!(a.family_vocab.intersection(&b.family_vocab).count(), 0);
            assert_eq!(a.entity_vocab.intersection(&b.entity_vocab).count(), 0);
            assert_eq!(a.source_vocab.intersection(&b.source_vocab).count(), 0);
            assert_eq!(a.template_vocab.intersection(&b.template_vocab).count(), 0);
        }
    }

    #[test]
    fn compiler_and_role_discriminator_handle_passive_and_unseen_negation() {
        let q = Query {
            id: "q1".to_string(),
            family: "f1".to_string(),
            text: "Under jurisdiction handoff, is Quarry-Apex-Target1 mandated by Vanguard-One-1?"
                .to_string(),
            shape: Shape::SingleState,
            hints: Hints::default(),
        };
        let cq = compile_query_extended(&q);
        assert!(cq.is_passive_query);
        assert_eq!(cq.target_subj.as_deref(), Some("Vanguard-One-1"));
        assert_eq!(cq.target_obj.as_deref(), Some("Quarry-Apex-Target1"));

        let q_neg = Query {
            id: "q2".to_string(),
            family: "f1".to_string(),
            text: "Is it officially falsified that Vanguard-One-1 holds authorization for Quarry-Apex-Target1?"
                .to_string(),
            shape: Shape::SingleState,
            hints: Hints::default(),
        };
        assert!(compile_query_extended(&q_neg).is_negated);

        let mk_p = |id: u64, body: &str| Passage {
            id,
            locator: Locator {
                source: "term_ws/ledger/roles/f1".to_string(),
                version: "v1".to_string(),
                session: None,
                start_byte: 100,
            },
            text: format!("[Policy Ledger]\n{body}"),
            attachment_bytes: 800,
            runtime: Facts::default(),
            development: Facts::default(),
        };

        let p_gold = mk_p(
            1,
            "Enacted directive POL-1 (jurisdiction handoff): Vanguard-One-1 mandates Quarry-Apex-Target1.",
        );
        let p_swap = mk_p(
            2,
            "Enacted directive POL-SWAP (jurisdiction handoff): Quarry-Apex-Target1 mandates Vanguard-One-1.",
        );
        let p_by = mk_p(
            3,
            "During jurisdiction handoff audit of Vanguard-One-1, Trident-Observer-1 mandates Quarry-Apex-Target1 without direct intervention from Vanguard-One-1.",
        );

        let a_gold = assess_symbolic_role(&cq, &p_gold);
        let a_swap = assess_symbolic_role(&cq, &p_swap);
        let a_by = assess_symbolic_role(&cq, &p_by);

        assert!(!a_gold.reversed_role_flag && !a_gold.bystander_flag);
        assert!(a_swap.reversed_role_flag);
        assert!(a_by.bystander_flag);
        assert!(a_gold.score > a_swap.score + 2.0);
        assert!(a_gold.score > a_by.score + 2.0);
    }

    #[test]
    fn atomic_packer_prevents_attachment_starvation() {
        let mut passages = Vec::new();
        for i in 1..=24u64 {
            passages.push(Passage {
                id: i,
                locator: Locator {
                    source: "s".to_string(),
                    version: "v1".to_string(),
                    session: None,
                    start_byte: 0,
                },
                text: "x".repeat(1250),
                attachment_bytes: 900,
                runtime: Facts::default(),
                development: Facts::default(),
            });
        }
        let corpus: HashMap<u64, &Passage> = passages.iter().map(|p| (p.id, p)).collect();
        let order: Vec<u64> = (1..=24).collect();

        // Standard text-first proxy fills 24 * 1250 = 30,000 bytes on text, leaving room for only 3 attachments!
        let std_pack = pack_std_proxy(&order, &corpus, ITEM_BUDGET, BYTE_BUDGET);
        assert_eq!(std_pack.packed_text.len(), 24);
        assert_eq!(std_pack.packed_attachments.len(), 3);

        // Atomic pack preserves both text and attachments together (15 items * 2150 = 32,250 <= 32,768)!
        let atm_pack = pack_atomic(&order, &corpus, ITEM_BUDGET, BYTE_BUDGET);
        assert_eq!(atm_pack.packed_text.len(), 15);
        assert_eq!(atm_pack.packed_attachments.len(), 15);
    }

    #[test]
    fn corpus_graph_links_code_refs() {
        let p1 = Passage {
            id: 10,
            locator: Locator {
                source: "dev_ws/ledger/active/f1".to_string(),
                version: "v1".to_string(),
                session: None,
                start_byte: 0,
            },
            text: "Updated rule POL-311B replaces POL-311.".to_string(),
            attachment_bytes: 500,
            runtime: Facts::default(),
            development: Facts::default(),
        };
        let p2 = Passage {
            id: 20,
            locator: Locator {
                source: "dev_ws/governance/minutes/f1".to_string(),
                version: "v1".to_string(),
                session: None,
                start_byte: 0,
            },
            text: "Schedule decree: POL-311B ratified effective cutover 2026-04-01 terminating POL-311.".to_string(),
            attachment_bytes: 500,
            runtime: Facts::default(),
            development: Facts::default(),
        };
        let g = CorpusGraphIndex::build(&[p1, p2]);
        assert!(g.edges[&10].iter().any(|&(nb, _)| nb == 20));
    }
}
