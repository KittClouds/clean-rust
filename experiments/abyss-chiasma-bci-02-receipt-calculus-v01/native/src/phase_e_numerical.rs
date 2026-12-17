use std::collections::BTreeMap;
use std::fs::File;
use std::io::{BufRead, BufReader, Read, Seek, SeekFrom};
use std::path::Path;

use crate::json_min::{parse_json, JsonVal};

/// Exact signed multi-limb integer (little-endian base 2^64).
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct BigInt {
    pub neg: bool,
    pub limbs: Vec<u64>,
}

impl BigInt {
    pub fn zero() -> Self {
        Self { neg: false, limbs: Vec::new() }
    }
    pub fn from_u64(v: u64) -> Self {
        if v == 0 { Self::zero() } else { Self { neg: false, limbs: vec![v] } }
    }
    pub fn from_i64(v: i64) -> Self {
        if v == 0 {
            Self::zero()
        } else if v < 0 {
            Self { neg: true, limbs: vec![v.unsigned_abs()] }
        } else {
            Self { neg: false, limbs: vec![v as u64] }
        }
    }
    fn trim(&mut self) {
        while self.limbs.last() == Some(&0) {
            self.limbs.pop();
        }
        if self.limbs.is_empty() {
            self.neg = false;
        }
    }
    pub fn is_zero(&self) -> bool {
        self.limbs.is_empty()
    }
    pub fn abs(&self) -> Self {
        Self { neg: false, limbs: self.limbs.clone() }
    }
    pub fn bit_length(&self) -> usize {
        if let Some(&top) = self.limbs.last() {
            (self.limbs.len() - 1) * 64 + (64 - top.leading_zeros() as usize)
        } else {
            0
        }
    }
    pub fn bit(&self, idx: usize) -> bool {
        let w = idx / 64;
        if w >= self.limbs.len() { return false; }
        ((self.limbs[w] >> (idx % 64)) & 1) != 0
    }
    pub fn has_any_bit_below(&self, idx: usize) -> bool {
        let w = idx / 64;
        let b = idx % 64;
        for i in 0..w.min(self.limbs.len()) {
            if self.limbs[i] != 0 { return true; }
        }
        if w < self.limbs.len() && b > 0 {
            let mask = (1u64 << b) - 1;
            if (self.limbs[w] & mask) != 0 { return true; }
        }
        false
    }
    pub fn shl(&self, shift: usize) -> Self {
        if self.is_zero() || shift == 0 { return self.clone(); }
        let word_shift = shift / 64;
        let bit_shift = shift % 64;
        let mut out = vec![0u64; word_shift + self.limbs.len() + 1];
        if bit_shift == 0 {
            out[word_shift..word_shift + self.limbs.len()].copy_from_slice(&self.limbs);
        } else {
            let mut carry = 0u64;
            for i in 0..self.limbs.len() {
                let cur = self.limbs[i];
                out[word_shift + i] = (cur << bit_shift) | carry;
                carry = cur >> (64 - bit_shift);
            }
            out[word_shift + self.limbs.len()] = carry;
        }
        let mut r = Self { neg: self.neg, limbs: out };
        r.trim();
        r
    }
    pub fn shr_u64(&self, shift: usize) -> u64 {
        let w = shift / 64;
        let b = shift % 64;
        if w >= self.limbs.len() { return 0; }
        let lo = self.limbs[w] >> b;
        let hi = if b > 0 && w + 1 < self.limbs.len() {
            self.limbs[w + 1] << (64 - b)
        } else { 0 };
        lo | hi
    }
    pub fn cmp_abs(&self, o: &Self) -> std::cmp::Ordering {
        if self.limbs.len() != o.limbs.len() {
            return self.limbs.len().cmp(&o.limbs.len());
        }
        for i in (0..self.limbs.len()).rev() {
            if self.limbs[i] != o.limbs[i] {
                return self.limbs[i].cmp(&o.limbs[i]);
            }
        }
        std::cmp::Ordering::Equal
    }
    pub fn add_abs(a: &[u64], b: &[u64]) -> Vec<u64> {
        let n = a.len().max(b.len());
        let mut out = Vec::with_capacity(n + 1);
        let mut carry = 0u128;
        for i in 0..n {
            let av = *a.get(i).unwrap_or(&0) as u128;
            let bv = *b.get(i).unwrap_or(&0) as u128;
            let s = av + bv + carry;
            out.push(s as u64);
            carry = s >> 64;
        }
        if carry > 0 { out.push(carry as u64); }
        out
    }
    pub fn sub_abs(a: &[u64], b: &[u64]) -> Vec<u64> {
        // Assumes a >= b
        let mut out = Vec::with_capacity(a.len());
        let mut borrow = 0i128;
        for i in 0..a.len() {
            let av = a[i] as i128;
            let bv = *b.get(i).unwrap_or(&0) as i128;
            let mut d = av - bv - borrow;
            if d < 0 {
                d += 1i128 << 64;
                borrow = 1;
            } else {
                borrow = 0;
            }
            out.push(d as u64);
        }
        out
    }
    pub fn add(&self, o: &Self) -> Self {
        if self.neg == o.neg {
            let mut r = Self { neg: self.neg, limbs: Self::add_abs(&self.limbs, &o.limbs) };
            r.trim();
            r
        } else {
            match self.cmp_abs(o) {
                std::cmp::Ordering::Equal => Self::zero(),
                std::cmp::Ordering::Greater => {
                    let mut r = Self { neg: self.neg, limbs: Self::sub_abs(&self.limbs, &o.limbs) };
                    r.trim();
                    r
                }
                std::cmp::Ordering::Less => {
                    let mut r = Self { neg: o.neg, limbs: Self::sub_abs(&o.limbs, &self.limbs) };
                    r.trim();
                    r
                }
            }
        }
    }
    pub fn sub(&self, o: &Self) -> Self {
        let mut neg_o = o.clone();
        if !neg_o.is_zero() { neg_o.neg = !neg_o.neg; }
        self.add(&neg_o)
    }
    pub fn mul(&self, o: &Self) -> Self {
        if self.is_zero() || o.is_zero() { return Self::zero(); }
        let mut out = vec![0u64; self.limbs.len() + o.limbs.len()];
        for i in 0..self.limbs.len() {
            let mut carry = 0u128;
            for j in 0..o.limbs.len() {
                let p = (self.limbs[i] as u128) * (o.limbs[j] as u128)
                    + (out[i + j] as u128)
                    + carry;
                out[i + j] = p as u64;
                carry = p >> 64;
            }
            out[i + o.limbs.len()] += carry as u64;
        }
        let mut r = Self { neg: self.neg ^ o.neg, limbs: out };
        r.trim();
        r
    }
    pub fn to_decimal_string(&self) -> String {
        if self.is_zero() { return "0".into(); }
        const BASE: u128 = 1_000_000_000; // 10^9 fits in u32 cleanly
        let mut cur = self.limbs.clone();
        let mut chunks: Vec<u32> = Vec::new();
        while !cur.is_empty() {
            let mut rem = 0u128;
            for l in cur.iter_mut().rev() {
                let v = (rem << 64) | (*l as u128);
                *l = (v / BASE) as u64;
                rem = v % BASE;
            }
            chunks.push(rem as u32);
            while cur.last() == Some(&0) {
                cur.pop();
            }
        }
        let mut s = String::new();
        if self.neg { s.push('-'); }
        let last = chunks.pop().unwrap();
        s.push_str(&format!("{last}"));
        for &c in chunks.iter().rev() {
            s.push_str(&format!("{c:09}"));
        }
        s
    }
}

