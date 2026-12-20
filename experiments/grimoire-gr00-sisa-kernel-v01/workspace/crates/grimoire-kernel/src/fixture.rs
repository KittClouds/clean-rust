//! Line-oriented fixture runner. Format: `GR00-CANONICALIZATION-CONTRACT-V01.md` section 6.

use crate::atom::is_identifier;
use crate::eval::ask;
use crate::formula::parse;
use crate::ledger::Polarity;
use crate::model::Model;

/// A format error stops the run. Nothing is returned for stdout.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FormatError {
    pub line: usize,
    pub reason: String,
}

fn format_error(line: usize, reason: &str) -> FormatError {
    FormatError {
        line,
        reason: reason.to_string(),
    }
}

fn is_ws(c: char) -> bool {
    c.is_ascii_whitespace()
}

fn ascii_trim(s: &str) -> &str {
    s.trim_matches(is_ws)
}

fn words(s: &str) -> Vec<&str> {
    s.split(is_ws).filter(|w| !w.is_empty()).collect()
}

/// Splits off the first word; the rest is trimmed.
fn split_head(line: &str) -> (&str, &str) {
    match line.find(is_ws) {
        Some(pos) => (&line[..pos], ascii_trim(&line[pos..])),
        None => (line, ""),
    }
}

/// Takes `count` words; returns them and the trimmed remainder.
fn take_words(input: &str, count: usize) -> Option<(Vec<&str>, &str)> {
    let mut rest = input;
    let mut out = Vec::with_capacity(count);
    for _ in 0..count {
        let trimmed = rest.trim_start_matches(is_ws);
        if trimmed.is_empty() {
            return None;
        }
        let end = trimmed.find(is_ws).unwrap_or(trimmed.len());
        out.push(&trimmed[..end]);
        rest = &trimmed[end..];
    }
    Some((out, ascii_trim(rest)))
}

/// Runs a fixture text and returns its output lines.
pub fn run_text(text: &str) -> Result<Vec<String>, FormatError> {
    let mut out: Vec<String> = Vec::new();
    let mut current: Option<(String, Model)> = None;
    for (index, raw) in text.lines().enumerate() {
        let line_no = index + 1;
        let line = ascii_trim(raw);
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let (keyword, rest) = split_head(line);
        if keyword == "FIXTURE" {
            if !is_identifier(rest) {
                return Err(format_error(line_no, "FIXTURE needs an identifier"));
            }
            current = Some((rest.to_string(), Model::new()));
            continue;
        }
        let Some((fixture_id, model)) = current.as_mut() else {
            return Err(format_error(line_no, "statement before FIXTURE"));
        };
        match keyword {
            "PRED" => {
                let parts = words(rest);
                if parts.len() != 2
                    || parts[1].is_empty()
                    || !parts[1].bytes().all(|b| b.is_ascii_digit())
                {
                    return Err(format_error(line_no, "PRED needs a name and an arity"));
                }
                let arity: usize = parts[1]
                    .parse()
                    .map_err(|_| format_error(line_no, "arity out of range"))?;
                if let Err(e) = model.registry.register(parts[0], arity) {
                    out.push(format!(
                        "{fixture_id}\tline{line_no}\tOP_ERROR\t{}",
                        e.code()
                    ));
                }
            }
            "DOMAIN" => {
                let parts = words(rest);
                if parts.len() < 2 {
                    return Err(format_error(
                        line_no,
                        "DOMAIN needs a name and completeness",
                    ));
                }
                let complete = match parts[1] {
                    "complete" => true,
                    "incomplete" => false,
                    _ => {
                        return Err(format_error(
                            line_no,
                            "completeness must be complete or incomplete",
                        ))
                    }
                };
                let members: Vec<String> = parts[2..].iter().map(|m| m.to_string()).collect();
                if let Err(e) = model.declare_domain(parts[0], complete, &members) {
                    out.push(format!(
                        "{fixture_id}\tline{line_no}\tOP_ERROR\t{}",
                        e.code()
                    ));
                }
            }
            "ASSERT" => {
                let parts = words(rest);
                if parts.len() < 3 {
                    return Err(format_error(
                        line_no,
                        "ASSERT needs a context, polarity and predicate",
                    ));
                }
                let polarity = match parts[1] {
                    "positive" => Polarity::Positive,
                    "negative" => Polarity::Negative,
                    _ => {
                        return Err(format_error(
                            line_no,
                            "polarity must be positive or negative",
                        ))
                    }
                };
                let args: Vec<String> = parts[3..].iter().map(|a| a.to_string()).collect();
                if let Err(e) = model.assert_fact(parts[0], polarity, parts[2], &args) {
                    out.push(format!(
                        "{fixture_id}\tline{line_no}\tOP_ERROR\t{}",
                        e.code()
                    ));
                }
            }
            "QUERY" => {
                let Some((ids, formula_text)) = take_words(rest, 2) else {
                    return Err(format_error(line_no, "QUERY needs an id and a context"));
                };
                let (query_id, context) = (ids[0], ids[1]);
                if !is_identifier(context) {
                    out.push(format!("{fixture_id}\t{query_id}\tERROR\tBAD_IDENTIFIER"));
                    continue;
                }
                let shared: &Model = model;
                match parse(formula_text, &shared.registry).and_then(|f| ask(shared, context, &f)) {
                    Ok(answer) => out.push(format!(
                        "{fixture_id}\t{query_id}\tRESULT\t{}\t{}\t{}\t{}",
                        answer.evidence.label(),
                        u8::from(answer.evidence.pos),
                        u8::from(answer.evidence.neg),
                        answer.digest
                    )),
                    Err(e) => out.push(format!("{fixture_id}\t{query_id}\tERROR\t{}", e.code())),
                }
            }
            _ => return Err(format_error(line_no, "unknown keyword")),
        }
    }
    Ok(out)
}
