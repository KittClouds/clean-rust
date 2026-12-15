use std::fs;

use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use tempfile::TempDir;
use wtns::compare_scoped;

const INITIAL: &str = "## Decision\r\n\r\nAdopt **Quill 2.0** for the first archival slice.\r\n\r\nThis is a narrow decision for CPU inference over reports. It is not a claim that Quill wins GPU training. Those require separate spikes.\r\n\r\n## Scope guard\r\n\r\nQuill is intentionally integrated as an isolated spike crate, not as a workspace dependency. ";
const PRIOR: &str = "Promotion requires a model artifact contract and a training spike.";
const PREREQUISITES: &str = "Frozen Model Archive v2 now supplies the model contract;\r\nthe isolated Quill Trainer v2 now proves deterministic training and direct artifact emission.";

fn sha(raw: &[u8]) -> String {
    format!("{:x}", Sha256::digest(raw))
}

fn input(before: &str, after: &str, subject: &str, facets: &[&str]) -> (TempDir, Value) {
    let folder = tempfile::tempdir().unwrap();
    let source = |side: &str, text: &str| {
        let name = format!("{side}.md");
        fs::write(folder.path().join(&name), text).unwrap();
        json!({
            "source_id": "records", "version_id": side, "path": name,
            "sha256": sha(text.as_bytes()),
        })
    };
    let request = json!({
        "pair": {"subject": subject, "before": source("before", before), "after": source("after", after)},
        "question": "What changed, and what scope remained?",
        "facets": facets,
    });
    (folder, request)
}

fn result(before: &str, after: &str, subject: &str, facets: &[&str]) -> Value {
    let (root, request) = input(before, after, subject, facets);
    serde_json::to_value(
        compare_scoped(serde_json::from_value(request).unwrap(), root.path()).unwrap(),
    )
    .unwrap()
}

#[test]
fn two_finding_dimensions_coexist_on_a_renamed_runtime() {
    let before = format!("{INITIAL}{PRIOR}");
    let after = format!("{INITIAL}{PREREQUISITES}\r\n\r\nNotes from Montréal.\r\n");
    let out = result(&before, &after, "Quill", &["PREREQUISITES", "INTEGRATION"]);
    assert_eq!(out["findings"][0]["outcome"], "REPORTED_CHANGE");
    assert_eq!(out["findings"][1]["outcome"], "NO_SUPPORTED_CHANGE");
    assert_eq!(out["governing"]["outcome"], "AUTHORITY_UNRESOLVED");
    assert!(out["governing"]["current_state"].is_null());
    let spans = out["trace_spans"].as_array().unwrap();
    for row in spans {
        let raw = if row["side"] == "BEFORE" {
            before.as_bytes()
        } else {
            after.as_bytes()
        };
        let e = &row["evidence"];
        let start = e["byte_start"].as_u64().unwrap() as usize;
        let end = e["byte_end"].as_u64().unwrap() as usize;
        assert_eq!(e["span_sha256"], sha(&raw[start..end]));
        assert_eq!(e["snippet"], std::str::from_utf8(&raw[start..end]).unwrap());
    }
    for facet in out["findings"].as_array().unwrap() {
        for claim in facet["claim_ids"].as_array().unwrap() {
            let row = &out["interpretations"][claim.as_u64().unwrap() as usize];
            let span = &spans[row["evidence_span_id"].as_u64().unwrap() as usize];
            assert_eq!(row["side"], span["side"]);
        }
    }
}

#[test]
fn moving_a_claim_under_a_conditional_heading_removes_the_readiness_finding() {
    let before = format!("{INITIAL}{PRIOR}");
    let after = format!("{INITIAL}\n\n## If approved\n\n{PREREQUISITES}");
    let out = result(&before, &after, "Quill", &["PREREQUISITES", "INTEGRATION"]);
    assert_eq!(out["findings"][0]["outcome"], "UNESTABLISHED");
    assert_eq!(out["findings"][1]["outcome"], "NO_SUPPORTED_CHANGE");
}

#[test]
fn a_changed_or_conflicting_scope_cannot_be_reported_as_unchanged() {
    let before = format!("{INITIAL}{PRIOR}");
    let changed = INITIAL.replace(
        "an isolated spike crate, not as a workspace dependency",
        "a workspace dependency, not as an isolated spike crate",
    );
    for after in [
        format!("{changed}{PREREQUISITES}"),
        format!("{INITIAL}{PREREQUISITES}\n\n{changed}{PREREQUISITES}"),
    ] {
        let out = result(&before, &after, "Quill", &["INTEGRATION"]);
        assert_eq!(out["findings"][0]["outcome"], "UNESTABLISHED");
        assert!(out["governing"]["current_state"].is_null());
    }
}

#[test]
fn a_receipt_needs_report_context_and_an_operative_presentation_scope() {
    let before = "# Kite-7\n\nThis is a proposed build assignment.";
    let status =
        "**Disposition: QUALIFIED CONSTRUCTION CURRICULUM (Full 90-Family Target Attained).**";
    let guard = "**Boundaries:** Both implementations were authored by the same builder agent, independent audit was performed by a verifier, not external human reviewers. All 3 partitions are construction-visible; zero learned models were trained or evaluated, and transfer remains construction-only.";
    let fenced = "\x60\x60\x60text\nUNTOUCHED_CONFIRMATION_ELIGIBLE=false\n\x60\x60\x60";
    let supported = format!("# Kite-7\n\n{status}\n\n{fenced}\n\n{guard}");
    let out = result(
        before,
        &supported,
        "Kite-7",
        &["CONSTRUCTION", "QUALIFICATION_LIMITS"],
    );
    assert_eq!(out["findings"][0]["outcome"], "REPORTED_CHANGE");
    assert!(
        out["interpretations"]
            .as_array()
            .unwrap()
            .iter()
            .any(|a| { a["predicate"] == "RECEIPT_FIELD" && a["negative"] == true })
    );
    let example = format!("# Kite-7\n\n## Examples\n\n{status}\n\n{fenced}\n\n{guard}");
    let example_result = result(before, &example, "Kite-7", &["CONSTRUCTION"]);
    assert_eq!(example_result["findings"][0]["outcome"], "UNESTABLISHED");
    assert!(
        !example_result["interpretations"]
            .as_array()
            .unwrap()
            .iter()
            .any(|a| { a["predicate"] == "RECEIPT_FIELD" })
    );
    let unfinished = format!(
        "# Kite-7\n\n{status}\n\n{guard}\n\n\x60\x60\x60text\nUNTOUCHED_CONFIRMATION_ELIGIBLE=false"
    );
    let unfinished_result = result(before, &unfinished, "Kite-7", &["CONSTRUCTION"]);
    assert_eq!(unfinished_result["findings"][0]["outcome"], "UNESTABLISHED");
    assert!(
        unfinished_result["trace_spans"]
            .as_array()
            .unwrap()
            .iter()
            .any(|span| { span["reason"] == "unresolved_document_boundary" })
    );
    assert!(
        !unfinished_result["interpretations"]
            .as_array()
            .unwrap()
            .iter()
            .any(|a| { a["predicate"] == "RECEIPT_FIELD" })
    );
}

#[test]
fn pin_error_prevents_any_scoped_conclusion() {
    let (folder, request) = input(INITIAL, INITIAL, "Quill", &["INTEGRATION"]);
    fs::write(folder.path().join("after.md"), "changed").unwrap();
    assert!(compare_scoped(serde_json::from_value(request).unwrap(), folder.path()).is_err());
}
