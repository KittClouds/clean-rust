use std::{fs, process::Command};

use serde_json::{Value, json};
use sha2::{Digest, Sha256};

fn hash(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}

fn source(path: &str, version: &str, text: &str) -> Value {
    json!({
        "source_id": "release-record", "version_id": version, "path": path,
        "sha256": hash(text.as_bytes()), "status": "operative", "authority": "ReleaseBoard"
    })
}

fn fixture(old: &str, new: &str) -> (tempfile::TempDir, Value) {
    let dir = tempfile::tempdir().unwrap();
    fs::write(dir.path().join("before.txt"), old).unwrap();
    fs::write(dir.path().join("after.txt"), new).unwrap();
    let request = json!({
        "subject": "production authority", "before": source("before.txt", "v1", old),
        "after": source("after.txt", "v2", new)
    });
    (dir, request)
}

fn compare(dir: &tempfile::TempDir, request: Value) -> Value {
    let request = serde_json::from_value(request).unwrap();
    serde_json::to_value(wtns::compare(request, dir.path()).unwrap()).unwrap()
}

const OLD: &str = "V1 is the production authority.\n";
const CUTOVER: &str = "V2 replaces V1 as the production authority, effective 2026-08-11.\n";

fn scope(request: &mut Value, at: &str) {
    request["as_of"] = json!(at);
    request["before"]["effective_from"] = json!("2026-07-01");
}

#[test]
fn wording_only_diff() {
    let (dir, req) = fixture(OLD, "Production authority: V1\r\n");
    let out = compare(&dir, req);
    assert_eq!(out["outcome"], "NO_SUPPORTED_CHANGE");
    assert_eq!(out["wording_changed"], true);
    assert_eq!(out["factual_change"], false);
    assert_eq!(out["authority_change"], false);
    assert_eq!(out["current_state"]["value"], "V1");
}

#[test]
fn authoritative_factual_cutover_is_as_of_sensitive() {
    let (dir, mut req) = fixture(OLD, CUTOVER);
    let undated = compare(&dir, req.clone());
    assert_eq!(undated["outcome"], "INSUFFICIENT_EVIDENCE");
    scope(&mut req, "2026-08-10");
    let before = compare(&dir, req.clone());
    assert_eq!(before["outcome"], "NO_SUPPORTED_CHANGE");
    assert_eq!(before["current_state"]["value"], "V1");
    scope(&mut req, "2026-08-11");
    let after = compare(&dir, req);
    assert_eq!(after["outcome"], "SUPPORTED_CHANGE");
    assert_eq!(after["factual_change"], true);
    assert_eq!(after["authority_change"], false);
    assert_eq!(after["current_state"]["value"], "V2");
    assert_eq!(
        after["factual_transition"]["evidence"]["snippet"],
        CUTOVER.trim_end()
    );
}

#[test]
fn one_span_can_support_prior_replacement_and_transition() {
    let (dir, mut req) = fixture("", CUTOVER);
    scope(&mut req, "2026-08-11");
    let out = compare(&dir, req);
    assert_eq!(out["outcome"], "SUPPORTED_CHANGE");
    assert_eq!(out["prior_claims"][0]["value"], "V1");
    assert_eq!(
        out["prior_claims"][0]["evidence"],
        out["replacement_claims"][0]["evidence"]
    );
    assert_eq!(
        out["prior_claims"][0]["evidence"],
        out["factual_transition"]["evidence"]
    );
}

#[test]
fn authority_can_change_with_identical_claim_wording() {
    let after = "V1 is the production authority.\nAuthority for production authority transfers from ReleaseBoard to Operations, effective 2026-08-11.\n";
    let (dir, mut req) = fixture(OLD, after);
    scope(&mut req, "2026-08-11");
    req["after"]["authority"] = json!("Operations");
    let out = compare(&dir, req);
    assert_eq!(out["outcome"], "SUPPORTED_CHANGE");
    assert_eq!(out["current_state"]["authority"], "Operations");
    assert_eq!(out["wording_changed"], false);
    assert_eq!(out["factual_change"], false);
    assert_eq!(out["authority_change"], true);
}

