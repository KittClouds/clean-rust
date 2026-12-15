//! IDX-COLD-01 compatibility boundary: compressed positional layouts do not implement the
//! GEN-V3-ENTROPY PCI channel. Entropy configurations must fail explicitly under every IDX
//! layout (never silently build an engine without the requested channel), and must keep
//! building normally on the nested reference.

use gen_engine::entropy_math::EntropyArm;
use gen_engine::{GenEngine, PassageRecord, V3Config};

fn passage(id: u64, text: &str) -> PassageRecord {
    PassageRecord {
        id,
        title: String::new(),
        text: text.to_string(),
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
                &format!("alpha{} beta gamma{} delta epsilon zeta{} eta theta", i % 7, i % 5, i % 3),
            )
        })
        .collect()
}

#[cfg(not(any(feature = "idx_p0", feature = "idx_p1", feature = "idx_p2")))]
#[test]
fn nested_reference_builds_the_entropy_channel() {
    let cfg = V3Config::entropy_arm("E4 RESO-ENT", EntropyArm::ResoEntropy);
    let e = GenEngine::build_v3(&corpus(), true, cfg).expect("nested entropy build");
    assert!(e.entropy_index().is_some(), "nested reference must carry the entropy channel");
}

#[cfg(any(feature = "idx_p0", feature = "idx_p1", feature = "idx_p2"))]
#[test]
fn idx_layouts_refuse_every_entropy_arm_with_a_typed_error() {
    for arm in [
        EntropyArm::PciCoverage,
        EntropyArm::PciLexical,
        EntropyArm::AddUnit,
        EntropyArm::AddMean { mu: 0.5 },
        EntropyArm::ResoEntropy,
    ] {
        let cfg = V3Config::entropy_arm("entropy refusal probe", arm);
        match GenEngine::build_v3(&corpus(), true, cfg) {
            Err(reason) => assert!(
                reason.starts_with("EntropyArmUnsupported"),
                "{}: unexpected refusal text {reason}",
                arm.label()
            ),
            Ok(_) => panic!("{}: IDX layout built an entropy arm silently", arm.label()),
        }
    }
}

#[cfg(any(feature = "idx_p0", feature = "idx_p1", feature = "idx_p2"))]
#[test]
fn idx_layouts_without_entropy_build_and_carry_no_entropy_channel() {
    let e = GenEngine::build_v3(&corpus(), true, V3Config::v3_ab()).expect("idx build");
    assert!(e.entropy_index().is_none(), "IDX layouts must not silently carry an entropy channel");
}
