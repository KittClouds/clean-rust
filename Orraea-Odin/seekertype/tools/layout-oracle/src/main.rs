// Oracle: runs R08's own Phoenix native layout code over a fixture and prints positions.
use phoenix_scene_compiler::*;
use phoenix_scene_contract::{CapsRole, VisualNodeKind};
use phoenix_hybrid_space::HybridLane;
use std::fmt::Write as _;

fn kind(v: u8) -> VisualNodeKind {
    *VisualNodeKind::ALL.iter().find(|k| **k as u8 == v).expect("kind")
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let text = std::fs::read_to_string(&args[1]).expect("fixture");
    let mut rows = Vec::new();
    for line in text.lines() {
        if line.starts_with('#') || line.trim().is_empty() { continue; }
        let f: Vec<i128> = line.split_whitespace().map(|t| t.parse().unwrap()).collect();
        rows.push(f);
    }
    let n = rows.len();
    let parent = |r: &Vec<i128>| if r[3] < 0 { None } else { Some(r[3] as u32) };
    let caps: Vec<CapsNode> = rows.iter().map(|r| CapsNode {
        stable_id: r[0] as u64, role: CapsRole::ALL[r[1] as usize], semantic_kind: kind(r[2] as u8),
        parent_slot: parent(r), sibling_rank: r[7] as u32, sibling_count: r[8] as u32, membership_count: 1,
    }).collect();
    let lanes = [HybridLane::Structure, HybridLane::Facts, HybridLane::Discourse, HybridLane::Entities];
    let hybrid: Vec<HybridNode> = rows.iter().map(|r| HybridNode {
        stable_id: r[0] as u64, lane: lanes[r[6] as usize], role: CapsRole::ALL[r[1] as usize],
        parent_slot: parent(r), sibling_rank: r[7] as u32, sibling_count: r[8] as u32, degree: r[5] as u32,
    }).collect();
    let hopf: Vec<HopfNode> = rows.iter().map(|r| HopfNode {
        stable_id: r[0] as u64, semantic_slot: r[2] as u16, role: CapsRole::ALL[r[1] as usize],
        parent_slot: parent(r), sibling_rank: r[7] as u32, sibling_count: r[8] as u32, degree: r[5] as u32,
    }).collect();
    let torus: Vec<[f32; 3]> = rows.iter().enumerate().map(|(i, r)| {
        project_node_positions(r[0] as u64, i, n, r[4] as u16, r[5] as u32)[1].position
    }).collect();
    let spaces: [(&str, Vec<[f32; 3]>); 6] = [
        ("HYBRID", compile_hybrid_positions(&hybrid).unwrap().into_iter().map(|p| p.position).collect()),
        ("TORUS", torus),
        ("HOPF", compile_hopf_positions(&hopf).unwrap().into_iter().map(|p| p.position).collect()),
        ("CAPS", compile_caps_positions(&caps).unwrap().into_iter().map(|p| p.position).collect()),
        ("TRANSIT", compile_transit_positions(&caps).unwrap().into_iter().map(|p| p.position).collect()),
        ("SIEGEL", compile_siegel_positions(&caps).unwrap().into_iter().map(|p| p.position).collect()),
    ];
    let mut out = String::new();
    for (name, pos) in spaces.iter() {
        for (i, p) in pos.iter().enumerate() {
            writeln!(out, "{} {} {:e} {:e} {:e}", name, i, p[0], p[1], p[2]).unwrap();
        }
    }
    std::fs::write(&args[2], out).expect("write");
}
