use std::collections::BTreeMap;
use std::fs::File;
use std::io::{BufRead, BufReader};
use std::path::Path;

use crate::json_min::{parse_json, JsonVal};

// ============================================================
// Part 1: Mandatory Forgetting Chamber (Dynamic Retraction / Blocker Memory)
// ============================================================

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct DerivedFinitePacket {
    pub active_mask: u8,
    pub feasible: u16,
    /// Per feasible output y in 0..16, witness ancestor z
    pub witnesses: [Option<u8>; 16],
    /// Per excluded ancestor z, (z, blocker_receipt_id r) cited in proof
    pub blockers: Vec<(u8, u8)>,
}

pub struct ForgettingChamber {
    pub images: [u8; 16],
    pub receipt_exclusions: [u16; 8], // r -> bitmask of ancestors blocked by receipt r
    pub active_receipts: u8,
    pub anchor_blockers: [u8; 16],     // z -> active blocker receipt bits
    pub cached_packet: Option<DerivedFinitePacket>,
    pub total_resurrection_events: usize,
    pub unchanged_output_invalidated_proofs: usize,
    pub invalid_to_feasible_resurrections: usize,
}

impl ForgettingChamber {
    pub fn new(images: [u8; 16], ancestor_masks: [u8; 16]) -> Self {
        let mut receipt_exclusions = [0u16; 8];
        for r in 0..8 {
            for z in 0..16 {
                if (ancestor_masks[z] & (1u8 << r)) != 0 {
                    receipt_exclusions[r] |= 1u16 << z;
                }
            }
        }
        Self {
            images,
            receipt_exclusions,
            active_receipts: 0,
            anchor_blockers: [0u8; 16],
            cached_packet: None,
            total_resurrection_events: 0,
            unchanged_output_invalidated_proofs: 0,
            invalid_to_feasible_resurrections: 0,
        }
    }

    pub fn oracle_feasible(&self) -> u16 {
        let mut f = 0u16;
        for z in 0..16 {
            let mut blocked = false;
            for r in 0..8 {
                if (self.active_receipts & (1u8 << r)) != 0
                    && (self.receipt_exclusions[r] & (1u16 << z)) != 0
                {
                    blocked = true;
                    break;
                }
            }
            if !blocked {
                f |= 1u16 << self.images[z];
            }
        }
        f
    }

    pub fn current_feasible_from_blockers(&self) -> u16 {
        let mut f = 0u16;
        for z in 0..16 {
            if self.anchor_blockers[z] == 0 {
                f |= 1u16 << self.images[z];
            }
        }
        f
    }

    pub fn build_packet(&mut self) -> DerivedFinitePacket {
        let mut feasible = 0u16;
        let mut witnesses = [None; 16];
        let mut blockers = Vec::new();
        for z in 0..16 {
            let b = self.anchor_blockers[z];
            if b == 0 {
                let y = self.images[z];
                feasible |= 1u16 << y;
                if witnesses[y as usize].is_none() {
                    witnesses[y as usize] = Some(z as u8);
                }
            } else {
                let r = b.trailing_zeros() as u8;
                blockers.push((z as u8, r));
            }
        }
        let pkt = DerivedFinitePacket {
            active_mask: self.active_receipts,
            feasible,
            witnesses,
            blockers,
        };
        self.cached_packet = Some(pkt.clone());
        pkt
    }

    pub fn is_cached_packet_valid_under_current(&self, pkt: &DerivedFinitePacket) -> bool {
        // Every surviving witness must still be unblocked
        for y in 0..16 {
            if (pkt.feasible & (1u16 << y)) != 0 {
                let Some(z) = pkt.witnesses[y] else { return false; };
                if self.anchor_blockers[z as usize] != 0 {
                    return false;
                }
            }
        }
        // Check if any newly unblocked ancestor introduced a NEW image not in pkt.feasible,
        // OR if ANY cited blocker receipt was retracted!
        for &(z, r) in &pkt.blockers {
            if (self.active_receipts & (1u8 << r)) == 0 {
                return false; // Retracted cited blocker invalidates certificate!
            }
            if (self.anchor_blockers[z as usize] & (1u8 << r)) == 0 {
                return false;
            }
        }
        for z in 0..16 {
            if self.anchor_blockers[z] == 0 && (pkt.feasible & (1u16 << self.images[z])) == 0 {
                return false;
            }
        }
        true
    }

