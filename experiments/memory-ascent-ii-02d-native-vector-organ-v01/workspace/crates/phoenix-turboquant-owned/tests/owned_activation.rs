use phoenix_turboquant_owned::{
    write_quantized_artifact_new, ArtifactAuthority, SearchKernel, SearchScratch,
    VerifiedQuantizedIndex,
};

#[test]
fn owned_activation_matches_mapped_reader_and_rejects_corruption() {
    let directory = tempfile::tempdir().unwrap();
    let path = directory.path().join("fixture.phxq1");
    let ids: Vec<u64> = (1..=16).collect();
    let dimension = 16;
    let vectors: Vec<f32> = (0..ids.len() * dimension)
        .map(|index| (index as f32 + 1.0) / 128.0)
        .collect();
    let authority = ArtifactAuthority::synthetic(b"owned-byte-fixture");
    let _writer =
        write_quantized_artifact_new(&path, authority, &ids, &vectors, dimension, 4).unwrap();
    let bytes = std::fs::read(&path).unwrap();
    let mapped = VerifiedQuantizedIndex::open_expected(&path, Some(authority)).unwrap();
    let owned = VerifiedQuantizedIndex::open_owned_bytes(&bytes, Some(authority)).unwrap();
    let query = &vectors[..dimension];
    let mut mapped_scratch = SearchScratch::new(dimension, 8);
    let mut owned_scratch = SearchScratch::new(dimension, 8);
    let mut mapped_hits = Vec::new();
    let mut owned_hits = Vec::new();
    mapped
        .search_into(
            query,
            8,
            SearchKernel::Scalar,
            &mut mapped_scratch,
            &mut mapped_hits,
        )
        .unwrap();
    owned
        .search_into(
            query,
            8,
            SearchKernel::Scalar,
            &mut owned_scratch,
            &mut owned_hits,
        )
        .unwrap();
    assert_eq!(mapped_hits, owned_hits);

    let mut damaged = bytes;
    *damaged.last_mut().unwrap() ^= 0x80;
    assert!(VerifiedQuantizedIndex::open_owned_bytes(&damaged, Some(authority)).is_err());
    assert!(VerifiedQuantizedIndex::open_owned_bytes(&damaged[..8], None).is_err());
}
