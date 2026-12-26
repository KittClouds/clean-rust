package foundry_syntax_a002

import "core:mem"
import fc "../../foundry-catalog-a002/src"

Symbol_Kind :: enum u8 {
	Proc   = 0,
	Struct = 1,
	Enum   = 2,
	Trait  = 3,
	Impl   = 4,
	Class  = 5,
	Const  = 6,
	Import = 7,
}

Extracted_Symbol :: struct {
	stable_id:      u64, // unique within the file even when a name repeats (Rust: several `fn new`)
	name:           string, // name, qualified_name and signature are slices of the snapshot's `text`
	qualified_name: string,
	signature:      string,
	span_start:     u32, // bytes
	span_end:       u32,
	line:           u32, // from 1
	kind:           Symbol_Kind,
}

Extracted_Call :: struct {
	caller:     i32, // index into `symbols`, -1 before the first one
	callee:     u32, // index into `callees`
	span_start: u32,
	span_end:   u32,
}

// A name this file calls. `dotted`: written `x.name(` or `x::name(`.
Callee :: struct {
	name:   string, // slice of the snapshot's `text`
	dotted: bool,
}

Syntax_File_Snapshot :: struct {
	file_id:         fc.File_Id,
	worktree_id:     fc.Worktree_Id,
	lang:            fc.Lang_Tag,
	acl_mask:        u64,
	dir:             u64, // hash of worktree and folder: the scope a plain call is looked up in
	rel_path:        string,
	ast_digest:      [32]u8,
	sig_tree_digest: [32]u8,
	calls_digest:    [32]u8,
	symbols:         []Extracted_Symbol,
	callees:         []Callee,
	calls:           []Extracted_Call,
	text:            string, // one allocation for every name and signature
	bindings:        int,    // evidence entries this file holds in the graph now
}

Dirty_Lanes :: struct {
	ast_equivalent: bool, // only comments or spacing changed
	dirty_symbols:  bool, // a symbol was added, removed or renamed
	dirty_semantic: bool, // a signature changed
	dirty_calls:    bool, // the set of calls changed
}

Symbol_Ref :: struct {
	id:   u64,
	dir:  u64,
	file: fc.File_Id,
	wt:   fc.Worktree_Id,
}

Syntax_Resolver :: struct {
	allocator:       mem.Allocator,
	snapshots:       map[fc.File_Id]Syntax_File_Snapshot,
	sym_by_name:     map[string][dynamic]Symbol_Ref,
	callers_by_name: map[string][dynamic]fc.File_Id, // files that call a name, so they can be linked again when it moves
	dirty:           map[fc.File_Id]struct{},        // files whose graph partition must be written again
	all_dirty:       bool,
	live_bindings:   int,
	graph_rebuilds:  int,
}
