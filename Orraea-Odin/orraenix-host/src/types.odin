package orraenix_host

import "core:mem"
import "core:sys/windows"
import wgpu "vendor:wgpu"
import om "../../orraea-memory/src"
import rr "../../orraea-recall/src"
import fc "../../foundry-catalog/src"
import fs "../../foundry-syntax/src"
import fsearch "../../foundry-search/src"
import gr "../../graph-render-v2/src"

Host_Config :: struct {
	vault_root:             string,
	domain_id:              string,
	ssh_host:               string,
	ssh_port:               u16,
	ssh_user:               string,
	ssh_key_path:           string,
	ssh_workspace_root:     string,
	require_verified_reads: bool,
}

DEFAULT_HOST_CONFIG :: Host_Config{
	domain_id              = "orraenix-main",
	ssh_host               = "10.77.0.2",
	ssh_port               = 2222,
	ssh_user               = "kittcloud",
	ssh_key_path           = "",
	ssh_workspace_root     = "/workspace",
	require_verified_reads = true,
}

Ssh_Bridge_Config :: struct {
	host:           string,
	port:           u16,
	user:           string,
	key_path:       string,
	workspace_root: string,
}

Ssh_Exec_Status :: enum u8 {
	Ok             = 0,
	Invalid_Scope  = 1,
	Cancelled      = 2,
	Unreachable    = 3,
	Exec_Failed    = 4,
}

Ssh_Exec_Result :: struct {
	status:    Ssh_Exec_Status,
	exit_code: int,
	stdout:    string,
	stderr:    string,
}

Ssh_Job_State :: struct {
	job_id:    string,
	cancelled: bool,
	completed: bool,
}

HOST_ACL_WORKSPACE_EXEC :: u64(1) << 32

Ipc_Frame :: struct {
	token:   string,
	payload: string,
}

Orraenix_Host :: struct {
	cfg:           Host_Config,
	memory_store:  ^om.Memory_Store,
	recall_engine: ^rr.Recall_Engine,
	catalog:       ^fc.Catalog_Store,
	syntax:        ^fs.Syntax_Resolver,
	foundry:       ^fsearch.Foundry_Search_Engine,
	ssh_cfg:       Ssh_Bridge_Config,
	ssh_jobs:      map[string]Ssh_Job_State,
	surface_ready: bool,
	surface_ctx:   gr.Surface_Context,
	wgpu_instance: wgpu.Instance,
	wgpu_adapter:  wgpu.Adapter,
	wgpu_device:   wgpu.Device,
	hwnd:          windows.HWND,
	allocator:     mem.Allocator,
}