#[test]
fn missing_context_does_not_hide_an_operative_conflict() {
    let (dir, mut req) = fixture(OLD, "V2 is the production authority.\nUnparsed context.\n");
    req["after"]["authority"] = json!("Operations");
    let out = compare(&dir, req);
    assert_eq!(out["outcome"], "CONFLICT");
    assert_eq!(out["missing_obligations"].as_array().unwrap().len(), 2);
    assert!(!out["unresolved_authority"].as_array().unwrap().is_empty());
    assert!(out["current_state"].is_null());
    assert!(out["unread_spans"][0].get("snippet").is_none());
}

#[test]
fn missing_claim_does_not_hide_authority_dispute() {
    let (dir, mut req) = fixture(OLD, "A missing clause.\n");
    req["after"]["authority"] = json!("Operations");
    let out = compare(&dir, req);
    assert_eq!(out["outcome"], "AUTHORITY_UNRESOLVED");
    assert_eq!(out["missing_obligations"][0], "replacement_state");
    assert!(out["current_state"].is_null());
}

#[test]
fn explicit_proposal_cannot_displace_operative_state() {
    let (dir, mut req) = fixture(OLD, "V2 is the production authority.\n");
    req["after"]["status"] = json!("proposal");
    let out = compare(&dir, req);
    assert_eq!(out["outcome"], "NO_SUPPORTED_CHANGE");
    assert_eq!(out["current_state"]["value"], "V1");
    assert_eq!(out["replacement_claims"][0]["value"], "V2");
    assert_eq!(out["sources"][1]["status"], "proposal");
}

#[test]
fn absent_replacement_with_unknown_status_is_missing_evidence() {
    let (dir, mut req) = fixture(OLD, "");
    req["after"]["status"] = json!("unknown");
    let out = compare(&dir, req);
    assert_eq!(out["outcome"], "INSUFFICIENT_EVIDENCE");
    assert_eq!(out["missing_obligations"], json!(["replacement_state"]));
}

#[test]
fn quotes_and_conditions_do_not_become_facts() {
    for after in [
        "Production authority: V2 if testing passes",
        "V2 is not the production authority.",
        "Memo: \"V2 is the production authority.\"",
        "Draft only.\nV2 replaces V1 as the production authority, effective 2026-08-11.",
    ] {
        let (dir, mut req) = fixture(OLD, after);
        scope(&mut req, "2026-08-11");
        let out = compare(&dir, req);
        assert!(out["current_state"].is_null(), "{after}");
        assert_eq!(out["outcome"], "INSUFFICIENT_EVIDENCE", "{after}");
    }
}

#[test]
fn expiry_does_not_restore_prior_state() {
    let (dir, mut req) = fixture(OLD, CUTOVER);
    scope(&mut req, "2026-09-01");
    req["after"]["effective_until"] = json!("2026-09-01");
    let out = compare(&dir, req);
    assert_eq!(out["outcome"], "INSUFFICIENT_EVIDENCE");
    assert!(out["current_state"].is_null());
}

#[test]
fn exact_original_utf8_crlf_spans_with_repeated_text() {
    let raw = "  Production authority: \"Équipe Nord\"\r\n\r\n  Production authority: \"Équipe Nord\"\r\n";
    let (dir, req) = fixture(raw, raw);
    let out = compare(&dir, req);
    let spans = out["prior_claims"].as_array().unwrap();
    assert_eq!(spans.len(), 2);
    assert_ne!(
        spans[0]["evidence"]["byte_start"],
        spans[1]["evidence"]["byte_start"]
    );
    for claim in spans {
        let e = &claim["evidence"];
        let start = e["byte_start"].as_u64().unwrap() as usize;
        let end = e["byte_end"].as_u64().unwrap() as usize;
        assert_eq!(&raw[start..end], e["snippet"].as_str().unwrap());
        assert_eq!(hash(&raw.as_bytes()[start..end]), e["span_sha256"]);
        assert_eq!(e["source_sha256"], hash(raw.as_bytes()));
    }
}

