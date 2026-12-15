//! Real admitted specimens (read-only): the GF02 structural trees with the phoenix-hybrid-01 canonical span
//! anchors (Gemma-300 q4, 768-d), the h0-scale dev queries and their independent labels.
//!
//! Mapping, as recorded by GF02: tree membership numeric_id -> span node; the canonical PHXE1 page row with
//! the same numeric id holds that span's anchor. The GF02 "hybrid" file (direction * tanh(h/2)) is NOT used:
//! it is zero for depth-0 spans, whose canonical anchors are valid unit vectors (obligation 4.2).

use crate::tree::{Tree, NONE};
use serde_json::Value;
use std::collections::HashMap;

pub struct PhxePage {
    pub dim: usize,
    pub ids: Vec<u64>,
    pub vecs: Vec<f32>,
}

pub fn read_phxe1(path: &str) -> PhxePage {
    let b = std::fs::read(path).unwrap();
    assert_eq!(&b[..4], b"PHXE");
    let dim = u32::from_le_bytes(b[24..28].try_into().unwrap()) as usize;
    let q = |i: usize| u64::from_le_bytes(b[32 + 8 * i..40 + 8 * i].try_into().unwrap()) as usize;
    let (rows_off, rows_len, vec_off, vec_len, rows) = (q(1), q(2), q(3), q(4), q(5));
    let rec = if rows > 0 { rows_len / rows } else { 0 };
    let ids = (0..rows).map(|i| u64::from_le_bytes(b[rows_off + i * rec..rows_off + i * rec + 8].try_into().unwrap())).collect();
    let vecs = b[vec_off..vec_off + vec_len].chunks_exact(4).map(|c| f32::from_le_bytes(c.try_into().unwrap())).collect();
    PhxePage { dim, ids, vecs }
}

pub struct RealTree {
    pub tree: Tree,
    pub names: Vec<String>,
    pub index: HashMap<String, u32>,
    /// (numeric_id, node, doc, content_sha256)
    pub members: Vec<(u64, u32, String, String)>,
}

pub fn read_tree(path: &str) -> RealTree {
    let v: Value = serde_json::from_slice(&std::fs::read(path).unwrap()).unwrap();
    let names: Vec<String> = v["nodes"].as_array().unwrap().iter().map(|x| x.as_str().unwrap().to_owned()).collect();
    let index: HashMap<String, u32> = names.iter().enumerate().map(|(i, s)| (s.clone(), i as u32)).collect();
    let mut parent = vec![NONE; names.len()];
    let mut w = vec![0u32; names.len()];
    for e in v["edges"].as_array().unwrap() {
        let c = index[e[1].as_str().unwrap()] as usize;
        parent[c] = index[e[0].as_str().unwrap()];
        let len = e[2].as_f64().unwrap();
        assert_eq!(len, len.round(), "non-integer edge length");
        w[c] = len as u32;
    }
    let members = v["membership"]
        .as_array()
        .unwrap()
        .iter()
        .map(|m| {
            (
                m["numeric_id"].as_u64().unwrap(),
                index[m["node"].as_str().unwrap()],
                m["doc"].as_str().unwrap_or("").to_owned(),
                m["content_sha256"].as_str().unwrap_or("").to_owned(),
            )
        })
        .collect();
    RealTree { tree: Tree::new(parent, w), names, index, members }
}
