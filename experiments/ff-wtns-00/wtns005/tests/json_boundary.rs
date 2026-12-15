use serde_json::{Value, json};
use wtns_verify::strict_json::parse;

#[test]
fn duplicate_decoded_keys_are_rejected_at_every_object_depth() {
    for raw in [
        br#"{"id":1,"id":2}"#.as_slice(),
        br#"{"action":{"kind":"adopt","value":"a","\u0076alue":"b"}}"#,
        br#"{"witnesses":[{"evidence":{"byte_start":1,"byte_start":2}}]}"#,
        br#"[{"\uD83E\uDD8A":1,"\ud83e\udd8a":2}]"#,
    ] {
        assert!(
            parse::<Value>(raw)
                .unwrap_err()
                .to_string()
                .contains("duplicate")
        );
    }
    assert_eq!(
        parse::<Value>(br#"{"id":1,"nested":{"id":2}}"#).unwrap(),
        json!({"id":1, "nested":{"id":2}})
    );
}

#[test]
fn malformed_or_excessively_nested_json_is_rejected() {
    for raw in [
        "{} {}",
        "{\"x\":\"\\uD800\"}",
        "[{]",
        &format!("{}0{}", "[".repeat(512), "]".repeat(512)),
    ] {
        assert!(parse::<Value>(raw.as_bytes()).is_err(), "{raw}");
    }
}
