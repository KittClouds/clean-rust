import sys

P = "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine-scale-o-mdf-1/src/bin/osel_timing.rs"
s = open(P, "rb").read().decode("utf-8")
assert "\r" not in s


def rep(old, new):
    global s
    n = s.count(old)
    if n != 1:
        sys.exit(f"ANCHOR COUNT {n}: {old[:80]!r}")
    s = s.replace(old, new)


# menu identity digest (full ordered menu, not only its length)
rep("/// Complete ranked inventory of the last query", r'''/// O-MDF-1: ordered menu identities of the last query (FNV-1a over ids in delivery order).
fn menu_digest(ws: &QueryWorkspace) -> u64 {
    let mut b = Vec::new();
    for id in ws.selected_menu() {
        b.extend_from_slice(&id.to_le_bytes());
    }
    fnv_bytes(&b)
}

/// O-MDF-1: retained buffer capacities of one workspace (logical capacities, elements).
fn arm_capacity_json(ws: &QueryWorkspace) -> Value {
    let cap = ws.buffer_capacity_snapshot();
    #[cfg(feature = "mdf_fold")]
    let (dmd, gd) = ws.mdf_capacities();
    #[cfg(not(feature = "mdf_fold"))]
    let (dmd, gd) = (0usize, 0usize);
    json!({"buffer_capacity_snapshot": cap.to_vec(), "mdf_doc_min_df_capacity": dmd, "mdf_group_docs_capacity": gd})
}

/// Complete ranked inventory of the last query''')

rep('''            let (dig, cand) = digest_query(arm.engine, &mut arm.ws, q);
''', '''            #[cfg(feature = "mdf_counters")]
            arm.ws.mdf_reset();
            let (dig, cand) = digest_query(arm.engine, &mut arm.ws, q);
''')

rep('''            drow.push(json!({"snapshot_fnv64": dig.0, "packed_fnv64": dig.1, "menu_len": dig.2, "candidate_count": cand,
                "inventory_fnv64": inv_h, "inventory_len": inv_n, "certificate_fnv64": cert_h}));
''', '''            let menu_h = menu_digest(&arm.ws);
            drow.push(json!({"snapshot_fnv64": dig.0, "packed_fnv64": dig.1, "menu_len": dig.2, "candidate_count": cand,
                "inventory_fnv64": inv_h, "inventory_len": inv_n, "certificate_fnv64": cert_h, "menu_fnv64": menu_h}));
            #[cfg(feature = "mdf_counters")]
            drow.last_mut().unwrap().as_object_mut().unwrap().insert(
                "mdf".into(),
                serde_json::to_value(arm.ws.mdf_counters()).unwrap(),
            );
''')

rep("    let n_arms = arms.len();\n", "    let n_arms = arms.len();\n    let cap_initial: Vec<Value> = arms.iter().map(|a| arm_capacity_json(&a.ws)).collect();\n")

rep("    // O-SEL observation pass: time only the complete-inventory accessor", "    let cap_post: Vec<Value> = arms.iter().map(|a| arm_capacity_json(&a.ws)).collect();\n    // O-SEL observation pass: time only the complete-inventory accessor")

rep('''"marks_enabled": marks_enabled, "sub_boundaries_enabled": sub_enabled, "arms": out_arms}))''',
    '''"marks_enabled": marks_enabled, "sub_boundaries_enabled": sub_enabled, "arms": out_arms,
              "capacity_initial": cap_initial, "capacity_post_counting": cap_post}))''')

open(P, "wb").write(s.encode("utf-8"))
print("harness edited")
