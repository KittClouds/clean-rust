use alpine_ettin_ae02::capsule_v2::{verify_capsule_versioned};
use alpine_ettin_ae02::exact_s0_v2::{ExactS0v2Machine, S0v2Config};
use alpine_ettin_ae02::population_gen::generate_ae02_open_populations;
use alpine_ettin_ae02::source_maps::SourceMap;
use alpine_ettin_ae02::world::{bytes_to_states, Episode};
use std::env;
use std::fs::{self, File};
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};
use std::process;

fn flag_val<'a>(args: &'a [String], flag: &str) -> Option<&'a str> {
    args.windows(2).find(|w| w[0] == flag).map(|w| w[1].as_str())
}

fn eval_s0v2(split_path: &Path, out_path: &Path) -> Result<(), String> {
    let norm = split_path.to_string_lossy().to_ascii_lowercase();
    if norm.contains("confirm_custody") || norm.contains("ae02_confirm") {
        return Err("CUSTODY BLOCK: cannot evaluate unsealed AE02-CONFIRM without external verifier unlock".into());
    }
    let file = File::open(split_path).map_err(|e| e.to_string())?;
    let reader = BufReader::new(file);

    let mut total = 0usize;
    let mut exact_set = 0usize;
    let mut map1 = 0usize;
    let mut noisy_comp_tot = 0usize;
    let mut noisy_comp_map1 = 0usize;
    let mut machine = ExactS0v2Machine::new(S0v2Config::default());

    for line_res in reader.lines() {
        let line = line_res.map_err(|e| e.to_string())?;
        if line.trim().is_empty() {
            continue;
        }
        let ep: Episode = serde_json::from_str(&line).map_err(|e| e.to_string())?;
        machine.observe_context(ep.containers_meta.clone(), ep.nonce_verbs.clone(), ep.eps_noise);
        for ev in &ep.support_events {
            machine.acquire(ev).map_err(|e| e.to_string())?;
        }
        let pred = machine.execute(&ep.query).map_err(|e| e.to_string())?;
        total += 1;
        if pred.expected_world_states == ep.evaluator_only.expected_world_states {
            exact_set += 1;
        }
        let top1 = pred
            .world_distribution
            .iter()
            .max_by(|a, b| a.1.total_cmp(&b.1))
            .map(|(w, _)| w);
        let ok_map1 = match top1 {
            Some(w) => ep.evaluator_only.expected_world_states.contains(w),
            None => ep.evaluator_only.expected_world_states.is_empty(),
        };
        if ok_map1 {
            map1 += 1;
        }
        if ep.stratum == "stress_noisy_composite" {
            noisy_comp_tot += 1;
            if ok_map1 {
                noisy_comp_map1 += 1;
            }
        }
    }

    let rep = serde_json::json!({
        "schema": "ae02.eval_s0v2_report/1",
        "split_path": split_path.to_string_lossy(),
        "total_episodes": total,
        "exact_world_set_match": exact_set,
        "exact_world_set_rate": exact_set as f64 / total.max(1) as f64,
        "map1_match": map1,
        "map1_rate": map1 as f64 / total.max(1) as f64,
        "noisy_composite_total": noisy_comp_tot,
        "noisy_composite_map1": noisy_comp_map1,
    });
    if let Some(p) = out_path.parent() {
        fs::create_dir_all(p).map_err(|e| e.to_string())?;
    }
    let s = serde_json::to_string_pretty(&rep).unwrap();
    fs::write(out_path, &s).map_err(|e| e.to_string())?;
    println!("{s}");
    Ok(())
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() < 2 {
        eprintln!("Usage: ae02_cli <generate-open-populations|eval-s0v2|source-map-compose|verify-capsule> [flags]");
        process::exit(2);
    }
    let res: Result<(), String> = match args[1].as_str() {
        "generate-open-populations" => {
            let ex = PathBuf::from(flag_val(&args, "--exclusion").unwrap_or(
                r"C:\code land\clean-rust\experiments\alpine-ettin-ae-02a-reconciliation-v01\manifests\OPEN-EXCLUSION-MANIFEST.json",
            ));
            let out_dir = PathBuf::from(flag_val(&args, "--out-dir").unwrap_or(
                r"D:\Kinetic-Kammi\Research-Banks\AE-02\open_populations",
            ));
            generate_ae02_open_populations(&ex, &out_dir).map(|sum| {
                println!("{}", serde_json::to_string_pretty(&sum).unwrap());
            })
        }
        "eval-s0v2" => {
            let split = PathBuf::from(flag_val(&args, "--split").ok_or("missing --split").unwrap());
            let out = PathBuf::from(flag_val(&args, "--out").ok_or("missing --out").unwrap());
            eval_s0v2(&split, &out)
        }
        "source-map-compose" => {
            let f_json = flag_val(&args, "--f").unwrap_or("{\"arity\":3,\"coords\":[2,1,3]}");
            let g_json = flag_val(&args, "--g").unwrap_or("{\"arity\":3,\"coords\":[1,0,2]}");
            let f = SourceMap::restore(f_json).map_err(|e| e.to_string()).unwrap();
            let g = SourceMap::restore(g_json).map_err(|e| e.to_string()).unwrap();
            let comp = f.compose(&g).map_err(|e| e.to_string()).unwrap();
            let demo_out = comp.execute(&bytes_to_states(&[1, 2, 3]).unwrap()).unwrap();
            println!(
                "{}",
                serde_json::to_string_pretty(&serde_json::json!({
                    "f": f,
                    "g": g,
                    "g_after_f": comp,
                    "demo_123_out": demo_out.iter().map(|s| s.as_u8()).collect::<Vec<_>>()
                }))
                .unwrap()
            );
            Ok(())
        }
        "verify-capsule" => {
            let p = PathBuf::from(flag_val(&args, "--capsule").expect("--capsule required"));
            let parent = flag_val(&args, "--parent-gen").unwrap_or("ae02_train_v1");
            let schema = flag_val(&args, "--schema-id").unwrap_or("alpine_ettin.ae02.capsule/1");
            let key = *b"ae01-research-hold-dev-hmac-v001";
            fs::read(&p)
                .map_err(|e| e.to_string())
                .and_then(|b| verify_capsule_versioned(&b, &key, parent, schema).map_err(|e| e.to_string()))
                .map(|vc| {
                    println!(
                        "{}",
                        serde_json::json!({
                            "ok": true,
                            "format_version": vc.format_version,
                            "capability_id": vc.header.capability_id
                        })
                    );
                })
        }
        other => Err(format!("unknown subcommand {other}")),
    };
    if let Err(e) = res {
        eprintln!("ERROR: {e}");
        process::exit(1);
    }
}
