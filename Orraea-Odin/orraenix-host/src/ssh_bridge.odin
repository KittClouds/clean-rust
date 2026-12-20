package orraenix_host

import "core:fmt"
import "core:mem"
import "core:net"
import "core:os"
import "core:strings"

ssh_validate_workspace_path :: proc(cfg: Ssh_Bridge_Config, remote_path: string) -> bool {
	if len(remote_path) == 0 do return false
	// Restrict paths to shell-safe workspace-relative syntax before interpolating.
	for c in transmute([]u8)remote_path {
		if !(('a' <= c && c <= 'z') || ('A' <= c && c <= 'Z') || ('0' <= c && c <= '9') || c == '/' || c == '_' || c == '-' || c == '.') do return false
	}
	if strings.contains(remote_path, "//") || strings.contains(remote_path, "..") do return false
	root := cfg.workspace_root if len(cfg.workspace_root) > 0 else "/workspace"
	if remote_path == root do return true
	prefix := fmt.tprintf("%s/", root)
	return strings.has_prefix(remote_path, prefix)
}

@(private)
ssh_shell_quote :: proc(value: string, allocator := context.temp_allocator) -> string {
	b := strings.builder_make(allocator)
	strings.write_byte(&b, '\'')
	for c in transmute([]u8)value {
		if c == '\'' {
			strings.write_string(&b, `'\''`)
		} else {
			strings.write_byte(&b, c)
		}
	}
	strings.write_byte(&b, '\'')
	return strings.to_string(b)
}

ssh_build_exec_argv :: proc(
	cfg:         Ssh_Bridge_Config,
	remote_path: string,
	command:     string,
	allocator := context.temp_allocator,
) -> (argv: [dynamic]string, ok: bool) {
	if !ssh_validate_workspace_path(cfg, remote_path) || len(command) == 0 || len(command) > 8192 {
		return nil, false
	}
	if strings.contains_any(command, "\r\n\x00") do return nil, false

	argv = make([dynamic]string, 0, 20, allocator)
	append(&argv, "ssh")
	append(&argv, "-T")
	append(&argv, "-o")
	append(&argv, "BatchMode=yes")
	append(&argv, "-o")
	append(&argv, "ConnectTimeout=5")
	append(&argv, "-o")
	append(&argv, "PasswordAuthentication=no")
	append(&argv, "-o")
	append(&argv, "IdentitiesOnly=yes")
	append(&argv, "-o")
	append(&argv, "StrictHostKeyChecking=yes")
	append(&argv, "-o")
	append(&argv, "ServerAliveInterval=10")
	append(&argv, "-o")
	append(&argv, "ServerAliveCountMax=3")
	append(&argv, "-o")
	append(&argv, "LogLevel=ERROR")
	if len(cfg.key_path) > 0 {
		append(&argv, "-i")
		append(&argv, cfg.key_path)
	}
	append(&argv, "-p")
	append(&argv, fmt.tprintf("%d", cfg.port if cfg.port > 0 else 2222))
	user := cfg.user if len(cfg.user) > 0 else "orraenix"
	host := cfg.host if len(cfg.host) > 0 else "10.77.0.2"
	append(&argv, fmt.tprintf("%s@%s", user, host))
	quoted_command := ssh_shell_quote(command, allocator)
	remote_command := fmt.tprintf(
		"systemd-run --user --quiet --collect --wait --pipe --property=ProtectSystem=strict --property=ReadWritePaths=/workspace --property=ProtectHome=read-only --property=PrivateTmp=yes --working-directory=%s -- timeout --signal=TERM --kill-after=5s 120s bash -lc %s",
		ssh_shell_quote(remote_path, allocator), quoted_command,
	)
	append(&argv, remote_command)
	return argv, true
}

