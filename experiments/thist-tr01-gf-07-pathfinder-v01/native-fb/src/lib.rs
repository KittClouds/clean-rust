//! S2-3 organs: decision-conditioned semantic acquisition with the actual First Breath codec (phoenix-turboquant-owned,
//! 4-bit, AVX2 kernel), against exact scans and the structural ball.
//! (driver: src/bin/p_fb.rs) usage: p_fb <out.json> <seed> <gf02-tree.json> <gemma-spans.phxe1> <gf01-data-dir> <scratch-dir> <set>
//!
//! Bound (derivation D5'): for unit x and q, X = Rx, Q = Rq, x_hat the decoded codeword, e = x_hat - X:
//!     |t - s| <= |e . X/|X|| + |e| sqrt(1 - s^2)  (+ small normalisation terms),  t = Q . x_hat, s = q . x.
//! The kernel reports t~ with |t~ - t| <= E (u8 lookup-table rounding: 384 * lut_scale * row_scale, plus f32
//! terms), and the f32 rotation differs from the exact one by at most EPS_R in norm (operation count: two
//! rounds of an exact signed permutation and an 8-stage 256-block Hadamard with an exact 1/16 scale).
//! Rows the kernel did not return satisfy t~ <= tau (its kth returned score), which gives one angle floor
//! theta0 for the whole unreturned population: the FB frontier.

use phoenix_turboquant_owned::{
    encode_vectors, write_quantized_artifact_new, ArtifactAuthority, EncodedVectors, SearchExecution, SearchHit, SearchKernel,
    SearchScratch, VerifiedQuantizedIndex,
};
use serde_json::Value;
use std::collections::HashMap;
use thist_gf07::pop::{random_wells, synthetic_query, synthetic_vectors, Field, Pop, Query};
use thist_gf07::real::{read_phxe1, read_tree};
use thist_gf07::route::excluded;
use thist_gf07::search::{self, Ctx, Outcome, TopK, Work};
use thist_gf07::tree::{binary_tree, Tree, NONE};
use thist_gf07::util::{normalize_rows, read_npy_f32, timed, Rng};

pub const DIM: usize = 768;
pub const W: f64 = 3.0;
pub const U32: f64 = f32::EPSILON as f64 / 2.0;
/// f32 rotation error, relative to the input norm (17 roundings across the two rounds, doubled)
pub const EPS_R: f64 = 34.0 * U32;
const BLOCK: usize = 8;

pub fn authority() -> ArtifactAuthority {
    ArtifactAuthority { source_artifact_hash: [1; 32], generation_hash: [2; 32], source_set_hash: [3; 32], model_identity_hash: [4; 32], model_asset_hash: [5; 32], embedding_config_hash: [6; 32] }
}

pub struct Codec {
    pub index: VerifiedQuantizedIndex,
    pub enc: EncodedVectors,
    /// per row: r' (residual norm bound), eta bound, |x_hat|
    pub r: Vec<f64>,
    pub eta: Vec<f64>,
    pub xh: Vec<f64>,
    pub r_max: f64,
    pub eta_max: f64,
    pub scale_max: f64,
    pub xh_max: f64,
    pub cmin: f64,
    pub cmax: f64,
    pub build_s: f64,
}

pub fn decode_row(enc: &EncodedVectors, row: usize, out: &mut [f64]) {
    let groups = DIM / 2;
    let c = enc.codebook.centroids();
    let (block, lane) = (row / BLOCK, row % BLOCK);
    for g in 0..groups {
        let packed = enc.codes[(block * groups + g) * BLOCK + lane];
        out[2 * g] = c[(packed & 0xF) as usize] as f64;
        out[2 * g + 1] = c[(packed >> 4) as usize] as f64;
    }
    let s = enc.scales[row] as f64;
    for v in out.iter_mut() {
        *v *= s;
    }
}

