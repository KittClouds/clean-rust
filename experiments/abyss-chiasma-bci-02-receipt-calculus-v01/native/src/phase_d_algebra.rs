use std::collections::BTreeMap;
use std::fs::File;
use std::io::{BufRead, BufReader};
use std::path::Path;

use crate::json_min::{parse_json, JsonVal};

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct BoundaryMorph {
    pub epoch_from: u64,
    pub epoch_to: u64,
    pub unit_id: String,
    pub images: [u8; 16],
    pub masks: [u16; 16],
    pub mask_bits: u8,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum AlgebraError {
    NonadjacentBoundary,
    ForeignUnitOrIdentity,
    UnsupportedAncestralIdentityAfterRebase,
    MissingMinimalTerm,
}

pub fn compose_morphs(first: &BoundaryMorph, second: &BoundaryMorph) -> Result<BoundaryMorph, AlgebraError> {
    if first.epoch_to != second.epoch_from {
        return Err(AlgebraError::NonadjacentBoundary);
    }
    if first.unit_id != second.unit_id {
        return Err(AlgebraError::ForeignUnitOrIdentity);
    }
    let mut images = [0u8; 16];
    let mut masks = [0u16; 16];
    for z in 0..16 {
        let mid = first.images[z] as usize;
        images[z] = second.images[mid];
        masks[z] = first.masks[z] | (second.masks[mid] << first.mask_bits);
    }
    Ok(BoundaryMorph {
        epoch_from: first.epoch_from,
        epoch_to: second.epoch_to,
        unit_id: first.unit_id.clone(),
        images,
        masks,
        mask_bits: first.mask_bits + second.mask_bits,
    })
}

pub fn minimal_antichain_fibers(images: &[u8; 16], masks: &[u16; 16]) -> [Vec<u16>; 16] {
    let mut out: [Vec<u16>; 16] = Default::default();
    for y in 0..16u8 {
        let mut fiber: Vec<u16> = (0..16)
            .filter(|&z| images[z] == y)
            .map(|z| masks[z])
            .collect();
        fiber.sort_unstable();
        fiber.dedup();
        let mins: Vec<u16> = fiber
            .iter()
            .copied()
            .filter(|&m| !fiber.iter().any(|&n| n != m && (n & m) == n))
            .collect();
        out[y as usize] = mins;
    }
    out
}

pub fn eval_antichains(minimal: &[Vec<u16>; 16], context: u16) -> u16 {
    let mut feas = 0u16;
    for y in 0..16 {
        if minimal[y].iter().any(|&b| (b & context) == 0) {
            feas |= 1u16 << y;
        }
    }
    feas
}

pub fn oracle_raw_eval(images: &[u8; 16], masks: &[u16; 16], context: u16) -> u16 {
    let mut feas = 0u16;
    for z in 0..16 {
        if (masks[z] & context) == 0 {
            feas |= 1u16 << images[z];
        }
    }
    feas
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct RebasedState {
    pub minimal: [Vec<u16>; 16],
    pub unit_id: String,
    pub epoch: u64,
}

impl RebasedState {
    pub fn query_ancestral_identity(&self, _z: usize) -> Result<u8, AlgebraError> {
        Err(AlgebraError::UnsupportedAncestralIdentityAfterRebase)
    }
}

#[derive(Clone, Debug)]
pub struct PhaseDReport {
    pub cases_checked: usize,
    pub context_checks: usize,
    pub minimal_term_count: usize,
    pub raw_anchor_records: usize,
    pub strict_reductions: usize,
    pub associativity_checks: usize,
    pub omitted_minimal_controls_rejected: usize,
    pub mismatches: usize,
    pub named_controls_passed: usize,
    pub adverse_controls_rejected: usize,
}

impl PhaseDReport {
    pub fn to_json(&self) -> String {
        let mut m = BTreeMap::new();
        m.insert("schema".into(), JsonVal::Str("CHIASMA-BCI02-PHASE-D-RESULT-V05".into()));
        m.insert("cases_checked".into(), JsonVal::Int(self.cases_checked as i128));
        m.insert("context_checks".into(), JsonVal::Int(self.context_checks as i128));
        m.insert("minimal_term_count".into(), JsonVal::Int(self.minimal_term_count as i128));
        m.insert("raw_anchor_records".into(), JsonVal::Int(self.raw_anchor_records as i128));
        m.insert("strict_reductions".into(), JsonVal::Int(self.strict_reductions as i128));
        m.insert("associativity_checks".into(), JsonVal::Int(self.associativity_checks as i128));
        m.insert(
            "omitted_minimal_controls_rejected".into(),
            JsonVal::Int(self.omitted_minimal_controls_rejected as i128),
        );
        m.insert("mismatches".into(), JsonVal::Int(self.mismatches as i128));
        m.insert("named_controls_passed".into(), JsonVal::Int(self.named_controls_passed as i128));
        m.insert("adverse_controls_rejected".into(), JsonVal::Int(self.adverse_controls_rejected as i128));
        m.insert(
            "gate_passed".into(),
            JsonVal::Bool(self.mismatches == 0 && self.adverse_controls_rejected >= 3 && self.omitted_minimal_controls_rejected > 0),
        );
        JsonVal::Obj(m).to_canonical()
    }
}

pub fn run_phase_d(pop_dir: &Path, named_path: &Path) -> Result<PhaseDReport, String> {
    let inp_f = File::open(pop_dir.join("composition.jsonl")).map_err(|e| e.to_string())?;
    let exp_f = File::open(pop_dir.join("composition-expected.jsonl")).map_err(|e| e.to_string())?;
    let mut il_it = BufReader::new(inp_f).lines();
    let mut el_it = BufReader::new(exp_f).lines();

    let mut rep = PhaseDReport {
        cases_checked: 0,
        context_checks: 0,
        minimal_term_count: 0,
        raw_anchor_records: 0,
        strict_reductions: 0,
        associativity_checks: 0,
        omitted_minimal_controls_rejected: 0,
        mismatches: 0,
        named_controls_passed: 0,
        adverse_controls_rejected: 0,
    };

    let mut prev_morphs: Vec<(BoundaryMorph, BoundaryMorph)> = Vec::new();

    while let (Some(il), Some(el)) = (il_it.next(), el_it.next()) {
        let iv = parse_json(&il.map_err(|e| e.to_string())?)?;
        let ev = parse_json(&el.map_err(|e| e.to_string())?)?;
        let fa = iv.get("f").and_then(|v| v.as_arr()).unwrap();
        let ga = iv.get("g").and_then(|v| v.as_arr()).unwrap();
        let aa = iv.get("a").and_then(|v| v.as_arr()).unwrap();
        let ba = iv.get("b").and_then(|v| v.as_arr()).unwrap();

        let exp_img = ev.get("images").and_then(|v| v.as_arr()).unwrap();
        let exp_msk = ev.get("masks").and_then(|v| v.as_arr()).unwrap();
        let exp_min = ev.get("minimal").and_then(|v| v.as_arr()).unwrap();
        let exp_ctx = ev.get("contexts").and_then(|v| v.as_arr()).unwrap();

        let mut f = [0u8; 16];
        let mut g = [0u8; 16];
        let mut a = [0u16; 16];
        let mut b = [0u16; 16];
        for i in 0..16 {
            f[i] = fa[i].as_u64().unwrap() as u8;
            g[i] = ga[i].as_u64().unwrap() as u8;
            a[i] = aa[i].as_u64().unwrap() as u16;
            b[i] = ba[i].as_u64().unwrap() as u16;
        }

        let m1 = BoundaryMorph {
            epoch_from: 0,
            epoch_to: 1,
            unit_id: "u0".into(),
            images: f,
            masks: a,
            mask_bits: 4,
        };
        let m2 = BoundaryMorph {
            epoch_from: 1,
            epoch_to: 2,
            unit_id: "u0".into(),
            images: g,
            masks: b,
            mask_bits: 4,
        };
        let composed = compose_morphs(&m1, &m2).map_err(|_| "compose failed".to_string())?;
        let mins = minimal_antichain_fibers(&composed.images, &composed.masks);

        for i in 0..16 {
            if composed.images[i] != exp_img[i].as_u64().unwrap() as u8
                || composed.masks[i] != exp_msk[i].as_u64().unwrap() as u16
            {
                rep.mismatches += 1;
            }
            let e_fib = exp_min[i].as_arr().unwrap();
            if mins[i].len() != e_fib.len()
                || mins[i].iter().zip(e_fib.iter()).any(|(&got, ev)| got != ev.as_u64().unwrap() as u16)
            {
                rep.mismatches += 1;
            }
            rep.minimal_term_count += mins[i].len();
        }
        rep.raw_anchor_records += 16;
        let case_min_count: usize = mins.iter().map(|v| v.len()).sum();
        if case_min_count < 16 {
            rep.strict_reductions += 1;
        }

        for c in 0..=255u16 {
            let e_c = exp_ctx[c as usize].as_u64().unwrap() as u16;
            let got_anti = eval_antichains(&mins, c);
            let got_raw = oracle_raw_eval(&composed.images, &composed.masks, c);
            if got_anti != e_c || got_raw != e_c {
                rep.mismatches += 1;
            }
            rep.context_checks += 1;
        }

        // Omitted minimal-term control on sampled cases: dropping any minimal term breaks complement context
        if rep.cases_checked < 256 {
            for y in 0..16 {
                for (t_idx, &term) in mins[y].iter().enumerate() {
                    let mut dropped = mins.clone();
                    dropped[y].remove(t_idx);
                    // Context blocking everything outside `term`: all active bits NOT in `term`
                    let ctx = 0xFFu16 & !term;
                    if eval_antichains(&dropped, ctx) == eval_antichains(&mins, ctx) {
                        rep.mismatches += 1;
                    } else {
                        rep.omitted_minimal_controls_rejected += 1;
                    }
                }
            }
        }

        // Triple associativity check using previous case's m2 shifted to epoch 2->3
        if let Some((_, prev_m2)) = prev_morphs.last() {
            let mut m3 = prev_m2.clone();
            m3.epoch_from = 2;
            m3.epoch_to = 3;
            let left = compose_morphs(&compose_morphs(&m1, &m2).unwrap(), &m3).unwrap();
            let right = compose_morphs(&m1, &compose_morphs(&m2, &m3).unwrap()).unwrap();
            if left != right {
                rep.mismatches += 1;
            }
            rep.associativity_checks += 1;
        }
        if prev_morphs.len() < 4 {
            prev_morphs.push((m1, m2));
        }
        rep.cases_checked += 1;
    }

    // Named Algebra controls from named-confirmation-v04.json
    let named_txt = std::fs::read_to_string(named_path).map_err(|e| e.to_string())?;
    let named_val = parse_json(&named_txt)?;
    let alg_ctrls = named_val.get("algebra").and_then(|v| v.as_arr()).ok_or("bad named algebra")?;
    for c in alg_ctrls {
        match c.get("name").and_then(|v| v.as_str()).unwrap_or("") {
            "equal-dominated-incomparable" => {
                let mut imgs = [1u8; 16];
                let mut msks = [0u16; 16];
                imgs[0] = 0; imgs[1] = 0; imgs[2] = 0; imgs[3] = 0;
                msks[0] = 1; msks[1] = 2; msks[2] = 3; msks[3] = 1;
                let mins = minimal_antichain_fibers(&imgs, &msks);
                assert_eq!(mins[0], vec![1, 2]);
                rep.named_controls_passed += 1;
            }
            "no-reduction" => {
                let mut imgs = [1u8; 16];
                let mut msks = [0u16; 16];
                for i in 0..4 { imgs[i] = 0; msks[i] = 1 << i; }
                let mins = minimal_antichain_fibers(&imgs, &msks);
                assert_eq!(mins[0], vec![1, 2, 4, 8]);
                rep.named_controls_passed += 1;
            }
            "singular" => {
                let mut f = [0u8; 16];
                let mut g = [1u8; 16];
                g[1] = 1; g[2] = 2; g[3] = 3;
                let a = [0u16; 16];
                let b = [0u16; 16];
                let comp = compose_morphs(
                    &BoundaryMorph { epoch_from: 0, epoch_to: 1, unit_id: "u".into(), images: f, masks: a, mask_bits: 4 },
                    &BoundaryMorph { epoch_from: 1, epoch_to: 2, unit_id: "u".into(), images: g, masks: b, mask_bits: 4 },
                ).unwrap();
                assert_eq!(&comp.images[..4], &[1, 1, 1, 1]);
                rep.named_controls_passed += 1;
                let _ = &mut f;
            }
            "cancelled-world-movement" => {
                let mut f = [0u8; 16];
                let mut g = [0u8; 16];
                for i in 0..16 { f[i] = i as u8; g[i] = i as u8; }
                f[0] = 1; f[1] = 0; f[2] = 2;
                g[0] = 1; g[1] = 0; g[2] = 2;
                let mut a = [0u16; 16];
                a[0] = 1; // labelled intermediate exclusion on z=0
                let mut b = [0u16; 16];
                b[1] = 2;
                let comp = compose_morphs(
                    &BoundaryMorph { epoch_from: 0, epoch_to: 1, unit_id: "u".into(), images: f, masks: a, mask_bits: 4 },
                    &BoundaryMorph { epoch_from: 1, epoch_to: 2, unit_id: "u".into(), images: g, masks: b, mask_bits: 4 },
                ).unwrap();
                assert_eq!(&comp.images[..3], &[0, 1, 2]);
                assert_ne!(comp.masks[0], 0); // Historical label survives identity cancellation!
                rep.named_controls_passed += 1;
            }
            "foreign-or-nonadjacent" => {
                let m1 = BoundaryMorph { epoch_from: 0, epoch_to: 1, unit_id: "u1".into(), images: [0; 16], masks: [0; 16], mask_bits: 4 };
                let m_bad_epoch = BoundaryMorph { epoch_from: 2, epoch_to: 3, unit_id: "u1".into(), images: [0; 16], masks: [0; 16], mask_bits: 4 };
                let m_bad_unit = BoundaryMorph { epoch_from: 1, epoch_to: 2, unit_id: "u2".into(), images: [0; 16], masks: [0; 16], mask_bits: 4 };
                assert_eq!(compose_morphs(&m1, &m_bad_epoch), Err(AlgebraError::NonadjacentBoundary));
                assert_eq!(compose_morphs(&m1, &m_bad_unit), Err(AlgebraError::ForeignUnitOrIdentity));
                rep.adverse_controls_rejected += 2;
            }
            "ancestral-identity-after-rebase" => {
                let reb = RebasedState { minimal: Default::default(), unit_id: "u1".into(), epoch: 2 };
                assert_eq!(reb.query_ancestral_identity(0), Err(AlgebraError::UnsupportedAncestralIdentityAfterRebase));
                rep.adverse_controls_rejected += 1;
            }
            _ => {}
        }
    }

    Ok(rep)
}
