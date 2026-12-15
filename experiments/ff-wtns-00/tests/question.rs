use std::fs;

use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use tempfile::TempDir;
use wtns::compare_question;

fn request(before: &str, after: &str, topic: Option<&str>, question: &str) -> (TempDir, Value) {
    let dir = tempfile::tempdir().unwrap();
    let source = |side: &str, text: &str| {
        let path = format!("{side}.md");
        fs::write(dir.path().join(&path), text).unwrap();
        json!({"source_id": "fixture", "version_id": side, "path": path,
               "sha256": format!("{:x}", Sha256::digest(text.as_bytes()))})
    };
    let body = json!({"pair": {
        "subject": topic, "before": source("before", before), "after": source("after", after)
    }, "question": question});
    (dir, body)
}

fn run(dir: &TempDir, input: Value) -> Value {
    serde_json::to_value(
        compare_question(serde_json::from_value(input).unwrap(), dir.path()).unwrap(),
    )
    .unwrap()
}

fn findings(result: &Value) -> &[Value] {
    result["findings"].as_array().unwrap()
}

#[test]
fn open_question_discovers_table_fields_and_preserves_changed_and_unchanged() {
    let before = "# Quill\r\n\r\n## Settings\r\n\r\n| Field | Value |\r\n|---|---|\r\n| Timeout | 30 seconds |\r\n| Integration scope | Isolated crate |\r\n";
    let after = before.replace("30 seconds", "45 seconds");
    let (dir, input) = request(
        before,
        &after,
        None,
        "What changed for Quill and what scope remained?",
    );
    let answer = run(&dir, input);
    assert_eq!(answer["subject"], "Quill");
    assert_eq!(answer["selection_mode"], "automatic");
    assert!(
        findings(&answer)
            .iter()
            .any(|f| f["label"] == "Timeout" && f["outcome"] == "REPORTED_CHANGE")
    );
    assert!(
        findings(&answer)
            .iter()
            .any(|f| f["label"] == "Integration scope" && f["outcome"] == "NO_SUPPORTED_CHANGE")
    );
    for span in answer["trace_spans"].as_array().unwrap() {
        let e = &span["evidence"];
        let raw = if span["side"] == "BEFORE" {
            before.as_bytes()
        } else {
            after.as_bytes()
        };
        let a = e["byte_start"].as_u64().unwrap() as usize;
        let z = e["byte_end"].as_u64().unwrap() as usize;
        assert_eq!(
            e["span_sha256"],
            format!("{:x}", Sha256::digest(&raw[a..z]))
        );
    }
}

#[test]
fn paired_explicit_decision_is_distinct_from_its_authority() {
    let before = "# Quill\n\nBoard approved Quill cutover.\n";
    let after = "# Quill\n\nBoard withdrew Quill cutover.\n\n## Example\n\nExample Board approved Quill cutover.\n";
    // Direct inverse phrasing is within the documented decision vocabulary.
    let after = after.replace(
        "Board withdrew Quill cutover",
        "Quill cutover was withdrawn",
    );
    let (dir, input) = request(
        before,
        &after,
        Some("Quill"),
        "What changed about Quill cutover and is this current?",
    );
    let answer = run(&dir, input);
    assert!(
        findings(&answer)
            .iter()
            .any(|f| f["label"] == "Quill cutover"
                && f["outcome"] == "REPORTED_CHANGE"
                && !f["adverse_evidence_refs"].as_array().unwrap().is_empty())
    );
    assert!(answer["governing"]["current_state"].is_null());
    assert_eq!(answer["governing"]["outcome"], "AUTHORITY_UNRESOLVED");
}

