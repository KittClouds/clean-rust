#![cfg(feature = "refinery_diagnostics")]

use genesis_core::{
    CompiledQuery, GenerationSpec, NativeIndex, SearchBudget, SourceRevisionInput,
    SUPPORTED_CONFIGURATION_ID,
};

fn fixture() -> Vec<SourceRevisionInput> {
    (0..256_u64)
        .map(|doc_id| SourceRevisionInput {
            namespace: "rf04-synthetic".into(),
            resource_id: format!("resource-{doc_id}"),
            doc_id,
            revision_id: 1,
            title: format!("Record {doc_id}"),
            text: "compact retrieval preserves exact source order and positional associations ".repeat(8),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        })
        .collect()
}

fn output(index: &NativeIndex) -> Vec<(u64, u64, u32, u32, u64)> {
    let query = CompiledQuery::from_text("compact retrieval exact source");
    let mut workspace = index.workspace();
    index
        .search(&mut workspace, &query, SearchBudget { candidate_limit: 128 })
        .unwrap()
        .hits()
        .map(|hit| {
            (
                hit.source.doc_id,
                hit.source.revision_id,
                hit.binding.span.start_byte,
                hit.binding.span.end_byte,
                hit.score_bits,
            )
        })
        .collect()
}

#[test]
fn exact_capacity_transfer_preserves_query_records_and_reduces_or_preserves_capacity() {
    let mut index = NativeIndex::build(
        GenerationSpec {
            generation_id: "rf04-scrooge-parity-v1".into(),
            configuration_id: SUPPORTED_CONFIGURATION_ID.into(),
            multi_field: true,
        },
        fixture(),
    )
    .unwrap();
    let before_output = output(&index);
    let before_capacity: usize = index
        .gen_engine()
        .allocation_anatomy()
        .into_iter()
        .map(|(_, _, capacity)| capacity)
        .sum();

    index.compact_exact_capacities();

    let after_capacity: usize = index
        .gen_engine()
        .allocation_anatomy()
        .into_iter()
        .map(|(_, _, capacity)| capacity)
        .sum();
    assert!(after_capacity <= before_capacity);
    assert_eq!(output(&index), before_output);
}
