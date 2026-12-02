//! New validation boundary reuses sealed v01 source without editing it.
#[allow(dead_code)]
#[path = "../../frizz-bank-v4-engine-v01/src/input.rs"]
mod input;
#[allow(dead_code)]
#[path = "../../frizz-bank-v4-engine-v01/src/world.rs"]
mod world;
use anyhow::{Result, bail};
use serde_json::json;
use std::{
    fs::File,
    io::{BufWriter, Write},
};

fn main() -> Result<()> {
    let args: Vec<_> = std::env::args().collect();
    if args.len() != 3 {
        bail!("Usage: frizz-semantic-validator-v02 FRAMES.jsonl NEW_RECEIPTS.jsonl");
    }
    let file = File::open(&args[1])?;
    // Only immutable request spool files may be mapped during validation.
    let map = unsafe { memmap2::MmapOptions::new().map(&file)? };
    let mut out = BufWriter::new(File::create_new(&args[2])?);
    let mut begin = 0;
    let mut index = 0;
    for end in memchr::memchr_iter(b'\n', &map).chain(std::iter::once(map.len())) {
        let line = &map[begin..end];
        begin = end + 1;
        if line.is_empty() {
            continue;
        }
        let validation = std::str::from_utf8(line)
            .map_err(anyhow::Error::from)
            .and_then(|text| {
                let frame = input::parse(text, 0)?;
                let world = world::World::new(&frame);
                let (states, missing) = world.completions()?;
                Ok((states.len(), missing))
            });
        let receipt = match validation {
            Ok((n, missing)) => {
                json!({"index":index,"valid":true,"completion_states":n,"missing_slots":missing})
            }
            Err(e) => json!({"index":index,"valid":false,"reason":e.to_string()}),
        };
        serde_json::to_writer(&mut out, &receipt)?;
        out.write_all(b"\n")?;
        index += 1;
    }
    out.flush()?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn fixture() -> serde_json::Value {
        json!({"lane":"policy_tools","slots":["consent"],"domains":[[0,1]],
            "observation":{"0":0},"complete_slots":["0"],"goal":[[0,"eq",1]],
            "offered_actions":["w"],"actions":[{"id":"w","type":"WAIT",
            "preconditions":[],"permission":[],"effects":[],"environment_cost":1,
            "policy_cost":0,"binding":null}]})
    }

    #[test]
    fn explicit_false_is_not_unknown() {
        let frame = input::parse(&fixture().to_string(), 0).unwrap();
        let (states, missing) = world::World::new(&frame).completions().unwrap();
        assert_eq!(states.len(), 1);
        assert!(missing.is_empty());
    }

    #[test]
    fn absent_slot_retains_both_completions() {
        let mut value = fixture();
        value["observation"] = json!({});
        value["complete_slots"] = json!([]);
        let frame = input::parse(&value.to_string(), 0).unwrap();
        let (states, missing) = world::World::new(&frame).completions().unwrap();
        assert_eq!(states.len(), 2);
        assert_eq!(missing, vec![0]);
    }

    #[test]
    fn hidden_fields_fail_closed() {
        let mut value = fixture();
        value["hidden_truth"] = json!(1);
        assert!(input::parse(&value.to_string(), 0).is_err());
    }

    #[test]
    fn inconsistent_completeness_fails_closed() {
        let mut value = fixture();
        value["complete_slots"] = json!([]);
        assert!(input::parse(&value.to_string(), 0).is_err());
    }

    #[test]
    fn duplicate_keys_fail_closed() {
        let text = fixture().to_string().replace(
            "\"lane\":\"policy_tools\"",
            "\"lane\":\"policy_tools\",\"lane\":\"planning\"",
        );
        assert!(input::parse(&text, 0).is_err());
    }

    #[test]
    fn invalid_assignment_fails_closed() {
        let mut value = fixture();
        value["actions"][0]["effects"] = json!([[0, 2]]);
        assert!(input::parse(&value.to_string(), 0).is_err());
    }
}
