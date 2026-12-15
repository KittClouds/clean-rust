//! `kammi-v2` CLI for compiling contracts, running/resuming durable synthetic E012
//! workflows, inspecting SQLite checkpoints, and testing OS-level crash recovery.

use kammi_v2::broker::{AuthorityBroker, LibrarySubstrate, PersistentMockLibrary};
use kammi_v2::contracts::ResearchContract;
use kammi_v2::controller::{
    seed_synthetic_e012_library, CrashPoint, ExecutionController, SyntheticE012EvaluationRunner,
};
use kammi_v2::evaluator::{EvaluatorHost, SyntheticEvaluatorRuntime};
use kammi_v2::repair::{RepairController, StandardEngineeringRepairAgent};
use kammi_v2::store::ExecutionStore;
use std::env;
use std::path::PathBuf;
use std::process;
use std::sync::Arc;

fn usage() -> ! {
    eprintln!(
        "Usage:\n\
         \tkammi-v2 plan-e012\n\
         \tkammi-v2 run-synthetic --db <sqlite> --library <json> --run-id <id> [--lease-ttl-ms <ms>] [--inject-stall] [--inject-relay-outage] [--crash-during <task_key>] [--crash-after-commit <task_key>]\n\
         \tkammi-v2 resume-synthetic --db <sqlite> --library <json> --run-id <id> [--lease-ttl-ms <ms>] [--reclaim-dead-owner <id>] [--force-expire-leases]\n\
         \tkammi-v2 status --db <sqlite> --run-id <id>\n\
         \tkammi-v2 mock-evaluator [--evaluator-id <id>] [--mode <mode>] [--stall-ms <ms>] [--leak] [--unguarded] [--warm-stdio]"
    );
    process::exit(2);
}

fn flag_value(args: &[String], name: &str) -> Option<String> {
    args.windows(2)
        .find(|w| w[0] == name)
        .map(|w| w[1].clone())
}

fn has_flag(args: &[String], name: &str) -> bool {
    args.iter().any(|a| a == name)
}

