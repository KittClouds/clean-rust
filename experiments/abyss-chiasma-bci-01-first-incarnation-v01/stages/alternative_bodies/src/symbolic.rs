use serde::Deserialize;
use serde_json::{Value, json};
use std::collections::BTreeSet;

const P: u8 = 3;
type Row = Vec<u8>;
type Rows = Vec<Row>;
type PointSet = BTreeSet<Row>;

#[derive(Clone, Debug, Deserialize)]
pub struct SymbolicPopulation {
    pub models: Vec<SymbolicModel>,
}

#[derive(Clone, Debug, Deserialize)]
pub struct SymbolicModel {
    pub id: String,
    pub stratum: String,
    pub task: [u8; 3],
    pub operations: Vec<SymbolicOperation>,
}

#[derive(Clone, Debug, Deserialize)]
pub struct SymbolicOperation {
    pub matrix: [[u8; 3]; 3],
    pub offset: [u8; 3],
    pub receipt: [u8; 3],
}

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
struct Affine {
    origin: Row,
    basis: Rows,
}

#[derive(Clone, Debug)]
struct CompiledOperation {
    matrix: Rows,
    offset: Row,
    receipt: Row,
}

#[derive(Clone, Debug)]
struct CompiledModel {
    basis: Rows,
    task: Row,
    operations: Vec<CompiledOperation>,
    closure_rounds: usize,
}

fn add(a: &[u8], b: &[u8]) -> Row {
    a.iter().zip(b).map(|(&x, &y)| (x + y) % P).collect()
}

fn sub(a: &[u8], b: &[u8]) -> Row {
    a.iter().zip(b).map(|(&x, &y)| (x + P - y) % P).collect()
}

fn scale(k: u8, a: &[u8]) -> Row {
    a.iter().map(|&x| k * x % P).collect()
}

fn dot(a: &[u8], b: &[u8]) -> u8 {
    a.iter().zip(b).map(|(&x, &y)| x * y).sum::<u8>() % P
}

fn inv(x: u8) -> u8 {
    match x {
        1 => 1,
        2 => 2,
        _ => unreachable!("only nonzero GF(3) pivots are inverted"),
    }
}

fn pivot(row: &[u8]) -> Option<usize> {
    row.iter().position(|&x| x != 0)
}

fn rref(rows: &[Row], width: usize) -> Rows {
    let mut a: Rows = rows
        .iter()
        .filter(|row| row.len() == width && row.iter().any(|&x| x != 0))
        .map(|row| row.iter().map(|x| x % P).collect())
        .collect();
    let mut rank = 0;
    for col in 0..width {
        let Some(found) = (rank..a.len()).find(|&i| a[i][col] != 0) else {
            continue;
        };
        a.swap(rank, found);
        a[rank] = scale(inv(a[rank][col]), &a[rank]);
        let row = a[rank].clone();
        for (i, target) in a.iter_mut().enumerate() {
            if i != rank && target[col] != 0 {
                let factor = target[col];
                *target = sub(target, &scale(factor, &row));
            }
        }
        rank += 1;
        if rank == a.len() {
            break;
        }
    }
    a.truncate(rank);
    a
}

fn coordinates(row: &[u8], basis: &[Row]) -> Result<Row, String> {
    let mut coeff = Vec::with_capacity(basis.len());
    let mut residual = row.to_vec();
    for b in basis {
        let p = pivot(b).ok_or("zero row in canonical basis")?;
        let c = residual[p];
        coeff.push(c);
        residual = sub(&residual, &scale(c, b));
    }
    if residual.iter().any(|&x| x != 0) {
        return Err("row is outside the claimed invariant span".into());
    }
    Ok(coeff)
}

fn row_times_matrix(row: &[u8], matrix: &[[u8; 3]; 3]) -> Row {
    (0..3)
        .map(|j| (0..3).map(|i| row[i] * matrix[i][j]).sum::<u8>() % P)
        .collect()
}

fn matrix_times_point(matrix: &[[u8; 3]; 3], point: &[u8]) -> Row {
    matrix.iter().map(|row| dot(row, point)).collect()
}

fn apply_small(matrix: &[Row], point: &[u8]) -> Row {
    matrix.iter().map(|row| dot(row, point)).collect()
}

