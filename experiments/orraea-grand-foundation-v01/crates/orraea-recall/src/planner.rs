use std::collections::BTreeSet;

use orraea_foundation::{Database, DatabaseRepresentationExt, Family, FamilyData, RequestActor};

use crate::contract::{PreparedQuery, QueryHint, RecallError, RecallRequest};

/// Deterministic query planner (Part II-A, Section 5):
/// - Recognizes exact keys, domain identities/aliases, families, and relative/absolute dates
///   against `temporal.reference_time_unix_ms`.
/// - Caller explicit typed constraints strictly override uncertain inferred hints.
/// - No LLM required; uncertain hints never become hard exclusion filters.
pub fn prepare_query(
    db: &Database,
    actor: &RequestActor,
    req: &RecallRequest,
) -> Result<PreparedQuery, RecallError> {
    db.check_domain_read_access(actor, &req.domain_id)?;
    let raw = req.query_text.clone().unwrap_or_default();
    let lower = raw.to_lowercase();
    let mut hints = Vec::new();
    let mut expanded_terms: BTreeSet<String> = tokenize_lower(&raw).into_iter().collect();

    let is_lifeboat = matches!(
        req.profile,
        crate::contract::OutputProfile::LifeboatResume { .. }
    );
    let direct_fast_path = is_lifeboat
        || (!req.exact_refs.is_empty() && raw.trim().is_empty())
        || (!req.exact_keys.is_empty() && raw.trim().is_empty());

    // 1. Detect identity/alias references from authorized Identity records in the domain.
    if let Ok(summaries) =
        db.list_record_revisions_for_recall(actor, &req.domain_id, &[Family::Identity], req.branch_id.as_deref(), 512)
    {
        for sum in summaries {
            if let Ok(rec) = orraea_foundation::DatabaseMemoryExt::read_record(
                db,
                actor,
                &orraea_foundation::RecordRef {
                    key: sum.key.clone(),
                    revision_id: sum.revision_id.clone(),
                },
            ) && let FamilyData::Identity {
                canonical_label,
                aliases,
                ..
            } = rec.envelope.family_data
            {
                let cl = canonical_label.to_lowercase();
                let mut matched = !cl.is_empty() && lower.contains(&cl);
                for a in &aliases {
                    let al = a.to_lowercase();
                    if !al.is_empty() && lower.contains(&al) {
                        matched = true;
                        expanded_terms.insert(al);
                    }
                }
                if matched {
                    expanded_terms.insert(cl);
                    hints.push(QueryHint {
                        kind: "inferred_identity".into(),
                        value: canonical_label,
                        inferred: true,
                        ambiguity: None,
                    });
                }
            }
        }
    }

    // 2. Detect explicit family cues only as soft preferences unless caller supplied families.
    for (kw, fam) in [
        ("experiment", Family::Scientific),
        ("negative result", Family::Scientific),
        ("hypothesis", Family::Collaborative),
        ("notebook", Family::Collaborative),
        ("obligation", Family::Collaborative),
        ("chapter", Family::Narrative),
        ("character", Family::Narrative),
        ("belief", Family::Narrative),
        ("preference", Family::Organizational),
        ("capsule", Family::Continuity),
        ("lifeboat", Family::Continuity),
    ] {
        if lower.contains(kw) {
            hints.push(QueryHint {
                kind: "preferred_family".into(),
                value: fam.as_str().into(),
                inferred: true,
                ambiguity: None,
            });
        }
    }

    // 3. Parse relative & explicit ISO temporal expressions anchored to reference_time_unix_ms.
    let mut parsed_date_bounds = None;
    let ref_ms = req.temporal.reference_time_unix_ms;
    const DAY_MS: i64 = 86_400_000;
    if let Some(iso_ms) = extract_first_iso_date_unix_ms(&raw) {
        parsed_date_bounds = Some((iso_ms - DAY_MS, iso_ms + DAY_MS));
        hints.push(QueryHint {
            kind: "iso_date_window".into(),
            value: format!("{iso_ms}"),
            inferred: true,
            ambiguity: None,
        });
    } else if lower.contains("yesterday") {
        if let Some(r) = ref_ms {
            parsed_date_bounds = Some((r - 2 * DAY_MS, r));
            hints.push(QueryHint {
                kind: "relative_time".into(),
                value: "yesterday".into(),
                inferred: true,
                ambiguity: None,
            });
        } else {
            hints.push(QueryHint {
                kind: "relative_time_unresolved".into(),
                value: "yesterday".into(),
                inferred: true,
                ambiguity: Some("reference_time_unix_ms omitted".into()),
            });
        }
    } else if lower.contains("last week") || lower.contains("past week") {
        if let Some(r) = ref_ms {
            parsed_date_bounds = Some((r - 10 * DAY_MS, r));
            hints.push(QueryHint {
                kind: "relative_time".into(),
                value: "last_week".into(),
                inferred: true,
                ambiguity: None,
            });
        }
    } else if (lower.contains("last month") || lower.contains("past month"))
        && let Some(r) = ref_ms
    {
        parsed_date_bounds = Some((r - 35 * DAY_MS, r));
        hints.push(QueryHint {
            kind: "relative_time".into(),
            value: "last_month".into(),
            inferred: true,
            ambiguity: None,
        });
    }

    // Add temporal expansion tokens (useful for LongMemEval temporal/order/update queries):
    for cue in [
        "before", "after", "first", "latest", "recent", "updated", "changed", "previously",
        "currently", "used to", "instead",
    ] {
        if lower.contains(cue) {
            expanded_terms.insert(cue.into());
        }
    }

    Ok(PreparedQuery {
        original_query: raw,
        explicit_families: req.families.clone(),
        explicit_identities: req.identities.clone(),
        explicit_temporal: req.temporal.clone(),
        hints,
        expanded_terms: expanded_terms.into_iter().collect(),
        parsed_date_bounds,
        direct_fast_path,
    })
}

