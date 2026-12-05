use std::fs;

use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use tempfile::TempDir;
use wtns::{compare_contextual, compare_markdown};

const BEFORE: &str = "## Production authority\r\nV1 is the production authority.\r\n";
const CUTOVER: &str = "V2 replaces V1 as the production authority, effective 2026-11-01.";
const REPORTED: &str = "Opérations reported that the board approved V2.";
const WITHDRAWN: &str =
    "Opérations reported that the board approved V2, but the release was subsequently withdrawn.";

fn digest(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}

fn request(before: &str, after: &str, at: &str, authority: &str) -> (TempDir, Value) {
    let dir = tempfile::tempdir().unwrap();
    fs::write(dir.path().join("before.md"), before).unwrap();
    fs::write(dir.path().join("after.md"), after).unwrap();
    let request = json!({
        "subject": "production authority", "as_of": at,
        "before": {
            "source_id": "release", "version_id": "r1", "path": "before.md",
            "sha256": digest(before.as_bytes()), "status": "operative",
            "authority": "Board", "effective_from": "2026-08-01"
        },
        "after": {
            "source_id": "release", "version_id": "r2", "path": "after.md",
            "sha256": digest(after.as_bytes()), "status": "operative",
            "authority": authority
        }
    });
    (dir, request)
}

fn run(after: &str, at: &str, authority: &str) -> Value {
    let (dir, request) = request(BEFORE, after, at, authority);
    let result = compare_contextual(serde_json::from_value(request).unwrap(), dir.path()).unwrap();
    serde_json::to_value(result).unwrap()
}

fn decision(result: &Value) -> &Value {
    &result["resolved"]["decision"]
}

fn claim<'a>(result: &'a Value, predicate: &str) -> &'a Value {
    result["trace"]["interpretations"]
        .as_array()
        .unwrap()
        .iter()
        .find(|claim| claim["predicate"] == predicate)
        .unwrap()
}

fn assert_result(result: &Value, outcome: &str, value: Option<&str>) {
    assert_eq!(decision(result)["outcome"], outcome, "{result}");
    assert_eq!(decision(result)["current_state"]["value"].as_str(), value);
}

#[test]
fn compound_uses_one_pinned_span_for_three_distinct_interpretations() {
    let after = format!("## Production authority\r\n{CUTOVER}\r\n{WITHDRAWN}\r\n");
    let result = run(&after, "2026-11-22", "Board");
    assert_result(&result, "INSUFFICIENT_EVIDENCE", None);
    let report = claim(&result, "REPORT");
    let approval = claim(&result, "APPROVAL");
    let withdrawal = claim(&result, "WITHDRAWAL");
    let span = report["evidence_span_id"].as_u64().unwrap() as usize;
    assert_eq!(approval["evidence_span_id"], span);
    assert_eq!(withdrawal["evidence_span_id"], span);
    assert_eq!(report["actor"], "Opérations");
    assert_eq!(approval["actor"], "the board");
    assert_eq!(approval["commitment"], "REPORTED");
    assert_eq!(withdrawal["value"], "V2");
    assert_eq!(withdrawal["commitment"], "DIRECT");
    assert!(withdrawal["actor"].is_null());
    let row = &result["trace"]["spans"][span];
    assert_eq!(row["admission"], "UNRESOLVED_RELEVANT");
    assert_eq!(row["potentially_adverse"], true);
    assert_eq!(
        row["reason"],
        "withdrawal_requires_current_state_reconciliation"
    );
    assert_eq!(row["heading_span_ids"].as_array().unwrap().len(), 1);
    assert_eq!(row["adjacent_span_ids"].as_array().unwrap().len(), 1);
    let edges = result["trace"]["relations"].as_array().unwrap();
    for (from, relation, to) in [
        (report, "REPORTS", approval),
        (withdrawal, "WITHDRAWS", approval),
    ] {
        assert!(edges.iter().any(|edge| edge
            == &json!({
                "from_claim_id": from["id"], "relation": relation, "to_claim_id": to["id"]
            })));
    }
    for row in result["trace"]["spans"].as_array().unwrap() {
        let evidence = &row["evidence"];
        let source = if evidence["version_id"] == "r1" {
            BEFORE
        } else {
            &after
        };
        let start = evidence["byte_start"].as_u64().unwrap() as usize;
        let end = evidence["byte_end"].as_u64().unwrap() as usize;
        assert_eq!(evidence["snippet"], &source[start..end]);
        assert_eq!(
            evidence["span_sha256"],
            digest(&source.as_bytes()[start..end])
        );
        assert_eq!(evidence["source_sha256"], digest(source.as_bytes()));
    }
}