#[test]
fn cli_smoke_replays_and_rejects_edited_pin() {
    let (dir, mut req) = fixture(OLD, CUTOVER);
    scope(&mut req, "2026-08-11");
    let path = dir.path().join("request.json");
    fs::write(&path, serde_json::to_vec(&req).unwrap()).unwrap();
    let invoke = || {
        Command::new(env!("CARGO_BIN_EXE_wtns"))
            .arg("compare")
            .arg(&path)
            .output()
            .unwrap()
    };
    let first = invoke();
    assert!(first.status.success());
    assert_eq!(first.stdout, invoke().stdout);
    assert_eq!(
        serde_json::from_slice::<Value>(&first.stdout).unwrap()["outcome"],
        "SUPPORTED_CHANGE"
    );
    fs::write(dir.path().join("after.txt"), b"modified").unwrap();
    let refused = invoke();
    assert!(!refused.status.success());
    assert!(refused.stdout.is_empty());
    assert!(String::from_utf8_lossy(&refused.stderr).contains("SHA-256 mismatch"));
}

#[test]
fn invalid_utf8_and_invalid_calendar_date_refuse_issuance() {
    let (dir, mut req) = fixture(OLD, CUTOVER);
    req["as_of"] = json!("2026-02-29");
    let err = |r: Value| {
        wtns::compare(serde_json::from_value(r).unwrap(), dir.path())
            .err()
            .unwrap()
            .to_string()
    };
    assert!(err(req.clone()).contains("invalid subject or as_of"));
    req["as_of"] = json!("2028-02-29");
    let invalid = [0xff];
    fs::write(dir.path().join("after.txt"), invalid).unwrap();
    req["after"]["sha256"] = json!(hash(&invalid));
    assert!(err(req).contains("utf-8"));
}

#[test]
fn same_version_cannot_supply_conflicting_authority_metadata() {
    let (dir, mut req) = fixture(OLD, OLD);
    req["after"]["version_id"] = json!("v1");
    req["after"]["authority"] = json!("Operations");
    let error = wtns::compare(serde_json::from_value(req).unwrap(), dir.path())
        .err()
        .unwrap();
    assert!(error.to_string().contains("conflicting pins or metadata"));
}

fn markdown(dir: &tempfile::TempDir, request: Value) -> Value {
    let request = serde_json::from_value(request).unwrap();
    serde_json::to_value(wtns::compare_markdown(request, dir.path()).unwrap()).unwrap()
}

#[test]
fn markdown_cutover_keeps_context_and_exact_spans() {
    let raw = "# Production authority\r\n\r\n- **V1 was replaced by V2 as the production authority, effective 2026-08-11.**\r\n\r\n## Benchmarks\r\nÉquipe measured 18 ms.\r\n";
    let (dir, mut req) = fixture(OLD, raw);
    scope(&mut req, "2026-08-11");
    let out = markdown(&dir, req.clone());
    assert_eq!(compare(&dir, req)["outcome"], "INSUFFICIENT_EVIDENCE");
    assert_eq!(out["decision"]["outcome"], "SUPPORTED_CHANGE");
    let transition = &out["decision"]["factual_transition"];
    assert_eq!(transition["from"], "V1");
    assert_eq!(transition["to"], "V2");
    let span = &transition["evidence"];
    let start = span["byte_start"].as_u64().unwrap() as usize;
    let end = span["byte_end"].as_u64().unwrap() as usize;
    assert_eq!(&raw[start..end], span["snippet"].as_str().unwrap());
    assert_eq!(hash(&raw.as_bytes()[start..end]), span["span_sha256"]);
    assert!(
        out["excluded_spans"]
            .as_array()
            .unwrap()
            .iter()
            .any(|row| { row["reason"] == "auxiliary_section_without_claim_link" })
    );
}

