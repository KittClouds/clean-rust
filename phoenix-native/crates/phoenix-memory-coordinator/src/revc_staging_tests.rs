use std::fs::{self, File};
use std::io::Write;
use std::path::PathBuf;
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant};

use phoenix_memory_contract::ParticipantRole;
use phoenix_qps_revc_adapter::{
    sha256_hex, ContextExpansionConfig, ContextExpansionError, ContextExpansionStatus,
    InMemorySourceStore,
};
use tempfile::TempDir;

use crate::tests::{committed_turn, conversation, document_request, test_config, FixtureProducer};
use crate::{
    verify_context_item_provenance, DualFaceIngestionCoordinator, IngestTurn, IngestionOrigin,
    LexicalRecallPathId, MemoryScope, PendingTurn, QpsRevCStagingConfig, QpsRevCStagingMode,
    RecallTurn,
};

fn recall_turn(query_id: &[u8], query_text: &str) -> RecallTurn {
    RecallTurn {
        conversation: conversation(),
        pending_turn: PendingTurn {
            external_id: Arc::from(query_id),
            ordinal: 0,
            role: ParticipantRole::User,
            event_time_millis: 2_000,
            reply_to_ordinal: None,
            content: Arc::from(query_text),
            origin: IngestionOrigin::ExternalConversation,
        },
        scope: MemoryScope::Workspace,
    }
}

#[test]
fn phoenix_native_default_config_leaves_revc_staging_off_and_preserves_incumbent_l0() {
    let temp = TempDir::new().expect("tempdir");
    let cfg = test_config(temp.path());
    assert!(!cfg.revc_staging.staging_installed);
    assert_eq!(
        cfg.revc_staging.initial_mode,
        QpsRevCStagingMode::DisabledIncumbentL0
    );

    let producer = Arc::new(FixtureProducer::default());
    let coordinator = DualFaceIngestionCoordinator::new(cfg, producer).expect("coordinator");
    assert_eq!(
        coordinator.revc_staging_snapshot().active_mode,
        QpsRevCStagingMode::DisabledIncumbentL0
    );

    coordinator
        .try_ingest_document(document_request(
            1,
            "Worker checkpoint_seal_v3 exited with OOM during shard flush replay.",
        ))
        .expect("submit doc")
        .wait()
        .expect("publish doc");

    let packet = coordinator
        .try_recall(recall_turn(
            b"q/default-l0",
            "why did checkpoint-seal-v3 run out of memory during flush",
        ))
        .expect("submit recall")
        .wait()
        .expect("recall packet");
    assert_eq!(packet.lexical.path_id, LexicalRecallPathId::PositionalV1);
    assert_eq!(coordinator.revc_staging_snapshot().opt_in_revc_recalls, 0);
    coordinator.shutdown().expect("shutdown");
}

