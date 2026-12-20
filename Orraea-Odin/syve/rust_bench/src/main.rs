// Isolated offline Rust GenesisV11 BM25F comparator (exact canonical.rs:483-560 math + structures).

use std::collections::{BinaryHeap, HashMap};
use std::cmp::Ordering;
use std::env;
use std::time::Instant;

const MAX_FIELDS: usize = 4;

#[derive(Clone, Copy)]
struct CodePosting {
    doc_id: u32,
    tf: [u16; MAX_FIELDS],
}

struct DocSlot {
    acl_mask: u64,
    weighted_dl: f32,
}

struct TermList {
    postings: Vec<CodePosting>,
}

struct GenQuery {
    terms: [u32; 32],
    n_terms: usize,
    k: usize,
    acl_mask: u64,
}

#[derive(Clone, Copy, PartialEq)]
struct TopKItem {
    doc_id: u32,
    score: f64,
}

impl Eq for TopKItem {}

impl Ord for TopKItem {
    fn cmp(&self, other: &Self) -> Ordering {
        // Min-heap puts smallest score (or larger doc_id on tie) at root via BinaryHeap reverse logic
        // Wait: in std BinaryHeap (max-heap), putting WORST at peek means self > other when self.score < other.score!
        other
            .score
            .total_cmp(&self.score)
            .then_with(|| self.doc_id.cmp(&other.doc_id))
    }
}

