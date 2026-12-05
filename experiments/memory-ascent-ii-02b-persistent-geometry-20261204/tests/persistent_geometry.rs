use memory_ascent_bc1::Database;
use phoenix_turboquant::{
    ArtifactAuthority, SearchKernel, SearchScratch, VerifiedQuantizedIndex,
    write_quantized_artifact_new,
};
use phoenix_turboquant_owned::VerifiedQuantizedIndex as OwnedIndex;

use memory_ascent_ii_02b_persistent_geometry::coordinate::resolve_ordinal;
use memory_ascent_ii_02b_persistent_geometry::fixture;
use memory_ascent_ii_02b_persistent_geometry::persistence::{
    GenerationState, initialize, inspect_generation, prepare_publication, publish,
};

#[test]
fn sqlite_generation_publishes_and_reopens_bound_representations() {
    let temporary = tempfile::tempdir().unwrap();
    let run = temporary.path().join("fixture");
    let fixture = fixture::create(&run).unwrap();
    assert_eq!(fixture.rows.len(), 4096);
    assert_eq!(fixture.vector_value_count, 4096 * 768);
    assert_eq!(fixture.vector_values_sha256.len(), 32);
    assert_eq!(fixture.sources[0].bytes, fixture.sources[1].bytes);
    assert_ne!(fixture.sources[0].reference, fixture.sources[1].reference);
    assert_eq!(fixture.rows[0].source_start, fixture.rows[1].source_start);
    assert_eq!(fixture.rows[0].source_end, fixture.rows[1].source_end);
    assert_ne!(fixture.rows[0].content_kind, fixture.rows[1].content_kind);

    let db_path = temporary.path().join("generation.sqlite");
    let stored = initialize(&db_path, &fixture).unwrap();
    let mut db = Database::open(&db_path).unwrap();
    let pending = prepare_publication(&db, &fixture, &stored, 2, None, true, "").unwrap();
    let receipt = publish(&mut db, &pending).unwrap();
    assert_eq!(receipt.revisions_created, 4);
    assert_eq!(receipt.relations_created, fixture.sources.len() + 4);
    let replay = publish(&mut db, &pending).unwrap();
    assert!(replay.replayed);
    assert_eq!(
        db.get_revision(&stored.exact).unwrap().payload_digest,
        sha256(&std::fs::read(&fixture.exact_path).unwrap())
    );
    assert_eq!(
        db.get_revision(&stored.quantized[0])
            .unwrap()
            .payload_digest,
        sha256(&std::fs::read(&fixture.quantized_paths[0].1).unwrap())
    );
    assert!(db.integrity_check().unwrap().is_ok());
    drop(db);
    let reopened = Database::open(&db_path).unwrap();
    assert!(reopened.get_revision(&pending.generation).is_ok());
    assert!(reopened.get_revision(&pending.active).is_ok());
}

#[test]
fn owned_packed_activation_matches_mapped_path_and_fails_closed() {
    let temporary = tempfile::tempdir().unwrap();
    let path = temporary.path().join("tiny.phxq1");
    let ids: Vec<u64> = (1..=32).collect();
    let vectors: Vec<f32> = (0..32 * 16)
        .map(|index| ((index % 29) as f32 - 14.0) / 64.0)
        .collect();
    let authority = ArtifactAuthority::synthetic(b"ii02b-rust-test");
    let _index = write_quantized_artifact_new(&path, authority, &ids, &vectors, 16, 2).unwrap();
    let bytes = std::fs::read(&path).unwrap();
    let mapped = VerifiedQuantizedIndex::open_expected(&path, Some(authority)).unwrap();
    let owned_authority = phoenix_turboquant_owned::ArtifactAuthority {
        source_artifact_hash: authority.source_artifact_hash,
        generation_hash: authority.generation_hash,
        source_set_hash: authority.source_set_hash,
        model_identity_hash: authority.model_identity_hash,
        model_asset_hash: authority.model_asset_hash,
        embedding_config_hash: authority.embedding_config_hash,
    };
    let owned = OwnedIndex::open_owned_bytes(&bytes, Some(owned_authority)).unwrap();
    let query = &vectors[..16];
    let mut file_scratch = SearchScratch::new(16, 12);
    let mut owned_scratch = phoenix_turboquant_owned::SearchScratch::new(16, 12);
    let mut file_hits = Vec::new();
    let mut owned_hits = Vec::new();
    mapped
        .search_into(
            query,
            12,
            SearchKernel::Auto,
            &mut file_scratch,
            &mut file_hits,
        )
        .unwrap();
    owned
        .search_into(
            query,
            12,
            phoenix_turboquant_owned::SearchKernel::Auto,
            &mut owned_scratch,
            &mut owned_hits,
        )
        .unwrap();
    assert_eq!(
        file_hits
            .iter()
            .map(|hit| (hit.row, hit.subject_id, hit.score.to_bits()))
            .collect::<Vec<_>>(),
        owned_hits
            .iter()
            .map(|hit| (hit.row, hit.subject_id, hit.score.to_bits()))
            .collect::<Vec<_>>()
    );
    let mut corrupt = bytes;
    *corrupt.last_mut().unwrap() ^= 1;
    assert!(OwnedIndex::open_owned_bytes(&corrupt, None).is_err());
}

#[test]
fn current_and_historical_generations_require_explicit_read_mode() {
    let temporary = tempfile::tempdir().unwrap();
    let run = temporary.path().join("fixture");
    let fixture = fixture::create(&run).unwrap();
    let db_path = temporary.path().join("validity.sqlite");
    let stored = initialize(&db_path, &fixture).unwrap();
    let mut db = Database::open(&db_path).unwrap();
    let q2 = prepare_publication(&db, &fixture, &stored, 2, None, true, "").unwrap();
    publish(&mut db, &q2).unwrap();
    let q2_current = inspect_generation(&db, &q2.generation, &stored.active_resource).unwrap();
    assert_eq!(q2_current.state, GenerationState::Current);
    assert!(q2_current.readable(false));

    let q4 = prepare_publication(
        &db,
        &fixture,
        &stored,
        4,
        Some(q2.generation.clone()),
        false,
        "",
    )
    .unwrap();
    publish(&mut db, &q4).unwrap();
    let q4_current = inspect_generation(&db, &q4.generation, &stored.active_resource).unwrap();
    let q2_historical = inspect_generation(&db, &q2.generation, &stored.active_resource).unwrap();
    assert_eq!(q4_current.state, GenerationState::Current);
    assert_eq!(q2_historical.state, GenerationState::Stale);
    assert!(!q2_historical.readable(false));
    assert!(q2_historical.readable(true));
    assert!(
        resolve_ordinal(&db, &q2.generation, &stored.active_resource, 5, false)
            .unwrap()
            .entry
            .is_none()
    );
    assert!(
        resolve_ordinal(&db, &q2.generation, &stored.active_resource, 5, true)
            .unwrap()
            .entry
            .is_some()
    );
    assert!(
        resolve_ordinal(&db, &q4.generation, &stored.active_resource, 5, false)
            .unwrap()
            .entry
            .is_some()
    );

    let unknown = memory_ascent_bc1::RevisionRef::new("missing-generation", "missing-v1");
    assert_eq!(
        inspect_generation(&db, &unknown, &stored.active_resource)
            .unwrap()
            .state,
        GenerationState::Unavailable
    );
}

fn sha256(bytes: &[u8]) -> [u8; 32] {
    use sha2::Digest as _;
    Sha256::digest(bytes).into()
}

use sha2::Sha256;
