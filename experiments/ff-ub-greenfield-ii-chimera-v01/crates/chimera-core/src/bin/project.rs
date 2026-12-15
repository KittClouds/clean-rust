use chimera_core::{EntityDescriptor, GraphProjection, RelationClaim};
use serde::Deserialize;
use std::io::{self, BufWriter};

#[derive(Deserialize)]
struct ProjectionInput {
    entities: Vec<EntityDescriptor>,
    claims: Vec<RelationClaim>,
}

fn main() {
    if let Err(error) = run() {
        eprintln!("chimera-project: {error}");
        std::process::exit(2);
    }
}

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let stdin = io::stdin();
    let input: ProjectionInput = serde_json::from_reader(stdin.lock())?;
    let projection = GraphProjection::build(&input.entities, &input.claims)?;
    let stdout = io::stdout();
    serde_json::to_writer(BufWriter::new(stdout.lock()), &projection)?;
    Ok(())
}
