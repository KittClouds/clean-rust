//! R04-A: the historical forest as a specimen, then the independent membership atlas.

use serde_json::json;
use std::sync::Arc;
use std::time::Instant;
use thist_gf04::relation::RelationId;
use thist_gf05::legacy::{HyperboloidPoint, LorentzForest, LorentzNode, LorentzTree, LorentzTreeKind, LorentzTreeMembership};
use thist_gf05::membership::{Atlas, Declared, Membership, Reality};
use thist_gf05::metric::point;

fn historical() -> serde_json::Value {
    let mut f = LorentzForest::new();
    for t in ["a", "b"] {
        f.add_tree(LorentzTree::new(t, LorentzTreeKind::DocumentStructure, t)).unwrap();
    }
    for n in ["r", "s", "x"] {
        let p = HyperboloidPoint::from_spatial([0.1, 0.0, 0.0, 0.0]).unwrap();
        f.add_node(LorentzNode::new(n, n, p).unwrap()).unwrap();
    }
    f.attach_root("a", "r").unwrap();
    f.attach_child("a", "r", "x", 0).unwrap();
    f.attach_root("a", "s").unwrap();
    let second_parent = f.attach_child("a", "s", "x", 0).err().map(|e| e.to_string());
    f.attach_root("b", "s").unwrap();
    let other_tree = f.attach_child("b", "s", "x", 0).is_ok();
    // One point per node: relocating it moves the identity in every tree at once.
    let before = f.nodes["x"].point.coords;
    f.nodes.get_mut("x").unwrap().point = HyperboloidPoint::from_spatial([0.0, 0.7, 0.0, 0.0]).unwrap();
    let after_in = |tree: &str| {
        let r = if tree == "a" { "r" } else { "s" };
        f.children_of(tree, r).unwrap()[0].point.coords
    };
    let shared_point = after_in("a") == after_in("b") && after_in("a") != before;
    // The membership map is public, so a cycle can be written past the attach check.
    f.memberships.insert(
        ("a".into(), "r".into()),
        LorentzTreeMembership::child("a", "r", "x", 1, 0, "a/r/x"),
    );
    let cycle_on_read = f.ancestors_of("a", "x").err().map(|e| e.to_string());
    json!({
        "second_parent_in_same_tree": second_parent,
        "membership_in_second_tree_accepted": other_tree,
        "relocation_is_seen_by_every_tree": shared_point,
        "direct_map_write_creates_cycle_detected_only_on_traversal": cycle_on_read,
        "occurrences_per_identity_per_tree": 1,
    })
}

fn median_us(mut f: impl FnMut()) -> f64 {
    let mut t: Vec<f64> = (0..21)
        .map(|_| {
            let s = Instant::now();
            f();
            s.elapsed().as_secs_f64() * 1e6
        })
        .collect();
    t.sort_by(f64::total_cmp);
    t[t.len() / 2]
}