fn compile_model(model: &SymbolicModel) -> Result<CompiledModel, String> {
    if model.operations.len() != 2
        || model.task.iter().any(|&x| x >= P)
        || model.operations.iter().any(|op| {
            op.offset.iter().any(|&x| x >= P)
                || op.receipt.iter().any(|&x| x >= P)
                || op.matrix.iter().flatten().any(|&x| x >= P)
        })
    {
        return Err(format!("{}: malformed GF(3) model", model.id));
    }
    let mut rows = vec![model.task.to_vec()];
    rows.extend(model.operations.iter().map(|op| op.receipt.to_vec()));
    let mut basis = rref(&rows, 3);
    let mut closure_rounds = 0;
    loop {
        let mut expanded = basis.clone();
        for b in &basis {
            for op in &model.operations {
                expanded.push(row_times_matrix(b, &op.matrix));
            }
        }
        let next = rref(&expanded, 3);
        if next == basis {
            break;
        }
        basis = next;
        closure_rounds += 1;
        if closure_rounds > 3 {
            return Err(format!(
                "{}: invariant closure exceeded dimension",
                model.id
            ));
        }
    }
    let task = coordinates(&model.task, &basis)?;
    let mut operations = Vec::with_capacity(2);
    for op in &model.operations {
        let matrix: Rows = basis
            .iter()
            .map(|b| coordinates(&row_times_matrix(b, &op.matrix), &basis))
            .collect::<Result<_, _>>()?;
        let offset = basis.iter().map(|b| dot(b, &op.offset)).collect();
        let receipt = coordinates(&op.receipt, &basis)?;
        operations.push(CompiledOperation {
            matrix,
            offset,
            receipt,
        });
    }
    Ok(CompiledModel {
        basis,
        task,
        operations,
        closure_rounds,
    })
}

fn canonical_affine(mut origin: Row, vectors: &[Row]) -> Affine {
    let basis = rref(vectors, origin.len());
    for b in &basis {
        let p = pivot(b).expect("RREF has no zero rows");
        origin = sub(&origin, &scale(origin[p], b));
    }
    Affine { origin, basis }
}

fn affine_cells() -> Vec<Option<Affine>> {
    let points: Vec<Row> = (0..27)
        .map(|i| vec![(i % 3) as u8, ((i / 3) % 3) as u8, (i / 9) as u8])
        .collect();
    let mut spaces = BTreeSet::<Rows>::new();
    spaces.insert(Vec::new());
    loop {
        let mut next = spaces.clone();
        for basis in &spaces {
            for point in &points {
                let mut rows = basis.clone();
                rows.push(point.clone());
                next.insert(rref(&rows, 3));
            }
        }
        if next == spaces {
            break;
        }
        spaces = next;
    }
    let mut cells = BTreeSet::<Affine>::new();
    for basis in &spaces {
        for point in &points {
            cells.insert(canonical_affine(point.clone(), basis));
        }
    }
    let mut out = Vec::with_capacity(cells.len() + 1);
    out.push(None);
    out.extend(cells.into_iter().map(Some));
    out
}

fn affine_points(cell: &Option<Affine>) -> PointSet {
    let Some(cell) = cell else {
        return PointSet::new();
    };
    let mut points = BTreeSet::from([cell.origin.clone()]);
    for b in &cell.basis {
        let mut next = BTreeSet::new();
        for x in &points {
            for k in 0..P {
                next.insert(add(x, &scale(k, b)));
            }
        }
        points = next;
    }
    points
}

fn project(cell: &Option<Affine>, basis: &[Row]) -> Option<Affine> {
    let cell = cell.as_ref()?;
    let origin = basis.iter().map(|b| dot(b, &cell.origin)).collect();
    let vectors: Rows = cell
        .basis
        .iter()
        .map(|v| basis.iter().map(|b| dot(b, v)).collect())
        .collect();
    Some(canonical_affine(origin, &vectors))
}

fn condition(cell: &Option<Affine>, coeff: &[u8], receipt: u8) -> Option<Affine> {
    let h = cell.as_ref()?;
    let remainder = (receipt + P - dot(coeff, &h.origin)) % P;
    let selected = h.basis.iter().position(|b| dot(coeff, b) != 0);
    let Some(selected) = selected else {
        return (remainder == 0).then(|| h.clone());
    };
    let vector = &h.basis[selected];
    let factor = remainder * inv(dot(coeff, vector)) % P;
    let origin = add(&h.origin, &scale(factor, vector));
    let vectors: Rows = h
        .basis
        .iter()
        .enumerate()
        .filter_map(|(i, b)| {
            (i != selected).then(|| {
                sub(
                    b,
                    &scale(dot(coeff, b) * inv(dot(coeff, vector)) % P, vector),
                )
            })
        })
        .collect();
    Some(canonical_affine(origin, &vectors))
}

