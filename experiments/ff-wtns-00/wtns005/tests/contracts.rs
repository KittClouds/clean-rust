use ed25519_dalek::{Signer, SigningKey};
use serde_json::{Value, json};
use std::fs;
use tempfile::TempDir;
use wtns_verify::{
    authority::{DOMAIN, SignedEnvelope, Trust, envelope_digest},
    date,
    source::{PinnedPair, Region, SourcePin, digest, regions},
    verify,
};

fn fixture(before: &str, after: &str) -> (TempDir, Value) {
    let root = tempfile::tempdir().unwrap();
    let pin = |id: &str, text: &str| {
        let path = format!("{id}.txt");
        fs::write(root.path().join(&path), text).unwrap();
        json!({"path":path,"source_id":"record","version_id":id,"sha256":digest(text.as_bytes())})
    };
    let value = json!({"question":"What is the current setting?","subject":"Scheduler",
        "jurisdiction":"ops","scope":"deployment","as_of":"2026-11-10",
        "before":pin("old",before),"after":pin("new",after)});
    (root, value)
}

fn evidence(input: &Value, side: &str, text: &str) -> Value {
    let pin = &input[side];
    json!({"source_id":pin["source_id"],"version_id":pin["version_id"],
        "source_sha256":pin["sha256"],"byte_start":0,"byte_end":text.len(),
        "span_sha256":digest(text.as_bytes())})
}

fn evaluate(root: &TempDir, input: Value, trust: Option<&Trust>) -> Value {
    verify(serde_json::from_value(input).unwrap(), root.path(), trust).unwrap()
}

fn hex(data: &[u8]) -> String {
    data.iter().map(|byte| format!("{byte:02x}")).collect()
}

fn signed(value: Value, key: &SigningKey) -> SignedEnvelope {
    let payload = serde_json::to_string(&value).unwrap();
    let signature = key.sign(&[DOMAIN, payload.as_bytes()].concat());
    SignedEnvelope {
        payload,
        signature: hex(&signature.to_bytes()),
    }
}

fn authority_fixture(
    input: &Value,
    id: &str,
    date: &str,
    action: Value,
    prev: &[&str],
    witness: Value,
) -> Value {
    json!({"issuer":"operations","id":id,"jurisdiction":input["jurisdiction"],
        "subject":input["subject"],"scope":input["scope"],"effective_from":date,
        "action":action,"supersedes":prev,"witnesses":[{"role":"adoption_record","evidence":witness}]})
}

fn registry(input: &Value, key: &SigningKey, rows: &[SignedEnvelope]) -> Trust {
    serde_json::from_value(json!({
        "issuers":[{"id":"operations","public_key":hex(key.verifying_key().as_bytes()),
            "jurisdiction":input["jurisdiction"],"subject":input["subject"],"scope":input["scope"],
            "priority":10,"required_witnesses":["adoption_record"],
            "capabilities":["adopt","supersede","revoke"]}],
        "snapshot":{"jurisdiction":input["jurisdiction"],"subject":input["subject"],"scope":input["scope"],
            "as_of":input["as_of"],"envelope_digests":rows.iter().map(envelope_digest).collect::<Vec<_>>()},
    })).unwrap()
}

#[test]
fn checked_utf8_byte_boundaries_never_split_a_code_point() {
    for content in ["é\r\n┌", "🦊\r\n權\u{0300}", "plain\n", "é💜尾", "\r\n"] {
        let (root, input) = fixture(content, content);
        let old: SourcePin = serde_json::from_value(input["before"].clone()).unwrap();
        let new: SourcePin = serde_json::from_value(input["after"].clone()).unwrap();
        let pair = PinnedPair::read([&old, &new], root.path()).unwrap();
        for a in 0..=content.len() + 1 {
            for b in 0..=content.len() + 1 {
                let slice = content.get(a..b).filter(|s| !s.is_empty());
                let mut span = pair.docs[0].evidence(0..content.len()).span;
                span.byte_start = a;
                span.byte_end = b;
                span.span_sha256 = slice.map_or_else(String::new, |v| digest(v.as_bytes()));
                assert_eq!(
                    pair.verify(&span).is_ok(),
                    slice.is_some(),
                    "{content:?} {a}..{b}"
                );
            }
        }
    }
}

#[test]
fn unicode_fence_boundaries_and_crlf_are_exact() {
    let cases = [
        ("┌────┐\r\ntext\r\n~~~txt\r\né\r\n~~~\r\n", Region::Literal),
        ("🦊~~~\r\n~~~\r\né\r\n~~\r\n", Region::UnresolvedBoundary),
        (
            "\x60\x60\x60\x60text\r\n多字节\r\n\x60\x60\x60\r\n",
            Region::UnresolvedBoundary,
        ),
    ];
    for (text, last) in cases {
        let (root, input) = fixture(text, text);
        let a = serde_json::from_value(input["before"].clone()).unwrap();
        let b = serde_json::from_value(input["after"].clone()).unwrap();
        let pair = PinnedPair::read([&a, &b], root.path()).unwrap();
        let blocks = regions(&pair.docs[0]);
        assert_eq!(blocks.last().unwrap().0, last);
        for (_, range) in blocks {
            assert!(pair.verify(&pair.docs[0].evidence(range).span).is_ok());
        }
    }
}

