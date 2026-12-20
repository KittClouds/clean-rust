package foundry_syntax

import "core:mem"
import fc "../../foundry-catalog/src"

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
	stable_id:      u64,
	file_id:        fc.File_Id,
	kind:           Symbol_Kind,
	name:           string,
	qualified_name: string,
	signature:      string,
	span_start:     u32,
	span_end:       u32,
	acl_mask:       u64,
	sig_digest:     [32]u8, // Winning E1 signature+doc digest
}

Extracted_Call :: struct {
	caller_stable_id: u64,
	callee_name:      string,
	span_start:       u32,
	span_end:         u32,
}

Syntax_File_Snapshot :: struct {
	file_id:         fc.File_Id,
	rel_path:        string,
	lang:            fc.Lang_Tag,
	acl_mask:        u64,
	ast_digest:      [32]u8,
	sig_tree_digest: [32]u8,
	calls_digest:    [32]u8,
	symbols:         [dynamic]Extracted_Symbol,
	calls:           [dynamic]Extracted_Call,
}

Dirty_Lanes :: struct {
	ast_equivalent:  bool,
	dirty_chrysalis: bool,
	dirty_lexical:   bool,
	dirty_semantic:  bool,
	dirty_graph:     bool,
}

Syntax_Resolver :: struct {
	allocator:    mem.Allocator,
	snapshots:    map[fc.File_Id]Syntax_File_Snapshot,
	sym_by_name:  map[string][dynamic]u64,
	sym_file_of:  map[u64]fc.File_Id,
	sym_acl_of:   map[u64]u64,
}
