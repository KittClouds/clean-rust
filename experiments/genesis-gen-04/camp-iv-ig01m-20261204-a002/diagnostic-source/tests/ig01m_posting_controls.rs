#![cfg(feature = "ig01m_instrumentation")]

use std::collections::BTreeMap;

use gen_engine::{FrozenProfile, GenEngine, PassageRecord};

fn passage(id: u64, text: &str) -> PassageRecord {
    PassageRecord {
        id,
        title: String::new(),
        text: text.to_owned(),
        attachment_bytes: 0,
        validity_from_ms: None,
        validity_to_ms: None,
        revision_group: None,
        is_stale_revision: false,
    }
}

fn independent_impact_bits(
    tf: u32,
    document_length: u32,
    document_count: u32,
    document_frequency: u32,
    average_length: f32,
    k1: f32,
    length_b: f32,
    body_weight: f32,
) -> u32 {
    let norm = (1.0 - length_b + length_b * document_length as f32 / average_length).max(0.01);
    let weighted_tf = body_weight * tf as f32 / norm;
    let idf = (1.0
        + (document_count as f32 - document_frequency as f32 + 0.5)
            / (document_frequency as f32 + 0.5))
        .ln();
    (idf * (k1 + 1.0) * weighted_tf / (k1 + weighted_tf) * 1.0_f32).to_bits()
}

#[test]
fn ig01m_posting_and_impact_census_matches_independent_fixture() {
    // The oracle is a literal token/doc incidence table, not generated from the index export.
    let documents = [
        passage(11, "amber blue amber"),
        passage(29, "blue cyan"),
        passage(47, "amber cyan"),
    ];
    let engine = GenEngine::build(&documents, false, FrozenProfile::Qps);
    let mut jsonl = Vec::new();
    let summary = engine.ig01m_write_postings(&mut jsonl).unwrap();
    let rows = jsonl
        .split(|&byte| byte == b'\n')
        .filter(|line| !line.is_empty())
        .map(|line| serde_json::from_slice::<serde_json::Value>(line).unwrap())
        .collect::<Vec<_>>();

    let cfg = FrozenProfile::Qps.config();
    let average_length = 7.0_f32 / 3.0_f32;
    let df = 2_u32;
    let expected = [
        ("amber", [0_u32, 2], [11_u64, 47], [2_u32], [2_u32, 1_u32], [3_u32, 2_u32]),
        ("blue", [0_u32, 1], [11_u64, 29], [1_u32], [1_u32, 1_u32], [3_u32, 2_u32]),
        ("cyan", [1_u32, 2], [29_u64, 47], [1_u32], [1_u32, 1_u32], [2_u32, 2_u32]),
    ];
    let mut expected_bits = BTreeMap::<u32, u64>::new();

    for (term, ordinals, external_ids, gaps, tfs, lengths) in expected {
        let row = rows
            .iter()
            .find(|row| row["channel"] == "lexical" && row["term"] == term)
            .unwrap_or_else(|| panic!("missing lexical term {term}"));
        assert_eq!(row["stored_df"], df);
        assert_eq!(row["exact_posting_count"], ordinals.len());
        assert_eq!(row["internal_doc_ordinals"], serde_json::json!(ordinals));
        assert_eq!(row["external_doc_ids_in_posting_order"], serde_json::json!(external_ids));
        assert_eq!(row["internal_doc_gaps"], serde_json::json!(gaps));
        assert_eq!(row["posting_record_bytes"], ordinals.len() * summary["posting_record_size_bytes"].as_u64().unwrap() as usize);
        assert!(row["posting_capacity_bytes"].as_u64().unwrap() >= row["posting_record_bytes"].as_u64().unwrap());

        let actual_bits = row["impact_f32_bits"]
            .as_array()
            .unwrap()
            .iter()
            .map(|value| value.as_u64().expect("serialized f32 bit pattern"))
            .collect::<Vec<_>>();
        let expected_term_bits = tfs
            .into_iter()
            .zip(lengths)
            .map(|(tf, len)| u64::from(independent_impact_bits(
                tf, len, 3, df, average_length, cfg.k1, cfg.length_b, cfg.body_weight,
            )))
            .collect::<Vec<_>>();
        assert_eq!(actual_bits, expected_term_bits);
        for bits in expected_term_bits {
            *expected_bits.entry(bits).or_default() += 1;
        }
    }

    assert_eq!(engine.total_postings(), 6);
    assert_eq!(summary["posting_record_count"], 6);
    let mut actual_bit_rows = summary["impact_f32_bit_pattern_counts"].as_array().unwrap().clone();
    actual_bit_rows.sort_by_key(|row| row[0].as_u64().unwrap());
    let expected_bit_rows = expected_bits
        .iter()
        .map(|(&bits, &count)| serde_json::json!([bits, count]))
        .collect::<Vec<_>>();
    assert_eq!(actual_bit_rows, expected_bit_rows);

    let channels = summary["channels"].as_array().unwrap();
    assert_eq!(channels.len(), 5);
    assert_eq!(channels.iter().map(|row| row["channel"].as_str().unwrap()).collect::<Vec<_>>(),
        vec!["lexical", "alias", "morph", "stem", "compound"]);
    assert_eq!(channels.iter().map(|row| row["posting_record_count"].as_u64().unwrap()).sum::<u64>(), 6);
    assert!(channels.iter().skip(1).all(|row| row["posting_record_count"] == 0));
}
