// A box: one program in its own Windows app container and job.
//
// The program gets no network, no child processes, no environment of ours and no
// rights to the user's files. It can read what Windows and Lean show to every app
// container, and write to the folders made for this run, which are deleted after it.
package lean_room

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:time"
import win "core:sys/windows"

foreign import userenv "system:Userenv.lib"
foreign import kernel32 "system:Kernel32.lib"
foreign import advapi32 "system:Advapi32.lib"

@(default_calling_convention = "system")
foreign userenv {
	CreateAppContainerProfile :: proc(name, display, description: win.LPCWSTR, capabilities: rawptr, count: win.DWORD, sid: ^rawptr) -> win.HRESULT ---
	DeleteAppContainerProfile :: proc(name: win.LPCWSTR) -> win.HRESULT ---
}

@(default_calling_convention = "system")
foreign kernel32 {
	CreateJobObjectW :: proc(attributes: rawptr, name: win.LPCWSTR) -> win.HANDLE ---
	SetInformationJobObject :: proc(job: win.HANDLE, class: i32, info: rawptr, size: win.DWORD) -> win.BOOL ---
	QueryInformationJobObject :: proc(job: win.HANDLE, class: i32, info: rawptr, size: win.DWORD, back: ^win.DWORD) -> win.BOOL ---
	AssignProcessToJobObject :: proc(job, process: win.HANDLE) -> win.BOOL ---
	TerminateJobObject :: proc(job: win.HANDLE, code: win.UINT) -> win.BOOL ---
	ReleaseMutex :: proc(mutex: win.HANDLE) -> win.BOOL ---
	CreateMutexW :: proc(attributes: rawptr, owned: win.BOOL, name: win.LPCWSTR) -> win.HANDLE ---
}

@(default_calling_convention = "system")
foreign advapi32 {
	ConvertStringSecurityDescriptorToSecurityDescriptorW :: proc(text: win.LPCWSTR, revision: win.DWORD, out: ^rawptr, size: ^win.DWORD) -> win.BOOL ---
	FreeSid :: proc(sid: rawptr) -> rawptr ---
}

Security_Capabilities :: struct {
	container:    rawptr,
	capabilities: rawptr,
	count:        win.DWORD,
	reserved:     win.DWORD,
}

Job_Limits :: struct {
	process_time, job_time:      i64,
	flags:                       win.DWORD,
	working_min, working_max:    uint,
	active_processes:            win.DWORD,
	affinity:                    uint,
	priority, scheduling:        win.DWORD,
	io:                          [6]u64,
	process_memory, job_memory:  uint,
	peak_process, peak_job:      uint,
}
#assert(size_of(Job_Limits) == 144)

Job_Accounting :: struct {
	user_time, kernel_time, period_user, period_kernel: i64,
	faults, processes, active, terminated:              win.DWORD,
	read_ops, write_ops, other_ops:                     u64,
	read_bytes, write_bytes, other_bytes:               u64,
}
#assert(size_of(Job_Accounting) == 96)

JOB_ACCOUNTING_AND_IO :: 8
JOB_EXTENDED_LIMITS :: 9
JOB_UI_RESTRICTIONS :: 4
LIMIT_ACTIVE_PROCESS :: 0x8
LIMIT_JOB_MEMORY :: 0x200
LIMIT_DIE_ON_UNHANDLED :: 0x400
LIMIT_KILL_ON_CLOSE :: 0x2000
ALL_UI :: 0xff
ATTRIBUTE_HANDLES :: 0x00020002
ATTRIBUTE_CONTAINER :: 0x00020009

WRITE_MAX :: 256 * 1024 * 1024 // everything the program writes, printed or saved
OUTPUT_READ :: 4 * 1024 * 1024

// nil when it went well, otherwise what to tell the caller.
Err :: union {
	string,
}

Stop :: enum {
	None,
	Time,
	Memory,
	Output,
}

Box :: struct {
	name: string, // of the container, registered with Windows until the box is removed
	sid:  rawptr,
	home: string, // the folder the program works in and can write to
	log:  string, // what it printed; outside its reach except through the open handle
}

Outcome :: struct {
	stop:       Stop,
	exit:       u32,
	seconds:    f64,
	peak_bytes: uint,
	printed:    string,
}

wide :: proc(s: string) -> win.LPCWSTR {
	return win.LPCWSTR(win.utf8_to_wstring(s, context.allocator))
}

last_error :: proc(what: string) -> string {
	return fmt.aprintf("SANDBOX: %s failed (Windows error %d)", what, win.GetLastError())
}

container_name :: proc(folder: string) -> string {
	return fmt.aprintf("orraea.lean.%s", folder)
}