#[inline]
pub fn is_finite_f32_bits(bits: u32) -> bool {
    ((bits >> 23) & 255) != 255
}

/// Decodes finite IEEE-754 binary32 bits to an exact signed integer multiple of 2^-149.
pub fn decode_f32_bits(bits: u32) -> Result<BigInt, &'static str> {
    let e = ((bits >> 23) & 255) as usize;
    let m = (bits & 0x7f_ffff) as u64;
    if e == 255 {
        return Err("nonfinite binary32");
    }
    let mut mag = if e == 0 {
        BigInt::from_u64(m)
    } else {
        BigInt::from_u64((1u64 << 23) | m).shl(e - 1)
    };
    if !mag.is_zero() && ((bits >> 31) != 0) {
        mag.neg = true;
    }
    Ok(mag)
}

/// Exact once-rounded RN-even conversion from integer multiple of 2^-298 to IEEE-754 binary32 bits.
pub fn round_298_to_f32_bits(z: &BigInt) -> u32 {
    if z.is_zero() {
        return 0;
    }
    let sign = if z.neg { 0x8000_0000u32 } else { 0u32 };
    let a = z.abs();
    let bl = a.bit_length();
    let mut shift = if bl > 24 { (bl - 24).max(149) } else { 149 };
    let mut k = a.shr_u64(shift);
    let mid_bit = a.bit(shift - 1);
    let lower_bits = a.has_any_bit_below(shift - 1);
    let round_up = mid_bit && (lower_bits || ((k & 1) != 0));
    if round_up {
        k += 1;
    }
    if k == (1u64 << 24) {
        k >>= 1;
        shift += 1;
    }
    if shift == 149 && k < (1u64 << 23) {
        return sign | (k as u32);
    }
    let exp = shift - 148;
    if exp >= 255 {
        sign | 0x7f80_0000
    } else {
        sign | ((exp as u32) << 23) | ((k as u32) - (1u32 << 23))
    }
}

