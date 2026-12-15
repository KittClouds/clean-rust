use std::collections::BTreeSet;
use std::path::Path;
use std::process::Command;

use foundry_contract::{Digest, WorktreeId};
use foundry_syntax::{
    LanguageId, ParserConfig, ReferenceKind, RelationKind, ResolutionLevel, SymbolKind,
    SyntaxTreeCache, TreeCacheKey, compute_minimal_edit, discover_cargo_workspace,
    is_valid_utf8_span, parse_and_extract, symbol_flags,
};
use syn::visit::Visit;

struct SynCollector {
    fns: BTreeSet<String>,
    structs: BTreeSet<String>,
    enums: BTreeSet<String>,
    traits: BTreeSet<String>,
    mods: BTreeSet<String>,
    consts: BTreeSet<String>,
    statics: BTreeSet<String>,
}

impl<'ast> Visit<'ast> for SynCollector {
    fn visit_item_fn(&mut self, i: &'ast syn::ItemFn) {
        self.fns.insert(i.sig.ident.to_string());
        syn::visit::visit_item_fn(self, i);
    }
    fn visit_impl_item_fn(&mut self, i: &'ast syn::ImplItemFn) {
        self.fns.insert(i.sig.ident.to_string());
        syn::visit::visit_impl_item_fn(self, i);
    }
    fn visit_trait_item_fn(&mut self, i: &'ast syn::TraitItemFn) {
        self.fns.insert(i.sig.ident.to_string());
        syn::visit::visit_trait_item_fn(self, i);
    }
    fn visit_item_struct(&mut self, i: &'ast syn::ItemStruct) {
        self.structs.insert(i.ident.to_string());
        syn::visit::visit_item_struct(self, i);
    }
    fn visit_item_enum(&mut self, i: &'ast syn::ItemEnum) {
        self.enums.insert(i.ident.to_string());
        syn::visit::visit_item_enum(self, i);
    }
    fn visit_item_trait(&mut self, i: &'ast syn::ItemTrait) {
        self.traits.insert(i.ident.to_string());
        syn::visit::visit_item_trait(self, i);
    }
    fn visit_item_mod(&mut self, i: &'ast syn::ItemMod) {
        self.mods.insert(i.ident.to_string());
        syn::visit::visit_item_mod(self, i);
    }
    fn visit_item_const(&mut self, i: &'ast syn::ItemConst) {
        self.consts.insert(i.ident.to_string());
        syn::visit::visit_item_const(self, i);
    }
    fn visit_item_static(&mut self, i: &'ast syn::ItemStatic) {
        self.statics.insert(i.ident.to_string());
        syn::visit::visit_item_static(self, i);
    }
}

