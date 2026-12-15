use hashbrown::HashMap;

pub const NONE_ID: u32 = u32::MAX;

#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct StringSpan {
    pub offset: u32,
    pub len: u32,
}
const _: () = assert!(std::mem::size_of::<StringSpan>() == 8);

/// 28-byte compact C-layout symbol record (1M records ~= 26.7 MiB).
#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SymbolRecord {
    pub name_id: u32,
    pub parent_id: u32,
    pub content_id: u32,
    pub start_byte: u32,
    pub end_byte: u32,
    pub signature_end: u32,
    pub kind: u16,
    pub flags: u16,
}
const _: () = assert!(std::mem::size_of::<SymbolRecord>() == 28);

/// 16-byte compact C-layout documentation span bound to a symbol.
#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct DocSpanRecord {
    pub symbol_id: u32,
    pub content_id: u32,
    pub start_byte: u32,
    pub end_byte: u32,
}
const _: () = assert!(std::mem::size_of::<DocSpanRecord>() == 16);

#[derive(Default)]
pub struct StringInterner {
    pub spans: Vec<StringSpan>,
    pub bytes: Vec<u8>,
    map: HashMap<String, u32>,
}

impl StringInterner {
    pub fn with_capacity(est_strings: usize) -> Self {
        Self {
            spans: Vec::with_capacity(est_strings),
            bytes: Vec::with_capacity(est_strings * 16),
            map: HashMap::with_capacity(est_strings),
        }
    }

    pub fn intern(&mut self, s: &str) -> u32 {
        if let Some(&id) = self.map.get(s) {
            return id;
        }
        let id = self.spans.len() as u32;
        let offset = self.bytes.len() as u32;
        let raw = s.as_bytes();
        self.bytes.extend_from_slice(raw);
        self.spans.push(StringSpan {
            offset,
            len: raw.len() as u32,
        });
        self.map.insert(s.to_owned(), id);
        id
    }

    pub fn get(&self, id: u32) -> Option<&str> {
        if id == NONE_ID {
            return None;
        }
        let sp = self.spans.get(id as usize)?;
        let s = sp.offset as usize;
        let e = s + sp.len as usize;
        std::str::from_utf8(self.bytes.get(s..e)?).ok()
    }
}
