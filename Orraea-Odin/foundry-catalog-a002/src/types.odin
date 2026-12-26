package foundry_catalog_a002

import "core:mem"
import "core:sys/windows"
import kv "../../kitsune-vault/src"

Repository_Id :: distinct u32
Worktree_Id   :: distinct u32
Revision_Id   :: distinct u64
File_Id       :: distinct u32
Generation_Id :: distinct u64
Content_Id    :: distinct [32]u8

Change_Kind :: enum u8 {
	Unchanged = 0,
	Added     = 1,
	Modified  = 2,
	Deleted   = 3,
}

Lang_Tag :: enum u8 {
	Unknown = 0,
	Odin    = 1,
	Rust    = 2,
	Python  = 3,
	Markdown = 4,
	Config  = 5,
}

Worktree_Info :: struct {
	id:           Worktree_Id,
	repo_id:      Repository_Id,
	repo_name:    string,
	root_path:    string,
	acl_mask:     u64,
	git_branch:   string,
	git_head_sha: string,
	watch_handle: windows.HANDLE,
	has_watch:    bool,
}

Catalog_File_Record :: struct {
	file_id:      File_Id,
	worktree_id:  Worktree_Id,
	rel_path:     string,
	full_path:    string,
	lang:         Lang_Tag,
	acl_mask:     u64,
	content_id:   Content_Id,
	vault_rev_id: i64,
	byte_len:     u64,
	mtime:        i64, // as the file system gives it (100 ns units)
	read_at:      i64, // when the content was last read, same clock
	generation:   Generation_Id,
	deleted:      bool,
}

Change_Journal_Entry :: struct {
	kind:         Change_Kind,
	file_id:      File_Id,
	worktree_id:  Worktree_Id,
	rel_path:     string,
	full_path:    string,
	lang:         Lang_Tag,
	acl_mask:     u64,
	content_id:   Content_Id,
	vault_rev_id: i64,
	byte_len:     u64,
}

Change_Journal :: struct {
	generation: Generation_Id,
	entries:    [dynamic]Change_Journal_Entry,
}

Catalog_Store :: struct {
	allocator:       mem.Allocator,
	vault:           ^kv.Vault,
	vault_owned:     bool,
	next_repo_id:    Repository_Id,
	next_wt_id:      Worktree_Id,
	next_file_id:    File_Id,
	active_gen:      Generation_Id,
	repo_ids:        map[string]Repository_Id,
	worktrees:       [dynamic]Worktree_Info,
	files:           [dynamic]Catalog_File_Record,
	path_to_file_id: map[string]File_Id,       // "<wt_id>:<rel_path>" -> File_Id
	content_to_rev:  map[Content_Id]i64,       // Content_Id -> BC1 rev_id (1 physical blob per unique Content_Id!)
	unique_blobs:    u64,
	dedup_hits:      u64,
	files_read:      u64,                      // files opened and hashed by scans so far
}
