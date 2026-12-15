use std::cell::RefCell;
use std::collections::VecDeque;
use std::sync::Mutex;

use foundry_contract::{Digest, WorktreeId};
use tree_sitter::{InputEdit, Parser, Point, Tree};

use crate::extraction::{ExtractedFile, LanguageId, PARSER_CONFIG_VERSION};
use crate::{python, rust};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ParserConfig {
    pub version: u32,
}

impl Default for ParserConfig {
    fn default() -> Self {
        Self {
            version: PARSER_CONFIG_VERSION,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SourceEdit {
    pub start_byte: usize,
    pub old_end_byte: usize,
    pub new_end_byte: usize,
    pub start_point: (usize, usize),
    pub old_end_point: (usize, usize),
    pub new_end_point: (usize, usize),
}

impl SourceEdit {
    pub fn to_input_edit(&self) -> InputEdit {
        InputEdit {
            start_byte: self.start_byte,
            old_end_byte: self.old_end_byte,
            new_end_byte: self.new_end_byte,
            start_position: Point::new(self.start_point.0, self.start_point.1),
            old_end_position: Point::new(self.old_end_point.0, self.old_end_point.1),
            new_end_position: Point::new(self.new_end_point.0, self.new_end_point.1),
        }
    }
}

struct ThreadParsers {
    rust: Parser,
    python: Parser,
}

impl ThreadParsers {
    fn new() -> Self {
        let mut rust = Parser::new();
        rust.set_language(&tree_sitter_rust::LANGUAGE.into())
            .expect("tree-sitter-rust grammar load failed");
        let mut python = Parser::new();
        python
            .set_language(&tree_sitter_python::LANGUAGE.into())
            .expect("tree-sitter-python grammar load failed");
        Self { rust, python }
    }

    fn parser_mut(&mut self, lang: LanguageId) -> &mut Parser {
        match lang {
            LanguageId::Rust => &mut self.rust,
            LanguageId::Python => &mut self.python,
        }
    }
}

thread_local! {
    static PARSER_POOL: RefCell<Option<ThreadParsers>> = const { RefCell::new(None) };
}

pub fn clear_thread_parsers() {
    PARSER_POOL.with(|cell| {
        *cell.borrow_mut() = None;
    });
}

fn with_parser<R>(lang: LanguageId, f: impl FnOnce(&mut Parser) -> R) -> R {
    PARSER_POOL.with(|cell| {
        let mut opt = cell.borrow_mut();
        if opt.is_none() {
            *opt = Some(ThreadParsers::new());
        }
        let parsers = opt.as_mut().expect("just initialized");
        f(parsers.parser_mut(lang))
    })
}

pub fn parse_tree(lang: LanguageId, source: &[u8], old_tree: Option<&Tree>) -> Option<Tree> {
    with_parser(lang, |p| p.parse(source, old_tree))
}

pub fn parse_and_extract(
    lang: LanguageId,
    source: &[u8],
    config: ParserConfig,
) -> Option<(Tree, ExtractedFile)> {
    let tree = parse_tree(lang, source, None)?;
    let extracted = extract_from_tree(lang, source, &tree, config.version);
    Some((tree, extracted))
}

pub fn extract_from_tree(
    lang: LanguageId,
    source: &[u8],
    tree: &Tree,
    parser_version: u32,
) -> ExtractedFile {
    match lang {
        LanguageId::Rust => rust::extract_rust(source, tree, parser_version),
        LanguageId::Python => python::extract_python(source, tree, parser_version),
    }
}

/// Computes the exact minimal single-region byte edit + line/column points between `old` and `new`.
pub fn compute_minimal_edit(old: &[u8], new: &[u8]) -> SourceEdit {
    let min_len = old.len().min(new.len());
    let mut prefix = 0usize;
    while prefix < min_len && old[prefix] == new[prefix] {
        prefix += 1;
    }
    // Rewind prefix cleanly to UTF-8 lead boundary if needed so Tree-sitter never splits a multi-byte char.
    while prefix > 0 && ((old[prefix - 1] & 0xC0) == 0x80 || (prefix < min_len && (old[prefix] & 0xC0) == 0x80)) {
        prefix -= 1;
    }

    let mut suffix = 0usize;
    while suffix < (min_len - prefix)
        && old[old.len() - 1 - suffix] == new[new.len() - 1 - suffix]
    {
        suffix += 1;
    }
    // Keep suffix on valid UTF-8 boundary too.
    while suffix > 0
        && (((old[old.len() - suffix] & 0xC0) == 0x80)
            || ((new[new.len() - suffix] & 0xC0) == 0x80))
    {
        suffix -= 1;
    }

    let old_end_byte = old.len() - suffix;
    let new_end_byte = new.len() - suffix;

    let start_point = byte_point(old, prefix);
    let old_end_point = advance_point(start_point, &old[prefix..old_end_byte]);
    let new_end_point = advance_point(start_point, &new[prefix..new_end_byte]);

    SourceEdit {
        start_byte: prefix,
        old_end_byte,
        new_end_byte,
        start_point,
        old_end_point,
        new_end_point,
    }
}

fn byte_point(bytes: &[u8], limit: usize) -> (usize, usize) {
    let mut row = 0usize;
    let mut col = 0usize;
    for &b in &bytes[..limit.min(bytes.len())] {
        if b == b'\n' {
            row += 1;
            col = 0;
        } else {
            col += 1;
        }
    }
    (row, col)
}

fn advance_point(start: (usize, usize), slice: &[u8]) -> (usize, usize) {
    let (mut row, mut col) = start;
    for &b in slice {
        if b == b'\n' {
            row += 1;
            col = 0;
        } else {
            col += 1;
        }
    }
    (row, col)
}

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct TreeCacheKey {
    pub worktree: WorktreeId,
    pub relative_path: String,
}

pub struct CachedSyntaxTree {
    pub key: TreeCacheKey,
    pub language: LanguageId,
    pub parser_version: u32,
    pub content_blake3: Digest,
    pub tree: Tree,
    pub source_bytes: Vec<u8>,
}

/// Bounded cache holding syntax trees ONLY for actively edited files (default capacity <= 64).
pub struct SyntaxTreeCache {
    capacity: usize,
    inner: Mutex<VecDeque<CachedSyntaxTree>>,
}

impl SyntaxTreeCache {
    pub fn new(capacity: usize) -> Self {
        Self {
            capacity: capacity.max(1),
            inner: Mutex::new(VecDeque::with_capacity(capacity.max(1))),
        }
    }

    pub fn len(&self) -> usize {
        self.inner.lock().expect("poisoned cache").len()
    }

    pub fn is_empty(&self) -> bool {
        self.len() == 0
    }

    pub fn clear(&self) {
        self.inner.lock().expect("poisoned cache").clear();
    }

    pub fn put(&self, entry: CachedSyntaxTree) {
        let mut q = self.inner.lock().expect("poisoned cache");
        if let Some(pos) = q.iter().position(|e| e.key == entry.key) {
            q.remove(pos);
        } else if q.len() >= self.capacity {
            q.pop_front();
        }
        q.push_back(entry);
    }

    pub fn remove(&self, key: &TreeCacheKey) -> Option<CachedSyntaxTree> {
        let mut q = self.inner.lock().expect("poisoned cache");
        let pos = q.iter().position(|e| &e.key == key)?;
        q.remove(pos)
    }

    /// Parses `new_bytes` incrementally if a compatible cached tree exists, updating the cache entry.
    /// Returns `(ExtractedFile, used_incremental_parse)`.
    pub fn parse_incrementally_or_full(
        &self,
        key: TreeCacheKey,
        lang: LanguageId,
        new_content_blake3: Digest,
        new_bytes: &[u8],
        explicit_edit: Option<SourceEdit>,
        config: ParserConfig,
    ) -> Option<(ExtractedFile, bool)> {
        let prev = self.remove(&key);
        let (tree, used_incremental) = match prev {
            Some(mut cached)
                if cached.language == lang && cached.parser_version == config.version =>
            {
                if cached.content_blake3 == new_content_blake3 && cached.source_bytes == new_bytes {
                    let ext = extract_from_tree(lang, new_bytes, &cached.tree, config.version);
                    self.put(cached);
                    return Some((ext, true));
                }
                let edit = explicit_edit
                    .unwrap_or_else(|| compute_minimal_edit(&cached.source_bytes, new_bytes));
                cached.tree.edit(&edit.to_input_edit());
                match parse_tree(lang, new_bytes, Some(&cached.tree)) {
                    Some(t) => (t, true),
                    None => return None,
                }
            }
            _ => match parse_tree(lang, new_bytes, None) {
                Some(t) => (t, false),
                None => return None,
            },
        };
        let extracted = extract_from_tree(lang, new_bytes, &tree, config.version);
        self.put(CachedSyntaxTree {
            key,
            language: lang,
            parser_version: config.version,
            content_blake3: new_content_blake3,
            tree,
            source_bytes: new_bytes.to_vec(),
        });
        Some((extracted, used_incremental))
    }
}