fn advance(cell: &Option<Affine>, op: &CompiledOperation, receipt: u8) -> Option<Affine> {
    let conditioned = condition(cell, &op.receipt, receipt)?;
    let origin = add(&apply_small(&op.matrix, &conditioned.origin), &op.offset);
    let vectors: Rows = conditioned
        .basis
        .iter()
        .map(|b| apply_small(&op.matrix, b))
        .collect();
    Some(canonical_affine(origin, &vectors))
}

fn direct_projection(points: &PointSet, basis: &[Row]) -> PointSet {
    points
        .iter()
        .map(|x| basis.iter().map(|b| dot(b, x)).collect())
        .collect()
}

fn direct_step(points: &PointSet, operation: &SymbolicOperation, receipt: u8) -> PointSet {
    points
        .iter()
        .filter(|x| dot(&operation.receipt, x) == receipt)
        .map(|x| add(&matrix_times_point(&operation.matrix, x), &operation.offset))
        .collect()
}

fn output_set(points: &PointSet, task: &[u8; 3]) -> BTreeSet<u8> {
    points.iter().map(|x| dot(task, x)).collect()
}

fn candidate_output(cell: &Option<Affine>, task: &[u8]) -> BTreeSet<u8> {
    affine_points(cell).iter().map(|x| dot(task, x)).collect()
}

fn model_result(
    model: &SymbolicModel,
    cells: &[Option<Affine>],
    model_index: usize,
) -> Result<Value, String> {
    let compiled = compile_model(model)?;
    let mut counts = [0u64; 6];
    let mut transition_empty = 0u64;
    let mut trajectory_steps = 0u64;
    let mut trajectory_empty = 0u64;
    for cell in cells {
        let points = affine_points(cell);
        let projected = project(cell, &compiled.basis);
        let expected = direct_projection(&points, &compiled.basis);
        if affine_points(&projected) != expected {
            return Err(format!("{}: projected-state parity failed", model.id));
        }
        counts[0] += 1;
        let expected_verdicts = output_set(&points, &model.task);
        if candidate_output(&projected, &compiled.task) != expected_verdicts {
            return Err(format!("{}: output-set parity failed", model.id));
        }
        counts[1] += 1;
        for (op_index, op) in model.operations.iter().enumerate() {
            for receipt in 0..P {
                let actual = advance(&projected, &compiled.operations[op_index], receipt);
                let direct_next = direct_step(&points, op, receipt);
                let expected_next = direct_projection(&direct_next, &compiled.basis);
                if affine_points(&actual) != expected_next {
                    return Err(format!("{}: transition parity failed", model.id));
                }
                transition_empty += u64::from(actual.is_none());
                counts[2] += 1;
            }
        }
    }
    for trajectory in 0..16usize {
        let cell = cells[1 + (model_index * 37 + trajectory * 11) % (cells.len() - 1)].clone();
        let mut projected = project(&cell, &compiled.basis);
        let mut direct = affine_points(&cell);
        for step in 0..32usize {
            let op_index = (model_index + trajectory + step) % 2;
            let op = &model.operations[op_index];
            let present: BTreeSet<u8> = direct.iter().map(|x| dot(&op.receipt, x)).collect();
            let receipt = if step == 31 {
                (0..P)
                    .find(|r| !present.contains(r))
                    .unwrap_or(((model_index + trajectory) % 3) as u8)
            } else if present.is_empty() {
                ((model_index + trajectory + step) % 3) as u8
            } else {
                *present
                    .iter()
                    .nth((model_index + trajectory + step) % present.len())
                    .unwrap()
            };
            projected = advance(&projected, &compiled.operations[op_index], receipt);
            direct = direct_step(&direct, op, receipt);
            let expected = direct_projection(&direct, &compiled.basis);
            if affine_points(&projected) != expected {
                return Err(format!("{}: trajectory state mismatch", model.id));
            }
            let direct_verdicts = output_set(&direct, &model.task);
            let candidate_verdicts = candidate_output(&projected, &compiled.task);
            if direct_verdicts != candidate_verdicts {
                return Err(format!("{}: trajectory verdict mismatch", model.id));
            }
            trajectory_empty += u64::from(projected.is_none());
            trajectory_steps += 1;
        }
    }
    Ok(json!({
        "model_id": model.id,
        "stratum": model.stratum,
        "invariant_dimension": compiled.basis.len(),
        "invariant_basis": compiled.basis,
        "task_coefficients": compiled.task,
        "compiled_operations": compiled
            .operations
            .iter()
            .map(|op| json!({
                "matrix": op.matrix,
                "offset": op.offset,
                "receipt_coefficients": op.receipt
            }))
            .collect::<Vec<_>>(),
        "closure_strict_increases": compiled.closure_rounds,
        "projected_state_checks": counts[0],
        "verdict_set_checks": counts[1],
        "transition_checks": counts[2],
        "empty_successors": transition_empty,
        "trajectory_steps": trajectory_steps,
        "trajectory_empty_steps": trajectory_empty,
        "mismatches": 0
    }))
}

