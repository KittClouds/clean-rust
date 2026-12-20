use serde::Serialize;

use crate::explicit::{Candidate, NO_LABEL, NO_PAIR};
use crate::model::Model;
use crate::runtime::CompiledBody;

#[derive(Clone, Debug, Serialize)]
pub struct CheckReceipt {
    pub cells_checked: usize,
    pub transitions_checked: usize,
    pub witness_pairs_checked: usize,
    pub quotient_states: usize,
}

fn reference_readout(model: &Model, cell: u16) -> u8 {
    let mut outputs = 0u8;
    for world in 0..model.world_count {
        if cell & (1u16 << world) != 0 {
            outputs |= 1u8 << model.verdict[world];
        }
    }
    outputs
}

fn reference_successor(
    model: &Model,
    cell: u16,
    operation: usize,
    receipt: u8,
) -> Result<u16, String> {
    let name = match operation {
        0 => "a",
        1 => "b",
        _ => return Err("reference operation outside alphabet".into()),
    };
    let op = model
        .operations
        .get(name)
        .ok_or_else(|| format!("reference operation {name} missing"))?;
    let mut successor_worlds = Vec::new();
    for world in 0..model.world_count {
        let present = cell & (1u16 << world) != 0;
        let receipt_matches = op.receipt[world] == receipt;
        if present && receipt_matches {
            successor_worlds.push(usize::from(op.next[world]));
        }
    }
    successor_worlds.sort_unstable();
    successor_worlds.dedup();
    let mut result = 0u16;
    for world in successor_worlds {
        result |= 1u16 << world;
    }
    Ok(result)
}

fn pair_index_reference(a: usize, b: usize, count: usize) -> usize {
    let (a, b) = if a < b { (a, b) } else { (b, a) };
    a * (2 * count - a - 1) / 2 + (b - a - 1)
}

#[derive(Clone, Debug, Serialize)]
pub struct RuntimeCheckReceipt {
    pub initial_cells_checked: usize,
    pub transitions_checked: usize,
}

pub fn verify_compiled_runtime(
    model: &Model,
    body: &CompiledBody,
    expected_contract_digest: [u8; 32],
) -> Result<RuntimeCheckReceipt, String> {
    model.validate()?;
    if body.world_count() != model.world_count {
        return Err("compiled body/model world counts differ".into());
    }
    if body.contract_digest() != expected_contract_digest {
        return Err("compiled body contract binding differs from verified model".into());
    }
    let mut transitions_checked = 0usize;
    for cell in 0..model.cell_count() {
        let state = body.initialize(cell as u16)?;
        if body.readout(state)? != reference_readout(model, cell as u16) {
            return Err(format!(
                "binary runtime readout mismatch at initial cell {cell}"
            ));
        }
        for operation in 0..2 {
            for receipt in 0..2 {
                let exact_next = reference_successor(model, cell as u16, operation, receipt)?;
                let expected_state = body.initialize(exact_next)?;
                let actual_state = body.advance(state, operation, receipt)?;
                if actual_state != expected_state {
                    return Err(format!(
                        "binary runtime transition mismatch at cell {cell}, operation {operation}, receipt {receipt}"
                    ));
                }
                if body.readout(actual_state)? != reference_readout(model, exact_next) {
                    return Err(format!(
                        "binary runtime successor readout mismatch at cell {cell}, operation {operation}, receipt {receipt}"
                    ));
                }
                transitions_checked += 1;
            }
        }
    }
    Ok(RuntimeCheckReceipt {
        initial_cells_checked: model.cell_count(),
        transitions_checked,
    })
}
pub fn verify(model: &Model, candidate: &Candidate) -> Result<CheckReceipt, String> {
    model.validate()?;
    let cells = model.cell_count();
    let state_count = candidate.representatives.len();
    if state_count == 0
        || candidate.cell_to_state.len() != cells
        || candidate.readouts.len() != state_count
        || candidate.transitions.len() != state_count
    {
        return Err("certificate vector dimensions do not match model".into());
    }

    let mut seen = vec![false; state_count];
    for &state in &candidate.cell_to_state {
        let slot = seen
            .get_mut(usize::from(state))
            .ok_or("cell maps outside quotient state domain")?;
        *slot = true;
    }
    if seen.iter().any(|&present| !present) {
        return Err("quotient state id has no cells".into());
    }

    for (state, &representative) in candidate.representatives.iter().enumerate() {
        let cell = usize::from(representative);
        if cell >= cells || usize::from(candidate.cell_to_state[cell]) != state {
            return Err("representative does not map back to its state".into());
        }
    }

    let mut transition_checks = 0usize;
    for cell in 0..cells {
        let state = usize::from(candidate.cell_to_state[cell]);
        let exact_out = reference_readout(model, cell as u16);
        if candidate.readouts[state] != exact_out {
            return Err(format!(
                "readout mismatch at independently enumerated cell {cell}"
            ));
        }
        for operation in 0..2 {
            for receipt in 0..2 {
                let label = operation * 2 + usize::from(receipt);
                let exact_cell = reference_successor(model, cell as u16, operation, receipt)?;
                let expected_state = candidate.cell_to_state[usize::from(exact_cell)];
                let claimed_state = *candidate.transitions[state]
                    .get(label)
                    .ok_or("transition row too short")?;
                if usize::from(claimed_state) >= state_count {
                    return Err("transition target outside quotient".into());
                }
                if claimed_state != expected_state {
                    return Err(format!(
                        "transition mismatch at direct-set cell {cell}, operation {operation}, receipt {receipt}"
                    ));
                }
                transition_checks += 1;
            }
        }
    }

    let expected_pairs = state_count * state_count.saturating_sub(1) / 2;
    if candidate.witnesses.len() != expected_pairs {
        return Err("distinguishing witness table has wrong length".into());
    }
    for a in 0..state_count {
        for b in (a + 1)..state_count {
            let pair = pair_index_reference(a, b, state_count);
            let witness = candidate.witnesses[pair];
            if witness.distance == 0 {
                if candidate.readouts[a] == candidate.readouts[b]
                    || witness.first_label != NO_LABEL
                    || witness.next_pair != NO_PAIR
                {
                    return Err(format!(
                        "invalid immediate distinguishing witness for quotient states {a},{b}"
                    ));
                }
            } else {
                let label = usize::from(witness.first_label);
                if label >= 4 {
                    return Err(format!("invalid witness label for quotient states {a},{b}"));
                }
                let x = candidate.transitions[a][label];
                let y = candidate.transitions[b][label];
                if x == y {
                    return Err(format!(
                        "witness transition aliases quotient states {a},{b}"
                    ));
                }
                let target_pair = pair_index_reference(usize::from(x), usize::from(y), state_count);
                if usize::try_from(witness.next_pair).ok() != Some(target_pair) {
                    return Err(format!(
                        "witness successor pair mismatch for quotient states {a},{b}"
                    ));
                }
                if candidate.witnesses[target_pair].distance.checked_add(1)
                    != Some(witness.distance)
                {
                    return Err(format!(
                        "witness distance fails to decrease for quotient states {a},{b}"
                    ));
                }
            }
        }
    }

    Ok(CheckReceipt {
        cells_checked: cells,
        transitions_checked: transition_checks,
        witness_pairs_checked: expected_pairs,
        quotient_states: state_count,
    })
}
