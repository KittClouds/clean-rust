#[cfg(test)]
mod tests {
    use gen_engine::{
        direct_runtime::DenseIndex,
        engine::VariantConfig,
        PassageRecord,
    };
    use std::collections::BTreeSet;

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

    #[test]
    fn sparse_external_ids_roundtrip_through_internal_ordinal_codec() {
        let docs = [
            passage(9_001, "quartz alpha"),
            passage(7, "cedar"),
            passage(5_000_000_123, "quartz beta"),
            passage(42, "quartz"),
        ];
        let index = DenseIndex::build(&docs, false, VariantConfig::incumbent());

        let mut term_ids = Vec::new();
        let mut posting_rows = Vec::new();
        index.ig01m_visit_postings(
            |channel, term_id, text, _, _| {
                if channel == 0 && text == Some("quartz") {
                    term_ids.push(term_id);
                }
            },
            |channel, term_id, external_id, _, _| {
                if channel == 0 {
                    posting_rows.push((term_id, external_id));
                }
            },
        );
        assert_eq!(term_ids.len(), 1);
        let quartz_id = term_ids[0];
        let decoded_external_ids: Vec<u64> = posting_rows
            .into_iter()
            .filter_map(|(term_id, external_id)| (term_id == quartz_id).then_some(external_id))
            .collect();

        // Independent oracle: sort source documents by external ID to obtain internal ordinals;
        // only ordinals 1, 2, 3 contain "quartz" and map back to these exact u64 identities.
        let internal_ordinal_oracle = vec![42, 9_001, 5_000_000_123];
        assert_eq!(decoded_external_ids, internal_ordinal_oracle);

        let mut scratch = index.new_scratch();
        let mut retrieved = Vec::new();
        let _count = index.search_into("quartz", 8, &mut scratch, &mut retrieved).unwrap();
        assert_eq!(retrieved.len(), 3);
        assert_eq!(retrieved.iter().copied().collect::<BTreeSet<_>>(),
                   internal_ordinal_oracle.into_iter().collect());
    }
}
