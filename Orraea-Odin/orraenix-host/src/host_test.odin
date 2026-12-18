package orraenix_host

import "core:fmt"
import "core:encoding/json"
import "core:os"
import "core:strings"
import "core:testing"
import arena "../../orraea-arena/src"
import om "../../orraea-memory/src"
import fc "../../foundry-catalog/src"
import fsearch "../../foundry-search/src"

@(test)
test_orraenix_host_arena_end_to_end :: proc(t: ^testing.T) {
	tours := arena.run_integrated_tours(nil)
	defer arena.integrated_tours_receipt_destroy(&tours)
	testing.expect(t, tours.all_passed, "all 7 orraea-arena integrated tours must pass")

	living := arena.run_living_mind_arena(nil)
	defer arena.living_mind_receipt_destroy(&living)
	testing.expect(t, living.all_passed, "all 11 Living Mind scenarios and 8 workloads must pass")
	testing.expect_value(t, living.computational_economics.external_model_calls, 0)
	free_all(context.temp_allocator)
}

@(test)
test_orraenix_host_mcp_foundry_memory_and_fail_closed :: proc(t: ^testing.T) {
	base := "C:\\orraenix-host-test-tmp"
	os.remove_all(base)
	_ = os.make_directory(base)
	defer os.remove_all(base)

	vault_root := "C:\\orraenix-host-test-tmp\\host-vault"
	wt_dir     := "C:\\orraenix-host-test-tmp\\wt-main"
	_ = os.make_directory(wt_dir)
	_ = os.make_directory("C:\\orraenix-host-test-tmp\\wt-main\\.git")
	_ = os.make_directory("C:\\orraenix-host-test-tmp\\wt-main\\.git\\refs")
	_ = os.make_directory("C:\\orraenix-host-test-tmp\\wt-main\\.git\\refs\\heads")
	_ = os.write_entire_file("C:\\orraenix-host-test-tmp\\wt-main\\.git\\HEAD", transmute([]u8)string("ref: refs/heads/main\n"))
	_ = os.write_entire_file("C:\\orraenix-host-test-tmp\\wt-main\\.git\\refs\\heads\\main", transmute([]u8)string("aaaa1111bbbb2222cccc3333dddd4444eeee5555\n"))
	_ = os.write_entire_file("C:\\orraenix-host-test-tmp\\wt-main\\core.odin", transmute([]u8)string(
		"package core\n" +
		"compute_signal :: proc(x: int) -> int { return x + 7 }\n" +
		"driver_loop :: proc(v: int) -> int { return compute_signal(v) }\n",
	))

	cfg := DEFAULT_HOST_CONFIG
	cfg.vault_root = vault_root
	host, ok := orraenix_host_init(cfg)
	testing.expect(t, ok && host != nil, "orraenix_host_init must succeed")
	defer orraenix_host_destroy(host)

	orraenix_host_register_token(host, "tok-owner", "owner-1", 0x07|HOST_ACL_WORKSPACE_EXEC, .Owner)
	orraenix_host_register_token(host, "tok-reader", "reader-1", 0x01, .Restricted)

	wt, wok := fc.catalog_register_worktree(host.catalog, "orraea", wt_dir, 0x01, false)
	testing.expect(t, wok, "register worktree")
	_, cj, sok := fc.catalog_scan_worktree(host.catalog, wt)
	defer fc.change_journal_destroy(&cj)
	testing.expect(t, sok, "scan worktree")
	n_proc, _ := fsearch.foundry_index_apply_journal(host.foundry, cj)
	testing.expect(t, n_proc == 1, "foundry ingest 1 file")

	// Scoped local IPC framing roundtrip
	raw_req := `{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"foundry_search","arguments":{"query":"compute_signal","limit":5}}}`
	frame_bytes := encode_ipc_frame("tok-reader", raw_req)
	defer delete(frame_bytes)
	decoded, dok := decode_ipc_frame(frame_bytes)
	testing.expect(t, dok && decoded.token == "tok-reader" && decoded.payload == raw_req, "IPC frame roundtrip")

	// Fail-closed on unverified/unknown token
	denied_resp := mcp_dispatch(host, "tok-unknown", decoded.payload)
	defer delete(denied_resp)
	testing.expect(t, strings.contains(denied_resp, "ACCESS_DENIED"), "unknown token must fail closed with ACCESS_DENIED")
	list_resp := mcp_dispatch(host, "tok-reader", `{"jsonrpc":"2.0","id":11,"method":"tools/list","params":{}}`)
	defer delete(list_resp)
	_, list_json_err := json.parse(transmute([]u8)list_resp, .JSON, true, context.temp_allocator)
	testing.expect(t, list_json_err == .None && strings.contains(list_resp, "inputSchema"), "MCP tool catalog must be valid JSON with typed schemas")

	// Authorized MCP foundry_search + foundry_archaeology + graph_impact
	search_resp := mcp_dispatch(host, decoded.token, decoded.payload)
	defer delete(search_resp)
	testing.expect(t, strings.contains(search_resp, "compute_signal"), "MCP foundry_search must find compute_signal")

	arch_resp := mcp_dispatch(host, "tok-reader", `{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"foundry_archaeology","arguments":{"symbol":"compute_signal"}}}`)
	defer delete(arch_resp)
	testing.expect(t, strings.contains(arch_resp, "main"), "MCP foundry_archaeology must include branch main")

	imp_resp := mcp_dispatch(host, "tok-reader", `{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"graph_impact","arguments":{"symbol":"compute_signal","limit":8}}}`)
	defer delete(imp_resp)
	testing.expect(t, strings.contains(imp_resp, `\"edges\":1`), "MCP graph_impact must report 1 caller edge")

	// MCP memory_publish + deterministic contradiction rule (zero neural NLI)
	pub_resp := mcp_dispatch(host, "tok-owner", `{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"memory_publish","arguments":{"local_id":"claim-1","title":"Baseline Latency","body":"Latency is 10ms.","idempotency_key":"idem-1"}}}`)
	defer delete(pub_resp)
	testing.expect(t, strings.contains(pub_resp, `\"status\":\"ok\"`), "MCP memory_publish must succeed")

	owner_actor := om.Request_Actor{principal_id = "owner-1", domain_id = host.cfg.domain_id}
	cons, cerr := orraenix_host_record_contradiction_rule(
		host, owner_actor, "obs-contra-1", "Measured 42ms spike", "Observed 42ms under load.",
		om.Record_Key{domain_id = host.cfg.domain_id, local_id = "claim-1"}, "rev-idem-1", "idem-c1",
	)
	defer om.consolidation_receipt_destroy(&cons)
	testing.expect(t, cerr == .None, fmt.tprintf("deterministic contradiction consolidation must succeed, got %v", cerr))

	// MCP recall
	rec_resp := mcp_dispatch(host, "tok-owner", `{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"recall","arguments":{"query":"Baseline Latency"}}}`)
	defer delete(rec_resp)
	testing.expect(t, strings.contains(rec_resp, `\"status\":\"ok\"`), "MCP recall must succeed")

	free_all(context.temp_allocator)
}

