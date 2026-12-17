//! arc_hybrid_v2_rs: Arc-Hybrid averaged perceptron with Zhang-Nivre (2011) 2nd-order/valency templates & dynamic oracle.
use std::collections::HashMap;
use std::slice::from_raw_parts as sl;
const BL: u64 = 0xFFFF_FFF0;
const SC: f64 = 65536.0;
type Arc = (u16, u16, u16);
fn mix(mut x: u64) -> u64 { x ^= x >> 33; x = x.wrapping_mul(0xff51afd7ed558ccd); x ^= x >> 33; x = x.wrapping_mul(0xc4ceb9fe1a85ec53); x ^ (x >> 33) }
fn h(t: u64, a: u64, b: u64) -> u64 { mix(mix(t.wrapping_mul(0x9E3779B97F4A7C15) ^ a) ^ b.wrapping_mul(0xC2B2AE3D27D4EB4F)) }
fn h3(t: u64, a: u64, b: u64, c: u64) -> u64 { h(h(t, a, b), c, 0x517cc1b727220a95) }
fn bk(n: usize) -> u64 { match n { 0 => 0, 1 => 1, 2 => 2, 3 | 4 => 3, _ => 4 } }
struct S<'a> { w: &'a [u32], p: &'a [u16], h: &'a [i32], r: &'a [u16] }
impl S<'_> {
    fn w(&self, i: i64) -> u64 { if i < 0 || i as usize >= self.w.len() { BL } else { self.w[i as usize] as u64 } }
    fn p(&self, i: i64) -> u64 { if i < 0 || i as usize >= self.w.len() { BL } else { self.p[i as usize] as u64 } }
}
fn child_info(s: &S, arcs: &[Arc], idx: i64) -> (u64, u64, u64, u64, u64, u64, u64, u64) {
    if idx < 0 { return (0, 0, BL, BL, BL, BL, BL, BL); }
    let u = idx as u16;
    let mut lv = 0usize; let mut rv = 0usize;
    let mut l1: Option<(u16, u16)> = None; let mut l2: Option<u16> = None;
    let mut r1: Option<(u16, u16)> = None; let mut r2: Option<u16> = None;
    for &(hh, d, rl) in arcs {
        if hh == u {
            if d < u {
                lv += 1;
                if l1.map_or(true, |x| d < x.0) { l2 = l1.map(|x| x.0); l1 = Some((d, rl)); }
                else if l2.map_or(true, |x| d < x) { l2 = Some(d); }
            } else if d > u {
                rv += 1;
                if r1.map_or(true, |x| d > x.0) { r2 = r1.map(|x| x.0); r1 = Some((d, rl)); }
                else if r2.map_or(true, |x| d > x) { r2 = Some(d); }
            }
        }
    }
    (bk(lv), bk(rv), l1.map_or(BL, |x| s.p(x.0 as i64)), l1.map_or(BL, |x| x.1 as u64),
     r1.map_or(BL, |x| s.p(x.0 as i64)), r1.map_or(BL, |x| x.1 as u64),
     l2.map_or(BL, |x| s.p(x as i64)), r2.map_or(BL, |x| s.p(x as i64)))
}
fn feats(s: &S, st: &[u16], b: usize, arcs: &[Arc], o: &mut Vec<u64>) {
    o.clear();
    let n = s.w.len();
    let ss = &st[st.len().saturating_sub(3)..];
    let s0 = ss.last().map_or(-1, |&x| x as i64);
    let s1 = if ss.len() > 1 { ss[ss.len() - 2] as i64 } else { -1 };
    let s2 = if ss.len() > 2 { ss[ss.len() - 3] as i64 } else { -1 };
    let b0 = if b < n { b as i64 } else { -1 };
    let b1 = if b + 1 < n { (b + 1) as i64 } else { -1 };
    let b2 = if b + 2 < n { (b + 2) as i64 } else { -1 };
    o.push(h(0, 0, 0));
    for (k, &i) in [s0, s1, s2, b0, b1, b2].iter().enumerate() {
        o.push(h(10 + k as u64, s.w(i), 0));
        o.push(h(20 + k as u64, s.p(i), 0));
        o.push(h(30 + k as u64, s.w(i), s.p(i)));
    }
    for (k, &(x, y)) in [(s0, b0), (s1, b0), (s0, b1), (s0, s1), (b0, b1)].iter().enumerate() {
        o.push(h(40 + k as u64, s.w(x), s.w(y)));
        o.push(h(50 + k as u64, s.p(x), s.p(y)));
        o.push(h(60 + k as u64, s.w(x), s.p(y)));
        o.push(h(70 + k as u64, s.p(x), s.w(y)));
    }
    o.push(h3(80, s.p(s0), s.p(s1), s.p(b0)));
    o.push(h3(81, s.p(s0), s.p(b0), s.p(b1)));
    o.push(h3(82, s.p(s2), s.p(s1), s.p(s0)));
    if s0 >= 0 && b0 >= 0 {
        let d = bk((b0 - s0) as usize);
        o.push(h(90, d, 0));
        o.push(h3(91, d, s.p(s0), s.p(b0)));
    }
    let c_s0 = child_info(s, arcs, s0);
    let c_s1 = child_info(s, arcs, s1);
    let c_b0 = child_info(s, arcs, b0);
    for (k, c) in [(0u64, c_s0), (1, c_s1), (2, c_b0)] {
        o.push(h(100 + k * 8, c.0, c.1));
        o.push(h(101 + k * 8, c.2, c.3));
        o.push(h(102 + k * 8, c.4, c.5));
        o.push(h(103 + k * 8, c.6, c.7));
    }
    o.push(h3(130, s.p(s0), s.p(b0), c_s0.2));
    o.push(h3(131, s.p(s0), s.p(b0), c_s0.4));
    o.push(h3(132, s.p(s0), s.p(b0), c_b0.2));
    o.push(h3(133, s.p(s1), s.p(s0), c_s1.4));
    o.push(h3(134, s.p(s1), s.p(s0), c_s0.2));
    o.push(h3(135, s.p(s0), c_s0.0, c_s0.1));
}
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
pub struct M { t: T, r: T, nrel: u32, pair: HashMap<u64, Vec<u16>>, log: Vec<u32>, logging: bool, q: bool, rng: u64 }
fn pk(hp: u64, dp: u64, kind: u32) -> u64 { hp << 20 | dp << 2 | kind as u64 }
impl M {
    fn next_rand(&mut self) -> u64 { let mut x = self.rng; x ^= x << 13; x ^= x >> 7; x ^= x << 17; self.rng = x; x }
    fn rfeats(s: &S, hh: usize, d: usize, kind: u32, f: &[u64]) -> Vec<u64> {
        let mut v = f.to_vec();
        v.extend([h(210, kind as u64, 0), h(211, s.p[hh] as u64, s.p[d] as u64), h(212, s.w[hh] as u64, s.w[d] as u64), h(213, bk(hh.abs_diff(d)), 0)]);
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
    fn dyn_loss(s: &S, st: &[u16], b: usize, act: u32) -> i32 {
        let n = s.w.len();
        let top = *st.last().unwrap() as usize;
        if act == 2 {
            // SH: any k in stack with gold head == b loses its head
            st.iter().filter(|&&k| k != 0 && s.h[k as usize] == b as i32).count() as i32
        } else {
            let hh = if act == 0 { b } else { st[st.len() - 2] as usize };
            let mut loss = 0i32;
            let gh = s.h[top];
            if gh != hh as i32 && ((gh >= b as i32 && (gh as usize) < n) || st[..st.len() - 1].iter().any(|&k| k as i32 == gh)) { loss += 1; }
            for k in b..n { if s.h[k] == top as i32 { loss += 1; } }
            for &k in &st[..st.len() - 1] { if k != 0 && s.h[k as usize] == top as i32 { loss += 1; } }
            loss
        }
    }
    /// Dynamic-oracle training pass; explore_pct in 0..=100 controls when predicted action is followed.
    fn train(&mut self, s: &S, explore_pct: u32) -> i64 {
        let n = s.w.len();
        let (mut st, mut b, mut arcs, mut miss) = (vec![0u16], 1usize, Vec::<Arc>::new(), 0i64);
        let mut f = Vec::new();
        while b < n || st.len() > 1 {
            let top = *st.last().unwrap() as usize;
            let mut valid = Vec::with_capacity(3);
            if b < n && top != 0 { valid.push(0u32); }
            if st.len() > 1 { valid.push(1); }
            if b < n { valid.push(2); }
            let gold = *valid.iter().min_by_key(|&&a| (Self::dyn_loss(s, &st, b, a), a)).unwrap();
            feats(s, &st, b, &arcs, &mut f);
            let pred = valid.iter().map(|&l| (self.t.raw(&f, l), l)).max().unwrap().1;
            if pred != gold { miss += 1; }
            self.t.update(&f, gold, pred);
            self.lg(0, gold, pred);
            let take = if explore_pct > 0 && (self.next_rand() % 100) < explore_pct as u64 { pred } else { gold };
            if take == 0 || take == 1 {
                let hh = if take == 0 { b } else { st[st.len() - 2] as usize };
                let d = top;
                let rf = Self::rfeats(s, hh, d, take, &f);
                let lab = s.r[d] as u32;
                let rp = (0..self.nrel).map(|l| (self.r.raw(&rf, l), l)).max().unwrap().1;
                if s.h[d] == hh as i32 { self.r.update(&rf, lab, rp); self.lg(1, lab, rp); }
                arcs.push((hh as u16, d as u16, (if s.h[d] == hh as i32 { lab } else { rp }) as u16));
                st.pop();
            } else { st.push(b as u16); b += 1; }
        }
        miss
    }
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
#[no_mangle] pub extern "C" fn ah_new(bits: u32, nrel: u32) -> *mut M { Box::into_raw(Box::new(M { t: T::new(bits), r: T::new(bits), nrel, pair: HashMap::new(), log: vec![], logging: false, q: false, rng: 0x9e3779b97f4a7c15 })) }
#[no_mangle] pub unsafe extern "C" fn ah_free(m: *mut M) { drop(Box::from_raw(m)); }
#[no_mangle] pub unsafe extern "C" fn ah_mode(m: *mut M, q: u32) { (*m).q = q != 0; }
#[no_mangle] pub unsafe extern "C" fn ah_pairs(m: *mut M, n: usize, keys: *const u32, nl: *const u8, labs: *const u16) {
    for i in 0..n { let k = sl(keys.add(3 * i), 3); (*m).pair.insert(pk(k[0] as u64, k[1] as u64, k[2]), sl(labs.add(6 * i), *nl.add(i) as usize).to_vec()); }
}
#[no_mangle] pub unsafe extern "C" fn ah_log(m: *mut M, on: u32) { (*m).logging = on != 0; }
#[no_mangle] pub unsafe extern "C" fn ah_log_len(m: *mut M) -> usize { (*m).log.len() }
#[no_mangle] pub unsafe extern "C" fn ah_log_get(m: *mut M, out: *mut u32) { out.copy_from_nonoverlapping((*m).log.as_ptr(), (*m).log.len()); }
#[no_mangle] pub unsafe extern "C" fn ah_epoch(m: *mut M, off: *const u32, w: *const u32, p: *const u16, hd: *const i32, r: *const u16, order: *const u32, no: usize, explore_pct: u32) -> i64 {
    let mut miss = 0;
    for &i in sl(order, no) { miss += (*m).train(&sents(off, w, p, hd, r, i as usize), explore_pct); if (*m).t.full || (*m).r.full { return i64::MIN; } }
    miss
}
#[no_mangle] pub unsafe extern "C" fn ah_finalize(m: *mut M) { (*m).t.finalize(); (*m).r.finalize(); }
#[no_mangle] pub unsafe extern "C" fn ah_parse(m: *mut M, ns: usize, off: *const u32, w: *const u32, p: *const u16, beam: usize, oh: *mut i32, orl: *mut u16, orb: *mut u8, meta: *mut f64) {
    for i in 0..ns {
        let s = sents(off, w, p, std::ptr::null(), std::ptr::null(), i);
        let (c, mg, nc, sc, hd, rl, rb) = (*m).parse(&s, beam);
        let a = *off.add(i) as usize;
        if c { for j in 0..hd.len() { *oh.add(a + j) = hd[j]; *orl.add(a + j) = rl[j]; *orb.add(a + j) = rb[j]; } }
        for (k, v) in [c as u8 as f64, mg, nc as f64, sc].into_iter().enumerate() { *meta.add(4 * i + k) = v; }
    }
}
#[no_mangle] pub unsafe extern "C" fn ah_stat(m: *mut M, which: u32) -> u64 {
    let (t, r) = (&(*m).t, &(*m).r);
    match which { 0 => t.w.iter().filter(|&&x| x != 0).count() as u64, 1 => r.w.iter().filter(|&&x| x != 0).count() as u64, 2 => t.avg.iter().filter(|&&x| x != 0.0).count() as u64, 3 => r.avg.iter().filter(|&&x| x != 0.0).count() as u64, 4 => t.used as u64, 5 => r.used as u64, 6 => t.step as u64, _ => r.step as u64 }
}
