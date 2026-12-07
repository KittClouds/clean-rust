use std::fs;

use super::*;

#[test]
fn mapped_bundle_roundtrips_into_frozen_query_api() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("synthetic.gidx");
    let docs = [
        DocumentInput {
            doc_id: 9,
            revision_id: 3,
            title: "second".into(),
            text: "Ryan opens the door".into(),
        },
        DocumentInput {
            doc_id: 2,
            revision_id: 7,
            title: "first".into(),
            text: "Ryan remembers the door".into(),
        },
    ];
    Index::write_artifact(&path, &docs, true).unwrap();
    let index = Index::open(&path).unwrap();
    let mut workspace = QueryWorkspace::new(&index);
    let response = index
        .query(
            &mut workspace,
            &CompiledQuery::from_text("Ryan door"),
            SearchBudget::default(),
        )
        .unwrap();

    assert_eq!(index.document_count(), 2);
    assert_eq!(response.hits.len(), 2);
    let first_doc = response
        .hits
        .iter()
        .find(|hit| hit.source.doc_id == 2)
        .unwrap();
    assert_eq!(first_doc.source.revision_id, 7);
    assert_eq!(first_doc.source.span.len(), genesis_types::SourceBytes(23));
    assert!(response.hits.iter().all(|hit| hit.score().is_finite()));
    assert_eq!(response.coverage.missing_source_binding_count, 0);
    assert_eq!(
        response.positional_profile,
        PositionalProfile::IdxP1SpanCodec
    );
    assert_eq!(response.winner_retention, index.winner_retention());
    assert!(workspace.raw_capacity() >= response.coverage.candidate_count_returned);
}

#[test]
fn artifact_is_immutable_and_corruption_fails_closed() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("immutable.gidx");
    let docs = [DocumentInput {
        doc_id: 1,
        revision_id: 1,
        title: "one".into(),
        text: "alpha beta".into(),
    }];
    Index::write_artifact(&path, &docs, false).unwrap();
    assert!(Index::write_artifact(&path, &docs, false).is_err());

    let mut bytes = fs::read(&path).unwrap();
    let last = bytes.len() - 1;
    bytes[last] ^= 1;
    fs::write(&path, bytes).unwrap();
    assert!(matches!(
        Index::open_verified(&path),
        Err(GenesisError::IntegrityMismatch(_))
    ));
}