pub struct NumEvalResult {
    pub dx: BigInt,
    pub dq: BigInt,
    pub old_dot: BigInt,
    pub new_dot: BigInt,
    pub bound: BigInt,
    pub delivered: u32,
    pub interval: Option<[u32; 2]>,
}

pub fn numerical_step_exact(q: &[u32], x: &[u32], big_q: &[u32], big_x: &[u32]) -> Result<NumEvalResult, &'static str> {
    if q.len() != x.len() || q.len() != big_q.len() || q.len() != big_x.len() || q.is_empty() {
        return Err("dimension mismatch");
    }
    let d = q.len();
    let mut dq = BigInt::zero();
    let mut dx = BigInt::zero();
    let mut old_dot = BigInt::zero();
    let mut new_dot = BigInt::zero();
    let mut max_q = BigInt::zero();
    let mut max_x = BigInt::zero();
    let mut max_bq = BigInt::zero();
    let mut max_bx = BigInt::zero();

    for i in 0..d {
        let a = decode_f32_bits(q[i])?;
        let b = decode_f32_bits(x[i])?;
        let c = decode_f32_bits(big_q[i])?;
        let dv = decode_f32_bits(big_x[i])?;

        let aa = a.abs(); if aa.cmp_abs(&max_q) == std::cmp::Ordering::Greater { max_q = aa; }
        let ab = b.abs(); if ab.cmp_abs(&max_x) == std::cmp::Ordering::Greater { max_x = ab; }
        let ac = c.abs(); if ac.cmp_abs(&max_bq) == std::cmp::Ordering::Greater { max_bq = ac; }
        let ad = dv.abs(); if ad.cmp_abs(&max_bx) == std::cmp::Ordering::Greater { max_bx = ad; }

        dq = dq.add(&a.sub(&c).abs());
        dx = dx.add(&b.sub(&dv).abs());
        old_dot = old_dot.add(&a.mul(&b));
        new_dot = new_dot.add(&c.mul(&dv));
    }

    let u = max_q.mul(&dx).add(&max_bx.mul(&dq));
    let v = max_bq.mul(&dx).add(&max_x.mul(&dq));
    let bound = if u.cmp_abs(&v) != std::cmp::Ordering::Greater { u } else { v };

    let actual_drift = new_dot.sub(&old_dot).abs();
    if actual_drift.cmp_abs(&bound) == std::cmp::Ordering::Greater {
        return Err("enclosure violation");
    }

    let lo = round_298_to_f32_bits(&old_dot.sub(&bound));
    let hi = round_298_to_f32_bits(&old_dot.add(&bound));
    let delivered = round_298_to_f32_bits(&new_dot);
    let interval = if !is_finite_f32_bits(lo) || !is_finite_f32_bits(hi) {
        None
    } else {
        Some([lo, hi])
    };

    Ok(NumEvalResult {
        dx,
        dq,
        old_dot,
        new_dot,
        bound,
        delivered,
        interval,
    })
}