#[test]
fn rust_coverage_macros_unsafe_cfg_and_syn_parity() {
    let rust_src = concat!(
        "/// Graph engine doc with ORRÆNIX Unicode\r\n",
        "use std::collections::HashMap as MapAlias;\r\n",
        "pub const MAX_BOUND: usize = 64;\r\n",
        "pub static GLOBAL_REV: u64 = 1;\r\n",
        "\r\n",
        "pub trait StorageBackend<T> {\r\n",
        "    type Handle;\r\n",
        "    fn store(&self, item: &T) -> Self::Handle;\r\n",
        "}\r\n",
        "\r\n",
        "#[derive(Debug)]\r\n",
        "pub struct GraphEngine<S> {\r\n",
        "    pub name: String,\r\n",
        "    state: S,\r\n",
        "}\r\n",
        "\r\n",
        "pub enum Status {\r\n",
        "    Active,\r\n",
        "    Retired(u64),\r\n",
        "}\r\n",
        "\r\n",
        "impl<S> GraphEngine<S> {\r\n",
        "    /// Publish validated graph.\r\n",
        "    pub async fn publish(&mut self, graph: &str) -> bool {\r\n",
        "        self.validate(graph);\r\n",
        "        println!(\"ORRÆNIX {}\", graph);\r\n",
        "        unsafe { core::hint::spin_loop(); }\r\n",
        "        true\r\n",
        "    }\r\n",
        "    fn validate(&self, _g: &str) -> bool { true }\r\n",
        "}\r\n",
        "\r\n",
        "impl<T> StorageBackend<T> for GraphEngine<T> {\r\n",
        "    type Handle = usize;\r\n",
        "    fn store(&self, _item: &T) -> Self::Handle { 1 }\r\n",
        "}\r\n",
        "\r\n",
        "macro_rules! trace_event {\r\n",
        "    ($x:expr) => { $x };\r\n",
        "}\r\n",
        "\r\n",
        "#[cfg(test)]\r\n",
        "mod tests {\r\n",
        "    #[test]\r\n",
        "    fn it_works() {\r\n",
        "        let _ = trace_event!(42);\r\n",
        "    }\r\n",
        "}\r\n"
    );

    let (_tree, ext) =
        parse_and_extract(LanguageId::Rust, rust_src.as_bytes(), ParserConfig::default()).unwrap();
    assert!(!ext.has_syntax_errors);

    // Every span valid UTF-8 and within bounds
    for s in &ext.symbols {
        assert!(is_valid_utf8_span(rust_src.as_bytes(), s.start_byte, s.end_byte));
        assert!(s.signature_end >= s.start_byte && s.signature_end <= s.end_byte);
        if let Some((ds, de)) = s.doc_span {
            assert!(is_valid_utf8_span(rust_src.as_bytes(), ds, de));
        }
    }
    for r in &ext.references {
        assert!(is_valid_utf8_span(rust_src.as_bytes(), r.start_byte, r.end_byte));
        assert!(r.resolution.is_syntax_honest());
        assert_ne!(r.resolution, ResolutionLevel::CompilerResolved);
    }
    for rel in &ext.relations {
        assert!(rel.resolution.is_syntax_honest());
    }

    // Verify receiver, return type, unsafe block, test flags, fields, variants, assoc type, macro
    let publish = ext.symbols.iter().find(|s| s.name == "publish").unwrap();
    assert_eq!(publish.kind, SymbolKind::Method);
    assert_ne!(publish.flags & symbol_flags::PUBLIC, 0);
    assert_ne!(publish.flags & symbol_flags::ASYNC, 0);
    assert_ne!(publish.flags & symbol_flags::HAS_UNSAFE_BLOCK, 0);
    assert_eq!(publish.receiver.as_deref(), Some("&mut self"));
    assert!(publish.doc_span.is_some());

    let it_works = ext.symbols.iter().find(|s| s.name == "it_works").unwrap();
    assert_ne!(it_works.flags & symbol_flags::TEST, 0);

    assert!(ext.symbols.iter().any(|s| s.kind == SymbolKind::Field && s.name == "name"));
    assert!(ext.symbols.iter().any(|s| s.kind == SymbolKind::Variant && s.name == "Retired"));
    assert!(ext.symbols.iter().any(|s| s.kind == SymbolKind::AssocType && s.name == "Handle"));
    assert!(ext.symbols.iter().any(|s| s.kind == SymbolKind::MacroDef && s.name == "trace_event"));
    assert!(ext.references.iter().any(|r| r.kind == ReferenceKind::MethodCall && r.name == "validate" && r.resolution == ResolutionLevel::Candidate));
    assert!(ext.references.iter().any(|r| r.kind == ReferenceKind::MacroCall && r.name == "println"));
    assert!(ext.relations.iter().any(|r| r.kind == RelationKind::Implements && r.target_name == "StorageBackend<T>"));

    // Cross-validate overlapping definitions against independent `syn` AST parser!
    let syn_file = syn::parse_file(rust_src).expect("syn parse failed");
    let mut sc = SynCollector {
        fns: BTreeSet::new(),
        structs: BTreeSet::new(),
        enums: BTreeSet::new(),
        traits: BTreeSet::new(),
        mods: BTreeSet::new(),
        consts: BTreeSet::new(),
        statics: BTreeSet::new(),
    };
    sc.visit_file(&syn_file);

    let ts_fns: BTreeSet<String> = ext
        .symbols
        .iter()
        .filter(|s| matches!(s.kind, SymbolKind::Function | SymbolKind::Method))
        .map(|s| s.name.clone())
        .collect();
    let ts_structs: BTreeSet<String> = ext.symbols.iter().filter(|s| s.kind == SymbolKind::Struct).map(|s| s.name.clone()).collect();
    let ts_enums: BTreeSet<String> = ext.symbols.iter().filter(|s| s.kind == SymbolKind::Enum).map(|s| s.name.clone()).collect();
    let ts_traits: BTreeSet<String> = ext.symbols.iter().filter(|s| s.kind == SymbolKind::Trait).map(|s| s.name.clone()).collect();
    let ts_mods: BTreeSet<String> = ext.symbols.iter().filter(|s| s.kind == SymbolKind::Module).map(|s| s.name.clone()).collect();
    let ts_consts: BTreeSet<String> = ext.symbols.iter().filter(|s| s.kind == SymbolKind::Constant).map(|s| s.name.clone()).collect();
    let ts_statics: BTreeSet<String> = ext.symbols.iter().filter(|s| s.kind == SymbolKind::Static).map(|s| s.name.clone()).collect();

    assert_eq!(ts_fns, sc.fns);
    assert_eq!(ts_structs, sc.structs);
    assert_eq!(ts_enums, sc.enums);
    assert_eq!(ts_traits, sc.traits);
    assert_eq!(ts_mods, sc.mods);
    assert_eq!(ts_consts, sc.consts);
    assert_eq!(ts_statics, sc.statics);
}

