//! GEN-V4-01B controls (directive section 7.4). Synthetic corpora only; public API only, except the
//! verification-only envelope override used for the adversarial control.

use gen_engine::competitive::Termination;
use gen_engine::entropy_math::EntropyArm;
use gen_engine::{
    CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, QueryWorkspace, StageTelemetry,
    TelemetryOff, V3Config,
};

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

fn plan(q: &str) -> QueryPlan<'_> {
    QueryPlan {
        query: q,
        pool: CandidatePoolPolicy::ExactLimit(150),
        menu_depth: 24,
        budget: DeliveryBudget { items: 24, bytes: 32_768, tokens: Some(1_500) },
    }
}

type Snap = Vec<(u64, f64)>;

fn run(engine: &GenEngine, ws: &mut QueryWorkspace, q: &str) -> Result<Snap, &'static str> {
    let mut off = TelemetryOff;
    let scored = engine.acquire_score(plan(q), ws, &mut off)?;
    let mut s = Vec::new();
    scored.candidate_snapshot_into(&mut s);
    Ok(s)
}

fn exhaustive_engine(ps: &[PassageRecord], base: V3Config) -> GenEngine {
    let mut c = base;
    c.structural_depth = usize::MAX;
    GenEngine::build_v3(ps, true, c).expect("build")
}

fn bits(s: &[(u64, f64)], k: usize) -> Vec<(u64, u64)> {
    s.iter().take(k).map(|(i, x)| (*i, x.to_bits())).collect()
}

/// Competitive top-k must equal the exhaustive top-k (identity and f64 bits) on the same inventory.
fn parity_case(name: &str, ps: &[PassageRecord], q: &str) -> Option<Termination> {
    let full = exhaustive_engine(ps, V3Config::v3_ab());
    let mut ws_x = full.workspace();
    ws_x.set_bound_audit(true);
    let x = match run(&full, &mut ws_x, q) {
        Err(reason) => {
            for k in [10usize, 24] {
                let mut ws = full.workspace();
                ws.set_competitive_k(Some(k));
                assert_eq!(run(&full, &mut ws, q), Err(reason), "{name}: refusal parity");
            }
            return None;
        }
        Ok(s) => s,
    };
    assert_eq!(ws_x.bound_audit().violations, 0, "{name}: exhaustive envelope violations");
    let mut last_term = None;
    for k in [10usize, 24] {
        let mut ws = full.workspace();
        ws.set_bound_audit(true);
        ws.set_competitive_k(Some(k));
        let c = run(&full, &mut ws, q).expect("competitive run");
        let cert = ws.competitive_certificate().clone();
        assert_eq!(bits(&c, k), bits(&x, k), "{name}: k={k} scalar top-k parity");
        assert_eq!(ws.bound_audit().violations, 0, "{name}: k={k} envelope violations");
        assert_eq!(cert.exact_scalar_topk, "CERTIFIED_INVENTORY_RELATIVE", "{name}: k={k} status");
        assert_eq!(cert.inventory_size, x.len(), "{name}: k={k} inventory size");
        last_term = Some(cert.termination);
    }
    last_term
}

fn lcg(seed: &mut u64) -> u64 {
    *seed ^= *seed << 13;
    *seed ^= *seed >> 7;
    *seed ^= *seed << 17;
    *seed
}

