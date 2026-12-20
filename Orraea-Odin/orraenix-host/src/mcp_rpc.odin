package orraenix_host

import "core:encoding/json"
import "core:fmt"
import "core:strings"
import om "../../orraea-memory/src"
import rr "../../orraea-recall/src"
import fsearch "../../foundry-search/src"
import pg "../../pharos-graph/src"

IPC_MAGIC :: "ORX1"

// ── Scoped Local IPC Framing (for phoenix-shell-proof) ────────────────────────

encode_ipc_frame :: proc(token, payload: string, allocator := context.allocator) -> []u8 {
	tlen := u32(len(token))
	plen := u32(len(payload))
	buf := make([]u8, 12 + len(token) + len(payload), allocator)
	copy(buf[0:4], transmute([]u8)string(IPC_MAGIC))
	buf[4] = u8(tlen & 0xFF)
	buf[5] = u8((tlen >> 8) & 0xFF)
	buf[6] = u8((tlen >> 16) & 0xFF)
	buf[7] = u8((tlen >> 24) & 0xFF)
	buf[8] = u8(plen & 0xFF)
	buf[9] = u8((plen >> 8) & 0xFF)
	buf[10] = u8((plen >> 16) & 0xFF)
	buf[11] = u8((plen >> 24) & 0xFF)
	copy(buf[12 : 12 + len(token)], transmute([]u8)token)
	copy(buf[12 + len(token):], transmute([]u8)payload)
	return buf
}

decode_ipc_frame :: proc(raw: []u8) -> (frame: Ipc_Frame, ok: bool) {
	if len(raw) < 12 do return {}, false
	if string(raw[0:4]) != IPC_MAGIC do return {}, false
	tlen := int(u32(raw[4]) | (u32(raw[5]) << 8) | (u32(raw[6]) << 16) | (u32(raw[7]) << 24))
	plen := int(u32(raw[8]) | (u32(raw[9]) << 8) | (u32(raw[10]) << 16) | (u32(raw[11]) << 24))
	if 12 + tlen + plen != len(raw) do return {}, false
	return Ipc_Frame{
		token   = string(raw[12 : 12 + tlen]),
		payload = string(raw[12 + tlen : 12 + tlen + plen]),
	}, true
}

// ── MCP JSON-RPC 2.0 Dispatcher ───────────────────────────────────────────────

@(private)
json_str_field :: proc(obj: json.Object, key: string, def := "") -> string {
	v, ok := obj[key]
	if !ok do return def
	s, is_s := v.(json.String)
	if !is_s do return def
	return s
}

@(private)
json_int_field :: proc(obj: json.Object, key: string, def := 0) -> int {
	v, ok := obj[key]
	if !ok do return def
	#partial switch n in v {
	case json.Integer:
		return int(n)
	case json.Float:
		return int(n)
	}
	return def
}

@(private)
rpc_err :: proc(id_str: string, code: int, msg: string, allocator := context.allocator) -> string {
	return fmt.aprintf(`%s"jsonrpc":"2.0","id":%s,"error":%s"code":%d,"message":"%s"%s%s`, "{", id_str, "{", code, msg, "}", "}", allocator = allocator)
}

@(private)
rpc_ok_tool :: proc(id_str: string, text_json: string, is_err := false, allocator := context.allocator) -> string {
	return fmt.aprintf(
		`%s"jsonrpc":"2.0","id":%s,"result":%s"content":[%s"type":"text","text":%q%s],"isError":%t%s%s`,
		"{", id_str, "{", "{", text_json, "}", is_err, "}", "}", allocator = allocator,
	)
}

