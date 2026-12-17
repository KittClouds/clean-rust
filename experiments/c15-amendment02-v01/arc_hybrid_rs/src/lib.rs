//! arc_hybrid_rs: Arc-Hybrid averaged-perceptron inner loop (std only). Integer feature hashing, i32 weights, i64 averaging totals.
use std::collections::HashMap;
use std::slice::from_raw_parts as sl;
const BL: u64 = 0xFFFF_FFF0;
const SC: f64 = 65536.0;
type Arc = (u16, u16, u16);
fn mix(mut x: u64) -> u64 { x ^= x >> 33; x = x.wrapping_mul(0xff51afd7ed558ccd); x ^= x >> 33; x = x.wrapping_mul(0xc4ceb9fe1a85ec53); x ^ (x >> 33) }
fn h(t: u64, a: u64, b: u64) -> u64 { mix(mix(t.wrapping_mul(0x9E3779B97F4A7C15) ^ a) ^ b.wrapping_mul(0xC2B2AE3D27D4EB4F)) }
fn bk(n: usize) -> u64 { match n { 0 => 0, 1 => 1, 2 => 2, 3 | 4 => 3, _ => 4 } }
struct S<'a> { w: &'a [u32], p: &'a [u16], h: &'a [i32], r: &'a [u16] }
impl S<'_> {
    fn w(&self, i: i64) -> u64 { if i < 0 || i as usize >= self.w.len() { BL } else { self.w[i as usize] as u64 } }
    fn p(&self, i: i64) -> u64 { if i < 0 || i as usize >= self.w.len() { BL } else { self.p[i as usize] as u64 } }
}
/// Same template inventory and values as scripts/arc_hybrid.py::features (order irrelevant for integer sums).
fn feats(s: &S, st: &[u16], b: usize, arcs: &[Arc], o: &mut Vec<u64>) {
    o.clear();
    let n = s.w.len();
    let ss = &st[st.len().saturating_sub(3)..];
    let bs: Vec<i64> = (b..n.min(b + 3)).map(|x| x as i64).collect();
    o.push(h(0, 0, 0));
    for (k, &i) in ss.iter().rev().enumerate() { o.push(h(10 + k as u64, s.w(i as i64), 0)); o.push(h(20 + k as u64, s.p(i as i64), 0)); }
    for (k, &i) in bs.iter().enumerate() { o.push(h(30 + k as u64, s.w(i), 0)); o.push(h(40 + k as u64, s.p(i), 0)); }
    let s0 = ss.last().map_or(-1, |&x| x as i64);
    let s1 = if ss.len() > 1 { ss[ss.len() - 2] as i64 } else { -1 };
    let b0 = bs.first().copied().unwrap_or(-1);
    let b1 = bs.get(1).copied().unwrap_or(-1);
    for (k, (x, y)) in [(s0, b0), (s1, b0), (s0, b1)].into_iter().enumerate() { o.push(h(50 + k as u64, s.w(x), s.w(y))); o.push(h(60 + k as u64, s.p(x), s.p(y))); }
    if !ss.is_empty() && !bs.is_empty() { o.push(h(70, bk((bs[0] - s0) as usize), 0)); }
    for (d, &i) in ss.iter().rev().enumerate() {
        let kids: Vec<&Arc> = arcs.iter().filter(|a| a.0 == i).collect();
        let l = kids.iter().find(|a| a.1 < i);
        let r = kids.iter().rev().find(|a| a.1 > i);
        o.push(h(80 + d as u64, bk(kids.len()), 0));
        o.push(h(90 + d as u64, l.map_or(BL, |a| s.p(a.1 as i64)), l.map_or(BL, |a| a.2 as u64)));
        o.push(h(100 + d as u64, r.map_or(BL, |a| s.p(a.1 as i64)), r.map_or(BL, |a| a.2 as u64)));
    }
}
/// Open-addressed table keyed by a 64-bit fingerprint of (feature, label): no slot sharing between distinct keys.
struct T { tag: Vec<u64>, w: Vec<i32>, tot: Vec<i64>, last: Vec<u32>, avg: Vec<f64>, avq: Vec<i32>, mask: usize, step: u32, used: usize, full: bool }
fn key(f: u64, l: u32) -> u64 { mix(f ^ (l as u64 + 1).wrapping_mul(0x9E3779B97F4A7C15)) | 1 }
impl T {
    fn new(bits: u32) -> T { let n = 1usize << bits; T { tag: vec![0; n], w: vec![0; n], tot: vec![0; n], last: vec![0; n], avg: vec![0.0; n], avq: vec![0; n], mask: n - 1, step: 0, used: 0, full: false } }
    fn find(&self, k: u64) -> Option<usize> { let mut i = (k >> 7) as usize & self.mask; loop { let t = self.tag[i]; if t == k { return Some(i); } if t == 0 { return None; } i = (i + 1) & self.mask; } }
    fn claim(&mut self, k: u64) -> usize {
        let mut i = (k >> 7) as usize & self.mask;
        loop { let t = self.tag[i]; if t == k { return i; } if t == 0 { self.tag[i] = k; self.used += 1; if self.used * 10 > self.tag.len() * 7 { self.full = true; } return i; } i = (i + 1) & self.mask; }
    }
    fn raw(&self, f: &[u64], l: u32) -> i64 { f.iter().map(|&x| self.find(key(x, l)).map_or(0, |i| self.w[i] as i64)).sum() }
    /// Averaged score: f64 weights (reference-identical arithmetic) or i32 fixed point (scale 2^16) when q.
    fn avs(&self, f: &[u64], l: u32, q: bool) -> f64 {
        if q { f.iter().map(|&x| self.find(key(x, l)).map_or(0, |i| self.avq[i] as i64)).sum::<i64>() as f64 / SC }
        else { f.iter().map(|&x| self.find(key(x, l)).map_or(0.0, |i| self.avg[i])).sum() }
    }
    fn add(&mut self, k: u64, d: i32) { let i = self.claim(k); self.tot[i] += (self.step - self.last[i]) as i64 * self.w[i] as i64; self.last[i] = self.step; self.w[i] += d; }
    fn update(&mut self, f: &[u64], truth: u32, pred: u32) {
        self.step += 1;
        if truth == pred { return; }
        for &x in f { self.add(key(x, truth), 1); self.add(key(x, pred), -1); }
    }
    fn finalize(&mut self) {
        let st = self.step.max(1) as f64;
        for i in 0..self.w.len() { if self.tag[i] != 0 { let v = ((self.tot[i] + (self.step - self.last[i]) as i64 * self.w[i] as i64) as f64) / st; self.avg[i] = v; self.avq[i] = (v * SC).round() as i32; } }
    }
}
#[derive(Clone)]
struct St { st: Vec<u16>, b: usize, arcs: Vec<Arc>, sc: f64 }
pub struct M { t: T, r: T, nrel: u32, pair: HashMap<u64, Vec<u16>>, log: Vec<u32>, logging: bool, q: bool }
fn pk(hp: u64, dp: u64, kind: u32) -> u64 { hp << 20 | dp << 2 | kind as u64 }
impl M {
    fn rfeats(s: &S, hh: usize, d: usize, kind: u32, f: &[u64]) -> Vec<u64> {
        let mut v = f.to_vec();
        v.extend([h(110, kind as u64, 0), h(111, s.p[hh] as u64, s.p[d] as u64), h(112, s.w[hh] as u64, s.w[d] as u64), h(113, bk(hh.abs_diff(d)), 0)]);
        v
    }
    fn label(&self, s: &S, hh: usize, d: usize, kind: u32, f: &[u64]) -> (u16, f64) {
        let rf = Self::rfeats(s, hh, d, kind, f);
        let all: Vec<u16>;
        let labs: &[u16] = match self.pair.get(&pk(s.p[hh] as u64, s.p[d] as u64, kind)) { Some(v) if !v.is_empty() => v, _ => { all = (0..self.nrel as u16).collect(); &all } };
        let mut best = (labs[0], self.r.avs(&rf, labs[0] as u32, self.q));
        for &l in &labs[1..] { let v = self.r.avs(&rf, l as u32, self.q); if v > best.1 || (v == best.1 && l > best.0) { best = (l, v); } }
        best
    }
    fn lg(&mut self, k: u32, a: u32, b: u32) { if self.logging { self.log.push(k << 30 | a << 15 | b); } }
    /// Static-oracle training pass over one sentence; Err(()) when the oracle reaches an invalid terminal action.
    fn train(&mut self, s: &S) -> Result<i64, ()> {
        let n = s.w.len();
        let (mut st, mut b, mut arcs, mut att, mut miss) = (vec![0u16], 1usize, Vec::<Arc>::new(), vec![false; n], 0i64);
        let mut ch = vec![vec![]; n];
        for c in 1..n { if s.h[c] >= 0 && (s.h[c] as usize) < n { ch[s.h[c] as usize].push(c); } }
        let mut f = Vec::new();
        while b < n || st.len() > 1 {
            let top = *st.last().unwrap() as usize;
            let (gold, hh, d) = if b < n && top != 0 && s.h[top] == b as i32 && ch[top].iter().all(|&x| att[x]) { (0u32, b, top) }
                else if st.len() > 1 && s.h[top] == st[st.len() - 2] as i32 && ch[top].iter().all(|&x| att[x]) { (1, st[st.len() - 2] as usize, top) }
                else if b < n { (2, 0, 0) } else { return Err(()); };
            feats(s, &st, b, &arcs, &mut f);
            let mut valid = vec![];
            if b < n { valid.push(2u32); }
            if b < n && top != 0 { valid.push(0); }
            if st.len() > 1 { valid.push(1); }
            let pred = valid.iter().map(|&l| (self.t.raw(&f, l), l)).max().unwrap().1;
            if pred != gold { miss += 1; }
            self.t.update(&f, gold, pred);
            self.lg(0, gold, pred);
            if gold == 2 { st.push(b as u16); b += 1; } else {
                let rf = Self::rfeats(s, hh, d, gold, &f);
                let lab = s.r[d] as u32;
                let rp = (0..self.nrel).map(|l| (self.r.raw(&rf, l), l)).max().unwrap().1;
                self.r.update(&rf, lab, rp);
                self.lg(1, lab, rp);
                arcs.push((hh as u16, d as u16, lab as u16));
                att[d] = true;
                st.pop();
            }
        }
        Ok(miss)
    }
    /// Beam parse -> (complete, margin, n_complete, score, heads, rels, robust flags).
    fn parse(&self, s: &S, beam: usize) -> (bool, f64, usize, f64, Vec<i32>, Vec<u16>, Vec<u8>) {
        let n = s.w.len();
        let q = self.q;
        let mut bm = vec![St { st: vec![0], b: 1, arcs: vec![], sc: 0.0 }];
        let mut f = Vec::new();
        for _ in 0..2 * n.saturating_sub(1) + 1 {
            let mut ex: Vec<St> = vec![];
            for x in &bm {
                if x.b >= n && x.st.len() == 1 { ex.push(x.clone()); continue; }
                feats(s, &x.st, x.b, &x.arcs, &mut f);
                if x.b < n { let mut y = x.clone(); y.st.push(x.b as u16); y.b += 1; y.sc = x.sc + self.t.avs(&f, 2, q); ex.push(y); }
                if x.b < n && *x.st.last().unwrap() != 0 {
                    let d = *x.st.last().unwrap() as usize;
                    let (lab, rs) = self.label(s, x.b, d, 0, &f);
                    let mut y = x.clone(); y.st.pop(); y.arcs.push((x.b as u16, d as u16, lab)); y.sc = x.sc + self.t.avs(&f, 0, q) + rs; ex.push(y);
                }
                if x.st.len() > 1 {
                    let (hh, d) = (x.st[x.st.len() - 2] as usize, x.st[x.st.len() - 1] as usize);
                    let (lab, rs) = self.label(s, hh, d, 1, &f);
                    let mut y = x.clone(); y.st.pop(); y.arcs.push((hh as u16, d as u16, lab)); y.sc = x.sc + self.t.avs(&f, 1, q) + rs; ex.push(y);
                }
            }
            ex.sort_by(|a, c| c.sc.partial_cmp(&a.sc).unwrap().then(c.arcs.len().cmp(&a.arcs.len())).then(c.st.cmp(&a.st)).then(c.b.cmp(&a.b)));
            ex.truncate(beam);
            bm = ex;
            if bm.is_empty() { break; }
        }
        let mut cp: Vec<&St> = bm.iter().filter(|x| x.b == n && x.st == [0] && x.arcs.len() == n - 1).collect();
        if cp.is_empty() { return (false, f64::NAN, 0, f64::NAN, vec![], vec![], vec![]); }
        cp.sort_by(|a, c| c.sc.partial_cmp(&a.sc).unwrap());
        let margin = if cp.len() > 1 { cp[0].sc - cp[1].sc } else { f64::NAN };
        let (mut hd, mut rl, mut rb) = (vec![-1; n], vec![0u16; n], vec![0u8; n]);
        for &(a, d, l) in &cp[0].arcs { hd[d as usize] = a as i32; rl[d as usize] = l; rb[d as usize] = cp.iter().all(|x| x.arcs.contains(&(a, d, l))) as u8; }
        (true, margin, cp.len(), cp[0].sc, hd, rl, rb)
    }
}
unsafe fn sents<'a>(off: *const u32, w: *const u32, p: *const u16, hd: *const i32, r: *const u16, i: usize) -> S<'a> {
    let (a, z) = (*off.add(i) as usize, *off.add(i + 1) as usize);
    S { w: sl(w.add(a), z - a), p: sl(p.add(a), z - a), h: if hd.is_null() { &[] } else { sl(hd.add(a), z - a) }, r: if r.is_null() { &[] } else { sl(r.add(a), z - a) } }
}
#[no_mangle] pub extern "C" fn ah_new(bits: u32, nrel: u32) -> *mut M { Box::into_raw(Box::new(M { t: T::new(bits), r: T::new(bits), nrel, pair: HashMap::new(), log: vec![], logging: false, q: false })) }
#[no_mangle] pub unsafe extern "C" fn ah_mode(m: *mut M, q: u32) { (*m).q = q != 0; }
#[no_mangle] pub unsafe extern "C" fn ah_free(m: *mut M) { drop(Box::from_raw(m)); }
#[no_mangle] pub unsafe extern "C" fn ah_pairs(m: *mut M, n: usize, keys: *const u32, nl: *const u8, labs: *const u16) {
    for i in 0..n { let k = sl(keys.add(3 * i), 3); (*m).pair.insert(pk(k[0] as u64, k[1] as u64, k[2]), sl(labs.add(6 * i), *nl.add(i) as usize).to_vec()); }
}
#[no_mangle] pub unsafe extern "C" fn ah_log(m: *mut M, on: u32) { (*m).logging = on != 0; }
#[no_mangle] pub unsafe extern "C" fn ah_log_len(m: *mut M) -> usize { (*m).log.len() }
#[no_mangle] pub unsafe extern "C" fn ah_log_get(m: *mut M, out: *mut u32) { out.copy_from_nonoverlapping((*m).log.as_ptr(), (*m).log.len()); }
/// One epoch in the given order; returns transition mistakes, or -(sentence index + 1) on oracle failure.
#[no_mangle] pub unsafe extern "C" fn ah_epoch(m: *mut M, off: *const u32, w: *const u32, p: *const u16, hd: *const i32, r: *const u16, order: *const u32, no: usize) -> i64 {
    let mut miss = 0;
    for &i in sl(order, no) { match (*m).train(&sents(off, w, p, hd, r, i as usize)) { Ok(x) => miss += x, Err(()) => return -(i as i64 + 1) } if (*m).t.full || (*m).r.full { return i64::MIN; } }
    miss
}
#[no_mangle] pub unsafe extern "C" fn ah_finalize(m: *mut M) { (*m).t.finalize(); (*m).r.finalize(); }
/// meta per sentence: [complete, margin, n_complete, score]
#[no_mangle] pub unsafe extern "C" fn ah_parse(m: *mut M, ns: usize, off: *const u32, w: *const u32, p: *const u16, beam: usize, oh: *mut i32, orl: *mut u16, orb: *mut u8, meta: *mut f64) {
    for i in 0..ns {
        let s = sents(off, w, p, std::ptr::null(), std::ptr::null(), i);
        let (c, mg, nc, sc, hd, rl, rb) = (*m).parse(&s, beam);
        let a = *off.add(i) as usize;
        if c { for j in 0..hd.len() { *oh.add(a + j) = hd[j]; *orl.add(a + j) = rl[j]; *orb.add(a + j) = rb[j]; } }
        for (k, v) in [c as u8 as f64, mg, nc as f64, sc].into_iter().enumerate() { *meta.add(4 * i + k) = v; }
    }
}
/// which: 0 transition raw-nonzero, 1 relation raw-nonzero, 2 transition avg-nonzero, 3 relation avg-nonzero; 4/5 = step counts.
#[no_mangle] pub unsafe extern "C" fn ah_stat(m: *mut M, which: u32) -> u64 {
    let (t, r) = (&(*m).t, &(*m).r);
    match which { 0 => t.w.iter().filter(|&&x| x != 0).count() as u64, 1 => r.w.iter().filter(|&&x| x != 0).count() as u64, 2 => t.avg.iter().filter(|&&x| x != 0.0).count() as u64, 3 => r.avg.iter().filter(|&&x| x != 0.0).count() as u64, 4 => t.used as u64, 5 => r.used as u64, 6 => t.step as u64, _ => r.step as u64 }
}
