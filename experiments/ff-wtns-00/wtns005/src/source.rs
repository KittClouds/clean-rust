use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{fs, ops::Range, path::Path};

pub fn digest(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct SourcePin {
    pub path: String,
    pub source_id: String,
    pub version_id: String,
    pub sha256: String,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Span {
    pub source_id: String,
    pub version_id: String,
    pub source_sha256: String,
    pub byte_start: usize,
    pub byte_end: usize,
    pub span_sha256: String,
}

#[derive(Debug, Serialize)]
pub struct Evidence {
    #[serde(flatten)]
    pub span: Span,
    pub snippet: String,
}

pub struct Document {
    pub pin: SourcePin,
    pub text: String,
}

impl Document {
    pub fn evidence(&self, range: Range<usize>) -> Evidence {
        let snippet = &self.text[range.clone()];
        Evidence {
            span: Span {
                source_id: self.pin.source_id.clone(),
                version_id: self.pin.version_id.clone(),
                source_sha256: self.pin.sha256.clone(),
                byte_start: range.start,
                byte_end: range.end,
                span_sha256: digest(snippet.as_bytes()),
            },
            snippet: snippet.into(),
        }
    }
}

pub struct PinnedPair {
    pub docs: [Document; 2],
}

impl PinnedPair {
    pub fn read(pins: [&SourcePin; 2], base: &Path) -> Result<Self, String> {
        if pins[0].source_id == pins[1].source_id
            && pins[0].version_id == pins[1].version_id
            && pins[0].sha256 != pins[1].sha256
        {
            return Err("source version has incompatible digests".into());
        }
        let load = |pin: &SourcePin| -> Result<Document, String> {
            let path = base.join(&pin.path);
            if pin.source_id.is_empty() || pin.version_id.is_empty() {
                return Err("empty source identity".into());
            }
            if fs::metadata(&path).map_err(|e| e.to_string())?.len() > 2_000_000 {
                return Err("source exceeds bound".into());
            }
            let bytes = fs::read(&path).map_err(|e| e.to_string())?;
            if bytes.len() > 2_000_000 || digest(&bytes) != pin.sha256 {
                return Err("source digest or length mismatch".into());
            }
            let text = String::from_utf8(bytes).map_err(|e| e.to_string())?;
            Ok(Document {
                pin: pin.clone(),
                text,
            })
        };
        Ok(Self {
            docs: [load(pins[0])?, load(pins[1])?],
        })
    }

    pub fn verify(&self, span: &Span) -> Result<Evidence, String> {
        let doc = self
            .docs
            .iter()
            .find(|doc| {
                doc.pin.source_id == span.source_id
                    && doc.pin.version_id == span.version_id
                    && doc.pin.sha256 == span.source_sha256
            })
            .ok_or("unbound evidence source")?;
        let range = span.byte_start..span.byte_end;
        let snip = doc
            .text
            .get(range.clone())
            .filter(|s| !s.is_empty())
            .ok_or("invalid UTF-8 evidence boundary")?;
        if snip.len() > 16384 || digest(snip.as_bytes()) != span.span_sha256 {
            return Err("evidence digest or length mismatch".into());
        }
        Ok(doc.evidence(range))
    }
}

pub fn lines(text: &str) -> impl Iterator<Item = Range<usize>> {
    let mut start = 0;
    memchr::memchr_iter(b'\n', text.as_bytes())
        .chain(std::iter::once(text.len()))
        .filter_map(move |end| {
            let left = start;
            start = end + 1;
            let right = if end > left && text.as_bytes()[end - 1] == b'\r' {
                end - 1
            } else {
                end
            };
            (left != right).then_some(left..right)
        })
}

fn fence(line: &str) -> Option<(u8, usize, &str)> {
    let line = line.trim_start_matches(' ');
    let first = *line.as_bytes().first()?;
    if !matches!(first, b'\x60' | b'~') {
        return None;
    }
    let width = line.bytes().take_while(|b| *b == first).count();
    (width >= 3).then(|| (first, width, &line[width..]))
}

#[derive(Clone, Copy, Debug, Serialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum Region {
    Prose,
    Heading,
    Literal,
    UnresolvedBoundary,
}

pub fn regions(doc: &Document) -> Vec<(Region, Range<usize>)> {
    let mut rows = lines(&doc.text);
    let mut result = vec![];
    while let Some(range) = rows.next() {
        let line = &doc.text[range.clone()];
        if line.trim().is_empty() {
            continue;
        }
        if let Some((marker, width, _)) = fence(line) {
            let mut end = range.end;
            let mut closed = false;
            for r in rows.by_ref() {
                end = r.end;
                if fence(&doc.text[r])
                    .is_some_and(|(m, w, rest)| m == marker && w >= width && rest.trim().is_empty())
                {
                    closed = true;
                    break;
                }
            }
            result.push((
                if closed {
                    Region::Literal
                } else {
                    Region::UnresolvedBoundary
                },
                range.start..end,
            ));
        } else {
            let kind = if line.trim_start().starts_with('#') {
                Region::Heading
            } else {
                Region::Prose
            };
            result.push((kind, range));
        }
    }
    result
}