#[test]
fn python_coverage_decorators_unicode_and_stdlib_ast_parity() {
    let py_src = concat!(
        "import os, sys as system\n",
        "from typing import Optional as Opt\n",
        "\n",
        "MAX_ITEMS: int = 128\n",
        "\n",
        "class BaseStore:\n",
        "    \"\"\"Base store ORRÆNIX docs.\"\"\"\n",
        "    pass\n",
        "\n",
        "@dataclass\n",
        "class GraphPipeline(BaseStore):\n",
        "    \"\"\"Derived pipeline class.\"\"\"\n",
        "    async def run(self, query: str, limit: int = 10) -> bool:\n",
        "        \"\"\"Execute async query.\"\"\"\n",
        "        def _helper(v: int) -> int:\n",
        "            return v + 1\n",
        "        res = self.dispatch(query, _helper(limit))\n",
        "        return bool(res)\n",
        "\n",
        "@pytest.mark.unit\n",
        "def test_pipeline_smoke() -> None:\n",
        "    assert MAX_ITEMS > 0\n",
    );

    let (_tree, ext) =
        parse_and_extract(LanguageId::Python, py_src.as_bytes(), ParserConfig::default()).unwrap();
    assert!(!ext.has_syntax_errors);

    for s in &ext.symbols {
        assert!(is_valid_utf8_span(py_src.as_bytes(), s.start_byte, s.end_byte));
    }
    let gp = ext.symbols.iter().find(|s| s.name == "GraphPipeline").unwrap();
    assert_ne!(gp.flags & symbol_flags::DECORATED, 0);
    assert!(gp.doc_span.is_some());
    assert!(ext.relations.iter().any(|r| r.kind == RelationKind::Inherits && r.target_name == "BaseStore"));

    let run = ext.symbols.iter().find(|s| s.name == "run").unwrap();
    assert_eq!(run.kind, SymbolKind::Method);
    assert_ne!(run.flags & symbol_flags::ASYNC, 0);
    assert_eq!(run.receiver.as_deref(), Some("self"));
    assert!(ext.symbols.iter().any(|s| s.name == "_helper" && s.parent_idx == Some(run.local_idx)));
    assert!(ext.references.iter().any(|r| r.kind == ReferenceKind::MethodCall && r.name == "dispatch" && r.resolution == ResolutionLevel::Candidate));

    let test_fn = ext.symbols.iter().find(|s| s.name == "test_pipeline_smoke").unwrap();
    assert_ne!(test_fn.flags & symbol_flags::TEST, 0);

    // Cross-validate against Python's standard library `ast` module!
    let py_script = r#"
import ast, json, sys
tree = ast.parse(sys.stdin.read())
fns, classes = set(), set()
for node in ast.walk(tree):
    if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
        fns.add(node.name)
    elif isinstance(node, ast.ClassDef):
        classes.add(node.name)
print(json.dumps({"fns": sorted(fns), "classes": sorted(classes)}))
"#;
    let out = Command::new("python")
        .args(["-c", py_script])
        .stdin(std::process::Stdio::piped())
        .stdout(std::process::Stdio::piped())
        .spawn()
        .and_then(|mut child| {
            use std::io::Write;
            child.stdin.as_mut().unwrap().write_all(py_src.as_bytes())?;
            child.wait_with_output()
        })
        .expect("python ast parity helper failed");
    assert!(out.status.success());
    let val: serde_json::Value = serde_json::from_slice(&out.stdout).unwrap();
    let ast_fns: BTreeSet<String> = val["fns"]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v.as_str().unwrap().to_owned())
        .collect();
    let ast_classes: BTreeSet<String> = val["classes"]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v.as_str().unwrap().to_owned())
        .collect();

    let ts_fns: BTreeSet<String> = ext
        .symbols
        .iter()
        .filter(|s| matches!(s.kind, SymbolKind::Function | SymbolKind::Method))
        .map(|s| s.name.clone())
        .collect();
    let ts_classes: BTreeSet<String> = ext
        .symbols
        .iter()
        .filter(|s| s.kind == SymbolKind::Class)
        .map(|s| s.name.clone())
        .collect();

    assert_eq!(ts_fns, ast_fns);
    assert_eq!(ts_classes, ast_classes);
}