pub fn build_codec(input: &[f32], vecs: &[f32], n: usize, path: &str) -> Codec {
    let ((index, enc), build_s) = timed(|| {
        let _ = std::fs::remove_file(path);
        let ids: Vec<u64> = (1..=n as u64).collect();
        let index = write_quantized_artifact_new(path, authority(), &ids, input, DIM, 4).expect("artifact");
        let enc = encode_vectors(input, n, DIM, 4).expect("encode");
        (index, enc)
    });
    assert_eq!(enc.padded_count % BLOCK, 0);
    let mut r = vec![0.0; n];
    let mut eta = vec![0.0; n];
    let mut xh = vec![0.0; n];
    let mut rot = vec![0f32; DIM];
    let mut scratch = vec![0f32; DIM];
    let mut dec = vec![0f64; DIM];
    for i in 0..n {
        let row = &vecs[i * DIM..(i + 1) * DIM];
        let norm = row.iter().map(|&v| (v as f64) * (v as f64)).sum::<f64>().sqrt();
        let inv = (1.0 / norm) as f32;
        for j in 0..DIM {
            rot[j] = row[j] * inv;
        }
        enc.rotation.apply(&mut rot, &mut scratch);
        decode_row(&enc, i, &mut dec);
        let (mut rr, mut xx, mut ip) = (0.0, 0.0, 0.0);
        for j in 0..DIM {
            let d = dec[j] - rot[j] as f64;
            rr += d * d;
            xx += dec[j] * dec[j];
            ip += dec[j] * rot[j] as f64;
        }
        xh[i] = xx.sqrt();
        // residual against the exact rotation of the stored row: rotation error and normalisation error added
        r[i] = rr.sqrt() + EPS_R + (norm - 1.0).abs() + 1e-7;
        // |e . X/|X||: computed inner product deviation plus what rotation and normalisation errors can move it
        eta[i] = (ip - 1.0).abs() + xh[i] * (EPS_R + (norm - 1.0).abs() + 1e-7) * 2.0 + 1e-7;
    }
    let c = enc.codebook.centroids();
    let fold = |v: &[f64]| v.iter().cloned().fold(0.0, f64::max);
    Codec {
        r_max: fold(&r),
        eta_max: fold(&eta),
        xh_max: fold(&xh),
        scale_max: enc.scales.iter().map(|&s| s as f64).fold(0.0, f64::max),
        cmin: c.iter().map(|&x| x as f64).fold(f64::INFINITY, f64::min),
        cmax: c.iter().map(|&x| x as f64).fold(f64::NEG_INFINITY, f64::max),
        index,
        enc,
        r,
        eta,
        xh,
        build_s,
    }
}

impl Codec {
    /// kernel score error bound for this query, as a multiple of the row scale (E0), from the rotated query
    pub fn e0(&self, q: &[f32]) -> f64 {
        let mut rq = q.to_vec();
        let mut sc = vec![0f32; DIM];
        self.enc.rotation.apply(&mut rq, &mut sc);
        let amax = rq.iter().map(|x| x.abs() as f64).fold(0.0, f64::max);
        let asum: f64 = rq.iter().map(|x| x.abs() as f64).sum();
        let cabs = self.cmax.abs().max(self.cmin.abs());
        let lut_scale = amax * (self.cmax - self.cmin) / 127.0 * (1.0 + 8.0 * U32);
        let gamma = |n: f64| n * U32 / (1.0 - n * U32);
        // 768 rounded LUT entries (<= scale/2 each) + products/bias accumulation + final f32 combination
        384.0 * lut_scale + 4.0 * gamma(800.0) * asum * cabs + 8.0 * U32 * (asum * cabs + 768.0 * 127.0 * lut_scale)
    }

    /// s interval from a kernel score interval [tl, th] and per-row r', eta
    pub fn s_bounds(tl: f64, th: f64, r: f64, eta: f64) -> (f64, f64) {
        // |t - s| <= eta + r sqrt(1 - s^2) + 1e-3 r   (the last term covers |Q|, |X| != 1, derivation D5')
        let eta = eta + 1e-3 * r;
        let (tl, th) = ((tl - eta).max(-1.0 - r), (th + eta).min(1.0 + r));
        let k = 1.0 + r * r;
        let lo = (tl - r * (k - tl * tl).max(0.0).sqrt()) / k;
        let hi = (th + r * (k - th * th).max(0.0).sqrt()) / k;
        (lo.max(-1.0), hi.min(1.0))
    }
}

pub fn theta_floor(s_hi: f64) -> f64 {
    (s_hi.clamp(-1.0, 1.0).acos() - 1e-12).max(0.0)
}

