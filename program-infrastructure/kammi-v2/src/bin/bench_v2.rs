//! Phase D — Reproducible Benchmark & Profiling Harness for Kammi V2.
//!
//! Measures:
//! 1. Scale sweep: 1, 10, 100, and 1,000 independent synthetic runs (p50/p95/p99 latency,
//!    runs/sec, tasks/sec, SQLite tx counts, busy retries, avg tx duration).
//! 2. Worker concurrency sweep: 1, 4, 8, and 16 concurrent workers on shared SQLite WAL DB.
//! 3. DAG topology comparison: dependency-heavy 20-step chain vs 32-wide parallel fan-out + barrier.
//! 4. Crash/restart recovery under load (20 mid-flight runs interrupted & recovered).
//! 5. Large append-only event history (10,000+ rows in `run_events`).
//! 6. Task claim & state-transition micro-latency (p50/p95/p99_us).
//! 7. Real subprocess evaluator cold-start vs warm-start init & interleaved render latency.
//! 8. Real local TCP HTTP/1.1 Library request latency (p50/p95/p99_us) & duplicate reconciliation.

use kammi_v2::broker::{AuthorityBroker, LibrarySubstrate, PersistentMockLibrary};
use kammi_v2::contracts::ResearchContract;
use kammi_v2::controller::{
    seed_synthetic_e012_library, CrashPoint, ExecutionController, SyntheticE012EvaluationRunner,
};
use kammi_v2::dag::{ExecutionPlan, TaskSpec};
use kammi_v2::evaluator::{
    EvaluatorHost, EvaluatorRuntime, EvaluatorSpec, InitializationContract,
    SyntheticEvaluatorRuntime,
};
use kammi_v2::http_library::LocalHttpLibraryServer;
use kammi_v2::model::{sha256_hex, Lane, RunState, TaskKind};
use kammi_v2::process_evaluator::SubprocessEvaluatorRuntime;
use kammi_v2::repair::{RepairController, StandardEngineeringRepairAgent};
use kammi_v2::store::ExecutionStore;
use serde_json::{json, Value};
use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::thread;
use std::time::Instant;

struct TempDir {
    path: PathBuf,
}

impl TempDir {
    fn new() -> std::io::Result<Self> {
        let p = env::temp_dir().join(format!("kammi-v2-bench-{}", uuid::Uuid::new_v4()));
        fs::create_dir_all(&p)?;
        Ok(Self { path: p })
    }
    fn path(&self) -> &Path {
        &self.path
    }
}

impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.path);
    }
}