fn build_synthetic_controller(
    db_path: &PathBuf,
    lib_path: &PathBuf,
    contract: &ResearchContract,
    initial_stall: bool,
    initial_outages: u32,
    seed_library: bool,
    crash: Option<CrashPoint>,
) -> (ExecutionController, Arc<PersistentMockLibrary>) {
    let store = ExecutionStore::open(db_path).expect("open sqlite execution store");
    let lib = Arc::new(PersistentMockLibrary::open_file(lib_path).expect("open mock library"));
    if seed_library {
        seed_synthetic_e012_library(&lib, contract, initial_outages);
    }

    let mut host = EvaluatorHost::new();
    for ev in &contract.evaluators {
        let rt: Arc<dyn kammi_v2::evaluator::EvaluatorRuntime> =
            if ev.evaluator_id == "large" && initial_stall {
                Arc::new(SyntheticEvaluatorRuntime::initially_stalled(&ev.binary_sha256))
            } else {
                Arc::new(SyntheticEvaluatorRuntime::healthy(&ev.binary_sha256))
            };
        host.register(ev.clone(), rt);
    }

    let broker = Arc::new(AuthorityBroker::new(
        lib.clone() as Arc<dyn LibrarySubstrate>,
        "kammi-v2-synthetic-broker-key",
    ));
    let repair = Arc::new(RepairController::new(Box::new(StandardEngineeringRepairAgent)));
    let runner = Arc::new(SyntheticE012EvaluationRunner::new());
    let mut ctrl = ExecutionController::new(store, Arc::new(host), broker, repair, runner);
    if let Some(cp) = crash {
        ctrl = ctrl.with_crash_point(cp);
    }
    (ctrl, lib)
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() < 2 {
        usage();
    }

    let contract = ResearchContract::synthetic_e012_first_cell();
    match args[1].as_str() {
        "authority-proxy" => {
            let code = kammi_v2::authority_proxy::run_authority_proxy_server();
            process::exit(code);
        }
        "mock-evaluator" => {
            let code = kammi_v2::process_evaluator::run_mock_evaluator_child(&args[2..]);
            process::exit(code);
        }
        "plan-e012" => {
            let plan = contract.compile().expect("compile E012 DAG");
            println!("{}", serde_json::to_string_pretty(&plan).unwrap());
        }
        "run-synthetic" => {
            let db = PathBuf::from(flag_value(&args, "--db").unwrap_or_else(|| usage()));
            let lib_path = PathBuf::from(flag_value(&args, "--library").unwrap_or_else(|| usage()));
            let run_id = flag_value(&args, "--run-id").unwrap_or_else(|| usage());
            let lease_ttl_ms: i64 = flag_value(&args, "--lease-ttl-ms")
                .and_then(|v| v.parse().ok())
                .unwrap_or(60_000);
            let stall = has_flag(&args, "--inject-stall");
            let outages = if has_flag(&args, "--inject-relay-outage") { 1 } else { 0 };
            let crash = flag_value(&args, "--crash-during")
                .map(CrashPoint::AfterTaskClaim)
                .or_else(|| {
                    flag_value(&args, "--crash-after-commit")
                        .map(CrashPoint::AfterLibraryCommitBeforeCheckpoint)
                });

            let (mut ctrl, lib) =
                build_synthetic_controller(&db, &lib_path, &contract, stall, outages, true, crash);
            ctrl = ctrl.with_lease_ttl_ms(lease_ttl_ms);
            ctrl.admit_contract(&run_id, &contract)
                .expect("admit contract");
            match ctrl.drive_run(&run_id, &contract) {
                Ok(run) => {
                    println!(
                        "{}",
                        serde_json::to_string_pretty(&serde_json::json!({
                            "run": run,
                            "library_journal_count": lib.journal_events().len(),
                        }))
                        .unwrap()
                    );
                }
                Err(kammi_v2::controller::ControllerError::SimulatedCrash(stage)) => {
                    eprintln!("SIMULATED_HARD_CRASH:{stage}");
                    process::exit(91);
                }
                Err(e) => {
                    eprintln!("CONTROLLER_ERROR:{e}");
                    process::exit(1);
                }
            }
        }
        "resume-synthetic" => {
            let db = PathBuf::from(flag_value(&args, "--db").unwrap_or_else(|| usage()));
            let lib_path = PathBuf::from(flag_value(&args, "--library").unwrap_or_else(|| usage()));
            let run_id = flag_value(&args, "--run-id").unwrap_or_else(|| usage());
            let lease_ttl_ms: i64 = flag_value(&args, "--lease-ttl-ms")
                .and_then(|v| v.parse().ok())
                .unwrap_or(60_000);
            let dead_owner = flag_value(&args, "--reclaim-dead-owner");
            let force_expire = has_flag(&args, "--force-expire-leases");

            let (mut ctrl, lib) =
                build_synthetic_controller(&db, &lib_path, &contract, false, 0, false, None);
            ctrl = ctrl.with_lease_ttl_ms(lease_ttl_ms);
            if force_expire {
                ctrl.store
                    .force_expire_leases(&run_id)
                    .expect("force expire stale leases");
            }
            let run = ctrl
                .drive_run_with_recovery(&run_id, &contract, dead_owner.as_deref())
                .expect("resume synthetic run");
            println!(
                "{}",
                serde_json::to_string_pretty(&serde_json::json!({
                    "run": run,
                    "library_journal_count": lib.journal_events().len(),
                }))
                .unwrap()
            );
        }
        "status" => {
            let db = PathBuf::from(flag_value(&args, "--db").unwrap_or_else(|| usage()));
            let run_id = flag_value(&args, "--run-id").unwrap_or_else(|| usage());
            let store = ExecutionStore::open(&db).expect("open sqlite store");
            let run = store.get_run(&run_id).expect("load run");
            let tasks = store.list_tasks(&run_id).expect("list tasks");
            let events = store.list_events(&run_id).expect("list events");
            println!(
                "{}",
                serde_json::to_string_pretty(&serde_json::json!({
                    "run": run,
                    "tasks": tasks,
                    "audit_event_count": events.len(),
                }))
                .unwrap()
            );
        }
        _ => usage(),
    }
}
