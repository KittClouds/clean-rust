package orraenix_host

import "core:fmt"
import "core:os"
import "core:strings"
import "core:sys/windows"
import wgpu "vendor:wgpu"
import om "../../orraea-memory/src"
import rr "../../orraea-recall/src"
import fc "../../foundry-catalog/src"
import fs "../../foundry-syntax/src"
import fsearch "../../foundry-search/src"
import gr "../../graph-render-v2/src"

@(private)
host_adapter_cb :: proc "c" (status: wgpu.RequestAdapterStatus, adapter: wgpu.Adapter, message: string, u1, u2: rawptr) {
	res := cast(^struct { done: bool, ok: bool, adapter: wgpu.Adapter })u1
	if res == nil do return
	res.adapter = adapter
	res.ok = status == .Success && adapter != nil
	res.done = true
}

@(private)
host_device_cb :: proc "c" (status: wgpu.RequestDeviceStatus, device: wgpu.Device, message: string, u1, u2: rawptr) {
	res := cast(^struct { done: bool, ok: bool, device: wgpu.Device })u1
	if res == nil do return
	res.device = device
	res.ok = status == .Success && device != nil
	res.done = true
}

orraenix_host_init :: proc(
	cfg:       Host_Config,
	allocator := context.allocator,
) -> (host: ^Orraenix_Host, ok: bool) {
	if len(cfg.vault_root) == 0 do return nil, false
	_ = os.make_directory_all(cfg.vault_root)
	mem_dir := fmt.tprintf("%s\\memory", cfg.vault_root)
	cat_dir := fmt.tprintf("%s\\foundry-vault", cfg.vault_root)
	_ = os.make_directory_all(mem_dir)
	_ = os.make_directory_all(cat_dir)

	mcfg := rr.recommended_recall_memory_config(mem_dir)
	store, merr := om.memory_open(mcfg)
	if merr != .None || store == nil do return nil, false

	dom_id := cfg.domain_id if len(cfg.domain_id) > 0 else "orraenix-main"
	_, derr := om.create_domain(store, om.Domain_Definition{
		domain_id          = dom_id,
		kind               = .Scientific_Library,
		display_name       = dom_id,
		isolation          = .Shared_Database,
		policy_version     = 1,
		owner_principal_id = "owner-1",
		owner_kind         = .Human,
		idempotency_key    = fmt.tprintf("dom-%s", dom_id),
		commit_id          = fmt.tprintf("dom-%s", dom_id),
	})
	_ = derr

	recall_eng := rr.recall_engine_init(store)
	if recall_eng == nil {
		om.memory_close(store)
		return nil, false
	}

	cat, cok := fc.catalog_init(cat_dir, allocator)
	if !cok || cat == nil {
		rr.recall_engine_destroy(recall_eng)
		om.memory_close(store)
		return nil, false
	}

	sr := fs.syntax_resolver_init(allocator)
	f_eng := fsearch.foundry_search_init(cat, sr, allocator)

	host = new(Orraenix_Host, allocator)
	host.cfg = Host_Config{
		vault_root             = strings.clone(cfg.vault_root, allocator),
		domain_id              = strings.clone(dom_id, allocator),
		ssh_host               = strings.clone(cfg.ssh_host, allocator),
		ssh_port               = cfg.ssh_port,
		ssh_user               = strings.clone(cfg.ssh_user, allocator),
		ssh_key_path           = strings.clone(cfg.ssh_key_path, allocator),
		ssh_workspace_root     = strings.clone(cfg.ssh_workspace_root, allocator),
		require_verified_reads = cfg.require_verified_reads,
	}
	host.memory_store  = store
	host.recall_engine = recall_eng
	host.catalog       = cat
	host.syntax        = sr
	host.foundry       = f_eng
	host.ssh_cfg = Ssh_Bridge_Config{
		host           = host.cfg.ssh_host,
		port           = host.cfg.ssh_port,
		user           = host.cfg.ssh_user,
		key_path       = host.cfg.ssh_key_path,
		workspace_root = host.cfg.ssh_workspace_root,
	}
	host.ssh_jobs  = make(map[string]Ssh_Job_State, 8, allocator)
	host.allocator = allocator
	return host, true
}

orraenix_host_destroy :: proc(host: ^Orraenix_Host) {
	if host == nil do return
	alloc := host.allocator
	orraenix_host_detach_surface(host)
	ssh_jobs_destroy(&host.ssh_jobs, alloc)
	fsearch.foundry_search_destroy(host.foundry)
	fs.syntax_resolver_destroy(host.syntax)
	fc.catalog_destroy(host.catalog)
	rr.recall_engine_destroy(host.recall_engine)
	om.memory_close(host.memory_store)
	delete(host.cfg.vault_root, alloc)
	delete(host.cfg.domain_id, alloc)
	delete(host.cfg.ssh_host, alloc)
	delete(host.cfg.ssh_user, alloc)
	delete(host.cfg.ssh_key_path, alloc)
	delete(host.cfg.ssh_workspace_root, alloc)
	free(host, alloc)
}

orraenix_host_register_token :: proc(
	host:         ^Orraenix_Host,
	token:        string,
	principal_id: string,
	acl_mask:     u64,
	role:         fsearch.Principal_Role,
) {
	if host == nil || host.foundry == nil do return
	fsearch.host_token_register(&host.foundry.registry, token, principal_id, acl_mask, role)
}

