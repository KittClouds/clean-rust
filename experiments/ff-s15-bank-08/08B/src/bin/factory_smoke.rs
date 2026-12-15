use bank08_curriculum_factory::{enumerate_prediction_counts, generate, smoke_specs};
use bank08_exact_algebra::PublicHistory;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let specs = smoke_specs();
    let mut query_count = 0_usize;
    let mut reference_checks = 0_usize;
    let mut ambiguous_queries = 0_usize;
    let mut identifiable_queries = 0_usize;

    for spec in &specs {
        let family = generate(*spec)?;
        let history = PublicHistory::new(spec.dimension, family.public.support.clone())?;
        let solution = history.solution_space();
        if solution.rank != spec.target_rank || !solution.consistent {
            return Err(format!("rank contract failed for {spec:?}").into());
        }

        for (query_index, query) in family.public.query_inputs.iter().enumerate() {
            let algebra = history.prediction_counts(*query)?;
            let enumerated = enumerate_prediction_counts(&family.public, query_index)?;
            if algebra != enumerated {
                return Err(format!("independent oracle mismatch for {spec:?}").into());
            }
            if algebra.is_identifiable() {
                identifiable_queries += 1;
            } else {
                ambiguous_queries += 1;
            }
            query_count += 1;
            reference_checks += 1;
        }
    }

    println!("stage=08B_FACTORY_SMOKE");
    println!("families={}", specs.len());
    println!("queries={query_count}");
    println!("independent_oracle_checks={reference_checks}");
    println!("identifiable_queries={identifiable_queries}");
    println!("ambiguous_queries={ambiguous_queries}");
    println!("corpus_rows_written=0");
    Ok(())
}
