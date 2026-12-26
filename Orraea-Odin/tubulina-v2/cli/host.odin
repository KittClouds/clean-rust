package main

// Host load, own processor time and memory, from Windows. Whole numbers only.

import "core:fmt"
import win "core:sys/windows"

foreign import kernel32 "system:Kernel32.lib"

@(default_calling_convention = "system")
foreign kernel32 {
	GetSystemTimes :: proc(idle, kernel, user: ^win.FILETIME) -> win.BOOL ---
}

ticks :: proc(t: win.FILETIME) -> i64 {
	return i64(u64(t.dwHighDateTime) << 32 | u64(t.dwLowDateTime))
}

Load :: struct {
	busy, total, own: i64, // in 100 ns, summed over all threads of the machine
}

load_now :: proc() -> (l: Load) {
	idle, kernel, user, made, gone, own_k, own_u: win.FILETIME
	GetSystemTimes(&idle, &kernel, &user)
	win.GetProcessTimes(win.GetCurrentProcess(), &made, &gone, &own_k, &own_u)
	l.total = ticks(kernel) + ticks(user) // kernel time includes idle time
	l.busy = l.total - ticks(idle)
	l.own = ticks(own_k) + ticks(own_u)
	return l
}

// Percent of the machine other programs used between two readings, rounded up.
others_percent :: proc(a, b: Load) -> i64 {
	total := b.total - a.total
	if total <= 0 { return 100 }
	return max(((b.busy - a.busy - (b.own - a.own)) * 100 + total - 1) / total, 0)
}

usage_write :: proc(path: string) {
	made, gone, own_k, own_u, now: win.FILETIME
	win.GetProcessTimes(win.GetCurrentProcess(), &made, &gone, &own_k, &own_u)
	win.GetSystemTimeAsFileTime(&now)
	m: win.PROCESS_MEMORY_COUNTERS
	m.cb = size_of(m)
	win.GetProcessMemoryInfo(win.GetCurrentProcess(), &m, m.cb)
	write_or_exit(path, fmt.tprintf("{{\"cpu_ms\": %d, \"wall_ms\": %d, \"peak_rss_bytes\": %d}}\n",
		(ticks(own_k) + ticks(own_u)) / 10_000, (ticks(now) - ticks(made)) / 10_000, i64(m.PeakWorkingSetSize)))
}