#[test]
fn parity_on_synthetic_controls() {
    // empty inventory: query shares no vocabulary with the corpus
    let ps: Vec<PassageRecord> = (0..20).map(|i| passage(i, "alpha beta gamma delta")).collect();
    parity_case("empty_inventory", &ps, "zzqq");

    // single candidate
    let one = vec![passage(7, "alpha beta gamma")];
    parity_case("single_candidate", &one, "alpha");

    // inventory smaller than k
    let three: Vec<PassageRecord> = (0..3).map(|i| passage(i, "alpha filler words here")).collect();
    let t = parity_case("below_k", &three, "alpha");
    assert_eq!(t, Some(Termination::InventoryBelowK), "below_k termination");

    // identical records: equal scores, ties resolved by internal index; no identity advantage
    let ties: Vec<PassageRecord> = (0..40).map(|i| passage(1000 + i, "alpha beta gamma delta")).collect();
    parity_case("identical_records_ties", &ties, "alpha beta");

    // single-group query with varying term counts
    let mut seed = 0x9E37_79B9_7F4A_7C15_u64;
    let single: Vec<PassageRecord> = (0..80)
        .map(|i| {
            let reps = (lcg(&mut seed) % 6) as usize;
            let mut text = String::new();
            for _ in 0..reps {
                text.push_str("alpha ");
            }
            text.push_str("filler words paddding pad");
            passage(i, &text)
        })
        .collect();
    parity_case("single_group_varied_counts", &single, "alpha");

    // high coherence: exact phrase in order versus reversed order versus scattered
    let mut phrase: Vec<PassageRecord> = Vec::new();
    for i in 0..60u64 {
        let text = match i % 3 {
            0 => "alpha beta gamma appears in order here",
            1 => "gamma alpha beta reversed order here",
            _ => "alpha filler beta filler gamma scattered",
        };
        phrase.push(passage(i, text));
    }
    parity_case("phrase_coherence_mix", &phrase, "alpha beta gamma");

    // mixed random corpus, one to four query groups
    let vocab = [
        "alpha", "beta", "gamma", "delta", "epsilon", "zeta", "eta", "theta", "iota", "kappa", "lambda", "mu", "nu",
        "xi", "omicron", "pi", "rho", "sigma", "tau", "upsilon", "phi", "chi", "psi", "omega", "red", "green", "blue",
        "cyan", "amber", "ivory",
    ];
    let mut seed2 = 0x1234_5678_9ABC_DEF0_u64;
    let mixed: Vec<PassageRecord> = (0..300u64)
        .map(|i| {
            let len = 20 + (lcg(&mut seed2) % 41) as usize;
            let words: Vec<&str> =
                (0..len).map(|_| vocab[(lcg(&mut seed2) % vocab.len() as u64) as usize]).collect();
            passage(i, &words.join(" "))
        })
        .collect();
    for q in ["alpha", "alpha beta", "gamma delta epsilon", "red green blue cyan"] {
        parity_case(&format!("mixed_{q}"), &mixed, q);
    }
}

#[test]
fn pruning_is_exercised_and_exact_on_mixed_corpus() {
    let vocab = ["alpha", "beta", "gamma", "delta", "epsilon", "zeta", "eta", "theta", "iota", "kappa"];
    let mut seed = 0xDEAD_BEEF_0BAD_F00D_u64;
    let ps: Vec<PassageRecord> = (0..400u64)
        .map(|i| {
            let len = 10 + (lcg(&mut seed) % 60) as usize;
            let words: Vec<&str> = (0..len).map(|_| vocab[(lcg(&mut seed) % vocab.len() as u64) as usize]).collect();
            passage(i, &words.join(" "))
        })
        .collect();
    let full = exhaustive_engine(&ps, V3Config::v3_ab());
    let mut pruned_any = false;
    for q in ["alpha beta", "gamma", "delta epsilon zeta", "eta theta iota kappa"] {
        let mut ws_x = full.workspace();
        let x = run(&full, &mut ws_x, q).expect("exhaustive");
        let mut ws = full.workspace();
        ws.set_competitive_k(Some(10));
        let c = run(&full, &mut ws, q).expect("competitive");
        assert_eq!(bits(&c, 10), bits(&x, 10), "pruning parity for {q}");
        pruned_any |= ws.competitive_certificate().pruned > 0;
    }
    assert!(pruned_any, "the bound must prune at least one candidate on this corpus");
}

