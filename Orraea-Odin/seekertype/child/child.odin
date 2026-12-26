package seeker_child

// A helper program that cannot outlive the app: it starts inside a job object that ends
// it, and everything it started, when the app closes or crashes.

import win "core:sys/windows"

foreign import kernel32 "system:Kernel32.lib"
@(default_calling_convention = "system", private)
foreign kernel32 {
	CreateJobObjectW :: proc(attrs: rawptr, name: win.LPCWSTR) -> win.HANDLE ---
	SetInformationJobObject :: proc(job: win.HANDLE, class: i32, info: rawptr, len: u32) -> win.BOOL ---
	AssignProcessToJobObject :: proc(job, process: win.HANDLE) -> win.BOOL ---
}

@(private)
Job_Limits :: struct { // JOBOBJECT_EXTENDED_LIMIT_INFORMATION
	per_process, per_job: i64,
	flags:                u32,
	min_ws, max_ws:       uint,
	active:               u32,
	affinity:             uint,
	priority, scheduling: u32,
	io:                   [6]u64,
	process_memory, job_memory, peak_process, peak_job: uint,
}

Child :: struct {
	process, job: win.HANDLE,
	pid:          u32,
}

// `input` and `output` become its standard streams and must be inheritable; nil for none.
// `env` is a Windows environment block, nil for the app's own.
start :: proc(cmd: string, input: win.HANDLE = nil, output: win.HANDLE = nil, env: []u16 = nil) -> (c: Child, ok: bool) {
	CREATE_SUSPENDED :: 0x4
	CREATE_UNICODE_ENVIRONMENT :: 0x400
	KILL_ON_CLOSE :: 0x2000
	job := CreateJobObjectW(nil, nil)
	limits := Job_Limits{flags = KILL_ON_CLOSE}
	if job == nil || !SetInformationJobObject(job, 9, &limits, size_of(limits)) {
		if job != nil do win.CloseHandle(job)
		return
	}
	si := win.STARTUPINFOW{cb = size_of(win.STARTUPINFOW)}
	piped := input != nil || output != nil
	if piped {
		si.dwFlags = win.STARTF_USESTDHANDLES
		si.hStdInput, si.hStdOutput = input, output
	}
	pi: win.PROCESS_INFORMATION
	flags := win.CREATE_NO_WINDOW | CREATE_SUSPENDED | (env != nil ? CREATE_UNICODE_ENVIRONMENT : 0)
	if !win.CreateProcessW(nil, win.utf8_to_wstring(cmd, context.temp_allocator), nil, nil, win.BOOL(piped), u32(flags), raw_data(env), nil, &si, &pi) {
		win.CloseHandle(job)
		return
	}
	c = {pi.hProcess, job, pi.dwProcessId}
	defer win.CloseHandle(pi.hThread)
	if !AssignProcessToJobObject(job, c.process) { // never run what could be left behind
		win.TerminateProcess(c.process, 1)
		stop(&c)
		return
	}
	win.ResumeThread(pi.hThread)
	return c, true
}

alive :: proc(c: ^Child) -> bool {
	return c.process != nil && win.WaitForSingleObject(c.process, 0) != win.WAIT_OBJECT_0
}

// Gives it `grace_ms` to end by itself, then ends it and whatever it started.
stop :: proc(c: ^Child, grace_ms: u32 = 0) {
	if c.process != nil {
		if grace_ms > 0 do win.WaitForSingleObject(c.process, grace_ms)
		if c.job != nil do win.CloseHandle(c.job)
		win.WaitForSingleObject(c.process, 5000)
		win.CloseHandle(c.process)
	}
	c^ = {}
}
