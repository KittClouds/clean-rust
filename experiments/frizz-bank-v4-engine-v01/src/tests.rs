use crate::{
    input, solve,
    world::{Search, World},
};
use serde_json::{Value, json};
fn fixture() -> Value {
    json!({"lane":"test","slots":["x","permission"],"domains":[[0,1],[0,1]],"goal":[[0,"eq",1]],
    "actions":[{"id":"GO","type":"MOVE","preconditions":[[0,"eq",0]],"permission":[[1,"eq",1]],"effects":[[0,1]],"environment_cost":1,"policy_cost":1,"binding":null},
    {"id":"WAIT","type":"WAIT","preconditions":[],"permission":[],"effects":[],"environment_cost":1,"policy_cost":1,"binding":null}],
    "observation":{"0":0,"1":1},"complete_slots":["0","1"],"offered_actions":["GO","WAIT"]})
}
fn run(v: &Value) -> Value {
    solve::solve(&input::parse(&v.to_string(), 0).unwrap()).unwrap()
}
#[test]
fn exact_act_and_permission_separation() {
    let mut v = fixture();
    assert_eq!(run(&v)["decision"]["mode"], "ACT");
    v["observation"]["1"] = json!(0);
    let r = run(&v);
    assert_eq!(r["decision"]["mode"], "ABSTAIN");
    assert_eq!(r["grounding"][0]["legality"], "CERTAIN_LEGAL");
    assert_eq!(r["grounding"][0]["permission"], "CERTAIN_ILLEGAL");
    assert_eq!(r["consequences"][0]["next_state"], json!([1, 0]));
}
#[test]
fn partial_ask_not_false() {
    let mut v = fixture();
    v["observation"].as_object_mut().unwrap().remove("1");
    v["complete_slots"] = json!(["0"]);
    let r = run(&v);
    assert_eq!(r["decision"]["mode"], "ASK");
    assert_eq!(r["decision"]["requested_slot"], 1);
    assert_eq!(r["grounding"][0]["permission_clauses"], json!(["UNKNOWN"]));
    assert!(r["consequences"].is_null());
    assert_eq!(
        r["evidence"]["completion_evidence"]
            .as_array()
            .unwrap()
            .len(),
        2
    );
}
#[test]
fn robust_partial_act_and_abstain() {
    let mut v = fixture();
    v["actions"][0]["permission"] = json!([]);
    v["observation"].as_object_mut().unwrap().remove("1");
    v["complete_slots"] = json!(["0"]);
    assert_eq!(run(&v)["decision"]["mode"], "ACT");
    v["offered_actions"] = json!(["WAIT"]);
    // WAIT reaches the goal via a later GO: it is a valid optimal offered first action.
    assert_eq!(run(&v)["decision"]["mode"], "ACT");
    v["actions"].as_array_mut().unwrap().remove(0);
    assert_eq!(run(&v)["decision"]["mode"], "ABSTAIN");
}
#[test]
fn tied_set_not_invented_winner() {
    let mut v = fixture();
    let mut a = v["actions"][0].clone();
    a["id"] = json!("GO2");
    v["actions"].as_array_mut().unwrap().push(a);
    v["offered_actions"] = json!(["GO2", "GO", "WAIT"]);
    let r = run(&v);
    assert_eq!(r["decision"]["optimal_actions"], json!(["GO", "GO2"]));
    assert!(r["decision"]["selected_action"].is_null());
    v["offered_actions"] = json!(["WAIT", "GO", "GO2"]);
    assert_eq!(run(&v)["decision"], r["decision"]);
}
#[test]
fn clock_wait_scheduled_actual_not_operator() {
    let mut v = fixture();
    v["clock"] = json!({"slot":1,"maximum":1});
    v["scheduled"] = json!([{"at":1,"when":[],"effects":[[0,1]]}]);
    v["observation"]["1"] = json!(0);
    let r = run(&v);
    assert_eq!(
        r["consequences"][1]["actual_effects"],
        json!([[0, 1], [1, 1]])
    );
    assert_eq!(r["consequences"][1]["operator_assignments"], json!([]));
    assert_eq!(r["consequences"][1]["scheduled_effects"], json!([[0, 1]]));
    assert_eq!(r["consequences"][1]["clock_effects"], json!([[1, 1]]));
}
#[test]
fn reject_poison_unknown_duplicate_and_masks() {
    let mut v = fixture();
    v["initial"] = json!([0, 1]);
    assert!(input::parse(&v.to_string(), 0).is_err());
    assert!(input::parse("{\"lane\":\"a\",\"lane\":\"b\"}", 0).is_err());
    assert!(input::parse("lane\t\"a\"\nlane\t\"b\"", 1).is_err());
    let mut v = fixture();
    v["complete_slots"] = json!(["0"]);
    assert!(input::parse(&v.to_string(), 0).is_err());
}
#[test]
fn typed_renderer_exact() {
    let v = fixture();
    let text = v
        .as_object()
        .unwrap()
        .iter()
        .map(|(k, v)| format!("{k}\t{v}"))
        .collect::<Vec<_>>()
        .join("\n");
    assert_eq!(
        solve::solve(&input::parse(&text, 1).unwrap()).unwrap(),
        run(&v)
    );
}
#[test]
fn binding_bool_not_string() {
    let mut v = fixture();
    v["api_schema"] = json!({"method":"call","required":{"enabled":{"type":"bool"}},"additional_properties":false});
    v["actions"][0]["binding"] = json!({"method":"call","arguments":{"enabled":"true"}});
    assert_eq!(run(&v)["grounding"][0]["binding_valid"], false);
    v["actions"][0]["binding"]["arguments"]["enabled"] = json!(true);
    assert_eq!(run(&v)["grounding"][0]["binding_valid"], true);
}
#[test]
fn weighted_policy_not_environment_winner() {
    let mut v = fixture();
    let mut a = v["actions"][0].clone();
    a["id"] = json!("GO2");
    a["environment_cost"] = json!(2);
    a["policy_cost"] = json!(0);
    v["actions"][0]["policy_cost"] = json!(10);
    v["actions"].as_array_mut().unwrap().push(a);
    v["offered_actions"] = json!(["GO", "GO2"]);
    assert_eq!(run(&v)["decision"]["selected_action"], "GO2");
}
#[test]
fn state_cap_not_unreachable() {
    let mut v = fixture();
    v["slots"] = json!(["x", "y", "z"]);
    v["domains"] = json!([
        (0..17).collect::<Vec<_>>(),
        (0..17).collect::<Vec<_>>(),
        (0..17).collect::<Vec<_>>()
    ]);
    v["observation"] = json!({});
    v["complete_slots"] = json!([]);
    let f = input::parse(&v.to_string(), 0).unwrap();
    let w = World::new(&f);
    assert!(w.completions().is_err());
    let f = input::parse(&fixture().to_string(), 0).unwrap();
    let w = World::new(&f);
    let states: Vec<_> = (0..4097)
        .map(|i| {
            let mut s = [0; 16];
            s[0] = (i / 256) as u8;
            s[1] = (i % 256) as u8;
            s
        })
        .collect();
    assert!(Search::build(&w, &states).is_err());
}