mcp_dispatch :: proc(
	host:     ^Orraenix_Host,
	token:    string,
	req_json: string,
	allocator := context.allocator,
) -> string {
	if host == nil do return rpc_err("null", -32603, "host is nil", allocator)
	val, perr := json.parse(transmute([]u8)req_json, .JSON, true, context.temp_allocator)
	if perr != .None {
		return rpc_err("null", -32700, "parse error", allocator)
	}
	obj, is_obj := val.(json.Object)
	if !is_obj do return rpc_err("null", -32600, "invalid request", allocator)

	id_str := "null"
	if id_v, has_id := obj["id"]; has_id {
		#partial switch iv in id_v {
		case json.Integer:
			id_str = fmt.tprintf("%d", iv)
		case json.String:
			id_str = fmt.tprintf("%q", iv)
		}
	}

	method := json_str_field(obj, "method")
	switch method {
	case "initialize":
		return fmt.aprintf(
			`%s"jsonrpc":"2.0","id":%s,"result":%s"protocolVersion":"2025-11-25","capabilities":%s"tools":%s%s%s,"serverInfo":%s"name":"orraenix-host","version":"0.2.0"%s%s%s`,
			"{", id_str, "{", "{", "{", "}", "}", "{", "}", "}", "}", allocator = allocator,
		)
	case "tools/list":
		tool_list := `{"tools":[
			{"name":"recall","description":"Recall authorized scientific memory.","inputSchema":{"type":"object","properties":{"query":{"type":"string","minLength":1,"maxLength":4096},"domain_id":{"type":"string","maxLength":128}},"required":["query"],"additionalProperties":false}},
			{"name":"foundry_search","description":"Search authorized code symbols and source spans.","inputSchema":{"type":"object","properties":{"query":{"type":"string","minLength":1,"maxLength":4096},"limit":{"type":"integer","minimum":1,"maximum":50}},"required":["query"],"additionalProperties":false}},
			{"name":"foundry_archaeology","description":"Find symbol history across indexed worktrees.","inputSchema":{"type":"object","properties":{"symbol":{"type":"string","minLength":1,"maxLength":512}},"required":["symbol"],"additionalProperties":false}},
			{"name":"memory_publish","description":"Publish a proposed scientific note to the authorized domain.","inputSchema":{"type":"object","properties":{"domain_id":{"type":"string","maxLength":128},"local_id":{"type":"string","minLength":1,"maxLength":128},"title":{"type":"string","minLength":1,"maxLength":512},"body":{"type":"string","minLength":1,"maxLength":16384},"idempotency_key":{"type":"string","minLength":1,"maxLength":128}},"required":["local_id","title","body","idempotency_key"],"additionalProperties":false}},
			{"name":"graph_impact","description":"Return bounded Pharos impact edges for a symbol.","inputSchema":{"type":"object","properties":{"symbol":{"type":"string","minLength":1,"maxLength":512},"limit":{"type":"integer","minimum":1,"maximum":128}},"required":["symbol"],"additionalProperties":false}},
			{"name":"workspace_exec","description":"Execute one shell command over authenticated SSH from a validated directory beneath /workspace. A systemd user sandbox makes the system read-only, confines persistent writes to /workspace, and uses a private /tmp. Commands are limited to 8192 characters and 120 seconds; output is returned as UTF-8 text.","inputSchema":{"type":"object","properties":{"job_id":{"type":"string","minLength":1,"maxLength":128},"remote_path":{"type":"string","minLength":10,"maxLength":1024,"pattern":"^/workspace(/[A-Za-z0-9_.-]+)*$"},"command":{"type":"string","minLength":1,"maxLength":8192}},"required":["command"],"additionalProperties":false}},
			{"name":"workspace_cancel","description":"Cancel a workspace job ID before its execution starts.","inputSchema":{"type":"object","properties":{"job_id":{"type":"string","minLength":1,"maxLength":128}},"required":["job_id"],"additionalProperties":false}}
		]}`
		sb := strings.builder_make(allocator)
		strings.write_string(&sb, `{"jsonrpc":"2.0","id":`)
		strings.write_string(&sb, id_str)
		strings.write_string(&sb, `,"result":`)
		strings.write_string(&sb, tool_list)
		strings.write_byte(&sb, '}')
		return strings.to_string(sb)
	case "tools/call":
		// Fail-closed pre-retrieval authentication on every tool call
		principal, auth_ok := fsearch.host_token_authenticate(&host.foundry.registry, token)
		if !auth_ok && host.cfg.require_verified_reads {
			return rpc_err(id_str, -32001, "ACCESS_DENIED", allocator)
		}
		params_v, has_p := obj["params"]
		if !has_p do return rpc_err(id_str, -32602, "missing params", allocator)
		params, p_obj := params_v.(json.Object)
		if !p_obj do return rpc_err(id_str, -32602, "invalid params", allocator)
		tname := json_str_field(params, "name")
		if tname == "workspace_exec" || tname == "workspace_cancel" {
			if !auth_ok || (principal.role != .Engineer && principal.role != .Owner) || (principal.acl_mask & HOST_ACL_WORKSPACE_EXEC) == 0 {
				return rpc_err(id_str, -32001, "ACCESS_DENIED", allocator)
			}
		}
		args_v, has_a := params["arguments"]
		args: json.Object
		if has_a {
			if ao, a_ok := args_v.(json.Object); a_ok do args = ao
		}

		switch tname {
		case "foundry_search":
			q := json_str_field(args, "query")
			lim := json_int_field(args, "limit", 10)
			res := fsearch.foundry_search_query(host.foundry, token, q, nil, lim, true, context.temp_allocator)
			if res.status != .Ok {
				return rpc_err(id_str, -32001, "ACCESS_DENIED", allocator)
			}
			sb := strings.builder_make(context.temp_allocator)
			fmt.sbprintf(&sb, `%s"status":"ok","count":%d,"lanes":%d,"hits":[`, "{", len(res.hits), res.lanes_executed)
			for h, idx in res.hits {
				if idx > 0 do strings.write_byte(&sb, ',')
				fmt.sbprintf(&sb, `%s"sym_id":%d,"qualified":%q,"file":%q,"worktree":%q,"callers":%d,"score":%.4f%s`,
					"{", h.sym_id, h.qualified_name, h.file_path, h.worktree_id, h.callers, h.score, "}")
			}
			strings.write_string(&sb, `]}`)
			return rpc_ok_tool(id_str, strings.to_string(sb), false, allocator)

		case "foundry_archaeology":
			sym := json_str_field(args, "symbol")
			hits, st := fsearch.foundry_archaeology_lookup(host.foundry, token, sym, context.temp_allocator)
			if st != .Ok {
				return rpc_err(id_str, -32001, "ACCESS_DENIED", allocator)
			}
			sb := strings.builder_make(context.temp_allocator)
			fmt.sbprintf(&sb, `%s"status":"ok","count":%d,"worktrees":[`, "{", len(hits))
			for h, idx in hits {
				if idx > 0 do strings.write_byte(&sb, ',')
				fmt.sbprintf(&sb, `%s"branch":%q,"head_sha":%q,"file":%q,"rev_id":%d%s`,
					"{", h.branch_name, h.head_sha, h.file_path, h.rev_id, "}")
			}
			strings.write_string(&sb, `]}`)
			return rpc_ok_tool(id_str, strings.to_string(sb), false, allocator)

		case "graph_impact":
			sym := json_str_field(args, "symbol")
			lim := u32(json_int_field(args, "limit", 16))
			sc := pg.traversal_scratch_init(32, 64)
			defer pg.traversal_scratch_destroy(&sc)
			gres := pg.traversal_result_init()
			defer pg.traversal_result_destroy(&gres)
			pg.pharos_impact(&host.foundry.graph, &sc, &gres, sym, 2, lim, principal.acl_mask)
			payload := fmt.tprintf(`%s"status":"ok","edges":%d%s`, "{", len(gres.edges), "}")
			return rpc_ok_tool(id_str, payload, false, allocator)

		case "recall":
			q := json_str_field(args, "query")
			dom := json_str_field(args, "domain_id", host.cfg.domain_id)
			actor := om.Request_Actor{principal_id = principal.principal_id, domain_id = dom}
			req := rr.simple_recall_request(dom, q)
			pkt, rerr := rr.execute_recall(host.recall_engine, actor, req)
			defer rr.destroy_recall_packet(&pkt)
			if rerr != .None {
				return rpc_ok_tool(id_str, fmt.tprintf(`%s"status":"error","code":%d%s`, "{", int(rerr), "}"), true, allocator)
			}
			payload := fmt.tprintf(`%s"status":"ok","candidates":%d%s`, "{", len(pkt.ranked_candidates), "}")
			return rpc_ok_tool(id_str, payload, false, allocator)

		case "memory_publish":
			lid := json_str_field(args, "local_id")
			title := json_str_field(args, "title")
			body := json_str_field(args, "body")
			idem := json_str_field(args, "idempotency_key")
			dom := json_str_field(args, "domain_id", host.cfg.domain_id)
			actor := om.Request_Actor{principal_id = principal.principal_id, domain_id = dom}
			rev := fmt.tprintf("rev-%s", idem)
			mut := om.Record_Mutation{
				key         = om.Record_Key{domain_id = dom, local_id = lid},
				revision_id = rev,
				format_id   = "text/utf-8",
				schema_id   = "orraea/host/v1",
				payload     = transmute([]u8)body,
				envelope    = om.Record_Envelope{
					schema_version     = 1,
					lifecycle          = .Proposed,
					access_tier        = .Domain_Shared,
					owner_principal_id = principal.principal_id,
					title              = title,
					family_data        = om.Family_Data{family = .Scientific, kind_label = "note"},
				},
			}
			muts := [1]om.Record_Mutation{mut}
			rec, perr2 := om.publish(host.memory_store, actor, om.Typed_Change_Set{
				commit_id       = fmt.tprintf("c-%s", idem),
				idempotency_key = idem,
				records         = muts[:],
			})
			defer om.commit_receipt_destroy(&rec)
			if perr2 != .None {
				return rpc_ok_tool(id_str, fmt.tprintf(`%s"status":"error","code":%d%s`, "{", int(perr2), "}"), true, allocator)
			}
			payload := fmt.tprintf(`%s"status":"ok","commit_id":%q,"revision_id":%q%s`, "{", rec.commit_id, rev, "}")
			return rpc_ok_tool(id_str, payload, false, allocator)

		case "workspace_exec":
			job_id := json_str_field(args, "job_id", "job-1")
			rpath := json_str_field(args, "remote_path", "/workspace")
			cmd := json_str_field(args, "command")
			sres := ssh_exec_remote(host, job_id, rpath, cmd, context.temp_allocator)
			payload := fmt.tprintf(`%s"status":%d,"exit_code":%d,"stdout":%q,"stderr":%q%s`, "{", int(sres.status), sres.exit_code, sres.stdout, sres.stderr, "}")
			tool_err := sres.status != .Ok || sres.exit_code != 0
			ssh_exec_result_destroy(&sres, context.temp_allocator)
			return rpc_ok_tool(id_str, payload, tool_err, allocator)

		case "workspace_cancel":
			job_id := json_str_field(args, "job_id", "job-1")
			cok := ssh_cancel_job(host, job_id)
			return rpc_ok_tool(id_str, fmt.tprintf(`%s"cancelled":%t%s`, "{", cok, "}"), false, allocator)

		case:
			return rpc_err(id_str, -32601, "unknown tool", allocator)
		}
	case:
		return rpc_err(id_str, -32601, "method not found", allocator)
	}
}
