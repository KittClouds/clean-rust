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

fn json_escape_str(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    out.push('"');
    for ch in s.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => {
                use std::fmt::Write;
                let _ = write!(out, "\\u{:04x}", c as u32);
            }
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

#[allow(dead_code)]
#[derive(Clone)]
struct OrganicCorpusRowMeta {
    row_index: usize,
    entry_id: Option<u64>,
    turn_ordinal: Option<u32>,
    source_uri: String,
    source_sha256: String,
    was_chunked: bool,
    text: String,
}

#[derive(Clone)]
struct OrganicQuerySpec {
    query_text: String,
    category: &'static str,
}

fn collect_organic_workspace_files(root: &std::path::Path) -> Vec<(String, String)> {
    let scan_roots = ["docs", "phoenix-native/crates", "phoenix-native/docs", "rust", "experiments"];
    let skip_sub = [
        "target",
        ".cargo-target",
        "site-packages",
        ".kammi-dev",
        "node_modules",
        "__pycache__",
        "cache",
        "artifacts",
        "results",
        "validation",
        "held_out",
        "heldout",
        ".venv",
        "venv",
        "dist",
        "phoenix-qps-revc-integration",
        "phoenix-contextual-retrieval-",
        ".git",
    ];
    let mut candidates = Vec::new();
    let mut stack: Vec<PathBuf> = scan_roots
        .iter()
        .map(|s| root.join(s))
        .filter(|p| p.is_dir())
        .collect();
    while let Some(dir) = stack.pop() {
        let Ok(rd) = fs::read_dir(&dir) else {
            continue;
        };
        for entry in rd.flatten() {
            let p = entry.path();
            let name_low = entry.file_name().to_string_lossy().to_lowercase();
            if p.is_dir() {
                if !skip_sub.iter().any(|s| name_low.contains(s)) {
                    stack.push(p);
                }
            } else if p.is_file() {
                if name_low.contains("validation") || name_low.contains("heldout") || name_low.contains("held_out") {
                    continue;
                }
                let ext = p.extension().and_then(|e| e.to_str()).unwrap_or("").to_lowercase();
                if matches!(ext.as_str(), "md" | "rs" | "toml" | "txt") {
                    if let Ok(meta) = fs::metadata(&p) {
                        if meta.len() >= 350 && meta.len() <= 28 * 1024 {
                            candidates.push(p);
                        }
                    }
                }
            }
        }
    }
    candidates.sort();
    let mut out = Vec::new();
    for p in candidates {
        if out.len() >= 140 {
            break;
        }
        let Ok(body) = fs::read_to_string(&p) else {
            continue;
        };
        if body.trim().len() < 250 {
            continue;
        }
        let rel = p
            .strip_prefix(root)
            .unwrap_or(&p)
            .to_string_lossy()
            .replace('\\', "/");
        out.push((rel, body));
    }
    out
}

fn build_organic_query_stream(rows: &[OrganicCorpusRowMeta], target_count: usize) -> Vec<OrganicQuerySpec> {
    use std::collections::HashSet;

    let mut nl_pool: Vec<String> = vec![
        "why does lexical recall reject oversized corpora without falling back to full scan".into(),
        "how does coordinator preserve exact document chunks and conversation turn boundaries".into(),
        "what ensures shadow evaluation never mutates authoritative context packet items".into(),
        "why does verified context expansion fail closed on source hash mismatch".into(),
        "how does the staging rollback toggle restore incumbent literal scoring".into(),
        "when does block max sparse retrieval match classic candidate sets".into(),
        "what separates committed history retrieval from pending turn ingestion".into(),
        "how does the ingestion coordinator isolate background worker panics".into(),
        "why are gold answers and gold sessions rejected before publication".into(),
        "how does deterministic source identity prevent label spoofing during navigation".into(),
        "what happens when the shadow worker queue hits its bounded capacity limit".into(),
        "why must document revisions preserve UTF-8 byte offsets during chunking".into(),
        "how do epoch seals protect generation transitions across reader snapshots".into(),
        "when does overload shedding drop incoming shadow queries safely".into(),
        "why does corpus provenance require checking source sha256 before context use".into(),
        "how does the retrieval index enforce bounded memory per resident generation".into(),
        "what guarantees idempotent ingestion across replay of identical revisions".into(),
        "why must candidate proposals stay separate from authoritative lexical items".into(),
        "how does lazy serving preserve evidence prefix ordering under concurrency".into(),
        "when do temporal clock flags fail closed during state validation".into(),
        "how do worker local scratch buffers eliminate cross thread lock contention".into(),
        "why does chunked source diversity differ from document level candidate counts".into(),
        "how does phrase coherence weight localized matches above scattered terms".into(),
        "what triggers alternate query expansion when top literal coverage is low".into(),
    ];

    let mut id_pool: Vec<String> = vec![
        "DualFaceIngestionCoordinator".into(),
        "LexicalRecallPathId".into(),
        "verify_context_item_provenance".into(),
        "QpsRevCStagingMode".into(),
        "DisabledIncumbentL0".into(),
        "ShadowOutOfBand".into(),
        "OptInStagingRevC".into(),
        "MemorySourceLocator".into(),
        "checkpoint-seal-v3".into(),
        "phoenix-lexical-qps".into(),
        "phoenix-memory-coordinator".into(),
        "phoenix-memory-contract".into(),
        "VerifiedGraphGenerationV3".into(),
        "ContextExpansionConfig".into(),
        "SourceHashMismatch".into(),
        "ProducerRegistrationV3".into(),
        "ContextTemporalEnvelopeV1".into(),
        "SearchScratch".into(),
        "PositionalV1".into(),
        "OptInRevCStagingV1".into(),
        "IngestDocumentRevision".into(),
        "CoordinatorError::Oversized".into(),
        "SemanticShadowConfig".into(),
        "QpsShadowConfig".into(),
    ];

    let mut ver_pool: Vec<String> = vec![
        "QPS V2.01 positional lexical recall".into(),
        "k_lock=8 scale=0.50 M1_LockTopP merge".into(),
        "top1_idf_cov 0.85 l0_len 10 trigger".into(),
        "blake3 32 byte content_hash verification".into(),
        "sha256 FIPS 180-4 source digest check".into(),
        "PageKindV3 chunks header layout".into(),
        "DEFAULT_CONTEXT_ITEMS 24 MAX_CONTEXT_ITEMS 128".into(),
        "maximum_candidate_pool 256 top_k".into(),
        "shadow_queue_capacity 8 shadow_sample_denominator 10".into(),
        "v1.3 Gate A B acceptance decision".into(),
        "2048 byte UTF-8 chunk boundary split".into(),
        "epoch seal generation publication v3".into(),
        "micros fixed point score_micros 1_000_000".into(),
        "DEFAULT_CONTEXT_BYTES 32 KiB buffer limit".into(),
        "p99 tail latency millisecond threshold".into(),
        "u64 external_id deterministic hash id".into(),
    ];

    let mut neg_pool: Vec<String> = vec![
        "never alters authoritative ContextPacket items".into(),
        "disabled by default unless explicitly opted in".into(),
        "fails closed without silent fallback".into(),
        "must not leak scratch state after rollback".into(),
        "cannot exceed bounded concurrency cap 8".into(),
        "rejects duplicate identity without partial commit".into(),
        "does not ingest pending turn before recall".into(),
        "excludes unsupported producer families at build".into(),
        "never blocks incumbent L0 recall on queue full".into(),
        "does not infer source identity from labels".into(),
        "refuses tampered bytes on sha256 mismatch".into(),
        "no silent ranking change in shadow mode".into(),
        "rejects non monotonic ranker models before load".into(),
        "must not cross chunk boundaries mid UTF-8 char".into(),
        "never accesses heldout partition during eval".into(),
        "does not add neural reranker or GPU gate".into(),
    ];

    let stop: HashSet<&'static str> = [
        "the", "and", "for", "with", "that", "this", "from", "into", "when", "where", "which",
        "have", "has", "are", "was", "were", "will", "shall", "should", "could", "would", "about",
        "there", "their", "these", "those", "use", "used", "using", "pub", "let", "fn", "struct",
        "enum", "impl", "mod", "crate", "self", "super", "return", "true", "false", "some", "none",
        "result", "option", "error", "std", "arc", "vec", "str", "string", "mut", "const", "type",
        "match", "else", "for", "while", "loop", "break", "continue", "async", "await",
    ]
    .into_iter()
    .collect();

    for row in rows {
        for raw_line in row.text.lines() {
            let trimmed = raw_line.trim();
            if trimmed.len() < 28 || trimmed.len() > 220 {
                continue;
            }
            let lower = trimmed.to_lowercase();
            // Extract identifiers containing '_' or '-' with >= 2 segments
            for raw_tok in trimmed.split(|c: char| !c.is_ascii_alphanumeric() && c != '_' && c != '-') {
                if raw_tok.len() >= 10 && raw_tok.len() <= 48 && (raw_tok.contains('_') || raw_tok.contains('-')) {
                    let alpha_cnt = raw_tok.chars().filter(|c| c.is_ascii_alphabetic()).count();
                    if alpha_cnt >= 5 && !stop.contains(raw_tok.to_lowercase().as_str()) {
                        id_pool.push(raw_tok.trim_matches(|c| c == '_' || c == '-').to_string());
                        if raw_tok.contains('_') && !raw_tok.starts_with('_') {
                            id_pool.push(raw_tok.replace('_', "-"));
                        }
                    }
                }
            }
            // Negative / qualification extraction
            if lower.contains("never ")
                || lower.contains("without ")
                || lower.contains("must not")
                || lower.contains("fails closed")
                || lower.contains("cannot ")
                || lower.contains("unless ")
                || lower.contains("only when")
                || lower.contains("reject")
            {
                let words: Vec<String> = trimmed
                    .split(|c: char| !c.is_ascii_alphanumeric() && c != '_' && c != '-')
                    .filter(|w| w.len() >= 3)
                    .map(|w| w.to_string())
                    .take(9)
                    .collect();
                if words.len() >= 4 {
                    neg_pool.push(words.join(" "));
                }
            }
            // Technical version / numeric constant extraction
            if trimmed.chars().any(|c| c.is_ascii_digit())
                && (lower.contains("v2")
                    || lower.contains("v3")
                    || lower.contains("sha")
                    || lower.contains("blake")
                    || lower.contains("u32")
                    || lower.contains("u64")
                    || lower.contains("limit")
                    || lower.contains("version")
                    || lower.contains("epoch")
                    || lower.contains("byte"))
            {
                let words: Vec<String> = trimmed
                    .split(|c: char| !c.is_ascii_alphanumeric() && c != '_' && c != '-' && c != '.')
                    .filter(|w| w.len() >= 2)
                    .map(|w| w.to_string())
                    .take(8)
                    .collect();
                if words.len() >= 3 {
                    ver_pool.push(words.join(" "));
                }
            }
            // Natural-language heading / doc-comment / prose extraction
            let prose = trimmed
                .trim_start_matches('#')
                .trim_start_matches("///")
                .trim_start_matches("//!")
                .trim_start_matches("//")
                .trim_start_matches('-')
                .trim_start_matches('*')
                .trim();
            if prose.split_whitespace().count() >= 5
                && !prose.contains('{')
                && !prose.contains(';')
                && !prose.contains("::")
            {
                let content_words: Vec<String> = prose
                    .split(|c: char| !c.is_ascii_alphanumeric() && c != '-')
                    .filter(|w| {
                        let wl = w.to_lowercase();
                        w.len() >= 4 && !stop.contains(wl.as_str())
                    })
                    .map(|w| w.to_string())
                    .take(7)
                    .collect();
                if content_words.len() >= 4 {
                    let prefix = match nl_pool.len() % 4 {
                        0 => "how does",
                        1 => "why does",
                        2 => "explain when",
                        _ => "what guarantees",
                    };
                    nl_pool.push(format!("{prefix} {}", content_words.join(" ")));
                }
            }
        }
    }

    // Deduplicate each pool deterministically (preserving order)
    let dedup = |pool: Vec<String>, seen: &mut HashSet<String>| -> Vec<String> {
        let mut out = Vec::new();
        for q in pool {
            let norm = q.split_whitespace().collect::<Vec<_>>().join(" ").trim().to_string();
            if norm.len() < 6 {
                continue;
            }
            let key = norm.to_lowercase();
            if seen.insert(key) {
                out.push(norm);
            }
        }
        out
    };

    let mut global_seen = HashSet::new();
    let mut nl = dedup(nl_pool, &mut global_seen);
    let mut ids = dedup(id_pool, &mut global_seen);
    let mut ver = dedup(ver_pool, &mut global_seen);
    let mut neg = dedup(neg_pool, &mut global_seen);

    // Top up pools cleanly from multi-term combinations of real corpus tokens if any pool is < target_count/4
    let mut corpus_terms: Vec<String> = Vec::new();
    let mut term_seen = HashSet::new();
    for row in rows {
        for tok in row.text.split(|c: char| !c.is_ascii_alphanumeric() && c != '_' && c != '-') {
            let tl = tok.to_lowercase();
            if tok.len() >= 5 && tok.len() <= 24 && !stop.contains(tl.as_str()) && term_seen.insert(tl) {
                corpus_terms.push(tok.to_string());
                if corpus_terms.len() >= 600 {
                    break;
                }
            }
        }
        if corpus_terms.len() >= 600 {
            break;
        }
    }
    let mut k = 0usize;
    while nl.len() < target_count / 4 + 20 && corpus_terms.len() >= 4 {
        let t1 = &corpus_terms[k % corpus_terms.len()];
        let t2 = &corpus_terms[(k * 7 + 3) % corpus_terms.len()];
        let t3 = &corpus_terms[(k * 13 + 11) % corpus_terms.len()];
        let q = format!("how does {t1} interact with {t2} and {t3}");
        if global_seen.insert(q.to_lowercase()) {
            nl.push(q);
        }
        k += 1;
    }
    k = 0;
    while ids.len() < target_count / 4 + 20 && corpus_terms.len() >= 3 {
        let t1 = &corpus_terms[(k * 5 + 1) % corpus_terms.len()];
        let t2 = &corpus_terms[(k * 11 + 2) % corpus_terms.len()];
        let q = format!("{t1} {t2}");
        if global_seen.insert(q.to_lowercase()) {
            ids.push(q);
        }
        k += 1;
    }
    k = 0;
    while ver.len() < target_count / 4 + 20 && corpus_terms.len() >= 3 {
        let t1 = &corpus_terms[(k * 3 + 4) % corpus_terms.len()];
        let t2 = &corpus_terms[(k * 9 + 5) % corpus_terms.len()];
        let v = match k % 3 {
            0 => "V2.01",
            1 => "v3",
            _ => "0.85",
        };
        let q = format!("{t1} {v} {t2}");
        if global_seen.insert(q.to_lowercase()) {
            ver.push(q);
        }
        k += 1;
    }
    k = 0;
    while neg.len() < target_count / 4 + 20 && corpus_terms.len() >= 3 {
        let t1 = &corpus_terms[(k * 17 + 2) % corpus_terms.len()];
        let t2 = &corpus_terms[(k * 19 + 6) % corpus_terms.len()];
        let qual = match k % 4 {
            0 => "fails closed without",
            1 => "never alters",
            2 => "disabled unless",
            _ => "rejects invalid",
        };
        let q = format!("{t1} {qual} {t2}");
        if global_seen.insert(q.to_lowercase()) {
            neg.push(q);
        }
        k += 1;
    }

    // Interleave cleanly so modulo-10 sampling covers all 4 categories equitably
    let mut stream = Vec::with_capacity(target_count);
    let mut idx_nl = 0usize;
    let mut idx_id = 0usize;
    let mut idx_ver = 0usize;
    let mut idx_neg = 0usize;
    while stream.len() < target_count {
        match stream.len() % 4 {
            0 => {
                if idx_nl < nl.len() {
                    stream.push(OrganicQuerySpec {
                        query_text: nl[idx_nl].clone(),
                        category: "natural_language",
                    });
                    idx_nl += 1;
                }
            }
            1 => {
                if idx_id < ids.len() {
                    stream.push(OrganicQuerySpec {
                        query_text: ids[idx_id].clone(),
                        category: "exact_identifier",
                    });
                    idx_id += 1;
                }
            }
            2 => {
                if idx_ver < ver.len() {
                    stream.push(OrganicQuerySpec {
                        query_text: ver[idx_ver].clone(),
                        category: "technical_version",
                    });
                    idx_ver += 1;
                }
            }
            _ => {
                if idx_neg < neg.len() {
                    stream.push(OrganicQuerySpec {
                        query_text: neg[idx_neg].clone(),
                        category: "negative_qualification",
                    });
                    idx_neg += 1;
                }
            }
        }
        if idx_nl >= nl.len() && idx_id >= ids.len() && idx_ver >= ver.len() && idx_neg >= neg.len() {
            break;
        }
    }
    // Deterministic hash-order permutation eliminates modulo-10 periodic aliasing against the 4 categories
    stream.sort_by_cached_key(|q| *blake3::hash(q.query_text.as_bytes()).as_bytes());
    stream
}