#[test]
fn markdown_scope_does_not_hide_known_fact_conflict() {
    let raw = "# Production authority\nProduction authority: V1\n## Benchmarks\nProduction authority: V2\n";
    let (dir, req) = fixture(OLD, raw);
    let out = markdown(&dir, req);
    assert_eq!(out["decision"]["outcome"], "CONFLICT");
    assert_eq!(
        out["decision"]["replacement_claims"]
            .as_array()
            .unwrap()
            .len(),
        2
    );
}

#[test]
fn markdown_auxiliary_link_and_unknown_sections_remain_blocking() {
    for line in [
        "V2 failed acceptance.",
        "The service was rolled back.",
        "Production authority may be V3.",
    ] {
        let raw = format!("{CUTOVER}\n## Benchmarks\n{line}\n");
        let (dir, mut req) = fixture(OLD, &raw);
        scope(&mut req, "2026-08-11");
        let out = markdown(&dir, req);
        assert_eq!(
            out["decision"]["outcome"], "INSUFFICIENT_EVIDENCE",
            "{line}"
        );
        assert_eq!(out["decision"]["unread_spans"].as_array().unwrap().len(), 1);
    }
    let raw = format!("{CUTOVER}\n## Other\nA qualifier remains.\n");
    let (dir, mut req) = fixture(OLD, &raw);
    scope(&mut req, "2026-08-11");
    assert_eq!(
        markdown(&dir, req)["decision"]["outcome"],
        "INSUFFICIENT_EVIDENCE"
    );
}

#[test]
fn markdown_distinguishes_caller_asserted_and_text_attested_authority() {
    let raw = "# Production authority\n- **Authority for production authority:** ReleaseBoard\nProduction authority: V1\n";
    let (dir, req) = fixture(OLD, raw);
    let out = markdown(&dir, req.clone());
    assert_eq!(out["authority"][0]["basis"], "caller_asserted");
    assert!(out["authority"][0]["source_established_authority"].is_null());
    assert_eq!(out["authority"][1]["basis"], "source_attested");
    assert_eq!(
        out["authority"][1]["source_established_authority"],
        "ReleaseBoard"
    );
    assert_eq!(
        out["authority"][1]["source_attestations"][0][1]["snippet"],
        "- **Authority for production authority:** ReleaseBoard"
    );
    let mut changed = req;
    changed["after"]["authority"] = json!("Operations");
    let disputed = markdown(&dir, changed);
    assert_eq!(disputed["decision"]["outcome"], "AUTHORITY_UNRESOLVED");
    assert_eq!(disputed["authority"][1]["basis"], "disputed");
    assert!(disputed["decision"]["current_state"].is_null());
}

#[test]
fn markdown_draft_does_not_override_or_resolve_authority() {
    let raw = "# Production authority\nRecord status: draft\nV2 is proposed as the production authority.\n";
    let (dir, mut req) = fixture(OLD, raw);
    assert_eq!(
        markdown(&dir, req.clone())["decision"]["outcome"],
        "AUTHORITY_UNRESOLVED"
    );
    req["after"]["status"] = json!("proposal");
    let out = markdown(&dir, req);
    assert_eq!(out["decision"]["outcome"], "NO_SUPPORTED_CHANGE");
    assert_eq!(out["proposed_claims"][0]["value"], "V2");
    assert_eq!(out["decision"]["current_state"]["value"], "V1");

    let (dir, req) = fixture(
        OLD,
        "Record status: draft\nV2 is the production authority.\n",
    );
    let disputed = markdown(&dir, req);
    assert_eq!(disputed["decision"]["outcome"], "AUTHORITY_UNRESOLVED");
    assert!(
        !disputed["decision"]["conflicts"]
            .as_array()
            .unwrap()
            .is_empty()
    );
}