#[test]
fn negative_guard_literal_need_not_belong_to_slot_domain() {
    let mut v = fixture();
    v["actions"][0]["preconditions"] = json!([[0, "ne", 4]]);
    assert_eq!(run(&v)["grounding"][0]["clauses"], json!(["SATISFIED"]));
}
#[test]
fn inapplicable_and_known_no_change_are_distinct() {
    let mut v = fixture();
    v["observation"]["0"] = json!(1);
    let r = run(&v);
    assert_eq!(r["consequences"][0]["next_distance_status"], "INAPPLICABLE");
    assert_eq!(r["consequences"][1]["next_state"], json!([1, 1]));
    assert_eq!(r["consequences"][1]["actual_effects"], json!([]));
    assert_eq!(r["decision"]["reason"], "ALREADY_GOAL");
}
#[test]
fn sudoku_constraint_and_domain_membership() {
    let mut v = fixture();
    v["slots"] = json!((0..16).map(|i| i.to_string()).collect::<Vec<_>>());
    v["domains"] = json!(vec![vec![0, 1, 2, 3, 4]; 16]);
    v["validity"] = json!("sudoku4");
    v["observation"] = json!(
        (0..16)
            .map(|i| (i.to_string(), 0))
            .collect::<std::collections::BTreeMap<_, _>>()
    );
    v["complete_slots"] = json!((0..16).map(|i| i.to_string()).collect::<Vec<_>>());
    let f = input::parse(&v.to_string(), 0).unwrap();
    let w = World::new(&f);
    let mut s = [0u8; 16];
    s[0] = 1;
    s[5] = 1;
    assert!(!w.valid(&s));
    s[5] = 2;
    assert!(w.valid(&s));
    s[5] = 9;
    assert!(!w.valid(&s));
}
#[test]
fn missing_binding_does_not_silently_become_unbound() {
    let mut v = fixture();
    v["actions"][0].as_object_mut().unwrap().remove("binding");
    assert!(input::parse(&v.to_string(), 0).is_err());
}