#[test]
fn valid_quote_does_not_verify_invented_meaning_or_authority() {
    let old = "Proposed for next quarter.\r\n";
    let new = "The proposal was withdrawn.";
    let (root, mut input) = fixture(old, new);
    input["proposals"] = json!([{"id":"valid-citation","proposer":"model","facet":"release","role":"assertion",
        "polarity":"affirmed","proposition":"The release is authorized and deployed.","scope":"deployment",
        "evidence":[evidence(&input,"after",new)]}]);
    let r = evaluate(&root, input, None);
    assert_eq!(r["proposals"][0]["source_bytes"], "verified");
    assert_eq!(r["proposals"][0]["semantic_status"], "proposed");
    assert_eq!(r["documentary"][0]["outcome"], "unresolved");
    assert!(r["governing"]["state"].is_null());
}

#[test]
fn structured_records_support_model_free_change_and_visible_conflict() {
    let row = |literal: &str, negative: bool| {
        json!({"facet":"quota","scope":"deployment",
        "role":if negative {"adverse"} else {"assertion"},"polarity":if negative {"denied"} else {"affirmed"},
        "value":{"kind":"quantity","comparator":"minimum","literal":literal,"unit":"families"}}).to_string()
    };
    let before = row("24", false);
    let after = row("32", false);
    for (after, expected) in [
        (after.clone(), "changed"),
        (format!("{after}\r\n{}", row("32", true)), "conflict"),
        (row("32..3", false), "unresolved"),
    ] {
        let (root, mut input) = fixture(&before, &after);
        input["structured"] = json!(true);
        let r = evaluate(&root, input, None);
        assert_eq!(r["documentary"][0]["outcome"], expected);
        assert!(r["governing"]["state"].is_null());
    }
}

#[test]
fn authenticated_scope_cutover_is_temporal_and_revocation_is_permanent() {
    let old = "Witness α";
    let new = "Witness β";
    let (root, mut input) = fixture(old, new);
    let key = SigningKey::from_bytes(&[42; 32]);
    let make = |id, date, value, previous| {
        signed(
            authority_fixture(
                &input,
                id,
                date,
                json!({"kind":"adopt","value":value}),
                previous,
                evidence(&input, "after", new),
            ),
            &key,
        )
    };
    let a = make("a", "2026-10-01", "V1", &[]);
    let b = make("b", "2026-11-02", "V2", &["a"]);
    let revoke = signed(
        authority_fixture(
            &input,
            "c",
            "2026-11-12",
            json!({"kind":"revoke","target":"b"}),
            &[],
            evidence(&input, "after", new),
        ),
        &key,
    );
    let rows = [a, b, revoke];
    for (when, expected) in [
        ("2026-11-01", json!("V1")),
        ("2026-11-02", json!("V2")),
        ("2026-11-12", Value::Null),
    ] {
        input["as_of"] = json!(when);
        input["authority"] = json!(rows);
        let trust = registry(&input, &key, &rows);
        let result = evaluate(&root, input.clone(), Some(&trust));
        assert_eq!(result["governing"]["state"], expected);
        assert!(result["proposals"].as_array().unwrap().is_empty());
    }
    let trust = registry(&input, &key, &rows);
    input["authority"] = json!(&rows[..2]);
    assert_eq!(
        evaluate(&root, input, Some(&trust))["governing"]["reason"],
        "authority_snapshot_incomplete_or_wrong_scope"
    );
}

#[test]
fn newer_wording_forgery_missing_witness_and_equal_precedence_conflict_abstain() {
    let old = "Approved prose";
    let new = "Newer claim of authority";
    let (root, mut input) = fixture(old, new);
    let legit = SigningKey::from_bytes(&[19; 32]);
    let forgery = SigningKey::from_bytes(&[20; 32]);
    let raw = |id, date, value| {
        authority_fixture(
            &input,
            id,
            date,
            json!({"kind":"adopt","value":value}),
            &[],
            evidence(&input, "after", new),
        )
    };
    let both = [
        signed(raw("old", "2026-10-01", "V1"), &legit),
        signed(raw("new", "2026-11-01", "V2"), &legit),
    ];
    let invalid = [signed(raw("new", "2026-11-01", "V2"), &forgery)];
    let mut without = raw("new", "2026-11-01", "V2");
    without["witnesses"][0]["role"] = json!("informal_note");
    let missing = [signed(without, &legit)];
    for (rows, outcome) in [
        (&both[..], "conflict"),
        (&invalid[..], "authority_unresolved"),
        (&missing[..], "authority_unresolved"),
    ] {
        input["authority"] = json!(rows);
        let trusted = registry(&input, &legit, rows);
        let r = evaluate(&root, input.clone(), Some(&trusted));
        assert_eq!(r["governing"]["outcome"], outcome);
        assert!(r["governing"]["state"].is_null());
    }
    assert!(date("2028-02-29") && !date("2026-02-29") && !date("2026-11-31"));
}