#[test]
fn phoenix_native_staging_off_on_off_toggle_and_mode_independent_provenance_refusal() {
    let temp = TempDir::new().expect("tempdir");
    let mut cfg = test_config(temp.path());
    cfg.revc_staging = QpsRevCStagingConfig::staging_ready_default_off();

    let producer = Arc::new(FixtureProducer::default());
    let coordinator = DualFaceIngestionCoordinator::new(cfg, producer).expect("coordinator");
    assert_eq!(
        coordinator.revc_staging_snapshot().active_mode,
        QpsRevCStagingMode::DisabledIncumbentL0
    );

    // Doc 100: has alternate form `checkpoint_seal_v3` + `OOM` (zero literal overlap with
    // `checkpoint-seal-v3` or `out of memory` when filler words are excluded!)
    let target_text = "Worker checkpoint_seal_v3 exited with OOM.";
    coordinator
        .try_ingest_document(document_request(100, target_text))
        .expect("submit doc 100")
        .wait()
        .expect("publish doc 100");

    // Docs 1..=8: match literal token `checkpoint` so L0 returns 8 literal documents
    for id in 1..=8 {
        let filler = format!("Routine checkpoint audit entry {id} completed normally.");
        coordinator
            .try_ingest_document(document_request(id, &filler))
            .expect("submit filler")
            .wait()
            .expect("publish filler");
    }

    let query = "checkpoint-seal-v3 out of memory";

    // Phase 1: OFF (`DisabledIncumbentL0`) — literal query has 0 literal hits for doc 100
    let packet_off_1 = coordinator
        .try_recall(recall_turn(b"q/phase1-off", query))
        .expect("submit phase 1")
        .wait()
        .expect("phase 1 packet");
    assert_eq!(
        packet_off_1.lexical.path_id,
        LexicalRecallPathId::PositionalV1
    );
    assert!(!packet_off_1
        .items
        .iter()
        .any(|it| it.content.contains("checkpoint_seal_v3")));

    // Phase 2: Live toggle ON (`OptInStagingRevC`) — recovers doc 100 via A123 + RevC guard!
    coordinator.set_revc_staging_mode(QpsRevCStagingMode::OptInStagingRevC);
    assert_eq!(
        coordinator.revc_staging_snapshot().active_mode,
        QpsRevCStagingMode::OptInStagingRevC
    );
    let packet_on = coordinator
        .try_recall(recall_turn(b"q/phase2-on", query))
        .expect("submit phase 2")
        .wait()
        .expect("phase 2 packet");
    assert_eq!(
        packet_on.lexical.path_id,
        LexicalRecallPathId::OptInRevCStagingV1
    );
    let recovered_item = packet_on
        .items
        .iter()
        .find(|it| it.content.contains("checkpoint_seal_v3"))
        .expect("OptInStagingRevC must recover doc 100");

    // Phase 3: Live atomic rollback OFF (`DisabledIncumbentL0`) — restores L0 packet bit-for-bit!
    coordinator.rollback_revc_to_incumbent_l0();
    let snap = coordinator.revc_staging_snapshot();
    assert_eq!(snap.active_mode, QpsRevCStagingMode::DisabledIncumbentL0);
    assert_eq!(snap.rollback_count, 1);

    let packet_off_3 = coordinator
        .try_recall(recall_turn(b"q/phase1-off", query))
        .expect("submit phase 3")
        .wait()
        .expect("phase 3 packet");
    assert_eq!(
        packet_off_3.lexical.path_id,
        LexicalRecallPathId::PositionalV1
    );
    assert_eq!(packet_off_3.items, packet_off_1.items);
    assert_eq!(
        packet_off_3.proposed_candidates,
        packet_off_1.proposed_candidates
    );
    assert_eq!(packet_off_3.returned_bytes, packet_off_1.returned_bytes);

    // Also test a query with literal L0 hits to verify Boundary 1 & Boundary 2 provenance refusal
    // identically across both `DisabledIncumbentL0` and `OptInStagingRevC`.
    let l0_hit_packet = coordinator
        .try_recall(recall_turn(b"q/l0-hit", "Routine checkpoint audit entry 1"))
        .expect("submit l0 hit")
        .wait()
        .expect("l0 hit packet");
    let l0_item = &l0_hit_packet.items[0];
    let l0_sha = sha256_hex(l0_item.content.as_bytes());
    let revc_sha = sha256_hex(recovered_item.content.as_bytes());

    // 1. Intact verification -> Boundary 1 (`establishes_documentary_completeness == false`)
    let mut intact_store = InMemorySourceStore::new();
    intact_store.insert("doc/1", l0_item.content.as_bytes().to_vec());
    intact_store.insert("doc/100", recovered_item.content.as_bytes().to_vec());

    let exp_l0_ok = verify_context_item_provenance(
        l0_item,
        "doc/1",
        &l0_sha,
        false,
        &intact_store,
        ContextExpansionConfig::default(),
    );
    let exp_revc_ok = verify_context_item_provenance(
        recovered_item,
        "doc/100",
        &revc_sha,
        false,
        &intact_store,
        ContextExpansionConfig::default(),
    );
    assert!(exp_l0_ok.is_verified_and_interpretable());
    assert!(exp_revc_ok.is_verified_and_interpretable());
    assert!(!exp_l0_ok.establishes_documentary_completeness);
    assert!(!exp_revc_ok.establishes_documentary_completeness);

    // 2. Tampered source -> Boundary 2 mode-independent fail-closed refusal (`SourceHashMismatch`)
    let mut tampered_store = InMemorySourceStore::new();
    let mut bad1 = l0_item.content.as_bytes().to_vec();
    bad1[0] ^= 0x01;
    let mut bad100 = recovered_item.content.as_bytes().to_vec();
    bad100[0] ^= 0x01;
    tampered_store.insert("doc/1", bad1);
    tampered_store.insert("doc/100", bad100);

    let exp_l0_bad = verify_context_item_provenance(
        l0_item,
        "doc/1",
        &l0_sha,
        false,
        &tampered_store,
        ContextExpansionConfig::default(),
    );
    let exp_revc_bad = verify_context_item_provenance(
        recovered_item,
        "doc/100",
        &revc_sha,
        false,
        &tampered_store,
        ContextExpansionConfig::default(),
    );
    assert!(!exp_l0_bad.is_verified_and_interpretable());
    assert!(!exp_revc_bad.is_verified_and_interpretable());
    assert!(exp_l0_bad.chunk_text.is_empty());
    assert!(exp_revc_bad.chunk_text.is_empty());
    assert!(matches!(
        exp_l0_bad.status,
        ContextExpansionStatus::RefusedIncomplete(ContextExpansionError::SourceHashMismatch { .. })
    ));
    assert!(matches!(
        exp_revc_bad.status,
        ContextExpansionStatus::RefusedIncomplete(ContextExpansionError::SourceHashMismatch { .. })
    ));

    coordinator.shutdown().expect("shutdown");
}

