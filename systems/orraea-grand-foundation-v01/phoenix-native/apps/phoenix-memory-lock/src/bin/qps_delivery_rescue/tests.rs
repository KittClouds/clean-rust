use super::*;

fn passage(id: u64, text: &str, attachment_bytes: usize) -> Passage {
    Passage {
        id,
        text: text.into(),
        attachment_bytes,
        locator: Versions {
            source: "fixture".into(),
            version: "v1".into(),
            session: None,
        },
        runtime: Facts::default(),
    }
}

fn query(text: &str) -> Query {
    Query {
        id: "fixture".into(),
        text: text.into(),
        shape: "other".into(),
        hints: Hints::default(),
    }
}

#[test]
fn greedy_packs_text_first_then_only_fitting_attachments() {
    let a = passage(1, "first", 8);
    let b = passage(2, "second", 2);
    let c = passage(3, "é", 0);
    let rows = [&a, &b, &c];
    let got = pack(&rows, 15, 3);
    assert_eq!(
        got,
        Delivery {
            text: vec![1, 2, 3],
            attachments: vec![2],
            bytes: 15
        }
    );
    let corpus = rows.iter().map(|&p| (p.id, p)).collect();
    assert!(delivery_is_valid(&got, &corpus, 15, 3));
    assert!(!delivery_is_valid(
        &Delivery {
            attachments: vec![4],
            ..got
        },
        &corpus,
        15,
        3
    ));
}

#[test]
fn deterministic_swap_buys_new_coverage_and_full_attachment() -> Result<()> {
    let a = passage(1, "common padding padding padding", 0);
    let b = passage(2, "Rare TARGET", 4);
    let copy = passage(3, "Rare TARGET", 4);
    let rows = [&a, &b, &copy];
    let q = query("rare target");
    let seed = pack(&rows, 30, 1);
    let swap = rescue(&q, &rows, &seed, 30, 1)?;
    assert_eq!(swap, rescue(&q, &rows, &seed, 30, 1)?);
    assert_eq!(swap.added, Some(2));
    assert_eq!(swap.removed, Some(1));
    assert_eq!(
        swap.delivery,
        Delivery {
            text: vec![2],
            attachments: vec![2],
            bytes: 15
        }
    );
    Ok(())
}

#[test]
fn refuses_a_swap_when_required_atomic_cost_cannot_fit() -> Result<()> {
    let a = passage(1, "common padding padding padding", 0);
    let b = passage(2, "rare target", 20);
    let rows = [&a, &b];
    let seed = pack(&rows, 30, 1);
    assert_eq!(
        rescue(&query("rare target"), &rows, &seed, 30, 1)?,
        Swap {
            delivery: seed,
            added: None,
            removed: None
        }
    );
    Ok(())
}

#[test]
fn projection_does_not_serialize_judgments() -> Result<()> {
    let input = serde_json::from_value(serde_json::json!({
        "contract": FLIGHT, "snapshot": "fixture", "workload_blake3": "test",
        "item_budget": 24, "byte_budget": 32768, "primary_depth": 32,
        "cases": [{"query_id":"q7", "admission":{"status":"admitted"},
            "witness_alternatives":[[{"passage_id": 931}]], "outcome":"supported",
            "depths":[{"requested_depth":32, "returned_menu":[20],
                "runtime_rules":{"order":[20], "packed_text":[20], "packed_attachments":[],
                    "used_bytes": 10, "complete": true, "sufficient_claim": true}}]}]
    }))?;
    let written = serde_json::to_string(&project(input, "receipt".into())?)?;
    for excluded in ["witness", "931", "outcome", "complete", "sufficient_claim"] {
        assert!(!written.contains(excluded));
    }
    Ok(())
}