#[test]
fn malformed_syntax_recovery_and_incremental_tree_parity() {
    let broken_rs = "pub fn intact_before(a: i32) -> i32 { a }\npub fn broken(x: i32) {\n    let y = \n}\npub fn intact_after() {}\n";
    let (_, ext) =
        parse_and_extract(LanguageId::Rust, broken_rs.as_bytes(), ParserConfig::default()).unwrap();
    assert!(ext.has_syntax_errors);
    for s in &ext.symbols {
        assert!(is_valid_utf8_span(broken_rs.as_bytes(), s.start_byte, s.end_byte));
    }
    assert!(ext.symbols.iter().any(|s| s.name == "intact_before"));
    assert!(ext.symbols.iter().any(|s| s.name == "intact_after"));

    // Incremental vs full parse parity over an edit sequence with Unicode + CRLF
    let v1 = b"/// Doc \xC3\x86\r\npub fn alpha(x: u32) -> u32 { x + 1 }\r\n";
    let v2 = b"/// Doc \xC3\x86\r\npub fn alpha(x: u32) -> u32 { x + 2 }\r\npub fn beta() -> u32 { alpha(3) }\r\n";
    let cache = SyntaxTreeCache::new(4);
    let key = TreeCacheKey {
        worktree: WorktreeId("wt:test".into()),
        relative_path: "src/lib.rs".into(),
    };
    let h1 = Digest(*blake3::hash(v1).as_bytes());
    let h2 = Digest(*blake3::hash(v2).as_bytes());
    let (e1, inc1) = cache
        .parse_incrementally_or_full(key.clone(), LanguageId::Rust, h1, v1, None, ParserConfig::default())
        .unwrap();
    assert!(!inc1);
    assert_eq!(e1.symbols.len(), 1);

    let edit = compute_minimal_edit(v1, v2);
    let (e2_inc, inc2) = cache
        .parse_incrementally_or_full(key, LanguageId::Rust, h2, v2, Some(edit), ParserConfig::default())
        .unwrap();
    assert!(inc2);
    let (_, e2_full) = parse_and_extract(LanguageId::Rust, v2, ParserConfig::default()).unwrap();
    assert_eq!(e2_inc, e2_full);
}

#[test]
fn cargo_workspace_metadata_discovers_fdr03_crates() {
    let ws = Path::new(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .unwrap()
        .parent()
        .unwrap();
    let meta = discover_cargo_workspace(ws).expect("cargo metadata failed");
    let names: BTreeSet<String> = meta.packages.into_iter().map(|p| p.name).collect();
    assert!(names.contains("foundry-syntax"));
    assert!(names.contains("foundry-structure"));
    assert!(names.contains("foundry-lab3"));
}
