package foundry_search_a002

import "core:strings"

// ── HostTokenRegistry (Pre-Retrieval Fail-Closed ACL) ─────────────────────────

host_token_registry_init :: proc(allocator := context.allocator) -> Host_Token_Registry {
	return Host_Token_Registry{
		principals = make(map[string]Host_Principal, 16, allocator),
		allocator  = allocator,
	}
}

host_token_registry_destroy :: proc(reg: ^Host_Token_Registry) {
	if reg == nil do return
	alloc := reg.allocator
	for k, v in reg.principals {
		delete(k, alloc)
		delete(v.principal_id, alloc)
	}
	delete(reg.principals)
	reg^ = {}
}

host_token_register :: proc(
	reg:          ^Host_Token_Registry,
	token:        string,
	principal_id: string,
	acl_mask:     u64,
	role:         Principal_Role,
) {
	if reg == nil || len(token) == 0 do return
	alloc := reg.allocator
	if old, ok := reg.principals[token]; ok {
		delete(old.principal_id, alloc)
		reg.principals[token] = Host_Principal{
			principal_id = strings.clone(principal_id, alloc),
			acl_mask     = acl_mask,
			role         = role,
			active       = true,
		}
		return
	}
	reg.principals[strings.clone(token, alloc)] = Host_Principal{
		principal_id = strings.clone(principal_id, alloc),
		acl_mask     = acl_mask,
		role         = role,
		active       = true,
	}
}

host_token_revoke :: proc(reg: ^Host_Token_Registry, token: string) {
	if reg == nil do return
	if p, ok := &reg.principals[token]; ok {
		p.active = false
		p.acl_mask = 0
		p.role = .Denied
	}
}

// Authenticates strictly by verified token; any caller-supplied role/ACL metadata is ignored.
host_token_authenticate :: proc(reg: ^Host_Token_Registry, token: string) -> (principal: Host_Principal, ok: bool) {
	if reg == nil || len(token) == 0 do return {}, false
	p, found := reg.principals[token]
	if !found || !p.active || p.role == .Denied || p.acl_mask == 0 {
		return {}, false
	}
	return p, true
}