@(test)
test_orraenix_host_ssh_bridge_scope_and_cancel :: proc(t: ^testing.T) {
	cfg := DEFAULT_HOST_CONFIG
	cfg.vault_root = "C:\\orraenix-host-ssh-tmp"
	os.remove_all(cfg.vault_root)
	defer os.remove_all(cfg.vault_root)

	host, ok := orraenix_host_init(cfg)
	testing.expect(t, ok, "init host for ssh test")
	defer orraenix_host_destroy(host)
	orraenix_host_register_token(host, "tok-owner", "owner-1", 0x07|HOST_ACL_WORKSPACE_EXEC, .Owner)

	// Path scoping checks (must reject Windows paths & traversal)
	testing.expect(t, ssh_validate_workspace_path(host.ssh_cfg, "/workspace/clean-rust"), "/workspace/clean-rust valid")
	testing.expect(t, !ssh_validate_workspace_path(host.ssh_cfg, "C:\\code land\\clean-rust"), "Windows drive path rejected")
	testing.expect(t, !ssh_validate_workspace_path(host.ssh_cfg, "/workspace/../etc"), "traversal rejected")
	testing.expect(t, !ssh_validate_workspace_path(host.ssh_cfg, "/workspace/contains space"), "shell-unsafe workspace path rejected")
	testing.expect(t, http_origin_allowed("https://lab.kittcloudworx.dpdns.org"), "configured lab origin accepted")
	testing.expect(t, !http_origin_allowed("https://untrusted.example"), "untrusted browser origin rejected")

	// Cancellation check
	denied_exec := mcp_dispatch(host, "tok-reader", `{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"workspace_exec","arguments":{"remote_path":"/workspace","command":"printf denied"}}}`)
	defer delete(denied_exec)
	testing.expect(t, strings.contains(denied_exec, "ACCESS_DENIED"), "non-owner must not acquire workspace execution")

	cancel_resp := mcp_dispatch(host, "tok-owner", `{"jsonrpc":"2.0","id":10,"method":"tools/call","params":{"name":"workspace_cancel","arguments":{"job_id":"job-cancel-1"}}}`)
	defer delete(cancel_resp)
	testing.expect(t, strings.contains(cancel_resp, `\"cancelled\":true`), "workspace_cancel must mark job cancelled")

	exec_res := ssh_exec_remote(host, "job-cancel-1", "/workspace/clean-rust", "echo hi")
	defer ssh_exec_result_destroy(&exec_res)
	testing.expect(t, exec_res.status == .Cancelled, "cancelled job must return .Cancelled")

	argv, argv_ok := ssh_build_exec_argv(host.ssh_cfg, "/workspace/clean-rust", "printf one", context.temp_allocator)
	testing.expect(t, argv_ok && len(argv) > 0, "valid workspace command should produce SSH argv")
	testing.expect(t, strings.contains(argv[len(argv)-1], "timeout --signal=TERM") && strings.contains(argv[len(argv)-1], "ReadWritePaths=/workspace") && strings.contains(argv[len(argv)-1], "ProtectSystem=strict"), "SSH command should be time-bounded and workspace-write-scoped")
	free_all(context.temp_allocator)

	// Live probe to 10.77.0.2:2222 (informational; offline LAN host is reported cleanly)
	reachable := ssh_probe_reachable(host.ssh_cfg)
	fmt.printf("LAN SSH bridge (10.77.0.2:2222) reachable=%t\n", reachable)
	free_all(context.temp_allocator)
}

