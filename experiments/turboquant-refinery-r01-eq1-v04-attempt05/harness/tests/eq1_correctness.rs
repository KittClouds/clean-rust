use turboquant_r01_eq1_harness::fixtures::{make_vectors, Geometry};
use turboquant_r01_eq1_harness::{assert_equivalent, encode, make_pool, Encoded, Treatment};

#[test]
fn direct_construction_matches_frozen_baseline_for_partial_blocks() {
    let cases = [
        (Geometry::Isotropic, 8usize, 7usize),
        (Geometry::Clustered, 256, 9),
        (Geometry::Anisotropic, 768, 1),
        (Geometry::NearTied, 768, 17),
    ];
    for (geometry, dimension, rows) in cases {
        let vectors = make_vectors(geometry, rows, dimension);
        for bits in [2, 4] {
            for workers in [1, 8] {
                let pool = make_pool(workers).unwrap();
                let baseline = pool
                    .install(|| encode(Treatment::Baseline, &vectors, rows, dimension, bits))
                    .unwrap();
                let direct = pool
                    .install(|| encode(Treatment::Direct, &vectors, rows, dimension, bits))
                    .unwrap();
                assert_equivalent(&baseline, &direct).unwrap();
                if let Encoded::Direct(result) = direct {
                    assert_eq!(result.padded_count, rows.next_multiple_of(8));
                    for row in rows..result.padded_count {
                        let groups = dimension / (8 / bits as usize);
                        let block = row / 8;
                        let lane = row % 8;
                        for group in 0..groups {
                            assert_eq!(result.codes[(block * groups + group) * 8 + lane], 0);
                        }
                    }
                } else {
                    panic!("direct treatment produced baseline type");
                }
            }
        }
    }
}

#[test]
fn direct_construction_preserves_invalid_input_error_variants() {
    let cases: [(&[f32], usize, usize, u8); 5] = [
        (&[], 0, 8, 3),
        (&[], 0, 0, 2),
        (&[], 0, 10, 2),
        (&[0.0; 7], 1, 8, 2),
        (&[f32::NAN; 8], 1, 8, 2),
    ];
    for (values, rows, dimension, bits) in cases {
        let baseline = phoenix_turboquant::encode_vectors(values, rows, dimension, bits)
            .err()
            .map(|error| format!("{error:?}"));
        let direct =
            phoenix_turboquant_candidate::encode_vectors_direct(values, rows, dimension, bits)
                .err()
                .map(|error| format!("{error:?}"));
        assert_eq!(baseline, direct);
    }
}

#[test]
fn direct_artifact_writer_preserves_identifier_error_precedence() {
    let directory = tempfile::tempdir().unwrap();
    let baseline_path = directory.path().join("baseline.phxq1");
    let candidate_path = directory.path().join("candidate.phxq1");
    let invalid_ids = [2u64, 1u64];
    let invalid_vectors = [0.0f32; 1];
    let baseline_authority =
        phoenix_turboquant::ArtifactAuthority::synthetic(b"eq1-writer-validation");
    let candidate_authority =
        phoenix_turboquant_candidate::ArtifactAuthority::synthetic(b"eq1-writer-validation");

    let baseline = phoenix_turboquant::write_quantized_artifact_new(
        &baseline_path,
        baseline_authority,
        &invalid_ids,
        &invalid_vectors,
        8,
        2,
    )
    .err()
    .map(|error| format!("{error:?}"));
    let candidate = phoenix_turboquant_candidate::write_quantized_artifact_direct_new(
        &candidate_path,
        candidate_authority,
        &invalid_ids,
        &invalid_vectors,
        8,
        2,
    )
    .err()
    .map(|error| format!("{error:?}"));

    assert_eq!(baseline, candidate);
    assert_eq!(baseline.as_deref(), Some("NonCanonicalIds"));
    assert!(!baseline_path.exists());
    assert!(!candidate_path.exists());
}
