use abyss_coop_core::{read_population_index, run_common, run_independent, run_shared_acquisition};
use std::{env, fs, path::Path};
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let root_arg = env::args().nth(1).ok_or("fixture root missing")?;
    let root = Path::new(&root_arg);
    let entries = read_population_index(&root.join("data/fixtures/POPULATION-INDEX-GF07-FRESH-V01.jsonl"))?;
    let mut all = Vec::new();
    for entry in entries {
        let direct = run_independent(root, &entry)?;
        let shared = run_shared_acquisition(root, &entry)?;
        let common = run_common(root, &entry)?;
        let identity = serde_json::json!({"role":entry.role,"generation":entry.generation,
            "source_snapshot_id":entry.source_snapshot_id,"file":entry.file,
            "sha256":entry.sha256,"bytes":entry.bytes,"objects":entry.objects,
            "typed_relations":entry.typed_relations,"consumers":entry.consumers,"dimension":entry.dimension});
        all.push(serde_json::json!({"entry":identity,"direct":direct,"shared":shared,"common":common}));
    }
    fs::write(root.join("native-receipts.json"), serde_json::to_vec_pretty(&all)?)?;
    Ok(())
}