#[derive(Clone, Debug)]
pub struct PhaseEReport {
    pub records_checked: usize,
    pub finite_intervals: usize,
    pub overflow_refusals: usize,
    pub cumulative_histories: usize,
    pub net_tighter_count: usize,
    pub path_tighter_count: usize,
    pub ties_count: usize,
    pub mismatches: usize,
    pub named_controls_passed: usize,
    pub named_refusals_verified: usize,
}

impl PhaseEReport {
    pub fn to_json(&self) -> String {
        let mut m = BTreeMap::new();
        m.insert("schema".into(), JsonVal::Str("CHIASMA-BCI02-PHASE-E-RESULT-V05".into()));
        m.insert("records_checked".into(), JsonVal::Int(self.records_checked as i128));
        m.insert("finite_intervals".into(), JsonVal::Int(self.finite_intervals as i128));
        m.insert("overflow_refusals".into(), JsonVal::Int(self.overflow_refusals as i128));
        m.insert("cumulative_histories".into(), JsonVal::Int(self.cumulative_histories as i128));
        m.insert("net_tighter_count".into(), JsonVal::Int(self.net_tighter_count as i128));
        m.insert("path_tighter_count".into(), JsonVal::Int(self.path_tighter_count as i128));
        m.insert("ties_count".into(), JsonVal::Int(self.ties_count as i128));
        m.insert("mismatches".into(), JsonVal::Int(self.mismatches as i128));
        m.insert("named_controls_passed".into(), JsonVal::Int(self.named_controls_passed as i128));
        m.insert("named_refusals_verified".into(), JsonVal::Int(self.named_refusals_verified as i128));
        m.insert(
            "gate_passed".into(),
            JsonVal::Bool(self.mismatches == 0 && self.named_controls_passed >= 7 && self.named_refusals_verified >= 3),
        );
        JsonVal::Obj(m).to_canonical()
    }
}

