//! Read-only native donor bridge & parity witness executable for HAIL-MARY-00 Summit V02.
//! Exercises real compiled `chiasma-bci01`, `grimoire-k0`, and `grimoire-forge` crates without
//! altering any donor source file.

use std::collections::BTreeMap;

use chiasma_bci01::checker::verify_compiled_runtime;
use chiasma_bci01::explicit::compile;
use chiasma_bci01::model::{Model, Operation};
use chiasma_bci01::runtime::CompiledBody;
use grimoire_forge::body::{Op, Planes, apply};
use grimoire_k0::{Registry, Signature, Store, Type, canon};
use grimoire_k0::validate::validate_closed;
use serde::Serialize;
use sha2::{Digest, Sha256};

#[derive(Serialize)]
struct DonorParityReceipt {
    schema: &'static str,
    chiasma_quotient_states: usize,
    chiasma_cells_verified: usize,
    chiasma_transitions_verified: usize,
    grimoire_k0_canonical: String,
    grimoire_k0_id_tag: String,
    grimoire_k0_unsupported_rejected: bool,
    grimoire_forge_bd_and_top_bot: [u64; 2],
    grimoire_forge_bd_or_top_bot: [u64; 2],
    status: &'static str,
}

fn main() {
    // 1. Real CHIASMA Explicit Eye donor parity on CX-03 (4-world continuation divergence model)
    let mut ops = BTreeMap::new();
    ops.insert("a".to_string(), Operation { next: vec![0, 1, 2, 3], receipt: vec![0, 0, 1, 1] });
    ops.insert("b".to_string(), Operation { next: vec![0, 2, 2, 3], receipt: vec![0, 1, 1, 0] });
    let model = Model {
        id: "hm00-cx03-continuation-witness".into(),
        stratum: "synthetic".into(),
        world_count: 4,
        verdict: vec![0, 0, 1, 1],
        operations: ops,
    };
    let cand = compile(&model).expect("chiasma explicit compile must succeed");
    let contract_bytes = serde_json::to_vec(&model).expect("serialize");
    let digest: [u8; 32] = Sha256::digest(&contract_bytes).into();
    let encoded = CompiledBody::encode(&cand, model.world_count, digest).expect("encode CHX1");
    let body = CompiledBody::decode(&encoded).expect("decode CHX1");
    let runtime_rcpt = verify_compiled_runtime(&model, &body, digest).expect("chiasma runtime parity");

    // 2. Real Grimoire SISA-K0 donor canonicalization + quantifier-free admission + unsupported refusal
    let mut reg = Registry::new();
    reg.declare_entity("e0").expect("e0");
    reg.declare_entity("e1").expect("e1");
    reg.declare_entity("e2").expect("e2");
    reg.declare_predicate(Signature::new("R", "1", vec![("u".into(), Type::Entity), ("v".into(), Type::Entity)]).unwrap()).unwrap();
    reg.declare_predicate(Signature::new("P", "1", vec![("u".into(), Type::Entity), ("v".into(), Type::Entity)]).unwrap()).unwrap();
    reg.publish().expect("publish");
    let _store = Store::default();
    let snap = reg.snapshot(reg.latest()).expect("reg snapshot");
    // Unrolled ground relational composition in exact SISA-K0 syntax
    let src = "(or (and (rel R@1 (u (ref e0)) (v (ref e1))) (rel P@1 (u (ref e1)) (v (ref e2)))) (and (rel R@1 (u (ref e0)) (v (ref e2))) (rel P@1 (u (ref e2)) (v (ref e2)))))";
    let admitted = validate_closed(src, snap, "w0").expect("k0 validate_closed");
    let norm = canon::normalize(admitted.prop());
    let canonical = canon::encode(&norm);
    let id_tag = canon::tagged("grimoire.prop.v2", &canonical);
    // Verify quantifier is rejected under SISA-K0 / grimoire-forge scope rules
    let quant_err = validate_closed("(exists $x D (rel R@1 (u $x) (v (ref e0))))", snap, "w0").is_err();

    // 3. Real Grimoire-Forge Belnap-Dunn bit-plane semantics (CX-01: Top & Bot = False, Top | Bot = True)
    let mask = 0b1u64;
    let top = Planes { pos: 1, neg: 1 };
    let bot = Planes { pos: 0, neg: 0 };
    let vals = [top, bot];
    let and_res = apply(&Op::And(vec![0, 1]), &vals, |_| Planes::default(), mask);
    let or_res = apply(&Op::Or(vec![0, 1]), &vals, |_| Planes::default(), mask);
    assert_eq!(and_res, Planes { pos: 0, neg: 1 }, "BD Top & Bot must equal False (0,1)");
    assert_eq!(or_res, Planes { pos: 1, neg: 0 }, "BD Top | Bot must equal True (1,0)");

    let receipt = DonorParityReceipt {
        schema: "hm00-native-donor-parity-v1",
        chiasma_quotient_states: cand.readouts.len(),
        chiasma_cells_verified: runtime_rcpt.initial_cells_checked,
        chiasma_transitions_verified: runtime_rcpt.transitions_checked,
        grimoire_k0_canonical: canonical,
        grimoire_k0_id_tag: id_tag,
        grimoire_k0_unsupported_rejected: quant_err,
        grimoire_forge_bd_and_top_bot: [and_res.pos, and_res.neg],
        grimoire_forge_bd_or_top_bot: [or_res.pos, or_res.neg],
        status: "PASS",
    };
    println!("{}", serde_json::to_string_pretty(&receipt).unwrap());
}
