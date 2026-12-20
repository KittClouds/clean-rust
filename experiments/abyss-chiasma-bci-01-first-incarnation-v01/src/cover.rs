use hashbrown::HashMap;
use serde::Serialize;
use std::collections::VecDeque;

use crate::explicit::{Candidate, LABEL_COUNT, pair_index};
use crate::model::Model;

#[derive(Clone, Debug, Serialize)]
pub struct CoverSummary {
    pub world_pairs: usize,
    pub incompatible_world_pairs: usize,
    pub compatible_cells: usize,
    pub maximal_regions: Vec<u16>,
    pub compatible_cells_covered: usize,
    pub maximal_region_successors_checked: usize,
    pub successor_closure_holds: bool,
    pub coverage_holds: bool,
}

#[derive(Clone, Debug, Serialize)]
pub struct HullSummary {
    pub extensive_checks: usize,
    pub idempotence_checks: usize,
    pub monotonicity_checks: usize,
    pub forward_completeness_checks: usize,
    pub all_laws_hold: bool,
}

#[derive(Clone, Debug, Serialize)]
pub struct DistinguishingObstruction {
    pub left_cell: u16,
    pub right_cell: u16,
    pub left_state: u16,
    pub right_state: u16,
    pub labels: Vec<u8>,
}

#[derive(Clone, Debug, Serialize)]
pub struct SeamSummary {
    pub factor_dimension: usize,
    pub initialization_population: &'static str,
    pub acquisition_obstruction_count: usize,
    pub menus: Vec<MenuSummary>,
}

#[derive(Clone, Debug, Serialize)]
pub struct MenuSummary {
    pub menu_mask: u8,
    pub factors: Vec<usize>,
    pub reconstruction_language_sufficient: bool,
    pub view_language_sufficient: bool,
    pub view_signature_classes: usize,
    pub exact_reconstruction_cells: usize,
    pub forbidden_world_checks: usize,
    pub forbidden_worlds_excluded: usize,
    pub candidate_exclusion_complete: bool,
    pub first_unexcluded_world: Option<u8>,
    pub first_seam_obstruction: Option<DistinguishingObstruction>,
    pub first_view_obstruction: Option<DistinguishingObstruction>,
}

fn pair_index_reference(a: usize, b: usize, n: usize) -> usize {
    let (a, b) = if a < b { (a, b) } else { (b, a) };
    a * (2 * n - a - 1) / 2 + (b - a - 1)
}

fn reference_post(model: &Model, cell: u16, operation: usize, receipt: u8) -> u16 {
    let op = model.operation_by_index(operation);
    let mut successors = 0u16;
    for world in 0..model.world_count {
        let included = (cell & (1u16 << world)) != 0;
        let observed = op.receipt[world] == receipt;
        if included && observed {
            successors |= 1u16 << op.next[world];
        }
    }
    successors
}

fn compatibility_distances(model: &Model) -> Vec<u16> {
    let n = model.world_count;
    let count = n * n.saturating_sub(1) / 2;
    let mut reverse = vec![Vec::<(usize, u8)>::new(); count];
    let mut distance = vec![u16::MAX; count];
    let mut queue = VecDeque::new();

    for a in 0..n {
        for b in (a + 1)..n {
            let pair = pair_index_reference(a, b, n);
            if model.verdict[a] != model.verdict[b] {
                distance[pair] = 0;
                queue.push_back(pair);
            }
            for operation in 0..2 {
                let op = model.operation_by_index(operation);
                for receipt in 0..2 {
                    if op.receipt[a] != receipt || op.receipt[b] != receipt {
                        continue;
                    }
                    let x = usize::from(op.next[a]);
                    let y = usize::from(op.next[b]);
                    if x != y {
                        let successor = pair_index_reference(x, y, n);
                        reverse[successor]
                            .push((pair, (operation * 2 + usize::from(receipt)) as u8));
                    }
                }
            }
        }
    }

    while let Some(successor) = queue.pop_front() {
        let next_distance = distance[successor].saturating_add(1);
        for &(predecessor, _) in &reverse[successor] {
            if distance[predecessor] == u16::MAX {
                distance[predecessor] = next_distance;
                queue.push_back(predecessor);
            }
        }
    }
    distance
}

fn cell_is_compatible(cell: u16, distances: &[u16], worlds: usize) -> bool {
    for a in 0..worlds {
        if cell & (1u16 << a) == 0 {
            continue;
        }
        for b in (a + 1)..worlds {
            if cell & (1u16 << b) != 0 && distances[pair_index_reference(a, b, worlds)] != u16::MAX
            {
                return false;
            }
        }
    }
    true
}