fn pct(sorted: &[u64], p: f64) -> u64 {
    if sorted.is_empty() {
        return 0;
    }
    let idx = (((sorted.len() - 1) as f64) * p).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

fn build_synthetic_host(contract: &ResearchContract) -> Arc<EvaluatorHost> {
    let mut host = EvaluatorHost::new();
    for ev in &contract.evaluators {
        host.register(
            ev.clone(),
            Arc::new(SyntheticEvaluatorRuntime::healthy(&ev.binary_sha256)),
        );
    }
    Arc::new(host)
}

fn build_chain_plan(depth: usize) -> ExecutionPlan {
    let mut specs = Vec::with_capacity(depth);
    for i in 0..depth {
        let deps = if i == 0 {
            vec![]
        } else {
            vec![format!("step_{}", i - 1)]
        };
        specs.push(TaskSpec {
            task_key: format!("step_{i}"),
            lane: Lane::ContractVerify,
            kind: TaskKind::SyntheticStep {
                step_id: format!("chain-{i}"),
            },
            depends_on: deps,
            max_attempts: 3,
            max_repairs: 1,
        });
    }
    ExecutionPlan::build("bench.chain", &"a".repeat(64), specs).unwrap()
}

fn build_fanout_plan(width: usize) -> ExecutionPlan {
    let mut specs = Vec::with_capacity(width + 2);
    specs.push(TaskSpec {
        task_key: "root".into(),
        lane: Lane::ContractVerify,
        kind: TaskKind::SyntheticStep {
            step_id: "root".into(),
        },
        depends_on: vec![],
        max_attempts: 3,
        max_repairs: 1,
    });
    let mut leaf_keys = Vec::with_capacity(width);
    for i in 0..width {
        let k = format!("branch_{i}");
        leaf_keys.push(k.clone());
        specs.push(TaskSpec {
            task_key: k,
            lane: Lane::Evaluator,
            kind: TaskKind::SyntheticStep {
                step_id: format!("branch-{i}"),
            },
            depends_on: vec!["root".into()],
            max_attempts: 3,
            max_repairs: 1,
        });
    }
    specs.push(TaskSpec {
        task_key: "join_barrier".into(),
        lane: Lane::ProtectedEval,
        kind: TaskKind::SyntheticStep {
            step_id: "join".into(),
        },
        depends_on: leaf_keys,
        max_attempts: 3,
        max_repairs: 1,
    });
    ExecutionPlan::build("bench.fanout", &"b".repeat(64), specs).unwrap()
}

fn run_scale_sweep(counts: &[usize]) -> Value {
    let contract = ResearchContract::synthetic_e012_first_cell();
    let tasks_per_run = contract.compile().unwrap().tasks.len();
    let mut out = serde_json::Map::new();

    for &n in counts {
        let tmp = TempDir::new().unwrap();
        let db_path = tmp.path().join(format!("scale_{n}.sqlite"));
        let store = ExecutionStore::open(&db_path).unwrap();
        let lib = Arc::new(PersistentMockLibrary::in_memory());
        seed_synthetic_e012_library(&lib, &contract, 0);
        let host = build_synthetic_host(&contract);
        let broker = Arc::new(AuthorityBroker::new(
            lib.clone() as Arc<dyn LibrarySubstrate>,
            "bench-secret",
        ));
        let repair = Arc::new(RepairController::new(Box::new(StandardEngineeringRepairAgent)));
        let runner = Arc::new(SyntheticE012EvaluationRunner::new());
        let ctrl = ExecutionController::new(store.clone(), host, broker, repair, runner);

        let mut run_lats_us = Vec::with_capacity(n);
        let wall_start = Instant::now();
        for i in 0..n {
            let run_id = format!("scale-{n}-run-{i}");
            let r_start = Instant::now();
            ctrl.admit_contract(&run_id, &contract).unwrap();
            let run = ctrl.drive_run(&run_id, &contract).unwrap();
            assert_eq!(run.state, RunState::Completed);
            run_lats_us.push(r_start.elapsed().as_micros() as u64);
        }
        let wall_ms = wall_start.elapsed().as_secs_f64() * 1000.0;
        run_lats_us.sort_unstable();
        let m = store.metrics();
        let avg_tx_us = if m.total_transactions > 0 {
            m.total_tx_micros as f64 / m.total_transactions as f64
        } else {
            0.0
        };
        let wall_s = (wall_ms / 1000.0).max(1e-9);
        out.insert(
            format!("{n}_runs"),
            json!({
                "runs": n,
                "total_tasks": n * tasks_per_run,
                "wall_ms": (wall_ms * 100.0).round() / 100.0,
                "runs_per_sec": ((n as f64 / wall_s) * 100.0).round() / 100.0,
                "tasks_per_sec": (((n * tasks_per_run) as f64 / wall_s) * 100.0).round() / 100.0,
                "e2e_p50_us": pct(&run_lats_us, 0.50),
                "e2e_p95_us": pct(&run_lats_us, 0.95),
                "e2e_p99_us": pct(&run_lats_us, 0.99),
                "sqlite_total_tx": m.total_transactions,
                "sqlite_busy_retries": m.busy_retries,
                "sqlite_avg_tx_us": (avg_tx_us * 100.0).round() / 100.0,
            }),
        );
    }
    Value::Object(out)
}

fn run_worker_concurrency_sweep(worker_counts: &[usize], runs_per_worker: usize) -> Value {
    let contract = ResearchContract::synthetic_e012_first_cell();
    let tasks_per_run = contract.compile().unwrap().tasks.len();
    let mut out = serde_json::Map::new();

    for &workers in worker_counts {
        let tmp = TempDir::new().unwrap();
        let db_path = tmp.path().join(format!("workers_{workers}.sqlite"));
        let _init = ExecutionStore::open(&db_path).unwrap();

        let wall_start = Instant::now();
        let mut handles = Vec::with_capacity(workers);
        for w in 0..workers {
            let db = db_path.clone();
            let c = contract.clone();
            handles.push(thread::spawn(move || {
                let store = ExecutionStore::open(&db).unwrap();
                let lib = Arc::new(PersistentMockLibrary::in_memory());
                seed_synthetic_e012_library(&lib, &c, 0);
                let host = build_synthetic_host(&c);
                let broker = Arc::new(AuthorityBroker::new(
                    lib as Arc<dyn LibrarySubstrate>,
                    "bench-w-secret",
                ));
                let repair =
                    Arc::new(RepairController::new(Box::new(StandardEngineeringRepairAgent)));
                let runner = Arc::new(SyntheticE012EvaluationRunner::new());
                let ctrl = ExecutionController::new(store.clone(), host, broker, repair, runner);

                let mut lats = Vec::with_capacity(runs_per_worker);
                for r in 0..runs_per_worker {
                    let run_id = format!("w{workers}-t{w}-r{r}");
                    let s = Instant::now();
                    ctrl.admit_contract(&run_id, &c).unwrap();
                    let run = ctrl.drive_run(&run_id, &c).unwrap();
                    assert_eq!(run.state, RunState::Completed);
                    lats.push(s.elapsed().as_micros() as u64);
                }
                (lats, store.metrics())
            }));
        }

        let mut all_lats = Vec::new();
        let mut total_tx = 0u64;
        let mut total_busy = 0u64;
        let mut total_tx_us = 0u64;
        for h in handles {
            let (lats, m) = h.join().unwrap();
            all_lats.extend(lats);
            total_tx += m.total_transactions;
            total_busy += m.busy_retries;
            total_tx_us += m.total_tx_micros;
        }
        let wall_ms = wall_start.elapsed().as_secs_f64() * 1000.0;
        let wall_s = (wall_ms / 1000.0).max(1e-9);
        all_lats.sort_unstable();
        let total_runs = workers * runs_per_worker;
        out.insert(
            format!("{workers}_workers"),
            json!({
                "workers": workers,
                "total_runs": total_runs,
                "total_tasks": total_runs * tasks_per_run,
                "wall_ms": (wall_ms * 100.0).round() / 100.0,
                "runs_per_sec": ((total_runs as f64 / wall_s) * 100.0).round() / 100.0,
                "tasks_per_sec": (((total_runs * tasks_per_run) as f64 / wall_s) * 100.0).round() / 100.0,
                "e2e_p50_us": pct(&all_lats, 0.50),
                "e2e_p95_us": pct(&all_lats, 0.95),
                "e2e_p99_us": pct(&all_lats, 0.99),
                "sqlite_total_tx": total_tx,
                "sqlite_busy_retries": total_busy,
                "sqlite_avg_tx_us": if total_tx > 0 { ((total_tx_us as f64 / total_tx as f64) * 100.0).round() / 100.0 } else { 0.0 },
            }),
        );
    }
    Value::Object(out)
}

fn run_dag_shape_comparison() -> Value {
    let contract = ResearchContract::synthetic_e012_first_cell();
    let chain = build_chain_plan(20);
    let fanout = build_fanout_plan(32);

    let bench_plan = |label: &str, plan: &ExecutionPlan, iterations: usize| -> Value {
        let tmp = TempDir::new().unwrap();
        let db_path = tmp.path().join(format!("{label}.sqlite"));
        let store = ExecutionStore::open(&db_path).unwrap();
        let lib = Arc::new(PersistentMockLibrary::in_memory());
        let host = build_synthetic_host(&contract);
        let broker = Arc::new(AuthorityBroker::new(
            lib as Arc<dyn LibrarySubstrate>,
            "dag-secret",
        ));
        let repair = Arc::new(RepairController::new(Box::new(StandardEngineeringRepairAgent)));
        let runner = Arc::new(SyntheticE012EvaluationRunner::new());
        let ctrl = ExecutionController::new(store.clone(), host, broker, repair, runner);

        let mut lats = Vec::with_capacity(iterations);
        let start = Instant::now();
        for i in 0..iterations {
            let run_id = format!("{label}-{i}");
            let r0 = Instant::now();
            store.create_run(&run_id, plan, &ctrl.controller_id).unwrap();
            let run = ctrl.drive_run(&run_id, &contract).unwrap();
            assert_eq!(run.state, RunState::Completed);
            lats.push(r0.elapsed().as_micros() as u64);
        }
        let wall_ms = start.elapsed().as_secs_f64() * 1000.0;
        let wall_s = (wall_ms / 1000.0).max(1e-9);
        lats.sort_unstable();
        let m = store.metrics();
        json!({
            "tasks_per_run": plan.tasks.len(),
            "iterations": iterations,
            "wall_ms": (wall_ms * 100.0).round() / 100.0,
            "tasks_per_sec": (((iterations * plan.tasks.len()) as f64 / wall_s) * 100.0).round() / 100.0,
            "p50_us": pct(&lats, 0.50),
            "p95_us": pct(&lats, 0.95),
            "p99_us": pct(&lats, 0.99),
            "sqlite_total_tx": m.total_transactions,
            "sqlite_avg_tx_us": if m.total_transactions > 0 { ((m.total_tx_micros as f64 / m.total_transactions as f64) * 100.0).round() / 100.0 } else { 0.0 },
        })
    };

    json!({
        "dependency_heavy_chain_20": bench_plan("chain20", &chain, 20),
        "highly_parallel_fanout_32": bench_plan("fanout32", &fanout, 20),
    })
}

fn run_crash_recovery_under_load(batch_runs: usize) -> Value {
    let contract = ResearchContract::synthetic_e012_first_cell();
    let tmp = TempDir::new().unwrap();
    let db_path = tmp.path().join("crash_load.sqlite");
    let lib_path = tmp.path().join("crash_load_lib.json");

    let lib1 = Arc::new(PersistentMockLibrary::open_file(&lib_path).unwrap());
    seed_synthetic_e012_library(&lib1, &contract, 0);
    let store1 = ExecutionStore::open(&db_path).unwrap();
    let host = build_synthetic_host(&contract);
    let broker1 = Arc::new(AuthorityBroker::new(
        lib1.clone() as Arc<dyn LibrarySubstrate>,
        "crash-secret",
    ));
    let repair = Arc::new(RepairController::new(Box::new(StandardEngineeringRepairAgent)));
    let runner = Arc::new(SyntheticE012EvaluationRunner::new());
    let ctrl1 = ExecutionController::new(store1.clone(), host.clone(), broker1, repair.clone(), runner.clone())
        .with_crash_point(CrashPoint::AfterLibraryCommitBeforeCheckpoint(
            "execute_protected_evaluation".into(),
        ));

    for i in 0..batch_runs {
        let run_id = format!("crash-load-{i}");
        ctrl1.admit_contract(&run_id, &contract).unwrap();
        let _ = ctrl1.drive_run(&run_id, &contract).unwrap_err();
    }

    // Restart fresh controller & measure recovery latency across all interrupted runs.
    let store2 = ExecutionStore::open(&db_path).unwrap();
    let lib2 = Arc::new(PersistentMockLibrary::open_file(&lib_path).unwrap());
    let broker2 = Arc::new(AuthorityBroker::new(
        lib2.clone() as Arc<dyn LibrarySubstrate>,
        "crash-secret",
    ));
    let ctrl2 = ExecutionController::new(store2.clone(), host, broker2, repair, runner);

    let mut recovery_lats = Vec::with_capacity(batch_runs);
    let wall_start = Instant::now();
    for i in 0..batch_runs {
        let run_id = format!("crash-load-{i}");
        let r0 = Instant::now();
        let run = ctrl2
            .drive_run_with_recovery(&run_id, &contract, Some(&ctrl1.controller_id))
            .unwrap();
        assert_eq!(run.state, RunState::Completed);
        recovery_lats.push(r0.elapsed().as_micros() as u64);
    }
    let wall_ms = wall_start.elapsed().as_secs_f64() * 1000.0;
    recovery_lats.sort_unstable();
    let m = lib2.metrics();
    json!({
        "interrupted_runs": batch_runs,
        "total_recovery_wall_ms": (wall_ms * 100.0).round() / 100.0,
        "recovery_p50_us": pct(&recovery_lats, 0.50),
        "recovery_p95_us": pct(&recovery_lats, 0.95),
        "recovery_p99_us": pct(&recovery_lats, 0.99),
        "library_commits_final": lib2.journal_events().len(),
        "duplicate_commits_reconciled": m.duplicate_commits_reconciled,
    })
}

fn run_large_event_history_and_claim_microbench() -> Value {
    let tmp = TempDir::new().unwrap();
    let db_path = tmp.path().join("history.sqlite");
    let store = ExecutionStore::open(&db_path).unwrap();
    let contract = ResearchContract::synthetic_e012_first_cell();
    let plan = contract.compile().unwrap();

    // Populate >10,000 rows in `run_events` across 500 runs (each ~21 events during full run or
    // via synthetic transitions) + measure claim/transition micro-latency!
    let mut claim_lats_us = Vec::with_capacity(500);
    let mut complete_lats_us = Vec::with_capacity(500);

    for i in 0..400 {
        let run_id = format!("hist-run-{i}");
        store.create_run(&run_id, &plan, "bench").unwrap();
        let c0 = Instant::now();
        let lease = store
            .acquire_task_lease(&run_id, "verify_frozen_contract", "bench", 60_000)
            .unwrap();
        claim_lats_us.push(c0.elapsed().as_micros() as u64);
        let t0 = Instant::now();
        store
            .complete_task(&lease, &json!({"ok": true}))
            .unwrap();
        complete_lats_us.push(t0.elapsed().as_micros() as u64);
        let _ = store.promote_runnable_tasks(&run_id, "bench").unwrap();
        for key in ["qualify_evaluator:small", "qualify_evaluator:large", "bind_authority_relay"] {
            let l = store.acquire_task_lease(&run_id, key, "bench", 60_000).unwrap();
            store.complete_task(&l, &json!({"ok": true})).unwrap();
        }
        let _ = store.promote_runnable_tasks(&run_id, "bench").unwrap();
    }

    // Measure `list_events` and `list_tasks` latency on a specific run inside a DB with ~10k+ events.
    let mut list_events_lats = Vec::with_capacity(100);
    let mut list_tasks_lats = Vec::with_capacity(100);
    for i in 0..100 {
        let run_id = format!("hist-run-{}", i * 3);
        let e0 = Instant::now();
        let evs = store.list_events(&run_id).unwrap();
        assert!(!evs.is_empty());
        list_events_lats.push(e0.elapsed().as_micros() as u64);

        let t0 = Instant::now();
        let tasks = store.list_tasks(&run_id).unwrap();
        assert_eq!(tasks.len(), 7);
        list_tasks_lats.push(t0.elapsed().as_micros() as u64);
    }

    claim_lats_us.sort_unstable();
    complete_lats_us.sort_unstable();
    list_events_lats.sort_unstable();
    list_tasks_lats.sort_unstable();

    // Count total rows in run_events directly for exact transparency.
    let conn = rusqlite::Connection::open(&db_path).unwrap();
    let total_event_rows: i64 = conn
        .query_row("SELECT COUNT(*) FROM run_events", [], |r| r.get(0))
        .unwrap();

    json!({
        "total_run_event_rows": total_event_rows,
        "claim_p50_us": pct(&claim_lats_us, 0.50),
        "claim_p95_us": pct(&claim_lats_us, 0.95),
        "claim_p99_us": pct(&claim_lats_us, 0.99),
        "complete_tx_p50_us": pct(&complete_lats_us, 0.50),
        "complete_tx_p95_us": pct(&complete_lats_us, 0.95),
        "complete_tx_p99_us": pct(&complete_lats_us, 0.99),
        "list_events_under_history_p50_us": pct(&list_events_lats, 0.50),
        "list_events_under_history_p95_us": pct(&list_events_lats, 0.95),
        "list_events_under_history_p99_us": pct(&list_events_lats, 0.99),
        "list_tasks_under_history_p50_us": pct(&list_tasks_lats, 0.50),
        "list_tasks_under_history_p95_us": pct(&list_tasks_lats, 0.95),
        "list_tasks_under_history_p99_us": pct(&list_tasks_lats, 0.99),
    })
}

fn run_evaluator_cold_vs_warm_bench(exe_path: &Path) -> Value {
    let real_sha = sha256_hex(&fs::read(exe_path).expect("read kammi-v2 binary"));

    // Cold-per-call benchmark (5 renders)
    let cold_rt = Arc::new(SubprocessEvaluatorRuntime::new(
        exe_path, false, 3_000, 3_000, false,
    ));
    let mut cold_host = EvaluatorHost::new();
    cold_host.register(
        EvaluatorSpec {
            evaluator_id: "cold".into(),
            model_alias: "bench-cold".into(),
            binary_sha256: real_sha.clone(),
            require_render_only_guard: true,
            init_contract: InitializationContract::ColdPerCall { max_cold_ms: 5_000 },
        },
        cold_rt.clone(),
    );
    let cold_qual_start = Instant::now();
    cold_host.qualify("cold").unwrap();
    let cold_qual_ms = cold_qual_start.elapsed().as_secs_f64() * 1000.0;
    let mut cold_render_us = Vec::new();
    for i in 0..8 {
        let s = Instant::now();
        let _ = cold_rt.render(&format!("t-{i}"), "bench-payload").unwrap();
        cold_render_us.push(s.elapsed().as_micros() as u64);
    }
    cold_render_us.sort_unstable();

    // Warm-qualified benchmark (1 init + 50 renders)
    let warm_rt = Arc::new(SubprocessEvaluatorRuntime::new(
        exe_path, true, 3_000, 3_000, false,
    ));
    let mut warm_host = EvaluatorHost::new();
    warm_host.register(
        EvaluatorSpec {
            evaluator_id: "warm".into(),
            model_alias: "bench-warm".into(),
            binary_sha256: real_sha,
            require_render_only_guard: true,
            init_contract: InitializationContract::WarmQualified {
                max_init_ms: 5_000,
                max_render_ms: 3_000,
                require_fresh_task_state: true,
            },
        },
        warm_rt.clone(),
    );
    let warm_qual_start = Instant::now();
    warm_host.qualify("warm").unwrap();
    let warm_qual_ms = warm_qual_start.elapsed().as_secs_f64() * 1000.0;
    let mut warm_render_us = Vec::new();
    for i in 0..50 {
        let s = Instant::now();
        let _ = warm_rt.render(&format!("t-{i}"), "bench-payload").unwrap();
        warm_render_us.push(s.elapsed().as_micros() as u64);
    }
    warm_render_us.sort_unstable();
    warm_rt.shutdown_warm_child();

    json!({
        "cold_qualification_ms": (cold_qual_ms * 100.0).round() / 100.0,
        "cold_render_p50_us": pct(&cold_render_us, 0.50),
        "cold_render_p95_us": pct(&cold_render_us, 0.95),
        "warm_qualification_ms": (warm_qual_ms * 100.0).round() / 100.0,
        "warm_render_p50_us": pct(&warm_render_us, 0.50),
        "warm_render_p95_us": pct(&warm_render_us, 0.95),
        "warm_render_p99_us": pct(&warm_render_us, 0.99),
    })
}

fn run_http_library_bench() -> Value {
    let contract = ResearchContract::synthetic_e012_first_cell();
    let srv = LocalHttpLibraryServer::start_in_memory("bench-actor", "bench-master").unwrap();
    seed_synthetic_e012_library(srv.backing(), &contract, 0);
    let client = Arc::new(srv.client());
    let broker = Arc::new(AuthorityBroker::new(
        client.clone() as Arc<dyn LibrarySubstrate>,
        "http-bench-secret",
    ));

    let tmp = TempDir::new().unwrap();
    let store = ExecutionStore::open(tmp.path().join("http_bench.sqlite")).unwrap();
    let host = build_synthetic_host(&contract);
    let repair = Arc::new(RepairController::new(Box::new(StandardEngineeringRepairAgent)));
    let runner = Arc::new(SyntheticE012EvaluationRunner::new());
    let ctrl = ExecutionController::new(store, host, broker, repair, runner);

    let mut run_lats = Vec::new();
    let wall_start = Instant::now();
    for i in 0..20 {
        let run_id = format!("http-bench-{i}");
        let s = Instant::now();
        ctrl.admit_contract(&run_id, &contract).unwrap();
        let run = ctrl.drive_run(&run_id, &contract).unwrap();
        assert_eq!(run.state, RunState::Completed);
        run_lats.push(s.elapsed().as_micros() as u64);
    }
    let wall_ms = wall_start.elapsed().as_secs_f64() * 1000.0;
    run_lats.sort_unstable();
    let http_stats = client.latency_stats();
    let srv_metrics = srv.backing().metrics();
    json!({
        "runs": 20,
        "wall_ms": (wall_ms * 100.0).round() / 100.0,
        "e2e_p50_us": pct(&run_lats, 0.50),
        "e2e_p95_us": pct(&run_lats, 0.95),
        "http_total_requests": http_stats.requests,
        "http_req_p50_us": http_stats.p50_us,
        "http_req_p95_us": http_stats.p95_us,
        "http_req_p99_us": http_stats.p99_us,
        "duplicate_commits_reconciled": srv_metrics.duplicate_commits_reconciled,
        "journal_events": srv.backing().journal_events().len(),
    })
}

fn find_kammi_v2_exe() -> PathBuf {
    let cur = env::current_exe().expect("current exe");
    let dir = cur.parent().expect("exe parent");
    let candidate = dir.join(if cfg!(windows) {
        "kammi-v2.exe"
    } else {
        "kammi-v2"
    });
    assert!(
        candidate.exists(),
        "expected kammi-v2 binary next to bench_v2 at {}",
        candidate.display()
    );
    candidate
}

fn main() {
    let args: Vec<String> = env::args().collect();
    let out_path = args
        .windows(2)
        .find(|w| w[0] == "--out")
        .map(|w| PathBuf::from(&w[1]));
    let label = args
        .windows(2)
        .find(|w| w[0] == "--label")
        .map(|w| w[1].clone())
        .unwrap_or_else(|| "unlabeled".into());

    let exe_path = find_kammi_v2_exe();
    let total_start = Instant::now();

    let report = json!({
        "label": label,
        "scale_sweep": run_scale_sweep(&[1, 10, 100, 1000]),
        "worker_concurrency_sweep": run_worker_concurrency_sweep(&[1, 4, 8, 16], 10),
        "dag_shapes": run_dag_shape_comparison(),
        "crash_recovery_under_load": run_crash_recovery_under_load(20),
        "large_history_and_microbench": run_large_event_history_and_claim_microbench(),
        "subprocess_evaluator_cold_vs_warm": run_evaluator_cold_vs_warm_bench(&exe_path),
        "http_library_over_tcp": run_http_library_bench(),
        "total_benchmark_wall_ms": (total_start.elapsed().as_secs_f64() * 1000.0 * 100.0).round() / 100.0,
    });

    let pretty = serde_json::to_string_pretty(&report).unwrap();
    if let Some(p) = out_path {
        if let Some(parent) = p.parent() {
            fs::create_dir_all(parent).unwrap();
        }
        fs::write(&p, &pretty).unwrap();
    }
    println!("{pretty}");
}
