//! Frozen IDX-COLD-01 entropy boundary.
//!
//! The diagnostic source must not silently discard an entropy arm on a compressed
//! positional representation. The nested reference remains the supported control.

use gen_engine::entropy_math::EntropyArm;
use gen_engine::{GenEngine, PassageRecord, V3Config};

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

fn corpus() -> Vec<PassageRecord> {
    (0..40)
        .map(|i| {
            passage(
                i,
                &format!(
                    "alpha{} beta gamma{} delta epsilon zeta{} eta theta",
                    i % 7,
                    i % 5,
                    i % 3
                ),
            )
        })
        .collect()
}

fn arms() -> [EntropyArm; 5] {
    [
        EntropyArm::PciCoverage,
        EntropyArm::PciLexical,
        EntropyArm::AddUnit,
        EntropyArm::AddMean { mu: 0.5 },
        EntropyArm::ResoEntropy,
    ]
}

#[cfg(not(any(feature = "idx_p0", feature = "idx_p1", feature = "idx_p2")))]
#[test]
fn nested_reference_accepts_each_frozen_entropy_arm() {
    let passages = corpus();
    for arm in arms() {
        let config = V3Config::entropy_arm(arm.label(), arm);
        let engine = GenEngine::build_v3(&passages, true, config)
            .unwrap_or_else(|error| panic!("{} must be supported by R0: {error}", arm.label()));
        assert!(
            engine.entropy_index().is_some(),
            "{} was accepted but its entropy channel is absent",
            arm.label()
        );
    }
}

#[cfg(any(feature = "idx_p1", feature = "idx_p2"))]
#[test]
fn compressed_layouts_refuse_each_frozen_entropy_arm_without_fallback() {
    let passages = corpus();
    for arm in arms() {
        let config = V3Config::entropy_arm(arm.label(), arm);
        match GenEngine::build_v3(&passages, true, config) {
            Err(error) => assert!(
                error.starts_with("EntropyArmUnsupported:"),
                "{} returned an unexpected refusal: {error}",
                arm.label()
            ),
            Ok(engine) => panic!(
                "{} silently built compressed layout with entropy_index={}",
                arm.label(),
                engine.entropy_index().is_some()
            ),
        }
    }
}

#[cfg(any(feature = "idx_p1", feature = "idx_p2"))]
#[test]
fn compressed_layouts_build_the_non_entropy_control_without_fallback() {
    let engine = GenEngine::build_v3(&corpus(), true, V3Config::v3_ab())
        .expect("ordinary compressed reference build");
    assert!(
        engine.entropy_index().is_none(),
        "ordinary compressed reference unexpectedly carries an entropy channel"
    );
}
