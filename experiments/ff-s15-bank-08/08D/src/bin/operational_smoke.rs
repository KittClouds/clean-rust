use bank08_operational_worlds::smoke_matrix;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let result = smoke_matrix()?;
    println!(
        "families={} queries={} determined={} correct={} incorrect={} abstained={} consistent={}",
        result.families,
        result.queries,
        result.determined,
        result.correct,
        result.incorrect,
        result.abstained,
        result.is_consistent()
    );
    if !result.is_consistent() || result.incorrect != 0 {
        return Err("operational reference smoke failed".into());
    }
    Ok(())
}
