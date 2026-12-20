//! Admitted tree inputs and generated development populations.

use crate::oracle::{Forest, NONE};
use crate::rng::Rng;
use serde_json::Value;

/// GF02 heading-tree export: `nodes` and `edges` (parent, child, weight).
pub fn load_gf02_tree(path: &str) -> (Vec<String>, Vec<usize>) {
    let raw: Value = serde_json::from_slice(&std::fs::read(path).expect("tree file")).expect("tree json");
    let names: Vec<String> = raw["nodes"].as_array().unwrap().iter().map(|v| v.as_str().unwrap().to_string()).collect();
    let index: std::collections::HashMap<&str, usize> = names.iter().enumerate().map(|(i, s)| (s.as_str(), i)).collect();
    assert_eq!(index.len(), names.len(), "duplicate node identity");
    let mut parent = vec![NONE; names.len()];
    for e in raw["edges"].as_array().unwrap() {
        let p = index[e[0].as_str().unwrap()];
        let c = index[e[1].as_str().unwrap()];
        assert_eq!(parent[c], NONE, "multiple parents");
        parent[c] = p;
    }
    (names, parent)
}

/// Complete `k`-ary tree of the given depth in breadth-first numbering.
pub fn kary(k: usize, depth: usize) -> Vec<usize> {
    let mut parent = vec![NONE];
    let mut level = vec![0usize];
    for _ in 0..depth {
        let mut next = Vec::new();
        for &v in &level {
            for _ in 0..k {
                next.push(parent.len());
                parent.push(v);
            }
        }
        level = next;
    }
    parent
}
pub fn chain(n: usize) -> Vec<usize> {
    (0..n).map(|i| if i == 0 { NONE } else { i - 1 }).collect()
}
pub fn star(n: usize) -> Vec<usize> {
    (0..n).map(|i| if i == 0 { NONE } else { 0 }).collect()
}
/// Random recursive tree; `bias` > 0 favours recent nodes (deeper trees).
pub fn random_tree(n: usize, bias: usize, seed: u64) -> Vec<usize> {
    let mut rng = Rng::new(seed);
    (0..n)
        .map(|i| {
            if i == 0 {
                NONE
            } else {
                let mut p = rng.below(i);
                for _ in 0..bias {
                    p = p.max(rng.below(i));
                }
                p
            }
        })
        .collect()
}
/// Spine with a leaf hanging at every level (unbalanced).
pub fn caterpillar(spine: usize) -> Vec<usize> {
    let mut parent = vec![NONE];
    let mut tip = 0;
    for _ in 0..spine {
        parent.push(tip);
        parent.push(tip);
        tip = parent.len() - 2;
    }
    parent
}
/// Relabel node identities by a seeded permutation; returns the new parent array and the old → new map.
pub fn permute(parent: &[usize], seed: u64) -> (Vec<usize>, Vec<usize>) {
    let mut map: Vec<usize> = (0..parent.len()).collect();
    Rng::new(seed).shuffle(&mut map);
    let mut out = vec![NONE; parent.len()];
    for (old, &p) in parent.iter().enumerate() {
        out[map[old]] = if p == NONE { NONE } else { map[p] };
    }
    (out, map)
}
pub fn forest(parent: Vec<usize>) -> Forest {
    Forest::new(parent).expect("admitted forest")
}