// Deterministic contradiction + consolidation rule (zero neural/BERT NLI runtime)
orraenix_host_record_contradiction_rule :: proc(
	host:           ^Orraenix_Host,
	actor:          om.Request_Actor,
	obs_local_id:   string,
	title:          string,
	body:           string,
	target_key:     om.Record_Key,
	target_rev_id:  string,
	idem_key:       string,
) -> (receipt: om.Consolidation_Receipt, err: om.Memory_Error) {
	if host == nil || host.memory_store == nil do return {}, .Invalid_Input
	return om.consolidate_observation(host.memory_store, actor, actor.domain_id, om.Observation_Input{
		local_id        = obs_local_id,
		title           = title,
		statement_text  = body,
		access_tier     = .Domain_Shared,
		intent          = .Explicit_Correction,
		has_target_ref  = true,
		target_ref      = om.Record_Ref{key = target_key, revision_id = target_rev_id},
		rationale       = "deterministic contradiction rule",
		idempotency_key = idem_key,
	})
}

// ── Win32 HWND Surface Seam (graph-render-v2) ─────────────────────────────────

orraenix_host_attach_hidden_hwnd_surface :: proc(host: ^Orraenix_Host, width, height: u32) -> (ok: bool) {
	if host == nil || width == 0 || height == 0 do return false
	orraenix_host_detach_surface(host)

	hinst := windows.GetModuleHandleW(nil)
	cls_name := windows.utf8_to_wstring("STATIC")
	win_name := windows.utf8_to_wstring("OrraenixHostHeadlessSurface")
	hwnd := windows.CreateWindowExW(
		0,
		cls_name,
		win_name,
		windows.WS_OVERLAPPEDWINDOW,
		0, 0, i32(width), i32(height),
		nil, nil, windows.HANDLE(hinst), nil,
	)
	if hwnd == nil do return false

	inst := wgpu.CreateInstance()
	if inst == nil {
		windows.DestroyWindow(hwnd)
		return false
	}

	ad_res: struct { done: bool, ok: bool, adapter: wgpu.Adapter }
	_ = wgpu.InstanceRequestAdapter(inst, &wgpu.RequestAdapterOptions{
		featureLevel         = .Core,
		powerPreference      = .HighPerformance,
		forceFallbackAdapter = false,
	}, {
		mode      = .AllowProcessEvents,
		callback  = host_adapter_cb,
		userdata1 = &ad_res,
	})
	for i := 0; i < 1000 && !ad_res.done; i += 1 {
		wgpu.InstanceProcessEvents(inst)
	}
	if !ad_res.ok || ad_res.adapter == nil {
		wgpu.InstanceRelease(inst)
		windows.DestroyWindow(hwnd)
		return false
	}

	dev_res: struct { done: bool, ok: bool, device: wgpu.Device }
	_ = wgpu.AdapterRequestDevice(ad_res.adapter, nil, {
		mode      = .AllowProcessEvents,
		callback  = host_device_cb,
		userdata1 = &dev_res,
	})
	for i := 0; i < 1000 && !dev_res.done; i += 1 {
		wgpu.InstanceProcessEvents(inst)
	}
	if !dev_res.ok || dev_res.device == nil {
		wgpu.AdapterRelease(ad_res.adapter)
		wgpu.InstanceRelease(inst)
		windows.DestroyWindow(hwnd)
		return false
	}

	ctx, _, serr := gr.surface_create_from_hwnd(inst, ad_res.adapter, dev_res.device, rawptr(hinst), rawptr(hwnd), width, height)
	if serr != .None {
		wgpu.DeviceRelease(dev_res.device)
		wgpu.AdapterRelease(ad_res.adapter)
		wgpu.InstanceRelease(inst)
		windows.DestroyWindow(hwnd)
		return false
	}

	host.hwnd          = hwnd
	host.wgpu_instance = inst
	host.wgpu_adapter  = ad_res.adapter
	host.wgpu_device   = dev_res.device
	host.surface_ctx   = ctx
	host.surface_ready = true
	return true
}

orraenix_host_resize_and_present :: proc(host: ^Orraenix_Host, width, height: u32) -> bool {
	if host == nil || !host.surface_ready do return false
	if gr.surface_resize(&host.surface_ctx, width, height) != .None do return false
	frame, aerr := gr.surface_acquire_frame(&host.surface_ctx)
	if aerr != .None do return false
	if gr.surface_present_frame(&host.surface_ctx, &frame) != .None do return false
	return true
}

orraenix_host_detach_surface :: proc(host: ^Orraenix_Host) {
	if host == nil do return
	if host.surface_ready {
		gr.surface_destroy(&host.surface_ctx)
		host.surface_ready = false
	}
	if host.wgpu_device != nil {
		wgpu.DeviceRelease(host.wgpu_device)
		host.wgpu_device = nil
	}
	if host.wgpu_adapter != nil {
		wgpu.AdapterRelease(host.wgpu_adapter)
		host.wgpu_adapter = nil
	}
	if host.wgpu_instance != nil {
		wgpu.InstanceRelease(host.wgpu_instance)
		host.wgpu_instance = nil
	}
	if host.hwnd != nil {
		windows.DestroyWindow(host.hwnd)
		host.hwnd = nil
	}
}
