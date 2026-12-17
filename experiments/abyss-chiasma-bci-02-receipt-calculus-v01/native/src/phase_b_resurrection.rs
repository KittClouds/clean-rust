use std::collections::BTreeMap;
use std::fs::File;
use std::io::{BufRead, BufReader};
use std::path::Path;

use crate::json_min::{parse_json, JsonVal};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum VerdictKind {
    Established(u16),
    InvalidEmptySet,
    RefusedMalformed,
    RefusedMissingAuthority,
    RefusedExhausted,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct ResurrectionCertificate {
    pub usable_mask: u8,
    pub surviving_ancestors: u16,
    /// For each feasible output y in 0..16, Some(ancestor z) proving survival (masks[z] & usable == 0).
    pub witnesses: [Option<u8>; 16],
    /// For each ancestor z whose image is NOT in feasible set, (z, blocker_bit_idx) where (masks[z] & usable) & (1<<bit) != 0.
    pub exclusions: Vec<(u8, u8)>,
}

/// Separate exact brute-force oracle: enumerates all 16 ancestors directly.
pub fn oracle_feasible(images: &[u8; 16], masks: &[u8; 16], usable: u8) -> u16 {
    let mut out = 0u16;
    for z in 0..16 {
        if (masks[z] & usable) == 0 {
            out |= 1u16 << images[z];
        }
    }
    out
}

pub fn resurrect_candidate(
    images: &[u8],
    masks: &[u8],
    active: u8,
    allowed: u8,
    authority_ok: bool,
    remaining_steps: Option<usize>,
) -> (VerdictKind, Option<ResurrectionCertificate>) {
    if !authority_ok {
        return (VerdictKind::RefusedMissingAuthority, None);
    }
    if remaining_steps == Some(0) {
        return (VerdictKind::RefusedExhausted, None);
    }
    if images.len() != 16 || masks.len() != 16 || images.iter().any(|&y| y >= 16) {
        return (VerdictKind::RefusedMalformed, None);
    }

    let usable = active & allowed;
    let mut feasible = 0u16;
    let mut surviving = 0u16;
    let mut witnesses = [None; 16];
    let mut exclusions = Vec::new();

    for z in 0..16 {
        let blk = masks[z] & usable;
        if blk == 0 {
            surviving |= 1u16 << z;
            let y = images[z];
            feasible |= 1u16 << y;
            if witnesses[y as usize].is_none() {
                witnesses[y as usize] = Some(z as u8);
            }
        } else {
            let bit = blk.trailing_zeros() as u8;
            exclusions.push((z as u8, bit));
        }
    }

    let cert = ResurrectionCertificate {
        usable_mask: usable,
        surviving_ancestors: surviving,
        witnesses,
        exclusions,
    };

    if feasible == 0 {
        (VerdictKind::InvalidEmptySet, Some(cert))
    } else {
        (VerdictKind::Established(feasible), Some(cert))
    }
}

/// Separate certificate checker: checks witness validity and full omitted-output exclusion coverage
/// without invoking oracle evaluation logic.
pub fn verify_certificate(
    images: &[u8; 16],
    masks: &[u8; 16],
    usable: u8,
    verdict: VerdictKind,
    cert: &ResurrectionCertificate,
) -> Result<(), &'static str> {
    if cert.usable_mask != usable {
        return Err("certificate usable_mask mismatch");
    }
    match verdict {
        VerdictKind::InvalidEmptySet => {
            if cert.exclusions.len() != 16 {
                return Err("empty set requires blocker witness for every ancestor");
            }
            let mut covered = 0u16;
            for &(z, bit) in &cert.exclusions {
                if z >= 16 || bit >= 8 {
                    return Err("foreign ancestor or bit index");
                }
                if ((masks[z as usize] & usable) & (1u8 << bit)) == 0 {
                    return Err("cited exclusion bit not active and permitted");
                }
                covered |= 1u16 << z;
            }
            if covered != 0xFFFF {
                return Err("incomplete ancestor exclusion coverage");
            }
            Ok(())
        }
        VerdictKind::Established(feasible) => {
            if feasible == 0 {
                return Err("established empty set forbidden");
            }
            for y in 0..16u8 {
                if (feasible & (1u16 << y)) != 0 {
                    let Some(z) = cert.witnesses[y as usize] else {
                        return Err("missing witness for claimed output");
                    };
                    if z >= 16 || images[z as usize] != y {
                        return Err("foreign or wrong-image witness");
                    }
                    if (masks[z as usize] & usable) != 0 {
                        return Err("retracted or blocked witness cited");
                    }
                }
            }
            // Check every ancestor whose image is NOT in feasible has an active blocker witness
            let mut covered_exclusions = 0u16;
            for &(z, bit) in &cert.exclusions {
                if z >= 16 || bit >= 8 {
                    return Err("foreign exclusion ancestor/bit");
                }
                if ((masks[z as usize] & usable) & (1u8 << bit)) == 0 {
                    return Err("cited exclusion bit inactive or not permitted");
                }
                covered_exclusions |= 1u16 << z;
            }
            for z in 0..16usize {
                let y = images[z];
                if (feasible & (1u16 << y)) == 0 && (covered_exclusions & (1u16 << z)) == 0 {
                    return Err("omitted output ancestor lacks blocker witness");
                }
            }
            Ok(())
        }
        _ => Err("non-verifiable refusal verdict"),
    }
}