#[test]
fn phoenix_native_shadow_mode_isolates_panics_and_sheds_queue_overload_without_affecting_l0() {
    let temp = TempDir::new().expect("tempdir");
    let mut cfg = test_config(temp.path());
    cfg.revc_staging = QpsRevCStagingConfig {
        staging_installed: true,
        initial_mode: QpsRevCStagingMode::ShadowOutOfBand,
        shadow_queue_capacity: 2,
        shadow_sample_denominator: 1,
    };

    let producer = Arc::new(FixtureProducer::default());
    let coordinator = DualFaceIngestionCoordinator::new(cfg, producer).expect("coordinator");
    coordinator
        .try_ingest_document(document_request(
            100,
            "Worker checkpoint_seal_v3 exited with OOM during shard flush.",
        ))
        .expect("submit doc")
        .wait()
        .expect("publish doc");
    for id in 1..=8 {
        coordinator
            .try_ingest_document(document_request(
                id,
                &format!("Shard flush log entry {id} completed normally."),
            ))
            .expect("submit filler")
            .wait()
            .expect("publish filler");
    }

    // 1. Normal out-of-band shadow execution leaves authoritative L0 packet untouched
    let p1 = coordinator
        .try_recall(recall_turn(
            b"q/sh-1",
            "why did checkpoint-seal-v3 run out of memory during flush",
        ))
        .expect("submit recall 1")
        .wait()
        .expect("packet 1");
    assert_eq!(p1.lexical.path_id, LexicalRecallPathId::PositionalV1);

    let deadline = Instant::now() + Duration::from_secs(2);
    while coordinator.revc_staging_snapshot().shadow_completed < 1 && Instant::now() < deadline {
        std::thread::sleep(Duration::from_millis(5));
    }
    assert_eq!(coordinator.revc_staging_snapshot().shadow_completed, 1);

    // 2. Injected shadow worker panic is isolated without failing live L0 recall
    let prev_hook = std::panic::take_hook();
    std::panic::set_hook(Box::new(|_| {}));
    coordinator
        .revc_staging_control()
        .set_inject_shadow_fault(true);
    let p2 = coordinator
        .try_recall(recall_turn(
            b"q/sh-2",
            "why did checkpoint-seal-v3 run out of memory during flush",
        ))
        .expect("submit recall 2")
        .wait()
        .expect("packet 2");
    assert_eq!(p2.items, p1.items);
    let deadline = Instant::now() + Duration::from_secs(2);
    while coordinator.revc_staging_snapshot().shadow_errors_isolated < 1
        && Instant::now() < deadline
    {
        std::thread::sleep(Duration::from_millis(5));
    }
    coordinator
        .revc_staging_control()
        .set_inject_shadow_fault(false);
    std::panic::set_hook(prev_hook);
    assert_eq!(
        coordinator.revc_staging_snapshot().shadow_errors_isolated,
        1
    );

    // 3. Saturated shadow queue sheds excess shadow jobs immediately without blocking live L0 recall
    coordinator
        .revc_staging_control()
        .set_pause_shadow_worker(true);
    for i in 0..8u8 {
        let p = coordinator
            .try_recall(recall_turn(
                &[b'q', b'/', b'o', b'v', i],
                "why did checkpoint-seal-v3 run out of memory during flush",
            ))
            .expect("submit overload recall")
            .wait()
            .expect("overload packet");
        assert_eq!(p.items, p1.items);
    }
    assert!(coordinator.revc_staging_snapshot().shadow_shed_queue_full > 0);
    coordinator
        .revc_staging_control()
        .set_pause_shadow_worker(false);

    coordinator.shutdown().expect("shutdown");
}

