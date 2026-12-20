mod candidate {
    include!("../main.rs");

    pub(super) fn run_replacement(smoke: bool) -> Result<(), Box<dyn std::error::Error>> {
        let started = Instant::now();
        let gen = Dist::atoms(&[(0.12, 0.14), (0.68, 0.86)]);
        let pooled = Dist::atoms(&[
            (0.16, 0.08),
            (0.3733333333333333, 0.12),
            (0.75, 0.80),
        ]);
        let pairings = [Pairing::Positive, Pairing::Negative, Pairing::Independent];
        let seeds = [0xA704_1001, 0xA704_1002, 0xA704_1003];
        let fixtures: Vec<_> = pairings
            .into_iter()
            .zip(seeds)
            .map(|(pairing, seed)| {
                let scenario = scenario(
                    &format!("replacement_null_tied_atoms_{}", pairing.label()),
                    "replacement_tied_atoms_equal_cvar",
                    pairing,
                    gen.clone(),
                    pooled.clone(),
                    [0.0; STRATA],
                    0.0,
                    true,
                    if smoke { seed ^ 0x5245_504C_5F53_4D4B } else { seed },
                );
                record_fixture(&scenario, if smoke { 20 } else { 1_000 })
            })
            .collect();
        let doc = Qualification {
            schema: "gen04_h2_feasibility_replacement/v1",
            mode: if smoke {
                "SMOKE_DEVELOPMENT_ONLY"
            } else {
                "SYNTHETIC_REPLACEMENT_QUALIFICATION"
            },
            clusters: N_WORLDS,
            clusters_per_stratum: WORLDS_PER_STRATUM,
            strata_weights: [1.0 / STRATA as f64; STRATA],
            development_fixed_thresholds: [ETA_G, ETA_P],
            h2_alpha: H2_ALPHA,
            h2_two_sided_tail_alpha: H2_TWO_SIDED_TAIL,
            threshold_grid_intervals: GRID_STEPS,
            fixed_rng_seed_policy: if smoke {
                "development smoke uses qualification seed XOR 0x5245504C5F534D4B; not qualification evidence"
            } else {
                "replacement qualification seeds frozen in QUALIFICATION_REPLACEMENT_FREEZE.md"
            },
            runtime_seconds: started.elapsed().as_secs_f64(),
            fixtures,
        };
        let output = if smoke {
            "experiments/genesis-gen-04/h2-feasibility-v01/results/tied_atom_replacement_smoke.json"
        } else {
            "experiments/genesis-gen-04/h2-feasibility-v01/results/tied_atom_replacement_qualification.json"
        };
        if let Some(parent) = Path::new(output).parent() {
            fs::create_dir_all(parent)?;
        }
        fs::write(output, serde_json::to_string_pretty(&doc)?)?;
        println!("wrote {output} ({} fixtures); elapsed {:.3}s", doc.fixtures.len(), doc.runtime_seconds);
        Ok(())
    }
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args().collect();
    let smoke = args.iter().any(|arg| arg == "--smoke");
    if smoke || args.iter().any(|arg| arg == "--qualify") {
        candidate::run_replacement(smoke)
    } else {
        Err("usage: qualify_tied_atom_replacement --smoke | --qualify".into())
    }
}
