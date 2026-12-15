use abyss_coop_core::{read_population_index, run_common, run_independent, run_shared_acquisition};
use std::{env, fs, path::Path};
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let root = Path::new(env::args().nth(1).as_deref().ok_or("fixture root missing")?);
    let entries = read_population_index(&root.join("data/fixtures/POPULATION-INDEX-GF07-FRESH-V01.jsonl"))?;
    let mut all = Vec::new();
    for entry in entries {
        let direct = run_independent(root, &entry)?;
        let shared = run_shared_acquisition(root, &entry)?;
        let common = run_common(root, &entry)?;
        all.push(serde_json::json!({"entry":entry,"direct":direct,"shared":shared,"common":common}));
    }
    fs::write(root.join("native-receipts.json"), serde_json::to_vec_pretty(&all)?)?;
    Ok(())
}