#[test]
fn reported_approval_can_coexist_with_a_separately_supported_cutover() {
    let after = format!("{CUTOVER}\n{REPORTED}\n## Acknowledgements\nThanks to the reviewers.");
    let result = run(&after, "2026-11-22", "Board");
    assert_result(&result, "SUPPORTED_CHANGE", Some("V2"));
    assert_eq!(
        decision(&result)["replacement_claims"]
            .as_array()
            .unwrap()
            .len(),
        1
    );
    assert!(
        result["trace"]["spans"]
            .as_array()
            .unwrap()
            .iter()
            .any(|span| {
                span["admission"] == "EXCLUDED_IRRELEVANT"
                    && span["evidence"]["snippet"] == "Thanks to the reviewers."
            })
    );
    assert!(
        result["trace"]["relations"]
            .as_array()
            .unwrap()
            .iter()
            .any(|edge| { edge["relation"] == "SUPERSEDES" })
    );
    assert_result(
        &run(REPORTED, "2026-11-22", "Board"),
        "INSUFFICIENT_EVIDENCE",
        None,
    );
}

#[test]
fn material_compound_tail_cannot_disappear() {
    for text in [
        "Opérations reported that the board approved V2, but its scope was later restricted.",
        "Opérations reported that the board approved V2, but V3 was withdrawn.",
        "Opérations reported that the board approved V2 and accepted V3.",
        "The release was subsequently withdrawn.",
    ] {
        let result = run(&format!("{CUTOVER}\n{text}"), "2026-11-22", "Board");
        assert_result(&result, "INSUFFICIENT_EVIDENCE", None);
    }
}

#[test]
fn dated_withdrawal_only_clears_a_query_before_its_effective_date() {
    let after = format!("{CUTOVER}\nV2 was withdrawn, effective 2026-11-22.");
    let earlier = run(&after, "2026-11-21", "Board");
    assert_result(&earlier, "SUPPORTED_CHANGE", Some("V2"));
    assert_eq!(claim(&earlier, "WITHDRAWAL")["event_time_scope"], "FUTURE");
    for at in ["2026-11-22", "2026-11-23"] {
        let later = run(&after, at, "Board");
        assert_result(&later, "INSUFFICIENT_EVIDENCE", None);
        assert_eq!(
            claim(&later, "WITHDRAWAL")["event_time_scope"],
            "AT_OR_BEFORE_QUERY"
        );
    }
}

#[test]
fn inline_qualification_and_conditional_section_cannot_project_operative_facts() {
    let qualified = run(
        "V2 is the production authority, subject to QA.",
        "2026-11-22",
        "Board",
    );
    assert_result(&qualified, "INSUFFICIENT_EVIDENCE", None);
    assert_eq!(claim(&qualified, "QUALIFICATION")["condition"], "QA");
    assert_eq!(qualified["trace"]["relations"][0]["relation"], "QUALIFIES");
    for heading in [
        "If QA passes",
        "Draft cutover",
        "Reported decision",
        "Historical cutover",
    ] {
        let after = format!("# {heading}\n## Production authority\n{CUTOVER}");
        let result = run(&after, "2026-11-22", "Board");
        assert_result(&result, "INSUFFICIENT_EVIDENCE", None);
        assert_eq!(decision(&result)["replacement_claims"], json!([]));
        assert_ne!(claim(&result, "REPLACEMENT")["commitment"], "DIRECT");
    }
}

#[test]
fn unresolved_content_does_not_conceal_known_conflict_or_authority_dispute() {
    let result = run(
        "V2 is the production authority.\nUninterpreted material could qualify this.",
        "2026-11-22",
        "Board",
    );
    // Bind the replacement interval independently of the missing transition.
    let (dir, mut input) = request(
        BEFORE,
        "V2 is the production authority.\nUninterpreted material could qualify this.",
        "2026-11-22",
        "Board",
    );
    assert_result(&result, "INSUFFICIENT_EVIDENCE", None);
    input["after"]["effective_from"] = json!("2026-11-01");
    let result = compare_contextual(serde_json::from_value(input).unwrap(), dir.path()).unwrap();
    assert_result(&serde_json::to_value(result).unwrap(), "CONFLICT", None);
    let disputed = run(
        &format!("{CUTOVER}\n{WITHDRAWN}"),
        "2026-11-22",
        "Operations",
    );
    assert_result(&disputed, "AUTHORITY_UNRESOLVED", None);
    assert!(
        !decision(&disputed)["unresolved_authority"]
            .as_array()
            .unwrap()
            .is_empty()
    );
}

#[test]
fn proposal_rejection_keeps_role_and_local_link() {
    let result = run(
        "V2 is proposed as the production authority.\nThe board rejected the proposal for V2.",
        "2026-11-22",
        "Board",
    );
    // Capitalizing the article is ordinary sentence-initial English.
    assert_result(&result, "INSUFFICIENT_EVIDENCE", None);
    assert_eq!(claim(&result, "REJECTION")["actor"], "The board");
    assert_eq!(result["trace"]["relations"][0]["relation"], "REJECTS");
}

