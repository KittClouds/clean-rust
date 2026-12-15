use chiasma_bci01::checker;
use chiasma_bci01::cover;
use chiasma_bci01::explicit;
use chiasma_bci01::model::{Model, Operation, Population};
use chiasma_bci01::runtime::CompiledBody;
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;
use std::fs;

fn model(id: &str, verdict: Vec<u8>, a: Operation, b: Operation) -> Model {
    let mut operations = BTreeMap::new();
    operations.insert("a".to_string(), a);
    operations.insert("b".to_string(), b);
    Model {
        id: id.into(),
        stratum: "control".into(),
        world_count: verdict.len(),
        verdict,
        operations,
    }
}

fn charter_four_world() -> Model {
    model(
        "charter-four-world",
        vec![0, 0, 0, 1],
        Operation {
            next: vec![1, 0, 2, 3],
            receipt: vec![0, 0, 0, 1],
        },
        Operation {
            next: vec![2, 3, 2, 2],
            receipt: vec![1, 1, 0, 1],
        },
    )
}

fn rotating_eye(n: usize) -> Model {
    let a_next = (0..n).map(|x| ((x + 1) % n) as u8).collect();
    let a = Operation {
        next: a_next,
        receipt: vec![0; n],
    };
    let b = Operation {
        next: (0..n).map(|x| x as u8).collect(),
        receipt: (0..n).map(|x| u8::from(x == 0)).collect(),
    };
    model(&format!("rotating-eye-n{n}"), vec![0; n], a, b)
}

#[test]
fn four_world_quotient_and_cover_control_match_the_charter() {
    let model = charter_four_world();
    let candidate = explicit::compile(&model).expect("four-world compile");
    let checked = checker::verify(&model, &candidate).expect("independent direct-set check");
    let binding = [7u8; 32];
    let body_bytes =
        CompiledBody::encode(&candidate, model.world_count, binding).expect("encode runtime body");
    let body = CompiledBody::decode(&body_bytes).expect("decode runtime body");
    assert_eq!(
        checker::verify_compiled_runtime(&model, &body, binding)
            .expect("direct runtime parity")
            .transitions_checked,
        64
    );
    assert!(
        checker::verify_compiled_runtime(&model, &body, [8u8; 32]).is_err(),
        "wrong contract binding must fail closed"
    );
    assert_eq!(checked.cells_checked, 16);
    assert_eq!(checked.quotient_states, 16);

    let cover = cover::compatible_cover(&model).expect("compatible cover");
    assert_eq!(cover.maximal_regions, vec![0b0101, 0b0110, 0b1000]);
    assert!(cover.coverage_holds);
    assert!(cover.successor_closure_holds);

    let start = 0b0101u16; // {A,C}
    let after_first = model.step(start, 1, 1);
    let after_second = model.step(after_first, 1, 1);
    assert_eq!(after_first, 0b0100); // {C}
    assert_eq!(after_second, 0); // impossible modeled receipt
    let extensions: Vec<u16> = cover
        .maximal_regions
        .iter()
        .copied()
        .filter(|r| r & 0b0100 != 0)
        .collect();
    assert_eq!(extensions, vec![0b0101, 0b0110]);
    assert!(
        extensions
            .iter()
            .all(|region| model.step(*region, 1, 1) != 0)
    );

    let hull = cover::check_hull_laws(&model, &candidate);
    assert!(hull.all_laws_hold);
}

#[test]
fn rotating_eye_frozen_family_requires_every_explicit_cell() {
    for n in 2..=8 {
        let model = rotating_eye(n);
        let candidate = explicit::compile(&model).expect("rotating-eye compile");
        assert_eq!(candidate.representatives.len(), 1usize << n, "n={n}");
        checker::verify(&model, &candidate).expect("rotating-eye independent check");
        let body_bytes =
            CompiledBody::encode(&candidate, n, [0u8; 32]).expect("encode rotating body");
        let body = CompiledBody::decode(&body_bytes).expect("decode rotating body");
        assert_eq!(
            checker::verify_compiled_runtime(&model, &body, [0u8; 32])
                .expect("runtime parity")
                .transitions_checked,
            (1usize << n) * 4
        );
    }
}

#[test]
fn all_frozen_stage_a_models_pass_independent_native_checks() {
    let root = env!("CARGO_MANIFEST_DIR");
    let path = format!("{root}/data/FROZEN-EXPLICIT-MODELS-V01.json");
    let bytes = fs::read(path).expect("read frozen Stage A population");
    let digest = format!("{:x}", Sha256::digest(&bytes));
    assert_eq!(
        digest,
        "523c546dd196bdac3522d9963d5b95bd09fc2f9627788d94a8f4a9f7da1e1ea7"
    );
    let population: Population =
        serde_json::from_slice(&bytes).expect("parse frozen Stage A population");
    assert_eq!(population.models.len(), 64);
    for model in &population.models {
        let candidate = explicit::compile(model).expect("frozen model compile");
        let check = checker::verify(model, &candidate).expect("direct-set parity");
        let binding = [model.world_count as u8; 32];
        let body_bytes = CompiledBody::encode(&candidate, model.world_count, binding)
            .expect("encode frozen runtime");
        let body = CompiledBody::decode(&body_bytes).expect("decode frozen runtime");
        assert_eq!(
            checker::verify_compiled_runtime(model, &body, binding)
                .expect("compiled runtime parity")
                .transitions_checked,
            1024,
            "{}",
            model.id
        );
        assert_eq!(check.cells_checked, 256, "{}", model.id);
        assert_eq!(check.transitions_checked, 1024, "{}", model.id);
        let cover = cover::compatible_cover(model).expect("cover");
        assert!(
            cover.coverage_holds && cover.successor_closure_holds,
            "{}",
            model.id
        );
        let hull = cover::check_hull_laws(model, &candidate);
        assert!(hull.all_laws_hold, "{}", model.id);
        let seams = cover::seam_atlas(model, &candidate).expect("seams");
        assert!(
            seams.menus.iter().all(
                |menu| menu.reconstruction_language_sufficient == menu.view_language_sufficient
            ),
            "{}",
            model.id
        );
    }
}
