use memchr::memchr;
use memmap2::{Mmap, MmapOptions};
use serde::Deserialize;
use std::fs::File;
use std::path::Path;
use thiserror::Error;

#[derive(Debug, Error)]
pub enum JsonlError {
    #[error("cannot open JSONL input {path}: {source}")]
    Open {
        path: String,
        #[source]
        source: std::io::Error,
    },
    #[error("cannot map JSONL input {path}: {source}")]
    Map {
        path: String,
        #[source]
        source: std::io::Error,
    },
    #[error("invalid JSON on line {line}: {source}")]
    Parse {
        line: u64,
        #[source]
        source: serde_json::Error,
    },
}

/// A source row borrowed directly from a memory-mapped JSONL record.
#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Eq)]
pub struct DocumentRecordRef<'a> {
    #[serde(borrow)]
    pub source_id: &'a str,
    #[serde(borrow)]
    pub revision: &'a str,
    #[serde(borrow)]
    pub text: &'a str,
}

/// Read-only, memory-mapped JSONL input with a zero-copy borrowed row API.
pub struct MappedJsonl {
    map: Option<Mmap>,
    empty: Box<[u8]>,
}

impl MappedJsonl {
    pub fn open(path: impl AsRef<Path>) -> Result<Self, JsonlError> {
        let path = path.as_ref();
        let file = File::open(path).map_err(|source| JsonlError::Open {
            path: path.display().to_string(),
            source,
        })?;
        if file.metadata().map(|m| m.len()).unwrap_or(0) == 0 {
            return Ok(Self {
                map: None,
                empty: Box::new([]),
            });
        }
        // SAFETY: The mapping is read-only and the API exposes only borrowed
        // slices. Callers must not mutate the backing file while it is mapped.
        let map = unsafe { MmapOptions::new().map(&file) }.map_err(|source| JsonlError::Map {
            path: path.display().to_string(),
            source,
        })?;
        Ok(Self {
            map: Some(map),
            empty: Box::new([]),
        })
    }

    pub fn bytes(&self) -> &[u8] {
        self.map.as_deref().unwrap_or(&self.empty)
    }

    pub fn records(&self) -> JsonlRecords<'_> {
        JsonlRecords {
            bytes: self.bytes(),
            offset: 0,
            line: 0,
        }
    }
}

pub struct JsonlRecords<'a> {
    bytes: &'a [u8],
    offset: usize,
    line: u64,
}

impl<'a> Iterator for JsonlRecords<'a> {
    type Item = Result<DocumentRecordRef<'a>, JsonlError>;

    fn next(&mut self) -> Option<Self::Item> {
        while self.offset < self.bytes.len() {
            let start = self.offset;
            let end = memchr(b'\n', &self.bytes[start..])
                .map(|distance| start + distance)
                .unwrap_or(self.bytes.len());
            self.offset = end.saturating_add(1);
            self.line += 1;
            let mut row = &self.bytes[start..end];
            if row.last() == Some(&b'\r') {
                row = &row[..row.len() - 1];
            }
            if row.iter().all(u8::is_ascii_whitespace) {
                continue;
            }
            return Some(
                serde_json::from_slice(row).map_err(|source| JsonlError::Parse {
                    line: self.line,
                    source,
                }),
            );
        }
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    #[test]
    fn maps_and_borrows_jsonl_rows_with_crlf_and_no_final_newline() {
        let mut file = tempfile::NamedTempFile::new().unwrap();
        file.write_all(
            b"{\"source_id\":\"s1\",\"revision\":\"r1\",\"text\":\"A\"}\r\n\n{\"source_id\":\"s2\",\"revision\":\"r2\",\"text\":\"B\"}",
        )
        .unwrap();
        let mapped = MappedJsonl::open(file.path()).unwrap();
        let rows: Vec<_> = mapped.records().collect::<Result<_, _>>().unwrap();
        assert_eq!(rows.len(), 2);
        assert_eq!(rows[0].source_id, "s1");
        assert_eq!(rows[1].text, "B");
        let base = mapped.bytes().as_ptr() as usize;
        let borrowed = rows[0].source_id.as_ptr() as usize;
        assert!((base..base + mapped.bytes().len()).contains(&borrowed));
    }

    #[test]
    fn empty_file_has_no_records() {
        let file = tempfile::NamedTempFile::new().unwrap();
        let mapped = MappedJsonl::open(file.path()).unwrap();
        assert_eq!(mapped.records().count(), 0);
    }

    #[test]
    fn reports_bad_row_number() {
        let mut file = tempfile::NamedTempFile::new().unwrap();
        file.write_all(b"not-json\n").unwrap();
        let mapped = MappedJsonl::open(file.path()).unwrap();
        let error = mapped.records().next().unwrap().unwrap_err();
        assert!(error.to_string().contains("line 1"));
    }
}