@(test)
test_orraenix_host_hwnd_surface_and_soak :: proc(t: ^testing.T) {
	vault_root := "C:\\orraenix-host-soak-tmp"
	os.remove_all(vault_root)
	defer os.remove_all(vault_root)

	cfg := DEFAULT_HOST_CONFIG
	cfg.vault_root = vault_root
	host, ok := orraenix_host_init(cfg)
	testing.expect(t, ok, "init host for soak")
	defer orraenix_host_destroy(host)
	orraenix_host_register_token(host, "tok-owner", "owner-1", 0x07, .Owner)

	surf_ok := orraenix_host_attach_hidden_hwnd_surface(host, 320, 240)
	testing.expect(t, surf_ok, "hidden Win32 HWND + WGPU surface must attach cleanly")
	if surf_ok {
		for i in 0..<60 {
			w := u32(320 + (i % 4) * 16)
			h := u32(240 + (i % 4) * 16)
			pok := orraenix_host_resize_and_present(host, w, h)
			testing.expect(t, pok, "HWND surface resize+present must succeed across 60 frames")
		}
	}

	// Sustained 20-session MCP soak
	for i in 0..<20 {
		req := fmt.tprintf(`%s"jsonrpc":"2.0","id":%d,"method":"tools/list"%s`, "{", i + 1, "}")
		resp := mcp_dispatch(host, "tok-owner", req)
		testing.expect(t, strings.contains(resp, "foundry_search"), "tools/list soak")
		delete(resp)
	}
	free_all(context.temp_allocator)
}