impl PartialOrd for TopKItem {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

#[inline(always)]
fn xorshift64(s: &mut u64) -> u64 {
    let mut x = *s;
    x ^= x << 13;
    x ^= x >> 7;
    x ^= x << 17;
    *s = x;
    x
}

fn generate_shared_corpus(n_docs: usize) -> (Vec<DocSlot>, Vec<TermList>, Vec<GenQuery>, f32) {
    const N_TERMS: usize = 2048;
    let weights = [4.0f32, 2.0f32, 1.5f32, 1.0f32];
    let mut slots = Vec::with_capacity(n_docs);
    let mut rng: u64 = 0xCAFE_BABE_1234_5678;
    let mut sum_wdl: f64 = 0.0;

    for i in 0..n_docs {
        let mut acl: u64 = 0x8000_0000_0000_0000;
        if i % 100 == 0 { acl |= 0x01; }
        if i % 10 == 0 { acl |= 0x02; }
        let fl = [
            1 + (xorshift64(&mut rng) % 4) as u32,
            4 + (xorshift64(&mut rng) % 16) as u32,
            3 + (xorshift64(&mut rng) % 10) as u32,
            40 + (xorshift64(&mut rng) % 2400) as u32,
        ];
        let mut wdl = 0.0f64;
        for f in 0..MAX_FIELDS {
            wdl += (fl[f] as f64) * (weights[f] as f64);
        }
        sum_wdl += wdl;
        slots.push(DocSlot {
            acl_mask: acl,
            weighted_dl: wdl as f32,
        });
    }
    let avg_dl = (sum_wdl / (n_docs.max(1) as f64)).max(1.0) as f32;

    let mut post_counts = vec![0usize; N_TERMS];
    for ti in 0..N_TERMS {
        post_counts[ti] = if ti < 8 {
            64.max(n_docs / 4)
        } else if ti < 64 {
            32.max(n_docs / 16)
        } else if ti < 256 {
            16.max(n_docs / 64)
        } else {
            4.max(n_docs.min(4 + (n_docs / (16 + ti))))
        };
    }

    let mut terms = Vec::with_capacity(N_TERMS);
    let n_u64 = n_docs as u64;
    for ti in 0..N_TERMS {
        let df_t = post_counts[ti];
        let stride = 1.max(n_u64 / (df_t as u64));
        let mut cur = ((ti * 1315423911) % 1.max(n_docs)) as u64;
        let mut postings = Vec::with_capacity(df_t);
        for _ in 0..df_t {
            let did = (cur % n_u64) as u32;
            let r = xorshift64(&mut rng);
            let tf = [
                if (r & 7) == 0 { 1 } else { 0 },
                if ((r >> 5) & 3) == 0 { ((r >> 3) & 3) as u16 } else { 0 },
                if ((r >> 7) & 7) == 0 { 1 } else { 0 },
                (1 + ((r >> 10) % 6)) as u16,
            ];
            postings.push(CodePosting { doc_id: did, tf });
            cur += stride + (xorshift64(&mut rng) % 1.max(stride / 2 + 1));
        }
        terms.push(TermList { postings });
    }

    const N_Q: usize = 160;
    let mut queries = Vec::with_capacity(N_Q);
    for qi in 0..N_Q {
        let bucket = qi / 32;
        let mut gq = GenQuery {
            terms: [0u32; 32],
            n_terms: 0,
            k: 10,
            acl_mask: 0x8000_0000_0000_0000,
        };
        match bucket {
            0 => { gq.n_terms = 2 + (qi % 3); gq.k = 10; }
            1 => { gq.n_terms = 5 + (qi % 8); gq.k = 10; }
            2 => { gq.n_terms = 5 + (qi % 8); gq.k = 100; }
            3 => { gq.n_terms = 16 + (qi % 17); gq.k = 100; }
            _ => { gq.n_terms = 4 + (qi % 5); gq.k = 10; gq.acl_mask = 0x01; }
        }
        for ti in 0..gq.n_terms {
            if bucket == 3 && ti < 2 {
                gq.terms[ti] = ((qi + ti) % 8) as u32;
            } else {
                gq.terms[ti] = (8 + (xorshift64(&mut rng) % ((N_TERMS - 8) as u64))) as u32;
            }
        }
        queries.push(gq);
    }
    (slots, terms, queries, avg_dl)
}

fn search_genesis_bm25f(
    slots: &[DocSlot],
    terms: &[TermList],
    avg_dl: f32,
    q: &GenQuery,
    weights: [f32; MAX_FIELDS],
    out: &mut Vec<TopKItem>,
) {
    out.clear();
    let n_docs = slots.len().max(1) as f64;
    let k1 = 1.2f32;
    let b = 0.75f32;

    // Exact canonical.rs:486-530 algorithm: HashMap<u32, f64> over RawExact slices + post-hoc ACL + BinaryHeap
    let mut slices: Vec<(&[CodePosting], f32)> = Vec::with_capacity(q.n_terms);
    for &tid in &q.terms[..q.n_terms] {
        let tl = &terms[tid as usize];
        if tl.postings.is_empty() { continue; }
        let df = tl.postings.len() as f64;
        let idf = (((n_docs - df + 0.5) / (df + 0.5)) + 1.0).ln() as f32;
        slices.push((tl.postings.as_slice(), idf));
    }
    slices.sort_by_key(|(s, _)| s.len());
    if slices.is_empty() { return; }

    let mut scores: HashMap<u32, f64> = HashMap::new();
    for (slice, idf) in slices {
        for p in slice {
            let slot = &slots[p.doc_id as usize];
            if (slot.acl_mask & q.acl_mask) == 0 {
                continue;
            }
            let tf_pseudo = (p.tf[0] as f32) * weights[0]
                + (p.tf[1] as f32) * weights[1]
                + (p.tf[2] as f32) * weights[2]
                + (p.tf[3] as f32) * weights[3];
            let denom = tf_pseudo + k1 * (1.0 - b + b * (slot.weighted_dl / avg_dl));
            let bm25 = (idf as f64) * ((tf_pseudo * (k1 + 1.0)) / denom) as f64;
            let e = scores.entry(p.doc_id).or_insert(0.0);
            *e += bm25;
        }
    }

    let k = q.k.max(1);
    let mut heap: BinaryHeap<TopKItem> = BinaryHeap::with_capacity(k + 1);
    for (&did, &sc) in &scores {
        let item = TopKItem { doc_id: did, score: sc };
        if heap.len() < k {
            heap.push(item);
        } else if let Some(&top) = heap.peek() {
            if item < top {
                heap.pop();
                heap.push(item);
            }
        }
    }
    *out = heap.into_vec();
    out.sort_by(|a, b| b.score.total_cmp(&a.score).then_with(|| a.doc_id.cmp(&b.doc_id)));
}

fn main() {
    let args: Vec<String> = env::args().collect();
    let mut n_docs: usize = 100_000;
    let mut i = 1;
    while i < args.len() {
        if args[i] == "--docs" && i + 1 < args.len() {
            n_docs = args[i + 1].parse().unwrap_or(100_000);
            i += 2;
        } else {
            i += 1;
        }
    }

    let (slots, terms, queries, avg_dl) = generate_shared_corpus(n_docs);
    let weights = [4.0f32, 2.0f32, 1.5f32, 1.0f32];
    let mut out = Vec::with_capacity(256);

    search_genesis_bm25f(&slots, &terms, avg_dl, &queries[0], weights, &mut out);
    let top0 = out.first().map(|h| h.doc_id).unwrap_or(u32::MAX);

    for q in &queries[..16] {
        search_genesis_bm25f(&slots, &terms, avg_dl, q, weights, &mut out);
    }

    let mut lats = Vec::with_capacity(queries.len());
    let t0 = Instant::now();
    for q in &queries {
        let tq = Instant::now();
        search_genesis_bm25f(&slots, &terms, avg_dl, q, weights, &mut out);
        lats.push(tq.elapsed().as_nanos() as f64);
    }
    let sweep_ms = t0.elapsed().as_secs_f64() * 1000.0;
    lats.sort_by(|a, b| a.total_cmp(b));
    let p50_us = lats[lats.len() / 2] / 1000.0;
    let p95_us = lats[((lats.len() as f64 * 0.95) as usize).min(lats.len() - 1)] / 1000.0;

    println!(
        "{{\"docs\":{},\"queries\":{},\"rust_top0\":{},\"rust_bm25f_ms\":{:.3},\"rust_p50_us\":{:.2},\"rust_p95_us\":{:.2}}}",
        n_docs, queries.len(), top0, sweep_ms, p50_us, p95_us
    );
}
