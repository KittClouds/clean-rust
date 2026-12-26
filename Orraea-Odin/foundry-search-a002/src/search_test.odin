package foundry_search_a002

import "core:fmt"
import "core:os"
import "core:testing"
import fc "../../foundry-catalog-a002/src"
import fs "../../foundry-syntax-a002/src"

@(test)
test_foundry_search_acl_fusion_incremental_and_archaeology :: proc(t: ^testing.T) {
	tmp_dir := "C:\\foundry-search-a002-test-tmp"
	os.remove_all(tmp_dir)
	wt_main   := "C:\\foundry-search-a002-test-tmp\\wt_main"
	wt_exp    := "C:\\foundry-search-a002-test-tmp\\wt_exp"
	vault_dir := "C:\\foundry-search-a002-test-tmp\\vault"
	_ = os.make_directory(tmp_dir)
	_ = os.make_directory(wt_main)
	_ = os.make_directory(wt_exp)
	_ = os.make_directory("C:\\foundry-search-a002-test-tmp\\wt_main\\.git")
	_ = os.make_directory("C:\\foundry-search-a002-test-tmp\\wt_main\\.git\\refs")
	_ = os.make_directory("C:\\foundry-search-a002-test-tmp\\wt_main\\.git\\refs\\heads")
	_ = os.make_directory("C:\\foundry-search-a002-test-tmp\\wt_exp\\.git")
	_ = os.make_directory("C:\\foundry-search-a002-test-tmp\\wt_exp\\.git\\refs")
	_ = os.make_directory("C:\\foundry-search-a002-test-tmp\\wt_exp\\.git\\refs\\heads")

	_ = os.write_entire_file("C:\\foundry-search-a002-test-tmp\\wt_main\\.git\\HEAD", transmute([]u8)string("ref: refs/heads/main\n"))
	_ = os.write_entire_file("C:\\foundry-search-a002-test-tmp\\wt_main\\.git\\refs\\heads\\main", transmute([]u8)string("1111111111111111111111111111111111111111\n"))
	_ = os.write_entire_file("C:\\foundry-search-a002-test-tmp\\wt_exp\\.git\\HEAD", transmute([]u8)string("ref: refs/heads/exp-fst\n"))
	_ = os.write_entire_file("C:\\foundry-search-a002-test-tmp\\wt_exp\\.git\\refs\\heads\\exp-fst", transmute([]u8)string("2222222222222222222222222222222222222222\n"))

	pub_code := `package engine
fast_boundary_scan :: proc(x: int) -> int {
	return x + 1
}
run_pipeline :: proc(v: int) -> int {
	return fast_boundary_scan(v)
}
`
	priv_code := `package secret
vault_master_seal :: proc(k: int) -> int {
	return k * 7
}
`
	exp_code := `package engine
fast_boundary_scan :: proc(x: int) -> int {
	return x + 2
}
`
	_ = os.write_entire_file("C:\\foundry-search-a002-test-tmp\\wt_main\\engine.odin", transmute([]u8)pub_code)
	_ = os.write_entire_file("C:\\foundry-search-a002-test-tmp\\wt_main\\secret.odin", transmute([]u8)priv_code)
	_ = os.write_entire_file("C:\\foundry-search-a002-test-tmp\\wt_exp\\engine.odin", transmute([]u8)exp_code)

	cat, ok := fc.catalog_init(vault_dir)
	testing.expect(t, ok && cat != nil, "catalog_init must succeed")
	defer {
		fc.catalog_destroy(cat)
		os.remove_all(tmp_dir)
	}

	w_main, ok1 := fc.catalog_register_worktree(cat, "orraea", wt_main, 0x01, false)
	w_exp, ok2  := fc.catalog_register_worktree(cat, "orraea", wt_exp, 0x02, false)
	testing.expect(t, ok1 && ok2, "register worktrees must succeed")

	_, cj_m, sok_m := fc.catalog_scan_worktree(cat, w_main)
	defer fc.change_journal_destroy(&cj_m)
	_, cj_e, sok_e := fc.catalog_scan_worktree(cat, w_exp)
	defer fc.change_journal_destroy(&cj_e)
	testing.expect(t, sok_m && sok_e, "catalog_scan_worktree must succeed")

	// Set private ACL 0x04 on secret.odin entry
	for &e in cj_m.entries {
		if e.rel_path == "secret.odin" {
			e.acl_mask = 0x04
		}
	}

	sr := fs.syntax_resolver_init()
	defer fs.syntax_resolver_destroy(sr)

	eng := foundry_search_init(cat, sr)
	defer foundry_search_destroy(eng)

	host_token_register(&eng.registry, "tok-restricted", "reader-1", 0x01, .Restricted)
	host_token_register(&eng.registry, "tok-owner", "owner-1", 0x07, .Owner)

	p1, lex1 := foundry_index_apply_journal(eng, cj_m)
	p2, lex2 := foundry_index_apply_journal(eng, cj_e)
	testing.expect(t, p1 == 2 && p2 == 1 && lex1 && lex2, "initial journal ingest must process 3 files")

	// 1. Fail-closed unbound/unknown token BEFORE any retrieval
	denied := foundry_search_query(eng, "tok-unknown", "vault_master_seal")
	defer foundry_search_result_destroy(&denied)
	testing.expect(t, denied.status == .Access_Denied && denied.lanes_executed == 0 && len(denied.hits) == 0, "unknown token must fail closed before retrieval")

	// 2. Restricted principal cannot see secret.odin (0x04) or wt_exp (0x02)
	r_priv := foundry_search_query(eng, "tok-restricted", "vault_master_seal")
	defer foundry_search_result_destroy(&r_priv)
	testing.expect(t, r_priv.status == .Ok && len(r_priv.hits) == 0, "restricted principal must receive 0 hits for private 0x04 symbol")

	// 3. Owner sees vault_master_seal
	o_priv := foundry_search_query(eng, "tok-owner", "vault_master_seal")
	defer foundry_search_result_destroy(&o_priv)
	testing.expect(t, o_priv.status == .Ok && len(o_priv.hits) >= 1, "owner must retrieve private 0x04 symbol")

	// 4. 4-lane fusion + CamelHump / caller enrichment on fast_boundary_scan
	r_pub := foundry_search_query(eng, "tok-restricted", "fast_boundary_scan", nil, 10, true)
	defer foundry_search_result_destroy(&r_pub)
	testing.expect(t, r_pub.status == .Ok && len(r_pub.hits) >= 1, "restricted principal must find public fast_boundary_scan")
	testing.expect(t, (r_pub.lanes_executed & (LANE_EXACT_BIT | LANE_LEXICAL_BIT | LANE_SEMANTIC_BIT | LANE_GRAPH_BIT)) == 0x0F, "all 4 lanes must execute")
	testing.expect(t, r_pub.hits[0].callers >= 1, "graph lane must enrich caller count from run_pipeline")

	// 5. Incremental body-only edit reuses E1 semantic embedding without re-quantizing
	pub_body_edit := `package engine
fast_boundary_scan :: proc(x: int) -> int {
	return x + 42
}
run_pipeline :: proc(v: int) -> int {
	return fast_boundary_scan(v)
}
`
	_ = os.write_entire_file("C:\\foundry-search-a002-test-tmp\\wt_main\\engine.odin", transmute([]u8)pub_body_edit)
	_, cj_m2, _ := fc.catalog_scan_worktree(cat, w_main)
	defer fc.change_journal_destroy(&cj_m2)
	proc2, _ := foundry_index_apply_journal(eng, cj_m2)
	testing.expect(t, proc2 == 1 && eng.e1_reused_count >= 1, "body-only edit must reuse E1 embedding")

	// 6. Grounded archaeology across worktrees for owner (sees both main and exp-fst!)
	arch, astat := foundry_archaeology_lookup(eng, "tok-owner", "fast_boundary_scan")
	defer foundry_archaeology_destroy(&arch)
	testing.expect(t, astat == .Ok && len(arch) == 2, fmt.tprintf("owner archaeology must see 2 worktrees, got %d", len(arch)))

	// Restricted archaeology sees only main (0x01), not exp-fst (0x02)
	arch_r, arstat := foundry_archaeology_lookup(eng, "tok-restricted", "fast_boundary_scan")
	defer foundry_archaeology_destroy(&arch_r)
	testing.expect(t, arstat == .Ok && len(arch_r) == 1 && arch_r[0].branch_name == "main", "restricted archaeology must stay scoped to 0x01 main")

	free_all(context.temp_allocator)
}