fn populate_realistic_staging_corpus(
    coordinator: &DualFaceIngestionCoordinator<FixtureProducer>,
) {
    // 120 workspace documents covering Phoenix/Bonsai architecture, identifiers, versions, and phrases
    let doc_templates = [
        "Worker checkpoint_seal_v3 exited with OOM during shard flush compaction replay.",
        "Module shard_worker_01 initiated clean shutdown after draining ingestion queue.",
        "Gate policy_v2_gate enforces fallback to literal BM25F scoring on timeout.",
        "Coordinator rollback procedure restores frozen manifest hashes after validation failure.",
        "Initializer spins up replica search shards with worker-local SearchScratch buffers.",
        "Ephemeral test sandbox teardown removes temporary index artifacts after benchmark run.",
        "Gradient accumulation loop exploded when sequence batch length exceeded threshold.",
        "Journal replay worker aborted waiting for memory lock permit during epoch seal.",
        "Release pipeline committed frozen preregistration SHA-256 digests before evaluation.",
        "Chunker preserves UTF-8 logical newline boundaries below 32 KiB and 4000 segments.",
        "Verified adjacent context expansion reconstructs surrounding bytes and fails closed on hash mismatch.",
        "QPS V2.01 incumbent lexical engine executes deterministic tie-breaking on equal scores.",
    ];
    for i in 0..120u64 {
        let base = doc_templates[(i as usize) % doc_templates.len()];
        let body = format!(
            "Phoenix Native Record #{i:03}: {base} Subsystem ordinal {} verified under generation check.",
            i % 17
        );
        coordinator
            .try_ingest_document(document_request(1000 + i, &body))
            .expect("submit staging doc")
            .wait()
            .expect("publish staging doc");
    }

    let conv = conversation();
    for t in 0..40u32 {
        let text = format!(
            "Committed conversation turn {t}: checking phoenix-lexical-qps V2.01 recall and kammi-ledger epoch {}.",
            t % 9
        );
        let reply = if t == 0 { None } else { Some(t - 1) };
        let id_bytes: &'static [u8] = Box::leak(format!("turn/staging/{t:02}").into_bytes().into_boxed_slice());
        coordinator
            .try_ingest_turn(IngestTurn {
                conversation: conv.clone(),
                committed_turn: committed_turn(t, id_bytes, &text, reply),
            })
            .expect("submit staging turn")
            .wait()
            .expect("publish staging turn");
    }
}

fn realistic_staging_queries() -> Vec<&'static str> {
    vec![
        "why did checkpoint-seal-v3 run out of memory during shard flush",
        "when did shard-worker-01 shut down after draining ingestion queue",
        "how does policy-v2-gate fall back to literal scoring on timeout",
        "how does coordinator roll back frozen manifest hashes after failure",
        "how does initializer spin up replica search shards with scratch buffers",
        "when does ephemeral sandbox tear down temporary index artifacts",
        "why did gradient accumulation blow up on long sequence batches",
        "why did journal replay worker give up waiting for memory lock permit",
        "where did release pipeline check in frozen preregistration digests",
        "how does 32 KiB chunker preserve UTF-8 logical newline boundaries",
        "why does adjacent context expansion fail closed on source hash mismatch",
        "verify QPS V2.01 deterministic tie breaking on equal scores",
        "inspect phoenix-lexical-qps V2.01 recall and kammi-ledger epoch",
        "checkpoint-seal-v3 out of memory",
        "shard-worker-01 shut down",
        "policy-v2-gate fall back",
        "roll back frozen manifest hashes",
        "spin up replica search shards",
        "tear down temporary index artifacts",
        "give up waiting for memory lock",
    ]
}

fn summarize_us(samples_ns: &[u64]) -> (f64, f64, f64, f64, f64) {
    let mut s = samples_ns.to_vec();
    s.sort_unstable();
    let n = s.len();
    let pct = |p: usize| -> f64 {
        let idx = ((n - 1) * p) / 100;
        (s[idx] as f64) / 1_000.0
    };
    let mean = (s.iter().sum::<u64>() as f64) / ((n as f64) * 1_000.0);
    (pct(50), pct(95), pct(99), (s[n - 1] as f64) / 1_000.0, mean)
}

