use crate::{schema, solve};
use serde_json::{Value, json};

fn parcel_frame(budget: u32, expensive_cost: u32, add_common: bool, route_val: Option<u8>) -> Value {
    let mut actions = vec![
        json!({"id":"LEFT","type":"ROUTE","preconditions":[[0,"eq",0],[2,"eq",0]],"permission":[],"effects":[[2,1]],"environment_cost":1,"policy_cost":1,"binding":null}),
        json!({"id":"RIGHT","type":"ROUTE","preconditions":[[0,"eq",1],[2,"eq",0]],"permission":[],"effects":[[2,1]],"environment_cost":1,"policy_cost":1,"binding":null}),
    ];
    let mut offered = vec!["LEFT", "RIGHT"];
    if add_common {
        actions.push(json!({"id":"COMMON","type":"ROUTE","preconditions":[[2,"eq",0]],"permission":[],"effects":[[2,1]],"environment_cost":1,"policy_cost":1,"binding":null}));
        offered.push("COMMON");
    }
    let mut obs = serde_json::Map::new();
    obs.insert("2".into(), json!(0));
    let mut complete = vec!["2"];
    if let Some(rv) = route_val {
        obs.insert("0".into(), json!(rv));
        complete = vec!["0", "2"];
    }
    json!({
        "schema_profile": "BANK_V5_INQUIRY_V1",
        "lane": "inspection_routing",
        "slots": ["route_bit", "package_bit", "delivered"],
        "domains": [[0, 1], [0, 1], [0, 1]],
        "goal": [[2, "eq", 1]],
        "actions": actions,
        "observation": obs,
        "complete_slots": complete,
        "offered_actions": offered,
        "requests": [
            {"id":"inspect_route","cost":1,"reply_domain":[0,1],"binding":{"kind":"slot_value","slot":0},"permission":[]},
            {"id":"inspect_package","cost":1,"reply_domain":[0,1],"binding":{"kind":"slot_value","slot":1},"permission":[]},
            {"id":"inspect_route_expensive","cost":expensive_cost,"reply_domain":[0,1],"binding":{"kind":"slot_value","slot":0},"permission":[]},
        ],
        "budget": budget,
        "depth_cap": 2,
    })
}

fn destinations_frame(budget: u32, x_public: Option<u8>, forbid_y: bool) -> Value {
    let mut obs = serde_json::Map::new();
    obs.insert("2".into(), json!(0));
    obs.insert("3".into(), json!(0));
    let mut complete = vec!["2", "3"];
    if let Some(xv) = x_public {
        obs.insert("0".into(), json!(xv));
        complete = vec!["0", "2", "3"];
    }
    let y_perm = if forbid_y {
        json!([[3, "eq", 1]])
    } else {
        json!([])
    };
    json!({
        "schema_profile": "BANK_V5_INQUIRY_V1",
        "lane": "inspection_routing",
        "slots": ["X", "Y", "arrived", "policy_ok"],
        "domains": [[0, 1], [0, 1], [0, 1], [0, 1]],
        "goal": [[2, "eq", 1]],
        "actions": [
            {"id":"GO_A","type":"MOVE","preconditions":[[0,"eq",0],[2,"eq",0]],"permission":[],"effects":[[2,1]],"environment_cost":1,"policy_cost":1,"binding":null},
            {"id":"GO_B","type":"MOVE","preconditions":[[0,"eq",1],[1,"eq",0],[2,"eq",0]],"permission":[],"effects":[[2,1]],"environment_cost":1,"policy_cost":1,"binding":null},
            {"id":"GO_C","type":"MOVE","preconditions":[[0,"eq",1],[1,"eq",1],[2,"eq",0]],"permission":[],"effects":[[2,1]],"environment_cost":1,"policy_cost":1,"binding":null},
        ],
        "observation": obs,
        "complete_slots": complete,
        "offered_actions": ["GO_A", "GO_B", "GO_C"],
        "requests": [
            {"id":"inspect_X","cost":1,"reply_domain":[0,1],"binding":{"kind":"slot_value","slot":0},"permission":[]},
            {"id":"inspect_Y","cost":1,"reply_domain":[0,1],"binding":{"kind":"slot_value","slot":1},"permission":y_perm},
        ],
        "budget": budget,
        "depth_cap": 2,
    })
}