ssh_probe_reachable :: proc(cfg: Ssh_Bridge_Config) -> bool {
	host := cfg.host if len(cfg.host) > 0 else "10.77.0.2"
	port := int(cfg.port if cfg.port > 0 else 2222)
	sock, err := net.dial_tcp(host, port)
	if err != nil do return false
	net.close(sock)
	return true
}

ssh_cancel_job :: proc(host: ^Orraenix_Host, job_id: string) -> bool {
	if host == nil || len(job_id) == 0 || len(job_id) > 128 do return false
	if j, ok := &host.ssh_jobs[job_id]; ok {
		j.cancelled = true
		return true
	}
	alloc := host.allocator
	host.ssh_jobs[strings.clone(job_id, alloc)] = Ssh_Job_State{
		job_id    = strings.clone(job_id, alloc),
		cancelled = true,
	}
	return true
}

ssh_exec_remote :: proc(
	host:        ^Orraenix_Host,
	job_id:      string,
	remote_path: string,
	command:     string,
	allocator := context.allocator,
) -> (res: Ssh_Exec_Result) {
	if host == nil do return Ssh_Exec_Result{status = .Exec_Failed}
	if len(job_id) == 0 || len(job_id) > 128 {
		return Ssh_Exec_Result{status = .Invalid_Scope, exit_code = -1, stderr = strings.clone("job_id must be 1-128 characters", allocator)}
	}
	if !ssh_validate_workspace_path(host.ssh_cfg, remote_path) {
		return Ssh_Exec_Result{
			status    = .Invalid_Scope,
			exit_code = -1,
			stderr    = strings.clone("remote_path outside /workspace scope", allocator),
		}
	}
	if j, ok := host.ssh_jobs[job_id]; ok && j.cancelled {
		return Ssh_Exec_Result{
			status    = .Cancelled,
			exit_code = -2,
			stderr    = strings.clone("job cancelled before execution", allocator),
		}
	}
	alloc := host.allocator
	if _, exists := host.ssh_jobs[job_id]; !exists && len(job_id) > 0 {
		host.ssh_jobs[strings.clone(job_id, alloc)] = Ssh_Job_State{
			job_id = strings.clone(job_id, alloc),
		}
	}

	argv, ok := ssh_build_exec_argv(host.ssh_cfg, remote_path, command, context.temp_allocator)
	if !ok {
		return Ssh_Exec_Result{
			status    = .Invalid_Scope,
			exit_code = -1,
			stderr    = strings.clone("invalid command or workspace scope", allocator),
		}
	}
	state, stdout, stderr, exec_err := os.process_exec(os.Process_Desc{command = argv[:]}, context.temp_allocator)
	defer delete(stdout)
	defer delete(stderr)
	if exec_err != nil {
		return Ssh_Exec_Result{
			status    = .Unreachable if !ssh_probe_reachable(host.ssh_cfg) else .Exec_Failed,
			exit_code = -3,
			stderr    = strings.clone("SSH process could not complete", allocator),
		}
	}
	if j, ok2 := &host.ssh_jobs[job_id]; ok2 {
		if j.cancelled {
			return Ssh_Exec_Result{
				status    = .Cancelled,
				exit_code = -2,
				stderr    = strings.clone("job cancelled", allocator),
			}
		}
		j.completed = true
	}
	return Ssh_Exec_Result{
		status    = .Ok,
		exit_code = state.exit_code,
		stdout    = strings.clone(string(stdout), allocator),
		stderr    = strings.clone(string(stderr), allocator),
	}
}

ssh_exec_result_destroy :: proc(res: ^Ssh_Exec_Result, alloc := context.allocator) {
	if res == nil do return
	delete(res.stdout, alloc)
	delete(res.stderr, alloc)
	res^ = {}
}

ssh_jobs_destroy :: proc(jobs: ^map[string]Ssh_Job_State, alloc: mem.Allocator) {
	if jobs == nil do return
	for k, v in jobs^ {
		delete(k, alloc)
		delete(v.job_id, alloc)
	}
	delete(jobs^)
}