#[test]
fn markdown_negation_and_examples_keep_distinct_status() {
    let raw = "# Production authority\nProduction authority: V1\n## Examples\n> Production authority: V3\n```text\nProduction authority: V2\n```\n### Reproduction\nProduction authority: V4\n## Status\n<!--\nProduction authority: V5\n-->\n";
    let (dir, req) = fixture(OLD, raw);
    let out = markdown(&dir, req);
    assert_eq!(out["decision"]["outcome"], "NO_SUPPORTED_CHANGE");
    assert_eq!(
        out["decision"]["replacement_claims"]
            .as_array()
            .unwrap()
            .len(),
        1
    );
    let raw = "# Production authority\nProduction authority: V1\nV1 is not the production authority.\nUnparsed timing qualification.\n";
    let (dir, req) = fixture(OLD, raw);
    let out = markdown(&dir, req);
    assert_eq!(out["negative_claims"][0]["value"], "V1");
    assert_eq!(out["decision"]["outcome"], "CONFLICT");
}

#[test]
fn markdown_topic_header_binds_real_status_format_conservatively() {
    let before = "# Project-R | Construction plan\n**Status:** Planned\n";
    let after = "# Project-R Construction & Qualification Report\n**Disposition: QUALIFIED CONSTRUCTION CURRICULUM (Full 30,720-Family Target Attained).**\nOther context remains.\n";
    let (dir, mut req) = fixture(before, after);
    req["subject"] = json!("Project-R");
    req["before"]["status"] = json!("unknown");
    req["after"]["status"] = json!("unknown");
    let out = markdown(&dir, req);
    assert_eq!(out["decision"]["prior_claims"][0]["value"], "proposed");
    assert_eq!(
        out["decision"]["replacement_claims"][0]["value"],
        "qualified construction curriculum"
    );
    assert_eq!(out["decision"]["outcome"], "AUTHORITY_UNRESOLVED");
    assert!(out["decision"]["current_state"].is_null());
}

#[test]
fn markdown_cross_record_denial_survives_missing_replacement() {
    let (dir, req) = fixture(
        OLD,
        "# Production authority\nV1 is not the production authority.\n",
    );
    let out = markdown(&dir, req);
    assert_eq!(out["decision"]["outcome"], "CONFLICT");
    assert!(
        out["decision"]["missing_obligations"]
            .as_array()
            .unwrap()
            .contains(&json!("replacement_state"))
    );
}

#[test]
fn markdown_prose_proposal_retains_its_exact_clause_span() {
    let before = "# Project-R | Construction plan\r\n- **Équipe owns the plan. This is a proposed build assignment. Timing remains open.**\r\n";
    let (dir, mut req) = fixture(
        before,
        "# Project-R Construction Report\n**Status:** Released\n",
    );
    req["subject"] = json!("Project-R");
    let out = markdown(&dir, req);
    let claim = &out["proposed_claims"][0];
    assert_eq!(claim["value"], "proposed");
    let span = &claim["evidence"];
    let start = span["byte_start"].as_u64().unwrap() as usize;
    let end = span["byte_end"].as_u64().unwrap() as usize;
    assert_eq!(&before[start..end], "This is a proposed build assignment.");
    assert!(
        out["decision"]["prior_claims"]
            .as_array()
            .unwrap()
            .is_empty()
    );
    assert!(out["decision"]["current_state"].is_null());
}

#[test]
fn markdown_unclosed_exclusions_block_conclusions() {
    for tail in [
        "```text\nV2 is the production authority.\n    ```\n",
        "<!--\nV2 is the production authority.\n",
    ] {
        let raw = format!("{OLD}{tail}");
        let (dir, req) = fixture(OLD, &raw);
        let out = markdown(&dir, req);
        assert_eq!(out["decision"]["outcome"], "INSUFFICIENT_EVIDENCE");
        assert!(out["decision"]["current_state"].is_null());
    }
}
