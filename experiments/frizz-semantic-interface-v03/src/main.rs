//! Versioned orchestration, not a replacement for the sealed exact world engine.
#[allow(dead_code)]
#[path = "../../frizz-bank-v4-engine-v01/src/input.rs"]
mod input;
#[path = "../../frizz-bank-v4-engine-v01/src/solve.rs"]
mod solve;
#[path = "../../frizz-bank-v4-engine-v01/src/world.rs"]
mod world;
use anyhow::{Result, bail, ensure};
use serde_json::{Value, json};
use std::{
    fs::File,
    io::{BufWriter, Write},
};

fn extend(frame: &input::Frame) -> Result<Value> {
    let w = world::World::new(frame);
    let (states, missing) = w.completions()?;
    if missing.len() <= 1 {
        return Ok(json!({"status":"EXECUTED","result":solve::solve(frame)?,"extension":false}));
    }
    let graph = world::Search::build(&w, &states)?;
    let indices: hashbrown::HashMap<_, _> = frame
        .actions
        .iter()
        .enumerate()
        .map(|(i, a)| (a.id.as_str(), i))
        .collect();
    let offered: Vec<_> = frame
        .offered_actions
        .iter()
        .map(|id| indices[id.as_str()])
        .collect();
    let mut choices = Vec::with_capacity(states.len());
    let mut evidence = Vec::with_capacity(states.len());
    for s in &states {
        let values: Vec<_> = offered
            .iter()
            .map(|i| {
                if !w.permitted(s, *i) {
                    return None;
                }
                w.step(s, *i).and_then(|t| graph.distance(&t, 2)).map(|d| {
                    d + frame.actions[*i].environment_cost as u64
                        + frame.actions[*i].policy_cost as u64
                })
            })
            .collect();
        let mut best = Vec::new();
        if !w.goal(s)
            && let Some(min) = values.iter().flatten().min()
        {
            for (i, v) in offered.iter().zip(&values) {
                if v.as_ref() == Some(min) {
                    best.push(frame.actions[*i].id.clone());
                }
            }
        }
        best.sort();
        evidence.push(json!({"admissible_state":&s[..frame.slots.len()],"optimal_actions":best,"policy_action_values":values}));
        choices.push(best);
    }
    let common: Vec<_> = choices[0]
        .iter()
        .filter(|id| choices.iter().all(|c| c.contains(id)))
        .cloned()
        .collect();
    let conflicting = choices.iter().any(|c| c != &choices[0]);
    if !common.is_empty() || !conflicting {
        // V01 already supports these exact robust outcomes. Its complete evidence ABI is retained.
        let result = solve::solve(frame)?;
        ensure!(
            result["decision"]["optimal_actions"] == json!(common),
            "EXTENSION_PARITY"
        );
        return Ok(
            json!({"status":"EXECUTED","result":result,"extension":true,"completion_count":states.len()}),
        );
    }
    Ok(
        json!({"status":"NEEDS_WORLD_CLARIFICATION","result":null,"extension":true,
        "world_clarification":{"unresolved_slots":missing,"reason":"NO_COMMON_OFFERED_OPTIMUM",
            "completion_count":states.len(),"completion_evidence":evidence,
            "reachable_states":graph.states.len(),"physical_edges":graph.edge_count,
            "state_cap":world::CAP,"combination_cap":1000000,
            "source":"PUBLIC_CONSTRAINED_COMPLETIONS","not_bank_single_slot_ASK":true}}),
    )
}

fn row(text: &str, index: usize) -> Value {
    let result = input::parse(text, 0).and_then(|f| extend(&f));
    match result {
        Ok(mut r) => {
            r["index"] = json!(index);
            r
        }
        Err(e) => {
            let reason = e.to_string();
            let resource = reason.contains("CAP") || reason.contains("EXCEEDED");
            json!({"index":index,"status":if resource {"RESOURCE_LIMITED"} else {"INVALID_TYPED_WORLD"},"result":null,"issues":[reason]})
        }
    }
}

