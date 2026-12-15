//! ROB-04 RG01 native developmental census harness.
//! Preflight only. No workload runs in this binary until separate owner authorisation.

use gen_engine::FrozenProfile;

fn main() {
    let mode = std::env::args().nth(1).unwrap_or_else(|| "preflight".to_string());
    match mode.as_str() {
        "preflight" => {
            // Links the parent engine with the W1-H32 feature set and reads the native
            // profile configuration without executing any query.
            let cfg = FrozenProfile::Gen.config();
            println!("census_w1h32 preflight");
            println!("profile_id={}", cfg.id);
            println!("family={}", cfg.family);
            println!("workload_invocations=0");
        }
        other => {
            eprintln!("refused: mode '{other}' is not authorised. Only 'preflight' exists.");
            std::process::exit(2);
        }
    }
}
