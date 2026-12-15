use hashbrown::HashMap;
use smallvec::SmallVec;

use crate::model::Model;

pub const LABEL_COUNT: usize = 4;
pub const NO_LABEL: u8 = u8::MAX;
pub const NO_PAIR: u32 = u32::MAX;

#[derive(Clone, Debug)]
pub struct Candidate {
    pub cell_to_state: Vec<u16>,
    pub representatives: Vec<u16>,
    pub readouts: Vec<u8>,
    pub transitions: Vec<[u16; LABEL_COUNT]>,
    pub witnesses: Vec<WitnessRecord>,
    pub refinement_rounds: u16,
}

#[derive(Clone, Copy, Debug)]
pub struct WitnessRecord {
    pub distance: u16,
    pub first_label: u8,
    pub next_pair: u32,
}

#[derive(Clone, Debug, Hash, PartialEq, Eq)]
struct Signature {
    output: u8,
    next: SmallVec<[u16; LABEL_COUNT]>,
}

pub fn label_index(operation: usize, receipt: u8) -> usize {
    operation * 2 + usize::from(receipt)
}

pub fn pair_index(mut a: u16, mut b: u16, states: usize) -> usize {
    if a > b {
        std::mem::swap(&mut a, &mut b);
    }
    let a = usize::from(a);
    let b = usize::from(b);
    debug_assert!(a < b && b < states);
    a * (2 * states - a - 1) / 2 + (b - a - 1)
}

fn intern_signatures(signatures: impl Iterator<Item = Signature>, capacity: usize) -> Vec<u16> {
    let mut intern = HashMap::<Signature, u16>::with_capacity(capacity);
    let mut next_id = 0u16;
    signatures
        .map(|signature| {
            if let Some(&id) = intern.get(&signature) {
                return id;
            }
            let id = next_id;
            next_id = next_id.checked_add(1).expect("at most 256 explicit states");
            intern.insert(signature, id);
            id
        })
        .collect()
}

fn signatures_for_cells<'a>(
    model: &'a Model,
    classes: &'a [u16],
) -> impl Iterator<Item = Signature> + 'a {
    (0..model.cell_count()).map(|cell| {
        let mut next = SmallVec::<[u16; LABEL_COUNT]>::new();
        for op in 0..2 {
            for receipt in 0..2 {
                let successor = model.step(cell as u16, op, receipt);
                next.push(classes[usize::from(successor)]);
            }
        }
        Signature {
            output: model.output_mask(cell as u16),
            next,
        }
    })
}

fn build_witnesses(readouts: &[u8], transitions: &[[u16; LABEL_COUNT]]) -> Vec<WitnessRecord> {
    use std::collections::VecDeque;
    let states = readouts.len();
    let pair_count = states * states.saturating_sub(1) / 2;
    let mut reverse = vec![SmallVec::<[(u32, u8); LABEL_COUNT]>::new(); pair_count];
    let mut records = vec![
        WitnessRecord {
            distance: u16::MAX,
            first_label: NO_LABEL,
            next_pair: NO_PAIR
        };
        pair_count
    ];
    let mut queue = VecDeque::<usize>::new();

    for a in 0..states {
        for b in (a + 1)..states {
            let p = pair_index(a as u16, b as u16, states);
            if readouts[a] != readouts[b] {
                records[p].distance = 0;
                queue.push_back(p);
            }
            for label in 0..LABEL_COUNT {
                let x = transitions[a][label];
                let y = transitions[b][label];
                if x != y {
                    let successor_pair = pair_index(x, y, states);
                    reverse[successor_pair].push((p as u32, label as u8));
                }
            }
        }
    }

    while let Some(successor_pair) = queue.pop_front() {
        let distance = records[successor_pair].distance;
        for &(predecessor, label) in &reverse[successor_pair] {
            let p = predecessor as usize;
            if records[p].distance == u16::MAX {
                records[p] = WitnessRecord {
                    distance: distance + 1,
                    first_label: label,
                    next_pair: successor_pair as u32,
                };
                queue.push_back(p);
            }
        }
    }
    records
}

pub fn compile(model: &Model) -> Result<Candidate, String> {
    model.validate()?;
    let cells = model.cell_count();
    let mut classes = intern_signatures(
        (0..cells).map(|cell| Signature {
            output: model.output_mask(cell as u16),
            next: SmallVec::new(),
        }),
        cells,
    );
    let mut rounds = 0u16;
    loop {
        let refined = intern_signatures(signatures_for_cells(model, &classes), cells);
        rounds = rounds
            .checked_add(1)
            .ok_or_else(|| "refinement round overflow".to_string())?;
        if refined == classes {
            break;
        }
        classes = refined;
        if usize::from(rounds) > cells {
            return Err("partition refinement failed to stabilize".into());
        }
    }

    let state_count = usize::from(classes.iter().copied().max().unwrap_or(0)) + 1;
    let mut representatives = vec![u16::MAX; state_count];
    for (cell, &state) in classes.iter().enumerate() {
        if representatives[usize::from(state)] == u16::MAX {
            representatives[usize::from(state)] = cell as u16;
        }
    }
    if representatives.iter().any(|&x| x == u16::MAX) {
        return Err("compiled quotient has an empty state id".into());
    }
    let readouts: Vec<u8> = representatives
        .iter()
        .map(|&cell| model.output_mask(cell))
        .collect();
    let transitions: Vec<[u16; LABEL_COUNT]> = representatives
        .iter()
        .map(|&cell| {
            let mut row = [0u16; LABEL_COUNT];
            for op in 0..2 {
                for receipt in 0..2 {
                    let label = label_index(op, receipt);
                    row[label] = classes[usize::from(model.step(cell, op, receipt))];
                }
            }
            row
        })
        .collect();
    let witnesses = build_witnesses(&readouts, &transitions);
    if witnesses.iter().any(|w| w.distance == u16::MAX) {
        return Err("distinct quotient states lack distinguishing continuations".into());
    }
    Ok(Candidate {
        cell_to_state: classes,
        representatives,
        readouts,
        transitions,
        witnesses,
        refinement_rounds: rounds,
    })
}

impl Candidate {
    pub fn state_for_cell(&self, cell: u16) -> Result<u16, String> {
        self.cell_to_state
            .get(usize::from(cell))
            .copied()
            .ok_or_else(|| "cell outside compiled model".to_string())
    }

    pub fn runtime_step(&self, state: u16, operation: usize, receipt: u8) -> Result<u16, String> {
        if receipt > 1 || operation > 1 {
            return Err("operation or receipt outside compiled contract".into());
        }
        let label = label_index(operation, receipt);
        self.transitions
            .get(usize::from(state))
            .map(|row| row[label])
            .ok_or_else(|| "state outside compiled quotient".into())
    }

    pub fn runtime_readout(&self, state: u16) -> Result<u8, String> {
        self.readouts
            .get(usize::from(state))
            .copied()
            .ok_or_else(|| "state outside compiled quotient".into())
    }
}