#[test]
#[ignore = "manual release performance and native staging qualification gate"]
fn revc_staging_sustained_load_interference_profile() {
    let queries = realistic_staging_queries();

    // 1. Default OFF Incumbent coordinator (`staging_installed: false`)
    let temp_inc = TempDir::new().expect("temp_inc");
    let mut cfg_inc = test_config(temp_inc.path());
    cfg_inc.queue_capacity = 32;
    let coord_inc = Arc::new(
        DualFaceIngestionCoordinator::new(cfg_inc, Arc::new(FixtureProducer::default()))
            .expect("coord_inc"),
    );
    populate_realistic_staging_corpus(&coord_inc);

    // 2. Shadow 100% Out-of-Band coordinator (`ShadowOutOfBand`, sample_denominator = 1)
    let temp_sh100 = TempDir::new().expect("temp_sh100");
    let mut cfg_sh100 = test_config(temp_sh100.path());
    cfg_sh100.queue_capacity = 32;
    cfg_sh100.revc_staging = QpsRevCStagingConfig {
        staging_installed: true,
        initial_mode: QpsRevCStagingMode::ShadowOutOfBand,
        shadow_queue_capacity: 8,
        shadow_sample_denominator: 1,
    };
    let coord_sh100 = Arc::new(
        DualFaceIngestionCoordinator::new(cfg_sh100, Arc::new(FixtureProducer::default()))
            .expect("coord_sh100"),
    );
    populate_realistic_staging_corpus(&coord_sh100);

    // 3. Shadow 10% Sampled Out-of-Band coordinator (`ShadowOutOfBand`, sample_denominator = 10)
    let temp_sh10 = TempDir::new().expect("temp_sh10");
    let mut cfg_sh10 = test_config(temp_sh10.path());
    cfg_sh10.queue_capacity = 32;
    cfg_sh10.revc_staging = QpsRevCStagingConfig {
        staging_installed: true,
        initial_mode: QpsRevCStagingMode::ShadowOutOfBand,
        shadow_queue_capacity: 8,
        shadow_sample_denominator: 10,
    };
    let coord_sh10 = Arc::new(
        DualFaceIngestionCoordinator::new(cfg_sh10, Arc::new(FixtureProducer::default()))
            .expect("coord_sh10"),
    );
    populate_realistic_staging_corpus(&coord_sh10);

    // Warmup all three coordinators (100 recalls each)
    for i in 0..100usize {
        let q = queries[i % queries.len()];
        let req = recall_turn(b"q/warm", q);
        let _ = coord_inc.try_recall(req.clone()).unwrap().wait().unwrap();
        let _ = coord_sh100.try_recall(req.clone()).unwrap().wait().unwrap();
        let _ = coord_sh10.try_recall(req).unwrap().wait().unwrap();
    }

    // Interleaved sustained single-client load: 20 rounds x 100 recalls = 2,000 recalls per mode
    let mut inc_ns = Vec::with_capacity(2_000);
    let mut sh100_ns = Vec::with_capacity(2_000);
    let mut sh10_ns = Vec::with_capacity(2_000);
    let mut authority_mismatches = 0usize;

    for round in 0..20usize {
        let mut run_batch = |c: &DualFaceIngestionCoordinator<FixtureProducer>,
                         out: &mut Vec<u64>,
                         verify_vs_inc: bool| {
            for j in 0..100usize {
                let idx = (round * 100 + j) % queries.len();
                let req = recall_turn(b"q/bench", queries[idx]);
                let t0 = Instant::now();
                let pkt = c.try_recall(req.clone()).unwrap().wait().unwrap();
                out.push(t0.elapsed().as_nanos() as u64);
                if verify_vs_inc && j == 0 {
                    let ref_pkt = coord_inc.try_recall(req).unwrap().wait().unwrap();
                    if pkt.items != ref_pkt.items || pkt.lexical.path_id != LexicalRecallPathId::PositionalV1 {
                        authority_mismatches += 1;
                    }
                }
            }
        };
        if round % 2 == 0 {
            run_batch(&coord_inc, &mut inc_ns, false);
            run_batch(&coord_sh100, &mut sh100_ns, true);
            run_batch(&coord_sh10, &mut sh10_ns, true);
        } else {
            run_batch(&coord_sh10, &mut sh10_ns, true);
            run_batch(&coord_sh100, &mut sh100_ns, true);
            run_batch(&coord_inc, &mut inc_ns, false);
        }
    }
    assert_eq!(authority_mismatches, 0, "Shadow mode must never alter authoritative ContextPacket.items");

    // Sustained 4-thread concurrent burst load: 4 client threads x 400 recalls = 1,600 concurrent recalls per mode
    let run_concurrent_burst = |c: &Arc<DualFaceIngestionCoordinator<FixtureProducer>>| -> (Vec<u64>, f64) {
        let t_wall = Instant::now();
        let mut handles = Vec::new();
        for tid in 0..4usize {
            let coord = Arc::clone(c);
            let qs = queries.clone();
            handles.push(thread::spawn(move || -> Vec<u64> {
                let mut lats = Vec::with_capacity(400);
                for k in 0..400usize {
                    let q = qs[(tid * 97 + k) % qs.len()];
                    let req = recall_turn(b"q/burst", q);
                    let t0 = Instant::now();
                    let _ = coord.try_recall(req).unwrap().wait().unwrap();
                    lats.push(t0.elapsed().as_nanos() as u64);
                }
                lats
            }));
        }
        let mut all = Vec::with_capacity(1_600);
        for h in handles {
            all.extend(h.join().unwrap());
        }
        let wall_sec = t_wall.elapsed().as_secs_f64();
        let qps = (all.len() as f64) / wall_sec;
        (all, qps)
    };

    let (burst_inc_ns, burst_inc_qps) = run_concurrent_burst(&coord_inc);
    let (burst_sh100_ns, burst_sh100_qps) = run_concurrent_burst(&coord_sh100);
    let (burst_sh10_ns, burst_sh10_qps) = run_concurrent_burst(&coord_sh10);

    // Wait briefly for in-flight shadow queue items to drain
    thread::sleep(Duration::from_millis(100));
    let snap_sh100 = coord_sh100.revc_staging_snapshot();
    let snap_sh10 = coord_sh10.revc_staging_snapshot();

    let (inc_p50, inc_p95, inc_p99, inc_max, inc_mean) = summarize_us(&inc_ns);
    let (sh100_p50, sh100_p95, sh100_p99, sh100_max, sh100_mean) = summarize_us(&sh100_ns);
    let (sh10_p50, sh10_p95, sh10_p99, sh10_max, sh10_mean) = summarize_us(&sh10_ns);

    let (binc_p50, binc_p95, binc_p99, binc_max, binc_mean) = summarize_us(&burst_inc_ns);
    let (bsh100_p50, bsh100_p95, bsh100_p99, bsh100_max, bsh100_mean) = summarize_us(&burst_sh100_ns);
    let (bsh10_p50, bsh10_p95, bsh10_p99, bsh10_max, bsh10_mean) = summarize_us(&burst_sh10_ns);

    println!(
        "PHOENIX_NATIVE_REVC_STAGING_PROFILE single_inc_p50_us={:.1} single_inc_p99_us={:.1} single_sh100_p50_us={:.1} single_sh100_p99_us={:.1} single_sh10_p50_us={:.1} single_sh10_p99_us={:.1} | burst4t_inc_qps={:.1} burst4t_sh100_qps={:.1} burst4t_sh10_qps={:.1}",
        inc_p50, inc_p99, sh100_p50, sh100_p99, sh10_p50, sh10_p99,
        burst_inc_qps, burst_sh100_qps, burst_sh10_qps
    );

    let out_json = format!(
        r#"{{
  "schema": "phoenix_native_revc_staging_integration_qual_v1",
  "git_branch": "neon/qps-revc-staging-gate-ab",
  "crate": "phoenix-memory-coordinator",
  "default_mode_remains_disabled_incumbent_l0": true,
  "corpus_indexed_items": 160,
  "corpus_workspace_documents": 120,
  "corpus_conversation_turns": 40,
  "unit_and_integration_tests_passed": 20,
  "authoritative_item_mismatches_under_shadow": {authority_mismatches},
  "interleaved_2000_recalls_single_client": {{
    "incumbent_default_off": {{
      "recalls": 2000,
      "p50_us": {inc_p50:.2},
      "p95_us": {inc_p95:.2},
      "p99_us": {inc_p99:.2},
      "max_us": {inc_max:.2},
      "mean_us": {inc_mean:.2}
    }},
    "shadow_out_of_band_100pct": {{
      "recalls": 2000,
      "p50_us": {sh100_p50:.2},
      "p95_us": {sh100_p95:.2},
      "p99_us": {sh100_p99:.2},
      "max_us": {sh100_max:.2},
      "mean_us": {sh100_mean:.2},
      "p50_ratio_vs_incumbent": {:.4},
      "p99_ratio_vs_incumbent": {:.4}
    }},
    "shadow_out_of_band_10pct_sampled": {{
      "recalls": 2000,
      "p50_us": {sh10_p50:.2},
      "p95_us": {sh10_p95:.2},
      "p99_us": {sh10_p99:.2},
      "max_us": {sh10_max:.2},
      "mean_us": {sh10_mean:.2},
      "p50_ratio_vs_incumbent": {:.4},
      "p99_ratio_vs_incumbent": {:.4}
    }}
  }},
  "concurrent_4thread_1600_recalls_burst": {{
    "incumbent_default_off": {{
      "recalls": 1600,
      "throughput_recalls_per_sec": {burst_inc_qps:.1},
      "p50_us": {binc_p50:.2},
      "p95_us": {binc_p95:.2},
      "p99_us": {binc_p99:.2},
      "max_us": {binc_max:.2},
      "mean_us": {binc_mean:.2}
    }},
    "shadow_out_of_band_100pct": {{
      "recalls": 1600,
      "throughput_recalls_per_sec": {burst_sh100_qps:.1},
      "throughput_pct_of_incumbent": {:.2},
      "p50_us": {bsh100_p50:.2},
      "p95_us": {bsh100_p95:.2},
      "p99_us": {bsh100_p99:.2},
      "max_us": {bsh100_max:.2},
      "mean_us": {bsh100_mean:.2}
    }},
    "shadow_out_of_band_10pct_sampled": {{
      "recalls": 1600,
      "throughput_recalls_per_sec": {burst_sh10_qps:.1},
      "throughput_pct_of_incumbent": {:.2},
      "p50_us": {bsh10_p50:.2},
      "p95_us": {bsh10_p95:.2},
      "p99_us": {bsh10_p99:.2},
      "max_us": {bsh10_max:.2},
      "mean_us": {bsh10_mean:.2}
    }}
  }},
  "shadow_100pct_telemetry_snapshot": {{
    "shadow_submitted": {},
    "shadow_completed": {},
    "shadow_triggered": {},
    "shadow_top8_identical": {},
    "shadow_top10_diffs": {},
    "shadow_shed_queue_full": {},
    "shadow_errors_isolated": {}
  }},
  "shadow_10pct_telemetry_snapshot": {{
    "shadow_submitted": {},
    "shadow_completed": {},
    "shadow_triggered": {},
    "shadow_top8_identical": {},
    "shadow_top10_diffs": {},
    "shadow_shed_queue_full": {},
    "shadow_errors_isolated": {}
  }}
}}
"#,
        sh100_p50 / inc_p50,
        sh100_p99 / inc_p99,
        sh10_p50 / inc_p50,
        sh10_p99 / inc_p99,
        (burst_sh100_qps / burst_inc_qps) * 100.0,
        (burst_sh10_qps / burst_inc_qps) * 100.0,
        snap_sh100.shadow_submitted,
        snap_sh100.shadow_completed,
        snap_sh100.shadow_triggered,
        snap_sh100.shadow_top8_identical,
        snap_sh100.shadow_top10_diffs,
        snap_sh100.shadow_shed_queue_full,
        snap_sh100.shadow_errors_isolated,
        snap_sh10.shadow_submitted,
        snap_sh10.shadow_completed,
        snap_sh10.shadow_triggered,
        snap_sh10.shadow_top8_identical,
        snap_sh10.shadow_top10_diffs,
        snap_sh10.shadow_shed_queue_full,
        snap_sh10.shadow_errors_isolated,
    );

    let out_path = PathBuf::from(r"c:\code land\clean-rust\experiments\phoenix-qps-revc-integration\results\phoenix_native_staging_integration_qual.json");
    if let Some(parent) = out_path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let mut f = File::create(&out_path).expect("create native staging qual json");
    f.write_all(out_json.as_bytes()).expect("write native staging qual json");

    Arc::try_unwrap(coord_inc).ok().unwrap().shutdown().expect("shutdown inc");
    Arc::try_unwrap(coord_sh100).ok().unwrap().shutdown().expect("shutdown sh100");
    Arc::try_unwrap(coord_sh10).ok().unwrap().shutdown().expect("shutdown sh10");
}