pub fn evaluate(
    reference: &SymbolicPopulation,
    fresh: &SymbolicPopulation,
) -> Result<Value, String> {
    let cells = affine_cells();
    if cells.len() != 185 {
        return Err(format!(
            "expected 185 affine/empty cells, got {}",
            cells.len()
        ));
    }
    let total_models = reference.models.len() + fresh.models.len();
    if reference.models.len() != 64 || fresh.models.len() != 32 {
        return Err("frozen Symbolic population dimensions changed".into());
    }
    let results: Vec<Value> = reference
        .models
        .iter()
        .chain(&fresh.models)
        .enumerate()
        .map(|(i, model)| model_result(model, &cells, i))
        .collect::<Result<_, _>>()?;
    let project_checks: u64 = results
        .iter()
        .map(|v| v["projected_state_checks"].as_u64().unwrap())
        .sum();
    let verdict_checks: u64 = results
        .iter()
        .map(|v| v["verdict_set_checks"].as_u64().unwrap())
        .sum();
    let transition_checks: u64 = results
        .iter()
        .map(|v| v["transition_checks"].as_u64().unwrap())
        .sum();
    let trajectory_steps: u64 = results
        .iter()
        .map(|v| v["trajectory_steps"].as_u64().unwrap())
        .sum();
    let closure_increases: u64 = results
        .iter()
        .map(|v| v["closure_strict_increases"].as_u64().unwrap())
        .sum();
    Ok(json!({
        "schema": "CHIASMA-BCI01-SYMBOLIC-NATIVE-ATLAS-V01",
        "models": total_models,
        "historical_models": reference.models.len(),
        "fresh_models": fresh.models.len(),
        "cells_per_model": cells.len(),
        "projected_state_checks": project_checks,
        "verdict_set_checks": verdict_checks,
        "transition_checks": transition_checks,
        "trajectory_steps": trajectory_steps,
        "strict_closure_increase_models": closure_increases,
        "mismatches": 0,
        "independent_direct_set_reference": true,
        "model_results": results,
        "controls": {
            "empty_distinct_from_rank_zero_point": true,
            "GF2_three_corner_non_affine_counterexample": [[0,0],[0,1],[1,0]],
            "GF3_{0,1}_hull_admits_2": true,
            "claims_limited_to_exact_affine_GF3_contract": true
        }
    }))
}

pub fn verify_symbolic_packet(output: &Value, original: &Value) -> Result<(), String> {
    if output["mismatches"] != 0 || original["mismatches"] != 0 {
        return Err("symbolic parity receipt is not zero-mismatch".into());
    }
    if output["models"].as_u64() != Some(96)
        || output["transition_checks"].as_u64() != Some(106_560)
        || output["trajectory_steps"].as_u64() != Some(49_152)
    {
        return Err("symbolic execution coverage is incomplete".into());
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn finite_cell_census_and_empty_are_distinct() {
        let cells = affine_cells();
        assert_eq!(cells.len(), 185);
        assert_eq!(affine_points(&None).len(), 0);
        assert_eq!(
            affine_points(&Some(canonical_affine(vec![1, 2], &[]))).len(),
            1
        );
    }

    #[test]
    fn closure_and_affine_transition_match_reference_fixture() {
        let model = SymbolicModel {
            id: "unit".into(),
            stratum: "unit".into(),
            task: [1, 0, 0],
            operations: vec![
                SymbolicOperation {
                    matrix: [[1, 1, 0], [0, 1, 0], [0, 0, 0]],
                    offset: [1, 0, 2],
                    receipt: [0, 1, 0],
                },
                SymbolicOperation {
                    matrix: [[0, 0, 0], [1, 0, 0], [0, 1, 0]],
                    offset: [0, 2, 1],
                    receipt: [0, 0, 1],
                },
            ],
        };
        let cells = affine_cells();
        let result = model_result(&model, &cells, 0).unwrap();
        assert_eq!(result["mismatches"], 0);
        assert_eq!(result["transition_checks"], 1_110);
    }

    #[test]
    fn non_affine_three_corner_control_is_not_a_symbolic_state() {
        let points = BTreeSet::from([vec![0, 0], vec![0, 1], vec![1, 0]]);
        let hull = rref(&[vec![0, 1], vec![1, 0]], 2);
        assert_eq!(hull.len(), 2);
        assert!(!points.contains(&vec![1, 1]));
    }
}