pub fn compatible_cover(model: &Model) -> Result<CoverSummary, String> {
    model.validate()?;
    let distances = compatibility_distances(model);
    let cells = model.cell_count();
    let mut compatible = vec![false; cells];
    for (cell, slot) in compatible.iter_mut().enumerate() {
        *slot = cell_is_compatible(cell as u16, &distances, model.world_count);
    }

    let mut regions = Vec::new();
    for cell in 0..cells {
        if !compatible[cell] {
            continue;
        }
        let mut maximal = true;
        for world in 0..model.world_count {
            let bit = 1u16 << world;
            if (cell as u16) & bit == 0 && compatible[cell | usize::from(bit)] {
                maximal = false;
                break;
            }
        }
        if maximal {
            regions.push(cell as u16);
        }
    }

    let mut covered = 0usize;
    for cell in 0..cells {
        if compatible[cell] && regions.iter().any(|&region| ((cell as u16) & !region) == 0) {
            covered += 1;
        }
    }

    let mut successor_checks = 0usize;
    let mut successor_closed = true;
    for &region in &regions {
        for operation in 0..2 {
            for receipt in 0..2 {
                let successor = reference_post(model, region, operation, receipt);
                let successor_is_covered =
                    cell_is_compatible(successor, &distances, model.world_count)
                        && regions.iter().any(|&larger| (successor & !larger) == 0);
                successor_checks += 1;
                successor_closed &= successor_is_covered;
            }
        }
    }

    let world_pairs = model.world_count * model.world_count.saturating_sub(1) / 2;
    let incompatible_world_pairs = distances.iter().filter(|&&d| d != u16::MAX).count();
    Ok(CoverSummary {
        world_pairs,
        incompatible_world_pairs,
        compatible_cells: compatible.iter().filter(|&&x| x).count(),
        maximal_regions: regions,
        compatible_cells_covered: covered,
        maximal_region_successors_checked: successor_checks,
        successor_closure_holds: successor_closed,
        coverage_holds: covered == compatible.iter().filter(|&&x| x).count(),
    })
}

fn hull(candidate: &Candidate, cell: u16) -> u16 {
    let state = candidate.cell_to_state[usize::from(cell)];
    candidate
        .cell_to_state
        .iter()
        .enumerate()
        .fold(
            0u16,
            |acc, (other, &q)| {
                if q == state { acc | other as u16 } else { acc }
            },
        )
}

pub fn check_hull_laws(model: &Model, candidate: &Candidate) -> HullSummary {
    let cells = model.cell_count();
    let mut extensive = true;
    let mut idempotent = true;
    let mut monotone = true;
    let mut forward_complete = true;
    let mut monotonicity_checks = 0usize;

    for cell in 0..cells {
        let h = hull(candidate, cell as u16);
        extensive &= (cell as u16 & !h) == 0;
        idempotent &= hull(candidate, h) == h;
        for larger in 0..cells {
            if (cell & !larger) == 0 {
                monotonicity_checks += 1;
                monotone &= (h & !hull(candidate, larger as u16)) == 0;
            }
        }
        for operation in 0..2 {
            for receipt in 0..2 {
                let left = hull(candidate, reference_post(model, h, operation, receipt));
                let right = hull(
                    candidate,
                    reference_post(model, cell as u16, operation, receipt),
                );
                forward_complete &= left == right;
            }
        }
    }
    let forward_checks = cells * 4;
    HullSummary {
        extensive_checks: cells,
        idempotence_checks: cells,
        monotonicity_checks,
        forward_completeness_checks: forward_checks,
        all_laws_hold: extensive && idempotent && monotone && forward_complete,
    }
}

fn factor_signature(model: &Model, cell: u16, menu: u8, dimensions: usize) -> Vec<u8> {
    let mut signature = Vec::with_capacity(dimensions);
    for axis in 0..dimensions {
        if menu & (1u8 << axis) == 0 {
            continue;
        }
        let mut values = 0u8;
        for world in 0..model.world_count {
            if cell & (1u16 << world) != 0 {
                let value = (world >> axis) & 1;
                values |= 1u8 << value;
            }
        }
        signature.push(values);
    }
    signature
}

fn factor_excludes_world(signature: &[u8], menu: u8, dimensions: usize, world: usize) -> bool {
    let mut position = 0usize;
    for axis in 0..dimensions {
        if menu & (1u8 << axis) == 0 {
            continue;
        }
        let value = (world >> axis) & 1;
        if signature[position] & (1u8 << value) == 0 {
            return true;
        }
        position += 1;
    }
    false
}
fn reconstruct_from_factors(model: &Model, signature: &[u8], menu: u8, dimensions: usize) -> u16 {
    let mut result = 0u16;
    'world: for world in 0..model.world_count {
        let mut position = 0usize;
        for axis in 0..dimensions {
            if menu & (1u8 << axis) == 0 {
                continue;
            }
            let value = (world >> axis) & 1;
            if signature[position] & (1u8 << value) == 0 {
                continue 'world;
            }
            position += 1;
        }
        result |= 1u16 << world;
    }
    result
}