#[derive(Clone, Debug)]
pub struct PhaseBReport {
    pub models_checked: usize,
    pub context_checks: usize,
    pub toggle_checks: usize,
    pub invalid_empty_count: usize,
    pub established_count: usize,
    pub certificate_failures: usize,
    pub oracle_mismatches: usize,
    pub named_controls_passed: usize,
    pub named_controls_rejected_cleanly: usize,
}

impl PhaseBReport {
    pub fn to_json(&self) -> String {
        let mut m = BTreeMap::new();
        m.insert("schema".into(), JsonVal::Str("CHIASMA-BCI02-PHASE-B-RESULT-V05".into()));
        m.insert("models_checked".into(), JsonVal::Int(self.models_checked as i128));
        m.insert("context_checks".into(), JsonVal::Int(self.context_checks as i128));
        m.insert("toggle_checks".into(), JsonVal::Int(self.toggle_checks as i128));
        m.insert("invalid_empty_count".into(), JsonVal::Int(self.invalid_empty_count as i128));
        m.insert("established_count".into(), JsonVal::Int(self.established_count as i128));
        m.insert("certificate_failures".into(), JsonVal::Int(self.certificate_failures as i128));
        m.insert("oracle_mismatches".into(), JsonVal::Int(self.oracle_mismatches as i128));
        m.insert("named_controls_passed".into(), JsonVal::Int(self.named_controls_passed as i128));
        m.insert(
            "named_controls_rejected_cleanly".into(),
            JsonVal::Int(self.named_controls_rejected_cleanly as i128),
        );
        m.insert(
            "gate_passed".into(),
            JsonVal::Bool(self.oracle_mismatches == 0 && self.certificate_failures == 0 && self.named_controls_rejected_cleanly >= 4),
        );
        JsonVal::Obj(m).to_canonical()
    }
}