fn atlas_checks() -> serde_json::Value {
    let mut atlas = Atlas::new();
    let anchors = 8;
    for i in 0..anchors {
        atlas.anchors.push(Arc::from(vec![i as f32; 1024]));
    }
    let mut t = atlas.begin();
    let doc = t.add_reality(Reality::new(RelationId::Parent, 1));
    let lineage = t.add_reality(Reality::new(RelationId::Before, 2));
    let r = t.reality(doc);
    let a = r.add_occurrence(0, &[]).unwrap();
    let b = r.add_occurrence(1, &[]).unwrap();
    let multi = r.add_occurrence(2, &[a, b]).unwrap();
    let second = r.add_occurrence(2, &[a]).unwrap();
    r.declare(3, Declared::NotMember).unwrap();
    r.declare(4, Declared::Inapplicable).unwrap();
    r.place(multi, point(1.0, 0.0)).unwrap();
    t.reality(lineage).add_occurrence(2, &[]).unwrap();
    atlas.commit(t, |_| Ok(())).unwrap();

    let states: Vec<String> = (0..6)
        .map(|id| match atlas.realities[doc].membership(id) {
            Membership::Member(o) => format!("member x{}", o.len()),
            Membership::ExplicitNonMember => "explicit non-member".into(),
            Membership::Unknown => "unknown".into(),
            Membership::Inapplicable => "inapplicable".into(),
        })
        .collect();

    // Independence: a change in one reality leaves the other the same allocation.
    let held = atlas.clone();
    let mut t = atlas.begin();
    t.reality(doc).place(second, point(2.0, 1.0)).unwrap();
    atlas.commit(t, |_| Ok(())).unwrap();
    let other_untouched = Arc::ptr_eq(&held.realities[lineage], &atlas.realities[lineage]);
    let structure_untouched = Arc::ptr_eq(&held.realities[doc].structure, &atlas.realities[doc].structure);
    let old_reader_sees_old = held.realities[doc].coordinate.get(second).is_none();

    // Rollback and stale publication.
    let generation = atlas.generation;
    let mut bad = atlas.begin();
    bad.reality(doc).place(a, point(9.0, 0.0)).unwrap();
    let rejected = atlas.commit(bad, |r| {
        if r.coordinate.get(a).is_some() { Err("validation refused") } else { Ok(()) }
    });
    let rolled_back = atlas.generation == generation && atlas.realities[doc].coordinate.get(a).is_none();
    let first = atlas.begin();
    let mut late = atlas.begin();
    late.reality(doc).place(a, point(1.0, 0.0)).unwrap();
    atlas.commit(first, |_| Ok(())).unwrap();
    let stale = atlas.commit(late, |_| Ok(())).err();

    // Retirement never reuses an occurrence number.
    let mut t = atlas.begin();
    let r = t.reality(doc);
    let refuse_inner = r.retire(a).err();
    r.retire(second).unwrap();
    let fresh = r.add_occurrence(2, &[b]).unwrap();
    atlas.commit(t, |_| Ok(())).unwrap();

    json!({
        "membership_states_for_identities_0_to_5": states,
        "one_identity_two_occurrences_one_with_two_parents": atlas.realities[doc].structure.body.pred[multi as usize].len() == 2,
        "other_reality_untouched_by_commit": other_untouched,
        "structure_untouched_by_relocation": structure_untouched,
        "earlier_reader_keeps_old_generation": old_reader_sees_old,
        "failed_validation_publishes_nothing": rejected.is_err() && rolled_back,
        "stale_transaction": stale,
        "retire_with_successors": refuse_inner,
        "retired_number_not_reused": fresh != second,
    })
}

fn scale() -> serde_json::Value {
    let mut rows = Vec::new();
    for n in [1_000u32, 10_000, 100_000] {
        let mut atlas = Atlas::new();
        let mut t = atlas.begin();
        let i = t.add_reality(Reality::new(RelationId::Parent, 1));
        let r = t.reality(i);
        for id in 0..n {
            let parents: &[u32] = if id == 0 { &[] } else { &[(id - 1) / 8] };
            r.add_occurrence(id, parents).unwrap();
            r.place(id, point(1.0, id as f64)).unwrap();
        }
        atlas.commit(t, |_| Ok(())).unwrap();
        let relocate = median_us(|| {
            let mut t = atlas.begin();
            t.reality(i).place(n / 2, point(2.0, 1.0)).unwrap();
            atlas.commit(t, |_| Ok(())).unwrap();
        });
        // One structural change copies the whole structural body and revalidates acyclicity.
        let mut id = n;
        let structural = median_us(|| {
            let mut t = atlas.begin();
            t.reality(i).add_occurrence(id, &[0]).unwrap();
            id += 1;
            atlas.commit(t, |_| Ok(())).unwrap();
        });
        // The reader of the previous generation is what forces the copy.
        let held = atlas.clone();
        let mut t = atlas.begin();
        t.reality(i).place(0, point(3.0, 1.0)).unwrap();
        atlas.commit(t, |_| Ok(())).unwrap();
        let chunks = n.div_ceil(1024) as usize;
        rows.push(json!({
            "occurrences": n,
            "membership_payload_bytes": atlas.realities[i].payload_bytes(),
            "bytes_if_each_membership_copied_a_1024d_f32_anchor": n as u64 * 4096,
            "relocation_commit_us_median": relocate,
            "structural_commit_us_median": structural,
            "coordinate_chunks_shared_after_one_relocation": atlas.realities[i].coordinate.shared_with(&held.realities[i].coordinate),
            "coordinate_chunks": chunks,
        }));
    }
    json!(rows)
}

fn main() {
    let out = std::env::args().nth(1).expect("output path");
    let v = json!({"historical_forest": historical(), "membership_atlas": atlas_checks(), "scale": scale()});
    std::fs::write(&out, serde_json::to_string_pretty(&v).unwrap()).unwrap();
    println!("{}", serde_json::to_string_pretty(&v).unwrap());
}
