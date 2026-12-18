package main

import "core:fmt"
import "core:os"
import host "../src"

@(private)
argument_value :: proc(name: string, fallback := "") -> string {
	for i in 1..<len(os.args)-1 {
		if os.args[i] == name do return os.args[i+1]
	}
	return fallback
}

@(private)
trim_token :: proc(value: []u8) -> string {
	start, end := 0, len(value)
	for start < end && (value[start] == ' ' || value[start] == '\t' || value[start] == '\r' || value[start] == '\n') do start += 1
	for end > start && (value[end-1] == ' ' || value[end-1] == '\t' || value[end-1] == '\r' || value[end-1] == '\n') do end -= 1
	return string(value[start:end])
}

main :: proc() {
	bind_endpoint := argument_value("--bind", "10.77.0.1:8787")
	token_file := argument_value("--token-file")
	vault_root := argument_value("--vault-root", "D:\\orraenix-r08-live\\host-state")
	ssh_key := argument_value("--ssh-key")
	if len(token_file) == 0 {
		fmt.eprintln("missing required --token-file")
		os.exit(2)
	}
	if len(ssh_key) == 0 {
		fmt.eprintln("missing required --ssh-key")
		os.exit(2)
	}
	token_bytes, read_err := os.read_entire_file(token_file, context.temp_allocator)
	if read_err != nil {
		fmt.eprintln("could not read configured runtime token file")
		os.exit(2)
	}
	token := trim_token(token_bytes)
	if len(token) < 32 {
		fmt.eprintln("configured runtime token is missing or shorter than 32 bytes")
		os.exit(2)
	}

	cfg := host.DEFAULT_HOST_CONFIG
	cfg.vault_root = vault_root
	cfg.ssh_host = "10.77.0.2"
	cfg.ssh_port = 2222
	cfg.ssh_user = "kittcloud"
	cfg.ssh_key_path = ssh_key
	cfg.ssh_workspace_root = "/workspace"
	cfg.require_verified_reads = true
	host_state, ok := host.orraenix_host_init(cfg)
	if !ok || host_state == nil {
		fmt.eprintln("could not initialize ORRAENIX host state")
		os.exit(1)
	}
	defer host.orraenix_host_destroy(host_state)
	host.orraenix_host_register_token(
		host_state,
		token,
		"r08-runtime-agent",
		0x0f|host.HOST_ACL_WORKSPACE_EXEC,
		.Engineer,
	)
	if !host.orraenix_host_http_serve(host_state, bind_endpoint) {
		fmt.eprintln("host listener failed to bind or serve")
		os.exit(1)
	}
}
