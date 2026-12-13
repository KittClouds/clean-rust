//! `forge <command> <experiments-dir> <out-dir> <population,...> [repeats]`

use std::fs;
use std::io::Write;
use std::path::Path;

use grimoire_forge::{arms, forensics, territories};
use grimoire_forge::populations::population;

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    assert!(args.len() >= 4, "forge <command> <experiments-dir> <out-dir> <population,...> [repeats]");
    let root = Path::new(&args[1]);
    let out = Path::new(&args[2]);
    fs::create_dir_all(out).expect("out dir");
    let config = root.join("grimoire-gr04r-invocation-rescue-v01/config/exposed-populations.json");
    let exposed: serde_json::Value = serde_json::from_str(&fs::read_to_string(config).expect("config")).expect("json");
    let repeats: usize = args.get(4).map_or(5, |s| s.parse().expect("repeats"));
    // Optional sixth argument: the arms to run, for single-arm memory measurements.
    let chosen: Vec<&str> = args.get(5).map_or_else(|| arms::ARMS.to_vec(), |s| s.split(',').collect());
    let mut rows = Vec::new();
    if args[0] == "family-synthetic" {
        rows = territories::family_synthetic();
    }
    for name in args[3].split(',').filter(|_| args[0] != "family-synthetic") {
        let mut p = population(name, &exposed);
        match args[0].as_str() {
            "decompose" => rows.extend(forensics::decompose(&p, repeats)),
            "support" => rows.extend(forensics::support_stats(&p, 2_000_000)),
            "lost" => rows.push(forensics::lost_case(&p, "template-or-literal-08")),
            "arms" => rows.extend(arms::run_population(&p, &chosen, repeats)),
            "acquisition" => rows.push(territories::acquisition(&p, repeats)),
            "family" => rows.extend(territories::family(&p)),
            "obstructions" => rows.extend(territories::obstructions(&p)),
            "placebo" => rows.extend(territories::placebo_control(name, &exposed, repeats)),
            "semantic" => rows.extend(territories::semantic(&p)),
            "queries" => rows.extend(territories::queries(name, &exposed)),
            "living" => rows.extend(territories::incremental(&mut p)),
            other => panic!("unknown command {other}"),
        }
        eprintln!("{} {name} done", args[0]);
    }
    let mut f = fs::File::create(out.join(format!("{}.jsonl", args[0]))).expect("create");
    for r in rows {
        writeln!(f, "{r}").expect("write");
    }
}