pub fn run_phase_e(pop_dir: &Path, named_path: &Path) -> Result<PhaseEReport, String> {
    let idx_f = File::open(pop_dir.join("numerical-index.jsonl")).map_err(|e| e.to_string())?;
    let exp_f = File::open(pop_dir.join("numerical-expected.jsonl")).map_err(|e| e.to_string())?;
    let mut bin_f = File::open(pop_dir.join("numerical.bin")).map_err(|e| e.to_string())?;

    let mut idx_lines = BufReader::new(idx_f).lines();
    let mut exp_lines = BufReader::new(exp_f).lines();

    let mut rep = PhaseEReport {
        records_checked: 0,
        finite_intervals: 0,
        overflow_refusals: 0,
        cumulative_histories: 0,
        net_tighter_count: 0,
        path_tighter_count: 0,
        ties_count: 0,
        mismatches: 0,
        named_controls_passed: 0,
        named_refusals_verified: 0,
    };

    let mut raw_buf = Vec::new();
    let mut cur_q0: Vec<u32> = Vec::new();
    let mut cur_x0: Vec<u32> = Vec::new();
    let mut path_acc = BigInt::zero();
    let mut cur_model_key: (usize, usize) = (usize::MAX, usize::MAX);

    while let (Some(il), Some(el)) = (idx_lines.next(), exp_lines.next()) {
        let iv = parse_json(&il.map_err(|e| e.to_string())?)?;
        let ev = parse_json(&el.map_err(|e| e.to_string())?)?;
        let d = iv.get("d").and_then(|v| v.as_usize()).unwrap();
        let kind = iv.get("kind").and_then(|v| v.as_str()).unwrap();
        let model = iv.get("model").and_then(|v| v.as_usize()).unwrap();
        let step = iv.get("step").and_then(|v| v.as_usize()).unwrap();
        let offset = iv.get("offset").and_then(|v| v.as_u64()).unwrap();

        let needed_bytes = d * 16;
        raw_buf.resize(needed_bytes, 0);
        bin_f.seek(SeekFrom::Start(offset)).map_err(|e| e.to_string())?;
        bin_f.read_exact(&mut raw_buf).map_err(|e| e.to_string())?;

        let read_vec = |slice: &[u8]| -> Vec<u32> {
            slice
                .chunks_exact(4)
                .map(|c| u32::from_le_bytes([c[0], c[1], c[2], c[3]]))
                .collect()
        };
        let q = read_vec(&raw_buf[0..d * 4]);
        let x = read_vec(&raw_buf[d * 4..d * 8]);
        let big_q = read_vec(&raw_buf[d * 8..d * 12]);
        let big_x = read_vec(&raw_buf[d * 12..d * 16]);

        let res = numerical_step_exact(&q, &x, &big_q, &big_x).map_err(|e| e.to_string())?;

        if res.dx.to_decimal_string() != ev.get("dx").and_then(|v| v.as_str()).unwrap()
            || res.dq.to_decimal_string() != ev.get("dq").and_then(|v| v.as_str()).unwrap()
            || res.old_dot.to_decimal_string() != ev.get("old").and_then(|v| v.as_str()).unwrap()
            || res.new_dot.to_decimal_string() != ev.get("new").and_then(|v| v.as_str()).unwrap()
            || res.bound.to_decimal_string() != ev.get("bound").and_then(|v| v.as_str()).unwrap()
            || res.delivered != ev.get("delivered").and_then(|v| v.as_u64()).unwrap() as u32
        {
            rep.mismatches += 1;
        }

        match (res.interval, ev.get("interval").unwrap()) {
            (None, JsonVal::Null) => rep.overflow_refusals += 1,
            (Some([lo, hi]), JsonVal::Arr(arr)) => {
                rep.finite_intervals += 1;
                if lo as u64 != arr[0].as_u64().unwrap() || hi as u64 != arr[1].as_u64().unwrap() {
                    rep.mismatches += 1;
                }
            }
            _ => rep.mismatches += 1,
        }

        if kind == "history" {
            if step == 0 || cur_model_key != (d, model) {
                cur_model_key = (d, model);
                cur_q0 = q.clone();
                cur_x0 = x.clone();
                path_acc = BigInt::zero();
            }
            path_acc = path_acc.add(&res.bound);
            let net_res = numerical_step_exact(&cur_q0, &cur_x0, &big_q, &big_x).map_err(|e| e.to_string())?;
            let sel = if path_acc.cmp_abs(&net_res.bound) != std::cmp::Ordering::Greater {
                &path_acc
            } else {
                &net_res.bound
            };
            match net_res.bound.cmp_abs(&path_acc) {
                std::cmp::Ordering::Less => rep.net_tighter_count += 1,
                std::cmp::Ordering::Greater => rep.path_tighter_count += 1,
                std::cmp::Ordering::Equal => rep.ties_count += 1,
            }
            if let Some(cum) = ev.get("cumulative") {
                if path_acc.to_decimal_string() != cum.get("path").and_then(|v| v.as_str()).unwrap()
                    || net_res.bound.to_decimal_string() != cum.get("net").and_then(|v| v.as_str()).unwrap()
                    || sel.to_decimal_string() != cum.get("selected").and_then(|v| v.as_str()).unwrap()
                {
                    rep.mismatches += 1;
                }
            }
            rep.cumulative_histories += 1;
        }

        rep.records_checked += 1;
    }

    // Named controls from named-confirmation-v04.json
    let named_txt = std::fs::read_to_string(named_path).map_err(|e| e.to_string())?;
    let named_val = parse_json(&named_txt)?;
    let num_ctrls = named_val.get("numerical").and_then(|v| v.as_arr()).ok_or("bad named numerical")?;
    for c in num_ctrls {
        match c.get("name").and_then(|v| v.as_str()).unwrap_or("") {
            "simultaneous-movement" => {
                // q=1, x=1 -> Q=2, X=2: old=1, new=4, bound=3 (old two-term bound would have been 2!)
                let r = numerical_step_exact(&[0x3f80_0000], &[0x3f80_0000], &[0x4000_0000], &[0x4000_0000]).unwrap();
                assert_eq!(r.bound, BigInt::from_u64(3).shl(298));
                rep.named_controls_passed += 1;
            }
            "requested-zero-movement" => {
                // 1 + 1e-8f32 rounds in f32 to 1.0 (0x3f800000) -> realized movement 0!
                let x_after = (1.0f32 + 1.0e-8f32).to_bits();
                let r = numerical_step_exact(&[0x3f80_0000], &[0x3f80_0000], &[0x3f80_0000], &[x_after]).unwrap();
                assert!(r.bound.is_zero());
                rep.named_controls_passed += 1;
            }
            "signed-zero" => {
                // +0 (0) vs -0 (0x80000000): raw bits changed, real value & bound == 0!
                assert_ne!(0u32, 0x8000_0000u32);
                let r = numerical_step_exact(&[0], &[0x3f80_0000], &[0x8000_0000], &[0x3f80_0000]).unwrap();
                assert!(r.bound.is_zero());
                rep.named_controls_passed += 1;
            }
            "rounding-jump" => {
                // q=[1, 2^-24, 2^-48], x=[1, 1, 0] -> X=[1, 1, 1]: real_delta=2^-48, delivered_delta=2^-23
                let q = [0x3f80_0000u32, 0x3380_0000, 0x2780_0000];
                let x = [0x3f80_0000u32, 0x3f80_0000, 0];
                let big_x = [0x3f80_0000u32, 0x3f80_0000, 0x3f80_0000];
                let r = numerical_step_exact(&q, &x, &q, &big_x).unwrap();
                assert_eq!(r.new_dot.sub(&r.old_dot), BigInt::from_u64(1).shl(298 - 48));
                assert_eq!(round_298_to_f32_bits(&r.old_dot), 0x3f80_0000);
                assert_eq!(r.delivered, 0x3f80_0001); // 1 + 2^-23!
                rep.named_controls_passed += 1;
            }
            "double-rounding" => {
                // 1 + 2^-24 + 2^-80 -> direct RN32 is 0x3f800001 (whereas via f64 gives 0x3f800000)
                let exact = BigInt::from_u64(1).shl(298)
                    .add(&BigInt::from_u64(1).shl(274))
                    .add(&BigInt::from_u64(1).shl(218));
                assert_eq!(round_298_to_f32_bits(&exact), 0x3f80_0001);
                rep.named_controls_passed += 1;
            }
            "subnormal-midpoint" => {
                // exact 2^-150 -> tie rounds to even (0x00000000)
                let exact = BigInt::from_u64(1).shl(298 - 150);
                assert_eq!(round_298_to_f32_bits(&exact), 0x0000_0000);
                rep.named_controls_passed += 1;
            }
            "overflow-midpoint" => {
                // exact 2^128 - 2^103 -> tie rounds to infinity (0x7f800000)
                let exact = BigInt::from_u64((1u64 << 25) - 1).shl(103 + 298);
                assert_eq!(round_298_to_f32_bits(&exact), 0x7f80_0000);
                rep.named_controls_passed += 1;
            }
            "nonfinite" => {
                assert!(decode_f32_bits(0x7f80_0000).is_err());
                assert!(decode_f32_bits(0x7fc0_0000).is_err());
                rep.named_refusals_verified += 1;
            }
            "endpoint-cancellation" => {
                // q0=[1], x0=[1] -> q1=[1], x1=[2] (step bound 1), then return -> net=0 while path=2
                let r1 = numerical_step_exact(&[0x3f80_0000], &[0x3f80_0000], &[0x3f80_0000], &[0x4000_0000]).unwrap();
                let r2 = numerical_step_exact(&[0x3f80_0000], &[0x4000_0000], &[0x3f80_0000], &[0x3f80_0000]).unwrap();
                let path = r1.bound.add(&r2.bound);
                assert!(!path.is_zero());
                let net = numerical_step_exact(&[0x3f80_0000], &[0x3f80_0000], &[0x3f80_0000], &[0x3f80_0000]).unwrap();
                assert!(net.bound.is_zero());
                rep.named_refusals_verified += 1;
            }
            "wide-enclosure" => {
                // q = 2^127, x = -1.0, Q = 2^127, X = 0.0 -> new = 0 (finite_actual=true), yet old - bound = -2^128 overflows!
                let r_wide = numerical_step_exact(&[0x7f00_0000u32], &[0xbf80_0000u32], &[0x7f00_0000u32], &[0x0000_0000u32]).unwrap();
                assert!(is_finite_f32_bits(r_wide.delivered) && r_wide.interval.is_none());
                rep.named_refusals_verified += 1;
            }
            _ => {}
        }
    }

    Ok(rep)
}