pub struct Spec {
    pub name: String,
    pub t: Tree,
    pub pop: Pop,
    pub codec: Codec,
    pub wells: Vec<(u32, f64)>,
    pub queries: Vec<Query>,
    pub live: Option<Vec<(VerifiedQuantizedIndex, usize)>>,
}

/// kernel top-k on our artifact
pub fn kernel(c: &Codec, q: &[f32], k: usize, sc: &mut SearchScratch, out: &mut Vec<SearchHit>) {
    c.index.prepare_query(q, sc).unwrap();
    c.index.search_prepared_with_execution_into(k.min(c.index.len()), SearchKernel::Auto, SearchExecution::Serial, sc, out).unwrap();
}

/// FB frontier search: kernel top-kp acquires incumbents; unreturned rows share one certified angle floor.
pub fn fb_frontier(s: &Spec, f: &Field, q: &Query, kp: usize, sc: &mut SearchScratch, hits: &mut Vec<SearchHit>, w: &mut Work, stat: &mut (u64, u64)) -> Outcome {
    let (t, pop) = (&s.t, &s.pop);
    let cx = Ctx::new(t, pop, f, q, w);
    let n = pop.len();
    kernel(&s.codec, &q.u, kp, sc, hits);
    let dp = t.sssp(q.p);
    w.visits += t.n as u64;
    let mut acquired = vec![false; n];
    let mut top = TopK::new(q.k, pop.n_ident);
    let mut tau = f64::INFINITY;
    for h in hits.iter() {
        acquired[h.row] = true;
        tau = tau.min(h.score as f64);
        if q.admits(h.row) {
            let th = cx.theta(h.row, w);
            let v = cx.exact(h.row, dp[pop.node[h.row] as usize], th, w);
            top.offer(v, pop.ident[h.row], h.row as u32);
        }
    }
    let theta0 = if hits.len() >= n {
        std::f64::consts::PI
    } else {
        let e = s.codec.e0(&q.u) * s.codec.scale_max + EPS_R * s.codec.xh_max;
        let (_, hi) = Codec::s_bounds(tau, tau + e, s.codec.r_max, s.codec.eta_max);
        theta_floor(hi)
    };
    let mut heap = std::collections::BinaryHeap::new();
    let mut floor = f64::INFINITY;
    for o in 0..n {
        if !acquired[o] && q.admits(o) {
            let lb = cx.relaxed(dp[pop.node[o] as usize], theta0, w);
            if excluded(lb, top.u()) {
                floor = floor.min(lb);
                stat.0 += 1;
            } else {
                heap.push(std::cmp::Reverse((Ord64(lb), o as u32)));
            }
        }
    }
    while let Some(std::cmp::Reverse((Ord64(lb), o))) = heap.pop() {
        w.pops += 1;
        if excluded(lb, top.u()) {
            floor = floor.min(lb);
            stat.0 += 1 + heap.len() as u64;
            break;
        }
        let o = o as usize;
        let d = dp[pop.node[o] as usize];
        let th = cx.theta(o, w);
        stat.1 += 1;
        let l1 = cx.relaxed(d, th, w);
        if excluded(l1, top.u()) {
            floor = floor.min(l1);
            continue;
        }
        let v = cx.exact(o, d, th, w);
        top.offer(v, pop.ident[o], o as u32);
    }
    let fl = floor.min(top.outside_min());
    Outcome { ranking: top.items, floor: fl }
}

/// FB two-stream fusion: the First Breath top-kp is a certified semantic stream prefix (unreturned rows share
/// the floor theta0); a best-first structural stream supplies the other; stop when F(d0, m*, theta0) is excluded.
pub fn fb_ta(s: &Spec, f: &Field, q: &Query, kp: usize, sc: &mut SearchScratch, hits: &mut Vec<SearchHit>, w: &mut Work) -> Outcome {
    kernel(&s.codec, &q.u, kp, sc, hits);
    let n = s.pop.len();
    let mut tau = f64::INFINITY;
    let mut pre = Vec::with_capacity(hits.len());
    for h in hits.iter() {
        tau = tau.min(h.score as f64);
        w.dots += 1;
        pre.push((h.row as u32, thist_gf07::util::angle(&q.u, s.pop.row(h.row))));
    }
    let theta0 = if hits.len() >= n {
        std::f64::consts::PI
    } else {
        let e = s.codec.e0(&q.u) * s.codec.scale_max + EPS_R * s.codec.xh_max;
        theta_floor(Codec::s_bounds(tau, tau + e, s.codec.r_max, s.codec.eta_max).1)
    };
    search::ball_inc_with(&s.t, &s.pop, f, q, theta0, &pre, w)
}