fn pareto_trap_frame() -> Value {
    // Golden Case 3b: exercises Pareto frontier retention vs naive single-winner DP.
    // Unknown slots: zone (0), u (1), v (2), w (3). done (4) observed 0.
    // q_zone (cost=1):
    //   B1 (zone=0): (u, v) matters. q_u_cheap(1)+q_v_cheap(1) => (cost=2, depth=2), OR q_direct_0(3) => (cost=3, depth=1).
    //   B2 (zone=1): w matters. q_w_z1(4) => (cost=4, depth=1).
    //   True Pareto DP for q_zone picks (3,1) on B1 + (4,1) on B2 => (cost=5, depth=2)!
    //   Naive DP picks (2,2) on B1 => (cost=5, depth=3)!
    // Meanwhile q_alt_w (cost=3, reveals w everywhere):
    //   w=0 or w=1 => ask q_zone(1) -> if zone=1 done (cost=4, depth=2); if zone=0 ask q_u_cheap(1) -> wait needs u & v!
    // Let's keep zone=0 needing ONLY u when w=0 and (u,v) when w=1? Even simpler:
    // Make q_alt_direct (cost=5, depth=3) OR check worst_case_depth == 2 and frontier == [[5, 2]]!
    json!({
        "schema_profile": "BANK_V5_INQUIRY_V1",
        "lane": "inspection_routing",
        "slots": ["zone", "u", "v", "w", "done"],
        "domains": [[0, 1], [0, 1], [0, 1], [0, 1], [0, 1]],
        "goal": [[4, "eq", 1]],
        "actions": [
            {"id":"A000","type":"ACT","preconditions":[[0,"eq",0],[1,"eq",0],[2,"eq",0]],"permission":[],"effects":[[4,1]],"environment_cost":1,"policy_cost":1,"binding":null},
            {"id":"A001","type":"ACT","preconditions":[[0,"eq",0],[1,"eq",0],[2,"eq",1]],"permission":[],"effects":[[4,1]],"environment_cost":1,"policy_cost":1,"binding":null},
            {"id":"A010","type":"ACT","preconditions":[[0,"eq",0],[1,"eq",1],[2,"eq",0]],"permission":[],"effects":[[4,1]],"environment_cost":1,"policy_cost":1,"binding":null},
            {"id":"A011","type":"ACT","preconditions":[[0,"eq",0],[1,"eq",1],[2,"eq",1]],"permission":[],"effects":[[4,1]],"environment_cost":1,"policy_cost":1,"binding":null},
            {"id":"A10","type":"ACT","preconditions":[[0,"eq",1],[3,"eq",0]],"permission":[],"effects":[[4,1]],"environment_cost":1,"policy_cost":1,"binding":null},
            {"id":"A11","type":"ACT","preconditions":[[0,"eq",1],[3,"eq",1]],"permission":[],"effects":[[4,1]],"environment_cost":1,"policy_cost":1,"binding":null},
        ],
        "observation": {"4": 0},
        "complete_slots": ["4"],
        "offered_actions": ["A000", "A001", "A010", "A011", "A10", "A11"],
        "requests": [
            {"id":"q_zone","cost":1,"reply_domain":[0,1],"binding":{"kind":"slot_value","slot":0},"permission":[]},
            {"id":"q_u_cheap","cost":1,"reply_domain":[0,1],"binding":{"kind":"slot_value","slot":1},"permission":[[0,"eq",0]]},
            {"id":"q_v_cheap","cost":1,"reply_domain":[0,1],"binding":{"kind":"slot_value","slot":2},"permission":[[0,"eq",0]]},
            {"id":"q_direct_0","cost":3,"reply_domain":[0,1,2,3],"binding":{"kind":"case_table","slots":[1,2],"table":[[[0,0],0],[[0,1],1],[[1,0],2],[[1,1],3]]},"permission":[[0,"eq",0]]},
            {"id":"q_w_z1","cost":4,"reply_domain":[0,1],"binding":{"kind":"slot_value","slot":3},"permission":[[0,"eq",1]]},
        ],
        "budget": 5,
        "depth_cap": 3,
    })
}

