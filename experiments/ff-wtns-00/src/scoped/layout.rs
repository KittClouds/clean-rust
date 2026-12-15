use std::ops::Range;

use crate::markdown::heading;

#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum Kind {
    Prose,
    Heading,
    Literal,
    StatusBlock,
    Nonoperative,
    UnresolvedBoundary,
}

pub(super) struct Block {
    pub span: Range<usize>,
    pub kind: Kind,
}

fn lines(text: &str) -> impl Iterator<Item = Range<usize>> {
    let mut start = 0;
    memchr::memchr_iter(b'\n', text.as_bytes())
        .chain(std::iter::once(text.len()))
        .map(move |end| {
            let full = &text[start..end];
            let left = start + full.len() - full.trim_start().len();
            start = end + 1;
            left..left + full.trim().len()
        })
}

fn fence(line: &str) -> Option<(u8, usize, &str)> {
    let mark = *line.as_bytes().first()?;
    let width = line.bytes().take_while(|c| *c == mark).count();
    (matches!(mark, b'\x60' | b'~') && width >= 3).then(|| (mark, width, &line[width..]))
}

pub(super) fn status_line(line: &str) -> Option<(&str, &str)> {
    let (key, value) = line.trim().split_once('=')?;
    (key.len() <= 80
        && key.contains('_')
        && !value.is_empty()
        && key
            .bytes()
            .all(|c| c.is_ascii_uppercase() || c.is_ascii_digit() || c == b'_'))
    .then_some((key, value))
}

fn add_prose(blocks: &mut Vec<Block>, pending: &mut Option<Block>) {
    blocks.extend(pending.take());
}

fn nonoperative_title(title: &str) -> bool {
    let title = title.to_ascii_lowercase();
    let first = title.split(|c: char| !c.is_alphanumeric()).next();
    matches!(
        first,
        Some(
            "example"
                | "examples"
                | "draft"
                | "proposal"
                | "proposals"
                | "quoted"
                | "quotation"
                | "hypothetical"
                | "conditional"
                | "if"
                | "unless"
                | "history"
                | "archive"
                | "reported"
                | "historical"
                | "rejected"
        )
    ) || [
        " example",
        " draft",
        "(example",
        "(draft",
        " sample",
        "only if",
        "subject to",
        "pending approval",
    ]
    .iter()
    .any(|cue| title.contains(cue))
}

pub(super) fn blocks(text: &str) -> Vec<Block> {
    let mut blocks = Vec::new();
    let mut pending = None;
    let mut scope = Vec::new();
    let mut rows = lines(text);
    while let Some(span) = rows.next() {
        let line = &text[span.clone()];
        if line.is_empty() {
            add_prose(&mut blocks, &mut pending);
            continue;
        }
        if let Some((marker, width, info)) = fence(line) {
            add_prose(&mut blocks, &mut pending);
            let mut end = span.end;
            let mut closed = false;
            let mut count = 0;
            let mut all_status = matches!(info.trim(), "text" | "");
            for inner in rows.by_ref() {
                let line = &text[inner.clone()];
                end = inner.end;
                if fence(line)
                    .is_some_and(|(m, n, rest)| m == marker && n >= width && rest.trim().is_empty())
                {
                    closed = true;
                    break;
                }
                if !line.is_empty() {
                    count += 1;
                    all_status &= status_line(line).is_some();
                }
            }
            let kind = if !closed {
                Kind::UnresolvedBoundary
            } else if scope.iter().any(|(_, blocked)| *blocked) {
                Kind::Nonoperative
            } else if all_status && count > 0 {
                Kind::StatusBlock
            } else {
                Kind::Literal
            };
            blocks.push(Block {
                span: span.start..end,
                kind,
            });
            continue;
        }
        if line.contains("<!--") {
            add_prose(&mut blocks, &mut pending);
            let mut end = span.end;
            let mut pure = line.starts_with("<!--");
            let mut tail = line.split_once("-->").map(|(_, tail)| tail);
            while tail.is_none() {
                let Some(inner) = rows.next() else { break };
                end = inner.end;
                tail = text[inner].split_once("-->").map(|(_, tail)| tail);
            }
            pure &= tail.is_some_and(|tail| tail.trim().is_empty());
            let kind = if pure {
                Kind::Nonoperative
            } else {
                Kind::UnresolvedBoundary
            };
            blocks.push(Block {
                span: span.start..end,
                kind,
            });
            continue;
        }
        if let Some((level, title)) = heading(line) {
            add_prose(&mut blocks, &mut pending);
            scope.retain(|(ancestor, _)| *ancestor < level);
            scope.push((level, nonoperative_title(title)));
            let kind = if scope.iter().any(|(_, blocked)| *blocked) {
                Kind::Nonoperative
            } else {
                Kind::Heading
            };
            blocks.push(Block { span, kind });
            continue;
        }
        let leading = &text[..span.start];
        let indent = leading.rsplit('\n').next().map_or(0, str::len);
        let kind = if line.starts_with('>') || scope.iter().any(|(_, blocked)| *blocked) {
            Kind::Nonoperative
        } else if indent >= 4 {
            // Markdown code or a list continuation whose attachment is unclear.
            Kind::Literal
        } else {
            Kind::Prose
        };
        match &mut pending {
            Some(block) if block.kind == kind => block.span.end = span.end,
            _ => {
                add_prose(&mut blocks, &mut pending);
                pending = Some(Block { span, kind });
            }
        }
    }
    add_prose(&mut blocks, &mut pending);
    blocks
}