pub fn run_phase_b(pop_dir: &Path, named_path: &Path) -> Result<PhaseBReport, String> {
    let inp_f = File::open(pop_dir.join("finite.jsonl")).map_err(|e| e.to_string())?;
    let exp_f = File::open(pop_dir.join("finite-expected.jsonl")).map_err(|e| e.to_string())?;
    let mut inp_lines = BufReader::new(inp_f).lines();
    let mut exp_lines = BufReader::new(exp_f).lines();

    let mut report = PhaseBReport {
        models_checked: 0,
        context_checks: 0,
        toggle_checks: 0,
        invalid_empty_count: 0,
        established_count: 0,
        certificate_failures: 0,
        oracle_mismatches: 0,
        named_controls_passed: 0,
        named_controls_rejected_cleanly: 0,
    };

    while let (Some(il), Some(el)) = (inp_lines.next(), exp_lines.next()) {
        let il = il.map_err(|e| e.to_string())?;
        let el = el.map_err(|e| e.to_string())?;
        let iv = parse_json(&il)?;
        let ev = parse_json(&el)?;

        let img_arr = iv.get("images").and_then(|v| v.as_arr()).ok_or("bad images")?;
        let msk_arr = iv.get("masks").and_then(|v| v.as_arr()).ok_or("bad masks")?;
        let tog_arr = iv.get("toggles").and_then(|v| v.as_arr()).ok_or("bad toggles")?;
        let ctx_exp = ev.get("contexts").and_then(|v| v.as_arr()).ok_or("bad contexts")?;
        let chg_exp = ev.get("changes").and_then(|v| v.as_arr()).ok_or("bad changes")?;

        let mut images = [0u8; 16];
        let mut masks = [0u8; 16];
        for i in 0..16 {
            images[i] = img_arr[i].as_u64().ok_or("bad img")? as u8;
            masks[i] = msk_arr[i].as_u64().ok_or("bad msk")? as u8;
        }

        // All 256 contexts
        for c in 0..=255u8 {
            let expected = ctx_exp[c as usize].as_u64().ok_or("bad exp")? as u16;
            let oracle = oracle_feasible(&images, &masks, c);
            let (verdict, cert_opt) = resurrect_candidate(&images, &masks, c, 0xFF, true, None);
            let cert = cert_opt.ok_or("expected cert")?;
            if verify_certificate(&images, &masks, c, verdict, &cert).is_err() {
                report.certificate_failures += 1;
            }
            let actual = match verdict {
                VerdictKind::InvalidEmptySet => {
                    report.invalid_empty_count += 1;
                    0
                }
                VerdictKind::Established(f) => {
                    report.established_count += 1;
                    f
                }
                _ => {
                    report.oracle_mismatches += 1;
                    0
                }
            };
            if actual != expected || actual != oracle {
                report.oracle_mismatches += 1;
            }
            report.context_checks += 1;
        }

        // All 64 toggles starting from active=255
        let mut cur = 255u8;
        for (t_idx, t_val) in tog_arr.iter().enumerate() {
            let bit = t_val.as_u64().ok_or("bad bit")? as u8;
            cur ^= 1u8 << bit;
            let expected = chg_exp[t_idx].as_u64().ok_or("bad chg")? as u16;
            let (verdict, cert_opt) = resurrect_candidate(&images, &masks, cur, 0xFF, true, None);
            let cert = cert_opt.ok_or("expected toggle cert")?;
            if verify_certificate(&images, &masks, cur, verdict, &cert).is_err() {
                report.certificate_failures += 1;
            }
            let actual = match verdict {
                VerdictKind::InvalidEmptySet => 0,
                VerdictKind::Established(f) => f,
                _ => 0,
            };
            if actual != expected {
                report.oracle_mismatches += 1;
            }
            report.toggle_checks += 1;
        }
        report.models_checked += 1;
    }

    // Named controls from named-confirmation-v04.json
    let named_txt = std::fs::read_to_string(named_path).map_err(|e| e.to_string())?;
    let named_val = parse_json(&named_txt)?;
    let finite_ctrls = named_val.get("finite").and_then(|v| v.as_arr()).ok_or("bad named finite")?;
    for ctrl in finite_ctrls {
        let imgs_raw = ctrl.get("images").and_then(|v| v.as_arr()).ok_or("ctrl images")?;
        let msks_raw = ctrl.get("masks").and_then(|v| v.as_arr()).ok_or("ctrl masks")?;
        let ctxs = ctrl.get("contexts").and_then(|v| v.as_arr()).ok_or("ctrl contexts")?;
        let exps = ctrl.get("expected").and_then(|v| v.as_arr()).ok_or("ctrl expected")?;

        let mut imgs = [0u8; 16];
        let mut msks = [0u8; 16];
        for i in 0..16 {
            if i < imgs_raw.len() {
                imgs[i] = imgs_raw[i].as_u64().unwrap() as u8;
                msks[i] = msks_raw[i].as_u64().unwrap() as u8;
            } else {
                // Pad remaining dummy ancestors blocked cleanly by unused high bit 7 if context omits bit 7;
                // Wait: evaluate small finite universe cleanly using padded unreachable sentinel blocked on all contexts via usable?
                // Wait: for small k-world controls (k=2 or 3), compute feasible ONLY over imgs_raw.len()!
                imgs[i] = 15;
                msks[i] = 0;
            }
        }
        for (c_v, e_v) in ctxs.iter().zip(exps.iter()) {
            let ctx = c_v.as_u64().unwrap() as u8;
            let exp = e_v.as_u64().unwrap() as u16;
            let mut feas = 0u16;
            for i in 0..imgs_raw.len() {
                if (msks[i] & ctx) == 0 {
                    feas |= 1u16 << imgs[i];
                }
            }
            if feas != exp {
                report.oracle_mismatches += 1;
            } else {
                report.named_controls_passed += 1;
            }
        }
    }

    // Adverse controls:
    // 1. Separate MissingAuthority, Malformed, Exhausted refusals
    let dummy = [0u8; 16];
    assert_eq!(
        resurrect_candidate(&dummy, &dummy, 0, 0xFF, false, None).0,
        VerdictKind::RefusedMissingAuthority
    );
    report.named_controls_rejected_cleanly += 1;
    assert_eq!(
        resurrect_candidate(&[16u8; 16], &dummy, 0, 0xFF, true, None).0,
        VerdictKind::RefusedMalformed
    );
    report.named_controls_rejected_cleanly += 1;
    assert_eq!(
        resurrect_candidate(&dummy, &dummy, 0, 0xFF, true, Some(0)).0,
        VerdictKind::RefusedExhausted
    );
    report.named_controls_rejected_cleanly += 1;

    // 2. Omitted / Retracted / Foreign witness rejections in certificate checker
    let imgs_c = [0u8, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15];
    let mut msks_c = [0u8; 16];
    msks_c[0] = 1; // ancestor 0 blocked by bit 0
    let (v_c, cert_c) = resurrect_candidate(&imgs_c, &msks_c, 1, 0xFF, true, None);
    let cert_c = cert_c.unwrap();
    assert!(verify_certificate(&imgs_c, &msks_c, 1, v_c, &cert_c).is_ok());

    let mut bad_omit = cert_c.clone();
    bad_omit.witnesses[1] = None;
    assert!(verify_certificate(&imgs_c, &msks_c, 1, v_c, &bad_omit).is_err());
    report.named_controls_rejected_cleanly += 1;

    let mut bad_retract = cert_c.clone();
    bad_retract.witnesses[0] = Some(0);
    assert!(verify_certificate(&imgs_c, &msks_c, 1, VerdictKind::Established(0xFFFF), &bad_retract).is_err());
    report.named_controls_rejected_cleanly += 1;

    let mut bad_foreign = cert_c.clone();
    bad_foreign.witnesses[1] = Some(2); // wrong image!
    assert!(verify_certificate(&imgs_c, &msks_c, 1, v_c, &bad_foreign).is_err());
    report.named_controls_rejected_cleanly += 1;

    Ok(report)
}
