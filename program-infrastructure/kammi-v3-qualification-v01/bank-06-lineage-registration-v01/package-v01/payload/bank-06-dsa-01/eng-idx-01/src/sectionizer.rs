//! Minimal structural parser extracting H1..H6 nested headings, tables, fences, and cues.
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub enum SectionKind {
    HeadingBody,
    Table,
    CodeFence,
    TailSection,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ExtractedSection {
    pub ordinal: u32,
    pub heading_path: Vec<String>,
    pub kind: SectionKind,
    pub byte_start: usize,
    pub byte_end: usize,
    pub exact_identifiers: Vec<String>,
    pub opposition_cues: Vec<String>,
    pub is_tail: bool,
    pub uninformative_heading: bool,
}

const OPPOSITION_KEYWORDS: &[&str] = &[
    "## next",
    "## caveats",
    "## rejection",
    "verdict:",
    "discontinued",
    "superseded",
    "blocked",
    "fail",
    "abandoned",
    "contradict",
    "regression",
];

const UNINFORMATIVE_HEADERS: &[&str] = &["notes", "misc", "other", "appendix", "details", "next"];

pub fn extract_sections(raw: &[u8]) -> Result<Vec<ExtractedSection>, std::str::Utf8Error> {
    let text = std::str::from_utf8(raw)?;
    let bytes = text.as_bytes();
    let total_len = bytes.len();

    let mut sections: Vec<ExtractedSection> = Vec::new();
    let mut heading_stack: Vec<(usize, String)> = Vec::new();
    let mut cur_start: usize = 0;
    let mut in_fence = false;
    let mut has_table = false;
    let mut offset: usize = 0;

    let flush_section = |end: usize,
                         start: usize,
                         stack: &[(usize, String)],
                         is_tbl: bool,
                         is_fnc: bool,
                         out: &mut Vec<ExtractedSection>| {
        if end <= start {
            return;
        }
        let slice = &text[start..end];
        if slice.trim().is_empty() {
            return;
        }
        let path: Vec<String> = if stack.is_empty() {
            vec!["(root)".to_string()]
        } else {
            stack.iter().map(|(_, h)| h.clone()).collect()
        };
        let leaf_lower = path.last().map(|s| s.to_ascii_lowercase()).unwrap_or_default();
        // Tail sections are strictly trailing non-numbered summary/Next sections or final 2 sections
        let is_tail = (start * 20 >= total_len * 19 && leaf_lower.contains("next")) || leaf_lower == "next" || leaf_lower.starts_with("next ");
        let uninformative = UNINFORMATIVE_HEADERS.iter().any(|u| leaf_lower == *u);

        let lower = slice.to_ascii_lowercase();
        let opp_cues: Vec<String> = OPPOSITION_KEYWORDS
            .iter()
            .filter(|kw| lower.contains(*kw))
            .map(|kw| (*kw).to_string())
            .collect();

        let exact_ids = extract_backtick_and_harness_ids(slice);
        let kind = if is_fnc {
            SectionKind::CodeFence
        } else if is_tbl {
            SectionKind::Table
        } else if is_tail {
            SectionKind::TailSection
        } else {
            SectionKind::HeadingBody
        };

        out.push(ExtractedSection {
            ordinal: out.len() as u32,
            heading_path: path,
            kind,
            byte_start: start,
            byte_end: end,
            exact_identifiers: exact_ids,
            opposition_cues: opp_cues,
            is_tail,
            uninformative_heading: uninformative,
        });
    };

    for line in text.split_inclusive('\n') {
        let line_len = line.len();
        let trimmed = line.trim();
        if trimmed.starts_with("```") {
            in_fence = !in_fence;
        } else if !in_fence && trimmed.starts_with('|') && trimmed.contains('|') {
            has_table = true;
        } else if !in_fence && trimmed.starts_with('#') {
            let level = trimmed.chars().take_while(|c| *c == '#').count();
            if level >= 1 && level <= 6 && trimmed.chars().nth(level) == Some(' ') {
                flush_section(offset, cur_start, &heading_stack, has_table, false, &mut sections);
                has_table = false;
                cur_start = offset;
                let title = trimmed[level + 1..].trim().to_string();
                while heading_stack.last().is_some_and(|(l, _)| *l >= level) {
                    heading_stack.pop();
                }
                heading_stack.push((level, title));
            }
        }
        offset += line_len;
    }

    flush_section(offset, cur_start, &heading_stack, has_table, in_fence, &mut sections);
    Ok(sections)
}

fn extract_backtick_and_harness_ids(s: &str) -> Vec<String> {
    let mut ids: Vec<String> = Vec::new();
    let mut rest = s;
    while let Some(a) = rest.find('`') {
        let after = &rest[a + 1..];
        if let Some(b) = after.find('`') {
            let tok = after[..b].trim();
            if !tok.is_empty() && tok.len() <= 64 {
                ids.push(tok.to_string());
            }
            rest = &after[b + 1..];
        } else {
            break;
        }
    }
    for word in s.split(|c: char| !c.is_ascii_alphanumeric() && c != '_' && c != '.' && c != '-') {
        if (word.contains('_') || word.ends_with(".md") || word.starts_with("GOAL") || word.starts_with("LOG"))
            && word.len() >= 4
            && word.len() <= 64
        {
            ids.push(word.to_string());
        }
    }
    ids.sort();
    ids.dedup();
    ids
}