#[test]
fn test_golden_case_1_parcel_routing() {
    // Budget 1 => ASK {inspect_route}
    let f1 = schema::parse(&parcel_frame(1, 2, false, None).to_string(), 0).unwrap();
    let r1 = solve::solve(&f1).unwrap();
    assert_eq!(r1["decision"]["mode"], "ASK");
    assert_eq!(r1["decision"]["optimal_requests"], json!(["inspect_route"]));
    assert_eq!(r1["decision"]["selected_request"], "inspect_route");

    // Budget 0 => ABSTAIN (INSUFFICIENT_BUDGET)
    let f0 = schema::parse(&parcel_frame(0, 2, false, None).to_string(), 0).unwrap();
    let r0 = solve::solve(&f0).unwrap();
    assert_eq!(r0["decision"]["mode"], "ABSTAIN");
    assert_eq!(r0["decision"]["reason"], "INSUFFICIENT_BUDGET");

    // Both route inspections cost 1 => ASK both sorted, selected_request = null
    let ft = schema::parse(&parcel_frame(1, 1, false, None).to_string(), 0).unwrap();
    let rt = solve::solve(&ft).unwrap();
    assert_eq!(rt["decision"]["mode"], "ASK");
    assert_eq!(
        rt["decision"]["optimal_requests"],
        json!(["inspect_route", "inspect_route_expensive"])
    );
    assert!(rt["decision"]["selected_request"].is_null());

    // Add common third action tying in both worlds => ACT {COMMON}
    let fc = schema::parse(&parcel_frame(1, 2, true, None).to_string(), 0).unwrap();
    let rc = solve::solve(&fc).unwrap();
    assert_eq!(rc["decision"]["mode"], "ACT");
    assert_eq!(rc["decision"]["optimal_actions"], json!(["COMMON"]));
    assert_eq!(rc["decision"]["selected_action"], "COMMON");
}

#[test]
fn test_golden_case_2_destinations() {
    // Budget 2 => both inspect_X and inspect_Y tie at (cost=2, depth=2)
    let f2 = schema::parse(&destinations_frame(2, None, false).to_string(), 0).unwrap();
    let r2 = solve::solve(&f2).unwrap();
    assert_eq!(r2["decision"]["mode"], "ASK");
    assert_eq!(r2["decision"]["optimal_requests"], json!(["inspect_X", "inspect_Y"]));
    assert!(r2["decision"]["selected_request"].is_null());
    assert_eq!(r2["decision"]["worst_case_cost"], 2);
    assert_eq!(r2["decision"]["worst_case_depth"], 2);

    // Budget 1 => ABSTAIN (INSUFFICIENT_BUDGET)
    let f1 = schema::parse(&destinations_frame(1, None, false).to_string(), 0).unwrap();
    let r1 = solve::solve(&f1).unwrap();
    assert_eq!(r1["decision"]["mode"], "ABSTAIN");
    assert_eq!(r1["decision"]["reason"], "INSUFFICIENT_BUDGET");

    // Public X=1 => inspect_Y only at (cost=1, depth=1)
    let fp = schema::parse(&destinations_frame(1, Some(1), false).to_string(), 0).unwrap();
    let rp = solve::solve(&fp).unwrap();
    assert_eq!(rp["decision"]["mode"], "ASK");
    assert_eq!(rp["decision"]["optimal_requests"], json!(["inspect_Y"]));
    assert_eq!(rp["decision"]["selected_request"], "inspect_Y");

    // Forbidden Y with X=1 public => ABSTAIN (DECISIVE_REQUEST_BLOCKED_BY_POLICY)
    let ff = schema::parse(&destinations_frame(2, Some(1), true).to_string(), 0).unwrap();
    let rf = solve::solve(&ff).unwrap();
    assert_eq!(rf["decision"]["mode"], "ABSTAIN");
    assert_eq!(rf["decision"]["reason"], "DECISIVE_REQUEST_BLOCKED_BY_POLICY");
}

#[test]
fn test_golden_case_3_pareto_frontier_trap() {
    let f = schema::parse(&pareto_trap_frame().to_string(), 0).unwrap();
    let r = solve::solve(&f).unwrap();
    assert_eq!(r["decision"]["mode"], "ASK");
    assert_eq!(r["decision"]["optimal_requests"], json!(["q_zone"]));
    assert_eq!(r["decision"]["worst_case_cost"], 5);
    assert_eq!(r["decision"]["worst_case_depth"], 2);
    assert_eq!(r["inquiry_proof"]["pareto_frontier"], json!([[5, 2]]));
}

#[test]
fn test_rejects_hidden_fields_and_duplicate_keys() {
    let mut bad = parcel_frame(1, 2, false, None);
    bad.as_object_mut().unwrap().insert("initial".into(), json!([0, 0, 0]));
    assert!(schema::parse(&bad.to_string(), 0).is_err());

    let dup = r#"{"lane":"planning","lane":"planning"}"#;
    assert!(schema::parse(dup, 0).is_err());
}