/// approximate: FB top-kp, exact rerank by the warped objective, no exclusion evidence
pub fn fb_approx(s: &Spec, f: &Field, q: &Query, kp: usize, sc: &mut SearchScratch, hits: &mut Vec<SearchHit>, w: &mut Work) -> Outcome {
    let cx = Ctx::new(&s.t, &s.pop, f, q, w);
    kernel(&s.codec, &q.u, kp, sc, hits);
    let mut top = TopK::new(q.k, s.pop.n_ident);
    for h in hits.iter() {
        if q.admits(h.row) {
            let th = cx.theta(h.row, w);
            w.route_tests += 1;
            let d = s.t.dist(q.p, s.pop.node[h.row]);
            top.offer(cx.exact(h.row, d, th, w), s.pop.ident[h.row], h.row as u32);
        }
    }
    Outcome { ranking: top.items, floor: f64::NAN }
}

#[derive(PartialEq, PartialOrd, Clone, Copy)]
pub struct Ord64(f64);
impl Eq for Ord64 {}
impl Ord for Ord64 {
    fn cmp(&self, o: &Self) -> std::cmp::Ordering {
        self.0.total_cmp(&o.0)
    }
}

pub fn gf02(tree: &str, page: &str, n_wells: usize, nq: usize, scratch: &str, seed: u64) -> Spec {
    let rt = read_tree(tree);
    let pg = read_phxe1(page);
    let row_of: HashMap<u64, usize> = pg.ids.iter().enumerate().map(|(i, &id)| (id, i)).collect();
    let mut vecs = vec![];
    let (mut node, mut ident) = (vec![], vec![]);
    let mut keys: HashMap<String, u32> = HashMap::new();
    for (nid, v, _, sha) in &rt.members {
        let r = row_of[nid];
        vecs.extend_from_slice(&pg.vecs[r * DIM..(r + 1) * DIM]);
        node.push(*v);
        let next = keys.len() as u32;
        ident.push(*keys.entry(sha.clone()).or_insert(next));
    }
    normalize_rows(&mut vecs, DIM);
    let n = node.len();
    let codec = build_codec(&vecs.clone(), &vecs, n, &format!("{scratch}/gf02-w{n_wells}.phxq1"));
    let t = rt.tree;
    let pop = Pop::new(DIM, vecs, node, ident, t.n);
    let mut rng = Rng::new(seed);
    let wells = random_wells(&t, n_wells, 0.25, 2.8, Some((t.preorder[0], 0.25)), &mut rng);
    let queries = (0..nq)
        .map(|_| {
            let s = rng.below(pop.len());
            let me = pop.ident[s];
            Query { p: pop.node[s], u: pop.row(s).to_vec(), k: 10, scope: Some((0..pop.len()).map(|o| pop.ident[o] != me).collect()) }
        })
        .collect();
    Spec { name: format!("gf02-span-w{n_wells}"), t, pop, codec, wells, queries, live: None }
}