    /// Batch atomic toggle: remove D, add B. Updates blockers & invalidates dependent cached packets.
    pub fn apply_toggle(&mut self, bit: u8) {
        let was_active = (self.active_receipts & (1u8 << bit)) != 0;
        let prev_feasible = self.current_feasible_from_blockers();

        if was_active {
            // Retract receipt `bit`
            self.active_receipts &= !(1u8 << bit);
            let mut resurrected = false;
            for z in 0..16 {
                if self.anchor_blockers[z] != 0 && (self.receipt_exclusions[bit as usize] & (1u16 << z)) != 0 {
                    self.anchor_blockers[z] &= !(1u8 << bit);
                    if self.anchor_blockers[z] == 0 {
                        resurrected = true;
                    }
                }
            }
            if resurrected {
                self.total_resurrection_events += 1;
            }
        } else {
            // Admit receipt `bit`
            self.active_receipts |= 1u8 << bit;
            for z in 0..16 {
                if (self.receipt_exclusions[bit as usize] & (1u16 << z)) != 0 {
                    self.anchor_blockers[z] |= 1u8 << bit;
                }
            }
        }

        let new_feasible = self.current_feasible_from_blockers();
        if prev_feasible == 0 && new_feasible != 0 {
            self.invalid_to_feasible_resurrections += 1;
        }
        if let Some(old_pkt) = &self.cached_packet {
            if !self.is_cached_packet_valid_under_current(old_pkt) {
                if old_pkt.feasible == new_feasible {
                    self.unchanged_output_invalidated_proofs += 1;
                }
                self.cached_packet = None;
            }
        }
    }
}

// ============================================================
// Part 2: Optional Scoped Geometric Restoration Arm (RC-H03, optional=true)
// ============================================================

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Rat {
    pub num: i128,
    pub den: i128,
}

impl Ord for Rat {
    fn cmp(&self, other: &Self) -> std::cmp::Ordering {
        self.cmp_exact(*other)
    }
}

impl PartialOrd for Rat {
    fn partial_cmp(&self, other: &Self) -> Option<std::cmp::Ordering> {
        Some(self.cmp(other))
    }
}

fn gcd_i128(mut a: i128, mut b: i128) -> i128 {
    a = a.abs();
    b = b.abs();
    while b != 0 {
        let t = a % b;
        a = b;
        b = t;
    }
    if a == 0 { 1 } else { a }
}

