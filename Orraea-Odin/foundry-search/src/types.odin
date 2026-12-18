package foundry_search

import "core:mem"
import fc "../../foundry-catalog/src"
import fs "../../foundry-syntax/src"
import cc "../../chrysalis-code/src"
import sf "../../syve-forge/src"
import sw "../../syve-weave/src"
import bq "../../bionic-quant/src"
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

Foundry_Symbol_Meta :: struct {
	sym_id:      u64,
	file_id:     fc.File_Id,
	qualified:   string,
	name:        string,
	sig_text:    string,
	file_path:   string,
	worktree_id: string,
	rev_id:      i64,
	acl_mask:    u64,
	line_start:  u32,
	sig_hash:    u64,
}

Foundry_File_Doc :: struct {
	file_id:     fc.File_Id,
	acl_mask:    u64,
	ident_text:  string,
	sig_text:    string,
	path_text:   string,
	body_text:   string,
	sig_hash:    u64,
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
	files_patched:  int,
}

Foundry_Archaeology_Hit :: struct {
	worktree_id:  string,
	branch_name:  string,
	head_sha:     string,
	rev_id:       i64,
	content_hash: [32]u8,
	file_path:    string,
	symbol_name:  string,
	line_start:   u32,
	acl_mask:     u64,
}

Foundry_Search_Engine :: struct {
	catalog:             ^fc.Catalog_Store,
	syntax:              ^fs.Syntax_Resolver,
	graph:               pg.Pharos_Graph,
	chrysalis:           cc.Code_ART,
	lexical:             sf.Forge_Index,
	weave_ws:            sw.Weave_Workspace,
	has_lexical:         bool,
	semantic:            bq.Cow_Directory,
	registry:            Host_Token_Registry,
	sym_meta:            map[u64]Foundry_Symbol_Meta,
	file_docs:           map[u32]Foundry_File_Doc,
	e1_reused_count:     int,
	files_patched_count: int,
	allocator:           mem.Allocator,
}