#[test]
fn unsupported_admission_falls_back_with_declared_status() {
    let ps: Vec<PassageRecord> = (0..40).map(|i| passage(i, "alpha beta gamma filler")).collect();
    let mut cfg = V3Config::v3_0();
    cfg.structural_depth = usize::MAX;
    let engine = GenEngine::build_v3(&ps, true, cfg).expect("build tiered");
    let mut ws_x = engine.workspace();
    let x = run(&engine, &mut ws_x, "alpha beta").expect("exhaustive");
    let mut ws = engine.workspace();
    ws.set_competitive_k(Some(10));
    let c = run(&engine, &mut ws, "alpha beta").expect("competitive");
    let cert = ws.competitive_certificate();
    assert_eq!(cert.termination, Termination::FallbackUnsupported("NonContinuousAdmissionUnsupported"));
    assert_eq!(cert.exact_scalar_topk, "NOT_CERTIFIED_FALLBACK_EXHAUSTIVE");
    assert_eq!(bits(&c, usize::MAX), bits(&x, usize::MAX), "fallback equals exhaustive");
}

#[test]
fn additive_entropy_arm_falls_back_with_declared_status() {
    let ps: Vec<PassageRecord> = (0..40).map(|i| passage(i, "alpha beta gamma filler")).collect();
    let mut cfg = V3Config::v3_ab();
    cfg.structural_depth = usize::MAX;
    cfg.entropy = Some(EntropyArm::AddUnit);
    let engine = match GenEngine::build_v3(&ps, true, cfg) {
        Ok(e) => e,
        Err(reason) => {
            println!("entropy arm build refused: {reason}");
            return;
        }
    };
    let mut ws = engine.workspace();
    ws.set_competitive_k(Some(10));
    let _ = run(&engine, &mut ws, "alpha beta");
    assert_eq!(
        ws.competitive_certificate().termination,
        Termination::FallbackUnsupported("EntropyArmUnsupported")
    );
}

#[test]
fn adversarial_envelope_is_detected_by_audit_and_certificate() {
    let ps: Vec<PassageRecord> = (0..60).map(|i| passage(i, "alpha beta gamma filler words")).collect();
    let full = exhaustive_engine(&ps, V3Config::v3_ab());
    // exhaustive audit: an envelope of half the key must be violated by any candidate with final >= key
    let mut ws_x = full.workspace();
    ws_x.set_bound_audit(true);
    ws_x.set_k_override_control(Some(0.5));
    let _ = run(&full, &mut ws_x, "alpha beta").expect("exhaustive");
    assert!(ws_x.bound_audit().violations > 0, "audit must detect a broken envelope");
    // competitive run with the broken envelope must not be certified
    let mut ws = full.workspace();
    ws.set_k_override_control(Some(0.5));
    ws.set_competitive_k(Some(10));
    let _ = run(&full, &mut ws, "alpha beta").expect("competitive");
    let cert = ws.competitive_certificate();
    assert_eq!(cert.termination, Termination::FallbackBoundViolation);
    assert_eq!(cert.exact_scalar_topk, "NOT_CERTIFIED_BOUND_VIOLATION");
}

#[test]
fn proven_multiplier_lies_in_proof_range() {
    let ps: Vec<PassageRecord> = (0..30).map(|i| passage(i, "alpha beta gamma")).collect();
    for base in [V3Config::v3_a(), V3Config::v3_ab()] {
        let full = exhaustive_engine(&ps, base);
        let mut ws = full.workspace();
        ws.set_competitive_k(Some(10));
        let _ = run(&full, &mut ws, "alpha beta").expect("competitive");
        let k = ws.competitive_certificate().k_multiplier;
        assert!(k > 2.0 && k < 2.000_01, "K = {k:.12} outside (2, 2.00001)");
    }
}

#[test]
fn stage_telemetry_size_and_alignment_recorded() {
    let size = std::mem::size_of::<StageTelemetry>();
    let align = std::mem::align_of::<StageTelemetry>();
    println!("STAGE_TELEMETRY size_bytes={size} align_bytes={align}");
    assert!(size <= 512, "StageTelemetry exceeds the 512-byte ABI ceiling: {size}");
}