// The container is new for every box, so two runs can never see each other's files.
box_make :: proc(runs, id, role: string) -> (box: Box, err: Err) {
	folder := fmt.aprintf("%s-%s", id, role)
	box.name = container_name(folder)
	if hr := CreateAppContainerProfile(wide(box.name), wide("Orraea Lean room"), wide("One visit to the Lean room"), nil, 0, &box.sid); hr < 0 {
		return Box{}, fmt.aprintf("SANDBOX: no container (0x%x)", u32(hr))
	}
	defer if err != nil {
		box_remove(box)
		box = {}
	}
	text: win.LPCWSTR
	if !win.ConvertSidToStringSidW((^win.SID)(box.sid), &text) do return box, last_error("ConvertSidToStringSid")
	defer win.LocalFree(rawptr(text))
	sid, _ := win.wstring_to_utf8(win.wstring(text), -1, context.allocator)
	// Full access for the owner, SYSTEM and administrators; read, write and delete for this container.
	rules := fmt.aprintf("D:P(A;OICI;FA;;;OW)(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)(A;OICI;0x1301bf;;;%s)", sid)
	descriptor: rawptr
	if !ConvertStringSecurityDescriptorToSecurityDescriptorW(wide(rules), 1, &descriptor, nil) do return box, last_error("folder rules")
	defer win.LocalFree(descriptor)
	attributes := win.SECURITY_ATTRIBUTES{size_of(win.SECURITY_ATTRIBUTES), descriptor, false}
	box.home = fmt.aprintf("%s\\%s", runs, folder)
	box.log = fmt.aprintf("%s.log", box.home)
	if !win.CreateDirectoryW(wide(box.home), &attributes) do return box, last_error("CreateDirectory")
	return box, nil
}

box_remove :: proc(box: Box) {
	if box.sid != nil do FreeSid(box.sid)
	if box.home != "" {
		os.remove_all(box.home)
		os.remove(box.log)
	}
	if box.name != "" do DeleteAppContainerProfile(wide(box.name))
}

environment :: proc(home, bin, lean_path: string) -> []u16 {
	root := os.get_env("SystemRoot", context.allocator)
	b: [dynamic]u16
	for line in ([?]string {
			fmt.aprintf("LEAN_PATH=%s", lean_path),
			fmt.aprintf("LEAN_SYSROOT=%s", filepath.dir(bin)),
			fmt.aprintf("LOCALAPPDATA=%s", home), // Windows refuses to start a container without one
			fmt.aprintf("PATH=%s;%s\\System32", bin, root),
			fmt.aprintf("SystemRoot=%s", root),
			fmt.aprintf("TEMP=%s", home),
			fmt.aprintf("TMP=%s", home),
		}) {
		for c in win.utf8_to_utf16(line, context.allocator) do append(&b, c)
		append(&b, 0)
	}
	append(&b, 0)
	return b[:]
}

