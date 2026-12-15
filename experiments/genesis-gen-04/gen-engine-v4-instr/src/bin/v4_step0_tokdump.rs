//! V4-04A/C Step 0 offline tokenisation (canonical tokenizer only; no retrieval).
//! Reads the V02 developmental bundle and emits, for each multi-witness query, the canonical query
//! tokens and canonical tokens of every witness span and semantic foil passage.
use std::fs::File;
use std::io::BufReader;

use gen_engine::pack_eval::tokenize_qps_exact;
use serde_json::{json, Value};

fn tok(text: &str) -> Vec<Value> {
    tokenize_qps_exact(text)
        .into_iter()
        .map(|t| json!([t.token, t.position, t.segment]))
        .collect()
}

fn main() {
    let path = r"C:\code land\clean-rust\experiments\genesis-gen-04\developmental-inputs\gen04-dev-v02-mechanism-discrimination-20261129\track1_bundle.json";
    let d: Value = serde_json::from_reader(BufReader::new(File::open(path).expect("bundle"))).expect("json");
    let mut out = Vec::new();
    for w in d["worlds"].as_array().expect("worlds") {
        let passages = w["packet"]["passages"].as_array().expect("passages");
        let by_id = |id: u64| -> &Value {
            passages.iter().find(|p| p["passage_id"].as_u64().or(p["id"].as_u64()) == Some(id)).expect("passage")
        };
        for q in w["packet"]["queries"].as_array().expect("queries") {
            let alts = q["witness_alternatives"].as_array().expect("alts");
            if !alts.iter().any(|a| a.as_array().map_or(false, |x| x.len() >= 2)) {
                continue;
            }
            let mut witnesses = Vec::new();
            for alt in alts {
                let mut spans = Vec::new();
                for sp in alt.as_array().expect("alt") {
                    let pid = sp["passage_id"].as_u64().expect("pid");
                    let p = by_id(pid);
                    let text = p["text"].as_str().expect("text");
                    let (s, e) = (sp["start_byte"].as_u64().unwrap() as usize, sp["end_byte"].as_u64().unwrap() as usize);
                    spans.push(json!({"passage_id": pid, "span_text_tokens": tok(&text[s..e]),
                                      "requires_attachment": sp["requires_attachment"], "passage_stale": p.get("is_stale_revision"),
                                      "revision_group": p.get("revision_group"), "attachment_bytes": p.get("attachment_bytes")}));
                }
                witnesses.push(Value::Array(spans));
            }
            let foils: Vec<Value> = q["semantic_foils"].as_array().map_or(vec![], |f| f.iter().map(|fo| {
                let pid = fo["passage_id"].as_u64().unwrap();
                let p = by_id(pid);
                json!({"passage_id": pid, "foil_reason": fo["foil_reason"], "stale_revision": fo["stale_revision"],
                       "passage_tokens": tok(p["text"].as_str().unwrap()), "revision_group": p.get("revision_group")})
            }).collect());
            out.push(json!({"world_id": w["world_id"], "query_id": q["query_id"], "family_id": q["family_id"],
                            "query_text": q["text"], "query_tokens": tok(q["text"].as_str().unwrap()),
                            "witness_alternatives": witnesses, "semantic_foils": foils}));
        }
    }
    println!("{}", serde_json::to_string(&json!({"schema": "genesis.v4_step0.tokdump/v1", "queries": out})).unwrap());
}