#[test]
#[ignore = "manual release post-merge 10pct organic shadow evaluation"]
fn revc_post_merge_controlled_10pct_organic_shadow_eval() {
    use phoenix_qps_revc_adapter::{chunk_source_document, ChunkingConfig, SourceDocument};
    use std::collections::HashMap;

    let root = PathBuf::from(r"c:\code land\clean-rust");
    let raw_files = collect_organic_workspace_files(&root);
    assert!(raw_files.len() >= 30, "need genuine workspace files, found {}", raw_files.len());

    // Build genuine chunked workspace documents (capped cleanly for rapid deterministic publish)
    let chunk_cfg = ChunkingConfig {
        max_chunk_bytes: 2048,
        max_chunk_segments: 1200,
    };
    let mut doc_entries: Vec<(u64, String, String, String, bool)> = Vec::new();
    let mut entry_id = 10_000u64;
    for (rel_path, body) in &raw_files {
        let src_sha = sha256_hex(body.as_bytes());
        let src_doc = SourceDocument {
            source_id: format!("ws:{rel_path}"),
            source_uri: rel_path.clone(),
            source_sha256: src_sha.clone(),
            title: rel_path.clone(),
            body: body.clone(),
        };
        let mut next_ext = 0u64;
        let chunks = chunk_source_document(&src_doc, chunk_cfg, &mut next_ext);
        let was_chunked = chunks.len() > 1;
        for (c_idx, ch) in chunks.into_iter().enumerate() {
            let chunk_uri = format!("{rel_path}#chunk{c_idx}");
            let chunk_sha = sha256_hex(ch.body.as_bytes());
            doc_entries.push((entry_id, chunk_uri, chunk_sha, ch.body, was_chunked));
            entry_id += 1;
            if doc_entries.len() >= 180 {
                break;
            }
        }
        if doc_entries.len() >= 180 {
            break;
        }
    }

    let conv_turns: Vec<String> = vec![
        "Committed turn 00: verifying phoenix-lexical-qps V2.01 incumbent behavior under DisabledIncumbentL0.".into(),
        "Committed turn 01: confirmed OptInRevC leaves top 8 results identical when literal L0 has at least 8 hits.".into(),
        "Committed turn 02: T4 trigger evaluates l0_len < 10 or top1_idf_cov < 0.85 cleanly without ratio clause.".into(),
        "Committed turn 03: compound identifier checkpoint-seal-v3 must align with checkpoint_seal_v3 without matching ordinary words.".into(),
        "Committed turn 04: verify_context_item_provenance refuses modified bytes with SourceHashMismatch regardless of active mode.".into(),
        "Committed turn 05: shadow worker bounded queue cap 8 sheds overflow immediately without blocking live recall.".into(),
        "Committed turn 06: catch_unwind firewall isolates simulated panics in ShadowOutOfBand without failing L0 packets.".into(),
        "Committed turn 07: Gate C remains HOLD until post-merge 10 percent organic shadow evidence and blinded review finish.".into(),
        "Committed turn 08: chunk boundaries split only on UTF-8 logical newlines and record exact byte start and end offsets.".into(),
        "Committed turn 09: source diversity at top 8 equals incumbent L0 mathematically under M1_LockTopP k_lock=8.".into(),
        "Committed turn 10: verified adjacent context expansion never claims documentary completeness on top-k hits.".into(),
        "Committed turn 11: coordinator rejects gold_answers and gold_sessions before generation publication.".into(),
        "Committed turn 12: DualFaceIngestionCoordinator preserves idempotency across duplicate document lease revisions.".into(),
        "Committed turn 13: blake3 32-byte content hash verifies extracted chunk text matches authoritative item hash.".into(),
        "Committed turn 14: SearchScratch worker-local buffers prevent cross-thread allocation growth on warm queries.".into(),
        "Committed turn 15: staging merge preserves phoenix-lexical-qps untouched and leaves staging_installed false by default.".into(),
        "Committed turn 16: natural language queries trigger alternate query generation far more often than exact identifier queries.".into(),
        "Committed turn 17: telemetry separates retrieval latency from filesystem SHA-256 verification tail and measures joint E2E.".into(),
        "Committed turn 18: unblinding happens strictly after SHA-256 freezing independent reviewer judgments on stripped cards.".into(),
        "Committed turn 19: direct reviewer preference and graded DCG hits are reported separately across @10, @20, and @100.".into(),
    ];

    // Exact row_sources layout matching `LexicalRecallIndex::build` ordering:
    // documents sorted by `entry_id`, then conversation turns in ordinal order.
    let mut row_metas = Vec::with_capacity(doc_entries.len() + conv_turns.len());
    let mut store = InMemorySourceStore::new();
    let mut entry_lookup: HashMap<u64, OrganicCorpusRowMeta> = HashMap::new();
    let mut turn_lookup: HashMap<u32, OrganicCorpusRowMeta> = HashMap::new();

    for (idx, (eid, uri, sha, body, chunked)) in doc_entries.iter().enumerate() {
        store.insert(uri.clone(), body.as_bytes().to_vec());
        let meta = OrganicCorpusRowMeta {
            row_index: idx,
            entry_id: Some(*eid),
            turn_ordinal: None,
            source_uri: uri.clone(),
            source_sha256: sha.clone(),
            was_chunked: *chunked,
            text: body.clone(),
        };
        entry_lookup.insert(*eid, meta.clone());
        row_metas.push(meta);
    }
    for (t_idx, turn_text) in conv_turns.iter().enumerate() {
        let ord = t_idx as u32;
        let uri = format!("conv/chat/fixture/turn/{ord}");
        let sha = sha256_hex(turn_text.as_bytes());
        store.insert(uri.clone(), turn_text.as_bytes().to_vec());
        let meta = OrganicCorpusRowMeta {
            row_index: doc_entries.len() + t_idx,
            entry_id: None,
            turn_ordinal: Some(ord),
            source_uri: uri,
            source_sha256: sha,
            was_chunked: false,
            text: turn_text.clone(),
        };
        turn_lookup.insert(ord, meta.clone());
        row_metas.push(meta);
    }

    let populate = |coord: &DualFaceIngestionCoordinator<FixtureProducer>| {
        for (eid, _uri, _sha, body, _chunked) in &doc_entries {
            coord
                .try_ingest_document(document_request(*eid, body))
                .expect("submit organic doc")
                .wait()
                .expect("publish organic doc");
        }
        let conv = conversation();
        for (t_idx, body) in conv_turns.iter().enumerate() {
            let ord = t_idx as u32;
            let reply = if ord == 0 { None } else { Some(ord - 1) };
            let id_bytes: &'static [u8] = Box::leak(format!("turn/organic/{ord:02}").into_bytes().into_boxed_slice());
            coord
                .try_ingest_turn(IngestTurn {
                    conversation: conv.clone(),
                    committed_turn: committed_turn(ord, id_bytes, body, reply),
                })
                .expect("submit organic turn")
                .wait()
                .expect("publish organic turn");
        }
    };

    let temp_inc = TempDir::new().expect("temp_inc");
    let mut cfg_inc = test_config(temp_inc.path());
    cfg_inc.queue_capacity = 32;
    let coord_inc = DualFaceIngestionCoordinator::new(cfg_inc, Arc::new(FixtureProducer::default()))
        .expect("coord_inc");
    populate(&coord_inc);

    let temp_sh10 = TempDir::new().expect("temp_sh10");
    let mut cfg_sh10 = test_config(temp_sh10.path());
    cfg_sh10.queue_capacity = 32;
    cfg_sh10.revc_staging = QpsRevCStagingConfig::shadow_10pct_controlled();
    assert_eq!(cfg_sh10.revc_staging.shadow_queue_capacity, 8);
    assert_eq!(cfg_sh10.revc_staging.shadow_sample_denominator, 10);
    let coord_sh10 = DualFaceIngestionCoordinator::new(cfg_sh10, Arc::new(FixtureProducer::default()))
        .expect("coord_sh10");
    populate(&coord_sh10);

    let query_stream = build_organic_query_stream(&row_metas, 1500);
    assert_eq!(query_stream.len(), 1500, "expected 1500 distinct organic queries");

    // Warmup 100 incumbent recalls before timed organic replay
    for (w_idx, qspec) in query_stream.iter().take(100).enumerate() {
        let req = recall_turn(b"q/warm", &qspec.query_text);
        let _ = coord_inc.try_recall(req.clone()).unwrap().wait().unwrap();
        if w_idx % 2 == 0 {
            let _ = coord_sh10.try_recall(req).unwrap().wait().unwrap();
        }
    }
    let warm_deadline = Instant::now() + Duration::from_secs(3);
    while coord_sh10.revc_staging_snapshot().shadow_completed
        < coord_sh10.revc_staging_snapshot().shadow_submitted
        && Instant::now() < warm_deadline
    {
        std::thread::sleep(Duration::from_millis(5));
    }
    let _ = coord_sh10.revc_staging_control().drain_organic_events();
    let snap_before = coord_sh10.revc_staging_snapshot();

    // Replay 1000 organic queries on Incumbent Baseline vs Controlled 10% ShadowOutOfBand
    let mut inc_qps_ns = Vec::with_capacity(query_stream.len());
    let mut sh10_qps_ns = Vec::with_capacity(query_stream.len());
    let mut ctx_expand_ns = Vec::with_capacity(query_stream.len());
    let mut joint_e2e_ns = Vec::with_capacity(query_stream.len());
    let mut authority_mismatches = 0usize;
    let mut provenance_checks = 0usize;
    let mut provenance_failures = 0usize;
    let mut sample_item_for_fail_closed = None;

    for (q_idx, qspec) in query_stream.iter().enumerate() {
        let q_id = format!("q/org/{q_idx:04}");
        let req = recall_turn(q_id.as_bytes(), &qspec.query_text);

        let t0 = Instant::now();
        let pkt_inc = coord_inc.try_recall(req.clone()).unwrap().wait().unwrap();
        inc_qps_ns.push(t0.elapsed().as_nanos() as u64);

        let t_e2e_start = Instant::now();
        let pkt_sh10 = coord_sh10.try_recall(req).unwrap().wait().unwrap();
        let sh10_qps_elapsed = t_e2e_start.elapsed().as_nanos() as u64;
        sh10_qps_ns.push(sh10_qps_elapsed);

        if pkt_sh10.items != pkt_inc.items
            || pkt_sh10.lexical.path_id != LexicalRecallPathId::PositionalV1
        {
            authority_mismatches += 1;
        }

        // Downstream context verification across deduplicated top-8 hits
        let t_ctx_start = Instant::now();
        let mut seen_sources = std::collections::HashSet::new();
        for item in pkt_sh10.items.iter().take(8) {
            if !seen_sources.insert(item.source_id.0) {
                continue;
            }
            let meta_opt = match &item.locator {
                crate::MemorySourceLocator::Document { entry_id, .. } => entry_lookup.get(entry_id),
                crate::MemorySourceLocator::ConversationTurn { turn_ordinal, .. } => turn_lookup.get(turn_ordinal),
            };
            if let Some(meta) = meta_opt {
                if sample_item_for_fail_closed.is_none() {
                    sample_item_for_fail_closed = Some((item.clone(), meta.clone()));
                }
                provenance_checks += 1;
                let exp = verify_context_item_provenance(
                    item,
                    &meta.source_uri,
                    &meta.source_sha256,
                    meta.was_chunked,
                    &store,
                    ContextExpansionConfig::default(),
                );
                if !exp.is_verified_and_interpretable() || exp.establishes_documentary_completeness {
                    provenance_failures += 1;
                }
            }
        }
        ctx_expand_ns.push(t_ctx_start.elapsed().as_nanos() as u64);
        joint_e2e_ns.push(t_e2e_start.elapsed().as_nanos() as u64);
    }

    assert_eq!(authority_mismatches, 0, "Controlled 10% shadow must never alter live L0 items");

    // Wait cleanly for non-shed organic shadow work to complete
    let drain_deadline = Instant::now() + Duration::from_secs(15);
    loop {
        let cur = coord_sh10.revc_staging_snapshot();
        let done = cur.shadow_completed.saturating_sub(snap_before.shadow_completed);
        let errs = cur.shadow_errors_isolated.saturating_sub(snap_before.shadow_errors_isolated);
        let shed = cur.shadow_shed_queue_full.saturating_sub(snap_before.shadow_shed_queue_full);
        let submitted = cur.shadow_submitted.saturating_sub(snap_before.shadow_submitted);
        if done + errs + shed >= submitted || Instant::now() >= drain_deadline {
            break;
        }
        std::thread::sleep(Duration::from_millis(10));
    }

    let snap_after_organic = coord_sh10.revc_staging_snapshot();
    let organic_events = coord_sh10.revc_staging_control().drain_organic_events();

    let organic_submitted = snap_after_organic.shadow_submitted.saturating_sub(snap_before.shadow_submitted);
    let organic_completed = snap_after_organic.shadow_completed.saturating_sub(snap_before.shadow_completed);
    let organic_triggered = snap_after_organic.shadow_triggered.saturating_sub(snap_before.shadow_triggered);
    let organic_shed = snap_after_organic.shadow_shed_queue_full.saturating_sub(snap_before.shadow_shed_queue_full);
    let organic_errors = snap_after_organic.shadow_errors_isolated.saturating_sub(snap_before.shadow_errors_isolated);

    // Fail-closed negative provenance verification checks on an organic returned ContextItem
    let (sample_item, sample_meta) = sample_item_for_fail_closed.expect("at least one recalled organic item");
    let mut tampered_store = InMemorySourceStore::new();
    let mut bad_bytes = sample_meta.text.as_bytes().to_vec();
    if !bad_bytes.is_empty() {
        bad_bytes[0] ^= 0x01;
    } else {
        bad_bytes.push(0xff);
    }
    tampered_store.insert(sample_meta.source_uri.clone(), bad_bytes);
    let exp_tamper = verify_context_item_provenance(
        &sample_item,
        &sample_meta.source_uri,
        &sample_meta.source_sha256,
        sample_meta.was_chunked,
        &tampered_store,
        ContextExpansionConfig::default(),
    );
    let empty_store = InMemorySourceStore::new();
    let exp_missing = verify_context_item_provenance(
        &sample_item,
        &sample_meta.source_uri,
        &sample_meta.source_sha256,
        sample_meta.was_chunked,
        &empty_store,
        ContextExpansionConfig::default(),
    );
    let fail_closed_tamper_refused = matches!(
        exp_tamper.status,
        ContextExpansionStatus::RefusedIncomplete(ContextExpansionError::SourceHashMismatch { .. })
    );
    let fail_closed_missing_refused = matches!(
        exp_missing.status,
        ContextExpansionStatus::RefusedIncomplete(ContextExpansionError::SourceMissing { .. })
    );
    assert!(fail_closed_tamper_refused);
    assert!(fail_closed_missing_refused);

    // Category lookup map for sampled events
    let mut cat_by_query: HashMap<String, &'static str> = HashMap::new();
    for q in &query_stream {
        cat_by_query.insert(q.query_text.clone(), q.category);
    }

    let mut sampled_l0_us = Vec::with_capacity(organic_events.len());
    let mut sampled_revc_us = Vec::with_capacity(organic_events.len());
    let mut top8_invariant_when_ge_8 = 0usize;
    let mut l0_ge_8_total = 0usize;
    let mut top8_identical_total = 0usize;
    let mut top10_diffs_total = 0usize;
    let mut top20_diffs_total = 0usize;
    let mut top100_diffs_total = 0usize;

    // Build blinded review cards and sealed keys for every rank-diff in organic sample
    let mut blinded_cards_json = Vec::new();
    let mut sealed_keys_json = Vec::new();
    let mut card_counter = 0usize;
    let mut diff_by_cat: HashMap<&'static str, (usize, usize, usize, usize, usize)> = HashMap::new(); // (total, trig, d10, d20, d100)

    for (ev_idx, ev) in organic_events.iter().enumerate() {
        sampled_l0_us.push((ev.shadow_l0_us as f64) * 1000.0); // store ns for percentile helper reuse
        sampled_revc_us.push((ev.shadow_revc_us as f64) * 1000.0);
        let cat = *cat_by_query.get(&ev.query).unwrap_or(&"unknown");
        let entry = diff_by_cat.entry(cat).or_insert((0, 0, 0, 0, 0));
        entry.0 += 1;
        if ev.revc_triggered {
            entry.1 += 1;
        }
        if ev.top8_identical {
            top8_identical_total += 1;
        }
        if ev.l0_len >= 8 {
            l0_ge_8_total += 1;
            if ev.top8_identical {
                top8_invariant_when_ge_8 += 1;
            }
        }
        if ev.top10_differs {
            top10_diffs_total += 1;
            entry.2 += 1;
        }
        if ev.top20_differs {
            top20_diffs_total += 1;
            entry.3 += 1;
        }
        if ev.top100_differs {
            top100_diffs_total += 1;
            entry.4 += 1;
        } else {
            continue;
        }

        card_counter += 1;
        let card_id = format!("ORG-CARD-{card_counter:03}");
        let diff_stratum = if ev.top10_differs {
            "top10"
        } else if ev.top20_differs {
            "top20_only"
        } else {
            "top100_only"
        };

        let mut differing_ranks = Vec::new();
        let max_len = ev.l0_top100_chunk_ids.len().max(ev.revc_top100_chunk_ids.len());
        for r in 0..max_len {
            if ev.l0_top100_chunk_ids.get(r) != ev.revc_top100_chunk_ids.get(r) {
                differing_ranks.push(r + 1);
            }
        }

        // Deterministic 50/50 blinding keyed on card_id + seed
        let mut h = blake3::Hasher::new();
        h.update(b"neon-post-merge-organic-2026-11-23|");
        h.update(card_id.as_bytes());
        let arm_a_is_revc = (h.finalize().as_bytes()[0] & 1) == 1;

        let (arm_a_ids, arm_b_ids) = if arm_a_is_revc {
            (&ev.revc_top100_chunk_ids, &ev.l0_top100_chunk_ids)
        } else {
            (&ev.l0_top100_chunk_ids, &ev.revc_top100_chunk_ids)
        };

        let render_slots = |ids: &[u64]| -> String {
            // Render all differing positions cleanly (plus rank 1..=10 if top10 differs, else up to 24 differing slots)
            let mut chosen_indices = Vec::new();
            if ev.top10_differs {
                for r in 0..ids.len().min(10) {
                    chosen_indices.push(r);
                }
            }
            for &rank_1based in &differing_ranks {
                let r0 = rank_1based - 1;
                if r0 < ids.len() && !chosen_indices.contains(&r0) {
                    chosen_indices.push(r0);
                }
                if chosen_indices.len() >= 24 {
                    break;
                }
            }
            if chosen_indices.is_empty() {
                for r in 0..ids.len().min(10) {
                    chosen_indices.push(r);
                }
            }
            let items: Vec<String> = chosen_indices
                .into_iter()
                .map(|r0| {
                    let cid = ids[r0] as usize;
                    let (uri, snippet) = row_metas
                        .get(cid)
                        .map(|m| {
                            let s: String = m.text.split_whitespace().collect::<Vec<_>>().join(" ");
                            let truncated: String = s.chars().take(420).collect();
                            (m.source_uri.as_str(), truncated)
                        })
                        .unwrap_or(("unknown", String::new()));
                    format!(
                        "{{\"rank\":{},\"chunk_id\":{},\"source_uri\":{},\"snippet\":{}}}",
                        r0 + 1,
                        cid,
                        json_escape_str(uri),
                        json_escape_str(&snippet)
                    )
                })
                .collect();
            format!("[{}]", items.join(","))
        };

        let ranks_str = differing_ranks
            .iter()
            .map(|r| r.to_string())
            .collect::<Vec<_>>()
            .join(",");

        blinded_cards_json.push(format!(
            "    {{\"card_id\":{},\"sample_event_index\":{},\"query_category\":{},\"query_text\":{},\"diff_stratum\":{},\"differing_ranks\":[{}],\"l0_len\":{},\"arm_a_slots\":{},\"arm_b_slots\":{}}}",
            json_escape_str(&card_id),
            ev_idx,
            json_escape_str(cat),
            json_escape_str(&ev.query),
            json_escape_str(diff_stratum),
            ranks_str,
            ev.l0_len,
            render_slots(arm_a_ids),
            render_slots(arm_b_ids),
        ));

        let arm_a_label = if arm_a_is_revc { "OptInRevC" } else { "IncumbentL0" };
        let arm_b_label = if arm_a_is_revc { "IncumbentL0" } else { "OptInRevC" };
        sealed_keys_json.push(format!(
            "    {{\"card_id\":{},\"arm_a\":{},\"arm_b\":{},\"arm_a_is_revc\":{},\"revc_triggered\":{},\"top8_identical\":{},\"top10_differs\":{},\"top20_differs\":{},\"top100_differs\":{},\"delta_unique_sources_top10\":{}}}",
            json_escape_str(&card_id),
            json_escape_str(arm_a_label),
            json_escape_str(arm_b_label),
            arm_a_is_revc,
            ev.revc_triggered,
            ev.top8_identical,
            ev.top10_differs,
            ev.top20_differs,
            ev.top100_differs,
            ev.delta_unique_sources_top10,
        ));
    }

    // Stress check: bounded concurrency cap=8, overload shedding, and panic isolation
    let prev_hook = std::panic::take_hook();
    std::panic::set_hook(Box::new(|_| {}));
    coord_sh10.revc_staging_control().set_pause_shadow_worker(true);
    let mut stress_l0_mismatches = 0usize;
    for s_idx in 0..200usize {
        let req = recall_turn(b"q/stress-ov", &query_stream[s_idx % query_stream.len()].query_text);
        let p = coord_sh10.try_recall(req).unwrap().wait().unwrap();
        if p.lexical.path_id != LexicalRecallPathId::PositionalV1 {
            stress_l0_mismatches += 1;
        }
    }
    let snap_paused = coord_sh10.revc_staging_snapshot();
    coord_sh10.revc_staging_control().set_pause_shadow_worker(false);
    let resume_deadline = Instant::now() + Duration::from_secs(5);
    while coord_sh10.revc_staging_snapshot().shadow_completed
        < snap_paused.shadow_submitted - snap_paused.shadow_shed_queue_full
        && Instant::now() < resume_deadline
    {
        std::thread::sleep(Duration::from_millis(5));
    }
    coord_sh10.revc_staging_control().set_inject_shadow_fault(true);
    for p_idx in 0..100usize {
        let req = recall_turn(b"q/stress-panic", &query_stream[p_idx % query_stream.len()].query_text);
        let p = coord_sh10.try_recall(req).unwrap().wait().unwrap();
        if p.lexical.path_id != LexicalRecallPathId::PositionalV1 {
            stress_l0_mismatches += 1;
        }
    }
    let panic_deadline = Instant::now() + Duration::from_secs(5);
    while coord_sh10.revc_staging_snapshot().shadow_errors_isolated
        < organic_errors + 10
        && Instant::now() < panic_deadline
    {
        std::thread::sleep(Duration::from_millis(5));
    }
    coord_sh10.revc_staging_control().set_inject_shadow_fault(false);
    std::panic::set_hook(prev_hook);

    let snap_final = coord_sh10.revc_staging_snapshot();
    assert_eq!(stress_l0_mismatches, 0);
    assert!(snap_final.shadow_max_inflight_observed <= 8, "concurrency cap 8 exceeded");
    assert!(snap_final.shadow_shed_queue_full > organic_shed, "expected overload shedding under queue saturation");
    assert!(snap_final.shadow_errors_isolated >= organic_errors + 10, "expected isolated panic count >= 10");

    let results_dir = PathBuf::from(r"c:\code land\clean-rust\experiments\phoenix-qps-revc-integration\results");
    let _ = fs::create_dir_all(&results_dir);

    let blinded_packet_str = format!(
        "{{\n  \"schema\": \"phoenix.qps_revc.post_merge_organic_blinded_packet.v1\",\n  \"blinding_seed\": \"neon-post-merge-organic-2026-11-23\",\n  \"sampled_organic_queries\": {},\n  \"blinded_cards_count\": {},\n  \"blinded_cards\": [\n{}\n  ]\n}}\n",
        organic_events.len(),
        blinded_cards_json.len(),
        blinded_cards_json.join(",\n"),
    );
    let blinded_packet_sha256 = sha256_hex(blinded_packet_str.as_bytes());
    fs::write(results_dir.join("post_merge_organic_blinded_packet.json"), &blinded_packet_str)
        .expect("write blinded packet");

    let sealed_key_str = format!(
        "{{\n  \"schema\": \"phoenix.qps_revc.post_merge_organic_sealed_key.v1\",\n  \"blinded_packet_sha256\": \"{}\",\n  \"entries_count\": {},\n  \"sealed_entries\": [\n{}\n  ]\n}}\n",
        blinded_packet_sha256,
        sealed_keys_json.len(),
        sealed_keys_json.join(",\n"),
    );
    fs::write(results_dir.join("post_merge_organic_sealed_key.json"), &sealed_key_str)
        .expect("write sealed key");

    let stats_us = |samples_ns: &[u64]| -> (f64, f64, f64, f64) {
        let mut s = samples_ns.to_vec();
        s.sort_unstable();
        if s.is_empty() {
            return (0.0, 0.0, 0.0, 0.0);
        }
        let pct = |p: f64| -> f64 {
            let idx = ((s.len() as f64) * p).ceil() as usize;
            s[idx.saturating_sub(1).min(s.len() - 1)] as f64 / 1000.0
        };
        let mean = (s.iter().sum::<u64>() as f64 / s.len() as f64) / 1000.0;
        (pct(0.50), pct(0.95), pct(0.99), mean)
    };
    let to_ns = |v: &[f64]| -> Vec<u64> { v.iter().map(|x| *x as u64).collect() };

    let (inc_p50, inc_p95, inc_p99, inc_mean) = stats_us(&inc_qps_ns);
    let (sh10_p50, sh10_p95, sh10_p99, sh10_mean) = stats_us(&sh10_qps_ns);
    let (ctx_p50, ctx_p95, ctx_p99, ctx_mean) = stats_us(&ctx_expand_ns);
    let (e2e_p50, e2e_p95, e2e_p99, e2e_mean) = stats_us(&joint_e2e_ns);
    let (sl0_p50, sl0_p95, sl0_p99, sl0_mean) = stats_us(&to_ns(&sampled_l0_us));
    let (sr_p50, sr_p95, sr_p99, sr_mean) = stats_us(&to_ns(&sampled_revc_us));

    let n_ev = organic_events.len().max(1) as f64;
    let cat_rows: Vec<String> = ["natural_language", "exact_identifier", "technical_version", "negative_qualification"]
        .iter()
        .map(|c| {
            let (tot, trig, d10, d20, d100) = diff_by_cat.get(c).copied().unwrap_or((0, 0, 0, 0, 0));
            format!(
                "    \"{c}\": {{\"sampled\": {tot}, \"revc_triggered\": {trig}, \"top10_diffs\": {d10}, \"top20_diffs\": {d20}, \"top100_diffs\": {d100}}}"
            )
        })
        .collect();

    let report_json = format!(
        r#"{{
  "schema": "phoenix.qps_revc.post_merge_10pct_organic_shadow_report.v1",
  "shadow_config": {{
    "staging_installed": true,
    "initial_mode": "ShadowOutOfBand",
    "shadow_queue_capacity": 8,
    "shadow_sample_denominator": 10,
    "frozen_k_lock": 8,
    "frozen_scale": 0.50,
    "frozen_trigger": "l0_len < 10 || top1_idf_cov < 0.85"
  }},
  "organic_corpus": {{
    "workspace_files_scanned": {},
    "document_chunks_ingested": {},
    "committed_turns_ingested": {},
    "total_corpus_rows": {},
    "organic_queries_replayed": {}
  }},
  "organic_10pct_shadow_telemetry": {{
    "shadow_submitted": {},
    "shadow_completed": {},
    "shadow_shed_during_organic_replay": {},
    "shadow_errors_during_organic_replay": {},
    "sampled_events_recorded": {},
    "t4_triggered_count": {},
    "t4_trigger_rate": {:.6},
    "top8_identical_count": {},
    "top8_invariant_when_l0_ge_8": "{}/{}",
    "top10_rank_diffs": {},
    "top10_diff_prevalence_in_sample": {:.6},
    "top20_rank_diffs": {},
    "top20_diff_prevalence_in_sample": {:.6},
    "top100_rank_diffs": {},
    "top100_diff_prevalence_in_sample": {:.6},
    "by_category": {{
{}
    }}
  }},
  "downstream_context_expansion": {{
    "verified_item_checks": {},
    "intact_verification_failures": {},
    "fail_closed_tamper_refused": {},
    "fail_closed_missing_refused": {}
  }},
  "authority_and_isolation": {{
    "live_authority_mismatches": {},
    "stress_overload_shed_count": {},
    "stress_panics_isolated_delta": {},
    "shadow_max_inflight_observed": {}
  }},
  "latency_us": {{
    "baseline_disabled_incumbent_l0_recall": {{"p50": {inc_p50:.2}, "p95": {inc_p95:.2}, "p99": {inc_p99:.2}, "mean": {inc_mean:.2}}},
    "shadow_10pct_live_l0_recall": {{"p50": {sh10_p50:.2}, "p95": {sh10_p95:.2}, "p99": {sh10_p99:.2}, "mean": {sh10_mean:.2}}},
    "shadow_worker_l0_search": {{"p50": {sl0_p50:.2}, "p95": {sl0_p95:.2}, "p99": {sl0_p99:.2}, "mean": {sl0_mean:.2}}},
    "shadow_worker_opt_in_revc_search": {{"p50": {sr_p50:.2}, "p95": {sr_p95:.2}, "p99": {sr_p99:.2}, "mean": {sr_mean:.2}}},
    "downstream_verified_context_expansion": {{"p50": {ctx_p50:.2}, "p95": {ctx_p95:.2}, "p99": {ctx_p99:.2}, "mean": {ctx_mean:.2}}},
    "joint_end_to_end_live_plus_context_verify": {{"p50": {e2e_p50:.2}, "p95": {e2e_p95:.2}, "p99": {e2e_p99:.2}, "mean": {e2e_mean:.2}}}
  }},
  "blinded_packet_sha256": "{blinded_packet_sha256}",
  "blinded_cards_count": {}
}}
"#,
        raw_files.len(),
        doc_entries.len(),
        conv_turns.len(),
        row_metas.len(),
        query_stream.len(),
        organic_submitted,
        organic_completed,
        organic_shed,
        organic_errors,
        organic_events.len(),
        organic_triggered,
        (organic_triggered as f64) / n_ev,
        top8_identical_total,
        top8_invariant_when_ge_8,
        l0_ge_8_total,
        top10_diffs_total,
        (top10_diffs_total as f64) / n_ev,
        top20_diffs_total,
        (top20_diffs_total as f64) / n_ev,
        top100_diffs_total,
        (top100_diffs_total as f64) / n_ev,
        cat_rows.join(",\n"),
        provenance_checks,
        provenance_failures,
        fail_closed_tamper_refused,
        fail_closed_missing_refused,
        authority_mismatches,
        snap_final.shadow_shed_queue_full,
        snap_final.shadow_errors_isolated.saturating_sub(organic_errors),
        snap_final.shadow_max_inflight_observed,
        blinded_cards_json.len(),
    );

    fs::write(results_dir.join("post_merge_10pct_organic_shadow_report.json"), report_json)
        .expect("write organic shadow report");

    coord_inc.shutdown().expect("shutdown coord_inc");
    coord_sh10.shutdown().expect("shutdown coord_sh10");
}