#[test]
fn conflicting_fields_and_conditional_decisions_withhold_current_state() {
    let before = "# Quill\n\nRelease status: staged\n";
    let after = "# Quill\n\nRelease status: active\nRelease status: rejected\n\nIf the Chair signs, then Quill is authorized.\n";
    let (dir, input) = request(
        before,
        after,
        Some("Quill"),
        "What changed in the release status?",
    );
    let answer = run(&dir, input);
    assert!(
        findings(&answer)
            .iter()
            .any(|f| f["label"] == "Release status" && f["outcome"] == "CONFLICT")
    );
    assert!(
        answer["documentary_atoms"]
            .as_array()
            .unwrap()
            .iter()
            .any(|r| r["commitment"] == "CONDITIONAL")
    );
    assert!(answer["governing"]["current_state"].is_null());
}

#[test]
fn trusted_explicit_policy_plus_attested_cutover_can_establish_governing_state() {
    let before = "Authority for production authority: Board\nV1 is the production authority.\n";
    let after = "Authority for production authority: Board\nV2 replaces V1 as the production authority, effective 2026-10-03.\n";
    let (dir, mut input) = request(
        before,
        after,
        Some("production authority"),
        "What governs production authority now?",
    );
    input["pair"]["as_of"] = json!("2026-10-04");
    input["pair"]["before"]["effective_from"] = json!("2026-10-01");
    for side in ["before", "after"] {
        input["pair"][side]["status"] = json!("operative");
        input["pair"][side]["authority"] = json!("Board");
    }
    let unauthenticated = run(&dir, input.clone());
    assert!(unauthenticated["governing"]["current_state"].is_null());
    input["governing_policy"] = json!({"subject":"production authority","authority":"Board",
                                       "trusted_source_ids":["fixture"]});
    let authorized = run(&dir, input.clone());
    assert_eq!(authorized["governing"]["outcome"], "SUPPORTED_CHANGE");
    assert_eq!(authorized["governing"]["current_state"]["value"], "V2");
    assert!(
        authorized["governing"]["evidence"]
            .as_array()
            .unwrap()
            .len()
            >= 3
    );
    input["pair"]["as_of"] = json!("2026-10-02");
    let prior = run(&dir, input);
    assert_eq!(prior["governing"]["current_state"]["value"], "V1");
}

#[test]
fn minimum_and_future_confirmation_are_preserved_as_separate_qualifications() {
    let text = "# Swift Corpus\n\nSuggested construction quotas are proposal defaults, not assertions of statistical power.\n\n| Primary cell | each split |\n|---|---|\n| ASK | At least 56 families per lane |\n\nFuture confirmatory work requires an independently held population.\n";
    let (dir, input) = request(
        text,
        text,
        Some("Swift Corpus"),
        "What are the qualification limits?",
    );
    let out = run(&dir, input);
    let rows = out["documentary_atoms"].as_array().unwrap();
    assert!(rows.iter().any(|a| a["kind"] == "QUOTA"
        && a["quantity"]["literal"] == "56"
        && a["quantity"]["unit"] == "families"
        && a["quantity"]["comparator"] == "MINIMUM"));
    assert!(rows.iter().any(|a| a["kind"] == "FUTURE_CONFIRMATION"
        && a["time_scope"] == "FUTURE"
        && a["commitment"] == "REQUIREMENT"));
}

#[test]
fn unicode_diagram_and_wrapped_status_do_not_break_scope_or_lose_continuations() {
    let before = "# Quill\n\n┌─ Diagram ─┐\n\nStatus: staged and deliberately unregistered\nfrom the live application.\n";
    let after =
        "# Quill\n\n┌─ Diagram ─┐\n\nStatus: registered in the app and live restart\nverified.\n";
    let (root, input) = request(
        before,
        after,
        Some("Quill"),
        "What changed about Quill's status?",
    );
    let out = run(&root, input);
    let status = findings(&out)
        .iter()
        .find(|row| row["label"] == "Status")
        .unwrap();
    assert_eq!(status["outcome"], "REPORTED_CHANGE");
    let explanation = status["statement"].as_str().unwrap();
    assert!(explanation.contains("from the live application"));
    assert!(explanation.contains("live restart verified"));
}