fn witness_labels(candidate: &Candidate, mut a: u16, mut b: u16) -> Result<Vec<u8>, String> {
    if a == b {
        return Err("cannot distinguish one quotient state from itself".into());
    }
    let mut labels = Vec::new();
    let limit = candidate.witnesses.len().saturating_add(1);
    for _ in 0..limit {
        if a > b {
            std::mem::swap(&mut a, &mut b);
        }
        let pair = pair_index(a, b, candidate.readouts.len());
        let witness = candidate.witnesses[pair];
        if witness.distance == 0 {
            return Ok(labels);
        }
        let label = witness.first_label;
        if usize::from(label) >= LABEL_COUNT {
            return Err("witness label outside alphabet".into());
        }
        labels.push(label);
        a = candidate.transitions[usize::from(a)][usize::from(label)];
        b = candidate.transitions[usize::from(b)][usize::from(label)];
    }
    Err("distinguishing witness did not terminate".into())
}

fn obstruction(
    candidate: &Candidate,
    left_cell: u16,
    right_cell: u16,
) -> Result<DistinguishingObstruction, String> {
    let left_state = candidate.cell_to_state[usize::from(left_cell)];
    let right_state = candidate.cell_to_state[usize::from(right_cell)];
    Ok(DistinguishingObstruction {
        left_cell,
        right_cell,
        left_state,
        right_state,
        labels: witness_labels(candidate, left_state, right_state)?,
    })
}

pub fn seam_atlas(model: &Model, candidate: &Candidate) -> Result<SeamSummary, String> {
    model.validate()?;
    let dimensions = (usize::BITS - (model.world_count.saturating_sub(1)).leading_zeros()) as usize;
    let menu_count = 1usize << dimensions;
    let mut menus = Vec::with_capacity(menu_count);

    for menu in 0..menu_count {
        let mut reconstruction_exact = 0usize;
        let mut reconstruction_ok = true;
        let mut first_seam = None;
        let mut views: HashMap<Vec<u8>, (u16, u16)> = HashMap::new();
        let mut view_ok = true;
        let mut first_view = None;
        let mut forbidden_world_checks = 0usize;
        let mut forbidden_worlds_excluded = 0usize;
        let mut first_unexcluded_world = None;
        for cell in 0..model.cell_count() {
            let cell = cell as u16;
            let signature = factor_signature(model, cell, menu as u8, dimensions);
            let exact_hull = hull(candidate, cell);
            for world in 0..model.world_count {
                let bit = 1u16 << world;
                if cell & bit == 0 && exact_hull & bit == 0 {
                    forbidden_world_checks += 1;
                    if factor_excludes_world(&signature, menu as u8, dimensions, world) {
                        forbidden_worlds_excluded += 1;
                    } else if first_unexcluded_world.is_none() {
                        first_unexcluded_world = Some(world as u8);
                    }
                }
            }
            let reconstructed = reconstruct_from_factors(model, &signature, menu as u8, dimensions);
            if reconstructed == cell {
                reconstruction_exact += 1;
            }
            if candidate.cell_to_state[usize::from(reconstructed)]
                != candidate.cell_to_state[usize::from(cell)]
            {
                reconstruction_ok = false;
                if first_seam.is_none() {
                    first_seam = Some(obstruction(candidate, cell, reconstructed)?);
                }
            }
            let state = candidate.cell_to_state[usize::from(cell)];
            if let Some(&(prior_cell, prior_state)) = views.get(&signature) {
                if prior_state != state {
                    view_ok = false;
                    if first_view.is_none() {
                        first_view = Some(obstruction(candidate, prior_cell, cell)?);
                    }
                }
            } else {
                views.insert(signature, (cell, state));
            }
        }
        let factors = (0..dimensions)
            .filter(|&axis| menu & (1usize << axis) != 0)
            .collect();
        let candidate_exclusion_complete = forbidden_world_checks == forbidden_worlds_excluded;
        if candidate_exclusion_complete != reconstruction_ok {
            return Err("factor exclusion and reconstruction tests disagree".into());
        }
        menus.push(MenuSummary {
            menu_mask: menu as u8,
            factors,
            reconstruction_language_sufficient: reconstruction_ok,
            view_language_sufficient: view_ok,
            view_signature_classes: views.len(),
            exact_reconstruction_cells: reconstruction_exact,
            forbidden_world_checks,
            forbidden_worlds_excluded,
            candidate_exclusion_complete,
            first_unexcluded_world,
            first_seam_obstruction: first_seam,
            first_view_obstruction: first_view,
        });
    }
    let acquisition_obstruction_count = menus
        .iter()
        .filter(|menu| !menu.view_language_sufficient)
        .count();
    Ok(SeamSummary {
        factor_dimension: dimensions,
        initialization_population: "full_powerset",
        acquisition_obstruction_count,
        menus,
    })
}
