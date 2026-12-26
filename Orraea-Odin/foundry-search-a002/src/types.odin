package foundry_search_a002

import "core:mem"
import fc "../../foundry-catalog-a002/src"
import fs "../../foundry-syntax-a002/src"
import cc "../../chrysalis-code/src"
import sf "../../syve-forge/src"
import sw "../../syve-weave/src"
import pg "../../pharos-graph/src"

Principal_Role :: enum u8 {
	Denied     = 0,
	Restricted = 1,
	Engineer   = 2,
	Owner      = 3,
}

Host_Principal :: struct {
	principal_id: string,
	acl_mask:     u64,
	role:         Principal_Role,
	active:       bool,
}

Host_Token_Registry :: struct {
	principals: map[string]Host_Principal,
	allocator:  mem.Allocator,
}

LANE_EXACT_BIT   :: u8(1 << 0)
LANE_LEXICAL_BIT :: u8(1 << 1)
LANE_SEMANTIC_BIT:: u8(1 << 2)
LANE_GRAPH_BIT   :: u8(1 << 3)

Foundry_Search_Status :: enum u8 {
	Ok            = 0,
	Access_Denied = 1,
	Invalid_Query = 2,
}

// Where a symbol lives. Its text, path and branch are read from the snapshot and the catalog when needed.
Symbol_Pos :: struct {
	file_id: fc.File_Id,
	index:   u32, // into the snapshot's `symbols`
}

File_State :: struct {
	rev_id:  i64, // the vault revision this file is indexed from
	in_base: bool, // the base word index holds it, current or not
	e1:      E1_File,
}

// One word index. `base` covers the tree; `delta` covers the files changed since and is built again on each edit.
Lexical_Segment :: struct {
	index: sf.Forge_Index,
	ws:    sw.Weave_Workspace,
	built: bool,
	files: int,
}

Foundry_Hit :: struct {
	sym_id:         u64,
	file_id:        fc.File_Id,
	qualified_name: string,
	file_path:      string,
	worktree_id:    string,
	rev_id:         i64,
	score:          f32,
	lane_mask:      u8,
	acl_mask:       u64,
	callers:        int,
}

Foundry_Search_Result :: struct {
	status:         Foundry_Search_Status,
	hits:           [dynamic]Foundry_Hit,
	lanes_executed: u8,
	e1_reused_files: int,
	files_patched:   int,
}

Foundry_Archaeology_Hit :: struct {
	worktree_id:  string,
	branch_name:  string,
	head_sha:     string,
	rev_id:       i64,
	content_hash: [32]u8,
	file_path:    string,
	symbol_name:  string,
	line_start:   u32, // from 1
	acl_mask:     u64,
}

Foundry_Search_Engine :: struct {
	catalog:             ^fc.Catalog_Store,
	syntax:              ^fs.Syntax_Resolver,
	graph:               pg.Pharos_Graph,
	chrysalis:           cc.Code_ART,
	chrysalis_floor:     int, // its size just after it was last built
	base, delta:         Lexical_Segment,
	delta_files:         map[fc.File_Id]struct{}, // changed since `base` was built, still present
	base_stale:          map[fc.File_Id]struct{}, // in `base`, but changed or deleted since
	registry:            Host_Token_Registry,
	sym_meta:            map[u64]Symbol_Pos,
	files:               map[fc.File_Id]File_State,
	e1_reused_count:     int,
	files_patched_count: int,
	read_failures:       int, // changed files whose stored text could not be read; their old entry stays
	base_builds:         int,
	allocator:           mem.Allocator,
}