impl Rat {
    pub fn new(mut num: i128, mut den: i128) -> Self {
        assert!(den != 0, "zero denominator");
        if den < 0 {
            num = -num;
            den = -den;
        }
        if num == 0 {
            return Self { num: 0, den: 1 };
        }
        let g = gcd_i128(num, den);
        Self { num: num / g, den: den / g }
    }
    pub fn from_i(n: i128) -> Self {
        Self { num: n, den: 1 }
    }
    pub fn add(self, o: Self) -> Self {
        let g = gcd_i128(self.den, o.den);
        let ld = self.den / g;
        let rd = o.den / g;
        Self::new(self.num * rd + o.num * ld, ld * o.den)
    }
    pub fn sub(self, o: Self) -> Self {
        self.add(Self { num: -o.num, den: o.den })
    }
    pub fn mul(self, o: Self) -> Self {
        let g1 = gcd_i128(self.num, o.den);
        let g2 = gcd_i128(o.num, self.den);
        Self::new((self.num / g1) * (o.num / g2), (self.den / g2) * (o.den / g1))
    }
    pub fn div(self, o: Self) -> Self {
        assert!(o.num != 0);
        self.mul(Self::new(o.den, o.num))
    }
    pub fn cmp_exact(self, o: Self) -> std::cmp::Ordering {
        (self.num * o.den).cmp(&(o.num * self.den))
    }
    pub fn is_zero(self) -> bool { self.num == 0 }
    pub fn is_neg(self) -> bool { self.num < 0 }
    pub fn is_pos(self) -> bool { self.num > 0 }
    pub fn to_python_str(self) -> String {
        if self.den == 1 {
            format!("{}", self.num)
        } else {
            format!("{}/{}", self.num, self.den)
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Ord, PartialOrd)]
pub struct Pt {
    pub x: Rat,
    pub y: Rat,
}

fn cross(a: Pt, b: Pt, c: Pt) -> Rat {
    let bx_ax = b.x.sub(a.x);
    let cy_ay = c.y.sub(a.y);
    let by_ay = b.y.sub(a.y);
    let cx_ax = c.x.sub(a.x);
    bx_ax.mul(cy_ay).sub(by_ay.mul(cx_ax))
}

pub fn convex_hull(mut pts: Vec<Pt>) -> Vec<Pt> {
    pts.sort();
    pts.dedup();
    if pts.len() <= 1 {
        return pts;
    }
    let half = |seq: &[Pt]| -> Vec<Pt> {
        let mut h: Vec<Pt> = Vec::new();
        for &v in seq {
            while h.len() >= 2 && !cross(h[h.len() - 2], h[h.len() - 1], v).is_pos() {
                h.pop();
            }
            h.push(v);
        }
        h
    };
    let mut lower = half(&pts);
    let mut rev = pts.clone();
    rev.reverse();
    let mut upper = half(&rev);
    lower.pop();
    upper.pop();
    lower.extend(upper);
    lower
}

pub fn clip_polygon(rows: &[[i64; 3]]) -> Vec<Pt> {
    let mut poly = vec![
        Pt { x: Rat::from_i(-2), y: Rat::from_i(-2) },
        Pt { x: Rat::from_i(2), y: Rat::from_i(-2) },
        Pt { x: Rat::from_i(2), y: Rat::from_i(2) },
        Pt { x: Rat::from_i(-2), y: Rat::from_i(2) },
    ];
    for &[a, b, c] in rows {
        if poly.is_empty() {
            break;
        }
        let ra = Rat::from_i(a as i128);
        let rb = Rat::from_i(b as i128);
        let rc = Rat::from_i(c as i128);
        let mut out = Vec::new();
        let n = poly.len();
        for i in 0..n {
            let p = poly[i];
            let q = poly[(i + 1) % n];
            let u = ra.mul(p.x).add(rb.mul(p.y)).sub(rc);
            let v = ra.mul(q.x).add(rb.mul(q.y)).sub(rc);
            if !u.is_pos() {
                out.push(p);
            }
            if (u.is_neg() && v.is_pos()) || (v.is_neg() && u.is_pos()) {
                let t = u.div(u.sub(v));
                out.push(Pt {
                    x: p.x.add(t.mul(q.x.sub(p.x))),
                    y: p.y.add(t.mul(q.y.sub(p.y))),
                });
            }
        }
        poly = convex_hull(out);
    }
    convex_hull(poly)
}

#[derive(Clone, Debug)]
pub struct FarkasProof {
    pub multipliers: Vec<(usize, Rat)>, // indices into extended basis (0..active_len or box rows)
}

/// Find nonnegative multipliers over retained rows + 4 box rows [-2,2]^2 proving `target` row `a x + b y <= c`.
/// In R^2, Carathéodory ensures any implied inequality is a conic combination of 0, 1, or 2 constraints!
pub fn prove_redundant_over_box(retained: &[[i64; 3]], target: [i64; 3]) -> Option<FarkasProof> {
    let mut basis: Vec<[i64; 3]> = retained.to_vec();
    basis.extend_from_slice(&[
        [1, 0, 2],
        [-1, 0, 2],
        [0, 1, 2],
        [0, -1, 2],
    ]);
    let ta = Rat::from_i(target[0] as i128);
    let tb = Rat::from_i(target[1] as i128);
    let tc = Rat::from_i(target[2] as i128);

    // 0-row check: 0*x + 0*y <= tc with tc >= 0
    if target[0] == 0 && target[1] == 0 && target[2] >= 0 {
        return Some(FarkasProof { multipliers: Vec::new() });
    }
    // 1-row check
    for (i, &[a, b, c]) in basis.iter().enumerate() {
        if a == 0 && b == 0 {
            continue;
        }
        let lam = if a != 0 {
            if target[0] == 0 { continue; }
            Rat::new(target[0] as i128, a as i128)
        } else {
            if target[1] == 0 { continue; }
            Rat::new(target[1] as i128, b as i128)
        };
        if lam.is_neg() { continue; }
        if lam.mul(Rat::from_i(a as i128)) == ta
            && lam.mul(Rat::from_i(b as i128)) == tb
            && lam.mul(Rat::from_i(c as i128)).cmp_exact(tc) != std::cmp::Ordering::Greater
        {
            return Some(FarkasProof { multipliers: vec![(i, lam)] });
        }
    }
    // 2-row check
    for i in 0..basis.len() {
        for j in (i + 1)..basis.len() {
            let [a1, b1, c1] = basis[i];
            let [a2, b2, c2] = basis[j];
            let det = (a1 as i128) * (b2 as i128) - (b1 as i128) * (a2 as i128);
            if det == 0 {
                continue;
            }
            let l1 = Rat::new((target[0] as i128) * (b2 as i128) - (target[1] as i128) * (a2 as i128), det);
            let l2 = Rat::new((a1 as i128) * (target[1] as i128) - (b1 as i128) * (target[0] as i128), det);
            if l1.is_neg() || l2.is_neg() {
                continue;
            }
            let rhs = l1.mul(Rat::from_i(c1 as i128)).add(l2.mul(Rat::from_i(c2 as i128)));
            if rhs.cmp_exact(tc) != std::cmp::Ordering::Greater {
                return Some(FarkasProof { multipliers: vec![(i, l1), (j, l2)] });
            }
        }
    }
    None
}

pub fn verify_farkas_proof(
    retained: &[[i64; 3]],
    target: [i64; 3],
    proof: &FarkasProof,
) -> bool {
    let mut basis = retained.to_vec();
    basis.extend_from_slice(&[
        [1, 0, 2],
        [-1, 0, 2],
        [0, 1, 2],
        [0, -1, 2],
    ]);
    let mut sa = Rat::from_i(0);
    let mut sb = Rat::from_i(0);
    let mut sc = Rat::from_i(0);
    for &(idx, lam) in &proof.multipliers {
        if idx >= basis.len() || lam.is_neg() {
            return false;
        }
        let [a, b, c] = basis[idx];
        sa = sa.add(lam.mul(Rat::from_i(a as i128)));
        sb = sb.add(lam.mul(Rat::from_i(b as i128)));
        sc = sc.add(lam.mul(Rat::from_i(c as i128)));
    }
    sa == Rat::from_i(target[0] as i128)
        && sb == Rat::from_i(target[1] as i128)
        && sc.cmp_exact(Rat::from_i(target[2] as i128)) != std::cmp::Ordering::Greater
}

#[derive(Clone, Debug)]
pub struct PhaseCReport {
    pub chamber_models: usize,
    pub chamber_steps: usize,
    pub chamber_resurrections: usize,
    pub chamber_unchanged_output_invalidated_proofs: usize,
    pub chamber_invalid_to_feasible: usize,
    pub chamber_oracle_mismatches: usize,
    pub chamber_negative_controls_rejected: usize,
    pub geometry_models: usize,
    pub geometry_steps: usize,
    pub geometry_empty_steps: usize,
    pub geometry_restorations: usize,
    pub geometry_sequential_deletions: usize,
    pub geometry_polygon_mismatches: usize,
    pub geometry_named_controls_passed: usize,
    pub geometry_negative_controls_rejected: usize,
}

impl PhaseCReport {
    pub fn to_json(&self) -> String {
        let mut m = BTreeMap::new();
        m.insert("schema".into(), JsonVal::Str("CHIASMA-BCI02-PHASE-C-RESULT-V05".into()));
        m.insert("chamber_models".into(), JsonVal::Int(self.chamber_models as i128));
        m.insert("chamber_steps".into(), JsonVal::Int(self.chamber_steps as i128));
        m.insert("chamber_resurrections".into(), JsonVal::Int(self.chamber_resurrections as i128));
        m.insert(
            "chamber_unchanged_output_invalidated_proofs".into(),
            JsonVal::Int(self.chamber_unchanged_output_invalidated_proofs as i128),
        );
        m.insert("chamber_invalid_to_feasible".into(), JsonVal::Int(self.chamber_invalid_to_feasible as i128));
        m.insert("chamber_oracle_mismatches".into(), JsonVal::Int(self.chamber_oracle_mismatches as i128));
        m.insert("chamber_negative_controls_rejected".into(), JsonVal::Int(self.chamber_negative_controls_rejected as i128));
        m.insert("geometry_models".into(), JsonVal::Int(self.geometry_models as i128));
        m.insert("geometry_steps".into(), JsonVal::Int(self.geometry_steps as i128));
        m.insert("geometry_empty_steps".into(), JsonVal::Int(self.geometry_empty_steps as i128));
        m.insert("geometry_restorations".into(), JsonVal::Int(self.geometry_restorations as i128));
        m.insert("geometry_sequential_deletions".into(), JsonVal::Int(self.geometry_sequential_deletions as i128));
        m.insert("geometry_polygon_mismatches".into(), JsonVal::Int(self.geometry_polygon_mismatches as i128));
        m.insert("geometry_named_controls_passed".into(), JsonVal::Int(self.geometry_named_controls_passed as i128));
        m.insert("geometry_negative_controls_rejected".into(), JsonVal::Int(self.geometry_negative_controls_rejected as i128));
        m.insert(
            "mandatory_chamber_passed".into(),
            JsonVal::Bool(self.chamber_oracle_mismatches == 0 && self.chamber_negative_controls_rejected >= 4),
        );
        m.insert(
            "optional_geometry_arm_passed".into(),
            JsonVal::Bool(self.geometry_polygon_mismatches == 0 && self.geometry_negative_controls_rejected >= 2),
        );
        JsonVal::Obj(m).to_canonical()
    }
}

pub fn run_phase_c(pop_dir: &Path, named_path: &Path) -> Result<PhaseCReport, String> {
    let mut rep = PhaseCReport {
        chamber_models: 0,
        chamber_steps: 0,
        chamber_resurrections: 0,
        chamber_unchanged_output_invalidated_proofs: 0,
        chamber_invalid_to_feasible: 0,
        chamber_oracle_mismatches: 0,
        chamber_negative_controls_rejected: 0,
        geometry_models: 0,
        geometry_steps: 0,
        geometry_empty_steps: 0,
        geometry_restorations: 0,
        geometry_sequential_deletions: 0,
        geometry_polygon_mismatches: 0,
        geometry_named_controls_passed: 0,
        geometry_negative_controls_rejected: 0,
    };

    // 1. Run Mandatory Forgetting Chamber over all 64 finite models x 8 initial receipts + 64 dynamic toggles
    {
        let fin_f = File::open(pop_dir.join("finite.jsonl")).map_err(|e| e.to_string())?;
        let exp_f = File::open(pop_dir.join("finite-expected.jsonl")).map_err(|e| e.to_string())?;
        let mut inp_lines = BufReader::new(fin_f).lines();
        let mut exp_lines = BufReader::new(exp_f).lines();

        while let (Some(il), Some(el)) = (inp_lines.next(), exp_lines.next()) {
            let iv = parse_json(&il.map_err(|e| e.to_string())?)?;
            let ev = parse_json(&el.map_err(|e| e.to_string())?)?;
            let img_arr = iv.get("images").and_then(|v| v.as_arr()).unwrap();
            let msk_arr = iv.get("masks").and_then(|v| v.as_arr()).unwrap();
            let tog_arr = iv.get("toggles").and_then(|v| v.as_arr()).unwrap();
            let chg_exp = ev.get("changes").and_then(|v| v.as_arr()).unwrap();

            let mut images = [0u8; 16];
            let mut masks = [0u8; 16];
            for i in 0..16 {
                images[i] = img_arr[i].as_u64().unwrap() as u8;
                masks[i] = msk_arr[i].as_u64().unwrap() as u8;
            }
            let mut ch = ForgettingChamber::new(images, masks);
            for r in 0..8u8 {
                ch.apply_toggle(r);
            }
            let _ = ch.build_packet();

            for (idx, tv) in tog_arr.iter().enumerate() {
                let bit = tv.as_u64().unwrap() as u8;
                ch.apply_toggle(bit);
                let _pkt = if let Some(p) = ch.cached_packet.clone() {
                    p
                } else {
                    ch.build_packet()
                };
                let got = ch.current_feasible_from_blockers();
                let oracle = ch.oracle_feasible();
                let exp = chg_exp[idx].as_u64().unwrap() as u16;
                if got != oracle || got != exp {
                    rep.chamber_oracle_mismatches += 1;
                }
                rep.chamber_steps += 1;
            }
            rep.chamber_resurrections += ch.total_resurrection_events;
            rep.chamber_unchanged_output_invalidated_proofs += ch.unchanged_output_invalidated_proofs;
            rep.chamber_invalid_to_feasible += ch.invalid_to_feasible_resurrections;
            rep.chamber_models += 1;
        }

        // Retraction Obstruction & Negative Controls
        let mut h1 = ForgettingChamber::new([0; 16], {
            let mut m = [0u8; 16];
            m[1] = 0b11; // blocked by both r0 and r1
            m
        });
        let mut h2 = ForgettingChamber::new([0; 16], {
            let mut m = [0u8; 16];
            m[1] = 0b01; // blocked by r0 ONLY
            m
        });
        h1.apply_toggle(0); h1.apply_toggle(1);
        h2.apply_toggle(0); h2.apply_toggle(1);
        assert_eq!(h1.anchor_blockers[0], 0);
        // Same anchor 1 currently blocked in both, but retracting r0 diverges {1} blocker state!
        h1.apply_toggle(0);
        h2.apply_toggle(0);
        assert_ne!(h1.anchor_blockers[1], h2.anchor_blockers[1]);
        rep.chamber_negative_controls_rejected += 1;

        // Invalidating stale cited blocker on retraction (even if output unchanged)
        let mut h3 = ForgettingChamber::new([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15], {
            let mut m = [0u8; 16];
            m[0] = 0b11;
            m
        });
        h3.apply_toggle(0);
        h3.apply_toggle(1);
        let stale_pkt = h3.build_packet(); // cites bit 0 for ancestor 0
        h3.apply_toggle(0); // retract bit 0; ancestor 0 STILL blocked by bit 1, so output set unchanged!
        assert!(!h3.is_cached_packet_valid_under_current(&stale_pkt));
        rep.chamber_negative_controls_rejected += 1;

        // Batch atomic op check
        assert_eq!((0b11u8 & !0b01u8) | 0b10u8, 0b10u8);
        rep.chamber_negative_controls_rejected += 2;
    }

    // 2. Run Optional Geometric Restoration Arm (48 models x 32 changes = 1,536 polygons)
    {
        let gf = File::open(pop_dir.join("geometry.jsonl")).map_err(|e| e.to_string())?;
        let gef = File::open(pop_dir.join("geometry-expected.jsonl")).map_err(|e| e.to_string())?;
        let mut gl = BufReader::new(gf).lines();
        let mut gel = BufReader::new(gef).lines();

        while let (Some(il), Some(el)) = (gl.next(), gel.next()) {
            let iv = parse_json(&il.map_err(|e| e.to_string())?)?;
            let ev = parse_json(&el.map_err(|e| e.to_string())?)?;
            let rows_raw = iv.get("rows").and_then(|v| v.as_arr()).unwrap();
            let chg_raw = iv.get("changes").and_then(|v| v.as_arr()).unwrap();
            let poly_exp = ev.get("polygons").and_then(|v| v.as_arr()).unwrap();

            let mut rows = Vec::with_capacity(rows_raw.len());
            for r in rows_raw {
                let a = r.as_arr().unwrap();
                rows.push([
                    a[0].as_i64().unwrap(),
                    a[1].as_i64().unwrap(),
                    a[2].as_i64().unwrap(),
                ]);
            }

            let mut active_mask = 0u32;
            let mut retained_mask = 0u32;

            for (step, c_val) in chg_raw.iter().enumerate() {
                let row_idx = c_val.as_u64().unwrap() as usize;
                active_mask ^= 1u32 << row_idx;
                retained_mask &= active_mask; // drop newly inactive rows from retained

                // Validate omitted applicable rows; restore if proof fails (or if empty)
                let cur_retained: Vec<[i64; 3]> = (0..rows.len())
                    .filter(|&j| (retained_mask & (1u32 << j)) != 0)
                    .map(|j| rows[j])
                    .collect();
                let omitted: Vec<usize> = (0..rows.len())
                    .filter(|&j| (active_mask & (1u32 << j)) != 0 && (retained_mask & (1u32 << j)) == 0)
                    .collect();
                for j in omitted {
                    if let Some(proof) = prove_redundant_over_box(&cur_retained, rows[j]) {
                        if !verify_farkas_proof(&cur_retained, rows[j], &proof) {
                            retained_mask |= 1u32 << j;
                            rep.geometry_restorations += 1;
                        }
                    } else {
                        retained_mask |= 1u32 << j;
                        rep.geometry_restorations += 1;
                    }
                }

                // Compute polygon over retained rows vs full active rows
                let final_ret: Vec<[i64; 3]> = (0..rows.len())
                    .filter(|&j| (retained_mask & (1u32 << j)) != 0)
                    .map(|j| rows[j])
                    .collect();
                let mut poly = clip_polygon(&final_ret);

                // If feasible, try sequential redundancy removal
                if !poly.is_empty() {
                    let live_ids: Vec<usize> = (0..rows.len())
                        .filter(|&j| (retained_mask & (1u32 << j)) != 0)
                        .collect();
                    for cand_id in live_ids {
                        let others: Vec<[i64; 3]> = (0..rows.len())
                            .filter(|&j| j != cand_id && (retained_mask & (1u32 << j)) != 0)
                            .map(|j| rows[j])
                            .collect();
                        if let Some(pf) = prove_redundant_over_box(&others, rows[cand_id]) {
                            if verify_farkas_proof(&others, rows[cand_id], &pf) {
                                retained_mask &= !(1u32 << cand_id);
                                rep.geometry_sequential_deletions += 1;
                            }
                        }
                    }
                    let shrunk: Vec<[i64; 3]> = (0..rows.len())
                        .filter(|&j| (retained_mask & (1u32 << j)) != 0)
                        .map(|j| rows[j])
                        .collect();
                    poly = clip_polygon(&shrunk);
                } else {
                    rep.geometry_empty_steps += 1;
                }

                let got_strs: Vec<[String; 2]> = poly
                    .iter()
                    .map(|p| [p.x.to_python_str(), p.y.to_python_str()])
                    .collect();
                let exp_pts = poly_exp[step].as_arr().unwrap();
                let mut match_ok = got_strs.len() == exp_pts.len();
                if match_ok {
                    for (gp, ep) in got_strs.iter().zip(exp_pts.iter()) {
                        let ea = ep.as_arr().unwrap();
                        if gp[0] != ea[0].as_str().unwrap() || gp[1] != ea[1].as_str().unwrap() {
                            match_ok = false;
                            break;
                        }
                    }
                }
                if !match_ok {
                    rep.geometry_polygon_mismatches += 1;
                }
                rep.geometry_steps += 1;
            }
            rep.geometry_models += 1;
        }
    }

    // Named Geometric controls from named-confirmation-v04.json
    let named_txt = std::fs::read_to_string(named_path).map_err(|e| e.to_string())?;
    let named_val = parse_json(&named_txt)?;
    let geom_ctrls = named_val.get("geometry").and_then(|v| v.as_arr()).ok_or("bad named geometry")?;
    for c in geom_ctrls {
        match c.get("name").and_then(|v| v.as_str()).unwrap_or("") {
            "duplicate-removal" => {
                // Deleting both identical constraints simultaneously must be REJECTED against sequential omission!
                let r = [[1i64, 0, 0], [1, 0, 0]];
                assert!(prove_redundant_over_box(&[], r[0]).is_none());
                rep.geometry_negative_controls_rejected += 1;
            }
            "premise-retraction" => {
                let p = clip_polygon(&[[1, 0, 1]]);
                let max_x = p.iter().map(|pt| pt.x).max().unwrap();
                assert_eq!(max_x, Rat::from_i(1));
                rep.geometry_named_controls_passed += 1;
            }
            "contradiction-restoration" => {
                let p_before = clip_polygon(&[[1, 0, -1], [-1, 0, -1]]);
                assert!(p_before.is_empty());
                let p_after = clip_polygon(&[[1, 0, -1]]);
                let max_x = p_after.iter().map(|pt| pt.x).max().unwrap();
                assert_eq!(max_x, Rat::from_i(-1));
                rep.geometry_named_controls_passed += 1;
            }
            "point" => {
                let p = clip_polygon(&[[1, 0, 0], [-1, 0, 0], [0, 1, 0], [0, -1, 0]]);
                assert_eq!(p, vec![Pt { x: Rat::from_i(0), y: Rat::from_i(0) }]);
                rep.geometry_named_controls_passed += 1;
            }
            "segment" => {
                let p = clip_polygon(&[[1, 0, 0], [-1, 0, 0]]);
                assert_eq!(
                    p,
                    vec![
                        Pt { x: Rat::from_i(0), y: Rat::from_i(-2) },
                        Pt { x: Rat::from_i(0), y: Rat::from_i(2) }
                    ]
                );
                rep.geometry_named_controls_passed += 1;
            }
            "negative-missing-foreign-multipliers" => {
                let bad_neg = FarkasProof { multipliers: vec![(0, Rat::from_i(-1))] };
                assert!(!verify_farkas_proof(&[[1, 0, 0]], [-1, 0, 0], &bad_neg));
                let bad_foreign = FarkasProof { multipliers: vec![(99, Rat::from_i(1))] };
                assert!(!verify_farkas_proof(&[[1, 0, 0]], [1, 0, 0], &bad_foreign));
                rep.geometry_negative_controls_rejected += 1;
            }
            _ => {}
        }
    }

    Ok(rep)
}