fn main() -> Result<()> {
    let args: Vec<_> = std::env::args().collect();
    if args.len() != 3 {
        bail!("Usage: frizz-multi-unknown-v03 FRAMES.jsonl NEW_RESULTS.jsonl");
    }
    let file = File::open(&args[1])?;
    // Request spools are immutable after publication; no mapped file is edited in place.
    let mapped = unsafe { memmap2::MmapOptions::new().map(&file)? };
    let mut out = BufWriter::new(File::create_new(&args[2])?);
    let mut begin = 0;
    let mut index = 0;
    for end in memchr::memchr_iter(b'\n', &mapped).chain(std::iter::once(mapped.len())) {
        let bytes = &mapped[begin..end];
        begin = end + 1;
        if bytes.is_empty() {
            continue;
        }
        let result = match std::str::from_utf8(bytes) {
            Ok(text) => row(text, index),
            Err(e) => {
                json!({"index":index,"status":"INVALID_TYPED_WORLD","result":null,"issues":[e.to_string()]})
            }
        };
        serde_json::to_writer(&mut out, &result)?;
        out.write_all(b"\n")?;
        index += 1;
    }
    out.flush()?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    fn fixture(consent_known: bool) -> Value {
        json!({"lane":"policy_tools","slots":["authenticated","consent","refunded","verified"],"domains":[[0,1],[0,1],[0,1],[0,1]],
            "observation":if consent_known {json!({"1":1,"2":0})} else {json!({"2":0})},
            "complete_slots":if consent_known {json!(["1","2"])} else {json!(["2"])},"goal":[[2,"eq",1]],"offered_actions":["refund"],
            "actions":[{"id":"refund","type":"REFUND","preconditions":[],"permission":[[1,"eq",1]],"effects":[[2,1]],
                "environment_cost":1,"policy_cost":0,"binding":null}]})
    }
    #[test]
    fn robust_act_not_fabricated_ask() {
        let r = row(&fixture(true).to_string(), 0);
        assert_eq!(r["status"], "EXECUTED");
        assert_eq!(r["result"]["decision"]["mode"], "ACT");
    }
    #[test]
    fn conflict_is_not_single_slot_ask() {
        let r = row(&fixture(false).to_string(), 0);
        assert_eq!(r["status"], "NEEDS_WORLD_CLARIFICATION");
        assert!(r["result"].is_null());
    }
    #[test]
    fn goal_already_satisfied_is_abstain() {
        let mut f = fixture(false);
        f["observation"] = json!({"2":1});
        let r = row(&f.to_string(), 0);
        assert_eq!(r["result"]["decision"]["mode"], "ABSTAIN");
    }
    #[test]
    fn coupled_completions_are_not_independent() {
        let mut f = fixture(false);
        f["slots"] = json!(["authenticated", "consent"]);
        f["domains"] = json!([[0, 1], [0, 1]]);
        f["goal"] = json!([[1, "eq", 1]]);
        f["observation"] = json!({});
        f["complete_slots"] = json!([]);
        f["validity"] = json!("distinct");
        f["actions"][0]["effects"] = json!([[1, 1]]);
        let p = input::parse(&f.to_string(), 0).unwrap();
        let (states, _) = world::World::new(&p).completions().unwrap();
        assert_eq!(states.len(), 2);
        assert!(states.iter().all(|s| s[0] != s[1]));
    }
    #[test]
    fn zero_completion_is_invalid() {
        let mut f = fixture(false);
        f["domains"][2] = json!([1]);
        assert_eq!(row(&f.to_string(), 0)["status"], "INVALID_TYPED_WORLD");
    }
    #[test]
    fn forbidden_action_is_never_committed() {
        let mut f = fixture(false);
        f["observation"] = json!({"1":0});
        f["complete_slots"] = json!(["1"]);
        let r = row(&f.to_string(), 0);
        assert_ne!(r["result"]["decision"]["mode"], "ACT");
    }
    #[test]
    fn set_valued_optima_stay_set_valued() {
        let mut f = fixture(true);
        let mut a = f["actions"][0].clone();
        a["id"] = json!("other");
        f["actions"].as_array_mut().unwrap().push(a);
        f["offered_actions"] = json!(["other", "refund"]);
        let r = row(&f.to_string(), 0);
        assert_eq!(
            r["result"]["decision"]["optimal_actions"],
            json!(["other", "refund"])
        );
        assert!(r["result"]["decision"]["selected_action"].is_null());
    }
    #[test]
    fn enumeration_resource_limit_is_explicit() {
        let mut f = fixture(false);
        f["slots"] = json!(["a", "b", "c", "d"]);
        f["domains"] = json!([
            (0..=255).collect::<Vec<u8>>(),
            (0..=255).collect::<Vec<u8>>(),
            (0..=255).collect::<Vec<u8>>(),
            (0..=255).collect::<Vec<u8>>()
        ]);
        f["observation"] = json!({});
        f["complete_slots"] = json!([]);
        assert_eq!(row(&f.to_string(), 0)["status"], "RESOURCE_LIMITED");
    }
}