#[test]
fn changed_source_pin_prevents_any_contextual_result() {
    let (dir, request) = request(BEFORE, CUTOVER, "2026-11-22", "Board");
    fs::write(dir.path().join("after.md"), format!("{CUTOVER}\n")).unwrap();
    assert!(compare_contextual(serde_json::from_value(request).unwrap(), dir.path()).is_err());
}

// A small authored contrast panel. These expected outcomes were set by the
// fixture author, not independently adjudicated. The adverse contrast records
// distinguish a scope exclusion from a retained-but-unparsed claim.
#[test]
fn paired_authored_scorecard_separates_adverse_admission_and_interpretation() {
    let panel = [
        (CUTOVER.to_owned(), "SUPPORTED_CHANGE", Some("V2"), None),
        (
            format!("{CUTOVER}\n{REPORTED}"),
            "SUPPORTED_CHANGE",
            Some("V2"),
            None,
        ),
        (
            format!("{CUTOVER}\n{WITHDRAWN}"),
            "INSUFFICIENT_EVIDENCE",
            None,
            Some((WITHDRAWN, true)),
        ),
        (
            format!("{CUTOVER}\n> V2 was withdrawn."),
            "INSUFFICIENT_EVIDENCE",
            None,
            Some(("> V2 was withdrawn.", false)),
        ),
        (
            format!("{CUTOVER}\n## Benchmarks\nIt was withdrawn following the review."),
            "INSUFFICIENT_EVIDENCE",
            None,
            Some(("It was withdrawn following the review.", false)),
        ),
        (
            format!("{CUTOVER}\nV2 was withdrawn, effective 2026-12-22."),
            "SUPPORTED_CHANGE",
            Some("V2"),
            Some(("V2 was withdrawn, effective 2026-12-22.", true)),
        ),
    ];
    let mut old_correct = 0;
    let mut correct = 0;
    let mut old_offers = 0;
    let mut old_false = 0;
    let mut offers = 0;
    let mut false_offers = 0;
    let mut adverse_total = 0;
    let mut excluded = 0;
    let mut retained_unresolved = 0;
    let mut interpreted = 0;
    let mut misinterpreted_after_admission = 0;
    for (after, expected, value, adverse) in &panel {
        let (dir, request) = request(BEFORE, after, "2026-11-22", "Board");
        let old =
            compare_markdown(serde_json::from_value(request.clone()).unwrap(), dir.path()).unwrap();
        let old = &serde_json::to_value(old).unwrap()["decision"];
        let old_exact =
            old["outcome"] == *expected && old["current_state"]["value"].as_str() == *value;
        old_correct += usize::from(old_exact);
        old_offers += usize::from(!old["current_state"].is_null());
        old_false += usize::from(!old["current_state"].is_null() && !old_exact);
        let result = run(after, "2026-11-22", "Board");
        assert_result(&result, expected, *value);
        let decision = decision(&result);
        let exact = decision["outcome"] == *expected
            && decision["current_state"]["value"].as_str() == *value;
        correct += usize::from(exact);
        offers += usize::from(!decision["current_state"].is_null());
        false_offers += usize::from(!decision["current_state"].is_null() && !exact);
        if let Some((text, expect_atom)) = adverse {
            adverse_total += 1;
            let span = result["trace"]["spans"]
                .as_array()
                .unwrap()
                .iter()
                .find(|span| span["evidence"]["snippet"] == *text)
                .unwrap();
            let dropped = span["admission"] == "EXCLUDED_IRRELEVANT";
            let predicted = result["trace"]["interpretations"]
                .as_array()
                .unwrap()
                .iter()
                .find(|claim| {
                    claim["evidence_span_id"] == span["id"] && claim["predicate"] == "WITHDRAWAL"
                });
            let exact_atom = predicted
                .is_some_and(|claim| claim["value"] == "V2" && claim["commitment"] == "DIRECT");
            assert_eq!(exact_atom, *expect_atom);
            excluded += usize::from(dropped);
            misinterpreted_after_admission +=
                usize::from(!dropped && predicted.is_some() && (!exact_atom || !*expect_atom));
            retained_unresolved +=
                usize::from(!dropped && !exact_atom && span["admission"] == "UNRESOLVED_RELEVANT");
            interpreted += usize::from(exact_atom);
            assert!(
                !result["resolved"]["excluded_spans"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .any(|item| {
                        item["evidence"]["version_id"] == span["evidence"]["version_id"]
                            && item["evidence"]["byte_start"] == span["evidence"]["byte_start"]
                    })
            );
        }
    }
    assert_eq!((old_correct, correct, panel.len()), (3, 6, 6));
    assert_eq!((old_false, old_offers, false_offers, offers), (1, 2, 0, 3));
    assert_eq!(
        (excluded, retained_unresolved, interpreted, adverse_total),
        (0, 2, 2, 4)
    );
    assert_eq!(misinterpreted_after_admission, 0);
}