/// FOX (First Breath foxglove, 15,932 rows, 576 resources): membership tree ROOT -> resource -> row; identity
/// = resource. Queries: development title queries; anchor recruited from the First Breath top hit.
pub fn fox(gf01: &str, n_wells: usize, nq: usize, scratch: &str, seed: u64) -> Spec {
    let mut vecs = vec![];
    let mut res: Vec<String> = vec![];
    for g in ["A", "B", "C", "D", "E", "F", "G", "H"] {
        vecs.extend(read_npy_f32(&format!("{gf01}/foxglove-{g}.vectors.npy")));
        let id: Value = serde_json::from_slice(&std::fs::read(format!("{gf01}/foxglove-{g}.identity.json")).unwrap()).unwrap();
        res.extend(id.as_array().unwrap().iter().map(|r| r["resource_id"].as_str().unwrap().to_owned()));
    }
    let raw = vecs.clone();
    normalize_rows(&mut vecs, DIM);
    let n = res.len();
    let mut names: Vec<String> = res.clone();
    names.sort();
    names.dedup();
    let rid: HashMap<&str, u32> = names.iter().enumerate().map(|(i, s)| (s.as_str(), i as u32)).collect();
    // nodes: 0 root, 1..=R resources, R+1.. rows
    let nr = names.len();
    let mut parent = vec![NONE; 1 + nr + n];
    let mut wt = vec![0u32; 1 + nr + n];
    for i in 0..nr {
        parent[1 + i] = 0;
        wt[1 + i] = 1;
    }
    for (o, r) in res.iter().enumerate() {
        parent[1 + nr + o] = 1 + rid[r.as_str()];
        wt[1 + nr + o] = 1;
    }
    let t = Tree::new(parent, wt);
    let node: Vec<u32> = (0..n).map(|o| (1 + nr + o) as u32).collect();
    let ident: Vec<u32> = res.iter().map(|r| rid[r.as_str()]).collect();
    let codec = build_codec(&raw, &vecs, n, &format!("{scratch}/fox-w{n_wells}.phxq1"));
    // live First Breath payloads, for an identity check against our encoding
    let offs: Vec<usize> = serde_json::from_slice::<Vec<usize>>(&std::fs::read(format!("{gf01}/export/FOX/fb/offsets.json")).unwrap()).unwrap();
    let live = (0..8)
        .map(|g| (VerifiedQuantizedIndex::open_owned_bytes(&std::fs::read(format!("{gf01}/export/FOX/fb/g{g}.phxq1")).unwrap(), None).expect("live"), offs[g]))
        .collect();
    let pop = Pop::new(DIM, vecs, node.clone(), ident, t.n);
    let qmeta: Value = serde_json::from_slice(&std::fs::read(format!("{gf01}/queries.json")).unwrap()).unwrap();
    let qall: Vec<f32> = std::fs::read(format!("{gf01}/queries.query-role.f32")).unwrap().chunks_exact(4).map(|c| f32::from_le_bytes(c.try_into().unwrap())).collect();
    // development split only; held-out rows are never read into a vector
    let picks: Vec<usize> = qmeta.as_array().unwrap().iter().enumerate().filter(|(_, q)| q["split"] == "dev" && q["population"] == "foxglove").map(|(i, _)| i).take(nq).collect();
    let mut sc = SearchScratch::new(DIM, 1);
    let mut hits = vec![];
    let queries = picks
        .iter()
        .map(|&i| {
            let mut u = qall[i * DIM..(i + 1) * DIM].to_vec();
            normalize_rows(&mut u, DIM);
            kernel(&codec, &u, 1, &mut sc, &mut hits);
            Query { p: node[hits[0].row], u, k: 10, scope: None }
        })
        .collect();
    let mut rng = Rng::new(seed);
    let wells = random_wells(&t, n_wells, 0.25, 2.8, Some((0, 0.25)), &mut rng);
    Spec { name: format!("fox-resource-w{n_wells}"), t, pop, codec, wells, queries, live: Some(live) }
}

pub fn synthetic(kind: &str, nq: usize, scratch: &str, seed: u64) -> Spec {
    let mut rng = Rng::new(seed);
    let t = binary_tree(8191);
    let (vecs, centres, labels) = synthetic_vectors(8191, DIM, kind, &mut rng);
    let codec = build_codec(&vecs.clone(), &vecs, 8191, &format!("{scratch}/bin8191-{kind}.phxq1"));
    let pop = Pop::new(DIM, vecs, (0..8191).collect(), (0..8191).collect(), 8191);
    let wells = random_wells(&t, 32, 0.25, 2.8, Some((0, 0.25)), &mut rng);
    let queries = (0..nq)
        .map(|_| {
            let p = rng.below(8191) as u32;
            Query { p, u: synthetic_query(DIM, kind, &centres, labels[p as usize] as usize, &mut rng), k: 10, scope: None }
        })
        .collect();
    Spec { name: format!("bin8191-{kind}-w32"), t, pop, codec, wells, queries, live: None }
}