box_run :: proc(box: Box, command, bin, lean_path: string, seconds: int, memory: uint) -> (out: Outcome, err: Err) {
	inherit := win.SECURITY_ATTRIBUTES{size_of(win.SECURITY_ATTRIBUTES), nil, true}
	log := win.CreateFileW(wide(box.log), win.GENERIC_WRITE, win.FILE_SHARE_READ, &inherit, win.CREATE_ALWAYS, win.FILE_ATTRIBUTE_NORMAL, nil)
	if log == win.INVALID_HANDLE_VALUE do return out, last_error("log file")
	defer if log != nil do win.CloseHandle(log)
	empty := win.CreateFileW(wide("NUL"), win.GENERIC_READ, win.FILE_SHARE_READ | win.FILE_SHARE_WRITE, &inherit, win.OPEN_EXISTING, 0, nil)
	if empty == win.INVALID_HANDLE_VALUE do return out, last_error("NUL")
	defer win.CloseHandle(empty)

	job := CreateJobObjectW(nil, nil)
	if job == nil do return out, last_error("CreateJobObject")
	defer win.CloseHandle(job) // closing it ends whatever is still running
	limits := Job_Limits {
		flags            = LIMIT_ACTIVE_PROCESS | LIMIT_JOB_MEMORY | LIMIT_DIE_ON_UNHANDLED | LIMIT_KILL_ON_CLOSE,
		active_processes = 1,
		job_memory       = memory,
	}
	ui := win.DWORD(ALL_UI)
	if !SetInformationJobObject(job, JOB_EXTENDED_LIMITS, &limits, size_of(limits)) do return out, last_error("job limits")
	if !SetInformationJobObject(job, JOB_UI_RESTRICTIONS, &ui, size_of(ui)) do return out, last_error("job desktop rules")

	size: win.SIZE_T
	win.InitializeProcThreadAttributeList(nil, 2, 0, &size)
	list := rawptr(raw_data(make([]u64, int(size) / 8 + 1)))
	if !win.InitializeProcThreadAttributeList(list, 2, 0, &size) do return out, last_error("attribute list")
	defer win.DeleteProcThreadAttributeList(list)
	caps := Security_Capabilities{container = box.sid}
	handles := [2]win.HANDLE{log, empty}
	if !win.UpdateProcThreadAttribute(list, 0, ATTRIBUTE_CONTAINER, &caps, size_of(caps), nil, nil) do return out, last_error("container attribute")
	if !win.UpdateProcThreadAttribute(list, 0, ATTRIBUTE_HANDLES, &handles, size_of(handles), nil, nil) do return out, last_error("handle attribute")

	start: win.STARTUPINFOEXW
	start.StartupInfo.cb = size_of(start)
	start.StartupInfo.dwFlags = win.STARTF_USESTDHANDLES
	start.StartupInfo.hStdInput, start.StartupInfo.hStdOutput, start.StartupInfo.hStdError = empty, log, log
	start.lpAttributeList = list
	vars := environment(box.home, bin, lean_path)
	process: win.PROCESS_INFORMATION
	flags :: win.CREATE_SUSPENDED | win.DETACHED_PROCESS | win.CREATE_UNICODE_ENVIRONMENT | win.EXTENDED_STARTUPINFO_PRESENT | win.BELOW_NORMAL_PRIORITY_CLASS
	if !win.CreateProcessW(nil, wide(command), nil, nil, true, flags, raw_data(vars), wide(box.home), &start.StartupInfo, &process) {
		return out, last_error("CreateProcess")
	}
	defer win.CloseHandle(process.hProcess)
	defer win.CloseHandle(process.hThread)
	// It has not run a single instruction yet. Without the job it never will.
	if !AssignProcessToJobObject(job, process.hProcess) {
		err = last_error("AssignProcessToJobObject")
		win.TerminateProcess(process.hProcess, 1)
		return
	}
	began := time.tick_now()
	win.ResumeThread(process.hThread)
	for win.WaitForSingleObject(process.hProcess, 50) == win.WAIT_TIMEOUT {
		used: Job_Accounting
		QueryInformationJobObject(job, JOB_ACCOUNTING_AND_IO, &used, size_of(used), nil)
		if time.duration_seconds(time.tick_since(began)) > f64(seconds) do out.stop = .Time
		if used.write_bytes > WRITE_MAX do out.stop = .Output
		if out.stop == .None do continue
		TerminateJobObject(job, 1)
		win.WaitForSingleObject(process.hProcess, win.INFINITE)
		break
	}
	out.seconds = time.duration_seconds(time.tick_since(began))
	win.GetExitCodeProcess(process.hProcess, &out.exit)
	QueryInformationJobObject(job, JOB_EXTENDED_LIMITS, &limits, size_of(limits), nil)
	out.peak_bytes = limits.peak_job
	// A refused allocation leaves the peak just under the limit and the program dead.
	if out.stop == .None && out.exit > 1 && out.peak_bytes + 64 * 1024 * 1024 > memory do out.stop = .Memory
	win.CloseHandle(log)
	log = nil

	f, open_err := os.open(box.log)
	if open_err != nil do return out, "SANDBOX: the output could not be read"
	defer os.close(f)
	buf := make([]u8, OUTPUT_READ)
	have := 0
	for have < len(buf) {
		n, read_err := os.read(f, buf[have:])
		if n <= 0 || read_err != nil do break
		have += n
	}
	out.printed = strings.to_valid_utf8(string(buf[:have]), "?")
	return
}

// Lean is heavy, so all copies of this program on the computer share a few places.
// A place is a mutex: when its holder dies, Windows gives it back.
place_take :: proc(places: int, wait_seconds: int) -> (place: win.HANDLE, ok: bool) {
	handles: [8]win.HANDLE
	for &h, i in handles[:places] do h = CreateMutexW(nil, false, wide(fmt.aprintf("Local\\orraea-lean-room-%d", i)))
	got := win.WaitForMultipleObjects(win.DWORD(places), &handles[0], false, win.DWORD(wait_seconds * 1000))
	taken := -1
	if got < u32(places) do taken = int(got)
	if got >= 0x80 && got < 0x80 + u32(places) do taken = int(got - 0x80)
	for h, i in handles[:places] do if i != taken do win.CloseHandle(h)
	if taken < 0 do return nil, false
	return handles[taken], true
}

place_give_back :: proc(place: win.HANDLE) {
	ReleaseMutex(place)
	win.CloseHandle(place)
}