pub fn for_each_bm25_token(text: &str, mut f: impl FnMut(&str)) {
    let mut scratch = String::with_capacity(64);
    for raw in text
        .split(|c: char| !c.is_alphanumeric() && c != '_' && c != '-')
        .map(str::trim)
        .filter(|s| s.len() >= 2)
    {
        scratch.clear();
        if raw.is_ascii() {
            for &b in raw.as_bytes() {
                scratch.push(b.to_ascii_lowercase() as char);
            }
        } else {
            for ch in raw.chars() {
                for lc in ch.to_lowercase() {
                    scratch.push(lc);
                }
            }
        }
        f(scratch.as_str());
        if scratch.contains('-') || scratch.contains('_') {
            for sub in scratch.split(['-', '_']).filter(|s| s.len() >= 2) {
                if sub != scratch.as_str() {
                    f(sub);
                }
            }
        }
    }
}

pub fn tokenize_lower(text: &str) -> Vec<String> {
    let mut out = Vec::new();
    for_each_bm25_token(text, |tok| out.push(tok.to_owned()));
    out
}

fn extract_first_iso_date_unix_ms(text: &str) -> Option<i64> {
    let bytes = text.as_bytes();
    if bytes.len() < 10 {
        return None;
    }
    for i in 0..=bytes.len() - 10 {
        if (bytes[i + 4] == b'-' || bytes[i + 4] == b'/')
            && bytes[i + 7] == bytes[i + 4]
            && bytes[i..i + 4].iter().all(u8::is_ascii_digit)
            && bytes[i + 5..i + 7].iter().all(u8::is_ascii_digit)
            && bytes[i + 8..i + 10].iter().all(u8::is_ascii_digit)
            && let (Ok(y), Ok(m), Ok(d)) = (
                text[i..i + 4].parse::<i64>(),
                text[i + 5..i + 7].parse::<i64>(),
                text[i + 8..i + 10].parse::<i64>(),
            )
            && (1970..=2100).contains(&y)
            && (1..=12).contains(&m)
            && (1..=31).contains(&d)
        {
            return Some(days_from_civil(y, m, d) * 86_400_000);
        }
    }
    None
}

/// Howard Hinnant civil-from-epoch algorithm (days since 1970-01-01).
pub fn days_from_civil(y: i64, m: i64, d: i64) -> i64 {
    let y = y - i64::from(m <= 2);
    let era = if y >= 0 { y } else { y - 399 } / 400;
    let yoe = y - era * 400;
    let doy = (153 * (m + if m > 2 { -3 } else { 9 }) + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146_097 + doe - 719_468
}
